#!/bin/bash
# Launch the bottom bar: sync menu copies from the plugin repos (quickshell's
# type scanner skips symlinked QML files, so the menus must be real files),
# then exec quickshell.
cd "$(dirname "$0")"
cp -f "$HOME/.config/omarchy/plugins/swango.vu/VuOptionsMenu.qml" VuOptionsMenu.qml
cp -f "$HOME/.config/omarchy/plugins/swango.cava/CavaOptionsMenu.qml" CavaOptionsMenu.qml
exec qs -c bottombar
