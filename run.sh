#!/bin/bash
# Launch the bottom bar. The wrapper generation for every plugin in the
# layout lives in barlayout.py (same engine `bottombar put` uses, so a
# widget put at runtime and one present at start get identical wrappers:
# an explicit file:/ directory import that restores the plugin's
# same-directory type resolution, which a bare Loader source loses).
# Layout: ~/.config/omarchy/bottombar.json (hot-reloads; `bottombar put`
# or hand-editing an entry there updates the running bar).
set -euo pipefail
cd "$(dirname "$0")"

python3 barlayout.py regen

exec qs -c bottombar
