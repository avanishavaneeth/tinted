#!/usr/bin/env python3
"""notifyDnd preference round-trip through scripts/prefsctl.py (isolated file)."""
import json, os, subprocess, sys, tempfile, unittest
from pathlib import Path

CTL = Path(__file__).resolve().parent.parent / "scripts" / "prefsctl.py"

class NotifyPrefTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.file = Path(self.tmp.name) / "preferences.json"
        self.env = dict(os.environ, IRODORI_PREFS_FILE=str(self.file))

    def tearDown(self):
        self.tmp.cleanup()

    def run_ctl(self, *args, ok=True):
        r = subprocess.run([sys.executable, str(CTL), *args], env=self.env, capture_output=True, text=True)
        if ok:
            self.assertEqual(r.returncode, 0, r.stderr)
        return r

    def data(self):
        return json.loads(self.file.read_text())

    def test_default(self):
        self.assertEqual(self.run_ctl("get", "notifyDnd").stdout.strip(), "false")

    def test_toggle_and_reset(self):
        self.run_ctl("set", "notifyDnd", "true")
        self.assertIs(self.data()["notifyDnd"], True)
        self.assertEqual(self.run_ctl("get", "notifyDnd").stdout.strip(), "true")
        self.run_ctl("reset", "notifyDnd")
        self.assertIs(self.data()["notifyDnd"], False)

    def test_rejects_bad_value(self):
        r = self.run_ctl("set", "notifyDnd", "maybe", ok=False)
        self.assertNotEqual(r.returncode, 0)

    def test_removed_guide_key_is_rejected(self):
        # GUIDE belonged to the reverted Settings rewrite; the key is unknown again.
        r = self.run_ctl("set", "guideEnabled", "false", ok=False)
        self.assertNotEqual(r.returncode, 0)

if __name__ == "__main__":
    unittest.main()
