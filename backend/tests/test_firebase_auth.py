"""Las pruebas sustituyen Authentication y OAuth. Firestore solo se prueba en loopback."""

import hashlib
import hmac
import io
import json
import os
import secrets
import sys
import unittest
from types import SimpleNamespace
from unittest.mock import Mock, patch
from urllib.error import HTTPError
from urllib.request import ProxyHandler, Request, build_opener

from backend import firebase_auth as fb

PROJECT = "camello-pruebas"
SECRET = b"x" * 32
KEY = "k" * 39
EMAIL = "persona@example.invalid"
PASSWORD = "ejemplo para prueba"
USER = {"localId": "usuario1", "email": EMAIL}
AUTH = {"idToken": "sesion", "refreshToken": "renovacion", "expiresIn": "3600"}
PROFILE = {"fields": fb._fields(uid="usuario1", email=EMAIL, name="María Gómez")}
JOB = "a" * 24
CONFIG = {"CAMELLO_FIREBASE_PROJECT_ID": PROJECT, "CAMELLO_FIREBASE_API_KEY": KEY,
          "CAMELLO_PROFILE_SECRET": SECRET.decode()}


class ConfigurationTest(unittest.TestCase):
    def test_optional_without_config_does_not_read_adc(self):
        with patch.dict(os.environ, {}, clear=True), patch.object(fb, "_local_adc") as read:
            self.assertIsNone(fb.FirebaseAuth.from_env())
            os.environ.update(CAMELLO_PROFILE_SECRET=SECRET.decode(), CAMELLO_FIRESTORE_PROJECT=PROJECT)
            self.assertIsNone(fb.FirebaseAuth.from_env())
            read.assert_not_called()

    def test_invalid_or_ambiguous_config_rejected_before_loading_credentials(self):
        for extra in (
            {}, {"CAMELLO_FIREBASE_USE_ADC": "true"},
            {"CAMELLO_FIREBASE_USE_ADC": "1", "CAMELLO_FIREBASE_SERVICE_ACCOUNT": "{}"},
            {"CAMELLO_FIREBASE_USE_ADC": "1", "CAMELLO_FIRESTORE_PROJECT": PROJECT},
            {"CAMELLO_FIREBASE_USE_ADC": "1", "CAMELLO_FIREBASE_PROJECT_ID": "otro"},
            {"CAMELLO_FIREBASE_USE_ADC": "1", "CAMELLO_PROFILE_SECRET": "corta"},
        ):
            with self.subTest(keys=extra.keys()), patch.dict(os.environ, CONFIG | extra, clear=True), \
                    patch.object(fb, "_local_adc") as read, self.assertRaises(fb.FirebaseError) as error:
                fb.FirebaseAuth.from_env()
            read.assert_not_called()
            self.assertEqual(error.exception.status, 503)

    def test_service_account_requires_same_project_and_google_endpoint(self):
        info = {"type": "service_account", "token_uri": fb._OAUTH, "project_id": PROJECT,
                "client_email": f"test@{PROJECT}.iam.gserviceaccount.com",
                "private_key": "solo-pruebas", "private_key_id": "prueba"}
        module = Mock()
        with patch.dict(sys.modules, {"google.oauth2.service_account": module}):
            for key, value in (("project_id", "otro"), ("type", "authorized_user"),
                               ("client_email", "otro@otro.iam.gserviceaccount.com"),
                               ("token_uri", "https://example.invalid/oauth")):
                with self.assertRaises(fb.FirebaseError):
                    fb._service_account(json.dumps(info | {key: value}), PROJECT)
            module.Credentials.from_service_account_info.assert_not_called()
            with patch.dict(os.environ, CONFIG | {"CAMELLO_FIREBASE_SERVICE_ACCOUNT": json.dumps(info)},
                            clear=True):
                self.assertIsInstance(fb.FirebaseAuth.from_env(), fb.FirebaseAuth)
            module.Credentials.from_service_account_info.assert_called_once()

    def test_local_user_adc_requires_matching_quota_project(self):
        info = {"type": "authorized_user", "client_id": "id", "client_secret": "secret",
                "refresh_token": "renovar", "quota_project_id": PROJECT}
        module = Mock()
        adc = module.Credentials.from_authorized_user_info.return_value
        adc.valid, adc.token, adc.quota_project_id = True, "prueba", PROJECT
        with patch.dict(os.environ, CONFIG | {"CAMELLO_FIREBASE_USE_ADC": "1"}, clear=True), \
                patch.object(fb.Path, "home", return_value=fb.Path("/camello-pruebas")), \
                patch.dict(sys.modules, {"google.oauth2.credentials": module}), \
                patch.object(fb.Path, "read_text") as read, patch.object(fb, "_request") as call:
            for extra in ({"type": "service_account"}, {"quota_project_id": "otro"}):
                read.return_value = json.dumps(info | extra)
                with self.assertRaises(fb.FirebaseError):
                    fb.FirebaseAuth.from_env()
            read.return_value = json.dumps(info)
            fb.FirebaseAuth.from_env()._firestore("/profiles/test")
            self.assertEqual(call.call_args.kwargs["quota_project"], PROJECT)


