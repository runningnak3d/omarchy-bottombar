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

        Rectangle {
            // The insertion caret while a drag hovers the bar: where the
            // widget would land. 2px of accent between widgets.
            visible: bar.dropCaretX >= 0
            x: bar.dropCaretX
            y: 3
            width: 2
            height: bar.height - 6
            radius: 1
            color: Commons.Color.accent
        }

        Row {
            id: leftRow
            anchors.left: parent.left
            anchors.leftMargin: Commons.Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Commons.Style.space(8)
            Repeater {
                id: leftRep
                model: bar.layout.left || []
                WidgetHost { entry: modelData; barApi: bar.barApi; barRoot: bar }
            }
        }

        Row {
            id: centerRow
            anchors.centerIn: parent
            spacing: 16
            Repeater {
                id: centerRep
                model: bar.centerModel
                WidgetHost { entry: modelData; barApi: bar.barApi; barRoot: bar }
            }
        }

        Row {
            id: rightRow
            anchors.right: parent.right
            anchors.rightMargin: Commons.Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Commons.Style.space(8)
            Repeater {
                id: rightRep
                model: bar.layout.right || []
                WidgetHost { entry: modelData; barApi: bar.barApi; barRoot: bar }
            }
        }
    }

    // ---- the bar surface widgets see ----
    // What Bar.qml provides that widgets have needed so far: run() (the
    // clock's middle-click command) and shell.updateEntryInline() (writing
    // a settings change back through the host — here into bottombar.json,
    // which hot-reloads the layout like shell.json does for the top bar).
    // Plus the packaged click protocol: widgets register their clickable
    // items (WidgetButton does this on bar change), and the bar hands a
    // click-length release to the target under the point. Tooltips are
    // no-ops here — this bar shows none (yet).
    readonly property var barApi: ({
        run: function(command) {
            Commons.Util.execDetached(command)
        },
        shell: ({
            updateEntryInline: function(moduleName, entry) {
                layoutWriter.write(moduleName, entry)
            }
        }),
        clickTargets: [],
        registerClickTarget: function(target) {
            var list = bar.barApi.clickTargets
            if (list.indexOf(target) === -1) list.push(target)
        },
        unregisterClickTarget: function(target) {
            var list = bar.barApi.clickTargets
            var i = list.indexOf(target)
            if (i !== -1) list.splice(i, 1)
        },
        showTooltip: function() {},
        hideTooltip: function() {},
        foregroundAnimationEnabled: true,
        // The bar surface contract packaged widgets bind to
        // (WidgetButton: foreground: bar ? bar.barForeground : ...).
        // Snapshot values, not live bindings - a theme swap updates
        // widgets that bind Commons.Color directly (the IPC refresh
        // re-reads those); these need the bar restarted.
        barForeground: Commons.Color.bar.text,
        foreground: Commons.Color.bar.text,
        urgent: Commons.Color.urgent,
        background: Commons.Color.bar.background,
        position: "bottom",
        fontFamily: Commons.Style.font.family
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

    // ---- widget dragging (Alt+press+drag; the top bar's gesture language) ----
    // WidgetHost owns the gesture (see its MouseArea): Alt+press grabs, the
    // implicit mouse grab keeps delivering moves wherever the pointer goes,
    // and a plain press falls through to the widget untouched. The ghost
    // rides dragOverlay, a click-through window over the whole screen, so it
    // can leave this 30px strip — dragging up to the top bar included.
    property var dragHost: null
    property url dragGhostUrl: ""
    property real dragX: 0            // pointer, screen coordinates
    property real dragY: 0
    property real dragGhostW: 0
    property real dragGhostH: 0
    property real dragOffsetX: 0      // pointer's offset into the widget at grab
    property real dragOffsetY: 0
    property string dragId: ""
    property string dragInstanceId: ""
    // Where a release lands right now: "bar" (reorder), "top" (cross-bar
    // drop), "off" (armed: release removes, with a poof), "void" (no-op).
    property string dropKind: ""
    property string dropSection: ""
    property int dropIndex: 0
    property real dropCaretX: -1
    property bool poofPlaying: false
    property url poofUrl: ""
    property real poofX: 0
    property real poofY: 0
    property real poofW: 0
    property real poofH: 0

    readonly property real topBarHeight: Commons.Style.bar.sizeHorizontal
    // Pulling a widget this far past the bar's top edge arms its removal.
    readonly property real dragRemoveDistance: Commons.Style.spaceReal(48)

    function cliPath() {
        return Quickshell.env("HOME") + "/.local/bin/bottombar"
    }

    function screenPoint(host, x, y) {
        // Scene coords of the point in this window, then this window's
        // place on its screen (bottom-anchored strip).
        var local = host.mapToItem(null, x, y)
        var h = bar.screen ? bar.screen.height : 1080
        return { x: local.x, y: local.y + Math.max(0, h - bar.height) }
    }

    function beginHostDrag(host, x, y) {
        var item = host.widgetItem
        var w = host.implicitWidth, h = host.implicitHeight
        if (!item || w <= 0 || h <= 0) return
        var origin = screenPoint(host, 0, 0)
        var pointer = screenPoint(host, x, y)
        bar.dragHost = host
        bar.dragId = host.moduleId
        bar.dragInstanceId = (host.entry && host.entry.instanceId) || ""
        bar.dragGhostW = w
        bar.dragGhostH = h
        bar.dragOffsetX = pointer.x - origin.x
        bar.dragOffsetY = pointer.y - origin.y
        bar.dragX = pointer.x
        bar.dragY = pointer.y
        bar.dragGhostUrl = ""
        bar.dropKind = ""
        bar.dropCaretX = -1
        item.grabToImage(function(result) {
            if (bar.dragHost === host && result && result.url)
                bar.dragGhostUrl = result.url
        }, Qt.size(Math.max(1, Math.ceil(w)), Math.max(1, Math.ceil(h))))
    }

    function moveHostDrag(host, mouse) {
        if (bar.dragHost !== host) return
        var g = screenPoint(host, mouse.x, mouse.y)
        bar.dragX = g.x
        bar.dragY = g.y
        var local = host.mapToItem(null, mouse.x, mouse.y)
        var overBottom = local.y >= 0 && local.y <= bar.height
            && local.x >= 0 && local.x <= bar.width
        if (overBottom) {
            var d = dropAt(local.x)
            bar.dropKind = "bar"
            bar.dropSection = d.section
            bar.dropIndex = d.index
            updateCaret()
        } else if (g.y >= 0 && g.y <= bar.topBarHeight + Commons.Style.spaceReal(8)) {
            bar.dropKind = "top"
            bar.dropSection = bandFor(g.x, bar.screen ? bar.screen.width : 1920)
            bar.dropCaretX = -1
        } else {
            // Pulled clean off: armed once far enough past the bar, with a
            // generous overshoot band that still reads as coming back.
            bar.dropKind = g.y < barScreenTop() - bar.dragRemoveDistance
                ? "off" : "void"
            bar.dropCaretX = -1
        }
    }

    function barScreenTop() {
        var h = bar.screen ? bar.screen.height : 1080
        return h - bar.height
    }

    function endHostDrag(host, mouse) {
        if (bar.dragHost !== host) { clearDrag(); return }
        var kind = bar.dropKind
        var cmd = null
        if (kind === "bar") {
            cmd = [cliPath(), "move", bar.dragId, "--section", bar.dropSection,
                   "--index", String(bar.dropIndex)]
            if (bar.dragInstanceId)
                cmd = cmd.concat(["--instance", bar.dragInstanceId])
        } else if (kind === "top") {
            cmd = [cliPath(), "move", bar.dragId, "--to", "top",
                   "--section", bar.dropSection]
        } else if (kind === "off") {
            cmd = [cliPath(), "remove", bar.dragId]
            if (bar.dragInstanceId)
                cmd = cmd.concat(["--instance", bar.dragInstanceId])
        }
        if (cmd) Commons.Util.execArgv(cmd)
        if (kind === "off" && bar.dragGhostUrl !== "") {
            startPoof()
        } else {
            clearDrag()
        }
    }

    function startPoof() {
        // Copy the ghost before clearing the drag state it hangs off.
        bar.poofUrl = bar.dragGhostUrl
        bar.poofX = bar.dragX - bar.dragOffsetX
        bar.poofY = bar.dragY - bar.dragOffsetY
        bar.poofW = bar.dragGhostW
        bar.poofH = bar.dragGhostH
        clearDrag()
        bar.poofPlaying = true
        poofAnim.restart()
    }

    function cancelHostDrag(host) {
        if (bar.dragHost === host) clearDrag()
    }

    function clearDrag() {
        bar.dragHost = null
        bar.dragGhostUrl = ""
        bar.dragId = ""
        bar.dragInstanceId = ""
        bar.dropKind = ""
        bar.dropSection = ""
        bar.dropIndex = 0
        bar.dropCaretX = -1
        bar.poofPlaying = false
    }

    // Screen-width fifths → sections; the landing band for cross-bar drops
    // and adoptions. Rough by design — the target bar's own dragging
    // (or `bottombar move`) refines from there.
    function bandFor(x, w) {
        var t = w > 0 ? x / w : 0.5
        if (t < 0.2) return "left"
        if (t < 0.4) return "centerBegin"
        if (t < 0.6) return "center"
        if (t < 0.8) return "centerEnd"
        return "right"
    }

    // The nearest slot to a point on this bar: { section, index }, from the
    // real delegate positions. The center row stands for the three center
    // sections, so its concatenated index maps back into the right one.
    function dropAt(x) {
        var clusters = [
            { section: "left", rep: leftRep },
            { section: "center", rep: centerRep },
            { section: "right", rep: rightRep }
        ]
        var best = null
        for (var c = 0; c < clusters.length; c++) {
            var rep = clusters[c].rep
            for (var i = 0; i < rep.count; i++) {
                var item = rep.itemAt(i)
                if (!item || !item.visible || item.width <= 0) continue
                var p = item.mapToItem(null, 0, 0)
                var center = p.x + item.width / 2
                var d = Math.abs(x - center)
                if (!best || d < best.d)
                    best = { d: d, cluster: c, i: i, center: center }
            }
        }
        if (!best) {
            var w = bar.width || 1
            var band = bandFor(x, w)
            if (band === "left") return { section: "left", index: 0 }
            if (band === "right") return { section: "right", index: 0 }
            return { section: "centerEnd", index: 0 }
        }
        var after = x > best.center
        if (best.cluster === 1) {
            var n1 = (bar.layout.centerBegin || []).length
            var n2 = (bar.layout.center || []).length
            var j = best.i
            if (j < n1) return { section: "centerBegin", index: j + (after ? 1 : 0) }
            if (j < n1 + n2) return { section: "center", index: j - n1 + (after ? 1 : 0) }
            return { section: "centerEnd", index: j - n1 - n2 + (after ? 1 : 0) }
        }
        return {
            section: best.cluster === 0 ? "left" : "right",
            index: best.i + (after ? 1 : 0)
        }
    }

    function updateCaret() {
        if (bar.dropKind !== "bar") { bar.dropCaretX = -1; return }
        var key = bar.dropSection === "left" ? "left"
            : bar.dropSection === "right" ? "right" : "center"
        var rep = key === "left" ? leftRep : key === "right" ? rightRep : centerRep
        var row = key === "left" ? leftRow : key === "right" ? rightRow : centerRow
        var idx = bar.dropIndex
        if (key === "center") {
            var n1 = (bar.layout.centerBegin || []).length
            var n2 = (bar.layout.center || []).length
            if (bar.dropSection === "center") idx = n1 + idx
            else if (bar.dropSection === "centerEnd") idx = n1 + n2 + idx
        }
        var x
        if (idx <= 0) {
            var first = rep.count > 0 ? rep.itemAt(0) : null
            x = first ? first.mapToItem(null, 0, 0).x - 8
                : row.mapToItem(null, 0, 0).x
        } else {
            var prev = rep.itemAt(Math.min(idx, rep.count) - 1)
            x = prev ? prev.mapToItem(null, 0, 0).x + prev.width + 8
                : row.mapToItem(null, 0, 0).x
        }
        bar.dropCaretX = x
    }

    // ---- top bar's drag-outs land here ----
    // The top bar's own drag lets go of a widget pulled off it — a poof and
    // a layout entry gone from shell.json. When that happens while the
    // pointer is over this bar, the widget lands here instead: the gesture
    // Brian expects, without touching the packaged bar. The top bar's poof
    // still plays there; the widget shows up on this bar moments later.
    property var topLayoutSeen: null
    property var pendingAdoptions: null
    property real pendingAdoptionsTime: 0

    function entryKey(e) {
        return ((e && e.id) || "?") + ":" + ((e && e.instanceId) || "")
    }

    function watchTopLayout(parsed) {
        var topLayout = parsed && parsed.bar && parsed.bar.layout
        if (!topLayout || typeof topLayout !== "object") return
        if (bar.topLayoutSeen === null) {
            bar.topLayoutSeen = topLayout
            return
        }
        var keys = ["left", "centerBegin", "center", "centerEnd", "right", "tray"]
        var removed = []
        for (var k = 0; k < keys.length; k++) {
            var s = keys[k]
            var now = {}
            var entries = topLayout[s]
            if (Array.isArray(entries))
                for (var i = 0; i < entries.length; i++) now[entryKey(entries[i])] = true
            var before = bar.topLayoutSeen[s]
            if (!Array.isArray(before)) continue
            for (var j = 0; j < before.length; j++)
                if (!now[entryKey(before[j])]) removed.push(before[j])
        }
        bar.topLayoutSeen = topLayout
        if (!removed.length) return
        bar.pendingAdoptions = removed
        bar.pendingAdoptionsTime = Date.now()
        cursorProbe.running = true
    }

    function adoptEntry(entry, x, w) {
        // Only whole bar-widget entries arrive here; the CLI regenerates the
        // wrapper and leaves one already on this bar where it is.
        var cmd = [cliPath(), "adopt", entry.id,
                   "--entry-json", JSON.stringify(entry),
                   "--section", bandFor(x, w)]
        Commons.Util.execArgv(cmd)
    }

    Process {
        id: cursorProbe
        command: ["hyprctl", "cursorpos"]
        stdout: SplitParser {
            onRead: function(line) {
                var m = String(line).match(/^\s*(\d+)\s*,\s*(\d+)/)
                var pending = bar.pendingAdoptions
                bar.pendingAdoptions = null
                if (!m || !pending) return
                // A stale request (hyprctl never answered) adopts nothing.
                if (Date.now() - bar.pendingAdoptionsTime > 2000) return
                var x = parseInt(m[1], 10)
                var y = parseInt(m[2], 10)
                var h = bar.screen ? bar.screen.height : 1080
                var w = bar.screen ? bar.screen.width : 1920
                if (y < h - bar.height - Commons.Style.spaceReal(80)) return
                for (var i = 0; i < pending.length; i++)
                    adoptEntry(pending[i], x, w)
            }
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
        onLoaded: {
            bar.applyShellJson(text())
            try {
                bar.watchTopLayout(JSON.parse(text()))
            } catch (e) {
                // applyShellJson already kept the current look on a
                // malformed file; the watcher keeps its last baseline too.
            }
        }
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

    // ---- the drag ghost's window ----
    // Visual-only, whole-screen, click-through: the ghost follows the
    // pointer past this bar's edges (up to the top bar included) without
    // stealing the WidgetHost MouseArea's active pointer grab. Mirrors the
    // omarchy bar's own ghost window.
    PanelWindow {
        id: dragOverlay

        visible: bar.dragHost !== null
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "bottombar-drag-ghost"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        mask: Region {}

        // Landing tint over the top bar while a cross-bar drop is armed.
        Rectangle {
            visible: bar.dropKind === "top"
            anchors { top: parent.top; left: parent.left; right: parent.right }
            height: bar.topBarHeight
            color: {
                var a = Commons.Color.accent
                return Qt.rgba(a.r, a.g, a.b, 0.22)
            }
        }

        // The widget itself, at its bar size, following the pointer.
        Item {
            visible: bar.dragHost !== null
            x: Math.round(bar.dragX - bar.dragOffsetX)
            y: Math.round(bar.dragY - bar.dragOffsetY)
            width: bar.dragGhostW
            height: bar.dragGhostH
            // Pulled past the removal threshold, the ghost shrinks and dims:
            // let go now and the widget poofs away instead of moving.
            scale: bar.dropKind === "off" ? 0.82 : 1
            opacity: bar.dropKind === "off" ? 0.55 : 1

            Behavior on scale {
                NumberAnimation { duration: Commons.Style.duration(140); easing.type: Easing.OutCubic }
            }
            Behavior on opacity {
                NumberAnimation { duration: Commons.Style.duration(140); easing.type: Easing.OutCubic }
            }

            Image {
                anchors.fill: parent
                source: bar.dragGhostUrl
                fillMode: Image.Stretch
                smooth: true
                opacity: 0.84
            }
        }

        // The poof a dragged-off widget vanishes in: a copy of the ghost
        // (its own properties, no bindings) pops, swelling as it fades,
        // while the CLI writes the removal out of the layout.
        Image {
            id: poofImage
            visible: bar.poofPlaying
            source: bar.poofUrl
            x: bar.poofX
            y: bar.poofY
            width: bar.poofW
            height: bar.poofH
            fillMode: Image.Stretch
            smooth: true
            opacity: 0.9
            scale: 0.85
        }

        ParallelAnimation {
            id: poofAnim
            NumberAnimation {
                target: poofImage
                property: "opacity"
                to: 0
                duration: Commons.Style.duration(320)
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: poofImage
                property: "scale"
                to: 1.3
                duration: Commons.Style.duration(320)
                easing.type: Easing.OutCubic
            }
            onFinished: bar.poofPlaying = false
        }
    }
}
