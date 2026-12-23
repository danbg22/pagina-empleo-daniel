"""Sesiones privadas y almacenamiento de perfiles, sin tokens de Google en el cliente."""

from collections import deque
import hashlib
import hmac
import json
import os
from pathlib import Path
import secrets
import shutil
import subprocess
import threading
import time

from .firebase_auth import FirebaseAuth, FirebaseError, _credentials
from .local_profiles import LocalProfiles, hash_password, normalize, verify_password

HOME = Path.home() / ".config" / "camello"


class FirestoreProfiles:
    """Para desarrollo personal en una máquina con Firebase CLI autorizado."""

    def __init__(self, project, secret):
        self.project = project
        self.secret = secret
        self.node = shutil.which('node')
        if not self.node and shutil.which("code"):
            candidate = Path(shutil.which("code")).resolve().parents[2] / "node"
            if candidate.is_file():
                self.node = str(candidate)

    def call(self, action, uid, **data):
        try:
            modules = Path.home() / ".cache/firebase/tools/lib/node_modules"
            if not (modules / "firebase-tools").exists() and shutil.which("firebase"):
                modules = Path(shutil.which("firebase")).resolve().parents[3]
            env = dict(HOME=str(Path.home()), PATH=os.environ.get("PATH", ""),
                       NODE_PATH=str(modules), CAMELLO_FIRESTORE_PROJECT=self.project)
            proc = subprocess.run([self.node, str(Path(__file__).with_name('firestore.cjs'))],
                cwd=HOME, input=json.dumps(dict(action=action, uid=uid, data=data)),
                capture_output=True, timeout=22, text=True, env=env, check=True)
            result = json.loads(proc.stdout)
            if 'value' in result:
                return result['value']
            if result.get('status') == 409:
                raise FirebaseError(409, "Ya existe un perfil con estos datos. Inicia sesión.")
            if result.get('status') == 404 and action == 'login':
                return None
        except (subprocess.SubprocessError, ValueError, TypeError, OSError):
            pass
        raise FirebaseError(503, "No se pudo consultar Firestore. Inténtalo más tarde.")

    def uid(self, email):
        return hmac.new(self.secret, b"camello:email:v1:" + email.encode(), hashlib.sha256).hexdigest()

    def register(self, email, password, name, profession=""):
        email, name = normalize(email, password, name)
        uid = self.uid(email)
        self.call('register', uid, email=email, name=name, profession=profession, verifier=hash_password(password))
        return dict(uid=uid, idToken=uid, email=email, name=name, profession=profession, saved=[])

    def login(self, email, password):
        email = _credentials(email, password)['email']
        uid = self.uid(email)
        stored = self.call('login', uid)
        valid = verify_password(password, stored.get('verifier') if stored else None)
        if not stored or not valid:
            raise FirebaseError(401, "Revisa tu correo y contraseña.")
        return dict(uid=uid, idToken=uid, email=email, name=stored["name"],
                    profession=stored.get("profession", ""), saved=stored.get("saved", []))

    def bookmark(self, uid, job, save):
        self.call("bookmark", uid, id=job, save=save)

    def history(self, id_token):
        return self.call('history', id_token)

    def record(self, id_token, job_id):
        self.call('record', id_token, id=job_id)


def load_profiles():
    HOME.mkdir(mode=0o700, parents=True, exist_ok=True)
    if os.getenv("CAMELLO_FIREBASE_PROJECT_ID"):
        return FirebaseAuth.from_env(), "Firebase Auth"
    project = os.getenv("CAMELLO_FIRESTORE_PROJECT") or (
        (HOME / "project").read_text().strip() if (HOME / "project").is_file() else "")
    pepper = HOME / "pepper"
    secret = os.getenv("CAMELLO_PROFILE_SECRET")
    if not secret:
        if not pepper.exists():
            if project:
                raise RuntimeError("Configura CAMELLO_PROFILE_SECRET para el proyecto privado.")
            with pepper.open('x') as f:
                os.chmod(pepper, 0o600)
                f.write(secrets.token_hex(32))
        secret = pepper.read_text().strip()
    if len(secret) < 32:
        raise RuntimeError("Verifica el secreto de Camello.")
    if project:
        return FirestoreProfiles(project, secret.encode()), "Firestore"
    return LocalProfiles(HOME / "profiles.sqlite3", secret.encode()), "Local"


