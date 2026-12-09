import QtQuick
import qs.Commons as Commons

// One bar-widget slot, mirroring the contract Omarchy's Bar.qml injects:
//   moduleName / settings / vertical / fixedEdge / bar
// plus direct property injection for this bar's own plugins, which take
// plain properties (instanceId, channels, ...) rather than a settings
// object. The loaded component comes from a generated wrapper in .widgets/
// (see run.sh): the wrapper's explicit file:/ directory import gives the
// plugin's same-directory types their implicit context back, which a bare
// Loader source loses.
Item {
    id: host

    // The layout entry: { id, ...options }. The entry IS the settings
    // object Omarchy widgets expect (id + per-widget options).
    property var entry: ({})

    // Set by shell.qml: the bar root, for the drag gesture.
    property var barRoot: null

    readonly property string moduleId: (entry && entry.id) || ""
    readonly property string wrapperSource: moduleId
        ? ".widgets/" + moduleId.replace(/[^A-Za-z0-9_]/g, "_") + ".qml"
        : ""

    // Set by shell.qml: the bar surface shim (run, shell.updateEntryInline).
    property var barApi: null

    implicitWidth: loader.item && loader.item.visible ? loader.item.implicitWidth : 0
    implicitHeight: loader.item ? loader.item.implicitHeight : 0

    // Alt+drag = the bar's move gesture, mirroring the top bar's widget
    // dragging. A press WITHOUT Alt is rejected here (mouse.accepted =
    // false) so it falls through to the widget below, untouched: clicks,
    // popups, tooltips and the cava panels behave exactly as before. Alt
    // must be held when the press lands; the implicit grab then delivers
    // every move to this area, even far outside the bar window.
    MouseArea {
        id: dragArea
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        cursorShape: dragActive ? Qt.ClosedHandCursor : Qt.ArrowCursor
        property bool dragActive: false

        onPressed: function(mouse) {
            if (!(mouse.modifiers & Qt.AltModifier)) {
                mouse.accepted = false
                return
            }
            dragActive = true
            if (host.barRoot) host.barRoot.beginHostDrag(host, mouse.x, mouse.y)
        }
        onPositionChanged: function(mouse) {
            if (dragActive && host.barRoot) host.barRoot.moveHostDrag(host, mouse)
        }
        onReleased: function(mouse) {
            if (dragActive && host.barRoot) host.barRoot.endHostDrag(host, mouse)
            dragActive = false
        }
        onCanceled: {
            if (dragActive && host.barRoot) host.barRoot.cancelHostDrag(host)
            dragActive = false
        }
    }

    Loader {
        id: loader
        anchors.verticalCenter: parent.verticalCenter
        source: host.wrapperSource
        onStatusChanged: {
            if (status === Loader.Error)
                console.warn("bottombar: failed to load widget " + host.moduleId)
        }
        onLoaded: Qt.callLater(host.inject)
    }

    onEntryChanged: Qt.callLater(inject)

    function inject() {
        var target = loader.item
        if (!target || !host.entry) return

        // The Omarchy widget contract (Bar.qml's injectProps).
        if ("moduleName" in target) target.moduleName = host.moduleId
        if ("settings" in target) target.settings = host.entry
        if ("vertical" in target) target.vertical = false
        if ("fixedEdge" in target) target.fixedEdge = "center"
        if ("inTraySection" in target) target.inTraySection = false
        if ("bar" in target) target.bar = host.barApi

        // Direct options: this bar's own widgets take plain properties.
        for (var key in host.entry) {
            if (key === "id") continue
            if (key in target) target[key] = host.entry[key]
        }
    }
}
