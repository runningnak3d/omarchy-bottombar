#!/usr/bin/env python3
"""Bottom bar layout manager — the bottom bar's counterpart to `omarchy bar`.

Edits ~/.config/omarchy/bottombar.json, which the running bar hot-reloads
(FileView, in-place writes), and generates the per-plugin wrapper QMLs into
.widgets/ the same way run.sh does at bar start. put/move/remove write the
wrapper BEFORE the layout entry lands, so the bar's Loader finds it the
moment the Repeater creates the slot — no restart.

Cross-bar moves round-trip through the official commands: `omarchy bar put`
places a widget on the top bar, and `omarchy plugin disable` takes one off
(for a bar widget, disable only drops its layout entry). The bottom bar
reads plugin manifests from disk directly, so a widget disabled on the top
bar still runs here.
"""

import json
import os
import re
import subprocess
import sys

HOME = os.path.expanduser("~")
LAYOUT = HOME + "/.config/omarchy/bottombar.json"
TOP_LAYOUT = HOME + "/.config/omarchy/shell.json"
BAR_DIR = HOME + "/.config/quickshell/bottombar"
WIDGETS_DIR = BAR_DIR + "/.widgets"
SECTIONS = ["left", "centerBegin", "center", "centerEnd", "right"]
TOP_SECTIONS = SECTIONS + ["tray"]
PLACEMENT_FLAGS = ["--section", "--index", "--before", "--after",
                   "--from-section", "--from-index", "--instance"]


def fail(msg):
    print(msg, file=sys.stderr)
    sys.exit(1)


def usage():
    print("""Usage: bottombar <command> [args...]

  put <id> [section] [placement]       Put a widget on the bottom bar,
                                       leaving one already there where it is
  adopt <id> --entry-json <json> [placement]
                                       Put a widget here with its options
                                       carried over whole (drag-outs from the
                                       top bar land through this)
  move <id> [section] [placement]      Move a widget within the bottom bar,
                                       or between bars with --to top|bottom
  remove <id> [--instance <iid>|--all]
                                       Take a widget off the bottom bar
  set <id> <key> <value> [--json] [placement]
                                       Set a per-widget option
  get <id> <key> [placement]           Print a per-widget option
  list [--all]                         Show the layout (both bars with --all)
  status                               Ask the running bar how it is
  regen                                Regenerate every wrapper (bar restart
                                       does this too)
  restart                              Restart the bottom bar service

Placement (as in `omarchy bar`):
  --section <section>                  Target section: left, centerBegin,
                                       center, centerEnd, or right
  --index <n>                          Target index
  --before <id> / --after <id>         Insert beside a widget
  --from-section <section>             Source section (which instance)
  --from-index <n>                     Source index
  --instance <iid>                     Address an entry by instanceId

Cross-bar:
  move <id> --to top [placement]       Bottom bar -> top bar
  move <id> --to bottom [placement]    Top bar -> bottom bar

The bottom bar has no tray section. A widget with no --section lands in its
manifest's defaultSection (centerEnd when it names none), and a section with
no --index or --before/--after takes the widget at its end.

Examples:
  bottombar put omarchy.speedtest
  bottombar put swango.cava --section center
  bottombar move swango.vu --instance right --section right
  bottombar move omarchy.clock --to top
  bottombar set swango.cava cells --json 28
""", file=sys.stderr)


# ------------------------------------------------------------- files and ids

def load_layout():
    try:
        with open(LAYOUT) as f:
            doc = json.load(f)
    except FileNotFoundError:
        fail(LAYOUT + " does not exist; start the bottom bar first (run.sh)")
    except json.JSONDecodeError as e:
        fail("malformed bottombar.json: " + str(e))
    layout = doc.get("layout")
    if not isinstance(layout, dict):
        fail("bottombar.json has no layout object")
    for s in SECTIONS:
        if not isinstance(layout.get(s), list):
            layout[s] = []
    return layout


def save_layout(layout):
    # In-place write (plain open "w"), never an atomic rename: the bar's
    # FileView watches the inode — the same reason shell.qml's layoutWriter
    # cats in place rather than mv'ing a temp file over it.
    try:
        with open(LAYOUT) as f:
            doc = json.load(f)
    except Exception:
        doc = {"version": 1}
    doc["layout"] = {s: layout[s] for s in SECTIONS}
    with open(LAYOUT, "w") as f:
        json.dump(doc, f, indent=2)
        f.write("\n")


