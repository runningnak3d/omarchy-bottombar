#!/bin/bash
# Launch the bottom bar. Generates a wrapper per referenced plugin into
# .widgets/ — the wrapper's explicit file:/ directory import restores the
# plugin's same-directory type resolution, which a bare Loader source
# loses — then execs quickshell.
# Layout: ~/.config/omarchy/bottombar.json (hot-reloads; adding an entry
# there and re-running this script is enough to pick up a new widget).
set -euo pipefail
cd "$(dirname "$0")"

LAYOUT="$HOME/.config/omarchy/bottombar.json"

python3 - "$LAYOUT" <<'EOF'
import json, os, re, sys

layout_path = sys.argv[1]
with open(layout_path) as f:
    layout = json.load(f).get("layout", {})

ids = set()
for section in layout.values():
    for entry in section:
        if entry.get("id"):
            ids.add(entry["id"])

home = os.path.expanduser("~")
widgets_dir = ".widgets"
os.makedirs(widgets_dir, exist_ok=True)
for name in os.listdir(widgets_dir):
    if name.endswith(".qml"):
        os.remove(os.path.join(widgets_dir, name))

for pid in sorted(ids):
    if pid.startswith("omarchy."):
        plugin_dir = "/usr/share/omarchy/shell/plugins/panels/" + pid[len("omarchy."):]
    else:
        plugin_dir = home + "/.config/omarchy/plugins/" + pid
    manifest = os.path.join(plugin_dir, "manifest.json")
    with open(manifest) as f:
        entry = json.load(f)["entryPoints"]["barWidget"]
    if not entry.endswith(".qml"):
        raise SystemExit(f"{pid}: entryPoints.barWidget must name a .qml file, got {entry!r}")

    name = re.sub(r"[^A-Za-z0-9_]", "_", pid)
    component = entry[:-4]  # the type name is the file name
    with open(os.path.join(widgets_dir, name + ".qml"), "w") as f:
        f.write(f'import QtQuick\nimport "file:{plugin_dir}" as P\nP.{component} {{ }}\n')
EOF

exec qs -c bottombar
