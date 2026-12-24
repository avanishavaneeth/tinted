import json, os, subprocess, sys, tempfile, unittest
from pathlib import Path
SCRIPT = Path(__file__).resolve().parent.parent / "scripts" / "modectl.py"

class ModeSpeed(unittest.TestCase):
    def run_mode(self, mode):
        with tempfile.TemporaryDirectory() as d:
            f = Path(d) / "m.json"
            env = dict(os.environ, IRODORI_MODE_FILE=str(f), IRODORI_NO_HYPR="1", IRODORI_NO_KILL="1")
            subprocess.run([sys.executable, str(SCRIPT), "set", mode], env=env, check=True, capture_output=True)
            return json.loads(f.read_text())["overrides"]

    def test_focus_is_fast(self):
        self.assertGreaterEqual(self.run_mode("focus")["animationScale"], 2)

    def test_dnd_is_calm_not_slower_than_half(self):
        self.assertTrue(0.5 <= self.run_mode("dnd")["animationScale"] <= 1)

if __name__ == "__main__":
    unittest.main()
