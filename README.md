# Omarchy Bottom Bar

A second, fully Omarchy-compatible bar for the bottom edge of the screen.
It runs as its own Quickshell instance (`qs -c bottombar`) beside the stock
top bar, and the two share one plugin ecosystem: any plugin with a
`bar-widget` manifest can live on either bar — or move between them.

## What it does

- **Same plugins, both bars.** Widgets come from the same sources the top
  bar reads: user plugins in `~/.config/omarchy/plugins/` and packaged
  widgets from Omarchy. The layout lives in `~/.config/omarchy/
  bottombar.json` using the same section schema as the top bar (minus the
  tray section).
- **Drag-and-drop between bars.** Alt+press+drag a widget on the bottom bar
  to reorder it or drag it off to remove it; drag a top-bar widget down
  onto the bottom strip and an adopt watcher lands it there with its
  settings intact.
- **The `bottombar` CLI** (`~/.local/bin/bottombar`) manages the layout
  live, with no bar restart:
  - `bottombar put <id> [section] [--index|--before|--after]`
  - `bottombar move <id> [placement]` — within the bar, or `--to top` /
    `--to bottom` to cross bars
  - `bottombar remove/set/get/list [--all]/status/restart`
- **Glassy surface option** (`bottombar-glassy.lua`) enables Hyprland blur
  behind the bottom bar window.
- **Hot reload.** `bottombar.json` is watched and applied in place —
  writes are done in-place rather than atomically, because the watcher
  follows the inode.

## Install

```sh
git clone https://github.com/runningnak3d/omarchy-bottombar ~/.config/quickshell/bottombar
~/.config/quickshell/bottombar/run.sh
```

`run.sh` regenerates the widget-host wrappers on startup; `hooks-20-
bottombar-reload.sh` is a Hyprland config hook for reload dispatch.

The `Commons` and `Ui` symlinks point at `/usr/share/omarchy/shell/` so
the bar imports Omarchy's own component and style modules — an Omarchy
installation is a hard requirement.

## Files

| File | Role |
| --- | --- |
| `shell.qml` | The bar: layout, sections, drag-and-drop, WidgetHost loaders |
| `barlayout.py` | The layout engine behind the `bottombar` CLI |
| `run.sh` | Startup wrapper: wrapper regeneration + `qs -c bottombar` |
| `bottombar-glassy.lua` | Hyprland blur rules for the glassy surface |
| `hooks-20-bottombar-reload.sh` | Hyprland exec-once/reload hook |
