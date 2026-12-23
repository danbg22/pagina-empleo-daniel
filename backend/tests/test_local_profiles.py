"""Perfiles de prueba en SQLite temporal, sin conexiones de red."""

from concurrent.futures import ThreadPoolExecutor
from contextlib import closing
from datetime import datetime, timedelta
import hashlib
import hmac
import os
from pathlib import Path
import sqlite3
import stat
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from backend import local_profiles as local
from backend.firebase_auth import FirebaseError

SECRET = b"z" * 32
EMAIL = "ejemplo@example.invalid"
PASSWORD = "contraseña sintética de pruebas"
NAME = "María O’Neill"
JOB = "a" * 24


class ValidatorsTest(unittest.TestCase):
    def test_consistent_normalization_for_local_and_cloud(self):
        self.assertEqual(
            local.normalize("  " + EMAIL.upper(), PASSWORD, "  María   O’Neill "),
            (EMAIL, NAME),
        )

    def test_validation_precedes_password_derivation(self):
        for args in (
            (None, PASSWORD, NAME), (EMAIL, "corta", NAME),
            (EMAIL, PASSWORD, "12"), (EMAIL, PASSWORD, "---"),
        ):
            with self.assertRaises(FirebaseError) as raised:
                local.normalize(*args)
            self.assertEqual(raised.exception.status, 400)

    def test_scrypt_with_random_salt_and_fixed_cost(self):
        with patch.object(hashlib, "scrypt", wraps=hashlib.scrypt) as derive:
            first = local.hash_password(PASSWORD)
            second = local.hash_password(PASSWORD)
            self.assertNotEqual(first, second)
            self.assertTrue(local.verify_password(PASSWORD, first))
            self.assertFalse(local.verify_password("incorrecta", second))
            self.assertFalse(local.verify_password(PASSWORD, "formato-incorrecto"))
            self.assertEqual(derive.call_count, 5)
            for call in derive.call_args_list:
                self.assertEqual(call.kwargs["n"], 2**17)
                self.assertEqual(call.kwargs["r"], 8)
                self.assertEqual(call.kwargs["p"], 1)
                self.assertEqual(call.kwargs["maxmem"], 256 * 1024**2)
                self.assertEqual(len(call.kwargs["salt"]), 16)


