#!/bin/bash
# Launch the bottom bar: sync menu copies from the plugin repos (quickshell's
# type scanner skips symlinked QML files, so the menus must be real files),
# then exec quickshell.
cd "$(dirname "$0")"
cp -f "$HOME/.config/omarchy/plugins/swango.vu/VuOptionsMenu.qml" VuOptionsMenu.qml
cp -f "$HOME/.config/omarchy/plugins/swango.vu/VuOutlineBorder.qml" VuOutlineBorder.qml
cp -f "$HOME/.config/omarchy/plugins/swango.cava/CavaOptionsMenu.qml" CavaOptionsMenu.qml
cp -f "$HOME/.config/omarchy/plugins/swango.cava/CavaOutlineBorder.qml" CavaOutlineBorder.qml
cp -f "$HOME/.config/omarchy/plugins/swango.cava/NowPlayingPanel.qml" NowPlayingPanel.qml
cp -f "$HOME/.config/omarchy/plugins/swango.cava/LyricsService.qml" LyricsService.qml
cp -f "$HOME/.config/omarchy/plugins/swango.cava/LyricsPanel.qml" LyricsPanel.qml
cp -f "$HOME/.config/omarchy/plugins/swango.cava/ScopePanel.qml" ScopePanel.qml
cp -f "$HOME/.config/omarchy/plugins/swango.cava/scope-capture.py" scope-capture.py
exec qs -c bottombar