class FirebaseAuthTest(unittest.TestCase):
    def setUp(self):
        self.provider = fb.FirebaseAuth(PROJECT, KEY, SECRET,
                                        SimpleNamespace(valid=True, token="iam", quota_project_id=None))
        self.config = {"projectId": PROJECT}
        self.lookup = {"users": [USER]}
        transport = patch.object(fb, "_request")
        self.call = transport.start()
        self.addCleanup(transport.stop)

    def test_wrong_web_project_stops_before_sending_personal_data(self):
        self.call.return_value = {"projectId": "otro"}
        with self.assertRaises(fb.FirebaseError):
            self.provider.register(EMAIL, PASSWORD, "María", "12345678")
        self.call.assert_called_once_with(f"{fb._AUTH}/projects?key={KEY}")

    def test_invalid_registration_does_not_reach_google(self):
        for args in (("correo", PASSWORD, "María", "12345678"), (EMAIL, "corta", "María", "12345678"),
                     (EMAIL, PASSWORD, "12345678", "12345678"), (EMAIL, PASSWORD, "---", "12345678"),
                     (EMAIL, PASSWORD, "María", "01234567"), (EMAIL, PASSWORD, "María", "12/345")):
            with self.assertRaises(fb.FirebaseError) as error:
                self.provider.register(*args)
            self.assertEqual(error.exception.status, 400)
        self.call.assert_not_called()

    def test_registration_reserves_profile_and_hmac_atomically(self):
        self.call.side_effect = [self.config, None, AUTH, self.lookup, {}, self.lookup, PROFILE]
        data = self.provider.register(EMAIL, PASSWORD, " María   Gómez ", "12.345.678")
        profile, reservation = self.call.call_args_list[4].args[1]["writes"]
        self.assertEqual(profile["update"]["fields"], PROFILE["fields"])
        expected = hmac.new(SECRET, b"camello:cc:v1:12345678", hashlib.sha256).hexdigest()
        self.assertTrue(reservation["update"]["name"].endswith("/documentsByHash/" + expected))
        self.assertEqual(reservation["update"]["fields"], fb._fields(uid="usuario1"))
        for write in (profile, reservation):
            self.assertEqual(write["currentDocument"], {"exists": False})
        for private in ("12345678", "12.345.678", SECRET.decode()):
            self.assertNotIn(private, str(self.call.call_args_list))
        self.assertEqual(set(data), {"uid", "name", "email", "idToken", "refreshToken", "expiresIn"})
        self.assertEqual(data["expiresIn"], 3600)
        self.assertNotIn(PASSWORD, str(profile) + str(reservation) + str(data))

    def test_existing_document_never_triggers_signup(self):
        self.call.side_effect = [self.config, {"name": "reserva"}]
        with self.assertRaises(fb.FirebaseError) as error:
            self.provider.register(EMAIL, PASSWORD, "María Gómez", "12345678")
        self.assertEqual(error.exception.status, 409)
        self.assertEqual(self.call.call_count, 2)

    def test_interrupted_registration_requires_matching_password(self):
        self.call.side_effect = [self.config, None, fb.FirebaseError(409, fb._CONFLICT),
                                 fb.FirebaseError(401, fb._LOGIN)]
        with self.assertRaises(fb.FirebaseError) as error:
            self.provider.register(EMAIL, PASSWORD, "María Gómez", "12345678")
        self.assertEqual(error.exception.status, 409)
        self.assertIn("signInWithPassword", self.call.call_args.args[0])
        self.assertNotIn(":commit", str(self.call.call_args_list))

    def test_login_and_refresh_verify_authenticated_user(self):
        renewal = {"id_token": "segundo", "refresh_token": "nuevo", "expires_in": "3600"}
        self.call.side_effect = [self.config, AUTH, self.lookup, PROFILE, renewal, self.lookup, PROFILE]
        session = self.provider.login(EMAIL.upper(), PASSWORD)
        self.assertEqual(session["uid"], USER["localId"])
        self.assertEqual(session["name"], "María Gómez")
        refreshed = self.provider.refresh(session["refreshToken"])
        self.assertEqual(refreshed["idToken"], "segundo")
        self.assertTrue(self.call.call_args_list[4].kwargs["form"])
        self.assertEqual(self.call.call_args_list[5].args[1], {"idToken": "segundo"})

    def test_rejects_missing_or_different_profile(self):
        self.call.side_effect = [self.config, self.lookup, None, self.lookup,
                                 {"fields": fb._fields(uid="ajeno", email=EMAIL, name="María")}]
        for _ in range(2):
            with self.assertRaises(fb.FirebaseError) as error:
                self.provider.history("sesion")
            self.assertEqual(error.exception.status, 403)

    def test_inactive_user_and_bad_id_cannot_write(self):
        self.call.side_effect = [self.config, {"users": [USER | {"disabled": True}]},
                                 {"users": [USER | {"localId": "../otro"}]}]
        for _ in range(2):
            with self.assertRaises(fb.FirebaseError) as error:
                self.provider.record("sesion", JOB)
            self.assertEqual(error.exception.status, 401)
        self.assertEqual(self.call.call_count, 3)
        for job in ("../otro", "0", None):
            with self.assertRaises(fb.FirebaseError):
                self.provider.record("sesion", job)
        self.assertEqual(self.call.call_count, 3)

    def test_history_returns_only_views_of_this_user(self):
        path = f"{self.provider._root}/profiles/usuario1/views/{JOB}"
        fields = fb._fields(jobId=JOB) | {"viewedAt": {"timestampValue": "2026-12-15T10:00:00Z"}}
        documents = [{"name": name, "fields": fields} for name in [path, path.replace("usuario1", "otro")]]
        self.call.side_effect = [self.config, self.lookup, PROFILE, {"documents": documents}]
        self.assertEqual(self.provider.history("sesion"),
                         [{"id": JOB, "viewedAt": "2026-12-15T10:00:00Z"}])
        self.assertIn("/profiles/usuario1/views?pageSize=100&orderBy=viewedAt%20desc",
                      self.call.call_args.args[0])

    def test_bookmark_updates_only_the_authenticated_profile(self):
        self.call.side_effect = [self.config, self.lookup, PROFILE, {}]
        self.provider.bookmark("sesion", JOB, True)
        write, = self.call.call_args.args[1]["writes"]
        self.assertTrue(write["transform"]["document"].endswith("/profiles/usuario1"))
        operation, = write["transform"]["fieldTransforms"]
        self.assertEqual(operation["appendMissingElements"]["values"], [{"stringValue": JOB}])

    def test_click_increments_one_document_with_server_time(self):
        self.call.side_effect = [self.config, self.lookup, PROFILE, {}]
        self.provider.record("sesion", JOB)
        write, = self.call.call_args.args[1]["writes"]
        self.assertTrue(write["update"]["name"].endswith(f"/profiles/usuario1/views/{JOB}"))
        self.assertEqual(write["updateTransforms"][0]["setToServerValue"], "REQUEST_TIME")
        self.assertEqual(write["updateTransforms"][1]["increment"], {"integerValue": "1"})


