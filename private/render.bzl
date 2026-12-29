"""Turns a project's settings into its flags file, its list of switches and the same list as JSON.

Plain functions, so tests/unit can call them. defs.bzl's macro writes what they return.
"""

load(":catalogue.bzl", "SWITCHES")

def setting(state, value = None, why = "", ticket = ""):
    return struct(state = state, value = value, why = why, ticket = ticket)

def _as_setting(given):
    # A plain string is short for on(value).
    return setting("on", value = given) if type(given) == "string" else given

def problems(settings):
    """What is wrong with the settings, one sentence each; an empty list when nothing is."""
    known = {s.name: s for s in SWITCHES}
    found = []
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
    return found

def _flags(switch, value):
    lines = []
    for config, flag in switch.flags:
        command = "common:" + config if config else "common"
        if "{item}" in flag:
            lines += ["%s %s" % (command, flag.replace("{item}", item)) for item in value.split(",") if item]
        else:
            lines.append("%s %s" % (command, flag.replace("{value}", value or "")))
    return lines

def resolve(settings):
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
            "what": switch.what,
            "state": got.state,
            "default": default.state,
            "value": value,
            "why": got.why,
            "ticket": got.ticket,
            "evidence": switch.evidence,
            "flags": _flags(switch, value) if is_on else [],
        })
    return out

def _header(update):
    return ["Written by bazel_switches: don't edit it. To change it, edit the switches", "in the BUILD file and run: bazel run %s" % update]

def bazelrc(resolved, update):
    lines = ["# " + line for line in _header(update)]
    lines += ["", "# A CI run names ci-main or ci-pr. Both start from ci.", "common:ci-main --config=ci", "common:ci-pr --config=ci"]

    # Each config has a line even when every switch that writes to it is off, as Bazel refuses a
    # --config that no file defines.
    for config in ["ci", "remote", "local-tests", "full-run"]:
        lines.append("common:%s --announce_rc" % config)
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

def as_json(resolved):
    return json.encode_indent({"version": 1, "switches": resolved}, indent = "  ").split("\n")
