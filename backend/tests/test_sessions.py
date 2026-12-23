"""Pruebas de sesiones con HTTP sobre loopback y almacenamiento simulado."""

from http.client import HTTPConnection
from http.cookies import SimpleCookie
from http.server import ThreadingHTTPServer
import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Thread
import unittest
from unittest.mock import Mock, patch

from backend import profiles, server

JOB = "a" * 24
OTHER = "b" * 24
LOGIN = {"email": "maria@example.invalid", "password": "contraseña de prueba"}
REGISTER = LOGIN | {"name": "María Gómez", "consent": True}


def private_user(*args):
    return {"uid": "usuario1", "name": REGISTER["name"], "email": LOGIN["email"],
            "idToken": "token-privado", "refreshToken": "renovacion-privada", "expiresIn": 3600}


class SessionHttpTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # Solo se inicia el manejador HTTP. No se carga el catálogo ni la configuración real.
        cls.http = ThreadingHTTPServer(("127.0.0.1", 0), server.Handler)
        cls.thread = Thread(target=cls.http.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls):
        cls.http.shutdown()
        cls.thread.join(timeout=2)
        cls.http.server_close()

    def setUp(self):
        self.store = Mock()
        self.store.register.side_effect = private_user
        self.store.login.side_effect = private_user
        self.store.history.return_value = [{"id": OTHER}, {"id": JOB}]
        self.http.sessions = profiles.Sessions(self.store, "Prueba")

    def request(self, path, data=None, *, cookie=None, headers=None, expected=200):
        method = "GET" if data is None else "POST"
        body = data if isinstance(data, bytes) or data is None else json.dumps(data).encode()
        values = {"Host": "camello.example.invalid", "Content-Type": "application/json",
                  "Sec-Fetch-Site": "same-origin", "X-Camello": "1"}
        if cookie is not None:
            values["Cookie"] = cookie
        values.update(headers or {})
        connection = HTTPConnection(*self.http.server_address, timeout=3)
        try:
            connection.request(method, "/api/" + path, body=body, headers=values)
            response = connection.getresponse()
            raw = response.read()
            self.assertEqual(response.status, expected, raw)
            self.assertEqual(response.getheader("Cache-Control"), "no-store")
            self.assertEqual(response.getheader("Cross-Origin-Opener-Policy"), "same-origin")
            self.assertIn("frame-src 'none'", response.getheader("Content-Security-Policy"))
            self.assertIsNone(response.getheader("Access-Control-Allow-Origin"))
            for forbidden in ("token-privado", "renovacion-privada", LOGIN["password"]):
                self.assertNotIn(forbidden, raw.decode())
            return json.loads(raw), response.getheader("Set-Cookie")
        finally:
            connection.close()

    def test_local_bookmark_survives_logout_and_can_be_removed(self):
        with TemporaryDirectory() as directory:
            database = profiles.LocalProfiles(Path(directory) / "qa.sqlite3", os.urandom(32))
            self.http.sessions = profiles.Sessions(database, "Local")
            data, cookie = self.request("register", REGISTER | {"profession": "  Analista de datos  "})
            self.assertEqual(data["user"]["profession"], "Analista de datos")
            bookmark = {"uid": data["user"]["uid"], "id": JOB, "save": True}
            self.request("bookmark", bookmark, cookie=cookie)
            self.request("logout", {}, cookie=cookie)
            self.request("bookmark", bookmark, cookie=cookie, expected=401)
            data, cookie = self.request("login", LOGIN)
            self.assertEqual(data["user"]["saved"], [JOB])
            self.assertEqual(data["user"]["profession"], "Analista de datos")
            self.request("bookmark", bookmark | {"save": False}, cookie=cookie)
            self.assertEqual(self.request("session", cookie=cookie)[0]["user"]["saved"], [])

    def test_two_local_accounts_keep_distinct_history_and_bookmarks(self):
        with TemporaryDirectory() as directory:
            store = profiles.LocalProfiles(Path(directory) / "accounts.sqlite3", os.urandom(32))
            self.http.sessions = profiles.Sessions(store, "Local")
            first, a = self.request("register", REGISTER | {"profession": "Ingeniera de sistemas"})
            second, b = self.request("register", REGISTER | {"email": "otra@example.invalid"})
            job = {"uid": first["user"]["uid"], "id": JOB}
            self.request("view", job, cookie=a)
            self.request("bookmark", job | {"save": True}, cookie=a)
            self.request("view", job, cookie=b, expected=400)
            self.request("bookmark", job | {"save": True}, cookie=b, expected=400)
            self.assertEqual(self.request("session", cookie=b)[0], second)
            self.request("logout", {}, cookie=b)
            other, _ = self.request("login", LOGIN | {"email": "otra@example.invalid"})
            self.assertEqual(other["user"]["saved"], [])
            self.assertEqual(other["user"]["views"], [])
            current = self.request("session", cookie=a)[0]["user"]
            self.assertEqual(current["saved"], [JOB])
            self.assertEqual(current["views"], [JOB])

    def test_local_reset_is_single_use_and_revokes_existing_sessions(self):
        with TemporaryDirectory() as directory:
            store = profiles.LocalProfiles(Path(directory) / "qa.sqlite3", os.urandom(32))
            self.http.sessions = profiles.Sessions(store, "Local")
            user, cookie = self.request("register", REGISTER)
            _, other = self.request("login", LOGIN)
            code = store.issue_reset(LOGIN["email"])
            values = dict(email=LOGIN["email"], password="una clave diferente", code=code)
            self.request("recover", values | {"email": "otro@example.invalid"}, expected=400)
            self.request("recover", values | {"password": "corta"}, expected=400)
            self.request("recover", values)
            self.request("recover", values, expected=400)
            for previous in (cookie, other):
                self.assertIsNone(self.request("session", cookie=previous)[0]["user"])
            self.request("login", LOGIN, expected=401)
            new, _ = self.request("login", {"email": values["email"], "password": values["password"]})
            self.assertEqual(new["user"]["uid"], user["user"]["uid"])
            expired = store.issue_reset(values["email"])
            with patch("backend.local_profiles.time.time", return_value=10**10):
                self.request("recover", values | {"code": expired}, expected=400)

    def test_firebase_reset_does_not_open_session_or_expose_result(self):
        self.http.sessions = profiles.Sessions(self.store, "Firebase Auth")
        self.store.request_reset.return_value = {"email": "oculto"}
        self.request("recover", {"email": "incorrecto"}, expected=400)
        self.assertEqual(self.request("recover", {"email": LOGIN["email"]}), ({}, None))
        self.store.request_reset.assert_called_once_with(LOGIN["email"])

    def test_bookmarks_require_matching_session(self):
        data = {"id": JOB, "uid": "usuario1", "save": True}
        self.request("bookmark", data, expected=401)
        _, cookie = self.request("register", REGISTER | {"profession": "Analista de datos"})
        self.request("bookmark", data | {"uid": "otro"}, cookie=cookie, expected=400)
        self.request("bookmark", data | {"save": 1}, cookie=cookie, expected=400)
        self.request("bookmark", data, cookie=cookie)
        self.store.bookmark.assert_called_once_with("token-privado", JOB, True)
        self.assertEqual(self.request("session", cookie=cookie)[0]["user"]["saved"], [JOB])
        self.request("bookmark", data | {"save": False}, cookie=cookie)
        self.assertEqual(self.request("session", cookie=cookie)[0]["user"]["saved"], [])

    def test_registration_requires_explicit_consent(self):
        for consent in (None, False, 1, "true"):
            with self.subTest(consent=consent):
                self.request("register", REGISTER | {"consent": consent}, expected=400)
        self.store.register.assert_not_called()
        data, cookie = self.request("register", REGISTER)
        self.store.register.assert_called_once_with(
            LOGIN["email"], LOGIN["password"], REGISTER["name"], "")
        self.assertEqual(set(data["user"]), {"uid", "email", "name", "views"})
        self.assertEqual(data["user"]["views"], [])
        self.assertIsNotNone(cookie)

    def test_profession_accepts_long_titles_and_rejects_control_characters(self):
        for invalid in (["Analista"], "A" * 257, "Analista\x00 de datos", "Técnico\u202e"):
            self.request("register", REGISTER | {"profession": invalid}, expected=400)
        self.store.register.assert_not_called()
        self.request("register", REGISTER | {"profession": "A" * 256})
        self.store.register.assert_called_once_with(
            LOGIN["email"], LOGIN["password"], REGISTER["name"], "A" * 256)

    def test_login_rotates_opaque_secure_cookie_then_logout_revokes_it(self):
        data, header = self.request("login", LOGIN)
        self.assertEqual(data["user"]["views"], [OTHER, JOB])
        cookie = SimpleCookie(header)["camello_session"]
        self.assertTrue(cookie["httponly"])
        self.assertTrue(cookie["secure"])
        self.assertEqual(cookie["samesite"], "Strict")
        self.assertEqual(cookie["path"], "/")
        self.assertFalse(cookie["domain"])
        self.assertGreaterEqual(len(cookie.value), 40)
        self.assertNotIn(cookie.value, str(data))
        self.assertNotIn("refreshToken", self.http.sessions.get(cookie.value))
        previous = header.split(";")[0]
        _, updated = self.request("login", LOGIN, cookie=previous)
        current = updated.split(";")[0]
        self.assertNotEqual(previous, current)
        self.assertIsNone(self.request("session", cookie=previous)[0]["user"])
        self.assertEqual(self.request("session", cookie=current)[0], data)
        _, cleared = self.request("logout", {}, cookie=current)
        self.assertEqual(SimpleCookie(cleared)["camello_session"]["max-age"], "0")
        self.assertIsNone(self.request("session", cookie=current)[0]["user"])
        self.request("view", {"id": JOB}, cookie=current, expected=401)
        self.store.record.assert_not_called()

    def test_views_use_current_user_and_reorder_known_ids_without_duplicates(self):
        _, header = self.request("login", LOGIN)
        session = header.split(";")[0]
        for data in ({"id": JOB}, {"id": JOB, "uid": "ajeno"}):
            self.request("view", data, cookie=session, expected=400)
        self.store.record.assert_not_called()
        self.request("view", {"id": JOB, "uid": "usuario1", "idToken": "ajeno"}, cookie=session)
        self.store.record.assert_called_once_with("token-privado", JOB)
        self.assertEqual(self.request("session", cookie=session)[0]["user"]["views"], [JOB, OTHER])
        for job in ("../otro", JOB + "0", JOB.upper(), None):
            self.request("view", {"id": job, "uid": "usuario1"}, cookie=session, expected=400)
        self.assertEqual(self.store.record.call_count, 1)
        self.assertIsNone(self.request("session")[0]["user"])
        self.assertIsNone(self.request("session", cookie="camello_session=desconocida")[0]["user"])

    def test_failed_click_preserves_history_and_hides_error_details(self):
        data, header = self.request("login", LOGIN)
        session = header.split(";")[0]
        self.store.record.side_effect = RuntimeError("token-privado")
        self.request("view", {"id": JOB, "uid": "usuario1"}, cookie=session, expected=503)
        self.assertEqual(self.request("session", cookie=session)[0], data)

    def test_provider_revocation_removes_cached_session(self):
        for status in (401, 403):
            _, header = self.request("login", LOGIN)
            session = header.split(";")[0]
            self.store.record.side_effect = profiles.FirebaseError(status, "Sesión no válida.")
            self.request("view", {"id": JOB, "uid": "usuario1"}, cookie=session, expected=status)
            self.assertIsNone(self.request("session", cookie=session)[0]["user"])

    def test_exact_origin_and_secure_cookie_exceptions_for_loopback(self):
        for origin in ("null", "https://otro.example.invalid", "http://camello.example.invalid",
                       "https://camello.example.invalid:8090"):
            self.request("login", LOGIN, headers={"Origin": origin}, expected=403)
            self.request("session", headers={"Origin": origin}, expected=403)
        self.request("session", headers={"Sec-Fetch-Site": "same-site"}, expected=403)
        self.store.login.assert_not_called()
        for host in ("localhost:8090", "127.0.0.1:8090", "[::1]:8090"):
            _, cookie = self.request("login", LOGIN, headers={"Host": host, "Origin": "http://" + host})
            self.assertFalse(SimpleCookie(cookie)["camello_session"]["secure"])
        _, cookie = self.request("login", LOGIN, headers={"Origin": "https://camello.example.invalid"})
        self.assertTrue(SimpleCookie(cookie)["camello_session"]["secure"])

    def test_rejects_cross_site_state_changes_and_unexpected_formats(self):
        for headers in ({"Sec-Fetch-Site": "cross-site"}, {"Sec-Fetch-Site": "same-site"},
                        {"X-Camello": ""}, {"Content-Type": "text/plain"}):
            self.request("login", LOGIN, headers=headers, expected=403)
        self.request("session", headers={"Sec-Fetch-Site": "cross-site"}, expected=403)
        self.request("login", b"{", expected=400)
        self.request("login", [], expected=400)
        self.request("login", b"x" * 4097, expected=413)
        self.request("login", b"", expected=413)
        self.request("otra", {}, expected=404)
        self.store.login.assert_not_called()

    def test_provider_errors_return_no_session(self):
        self.store.login.side_effect = profiles.FirebaseError(401, "Revisa los datos.")
        body, cookie = self.request("login", LOGIN, expected=401)
        self.assertEqual(body, {"message": "Revisa los datos."})
        self.assertIsNone(cookie)
        self.assertIsNone(self.request("session")[0]["user"])

    @patch.object(profiles, "time")
    def test_session_never_outlives_its_credentials(self, clock):
        clock.monotonic.return_value = 100
        _, header = self.request("login", LOGIN)
        clock.monotonic.return_value = 3701
        cookie = header.split(";")[0]
        self.assertIsNone(self.request("session", cookie=cookie)[0]["user"])
        self.request("view", {"id": JOB}, cookie=cookie, expected=401)
        self.store.record.assert_not_called()

    @patch.object(profiles, "time")
    def test_registration_and_login_share_a_rate_limit_that_recovers(self, clock):
        clock.monotonic.return_value = 100
        self.store.login.side_effect = profiles.FirebaseError(401, "Revisa los datos.")
        for _ in range(12):
            self.request("login", LOGIN, expected=401)
        self.request("register", REGISTER, expected=429)
        self.store.register.assert_not_called()
        clock.monotonic.return_value += 61
        self.request("register", REGISTER)
        self.store.register.assert_called_once()