def plugin_dir(pid):
    if pid.startswith("omarchy."):
        return "/usr/share/omarchy/shell/plugins/panels/" + pid[len("omarchy."):]
    return HOME + "/.config/omarchy/plugins/" + pid


def read_manifest(pid):
    path = os.path.join(plugin_dir(pid), "manifest.json")
    try:
        with open(path) as f:
            return json.load(f)
    except FileNotFoundError:
        fail(pid + " is not a known widget; run 'omarchy plugin list'")
    except json.JSONDecodeError as e:
        fail(pid + ": malformed manifest.json: " + str(e))


def default_section(manifest):
    meta = manifest.get("barWidget") or {}
    section = meta.get("defaultSection", "centerEnd")
    if section in SECTIONS and section != "center":
        return section
    return "centerEnd"


def wrapper_name(pid):
    return re.sub(r"[^A-Za-z0-9_]", "_", pid) + ".qml"


def gen_wrapper(pid, manifest):
    kinds = manifest.get("kinds") or []
    if "bar-widget" not in kinds:
        fail(pid + " is not a bar widget (kinds: " + ", ".join(kinds or ["none"]) + ")")
    entry = (manifest.get("entryPoints") or {}).get("barWidget")
    if not entry or not str(entry).endswith(".qml"):
        fail(pid + ": entryPoints.barWidget must name a .qml file")
    os.makedirs(WIDGETS_DIR, exist_ok=True)
    component = str(entry)[:-4]
    with open(os.path.join(WIDGETS_DIR, wrapper_name(pid)), "w") as f:
        f.write('import QtQuick\nimport "file:%s" as P\nP.%s { }\n'
                % (plugin_dir(pid), component))


def drop_wrapper(pid):
    try:
        os.remove(os.path.join(WIDGETS_DIR, wrapper_name(pid)))
    except FileNotFoundError:
        pass


def regen():
    layout = load_layout()
    ids = set()
    for section in SECTIONS:
        for entry in layout[section]:
            if isinstance(entry, dict) and entry.get("id"):
                ids.add(entry["id"])
    try:
        names = os.listdir(WIDGETS_DIR)
    except FileNotFoundError:
        names = []
    for name in names:
        if name.endswith(".qml"):
            os.remove(os.path.join(WIDGETS_DIR, name))
    for pid in sorted(ids):
        gen_wrapper(pid, read_manifest(pid))
    print("regenerated %d wrappers" % len(ids))


# ------------------------------------------------------------------- entries

def entry_id(entry):
    return entry.get("id") if isinstance(entry, dict) else None


def find_entries(layout, pid, instance=None, section=None):
    """Every (section, index) whose entry matches id (and instanceId)."""
    hits = []
    for s in (SECTIONS if section is None else [section]):
        for i, entry in enumerate(layout[s]):
            if entry_id(entry) != pid:
                continue
            if instance is not None and (entry or {}).get("instanceId") != instance:
                continue
            hits.append((s, i))
    return hits


def on_top_bar(pid):
    try:
        with open(TOP_LAYOUT) as f:
            top = json.load(f)
    except Exception:
        return False
    layout = (top.get("bar") or {}).get("layout") or {}
    for entries in layout.values():
        if not isinstance(entries, list):
            continue
        for entry in entries:
            if entry_id(entry) == pid:
                return True
    return False


# ----------------------------------------------------------------- placement

