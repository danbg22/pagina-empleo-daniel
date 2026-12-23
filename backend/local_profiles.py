"""Perfiles locales para Camello en un equipo privado o en Codespaces.

El archivo SQLite debe vivir fuera del proyecto. Conserva el mismo secreto al
reiniciar el servidor. El UID se usa solo dentro de la sesión del servidor.
"""

from contextlib import closing, contextmanager
from datetime import datetime, timezone
import hashlib
import hmac
import os
from pathlib import Path
import re
import secrets
import sqlite3
import time
import stat
from threading import BoundedSemaphore

_ROOT = Path(__file__).resolve().parents[1]
_UNAVAILABLE = "No fue posible acceder a los perfiles locales."
_CONFLICT = "No se pudo crear el perfil con estos datos. Si ya tienes una cuenta, inicia sesión."
_LOGIN = "No se pudo iniciar sesión con ese correo y contraseña."
_SESSION = "La sesión no es válida. Inicia sesión de nuevo."
_ENCODED = re.compile(r"scrypt-v1\$([a-f0-9]{32})\$([a-f0-9]{64})")
_SLOTS = BoundedSemaphore(2)


def _error(status, message):
    # El proveedor Firestore también usa los métodos de validación de este módulo.
    from .firebase_auth import FirebaseError
    return FirebaseError(status, message)


def _digest(secret, data):
    if not isinstance(secret, bytes) or len(secret) < 32:
        raise _error(503, "Falta una clave válida para los perfiles.")
    return hmac.new(secret, data, hashlib.sha256).hexdigest()


def normalize(email, password, name) -> tuple[str, str]:
    """Valida el registro y normaliza el correo y el nombre."""
    from .firebase_auth import _credentials
    email = _credentials(email, password, registering=True)["email"]
    name = " ".join(name.split()) if isinstance(name, str) else ""
    if (not 2 <= len(name) <= 100 or sum(c.isalpha() for c in name) < 2
            or not all(c.isalpha() or c in " '-’" for c in name)):
        raise _error(400, "Revisa tu nombre completo.")
    return email, name


def _derive(password, salt):
    # El coste de scrypt se fija en el servidor. Cada operación usa ~128 MiB.
    if not _SLOTS.acquire(timeout=2):
        raise _error(429, "Demasiadas solicitudes. Inténtalo de nuevo en unos segundos.")
    try:
        return hashlib.scrypt(password.encode(), salt=salt, n=2**17, r=8, p=1,
                              maxmem=256 * 1024**2, dklen=32)
    except (ValueError, AttributeError, MemoryError):
        raise _error(503, "No fue posible proteger la contraseña.") from None
    finally:
        _SLOTS.release()


def hash_password(password: str) -> str:
    if not isinstance(password, str) or not 12 <= len(password) <= 128:
        raise _error(400, "Usa una contraseña de 12 a 128 caracteres.")
    salt = secrets.token_bytes(16)
    return f"scrypt-v1${salt.hex()}${_derive(password, salt).hex()}"


def verify_password(password: str, encoded: str) -> bool:
    if not isinstance(password, str) or not 1 <= len(password) <= 128:
        return False
    match = _ENCODED.fullmatch(encoded) if isinstance(encoded, str) else None
    # Ejecuta la misma operación si el correo no está registrado.
    salt, expected = (bytes.fromhex(part) for part in match.groups()) if match else (bytes(16), bytes(32))
    return hmac.compare_digest(_derive(password, salt), expected) and match is not None


def _private_file(path: Path) -> Path:
    try:
        path = path.expanduser()
        if path.is_symlink() or path.resolve().is_relative_to(_ROOT):
            raise _error(503, "Guarda los perfiles en un archivo privado fuera del proyecto.")
        path = path.resolve()
        path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        flags = os.O_RDWR | os.O_CREAT | getattr(os, "O_NOFOLLOW", 0)
        fd = os.open(path, flags, 0o600)
        try:
            info = os.fstat(fd)
            if (not stat.S_ISREG(info.st_mode) or info.st_nlink != 1
                    or (hasattr(os, "geteuid") and info.st_uid != os.geteuid())):
                raise _error(503, _UNAVAILABLE)
            if hasattr(os, "fchmod"):
                os.fchmod(fd, 0o600)
        finally:
            os.close(fd)
        return path
    except (OSError, RuntimeError):
        raise _error(503, _UNAVAILABLE) from None


