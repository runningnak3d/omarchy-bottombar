#!/bin/bash
# Bottom bar theme reload. Install with:
#   omarchy hook install theme-set 20-bottombar-reload
# $1 holds the theme slug. omarchy-theme-set swaps the theme directory
# atomically, which the bar's FileView watchers cannot see, so poke the bar
# over quickshell IPC and let it re-read the theme TOMLs itself.
set -u

qs ipc -c bottombar call bottombar refresh >/dev/null 2>&1 || true