def parse_placement(args, allow_tray=False):
    """Split [positional section] + placement flags off an argument list."""
    valid = TOP_SECTIONS if allow_tray else SECTIONS
    placement = {"section": "", "index": None, "before": "", "after": "",
                 "fromSection": "", "fromIndex": None, "instance": None}
    positional = ""
    rest = list(args)
    if rest and not rest[0].startswith("-"):
        positional = rest.pop(0)
        if positional not in valid:
            fail("section must be one of: " + ", ".join(valid))
    while rest:
        flag = rest.pop(0)
        if flag not in PLACEMENT_FLAGS and flag not in ("--to", "-h", "--help"):
            fail("unknown option: " + flag)
        if flag in ("-h", "--help"):
            usage()
            sys.exit(0)
        if not rest:
            fail(flag + " requires a value")
        value = rest.pop(0)
        if flag == "--section":
            if value not in valid:
                fail("section must be one of: " + ", ".join(valid))
            placement["section"] = value
        elif flag == "--index":
            if not re.match(r"^[0-9]+$", value):
                fail("index must be a non-negative integer")
            placement["index"] = int(value)
        elif flag == "--before":
            placement["before"] = value
        elif flag == "--after":
            placement["after"] = value
        elif flag == "--from-section":
            if value not in valid:
                fail("section must be one of: " + ", ".join(valid))
            placement["fromSection"] = value
        elif flag == "--from-index":
            if not re.match(r"^[0-9]+$", value):
                fail("index must be a non-negative integer")
            placement["fromIndex"] = int(value)
        elif flag == "--instance":
            placement["instance"] = value
        elif flag == "--to":
            if value not in ("top", "bottom"):
                fail("--to must be top or bottom")
            placement["to"] = value
    if positional and placement["section"]:
        fail("specify a section positionally or with --section, not both")
    if placement["before"] and placement["after"]:
        fail("use only one of --before or --after")
    if positional:
        placement["section"] = positional
    return placement


def resolve_target(layout, pid, placement, fallback_section, manifest):
    """Where an insert lands: {section, index}, or an error string."""
    section = placement["section"] or fallback_section
    relative = placement["before"] or placement["after"]
    if relative:
        hits = find_entries(layout, relative, section=section or None)
        if not hits:
            hits = find_entries(layout, relative)
        if not hits:
            return {"error": "could not find target widget " + relative}
        s, i = hits[0]
        return {"section": s, "index": i + (1 if placement["after"] else 0)}
    entries = layout[section]
    if placement["index"] is not None:
        return {"section": section,
                "index": min(max(placement["index"], 0), len(entries))}
    return {"section": section, "index": len(entries)}


def insert_entry(layout, entry, target):
    layout[target["section"]].insert(target["index"], entry)


def take_entry(layout, pid, placement):
    """Remove and return (entry, section, index), or (error, None, None)."""
    if placement["fromIndex"] is not None:
        section = placement["fromSection"] or placement["section"]
        if not section:
            return "from-index requires from-section", None, None
        if section not in SECTIONS:
            return "the bottom bar has no section " + section, None, None
        entries = layout[section]
        index = placement["fromIndex"]
        if index >= len(entries) or entry_id(entries[index]) != pid:
            return "no %s at %s[%d]" % (pid, section, index), None, None
        return entries.pop(index), section, index
    hits = find_entries(layout, pid, placement["instance"],
                        placement["fromSection"] or None)
    if not hits:
        return "could not find widget " + pid + \
            (" instance " + placement["instance"] if placement["instance"] else ""), None, None
    if placement["instance"] is None and placement["fromSection"] == "" \
            and len(hits) > 1:
        return pid + " is on the bar " + str(len(hits)) + \
            " times; name one with --instance or --from-section", None, None
    s, i = hits[0]
    return layout[s].pop(i), s, i


# ------------------------------------------------------------------ commands

def cmd_put(pid, placement):
    layout = load_layout()
    if find_entries(layout, pid, placement["instance"]):
        # Same answer `omarchy bar put` gives: a widget already on the bar
        # is left where its owner put it.
        print(pid + " is on the bar")
        return
    manifest = read_manifest(pid)
    target = resolve_target(layout, pid, placement,
                            default_section(manifest), manifest)
    if "error" in target:
        fail(target["error"])
    # Wrapper first, layout second: the bar reloads the layout the moment
    # the file lands, and the Loader must find the wrapper waiting.
    gen_wrapper(pid, manifest)
    insert_entry(layout, {"id": pid}, target)
    save_layout(layout)
    print(pid + " is on the bottom bar (" + target["section"] + ")")