class TransportTest(unittest.TestCase):
    def test_remote_errors_are_sanitized(self):
        with patch.object(fb, "build_opener") as opener:
            for status, message, expected in ((400, "EMAIL_EXISTS", 409), (400, "INVALID_PASSWORD", 401),
                                              (429, "retry", 429), (500, "privado", 503)):
                raw = json.dumps({"error": {"message": message}}).encode()
                opener.return_value.open.side_effect = HTTPError("https://example.invalid", status,
                                                                "dato privado", {}, io.BytesIO(raw))
                with self.assertRaises(fb.FirebaseError) as error:
                    fb._request(fb._AUTH + "/accounts:signInWithPassword?key=" + KEY)
                self.assertEqual(error.exception.status, expected)
                self.assertNotIn(message, str(error.exception))
                self.assertNotIn(KEY, str(error.exception))

    def test_refresh_transport_is_bound_to_google_and_never_redirects(self):
        oauth = Mock()
        account = SimpleNamespace(valid=False, token="oauth", quota_project_id=PROJECT)
        account.refresh = lambda request: request(url=fb._OAUTH, method="POST")
        with patch.dict(sys.modules, {"google.auth.transport.requests": oauth}):
            provider = fb.FirebaseAuth(PROJECT, KEY, SECRET, account)
            self.assertEqual(provider._token(), "oauth")
            oauth.Request.return_value.assert_called_once_with(
                url=fb._OAUTH, method="POST", timeout=10, allow_redirects=False)
            account.refresh = lambda request: request(url="https://example.invalid", method="POST")
            with self.assertRaises(fb.FirebaseError):
                provider._token()
            self.assertEqual(oauth.Request.return_value.call_count, 1)


