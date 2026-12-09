import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons as Commons

// Brian's bottom bar — a second Omarchy bar surface, driven by its own
// layout at ~/.config/omarchy/bottombar.json and hosting the same plugins
// the top bar does: Omarchy's packaged widgets (omarchy.*) straight from
// /usr/share, and user plugins (~/.config/omarchy/plugins/<id>) with a
// manifest. The Commons/Ui modules are symlinked to the real Omarchy ones,
// so widgets see the exact API they were written against — no bridge to
// keep in step.
//
// Run: qs -c bottombar   (autostarted via ~/.config/hypr/autostart.lua;
// run.sh generates per-plugin wrappers into .widgets/ first).
//
// Visibility mirrors the top bar (Super+Shift+Space toggles both), the
// background follows the top bar's look (opaque | glassy | none), and the
// theme follows omarchy-theme-set via the generation-file signal.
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
    // layer surfaces, like the dock — keep clear of it. Hidden parks the
    // window and reserves nothing.
    exclusiveZone: barHidden ? 0 : implicitHeight

    // API-exact sizing: the same Style token the top bar reads.
    implicitHeight: Commons.Style.bar.sizeHorizontal

    // The window itself never paints (alpha through the window color does
    // not composite); the background is scene content, like the top bar.
    color: "transparent"

    // ---- background, following the top bar's look ----
    property string barLook: "opaque"   // opaque | glassy | none

    Rectangle {
        anchors.fill: parent
        color: {
            var bg = Commons.Color.bar.background
            if (bar.barLook === "none") return "transparent"
            if (bar.barLook === "glassy")
                return Qt.rgba(bg.r, bg.g, bg.b, Math.min(bg.a, 0.35))
            return bg
        }
        Behavior on color {
            ColorAnimation { duration: 200; easing.type: Easing.OutCubic }
        }
    }

    // ---- layout, from bottombar.json ----
    property var layout: ({ left: [], centerBegin: [], center: [], centerEnd: [], right: [] })

    FileView {
        path: Quickshell.env("HOME") + "/.config/omarchy/bottombar.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                var parsed = JSON.parse(text())
                bar.layout = (parsed && parsed.layout) || ({})
            } catch (e) {
                console.warn("bottombar: malformed layout JSON, keeping current")
            }
        }
        Component.onCompleted: reload()
    }

    // The center cluster: centerBegin + center + centerEnd render as one
    // centered group (the three sections exist for placement commands).
    readonly property var centerModel: {
        var l = bar.layout
        return (l.centerBegin || []).concat(l.center || []).concat(l.centerEnd || [])
    }

    Item {
        anchors.fill: parent

        Row {
            anchors.left: parent.left
            anchors.leftMargin: Commons.Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Commons.Style.space(8)
            Repeater {
                model: bar.layout.left || []
                WidgetHost { entry: modelData; barApi: bar.barApi }
            }
        }

        Row {
            anchors.centerIn: parent
            spacing: 16
            Repeater {
                model: bar.centerModel
                WidgetHost { entry: modelData; barApi: bar.barApi }
            }
        }

        Row {
            anchors.right: parent.right
            anchors.rightMargin: Commons.Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Commons.Style.space(8)
            Repeater {
                model: bar.layout.right || []
                WidgetHost { entry: modelData; barApi: bar.barApi }
            }
        }
    }

    // ---- the bar surface widgets see ----
    // What Bar.qml provides that widgets have needed so far: run() (the
    // clock's middle-click command) and shell.updateEntryInline() (writing
    // a settings change back through the host — here into bottombar.json,
    // which hot-reloads the layout like shell.json does for the top bar).
    readonly property var barApi: ({
        run: function(command) {
            Commons.Util.execDetached(command)
        },
        shell: ({
            updateEntryInline: function(moduleName, entry) {
                layoutWriter.write(moduleName, entry)
            }
        })
    })

    Process {
        id: layoutWriter

        function write(moduleName, entry) {
            var instanceId = (entry && entry.instanceId) || ""
            // jq variables ($id, $iid, $entry) must stay single-quoted for
            // bash; $1..$3 expand to this call's arguments.
            var jqProgram = " .layout |= with_entries(.value |= map(" +
                "if .id == $id and ((.instanceId // \"\") == $iid) then $entry else . end)) "
            layoutWriter.command = ["bash", "-c",
                'f="$HOME/.config/omarchy/bottombar.json"; ' +
                'tmp=$(mktemp); ' +
                'jq --arg id "$1" --arg iid "$2" --argjson entry "$3" ' +
                "'" + jqProgram + "' " +
                '"$f" > "$tmp"; ' +
                'cat "$tmp" > "$f" && rm -f "$tmp"',
                "writer", moduleName, instanceId, JSON.stringify(entry)]
            layoutWriter.running = true
        }
    }

    // ---- theme following ----
    // Commons.Color loads at startup through its own FileViews, but live
    // switches in the shell process arrive as IPC pushes this process does
    // not receive. The generation file — rewritten in place by
    // omarchy-theme-set right after the atomic theme dir swap — is the
    // out-of-band signal: re-read the TOMLs and feed their loaders.
    readonly property string themeDir: Quickshell.env("HOME") + "/.local/state/omarchy/current/theme"

    function themeReload() {
        colorsReader.reload()
        shellReader.reload()
    }

    FileView {
        id: generationWatch
        path: bar.themeDir + "/../theme.generation"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: bar.themeReload()
        Component.onCompleted: reload()
    }

    FileView {
        id: colorsReader
        path: bar.themeDir + "/colors.toml"
        watchChanges: false
        printErrors: false
        onLoaded: Commons.Color.loadColors(text())
    }

    FileView {
        id: shellReader
        path: bar.themeDir + "/shell.toml"
        watchChanges: false
        printErrors: false
        onLoaded: Commons.Color.loadShell(text())
    }

    // ---- look, from shell.json (written by `omarchy bar background`) ----
    function applyShellJson(text) {
        try {
            var config = JSON.parse(text)
            var barSection = (config && config.bar) || ({})
            bar.barLook = barSection.background
                || (barSection.transparent === false ? "opaque" : "none")
        } catch (e) {
            // keep the current look on a malformed file
        }
    }

    FileView {
        path: Quickshell.env("HOME") + "/.config/omarchy/shell.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: bar.applyShellJson(text())
        Component.onCompleted: reload()
    }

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

    // ---- theme reload over IPC (theme-set hook) ----
    IpcHandler {
        target: "bottombar"

        function refresh(): string {
            console.log("bottombar: IPC refresh")
            bar.themeReload()
            return "ok"
        }

        function status(): string {
            var sections = bar.layout || ({})
            var count = 0
            var keys = ["left", "centerBegin", "center", "centerEnd", "right"]
            for (var i = 0; i < keys.length; i++)
                count += (sections[keys[i]] || []).length
            return "bg=" + Commons.Color.bar.background
                + " height=" + bar.implicitHeight
                + " look=" + bar.barLook
                + " hidden=" + bar.barHidden
                + " widgets=" + count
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
            var home = Quickshell.env("HOME")
            var dir = home + "/.local/state/omarchy/toggles/hypr"
            var flag = dir + "/bottombar-glassy.lua"
            var src = home + "/.config/quickshell/bottombar/bottombar-glassy.lua"
            glassSync.command = ["bash", "-c", look === "glassy"
                ? '[ -f "$1" ] || { mkdir -p "$(dirname "$1")" && cp "$2" "$1" && omarchy-restart-hyprctl; }'
                : '[ -f "$1" ] && { rm -f "$1" && omarchy-restart-hyprctl; }',
                "sync", flag, src]
            glassSync.running = true
        }

        Component.onCompleted: sync(bar.barLook)
    }

    onBarLookChanged: glassSync.sync(barLook)
}
