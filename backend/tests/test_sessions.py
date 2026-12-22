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
REGISTER = LOGIN | {"document": "12345678", "name": "María Gómez", "consent": True}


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
            self.assertIsNone(response.getheader("Access-Control-Allow-Origin"))
            for forbidden in ("token-privado", "renovacion-privada", REGISTER["document"], LOGIN["password"]):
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
            LOGIN["email"], LOGIN["password"], REGISTER["name"], REGISTER["document"])
        self.assertEqual(set(data["user"]), {"uid", "email", "name", "views"})
        self.assertEqual(data["user"]["views"], [])
        self.assertIsNotNone(cookie)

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
        self.request("view", {"id": JOB, "uid": "ajeno", "idToken": "ajeno"}, cookie=session)
        self.store.record.assert_called_once_with("token-privado", JOB)
        self.assertEqual(self.request("session", cookie=session)[0]["user"]["views"], [JOB, OTHER])
        for job in ("../otro", JOB + "0", JOB.upper(), None):
            self.request("view", {"id": job}, cookie=session, expected=400)
        self.assertEqual(self.store.record.call_count, 1)
        self.assertIsNone(self.request("session")[0]["user"])
        self.assertIsNone(self.request("session", cookie="camello_session=desconocida")[0]["user"])

    def test_failed_click_preserves_history_and_hides_error_details(self):
        data, header = self.request("login", LOGIN)
        session = header.split(";")[0]
        self.store.record.side_effect = RuntimeError("token-privado")
        self.request("view", {"id": JOB}, cookie=session, expected=503)
        self.assertEqual(self.request("session", cookie=session)[0], data)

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
    def test_registration_sends_only_digest_and_verifier_to_bridge(self, _):
        self.run.return_value.stdout = '{"value":{}}'
        user = self.provider.register(LOGIN["email"], LOGIN["password"], REGISTER["name"], REGISTER["document"])
        options = self.run.call_args.kwargs
        self.assertNotIn("GITHUB_TOKEN", options["env"])
        self.assertNotIn("CAMELLO_PROFILE_SECRET", options["env"])
        body = json.loads(options["input"])
        self.assertEqual(body["action"], "register")
        self.assertEqual(body["uid"], user["uid"])
        self.assertRegex(body["data"]["digest"], "^[0-9a-f]{64}$")
        self.assertEqual(body["data"]["verifier"], "verificador")
        self.assertNotIn(REGISTER["document"], str(body))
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