class Sessions:
    def __init__(self, profiles, mode):
        self.profiles, self.mode = profiles, mode
        self.sessions = {}
        self.lock = threading.Lock()
        self.pending = threading.BoundedSemaphore(3)
        self.attempts = deque()
        self.password_changes = {}

    def get(self, sid):
        with self.lock:
            now = time.monotonic()
            self.sessions = {k: v for k, v in self.sessions.items() if v[0] > now}
            return self.sessions.get(sid, (0, None))[1]

    def public(self, sid):
        profile = self.get(sid)
        return dict(storage=self.mode, user={k: profile[k] for k in ("uid", "name", "email", "views", "profession", "saved") if k in profile}
                    if profile else None)

    def handle(self, sid, action, data):
        if action == "logout":
            with self.lock:
                self.sessions.pop(sid, None)
            return {}, ""
        if not self.pending.acquire(blocking=False):
            raise FirebaseError(429, "Inténtalo de nuevo en unos segundos.")
        try:
            if action in {"view", "bookmark"}:
                profile = self.get(sid)
                if not profile:
                    raise FirebaseError(401, "Tu sesión terminó. Vuelve a ingresar.")
                # Otra pestaña puede haber cambiado la cuenta de esta cookie.
                # Solo el token de la sesión del servidor autoriza la escritura.
                if data.get("uid") != profile["uid"]:
                    raise FirebaseError(400, "La cuenta cambió. Recarga la página antes de continuar.")
                job = data.get("id", "")
                if not isinstance(job, str) or len(job) != 24 or any(c not in 'abcdef0123456789' for c in job):
                    raise FirebaseError(400, "Oferta no válida.")
                if action == "bookmark":
                    save = data.get("save")
                    if type(save) is not bool:
                        raise FirebaseError(400, "Revisa tu sesión y vuelve a intentar.")
                    self.profiles.bookmark(profile["idToken"], job, save)
                    with self.lock:
                        profile["saved"] = [j for j in profile.get("saved", []) if j != job] + ([job] if save else [])
                    return {}, None
                self.profiles.record(profile["idToken"], job)
                with self.lock:
                    history = [job] + [v for v in profile["views"] if v != job]
                    profile["views"] = history[:100]
                return {}, None
            if action not in {"login", "register", "recover"}:
                raise FirebaseError(404, "Ruta no encontrada.")
            now = time.monotonic()
            with self.lock:
                while self.attempts and self.attempts[0] < now - 60:
                    self.attempts.popleft()
                if len(self.attempts) >= 12:
                    raise FirebaseError(429, "Espera un minuto para volver a ingresar.")
                self.attempts.append(now)
            args = data.get('email'), data.get('password')
            if action == "recover":
                email = _credentials(data.get("email"), "x")["email"]
                if self.mode == "Firebase Auth":
                    self.profiles.request_reset(email)
                elif self.mode == "Local":
                    uid = self.profiles.reset_password(email, data.get("password"), data.get("code"))
                    with self.lock:
                        self.password_changes[uid] = time.monotonic()
                        self.sessions = {k: v for k, v in self.sessions.items() if v[1]["uid"] != uid}
                else:
                    raise FirebaseError(503, "Contacta al administrador de esta instalación para recuperar el acceso.")
                return {}, None
            if action == "register":
                if data.get("consent") is not True:
                    raise FirebaseError(400, "Lee y acepta el tratamiento de los datos del perfil.")
                profession = data.get('profession', '')
                if not isinstance(profession, str) or len(profession) > 256:
                    raise FirebaseError(400, "Revisa la profesión.")
                profession = " ".join(profession.split())
                if not profession.isprintable():
                    raise FirebaseError(400, "Revisa la profesión.")
                profile = self.profiles.register(*args, data.get('name'), profession)
                profile["views"] = []
            else:
                profile = self.profiles.login(*args)
                profile["views"] = [e["id"] for e in self.profiles.history(profile["idToken"])]
            # La sesión caduca con el token de acceso. No se conserva la credencial de renovación.
            profile.pop("refreshToken", None)
            key = secrets.token_urlsafe(32)
            with self.lock:
                if self.password_changes.get(profile["uid"], 0) > now:
                    raise FirebaseError(401, "La clave cambió. Vuelve a iniciar sesión.")
                self.sessions.pop(sid, None)
                self.sessions[key] = (now + min(28800, profile.get("expiresIn", 28800)), profile)
            return self.public(key), key
        except FirebaseError as exc:
            if action in {"view", "bookmark"} and exc.status in {401, 403}:
                with self.lock:
                    self.sessions.pop(sid, None)
            raise
        finally:
            self.pending.release()
