"""Static guards for the motion system (restored to the original upload's curves and
timings), the numbered bar workspace indicators and the original Workspaces page."""

import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MOTION = (ROOT / "core/Motion.qml").read_text(encoding="utf-8")
BAR = (ROOT / "bar/Bar.qml").read_text(encoding="utf-8")
DRAWER = (ROOT / "panels/ClockDrawer.qml").read_text(encoding="utf-8")
WEATHER = (ROOT / "widgets/WeatherCard.qml").read_text(encoding="utf-8")
WX_ICON = (ROOT / "widgets/WeatherIcon.qml").read_text(encoding="utf-8")

# Members that were only introduced by the S-curve / calm experiment and are now gone.
REMOVED_TOKENS = re.compile(
    r"Motion\.(sCurve|hover|state|enter|exit|expand|collapse|springK|springD|emphasized|standard|calm)\b"
)


class MotionPolicy(unittest.TestCase):
    def test_original_curves(self):
        for line in (
            "readonly property var decel: [0.16, 1.0, 0.3, 1.0, 1, 1]",
            "readonly property var accel: [0.3, 0.0, 0.8, 0.15, 1, 1]",
            "readonly property var inOut: [0.45, 0.0, 0.15, 1.0, 1, 1]",
            "readonly property var emphasizedDecel: [0.05, 0.7, 0.1, 1.0, 1, 1]",
        ):
            self.assertIn(line, MOTION)

    def test_experimental_tokens_are_gone(self):
        for gone in ("sCurve", "calm", "function hover()", "function state()", "function enter()",
                     "function exit()", "function expand()", "function collapse()",
                     "function springK(", "function springD(", "emphasizedAccel"):
            self.assertNotIn(gone, MOTION)

    def test_speed_and_loop_are_the_originals(self):
        self.assertIn(
            "readonly property real speed: _clamp(Number(BarSettings.speed) * (Preferences.reducedMotion ? 3 : 1))",
            MOTION,
        )
        self.assertIn("function loop(n) { return Math.round(n / Math.sqrt(speed)) }", MOTION)

    def test_no_removed_token_is_used_in_any_qml_file(self):
        hits = []
        for path in sorted(ROOT.rglob("*.qml")):
            m = REMOVED_TOKENS.search(path.read_text(encoding="utf-8"))
            if m:
                hits.append((path.relative_to(ROOT).as_posix(), m.group(0)))
        self.assertEqual(hits, [])


class BarIndicatorPolicy(unittest.TestCase):
    def test_numbers_draw_inside_every_non_dot_marker(self):
        # Compact overlay view and spacious bar both keep the label for shapes/rings.
        self.assertEqual(BAR.count("visible: !dotCell.isDots"), 1)
        self.assertEqual(BAR.count("visible: !wsDot.isDots"), 1)
        self.assertNotIn("visible: !(dotCell.isDots || dotCell.isShape)", BAR)
        self.assertNotIn('visible: wsDot.wsStyle !== "dots" && !wsDot.isShape', BAR)

    def test_indicator_motion_is_back_to_plain_behaviours(self):
        # No list transitions, no springs, no S-curve roles: plain bar-timed behaviours.
        self.assertNotIn("Transition {", BAR)
        self.assertNotIn("SpringAnimation", BAR)
        self.assertEqual(
            BAR.count("Behavior on width { NumberAnimation { duration: Motion.bar(280); easing.type: Easing.OutCubic } }"),
            3,
        )
        self.assertIn("Behavior on color { ColorAnimation { duration: Motion.bar(200) } }", BAR)
        self.assertIn("Behavior on scale { NumberAnimation { duration: Motion.bar(120) } }", BAR)
        self.assertIn(
            "Behavior on implicitWidth { NumberAnimation { duration: Motion.bar(480); easing.type: Easing.OutCubic; easing.overshoot: Motion.overshoot } }",
            BAR,
        )
        self.assertIn("Behavior on implicitHeight { NumberAnimation { duration: Motion.bar(420); easing.type: Easing.OutQuint } }", BAR)

    def test_bundled_bar_json_dials_match_the_upload(self):
        cfg = json.loads((ROOT / "bar.json").read_text(encoding="utf-8"))
        for key, val in (("speed", 2), ("panelSpeed", 1.4), ("barSpeed", 1.4), ("widgetSpeed", 1.3)):
            self.assertEqual(cfg[key], val, key)


class ClockDrawerMotionPolicy(unittest.TestCase):
    def test_workspace_wave_uses_original_timing(self):
        self.assertIn(
            'NumberAnimation { id: wsWaveAnim; target: root; property: "wsWave"; from: 0; to: 1; '
            "duration: Motion.panel(800); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel }",
            DRAWER,
        )

    def test_header_selectors_use_plain_panel_motion(self):
        self.assertIn(
            "Behavior on width { NumberAnimation { duration: Motion.panel(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }",
            DRAWER,
        )
        self.assertIn(
            "Behavior on scale { NumberAnimation { duration: Motion.panel(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }",
            DRAWER,
        )


class WorkspaceCardPolicy(unittest.TestCase):
    def test_workspace_page_is_the_original_one(self):
        # The Workspaces page was copied verbatim from the user's upload (page index
        # remapped from 5 to 6 to follow the new section order).
        self.assertIn("// big faded number", DRAWER)
        self.assertIn("opacity: workspaceCard.isActive ? 0.9 : 0.55", DRAWER)
        self.assertIn('visible: workspaceCard.isDropTarget\n                                                        text: "Move here"', DRAWER)
        self.assertIn("index: 6\n                            currentPage: root.page", DRAWER)
        self.assertNotIn("root.page === 5", DRAWER)

    def test_no_badges_or_minimap_remain(self):
        for gone in ("id: wsBadge", "wsBadgeText", "id: minimap", "ringSel", "ringGhost"):
            self.assertNotIn(gone, DRAWER)


class WeatherPolicy(unittest.TestCase):
    def test_weather_card_is_back_to_the_original(self):
        for gone in ("tempIn", "tempSettle", "forecastDay.hovered", "dayHover"):
            self.assertNotIn(gone, WEATHER)
        self.assertIn(
            "Behavior on scale { NumberAnimation { duration: Motion.widget(130); easing.type: Easing.OutCubic } }",
            WEATHER,
        )

    def test_weather_icon_is_back_to_the_original(self):
        self.assertIn(
            "Behavior on scale { NumberAnimation { duration: Motion.widget(170); easing.type: Easing.OutCubic } }",
            WX_ICON,
        )


if __name__ == "__main__":
    unittest.main()
