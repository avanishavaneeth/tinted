"""Static policy guards for the refined bar (no Quickshell runtime needed).

These tests read the QML/Lua sources and lock in the behaviour that was requested:
Compact is top/bottom only, carries no weather, reveals music only while hovering and
playing, workspace indicators are dynamic, one cycle path serves keybinding and IPC,
panels follow the active edge, and the bar moves as one continuous surface.
"""
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]            # quickshell/
BUNDLE = ROOT.parent                                  # rice/
BAR = (ROOT / "bar" / "Bar.qml").read_text(encoding="utf-8")
BAR_SETTINGS = (ROOT / "core" / "BarSettings.qml").read_text(encoding="utf-8")
SETTINGS = (ROOT / "panels" / "SettingsPanel.qml").read_text(encoding="utf-8")
KEYBINDINGS = (BUNDLE / "hypr" / "config" / "keybindings.lua").read_text(encoding="utf-8")


class CompactBarPolicy(unittest.TestCase):
    def test_no_weather_anywhere_in_compact_bar(self):
        self.assertNotIn('mode === "wx"', BAR)
        for dead in ("wxView", "wxVert", "wxCol", "id: wx\n"):
            self.assertNotIn(dead, BAR)
        # Weather remains only in the Spacious end capsule.
        self.assertIn("Weather.enabled", BAR)

    def test_compact_music_reveal_is_hover_and_playing_gated(self):
        self.assertIn(
            "readonly property bool compactMusicReveal: root.island && !root.timeOnly && root.musicPlaying && root.barHovered",
            BAR,
        )
        start = BAR.index("id: compactMusic")
        end = BAR.index("// ── end ──", start)
        block = BAR[start:end]
        # Immediately to the right of the clock, separate from the clock capsule.
        self.assertIn("anchors.left: clockPill.right", block)
        # Live title, artist and player come from the reactive MPRIS bindings.
        self.assertIn("root.trackTitle", block)
        self.assertIn("root.trackArtist", block)
        self.assertIn("root.trackApp", block)
        # Track/player changes while hovering replay the swap animation.
        self.assertIn("onTrackKeyChanged", block)
        self.assertIn("root.compactMusicReveal", block)
        self.assertNotIn("Timer", block, "compact music reveal must react to MPRIS, not poll")
        # The old clock-replacing track overlay is gone: music never takes over the clock.
        self.assertNotIn("trackView", BAR)
        self.assertNotIn('showOverlay("track"', BAR)

    def test_equalizer_only_while_music_is_playing(self):
        self.assertRegex(
            BAR,
            r"id: eq[\s\S]{0,600}?shown: root\.island && !root\.timeOnly && root\.musicPlaying",
        )


class DynamicWorkspacesPolicy(unittest.TestCase):
    def test_workspaces_come_from_live_hyprland_state(self):
        self.assertIn('import "../core/Workspaces.js" as WS', BAR)
        self.assertIn("WS.list(ws, occ, fid)", BAR)
        self.assertIn("Hyprland.workspaces", BAR)
        self.assertIn("Hyprland.toplevels", BAR)
        self.assertIn("Hyprland.focusedWorkspace", BAR)
        for source in (BAR, BAR_SETTINGS, SETTINGS):
            self.assertNotIn("workspaceCount", source)
            self.assertNotIn("Workspace count", source)
        # The restored Settings menu keeps the workspace-style chips (no count control);
        # workspaces themselves are dynamic, so there is nothing to configure a count with.
        self.assertIn('BarSettings.set("workspaceStyle"', SETTINGS)
        self.assertNotIn("workspaceCount", SETTINGS)


class BarControlsPolicy(unittest.TestCase):
    def test_one_cycle_path_shared_by_keybinding_and_ipc(self):
        self.assertRegex(BAR, r"function cycle\(\) \{\s*BarSettings\.cyclePosition\(\)\s*\}")
        self.assertRegex(
            BAR,
            r"function position\(edge: string\): void \{ BarSettings\.setPosition\(edge\) \}",
        )
        self.assertIn("qs ipc call bar cycle", KEYBINDINGS)
        self.assertIn("function cyclePosition()", BAR_SETTINGS)
        self.assertIn(
            'BP.next(root.compact ? "island" : "full", root.activePosition)',
            BAR_SETTINGS,
        )

    def test_panels_follow_the_active_edge(self):
        for rel in ("panels/ClockDrawer.qml", "panels/ConnectionPanel.qml", "widgets/MusicWidget.qml"):
            source = (ROOT / rel).read_text(encoding="utf-8")
            self.assertNotIn("BarSettings.position", source, rel)
            self.assertIn("BarSettings.activePosition", source, rel)


class FluidBarPolicy(unittest.TestCase):
    def test_bar_moves_as_one_continuous_surface(self):
        for prop in ("x", "y", "width", "height"):
            self.assertIn(
                f"Behavior on {prop} {{ NumberAnimation {{ duration: Motion.bar(420); "
                "easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decel } }",
                BAR,
            )
        self.assertIn('WlrLayershell.namespace: "quickshell:bar-exclusion"', BAR)
        self.assertIn("exclusionMode: ExclusionMode.Ignore", BAR)
        self.assertIn("mask: Region { item: barSurface }", BAR)

    def test_behavior_targets_writable_properties(self):
        # QML refuses `Behavior on X` when X is read-only, which aborted the bar load.
        self.assertIn("Behavior on sWs", BAR)
        self.assertNotIn("readonly property real sWs", BAR)
        self.assertIn("property real sWs: root.scaleOf(", BAR)


if __name__ == "__main__":
    unittest.main()
