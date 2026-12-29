"""Turns a project's settings into its flags file, its list of switches and the same list as JSON.

Plain functions, so tests/unit can call them. defs.bzl's macro writes what they return.
"""

load(":catalogue.bzl", "SWITCHES")

# The start of each config's name, so none is one the project has already: Bazel adds two configs of
# one name together.
PREFIX = "nala-"

def setting(state, value = None, why = "", ticket = ""):
    return struct(state = state, value = value, why = why, ticket = ticket)

def _as_setting(given):
    # A plain string is short for on(value).
    return setting("on", value = given) if type(given) == "string" else given

def _is_on(settings, name):
    switch = [s for s in SWITCHES if s.name == name][0]
    return _as_setting(settings.get(name, setting("on" if switch.on else "off"))).state == "on"

def problems(settings, prefix = PREFIX):
    """What is wrong with the settings, one sentence each; an empty list when nothing is."""
    known = {s.name: s for s in SWITCHES}
    found = []
    if [c for c in prefix.elems() if not (c.isalnum() or c in "-_")]:
        found.append("config_prefix '%s' can hold only letters, digits, - and _." % prefix)
    for name, given in settings.items():
        if name not in known:
            found.append("there is no switch named '%s'. The switches are: %s." % (name, ", ".join(sorted(known))))
            continue
        if type(given) not in ["string", "struct"]:
            found.append("%s: give it on(...), off(...) or a value in quotes." % name)
            continue
        switch, got = known[name], _as_setting(given)
        takes_value = switch.needs_value or switch.value != None
        if got.state == "off":
            if switch.on and not got.why.strip():
                found.append("%s is on by default, so turning it off needs a reason: off(\"why\")." % name)
            continue
        if got.value == None:
            if switch.needs_value:
                found.append("%s needs a value: %s" % (name, switch.what))
        elif not takes_value:
            found.append("%s takes no value: use on()." % name)
        elif not got.value or [c for c in " \t\r\n".elems() if c in got.value]:
            found.append("%s: its value is empty or has a space in it." % name)
    if not found and _is_on(settings, "pr-starts-from-main") and not _is_on(settings, "disk-cache"):
        found.append("pr-starts-from-main copies the disk cache, so it needs disk-cache on.")
    return found

def _flags(switch, value, prefix):
    lines = []
    for config, flag in switch.flags:
        command = "common:" + prefix + config if config else "common"
        if "{item}" in flag:
            lines += ["%s %s" % (command, flag.replace("{item}", item)) for item in value.split(",") if item]
        else:
            lines.append("%s %s" % (command, flag.replace("{value}", value or "")))
    return lines

def resolve(settings, prefix = PREFIX):
    """Each switch as the project has it: a list of dicts, in the catalogue's order."""
    out = []
    for switch in SWITCHES:
        default = setting("on" if switch.on else "off")
        got = _as_setting(settings.get(switch.name, default))
        is_on = got.state == "on"
        value = (got.value if got.value != None else switch.value) if is_on else None
        out.append({
            "name": switch.name,
            "group": switch.group,
            "what": switch.what.replace("{prefix}", prefix),
            "state": got.state,
            "default": default.state,
            "value": value,
            "why": got.why,
            "ticket": got.ticket,
            "evidence": switch.evidence,
            "flags": _flags(switch, value, prefix) if is_on else [],
        })
    return out

def _header(update):
    return ["Written by nala: don't edit it. To change it, edit the switches", "in the BUILD file and run: bazel run %s" % update]

def bazelrc(resolved, update, prefix = PREFIX):
    lines = ["# " + line for line in _header(update)]
    lines += ["", "# A CI run names {p}ci-main or {p}ci-pr. Both start from {p}ci.", "common:{p}ci-main --config={p}ci", "common:{p}ci-pr --config={p}ci"]
    lines = [line.replace("{p}", prefix) for line in lines]

    # Each config has a line even when every switch that writes to it is off, as Bazel refuses a
    # --config that no file defines.
    for config in ["ci", "remote", "local-tests", "full-run"]:
        lines.append("common:%s%s --announce_rc" % (prefix, config))
    for s in resolved:
        lines.append("")
        if s["state"] == "on":
            lines += ["# %s: %s" % (s["name"], s["what"])] + s["flags"]
        else:
            lines.append("# %s: off%s" % (s["name"], ". " + s["why"] if s["why"] else ""))
    return lines

def _cell(text):
    return text.replace("|", "\\|").replace("\n", " ")

def markdown(resolved, update):
    lines = ["# Bazel switches", "", "<!-- %s -->" % " ".join(_header(update)), ""]
    lines += ["| Switch | State | Value | What it does | Why, and what is known |", "|---|---|---|---|---|"]
    for s in resolved:
        state = s["state"] if s["state"] == s["default"] else "**%s** (default: %s)" % (s["state"], s["default"])
        notes = [n for n in [s["why"], s["ticket"], s["evidence"]] if n]
        lines.append("| `%s` | %s | %s | %s | %s |" % (
            s["name"],
            state,
            "`%s`" % _cell(s["value"]) if s["value"] else "",
            _cell(s["what"]),
            _cell(" ".join(notes)),
        ))
    return lines

def _quoted(path):
    # For bash. Bazel reads a ~/ at the start of a path as the home folder; bash doesn't, in quotes.
    home = path.startswith("~/")
    return ("\"${HOME}\"" if home else "") + "'%s'" % (path[1:] if home else path).replace("'", "'\\''")

def start_pr(resolved, update):
    """The script that fills the pull requests' disk cache from main's; None when its switch is off."""
    by_name = {s["name"]: s for s in resolved}
    if by_name["pr-starts-from-main"]["state"] != "on":
        return None
    script = _START_PR.replace("@cache@", _quoted(by_name["disk-cache"]["value"]))
    return ["#!/usr/bin/env bash"] + ["# " + line for line in _header(update)] + script.strip("\n").split("\n")

# A file goes into place whole and by its name alone, so runs can do this side by side, and with Bazel
# reading the folder. The contents (cas) go before the results that name them (ac).
_START_PR = """
# Run it before a pull request's Bazel: bash <this file>. It copies what main's disk cache has and
# the pull requests' lacks. Nothing is written to main's.
set -euo pipefail
cache=@cache@
if [[ ! -d ${cache}/main ]]; then
  echo "main's cache is empty: nothing to start from"
  exit 0
fi
mkdir -p "${cache}/pr"
new=$(mktemp -d "${cache}/new.XXXXXX")
trap 'rm -rf "${new}"' EXIT
files() { (cd "$1" && find "$2" -type f 2>/dev/null | LC_ALL=C sort) || true; }
copied=0
for part in cas ac; do
  LC_ALL=C comm -23 <(files "${cache}/main" "${part}") <(files "${cache}/pr" "${part}") >"${new}/list"
  [[ -s ${new}/list ]] || continue
  # Bazel may delete an old file meanwhile: tar then goes on with the rest.
  { tar -C "${cache}/main" -cf - -T "${new}/list" 2>/dev/null || true; } | tar -C "${new}" -xf -
  while IFS= read -r folder; do
    mkdir -p "${cache}/pr/${folder}"
    mv -f "${new}/${folder}"/* "${cache}/pr/${folder}/"
  done < <(sed 's|/[^/]*$||' "${new}/list" | sort -u)
  copied=$((copied + $(wc -l <"${new}/list")))
done
echo "copied ${copied} files from main's cache"
"""

def as_json(resolved):
    return json.encode_indent({"version": 1, "switches": resolved}, indent = "  ").split("\n")
