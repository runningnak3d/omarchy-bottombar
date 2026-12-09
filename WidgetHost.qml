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

    // The loaded widget, as a real property: ids are component-scoped, so
    // code outside this file (the bar's drag machinery) must reach the
    // widget through a declared property, not through `loader`.
    readonly property var widgetItem: loader ? loader.item : null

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

    // The press surface, mirroring the packaged Bar.qml slot. This area
    // takes every LEFT press (widgets never see raw left presses), gives
    // press feedback through heldButtons, starts a drag once the pointer
    // moves past a threshold, and on a click-length release forwards the
    // click: to a registered click target first, or by letting the
    // composed click fall through to the widget's own MouseArea - the same
    // two paths the packaged bar's onClicked uses. Right and middle
    // buttons pass beneath it untouched (acceptedButtons is left-only),
    // and hoverEnabled stays off so widgets keep their own hover.
    //
    // (An earlier revision gated the drag on Alt — dead on arrival: a
    // layer surface without keyboard focus never receives key events, so
    // mouse.modifiers is always empty. The packaged gesture is
    // threshold-only for exactly this reason.)
    MouseArea {
        id: dragArea
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        propagateComposedEvents: true
        hoverEnabled: false

        property bool dragging: false
        property bool suppressClick: false
        property var heldTarget: null
        property real pressedX: 0
        property real pressedY: 0
        readonly property real dragThreshold: Commons.Style.space(4)

        onPressed: function(mouse) {
            dragging = false
            suppressClick = false
            pressedX = mouse.x
            pressedY = mouse.y
            heldTarget = host.clickTargetAt(mouse.x, mouse.y)
            if (heldTarget && "heldButtons" in heldTarget)
                heldTarget.heldButtons = mouse.button
        }

        onPositionChanged: function(mouse) {
            if (!(mouse.buttons & Qt.LeftButton)) return
            var distance = Math.abs(mouse.x - pressedX) + Math.abs(mouse.y - pressedY)
            if (distance >= dragThreshold && !dragging) {
                dragging = true
                unhold()
                if (host.barRoot) host.barRoot.beginHostDrag(host, pressedX, pressedY)
            }
            // Every move during the drag updates the ghost, the caret and
            // the landing zone - beginHostDrag only arms the drag.
            if (dragging && host.barRoot) host.barRoot.moveHostDrag(host, mouse)
        }

        onReleased: function(mouse) {
            if (dragging) {
                suppressClick = true
                if (host.barRoot) host.barRoot.endHostDrag(host, mouse)
            }
            dragging = false
            unhold()
        }

        onClicked: function(mouse) {
            if (suppressClick) {
                suppressClick = false
                mouse.accepted = true
                return
            }
            // The packaged order: an explicit target first, then the
            // click falls into the widget below.
            if (!host.pressClickTarget(mouse.button, mouse.x, mouse.y))
                mouse.accepted = false
        }

        onCanceled: {
            if (dragging) {
                suppressClick = true
                if (host.barRoot) host.barRoot.cancelHostDrag(host)
            }
            dragging = false
            unhold()
        }

        function unhold() {
            if (heldTarget && "heldButtons" in heldTarget)
                heldTarget.heldButtons = Qt.NoButton
            heldTarget = null
        }
    }

    // ---- the packaged click protocol ----
    // Widgets register their clickable items on the bar (WidgetButton does
    // this through bar.registerClickTarget); the bar hands a click-length
    // release to the registered target under the point, matching the
    // packaged hit test.
    function clickTargetAt(x, y) {
        var targets = (host.barApi && host.barApi.clickTargets) || []
        for (var i = targets.length - 1; i >= 0; i--) {
            var target = targets[i]
            if (!target || target.visible === false || target.opacity === 0) continue
            if (target.interactive === false || target.pressable === false) continue
            if (target.concealed === true) continue
            if (typeof target.triggerPress !== "function") continue
            if (Commons.Util.itemContainsPoint(target, host, x, y)) return target
        }
        var item = host.widgetItem
        if (item && typeof item.triggerPress === "function") return item
        return null
    }

    function pressClickTarget(button, x, y) {
        var target = host.clickTargetAt(x, y)
        if (!target) return false
        target.triggerPress(button)
        return true
    }

    function inject() {
        var target = loader.item
        if (!target || !host.entry) return

        // The Omarchy widget contract (Bar.qml's injectProps). A widget
        // may declare any of these readonly (these hosts are always
        // horizontal and center-anchored, so plugins written for this bar
        // alone mark them readonly), and one readonly property must not
        // cost the widget its bar reference or its settings — each
        // assignment is guarded.
        function set(key, value) {
            try { target[key] = value } catch (e) {}
        }
        if ("moduleName" in target) set("moduleName", host.moduleId)
        if ("settings" in target) set("settings", host.entry)
        if ("bar" in target) set("bar", host.barApi)
        if ("vertical" in target) set("vertical", false)
        if ("fixedEdge" in target) set("fixedEdge", "center")
        if ("inTraySection" in target) set("inTraySection", false)

        // Direct options: this bar's own widgets take plain properties.
        for (var key in host.entry) {
            if (key === "id") continue
            if (key in target) set(key, host.entry[key])
        }
    }
}