# Habilitación explícita. Ni el host ni el proyecto proceden de credenciales reales.
if os.getenv("FIRESTORE_EMULATOR_HOST") == "127.0.0.1:8188":
    class FirestoreEmulatorTest(unittest.TestCase):
        def test_iam_only_atomic_registration_and_clicks(self):
            endpoint = "http://127.0.0.1:8188/v1"
            uid = secrets.token_hex(8)
            provider = fb.FirebaseAuth("demo-camello", KEY, secrets.token_bytes(32),
                                       SimpleNamespace(valid=True, token="owner", quota_project_id=None))
            provider._checked = True
            user = {"users": [USER | {"localId": uid}]}
            provider._identity = lambda action, data: AUTH if action == "signUp" else user
            original_request = fb._request

            def local(url, *args, **kwargs):
                self.assertTrue(url.startswith(endpoint + "/projects/demo-camello/"))
                return original_request(url, *args, **kwargs)

            with patch.object(fb, "_STORE", endpoint), patch.object(fb, "_request", local), \
                    patch.dict(os.environ, {"no_proxy": "127.0.0.1"}):
                registered = provider.register(EMAIL, PASSWORD, "María Gómez", "12345678")
                self.assertEqual(registered["uid"], uid)
                with self.assertRaises(fb.FirebaseError) as failure:
                    provider.register(EMAIL, PASSWORD, "María Alterada", "98765432")
                self.assertEqual(failure.exception.status, 409)
                digest = hmac.new(provider._secret, b"camello:cc:v1:98765432", hashlib.sha256).hexdigest()
                self.assertIsNone(provider._firestore(f"/documentsByHash/{digest}", missing=True))
                provider.record("sesion", JOB)
                provider.record("sesion", JOB)
                view, = provider.history("sesion")
                self.assertEqual(view["id"], JOB)
                stored = provider._firestore(f"/profiles/{uid}/views/{JOB}")
                self.assertEqual(stored["fields"]["count"]["integerValue"], "2")
                self.assertEqual(provider._profile("sesion")["name"], "María Gómez")
                for target in (f"profiles/{uid}", f"profiles/{uid}/views/{JOB}", f"documentsByHash/{digest}"):
                    for method, payload in (("GET", None), ("PATCH", b'{"fields":{}}')):
                        request = Request(f"{endpoint}/{provider._root}/{target}", payload, method=method,
                                          headers={"Content-Type": "application/json"})
                        with self.assertRaises(HTTPError) as denied:
                            build_opener(ProxyHandler({}), fb._NoRedirect()).open(request, timeout=10)
                        self.assertEqual(denied.exception.code, 403)
                        denied.exception.close()


if __name__ == "__main__":
    unittest.main()
