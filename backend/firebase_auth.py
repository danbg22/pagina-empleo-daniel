"""Autenticación opcional de Camello y acceso a Firestore exclusivamente desde el servidor."""

import hashlib
import hmac
import json
import os
import re
from http.client import HTTPException
from pathlib import Path
from threading import Lock
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import HTTPRedirectHandler, Request, build_opener

_AUTH = "https://identitytoolkit.googleapis.com/v1"
_REFRESH = "https://securetoken.googleapis.com/v1/token"
_STORE = "https://firestore.googleapis.com/v1"
_OAUTH = "https://oauth2.googleapis.com/token"
_SCOPE = "https://www.googleapis.com/auth/datastore"
_CONFIG = "La configuración de Firebase para Camello está incompleta o no coincide."
_UNAVAILABLE = "No fue posible consultar Firebase. Inténtalo de nuevo."
_CONFLICT = "No se pudo crear el perfil con estos datos. Si ya tienes una cuenta, inicia sesión."
_SESSION = "La sesión no es válida. Inicia sesión de nuevo."
_LOGIN = "No se pudo iniciar sesión con ese correo y contraseña."
_JOB = re.compile(r"[a-f0-9]{24}")
_UID = re.compile(r"[A-Za-z0-9_-]{1,128}")
_PROJECT = re.compile(r"(?:empleo-colombia|camello)(?:-[a-z0-9]+)*")


class FirebaseError(Exception):
    """Error apto para la respuesta HTTP. No incorpora mensajes ni datos del proveedor."""

    def __init__(self, status, message):
        super().__init__(message)
        self.status = status
        self.message = message


class _NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def _request(url, body=None, *, bearer=None, form=False, missing=False, quota_project=None):
    headers = {"Accept": "application/json"}
    if bearer:
        headers["Authorization"] = f"Bearer {bearer}"
        if quota_project:
            headers["X-Goog-User-Project"] = quota_project
    data = None
    if body is not None:
        headers["Content-Type"] = "application/x-www-form-urlencoded" if form else "application/json"
        data = urlencode(body).encode() if form else json.dumps(body).encode()
    try:
        try:
            with build_opener(_NoRedirect()).open(Request(url, data, headers), timeout=10) as response:
                raw = response.read(512 * 1024 + 1)
        except HTTPError as exc:
            with exc:
                if exc.code == 404 and missing:
                    return None
                if exc.code == 429:
                    raise FirebaseError(429, "Demasiadas solicitudes. Espera unos minutos.") from None
                if bearer:
                    if exc.code == 409:
                        raise FirebaseError(409, _CONFLICT) from None
                    raise FirebaseError(503, _UNAVAILABLE) from None
                if exc.code in (400, 401):
                    message = json.loads(exc.read(16384)).get("error", {}).get("message", "")
                    if message.startswith("TOO_MANY_ATTEMPTS"):
                        raise FirebaseError(429, "Espera unos minutos antes de intentarlo otra vez.") from None
                    if message == "EMAIL_EXISTS":
                        raise FirebaseError(409, _CONFLICT) from None
                    if message.startswith(("WEAK_PASSWORD", "PASSWORD_DOES_NOT_MEET_REQUIREMENTS")):
                        raise FirebaseError(400, "La contraseña no cumple los requisitos del proyecto.") from None
                    if "signInWithPassword" in url:
                        raise FirebaseError(401, _LOGIN) from None
                    if "accounts:lookup" in url or form:
                        raise FirebaseError(401, _SESSION) from None
                raise FirebaseError(503, _UNAVAILABLE) from None
        if len(raw) <= 512 * 1024:
            payload = json.loads(raw)
            if isinstance(payload, dict):
                return payload
    except (OSError, ValueError, HTTPException, AttributeError, RecursionError):
        pass
    raise FirebaseError(503, _UNAVAILABLE)


def _service_account(raw, project):
    """Valida la cuenta del proyecto antes de procesar su clave privada."""
    try:
        info = json.loads(raw)
        if (info["type"] != "service_account" or info["project_id"] != project
                or info["token_uri"] != _OAUTH or not re.fullmatch(
                    rf"[a-z0-9-]+@{re.escape(project)}\.iam\.gserviceaccount\.com", info["client_email"])):
            raise ValueError()
        from google.oauth2.service_account import Credentials
        fields = ("private_key", "private_key_id", "client_email", "token_uri", "project_id")
        return Credentials.from_service_account_info({k: info[k] for k in fields}, scopes=[_SCOPE])
    except (ImportError, KeyError, TypeError, ValueError, AttributeError, RecursionError):
        raise FirebaseError(503, _CONFIG) from None


def _local_adc(project):
    """Solo ADC de un usuario local y con el proyecto de cuota explícito."""
    base = Path(os.getenv("CLOUDSDK_CONFIG") or Path.home() / ".config" / "gcloud")
    path = Path(os.getenv("GOOGLE_APPLICATION_CREDENTIALS") or base / "application_default_credentials.json")
    try:
        info = json.loads(path.read_text(encoding="utf-8"))
        if info["type"] != "authorized_user" or info["quota_project_id"] != project:
            raise ValueError()
        from google.oauth2.credentials import Credentials
        fields = ("refresh_token", "client_id", "client_secret", "quota_project_id")
        return Credentials.from_authorized_user_info({k: info[k] for k in fields})
    except (OSError, ImportError, KeyError, TypeError, ValueError, AttributeError, RecursionError):
        raise FirebaseError(503, _CONFIG) from None


