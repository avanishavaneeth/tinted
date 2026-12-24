import json, os, subprocess, tempfile, unittest
from pathlib import Path
SCRIPT = Path(__file__).resolve().parent.parent / "scripts" / "rofi-blur.sh"

class RofiBlur(unittest.TestCase):
    def run_script(self, cmd, bar=None, prefs=None, mode=None):
        with tempfile.TemporaryDirectory() as d:
            for name, data in (("bar.json", bar), ("preferences.json", prefs), ("mode-state.json", mode)):
                if data is not None: Path(d, name).write_text(json.dumps(data))
            env = dict(os.environ, IRODORI_SHELL_DIR=d, ROFI_BLUR_DRY="1", XDG_CONFIG_HOME=d)
            return subprocess.run(["bash", str(SCRIPT), cmd], env=env, capture_output=True, text=True).stdout

    def test_blur_on_follows_setting(self):
        out = self.run_script("apply", bar={"blur": True, "transparent": True})
        self.assertIn("layerrule blur", out)

    def test_blur_off(self):
        out = self.run_script("apply", bar={"blur": False, "transparent": True})
        self.assertNotIn("layerrule blur", out)

    def test_solid_modes_turn_blur_off_and_fill_opaque(self):
        mode = {"overrides": {"uiMode": "focus"}}
        self.assertNotIn("layerrule blur", self.run_script("apply", bar={"blur": True}, mode=mode))
        self.assertTrue(self.run_script("theme-str", mode=mode).strip().endswith("ff; }"))

    def test_opacity_slider_sets_alpha(self):
        out = self.run_script("theme-str", bar={"transparent": True}, prefs={"panelOpacity": 50})
        self.assertIn("80; }", out)   # 50% -> 0x80

    def test_transparency_off_is_solid(self):
        out = self.run_script("status", bar={"transparent": False, "blur": True})
        self.assertIn("blur=off alpha=1.00", out)

if __name__ == "__main__":
    unittest.main()
