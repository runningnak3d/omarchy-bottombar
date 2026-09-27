pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Compatibility bridge: the same Color API surface the Omarchy shell's
// qs.Commons provides, implemented by watching the live theme state so the
// standalone bottom bar re-themes when Omarchy's theme swaps.
QtObject {
    id: root

    readonly property string themeDir: Quickshell.env("HOME") + "/.local/state/omarchy/current/theme"

    // Foundational palette (colors.toml). Values match the shell's defaults
    // until the file parses.
    property color foreground: "#cacccc"
    property color background: "#101315"
    property color accent: "#82FB9C"
    property color urgent: "#a55555"
    property color muted: "#707880"

    // [bar] surface values (shell.toml)
    property color barBackground: "#0B0C16"
    property real barBackgroundAlpha: 1.0

    // [popups] surface values (composed like the shell's Color singleton)
    property color popupsBackground: "#101315"
    property real popupsBackgroundAlpha: 1.0
    property color popupsText: "#cacccc"
    property color popupsBorder: "#707880"
    property real popupsBorderAlpha: 1.0

    readonly property QtObject popups: QtObject {
        readonly property color background: Qt.rgba(
            root.popupsBackground.r, root.popupsBackground.g,
            root.popupsBackground.b, root.popupsBackgroundAlpha)
        readonly property color text: root.popupsText
        readonly property color border: Qt.rgba(
            root.popupsBorder.r, root.popupsBorder.g,
            root.popupsBorder.b, root.popupsBorderAlpha)
    }

    // Cross-axis bar sizing (shell.toml): size-horizontal is defined at font
    // base-size 12 and scales with the theme font.
    property int fontBaseSize: 10
    property int barSizeHorizontal: 26
    readonly property int barHeightScaled: Math.round(
        barSizeHorizontal * (fontBaseSize > 0 ? fontBaseSize / 12 : 1))

    function parseToml(text) {
        const out = {}; let section = "";
        const lines = text.split("\n");
        for (let i = 0; i < lines.length; i++) {
            let line = lines[i].trim();
            if (line.length === 0 || line.startsWith("#")) continue;
            const sec = line.match(/^\[([^\]]+)\]$/);
            if (sec) { section = sec[1]; continue; }
            const kv = line.match(/^([A-Za-z0-9_-]+)\s*=\s*(.*)$/);
            if (!kv) continue;
            let val = kv[2].trim();
            const hash = val.indexOf(" #");
            if (hash >= 0) val = val.substring(0, hash).trim();
            val = val.replace(/^"(.*)"$/, "$1");
            out[section + "." + kv[1]] = val;
        }
        return out;
    }

    function applyColors(text) {
        const t = parseToml(text);
        if (t["foreground"]) foreground = t["foreground"];
        if (t["background"]) background = t["background"];
        if (t["accent"]) accent = t["accent"];
        if (t["urgent"]) urgent = t["urgent"];
        if (t["muted"]) muted = t["muted"];
    }

    function applyShell(text) {
        const t = parseToml(text);
        if (t["bar.background"]) barBackground = t["bar.background"];
        const a = Number(t["bar.background-alpha"]);
        if (isFinite(a)) barBackgroundAlpha = Math.max(0, Math.min(1, a));
        const f = Number(t["font.base-size"]);
        if (isFinite(f) && f > 0) fontBaseSize = f;
        const s = Number(t["bar.size-horizontal"]);
        if (isFinite(s) && s > 0) barSizeHorizontal = s;

        if (t["popups.background"]) popupsBackground = t["popups.background"];
        const pa = Number(t["popups.background-alpha"]);
        if (isFinite(pa)) popupsBackgroundAlpha = Math.max(0, Math.min(1, pa));
        if (t["popups.text"]) popupsText = t["popups.text"];
        if (t["popups.border"]) popupsBorder = t["popups.border"];
        const ba = Number(t["popups.border-alpha"]);
        if (isFinite(ba)) popupsBorderAlpha = Math.max(0, Math.min(1, ba));
    }

    property FileView colorsWatcher: FileView {
        path: root.themeDir + "/colors.toml"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.applyColors(text())
        Component.onCompleted: reload()
    }

    property string themeShellToml: ""
    property string userShellToml: ""

    // Apply theme first, then user overrides, deterministically — regardless
    // of which FileView finished loading first.
    function recomputeShell() {
        applyShellDefaults();
        if (themeShellToml.length > 0) applyShell(themeShellToml);
        if (userShellToml.length > 0) applyShell(userShellToml);
    }

    function applyShellDefaults() {
        barBackground = "#0B0C16";
        barBackgroundAlpha = 1.0;
        fontBaseSize = 12;
        barSizeHorizontal = 26;
    }

    property FileView shellWatcher: FileView {
        path: root.themeDir + "/shell.toml"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { root.themeShellToml = text(); root.recomputeShell(); }
        Component.onCompleted: reload()
    }

    // User overrides layer on top of the theme file (Omarchy merge order:
    // this is where [font] base-size actually lives for most setups).
    property FileView userShellWatcher: FileView {
        path: Quickshell.env("HOME") + "/.config/omarchy/shell.toml"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { root.userShellToml = text(); root.recomputeShell(); }
        Component.onCompleted: reload()
    }
}