def _credentials(email, password, registering=False):
    if not isinstance(email, str) or not isinstance(password, str):
        raise FirebaseError(400, "Ingresa el correo y la contraseña.")
    email = email.strip().lower()
    if len(email) > 254 or not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", email):
        raise FirebaseError(400, "Revisa el correo electrónico.")
    if not (12 if registering else 1) <= len(password) <= 128:
        raise FirebaseError(400, "Usa una contraseña de 12 a 128 caracteres.")
    return {"email": email, "password": password, "returnSecureToken": True}


def _fields(**values):
    return {key: {"stringValue": value} for key, value in values.items()}


class FirebaseAuth:
    @classmethod
    def from_env(cls):
        """No activa este adaptador si solo se usa el secreto compartido por otros modos."""
        project = os.getenv("CAMELLO_FIREBASE_PROJECT_ID", "")
        key = os.getenv("CAMELLO_FIREBASE_API_KEY", "")
        service = os.getenv("CAMELLO_FIREBASE_SERVICE_ACCOUNT", "")
        adc = os.getenv("CAMELLO_FIREBASE_USE_ADC", "0")
        secret = os.getenv("CAMELLO_PROFILE_SECRET", "")
        if not any((project, key, service)) and adc == "0":
            return None
        if (os.getenv("CAMELLO_FIRESTORE_PROJECT") or len(project) > 30 or not _PROJECT.fullmatch(project)
                or adc not in ("0", "1") or bool(service) == (adc == "1")
                or not re.fullmatch(r"[a-zA-Z0-9_-]{20,100}", key) or len(secret.strip()) < 32):
            raise FirebaseError(503, _CONFIG)
        credentials = _local_adc(project) if adc == "1" else _service_account(service, project)
        return cls(project, key, secret.encode(), credentials)

    def __init__(self, project, key, secret, account):
        self._project = project
        self._root = f"projects/{project}/databases/(default)/documents"
        self._key = key
        self._secret = secret
        self._account = account
        self._lock = Lock()
        self._checked = False

    def _check_project(self):
        # Verificar la clave web antes de enviar credenciales o crear una cuenta.
        with self._lock:
            if not self._checked:
                config = _request(f"{_AUTH}/projects?key={self._key}")
                if config.get("projectId") != self._project:
                    raise FirebaseError(503, _CONFIG)
                self._checked = True

    def _token(self):
        with self._lock:
            try:
                if not self._account.valid:
                    from google.auth.transport.requests import Request as AuthRequest
                    transport = AuthRequest()
                    transport.session.trust_env = False

                    def exchange(url, **kwargs):
                        if url != _OAUTH:
                            raise ValueError()
                        kwargs.update(timeout=10, allow_redirects=False)
                        return transport(url=url, **kwargs)

                    try:
                        self._account.refresh(exchange)
                    finally:
                        transport.session.close()
                if not self._account.token:
                    raise ValueError()
                return self._account.token
            except Exception:
                # Los errores de autenticación pueden contener información de la cuenta.
                raise FirebaseError(503, _UNAVAILABLE) from None

    def _identity(self, action, data):
        self._check_project()
        return _request(f"{_AUTH}/accounts:{action}?key={self._key}", data)

    def _firestore(self, path, body=None, *, missing=False):
        quota = self._project if self._account.quota_project_id == self._project else None
        return _request(f"{_STORE}/{self._root}{path}", body, bearer=self._token(),
                        missing=missing, quota_project=quota)

    def _lookup(self, id_token):
        # Google valida el ID token. Ni el UID ni el correo provienen del navegador.
        if not isinstance(id_token, str) or not 1 <= len(id_token) <= 16384:
            raise FirebaseError(401, _SESSION)
        users = self._identity("lookup", {"idToken": id_token}).get("users")
        if not isinstance(users, list) or len(users) != 1 or not isinstance(users[0], dict):
            raise FirebaseError(401, _SESSION)
        user = users[0]
        uid, email = user.get("localId"), user.get("email")
        if (not isinstance(uid, str) or not _UID.fullmatch(uid) or user.get("disabled")
                or not isinstance(email, str) or not email):
            raise FirebaseError(401, _SESSION)
        return uid, email.lower()

    def _profile(self, id_token):
        uid, email = self._lookup(id_token)
        stored = self._firestore(f"/profiles/{uid}", missing=True)
        fields = (stored or {}).get("fields", {})
        name = fields.get("name", {}).get("stringValue")
        if (not name or fields.get("uid", {}).get("stringValue") != uid
                or fields.get("email", {}).get("stringValue") != email):
            raise FirebaseError(403, "El perfil está incompleto. Vuelve a registrarte con los mismos datos.")
        result = {"uid": uid, "email": email, "name": name}
        if "profession" in fields:
            result["profession"] = fields["profession"].get("stringValue", "")
        if "saved" in fields:
            result["saved"] = [v["stringValue"] for v in fields["saved"].get("arrayValue", {}).get("values", [])
                               if _JOB.fullmatch(v.get("stringValue", ""))]
        return result

    def bookmark(self, id_token, job, save):
        uid = self._profile(id_token)["uid"]
        operation = "appendMissingElements" if save else "removeAllFromArray"
        self._firestore(":commit", {"writes": [{"transform": {
            "document": f"{self._root}/profiles/{uid}",
            "fieldTransforms": [{"fieldPath": "saved", operation: {"values": [{"stringValue": job}]}}],
        }, "currentDocument": {"exists": True}}]})

    def _session(self, data):
        token = data.get("idToken") or data.get("id_token")
        refresh = data.get("refreshToken") or data.get("refresh_token")
        lifetime = str(data.get("expiresIn") or data.get("expires_in"))
        if not token or not refresh or not re.fullmatch(r"[1-9][0-9]{0,4}", lifetime):
            raise FirebaseError(503, _UNAVAILABLE)
        return {**self._profile(token), "idToken": token, "refreshToken": refresh,
                "expiresIn": int(lifetime)}

    def register(self, email, password, name, document, profession=""):
        data = _credentials(email, password, registering=True)
        name = " ".join(name.split()) if isinstance(name, str) else ""
        if (not 2 <= len(name) <= 100 or sum(c.isalpha() for c in name) < 2
                or not all(c.isalpha() or c in " '-’" for c in name)):
            raise FirebaseError(400, "Revisa tu nombre completo.")
        number = re.sub(r"[. ]", "", document) if isinstance(document, str) else ""
        if not re.fullmatch(r"[1-9][0-9]{4,9}", number):
            raise FirebaseError(400, "Revisa el número de cédula.")
        digest = hmac.new(self._secret, b"camello:cc:v1:" + number.encode(), hashlib.sha256).hexdigest()
        reservation = f"/documentsByHash/{digest}"
        self._check_project()
        # Comprobación previa de cortesía. Solo el commit atómico decide la unicidad.
        if self._firestore(reservation, missing=True) is not None:
            raise FirebaseError(409, _CONFLICT)
        try:
            auth = self._identity("signUp", data)
        except FirebaseError as exc:
            if exc.status != 409:
                raise
            # Permite completar un alta interrumpida entre Authentication y Firestore.
            # Nunca se borra una cuenta ni se reemplaza un perfil existente.
            try:
                auth = self._identity("signInWithPassword", data)
            except FirebaseError as retry_error:
                if retry_error.status == 401:
                    raise FirebaseError(409, _CONFLICT) from None
                raise
        uid, confirmed = self._lookup(auth.get("idToken"))
        if confirmed != data["email"]:
            raise FirebaseError(401, _SESSION)
        writes = [
            {"update": {"name": f"{self._root}/profiles/{uid}",
                        "fields": _fields(uid=uid, email=confirmed, name=name, **({"profession": profession} if profession else {}))},
             "currentDocument": {"exists": False}},
            {"update": {"name": self._root + reservation, "fields": _fields(uid=uid)},
             "currentDocument": {"exists": False}},
        ]
        self._firestore(":commit", {"writes": writes})
        return self._session(auth)

    def login(self, email, password):
        return self._session(self._identity("signInWithPassword", _credentials(email, password)))

    def refresh(self, refresh_token):
        if not isinstance(refresh_token, str) or not 1 <= len(refresh_token) <= 16384:
            raise FirebaseError(401, _SESSION)
        self._check_project()
        return self._session(_request(f"{_REFRESH}?key={self._key}", {
            "grant_type": "refresh_token", "refresh_token": refresh_token,
        }, form=True))

    def record(self, id_token, job_id):
        if not isinstance(job_id, str) or not _JOB.fullmatch(job_id):
            raise FirebaseError(400, "El identificador de la vacante no es válido.")
        uid = self._profile(id_token)["uid"]
        self._firestore(":commit", {"writes": [{
            "update": {"name": f"{self._root}/profiles/{uid}/views/{job_id}",
                       "fields": _fields(jobId=job_id)},
            "updateMask": {"fieldPaths": ["jobId"]},
            "updateTransforms": [
                {"fieldPath": "viewedAt", "setToServerValue": "REQUEST_TIME"},
                {"fieldPath": "count", "increment": {"integerValue": "1"}},
            ],
        }]})

    def history(self, id_token):
        uid = self._profile(id_token)["uid"]
        path = f"/profiles/{uid}/views"
        page = self._firestore(path + "?pageSize=100&orderBy=viewedAt%20desc")
        result = []
        for doc in page.get("documents", [])[:100]:
            fields = doc.get("fields", {})
            job = fields.get("jobId", {}).get("stringValue")
            viewed = fields.get("viewedAt", {}).get("timestampValue")
            if (isinstance(job, str) and _JOB.fullmatch(job) and isinstance(viewed, str)
                    and doc.get("name") == f"{self._root}{path}/{job}"):
                result.append({"id": job, "viewedAt": viewed})
        return result
