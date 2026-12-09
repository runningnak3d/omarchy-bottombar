pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

// Compatibility bridge: the Style API surface the Omarchy shell provides
// (qs.Commons), approximated from the same sources for the standalone
// bottom bar: typography derives from the theme font base size with the
// shell's scale multipliers; cornerRadius mirrors Hyprland's
// decoration:rounding exactly like the shell's Style singleton does.
QtObject {
    id: root

    readonly property real fontScale: Math.max(1 / 12, Commons.Color.fontBaseSize / 12)

    function fontPx(mult) {
        return Math.max(1, Math.round(mult * 12 * fontScale))
    }

    function spaceReal(px) {
        const n = Number(px)
        if (!isFinite(n) || n <= 0) return 0
        return n * fontScale
    }

    function space(px) {
        const n = spaceReal(px)
        if (n <= 0) return 0
        return Math.max(1, Math.round(n))
    }

    property int cornerRadius: 8

    readonly property QtObject font: QtObject {
        readonly property string family: "monospace"
        readonly property int caption: fontPx(0.833)
        readonly property int bodySmall: fontPx(0.917)
        readonly property int body: fontPx(1.0)
        readonly property int subtitle: fontPx(1.083)
        readonly property int title: fontPx(1.167)
    }

    readonly property QtObject spacing: QtObject {
        readonly property int popupPadding: root.space(8)
    }

    property var roundingQuery: Process {
        command: ["bash", "-c", "exec hyprctl getoption decoration:rounding"]
        running: true
        stdout: SplitParser {
            onRead: function(data) {
                const m = String(data).match(/int:\s*(\d+)/)
                if (m) root.cornerRadius = parseInt(m[1], 10)
            }
        }
    }
}