class LocalProfilesTest(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.path = Path(temp.name) / "camello" / "profiles.sqlite3"
        self.store = local.LocalProfiles(self.path, SECRET)

    def test_registration_with_legacy_required_column(self):
        first = self.store.register(EMAIL, PASSWORD, NAME)
        with closing(sqlite3.connect(self.path)) as db, db:
            db.execute("ALTER TABLE profiles ADD COLUMN document_hash TEXT NOT NULL DEFAULT 'legacy'")
            db.execute("CREATE UNIQUE INDEX legacy_unique ON profiles(document_hash)")
        store = local.LocalProfiles(self.path, SECRET)
        store.register("otra@example.invalid", PASSWORD, NAME)
        self.assertEqual(store.login(EMAIL, PASSWORD)["uid"], first["uid"])
        with closing(sqlite3.connect(self.path)) as db:
            self.assertEqual(db.execute("SELECT document_hash FROM profiles WHERE uid=?", (first["uid"],)).fetchone(), ("legacy",))

    def test_bookmarks_and_profession_by_account(self):
        first = self.store.register(EMAIL, PASSWORD, NAME, "Abogada")
        self.store.register("otro@example.invalid", PASSWORD, NAME)
        self.store.bookmark(first["uid"], JOB, True)
        self.store.bookmark(first["uid"], JOB, True)
        store = local.LocalProfiles(self.path, SECRET)
        self.assertEqual(store.login(EMAIL, PASSWORD), first | {"saved": [JOB]})
        self.assertEqual(store.login("otro@example.invalid", PASSWORD)["saved"], [])
        store.bookmark(first["uid"], JOB, False)
        self.assertEqual(store.login(EMAIL, PASSWORD)["saved"], [])

    def test_private_file_and_login_after_restart(self):
        if os.name == "posix":
            self.assertEqual(stat.S_IMODE(self.path.stat().st_mode), 0o600)
        user = self.store.register(EMAIL, PASSWORD, NAME)
        self.assertEqual(set(user), {"uid", "idToken", "name", "email", "profession", "saved"})
        self.assertEqual(user["idToken"], user["uid"])
        self.assertEqual(user["name"], NAME)
        self.assertEqual(local.LocalProfiles(self.path, SECRET).login(EMAIL.upper(), PASSWORD), user)
        data = self.path.read_bytes()
        for private in (PASSWORD.encode(), EMAIL.encode(), SECRET):
            self.assertNotIn(private, data)
        self.assertIn(hmac.new(SECRET, b"camello:email:v1:" + EMAIL.encode(), hashlib.sha256).hexdigest().encode(), data)

    def test_invalid_login_same_response_for_absent_or_existing_account(self):
        self.store.register(EMAIL, PASSWORD, NAME)
        messages = []
        for email in (EMAIL, "ausente@example.invalid"):
            with self.assertRaises(FirebaseError) as raised:
                self.store.login(email, "contraseña equivocada")
            self.assertEqual(raised.exception.status, 401)
            self.assertNotIn(email, str(raised.exception))
            messages.append(str(raised.exception))
        self.assertEqual(len(set(messages)), 1)

    @patch.object(local, "hash_password", return_value="resultado-simulado")
    def test_duplicate_email_cannot_leave_partial_profile(self, _):
        self.store.register(EMAIL, PASSWORD, NAME)
        other = "otra@example.invalid"
        with self.assertRaises(FirebaseError) as raised:
            self.store.register(EMAIL.upper(), PASSWORD, NAME)
        self.assertEqual(raised.exception.status, 409)
        registered = self.store.register(other, PASSWORD, NAME)
        self.assertEqual(registered["email"], other)

    @patch.object(local, "hash_password", return_value="resultado-simulado")
    def test_only_one_concurrent_registration_can_reserve_email(self, _):
        def signup(number):
            try:
                self.store.register(EMAIL, PASSWORD, NAME)
                return 201
            except FirebaseError as exc:
                return exc.status

        with ThreadPoolExecutor(max_workers=4) as pool:
            self.assertEqual(sorted(pool.map(signup, range(4))), [201, 409, 409, 409])

    @patch.object(local, "hash_password", return_value="resultado-simulado")
    @patch.object(local, "datetime", wraps=datetime)
    def test_history_is_unique_isolated_and_limited_to_the_last_hundred(self, clock, _):
        # El reloj de Windows puede devolver la misma hora en escrituras consecutivas.
        clock.now.return_value = datetime.fromisoformat("2026-01-01T12:00:00+00:00")
        uid = self.store.register(EMAIL, PASSWORD, NAME)["idToken"]
        other = self.store.register("otra@example.invalid", PASSWORD, NAME)["idToken"]
        self.assertNotEqual(uid, other)
        self.store.record(other, JOB)
        for i in range(101):
            self.store.record(uid, f"{i:024x}")
        self.store.record(uid, f"{2:024x}")
        history = self.store.history(uid)
        self.assertEqual(len(history), 100)
        self.assertEqual(len({row["id"] for row in history}), 100)
        self.assertNotIn("0" * 24, {row["id"] for row in history})
        self.assertEqual(history[0]["id"], f"{2:024x}")
        self.assertEqual(history[1]["id"], f"{100:024x}")
        stamp = datetime.fromisoformat(history[0]["viewedAt"].replace("Z", "+00:00"))
        self.assertEqual(stamp.utcoffset(), timedelta(0))
        self.assertEqual([row["id"] for row in self.store.history(other)], [JOB])
        with closing(sqlite3.connect(self.path)) as db:
            self.assertEqual(db.execute("SELECT COUNT(*) FROM views WHERE uid=?", (uid,)).fetchone()[0], 100)

    def test_invalid_session_and_job_are_rejected(self):
        for uid in (None, "../ruta", "b" * 32):
            with self.assertRaises(FirebaseError) as raised:
                self.store.record(uid, JOB)
            self.assertEqual(raised.exception.status, 401)
            with self.assertRaises(FirebaseError) as raised:
                self.store.history(uid)
            self.assertEqual(raised.exception.status, 401)
        with self.assertRaises(FirebaseError) as raised:
            self.store.record("b" * 32, "../otro")
        self.assertEqual(raised.exception.status, 400)

    def test_missing_or_changed_secret_and_insecure_locations(self):
        for secret in (b"", b"y" * 32):
            with self.assertRaises(FirebaseError) as raised:
                local.LocalProfiles(self.path, secret)
            self.assertEqual(raised.exception.status, 503)
        with self.assertRaises(FirebaseError):
            local.LocalProfiles(local._ROOT / "local.sqlite3", SECRET)
        if os.name == "posix":
            link = self.path.with_name("link")
            link.symlink_to(self.path)
            with self.assertRaises(FirebaseError):
                local.LocalProfiles(link, SECRET)
