"""Tests of the settings' checks and of what they turn into."""

load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")
load("//:defs.bzl", "off", "on")
load("//private:catalogue.bzl", "SWITCHES")
load("//private:render.bzl", "bazelrc", "markdown", "problems", "resolve", "start_pr")

def _get(settings, name):
    return [s for s in resolve(settings) if s["name"] == name][0]

def _problems_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, [], problems({}))
    asserts.equals(env, [], problems({"disk-cache": "/cache", "retries": on(), "compression": off(), "no-network": off("tests call a server")}))
    for settings, says in [
        ({"disk-cash": on()}, "no switch named 'disk-cash'"),
        ({"no-network": off()}, "needs a reason"),
        ({"no-network": off("  ")}, "needs a reason"),
        ({"remote-run": on()}, "needs a value"),
        ({"compression": on("zstd")}, "takes no value"),
        ({"disk-cache": "/a b"}, "has a space"),
        ({"disk-cache": "/a\nstartup --x"}, "has a space"),
        ({"compression": True}, "give it on(...)"),
        ({"pr-starts-from-main": on(), "disk-cache": off("no room")}, "needs disk-cache on"),
    ]:
        found = problems(settings)
        asserts.equals(env, 1, len(found))
        asserts.true(env, says in found[0], "%s isn't in: %s" % (says, found[0]))
    asserts.equals(env, 1, len(problems({}, "my ci")))
    return unittest.end(env)

def _resolve_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, len(SWITCHES), len(resolve({})))
    asserts.equals(env, len(SWITCHES), len({s.name: None for s in SWITCHES}))
    asserts.equals(
        env,
        ["common:nala-ci-main --disk_cache=/c/main", "common:nala-ci-pr --disk_cache=/c/pr", "common:nala-remote --disk_cache="],
        _get({"disk-cache": "/c"}, "disk-cache")["flags"],
    )
    asserts.equals(env, [], _get({"disk-cache": off("no room")}, "disk-cache")["flags"])
    asserts.equals(env, "2", _get({"retries": on()}, "retries")["value"])
    asserts.equals(
        env,
        ["common:nala-ci --experimental_use_hermetic_linux_sandbox", "common:nala-ci --sandbox_add_mount_pair=/bin", "common:nala-ci --sandbox_add_mount_pair=/usr"],
        _get({"strict-sandbox": "/bin,/usr"}, "strict-sandbox")["flags"],
    )
    return unittest.end(env)

def _files_impl(ctx):
    env = unittest.begin(ctx)
    resolved = resolve({"no-network": off("CI mixes | flags", ticket = "#7")})
    rc = bazelrc(resolved, "//:s.update")
    asserts.true(env, "# no-network: off. CI mixes | flags" in rc)
    asserts.false(env, "common:nala-ci --nosandbox_default_allow_network" in rc)
    row = [line for line in markdown(resolved, "//:s.update") if "`no-network`" in line][0]
    asserts.true(env, "**off** (default: on)" in row)
    asserts.true(env, "CI mixes \\| flags #7" in row)
    return unittest.end(env)

def _prefix_impl(ctx):
    env = unittest.begin(ctx)
    rc = bazelrc(resolve({}, ""), "//:s.update", "")
    asserts.true(env, "common:ci-pr --config=ci" in rc)
    asserts.true(env, "common:ci --lockfile_mode=error" in rc)
    asserts.equals(env, [], [line for line in rc if "nala-" in line or "{p" in line])
    named = bazelrc(resolve({}), "//:s.update")
    asserts.equals(env, [], [line for line in named if line.startswith("common:") and not line.startswith("common:nala-")])
    asserts.equals(env, [], [line for line in named if "{p" in line])
    return unittest.end(env)

def _start_pr_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, None, start_pr(resolve({}), "//:s.update"))
    for value, says in [("/c", "cache='/c'"), ("~/c", "cache=\"${HOME}\"'/c'"), ("/c'd", "cache='/c'\\''d'")]:
        script = start_pr(resolve({"pr-starts-from-main": on(), "disk-cache": value}), "//:s.update")
        asserts.true(env, says in script, "%s isn't in the script" % says)
        asserts.true(env, "mkdir -p \"${cache}/pr\"" in script)
    return unittest.end(env)

_problems_test = unittest.make(_problems_impl)
_resolve_test = unittest.make(_resolve_impl)
_files_test = unittest.make(_files_impl)
_prefix_test = unittest.make(_prefix_impl)
_start_pr_test = unittest.make(_start_pr_impl)

def render_tests(name):
    unittest.suite(name, _problems_test, _resolve_test, _files_test, _prefix_test, _start_pr_test)
