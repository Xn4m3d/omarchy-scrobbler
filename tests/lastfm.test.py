#!/usr/bin/env python3
import json
import os
import stat
import sys
import tempfile
import unittest
from importlib.machinery import SourceFileLoader
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
lastfm = SourceFileLoader("lastfm", str(ROOT / "bin" / "lastfm")).load_module()


class LastfmHelperTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        os.environ["XDG_CONFIG_HOME"] = str(Path(self.tmp.name) / "config")
        os.environ["XDG_STATE_HOME"] = str(Path(self.tmp.name) / "state")

    def tearDown(self):
        self.tmp.cleanup()

    def test_sign_is_md5_of_sorted_params_plus_secret(self):
        # Documented Last.fm example construction: sort by key, concat key+value, append secret.
        sig = lastfm.sign({"method": "auth.getToken", "api_key": "abc"}, "secret")
        self.assertEqual(len(sig), 32)
        self.assertEqual(sig, lastfm.hashlib.md5(b"api_keyabcmethodauth.getTokensecret").hexdigest())

    def test_set_keys_writes_0600_and_clears_session(self):
        lastfm.cmd_set_keys(type("A", (), {"api_key": "k" * 32, "api_secret": "s" * 32})())
        path = lastfm.config_path()
        self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
        cfg = lastfm.load_config()
        self.assertEqual(cfg["apiKey"], "k" * 32)
        self.assertEqual(cfg["sessionKey"], "")

    def test_enqueue_and_flush_empty_networkless(self):
        code = lastfm.cmd_enqueue(type("A", (), {"json": json.dumps({"artist": "A", "track": "T", "timestamp": 1})})())
        self.assertEqual(code, 0)
        self.assertEqual(len(lastfm.load_queue()), 1)
        # flush without keys is a Last.fm call; without keys it still attempts and fails closed.
        # We only assert enqueue persistence here.

    def test_enqueue_rejects_incomplete(self):
        code = lastfm.cmd_enqueue(type("A", (), {"json": json.dumps({"artist": "A"})})())
        self.assertEqual(code, 1)

    def test_status_without_config(self):
        code = lastfm.cmd_status(type("A", (), {})())
        self.assertEqual(code, 0)


if __name__ == "__main__":
    unittest.main()