def cmd_adopt(pid, entry_json, placement):
    """Put a widget here with its entry carried over whole — the options
    it had on the bar it came from (cities, format, pinned, ...) survive."""
    try:
        entry = json.loads(entry_json)
    except json.JSONDecodeError as e:
        fail("entry is not valid JSON: " + str(e))
    if not isinstance(entry, dict) or entry.get("id") != pid:
        fail("entry json must be an object whose id is " + pid)
    layout = load_layout()
    if find_entries(layout, pid, entry.get("instanceId")):
        print(pid + " is on the bottom bar already")
        return
    manifest = read_manifest(pid)
    target = resolve_target(layout, pid, placement,
                            default_section(manifest), manifest)
    if "error" in target:
        fail(target["error"])
    gen_wrapper(pid, manifest)
    insert_entry(layout, entry, target)
    save_layout(layout)
    print(pid + " adopted onto the bottom bar (" + target["section"] + ")")


def cmd_move(pid, placement):
    to_bar = placement.get("to")
    if to_bar == "top":
        move_to_top(pid, placement)
        return
    if to_bar == "bottom":
        move_to_bottom(pid, placement)
        return
    layout = load_layout()
    entry, source_section, source_index = take_entry(layout, pid, placement)
    if entry is None:
        fail(source_section)
    target = resolve_target(layout, pid, placement,
                            source_section, read_manifest(pid))
    if "error" in target:
        # Put it back before failing, the way the shell's moveBarEntry does.
        layout[source_section].insert(source_index, entry)
        save_layout(layout)
        fail(target["error"])
    insert_entry(layout, entry, target)
    save_layout(layout)
    print(pid + " moved to " + target["section"])


def omarchy_bar_put(pid, placement):
    args = ["omarchy", "bar", "put", pid]
    if placement["section"]:
        args += ["--section", placement["section"]]
    if placement["index"] is not None:
        args += ["--index", str(placement["index"])]
    if placement["before"]:
        args += ["--before", placement["before"]]
    if placement["after"]:
        args += ["--after", placement["after"]]
    result = subprocess.run(args, capture_output=True, text=True)
    if result.returncode != 0:
        fail("omarchy bar put failed: " +
             (result.stderr or result.stdout).strip())
    print(result.stdout.strip())


def move_to_top(pid, placement):
    # Top bar first: if that fails, the bottom bar is untouched.
    omarchy_bar_put(pid, placement)
    layout = load_layout()
    hits = find_entries(layout, pid, placement["instance"])
    if not hits:
        return
    for s, i in sorted(hits, reverse=True):
        layout[s].pop(i)
    if not find_entries(layout, pid):
        drop_wrapper(pid)
    save_layout(layout)
    print(pid + " taken off the bottom bar")


def move_to_bottom(pid, placement):
    if not on_top_bar(pid):
        # Nothing to take off the top bar; this is just a put.
        cmd_put(pid, placement)
        return
    cmd_put(pid, placement)
    result = subprocess.run(["omarchy", "plugin", "disable", pid],
                            capture_output=True, text=True)
    if result.returncode != 0:
        print("warning: widget is on both bars — could not disable on top: " +
              (result.stderr or result.stdout).strip(), file=sys.stderr)
    else:
        print(pid + " taken off the top bar")


def cmd_remove(pid, placement):
    layout = load_layout()
    hits = find_entries(layout, pid, placement["instance"])
    if not hits:
        fail(pid + " is not on the bottom bar")
    if placement["instance"] is None and len(hits) > 1 and "--all" not in sys.argv:
        fail(pid + " is on the bar " + str(len(hits)) +
             " times; name one with --instance, or pass --all")
    for s, i in sorted(hits, reverse=True):
        layout[s].pop(i)
    if not find_entries(layout, pid):
        drop_wrapper(pid)
    save_layout(layout)
    print(pid + " taken off the bottom bar")


def cmd_set(pid, key, value, as_json, placement):
    try:
        parsed = json.loads(value) if as_json else value
    except json.JSONDecodeError as e:
        fail("value is not valid JSON: " + str(e))
    layout = load_layout()
    hits = find_entries(layout, pid, placement["instance"],
                        placement["fromSection"] or None)
    if not hits:
        fail("could not find widget " + pid)
    if len(hits) > 1 and placement["instance"] is None:
        fail(pid + " is on the bar " + str(len(hits)) +
             " times; name one with --instance")
    s, i = hits[0]
    layout[s][i][key] = parsed
    save_layout(layout)
    print(s + "[" + str(i) + "]." + key + " set")


