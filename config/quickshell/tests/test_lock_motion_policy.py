from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]

class LockMotionPolicyTests(unittest.TestCase):
    def test_active_quickshell_lock_has_no_qml_animation_constructs(self):
        for name in ("LockScreen.qml", "Content.qml", "Tile.qml", "PasswordCross.qml"):
            source = (ROOT / "lock" / name).read_text()
            for token in ("SequentialAnimation", "ParallelAnimation", "NumberAnimation", "ColorAnimation", "SpringAnimation", "Behavior on", "PauseAnimation"):
                with self.subTest(file=name, token=token):
                    self.assertNotIn(token, source)

    def test_hyprlock_has_no_random_or_animated_music_widgets(self):
        source = (ROOT.parent / "hypr" / "hyprlock.conf").read_text()
        for token in ("shuf -n", "scroll-music", "music-animation", "disable_loading_bar = false"):
            with self.subTest(token=token):
                self.assertNotIn(token, source)

    def test_password_entry_remains_password_mode(self):
        source = (ROOT / "lock" / "Content.qml").read_text()
        self.assertIn("echoMode: TextInput.Password", source)
        self.assertIn("onAccepted: root.submit()", source)

if __name__ == "__main__":
    unittest.main()
