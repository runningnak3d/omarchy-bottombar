import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons as Commons

// Brian's bottom bar — hosts the meter plugins at the bottom edge.
// Run: qs -c bottombar   (autostarted via ~/.config/hypr/autostart.lua)
// Meter components resolve via same-directory symlinks into the plugin repos.
// Height and background track the live Omarchy theme (Commons bridge).
//
// Visibility mirrors the top bar: Super+Shift+Space (`omarchy toggle bar`)
// flips the `bar-off` flag, and this bar parks past the screen edge the same
// way the Omarchy bar does. The bar overlays windows (no exclusive zone) and
// follows the top bar's look (opaque | glassy | none) live from shell.json;
// glassy also toggles Hyprland's blur behind it via bottombar-glassy.lua,
// the way omarchy-bar toggles bar-glassy.lua.
PanelWindow {
    id: bar

    WlrLayershell.namespace: "bottombar"

    anchors {
        bottom: true
        left: true
        right: true
    }

    // Parked just past the edge while hidden: no surface on screen, so
    // nothing eats pointer input meant for the windows beneath.
    margins.bottom: barHidden ? -(implicitHeight + 4) : 0

    // Reserve the bar's strip while shown, so windows — and other anchored
    // layer surfaces, like the dock — keep clear of it (the dock re-renders
    // against reserved edges exactly the way it dodges the top bar's).
    // Hidden parks the window and reserves nothing, freeing the full screen.
    exclusiveZone: barHidden ? 0 : implicitHeight

    implicitHeight: Commons.Color.barHeightScaled

    // The window itself never paints: alpha set through the window color
    // does not reach the compositor, so the Omarchy bar keeps its window
    // clear and draws the background as scene content instead. Same here.
    color: "transparent"

    // ---- visibility, mirroring the top bar ----
    property bool barHidden: false

    // Presence of the bar-off flag = both bars hidden. Watching the parent
    // toggles directory because FileView can't observe a file that doesn't
    // exist yet, and the flag is created/removed by omarchy-toggle-bar —
    // the same approach the Omarchy bar takes.
    Process {
        id: barOffProbe
        running: true
        command: ["bash", "-c", "[[ -f $HOME/.local/state/omarchy/toggles/bar-off ]] && echo yes || echo no"]
        stdout: SplitParser {
            onRead: function(line) { bar.barHidden = String(line).trim() === "yes" }
        }
    }

    FileView {
        path: Quickshell.env("HOME") + "/.local/state/omarchy/toggles"
        watchChanges: true
        printErrors: false
        onFileChanged: barOffProbe.running = true
    }

    // The directory watch can stop delivering events after rapid toggles —
    // the reason omarchy-toggle-bar nudges the shell over IPC. A slow poll
    // keeps this bar from stranding off screen the same way.
    Timer {
        interval: 3000
        running: true
        repeat: true
        onTriggered: barOffProbe.running = true
    }

    // The bar's background, as scene content so its alpha actually
    // composites: opaque uses the theme [bar] surface, glassy caps it at
    // 0.35 for the blur behind, none paints nothing. Cross-fades between
    // looks, like the Omarchy bar does on theme changes.
    Rectangle {
        anchors.fill: parent
        color: Commons.Color.barWindowColor
        Behavior on color {
            ColorAnimation { duration: 200; easing.type: Easing.OutCubic }
        }
    }

    Row {
        anchors.centerIn: parent
        spacing: 16

        VuMeter {
            instanceId: "left"
            channels: "L"
            length: 24
            pixelSize: 11
        }

        CavaMeter {
            cells: 20
            pixelSize: 14
        }

        VuMeter {
            instanceId: "right"
            syncWithLeft: true
            channels: "R"
            invert: true
            length: 24
            pixelSize: 11
        }
    }

    // ---- theme reload over IPC (theme-set hook) ----
    IpcHandler {
        target: "bottombar"

        function refresh(): string {
            console.log("bottombar: IPC refresh")
            Commons.Color.reloadTheme()
            return "ok"
        }

        function status(): string {
            return "bg=" + Commons.Color.barBackground
                + " height=" + Commons.Color.barHeightScaled
                + " fontBase=" + Commons.Color.fontBaseSize
                + " look=" + Commons.Color.barLook
                + " hidden=" + bar.barHidden;
        }
    }

    // ---- blur behind a glassy bar ----
    // Mirrors omarchy-bar's sync_glass: the toggle file sits where Hyprland's
    // config reads it, and only an actual change reloads Hyprland.
    Process {
        id: glassSync
        property string syncedLook: ""

        function sync(look) {
            if (look === glassSync.syncedLook) return
            glassSync.syncedLook = look
            const home = Quickshell.env("HOME")
            const dir = home + "/.local/state/omarchy/toggles/hypr"
            const flag = dir + "/bottombar-glassy.lua"
            const src = home + "/.config/quickshell/bottombar/bottombar-glassy.lua"
            glassSync.command = ["bash", "-c", look === "glassy"
                ? '[ -f "$1" ] || { mkdir -p "$(dirname "$1")" && cp "$2" "$1" && omarchy-restart-hyprctl; }'
                : '[ -f "$1" ] && { rm -f "$1" && omarchy-restart-hyprctl; }',
                "sync", flag, src]
            glassSync.running = true
        }

        Component.onCompleted: sync(Commons.Color.barLook)
    }

    Connections {
        target: Commons.Color
        function onBarLookChanged() {
            glassSync.sync(Commons.Color.barLook)
        }
    }
}
