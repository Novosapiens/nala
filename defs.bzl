"""nala: writes a project's Bazel flags from switches, and the list of them."""

load("@bazel_lib//lib:write_source_files.bzl", "write_source_files")
load("@bazel_skylib//rules:write_file.bzl", "write_file")
load("//private:render.bzl", "PREFIX", "as_json", "bazelrc", "markdown", "problems", "resolve", "setting", "start_pr")

def on(value = None, why = "", ticket = ""):
    """Turns a switch on.

    Args:
      value: the switch's value, for one that takes a value; its default when left out
      why: why, for the list
      ticket: a link to the work behind it
    """
    return setting("on", value = value, why = why, ticket = ticket)

def off(why = "", ticket = ""):
    """Turns a switch off.

    Args:
      why: why; required for a switch that is on by default
      ticket: a link to the work that will make it good enough to turn on again
    """
    return setting("off", why = why, ticket = ticket)

def nala(name, settings = {}, config_prefix = PREFIX, **kwargs):
    """Writes <name>.bazelrc, <name>.md and <name>.json in the calling package.

    With pr-starts-from-main on, also <name>.start-pr.sh.

    `bazel run :<name>.update` writes them, and a test fails when one is out of date.

    Args:
      name: the files' name
      settings: switch name to on(...), off(...) or a value in quotes. A switch left out keeps its
        default.
      config_prefix: the start of each config's name, as in --config=nala-ci-pr. "" gives ci-pr, for a
        project that has no config named ci or remote of its own.
      **kwargs: passed to write_source_files (tags, visibility)
    """
    wrong = problems(settings, config_prefix)
    if wrong:
        fail("nala(name = \"%s\"):\n  - %s" % (name, "\n  - ".join(wrong)))
    update = "//%s:%s.update" % (native.package_name(), name)
    resolved = resolve(settings, config_prefix)
    files = {
        name + ".bazelrc": bazelrc(resolved, update, config_prefix),
        name + ".md": markdown(resolved, update),
        name + ".json": as_json(resolved),
    }
    script = start_pr(resolved, update)
    if script:
        files[name + ".start-pr.sh"] = script
    for file, lines in files.items():
        write_file(
            name = "_" + file,
            out = "_new_" + file,
            content = lines + [""],
            newline = "unix",
            visibility = ["//visibility:private"],
        )
    write_source_files(
        name = name + ".update",
        files = {file: ":_" + file for file in files},
        **kwargs
    )