class ProfileSelectionTest(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        for mock in (patch.object(profiles, "HOME", self.home), patch.dict(os.environ, {}, clear=True)):
            mock.start()
            self.addCleanup(mock.stop)

    @patch.object(profiles, "LocalProfiles")
    def test_local_secret_is_private_and_stable_across_restarts(self, local):
        _, mode = profiles.load_profiles()
        self.assertEqual(mode, "Local")
        secret = (self.home / "pepper").read_bytes()
        self.assertGreaterEqual(len(secret), 32)
        if os.name == "posix":
            self.assertEqual((self.home / "pepper").stat().st_mode & 0o077, 0)
        profiles.load_profiles()
        self.assertEqual(local.call_args.args[1], secret)

    @patch.object(profiles, "FirestoreProfiles")
    def test_firestore_never_creates_a_new_secret_silently(self, firestore):
        os.environ["CAMELLO_FIRESTORE_PROJECT"] = "camello-pruebas"
        with self.assertRaises(RuntimeError):
            profiles.load_profiles()
        firestore.assert_not_called()
        os.environ["CAMELLO_PROFILE_SECRET"] = "x" * 32
        _, mode = profiles.load_profiles()
        self.assertEqual(mode, "Firestore")
        firestore.assert_called_once_with("camello-pruebas", b"x" * 32)

    @patch.object(profiles.FirebaseAuth, "from_env")
    def test_explicit_auth_mode_uses_its_own_adapter(self, factory):
        os.environ["CAMELLO_FIREBASE_PROJECT_ID"] = "camello-pruebas"
        self.assertEqual(profiles.load_profiles(), (factory.return_value, "Firebase Auth"))
        factory.assert_called_once_with()


class FirestoreBridgeTest(unittest.TestCase):
    def setUp(self):
        patches = (
            patch.object(profiles.subprocess, "run"),
            patch.object(profiles.shutil, "which", return_value="/opt/mock/bin/node"),
            patch.object(profiles.Path, "home", return_value=Path("/camello-inexistente")),
            patch.dict(os.environ, {"CAMELLO_PROFILE_SECRET": "x" * 32, "GITHUB_TOKEN": "privado"}, clear=True),
        )
        self.run, *_ = [item.start() for item in patches]
        for item in patches:
            self.addCleanup(item.stop)
        self.provider = profiles.FirestoreProfiles("camello-pruebas", b"x" * 32)

    @patch.object(profiles, "hash_password", return_value="verificador")
    def test_registration_sends_verifier_without_document_to_bridge(self, _):
        self.run.return_value.stdout = '{"value":{}}'
        user = self.provider.register(LOGIN["email"], LOGIN["password"], REGISTER["name"])
        options = self.run.call_args.kwargs
        self.assertNotIn("GITHUB_TOKEN", options["env"])
        self.assertNotIn("CAMELLO_PROFILE_SECRET", options["env"])
        body = json.loads(options["input"])
        self.assertEqual(body["action"], "register")
        self.assertEqual(body["uid"], user["uid"])
        self.assertNotIn("digest", body["data"])
        self.assertEqual(body["data"]["verifier"], "verificador")
        self.assertNotIn("document", body["data"])
        self.assertNotIn(LOGIN["password"], str(body))

    @patch.object(profiles, "verify_password", return_value=False)
    def test_wrong_short_password_is_indistinguishable_for_unknown_email(self, verify):
        errors = []
        for value in ({"status": 404}, {"value": {"name": "María", "verifier": "ejemplo"}}):
            self.run.return_value.stdout = json.dumps(value)
            with self.assertRaises(profiles.FirebaseError) as error:
                self.provider.login(LOGIN["email"], "corta")
            errors.append((error.exception.status, error.exception.message))
        self.assertEqual(errors[0], errors[1])
        self.assertEqual(errors[0][0], 401)
        self.assertEqual(verify.call_count, 2)

    def test_duplicate_and_unavailable_storage_return_distinct_sanitized_errors(self):
        for output, expected in (('{"status":409}', 409), ("contenido privado", 503)):
            self.run.return_value.stdout = output
            with self.assertRaises(profiles.FirebaseError) as error:
                self.provider.call("register", "1" * 64)
            self.assertEqual(error.exception.status, expected)
            self.assertNotIn("privado", error.exception.message)


if __name__ == "__main__":
    unittest.main()
