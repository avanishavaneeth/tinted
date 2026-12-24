"""Static guards for the Clock Drawer section reorganisation (no Quickshell runtime needed).

Locks in the required order Calendar, Player, Clock, Screen Time, Profile, Weather,
Workspaces, the one-selector-per-section navigation, the shared header on every section,
and the page-index semantics that keep IPC, keyboard shortcuts and per-page timers aligned.
"""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]            # quickshell/
DRAWER = (ROOT / "panels" / "ClockDrawer.qml").read_text(encoding="utf-8")

ORDER = [
    ("CALENDAR", "カレンダー", "calendar"),
    ("PLAYER", "プレイヤー", "player"),
    ("CLOCK", "時計", "clock"),
    ("SCREEN TIME", "スクリーンタイム", "screentime"),
    ("PROFILE", "プロフィール", "profile"),
    ("WEATHER", "天気", "weather"),
    ("WORKSPACES", "ワークスペース", "workspaces"),
]
MARKERS = [
    "// CALENDAR TAB",
    "// PLAYER TAB",
    "// CLOCK TAB",
    "// SCREEN TIME TAB",
    "// PROFILE TAB",
    "// WEATHER TAB",
    "// WORKSPACES TAB",
]


def _block(marker, size=340):
    start = DRAWER.index(marker)
    return DRAWER[start:start + size]


class SectionOrder(unittest.TestCase):
    def test_section_model_matches_required_order(self):
        start = DRAWER.index("readonly property var sections: [")
        end = DRAWER.index("]", start)
        block = DRAWER[start:end]
        entries = re.findall(
            r'id:\s*"(\w+)",\s*icon:\s*"([^"]+)",\s*title:\s*"([^"]+)",\s*jp:\s*"([^"]+)"',
            block,
        )
        self.assertEqual(len(entries), 7, entries)
        self.assertEqual([e[0] for e in entries], [o[2] for o in ORDER])
        self.assertEqual([e[2] for e in entries], [o[0] for o in ORDER])
        self.assertEqual([e[3] for e in entries], [o[1] for o in ORDER])
        self.assertTrue(all(e[1] for e in entries), "every section needs an icon")

    def test_page_blocks_appear_in_section_order(self):
        positions = [DRAWER.index(m) for m in MARKERS]
        self.assertEqual(positions, sorted(positions), "page blocks are out of order in the file")

    def test_page_index_follows_section_order(self):
        seen = []
        for i, marker in enumerate(MARKERS):
            block = _block(marker)
            m = re.search(r"Page\s*\{\s*(?:id:\s*\w+\s+)?index:\s*(\d+)", block)
            self.assertIsNotNone(m, f"{marker} is not followed by a Page with an index")
            self.assertEqual(int(m.group(1)), i, marker)
            seen.append(int(m.group(1)))
        self.assertEqual(sorted(seen), list(range(7)))

    def test_exactly_seven_page_blocks(self):
        self.assertEqual(len(re.findall(r"^\s{24}Page \{", DRAWER, re.M)), 7)


class SectionNavigation(unittest.TestCase):
    NAV_START = "id: sectionNav"

    def _nav(self):
        start = DRAWER.index(self.NAV_START)
        return DRAWER[start - 120:start + 5200]

    def test_one_selector_per_section_from_sections_model(self):
        nav = self._nav()
        self.assertIn("model: root.sections", nav)
        self.assertIn("Repeater {", nav)
        self.assertIn("id: navTab", nav)
        self.assertIn("root.page = navTab.index", nav)
        self.assertNotIn("model: 7", nav, "the old anonymous dot row must be gone")

    def test_active_selector_is_clearly_indicated(self):
        nav = self._nav()
        self.assertIn("readonly property bool on: root.page === index", nav)
        self.assertIn("ColorAnimation", nav)            # animated active/hover colour
        self.assertIn("Colors.wallAccent", nav)
        self.assertIn("color: on ? Theme.alpha(Colors.wallAccent, 0.16)", nav)
        self.assertIn("border.width: Preferences.bw(on ? 1 : 0)", nav)

    def test_header_is_icon_only(self):
        # The section title text is kept for the easter egg but never shown, so the
        # resting header holds only the seven icons (plus timer pill / close).
        nav = self._nav()
        self.assertNotIn("compactNav", nav)
        self.assertIn("id: pageTitle\n                            visible: false", DRAWER)
        self.assertIn("text: navTab.modelData.icon", nav)
        self.assertIn("visible: navTab.expanded", nav)
        self.assertIn("text: root.jp ? navTab.modelData.jp : navTab.modelData.title", nav)

    def test_hover_expands_selector_to_show_label(self):
        nav = self._nav()
        self.assertIn("readonly property bool expanded: navArea.containsMouse", nav)
        self.assertIn("width: navRow.implicitWidth + (expanded ? 22 : 16)", nav)
        self.assertIn(
            "Behavior on width { NumberAnimation { duration: Motion.panel(260); "
            "easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }",
            nav,
        )
        self.assertIn("spacing: navTab.expanded ? 6 : 0", nav)
        self.assertIn("hoverEnabled: true", nav)
        self.assertIn("anchors.centerIn: parent", nav)
        # Five taps on the already-active selector still reach the title easter egg.
        self.assertIn("if (navTab.on) root.titleTap()", nav)

    def test_title_easter_egg_matches_section_order(self):
        self.assertIn('"that\'s you, by the way", "yes, i\'m cute", "windows, not Windows"][page]', DRAWER)
        self.assertIn('"あなたです", "かわいいでしょ", "ウィンドウです"][page]', DRAWER)

    def test_title_comes_from_the_sections_model(self):
        self.assertIn("const section = root.sections[root.page] || root.sections[0]", DRAWER)
        self.assertIn("return root.jp ? section.jp : section.title", DRAWER)
        for stale in ('"NOW PLAYING"', "再生中", '"WORKSPACES", "WEATHER"', '"WEATHER", "WORKSPACES"'):
            self.assertNotIn(stale, DRAWER)