class LocalProfiles:
    def __init__(self, path: Path, secret: bytes):
        key_check = _digest(secret, b"camello:local:v1")
        self._secret = secret
        self._path = _private_file(path)
        with self._db() as db:
            db.execute("BEGIN IMMEDIATE")
            db.execute("CREATE TABLE IF NOT EXISTS settings (id INTEGER PRIMARY KEY, key_check TEXT NOT NULL)")
            db.execute("INSERT OR IGNORE INTO settings VALUES(1, ?)", (key_check,))
            stored, = db.execute("SELECT key_check FROM settings WHERE id=1").fetchone()
            if not hmac.compare_digest(stored, key_check):
                raise _error(503, "La clave de perfiles no coincide con la base de datos local.")
            db.execute("""CREATE TABLE IF NOT EXISTS profiles (
                uid TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, password_hash TEXT NOT NULL,
                email_hash TEXT NOT NULL UNIQUE)""")
            columns = {row[1] for row in db.execute("PRAGMA table_info(profiles)")}
            self._legacy_schema = "document_hash" in columns
            if "profession" not in columns:
                db.execute("ALTER TABLE profiles ADD COLUMN profession TEXT NOT NULL DEFAULT ''")
            db.execute("""CREATE TABLE IF NOT EXISTS resets (
                uid TEXT PRIMARY KEY REFERENCES profiles(uid), digest TEXT NOT NULL, expires INTEGER NOT NULL)""")
            db.execute("""CREATE TABLE IF NOT EXISTS bookmarks (
                uid TEXT NOT NULL REFERENCES profiles(uid), job TEXT NOT NULL, PRIMARY KEY(uid, job))""")
            db.execute("""CREATE TABLE IF NOT EXISTS views (
                uid TEXT NOT NULL REFERENCES profiles(uid), job TEXT NOT NULL, viewed TEXT NOT NULL,
                visits INTEGER NOT NULL DEFAULT 1, PRIMARY KEY(uid, job))""")

    @contextmanager
    def _db(self):
        try:
            with closing(sqlite3.connect(self._path.as_uri() + "?mode=rw", uri=True)) as db, db:
                db.execute("PRAGMA foreign_keys = ON")
                db.execute("PRAGMA trusted_schema = OFF")
                yield db
        except (sqlite3.Error, OSError):
            raise _error(503, _UNAVAILABLE) from None

    def _email_key(self, email):
        try:
            return _digest(self._secret, b"camello:email:v1:" + email.encode())
        except UnicodeError:
            raise _error(400, "Revisa el correo electrónico.") from None

    def register(self, email, password, name, profession=""):
        email, name = normalize(email, password, name)
        uid = secrets.token_hex(16)
        values = uid, name, hash_password(password), self._email_key(email), profession
        with self._db() as db:
            if self._legacy_schema:
                # La columna antigua exige un valor único. El UID aleatorio evita
                # modificar los perfiles existentes o pedir datos adicionales.
                added = db.execute("""INSERT INTO profiles(uid, name, password_hash, email_hash, profession, document_hash)
                                     VALUES(?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING""", (*values, uid))
            else:
                added = db.execute("""INSERT INTO profiles(uid, name, password_hash, email_hash, profession)
                                     VALUES(?, ?, ?, ?, ?) ON CONFLICT DO NOTHING""", values)
            if added.rowcount != 1:
                raise _error(409, _CONFLICT)
        return {"uid": uid, "name": name, "email": email, "idToken": uid, "profession": profession, "saved": []}

    def login(self, email, password):
        from .firebase_auth import _credentials
        email = _credentials(email, password)["email"]
        with self._db() as db:
            row = db.execute("SELECT uid, name, password_hash, profession FROM profiles WHERE email_hash=?",
                             (self._email_key(email),)).fetchone()
        if not verify_password(password, row[2] if row else "") or not row:
            raise _error(401, _LOGIN)
        with self._db() as db:
            saved = [j for j, in db.execute("SELECT job FROM bookmarks WHERE uid=? ORDER BY rowid", (row[0],))]
        return {"uid": row[0], "name": row[1], "email": email, "idToken": row[0],
                "profession": row[3], "saved": saved}

    def issue_reset(self, email):
        """Solo desde la consola privada del equipo que aloja esta base."""
        from .firebase_auth import _credentials
        key = self._email_key(_credentials(email, "x")["email"])
        code = secrets.token_urlsafe(24)
        digest = _digest(self._secret, b"reset:" + code.encode())
        with self._db() as db:
            result = db.execute("""INSERT OR REPLACE INTO resets
                SELECT uid, ?, ? FROM profiles WHERE email_hash=?""",
                (digest, int(time.time()) + 900, key))
            if result.rowcount != 1:
                raise _error(400, "No hay un perfil local con ese correo.")
        return code

    def reset_password(self, email, password, code):
        from .firebase_auth import _credentials
        key = self._email_key(_credentials(email, password, registering=True)["email"])
        invalid = _error(400, "Código incorrecto o vencido. Solicita uno nuevo.")
        if not isinstance(code, str) or not re.fullmatch(r"[a-zA-Z0-9_-]{32}", code):
            raise invalid
        digest = _digest(self._secret, b"reset:" + code.encode())
        with self._db() as db:
            db.execute("BEGIN IMMEDIATE")
            row = db.execute("""SELECT uid, digest FROM resets JOIN profiles USING(uid)
                WHERE email_hash=? AND expires>?""", (key, int(time.time()))).fetchone()
            if not row or not hmac.compare_digest(row[1], digest):
                raise invalid
            db.execute("UPDATE profiles SET password_hash=? WHERE uid=?", (hash_password(password), row[0]))
            db.execute("DELETE FROM resets WHERE uid=?", (row[0],))
        return row[0]

    def bookmark(self, uid, job, save):
        with self._db() as db:
            self._require_profile(db, uid)
            db.execute("INSERT OR IGNORE INTO bookmarks(uid,job) VALUES(?,?)" if save else
                       "DELETE FROM bookmarks WHERE uid=? AND job=?", (uid, job))

    @staticmethod
    def _require_profile(db, uid):
        if (not isinstance(uid, str) or not re.fullmatch(r"[a-f0-9]{32}", uid)
                or not db.execute("SELECT 1 FROM profiles WHERE uid=?", (uid,)).fetchone()):
            raise _error(401, _SESSION)

    def record(self, id_token, job_id):
        if not isinstance(job_id, str) or not re.fullmatch(r"[a-f0-9]{24}", job_id):
            raise _error(400, "El identificador de la vacante no es válido.")
        with self._db() as db:
            db.execute("BEGIN IMMEDIATE")
            self._require_profile(db, id_token)
            now = datetime.now(timezone.utc).isoformat(timespec="microseconds").replace("+00:00", "Z")
            db.execute("""INSERT INTO views(uid, job, viewed) VALUES (?, ?, ?)
                         ON CONFLICT(uid, job) DO UPDATE SET viewed=excluded.viewed, visits=visits+1,
                         rowid=(SELECT MAX(rowid)+1 FROM views)""",
                       (id_token, job_id, now))
            db.execute("""DELETE FROM views WHERE rowid IN
                         (SELECT rowid FROM views WHERE uid=? ORDER BY viewed DESC, rowid DESC
                          LIMIT -1 OFFSET 100)""", (id_token,))

    def history(self, id_token):
        with self._db() as db:
            self._require_profile(db, id_token)
            rows = db.execute("""SELECT job, viewed FROM views WHERE uid=?
                               ORDER BY viewed DESC, rowid DESC LIMIT 100""", (id_token,))
            return [{"id": job, "viewedAt": viewed} for job, viewed in rows]
