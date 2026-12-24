"""Guard against duplicate literal/dynamic Hyprland bindings in keybindings.lua."""
import re
import unittest
from pathlib import Path

CONFIG = Path(__file__).resolve().parents[2] / "hypr" / "config" / "keybindings.lua"


def normalize(combo: str) -> str:
    combo = re.sub(r"\s*\+\s*", "+", combo.strip())
    return combo.upper()


class KeybindingConflicts(unittest.TestCase):
    def test_declared_bindings_are_unique(self):
        source = CONFIG.read_text(encoding="utf-8")
        pattern = re.compile(r'hl\.bind\(\s*(mainMod\s*\.\.\s*)?["\']([^"\']+)["\']')
        bindings = []
        for prefix, key in pattern.findall(source):
            bindings.append(normalize(("SUPER" if prefix else "") + key))

        # The workspace loop creates these 20 combinations at runtime.
        for i in range(1, 11):
            key = str(i % 10)
            bindings.append(normalize(f"SUPER + {key}"))
            bindings.append(normalize(f"SUPER + SHIFT + {key}"))

        self.assertGreaterEqual(len(bindings), 90, "expected to scan the keymap and workspace loop")
        duplicates = sorted({key for key in bindings if bindings.count(key) > 1})
        self.assertEqual([], duplicates, f"duplicate keybindings: {duplicates}")

    def test_launch_and_layout_shortcuts_are_distinct(self):
        source = CONFIG.read_text(encoding="utf-8")
        for key in (
            'mainMod .. " + SPACE"',
            'mainMod .. "+ SHIFT + SPACE"',
            'mainMod .. "+ ALT + SPACE"',
            'mainMod .. " + CTRL + SPACE"',
        ):
            self.assertIn(key, source)


if __name__ == "__main__":
    unittest.main()
