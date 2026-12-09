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

    // Topmost, above the loaded widget: in QML later siblings stack above
    // earlier ones, so this area gets every press first. Alt+press = the
    // bar's move gesture. A press WITHOUT Alt is rejected here
    // (mouse.accepted = false) and falls through to the widget below,
    // untouched: clicks, popups, tooltips and the cava panels behave
    // exactly as before. Alt must be held when the press lands; the
    // implicit grab then delivers every move to this area, even far
    // outside the bar window. hoverEnabled stays off so the widget keeps
    // its own hover (tooltips).
    MouseArea {
        id: dragArea
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        hoverEnabled: false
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