class PageSemantics(unittest.TestCase):
    def test_weather_logic_tracks_weather_index(self):
        self.assertEqual(DRAWER.count("if (page === 5) Weather.refreshIfStale()"), 2)
        self.assertIn("// WEATHER TAB", DRAWER)
        self.assertEqual(DRAWER.count("page === 6) Weather.refreshIfStale()"), 0)

    def test_workspace_logic_tracks_workspaces_index(self):
        self.assertEqual(DRAWER.count("if (page === 6) wsWaveAnim.restart()"), 2)
        self.assertIn("running: root.opened && root.page === 6\n        triggeredOnStart: true\n        onTriggered: root.refreshWorkspaces()", DRAWER)
        self.assertIn('root.grabAddr !== "" && root.page === 6 && event.key >= Qt.Key_0', DRAWER)
        self.assertIn("&& root.opened && root.page === 6\n", DRAWER)  # workspace card running
        self.assertIn("live: root.opened && root.page === 6", DRAWER)
        self.assertEqual(DRAWER.count("if (page === 5) wsWaveAnim.restart()"), 0)

    def test_workspaces_keeps_compact_geometry(self):
        self.assertIn("width: root.page === 6\n                    ? Math.min(780, overlay.width - 40)", DRAWER)
        self.assertIn("height: root.page === 6\n                    ? Math.min(340, overlay.height - 24)", DRAWER)
        self.assertEqual(DRAWER.count("width: root.page === 5"), 0)
        self.assertEqual(DRAWER.count("height: root.page === 5"), 0)

    def test_shared_header_on_every_section(self):
        self.assertIn("anchors.margins: 22\n                    spacing: 13", DRAWER)
        self.assertIn("height: 30\n", DRAWER)
        self.assertIn("height: parent.height - 43", DRAWER)
        for gone in ("root.page === 5 ? 0 : 30", "root.page === 5 ? 0 : 43", "root.page === 5 ? 8 : 22",
                     "root.page === 5 ? 0 : 13", "root.page === 5 ? 20 : 28", "Tight on workspace",
                     "visible: root.page !== 5"):
            self.assertNotIn(gone, DRAWER)


class IpcAndKeyboard(unittest.TestCase):
    def test_ipc_commands_preserved(self):
        self.assertIn('target: "clockdrawer"', DRAWER)
        for fn in ("toggle(): void", "open(): void", "close(): void", "page(number: int): void",
                   "toggleTimer(): void"):
            self.assertIn(f"function {fn}", DRAWER)
        self.assertIn("function page(number: int): void { root.page = Math.max(0, Math.min(6, number)) }", DRAWER)
        self.assertIn('function toggleTimer(): void { root.clockMode = "timer"; root.page = 2; root.open(); root.toggleTimer() }', DRAWER)

    def test_keyboard_and_wrap_cover_seven_sections(self):
        self.assertIn("root.page = event.key - Qt.Key_1", DRAWER)
        self.assertIn("root.page = (root.page + delta + 7) % 7", DRAWER)


if __name__ == "__main__":
    unittest.main()
