import Quickshell
import "./core"
import "./components"
import "./bar"
import "./panels"
import "./focus"
import "./widgets"
import "./stage"
import "./lock"

// Every optional panel sits in a LazyLoader gated by the settings menu (Super+comma).
// "off" means not loaded at all: no window, no timers, no processes, and its IPC target
// disappears (so its keybind quietly does nothing). Flags live in settings.json.
Scope {
    SettingsPanel {}
    Bar {}
    ModeDial {}
    MatugenPanel {}          // idle until opened
    KdeConnectPanel {}       // idle until opened
    LazyLoader { active: Preferences.focusMode; FocusLauncher {} }
    LazyLoader { active: RiceSettings.on("focushub");        FocusHub {} }
    LazyLoader { active: RiceSettings.on("quickmenu");       QuickMenu {} }

    LazyLoader { active: RiceSettings.on("stage");           StageWindow {} }
    LazyLoader { active: RiceSettings.on("desktopwidgets") && !Preferences.focusMode;  DesktopWidgets {} }
    LazyLoader { active: RiceSettings.on("wallpaper");       WallpaperPicker {} }
    LazyLoader { active: RiceSettings.on("clockdrawer");     ClockDrawer {} }
    LazyLoader { active: RiceSettings.on("connectionpanel"); ConnectionPanel {} }
    LazyLoader { active: RiceSettings.on("musicwidget");     MusicWidget {} }
    LazyLoader { active: RiceSettings.on("powermenu");       PowerMenu {} }
    LazyLoader { active: RiceSettings.on("shapedrawer");     ShapeDrawer {} }
    LazyLoader { active: RiceSettings.on("screenshot");      ScreenshotTool {} }
    LazyLoader { active: RiceSettings.on("clipboard");       ClipboardPanel {} }
    LazyLoader { active: RiceSettings.on("notifications");   NotificationCenter {} }

    // protected: hypridle and the power menu call into it, so it is always loaded
    LockScreen {}
}