def cmd_get(pid, key, placement):
    layout = load_layout()
    hits = find_entries(layout, pid, placement["instance"],
                        placement["fromSection"] or None)
    if not hits:
        fail("could not find widget " + pid)
    s, i = hits[0]
    if key not in layout[s][i]:
        fail(pid + " has no option " + key)
    print(json.dumps(layout[s][i][key]))


def cmd_list(show_all):
    def render(section, entries, indent):
        if not entries:
            return
        print(indent + section + ":")
        for entry in entries:
            if not isinstance(entry, dict):
                continue
            label = "  " + entry.get("id", "?")
            extras = []
            if entry.get("instanceId"):
                extras.append("[" + str(entry["instanceId"]) + "]")
            for k, v in entry.items():
                if k in ("id", "instanceId"):
                    continue
                extras.append(k + "=" + json.dumps(v))
            print(indent + "  " + label + (" " + " ".join(extras) if extras else ""))

    print("bottom bar:")
    layout = load_layout()
    for s in SECTIONS:
        render(s, layout[s], "  ")
    if show_all:
        print("top bar:")
        try:
            with open(TOP_LAYOUT) as f:
                top = json.load(f)
        except Exception:
            print("  (could not read shell.json)")
            return
        for s, entries in (top.get("bar") or {}).get("layout", {}).items():
            if s in TOP_SECTIONS:
                render(s, entries if isinstance(entries, list) else [], "  ")


def cmd_status():
    result = subprocess.run(["qs", "ipc", "-c", "bottombar",
                             "call", "bottombar", "status"],
                            capture_output=True, text=True)
    print((result.stdout or result.stderr).strip())


def cmd_restart():
    result = subprocess.run(["systemctl", "--user", "restart", "bottombar.service"],
                            capture_output=True, text=True)
    if result.returncode != 0:
        # The transient unit may have gone; fall back to relaunching it.
        subprocess.run(["systemd-run", "--user", "--unit=bottombar",
                        "bash", BAR_DIR + "/run.sh"])
    print("bottom bar restarted")


def main():
    if len(sys.argv) < 2 or sys.argv[1] in ("-h", "--help"):
        usage()
        sys.exit(0 if len(sys.argv) >= 2 else 1)
    command, rest = sys.argv[1], sys.argv[2:]

    if command == "regen":
        regen()
    elif command == "status":
        cmd_status()
    elif command == "restart":
        cmd_restart()
    elif command == "list":
        cmd_list("--all" in rest)
    elif command in ("put", "move", "remove", "set", "get", "adopt"):
        if not rest:
            fail(command + " requires a widget id")
        pid = rest.pop(0)
        if command == "adopt":
            if "--entry-json" not in rest:
                fail("adopt requires --entry-json")
            entry_json = rest[rest.index("--entry-json") + 1]
            del rest[rest.index("--entry-json"):rest.index("--entry-json") + 2]
            placement = parse_placement(rest)
            cmd_adopt(pid, entry_json, placement)
        elif command in ("put", "move"):
            allow_tray = command == "move" and "--to" in rest and "top" in rest
            placement = parse_placement(rest, allow_tray)
            (cmd_put if command == "put" else cmd_move)(pid, placement)
        elif command == "remove":
            rest = [a for a in rest if a != "--all"]
            placement = parse_placement(rest)
            cmd_remove(pid, placement)
        elif command == "set":
            as_json = "--json" in rest
            rest = [a for a in rest if a != "--json"]
            if len(rest) < 2:
                fail("set requires a key and a value")
            key, value = rest.pop(0), rest.pop(0)
            placement = parse_placement(rest)
            cmd_set(pid, key, value, as_json, placement)
        elif command == "get":
            if not rest:
                fail("get requires a key")
            key = rest.pop(0)
            placement = parse_placement(rest)
            cmd_get(pid, key, placement)
    else:
        usage()
        fail("unknown command: " + command)


if __name__ == "__main__":
    main()
