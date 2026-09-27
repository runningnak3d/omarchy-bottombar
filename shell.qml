import QtQuick
import Quickshell
import qs.Commons

// Brian's bottom bar — hosts the meter plugins at the bottom edge.
// Run: qs -c bottombar   (autostarted via ~/.config/hypr/autostart.lua)
// Meter components resolve via same-directory symlinks into the plugin repos.
// Height and background track the live Omarchy theme (Commons bridge).
PanelWindow {
    id: bar

    anchors {
        bottom: true
        left: true
        right: true
    }

    implicitHeight: Color.barHeightScaled
    exclusiveZone: implicitHeight
    color: Qt.rgba(Color.barBackground.r, Color.barBackground.g,
                   Color.barBackground.b, Color.barBackgroundAlpha)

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
}
