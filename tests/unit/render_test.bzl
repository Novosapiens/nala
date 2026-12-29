"""Tests of the settings' checks and of what they turn into."""

load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")
load("//:defs.bzl", "off", "on")
load("//private:catalogue.bzl", "SWITCHES")
load("//private:render.bzl", "bazelrc", "markdown", "problems", "resolve")

def _get(settings, name):
    return [s for s in resolve(settings) if s["name"] == name][0]

def _problems_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, [], problems({}))
    asserts.equals(env, [], problems({"disk-cache": "/cache", "retries": on(), "compression": off(), "one-analysis": off("CI mixes flags")}))
    for settings, says in [
        ({"disk-cash": on()}, "no switch named 'disk-cash'"),
        ({"one-analysis": off()}, "needs a reason"),
        ({"one-analysis": off("  ")}, "needs a reason"),
        ({"remote-run": on()}, "needs a value"),
        ({"compression": on("zstd")}, "takes no value"),
        ({"disk-cache": "/a b"}, "has a space"),
        ({"disk-cache": "/a\nstartup --x"}, "has a space"),
        ({"compression": True}, "give it on(...)"),
    ]:
        found = problems(settings)
        asserts.equals(env, 1, len(found))
        asserts.true(env, says in found[0], "%s isn't in: %s" % (says, found[0]))
    return unittest.end(env)

def _resolve_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, len(SWITCHES), len(resolve({})))
    asserts.equals(env, len(SWITCHES), len({s.name: None for s in SWITCHES}))
    asserts.equals(
        env,
        ["common:ci-main --disk_cache=/c/main", "common:ci-pr --disk_cache=/c/pr", "common:remote --disk_cache="],
        _get({"disk-cache": "/c"}, "disk-cache")["flags"],
    )
    asserts.equals(env, [], _get({"disk-cache": off("no room")}, "disk-cache")["flags"])
    asserts.equals(env, "2", _get({"retries": on()}, "retries")["value"])
    asserts.equals(
        env,
        ["common:ci --experimental_use_hermetic_linux_sandbox", "common:ci --sandbox_add_mount_pair=/bin", "common:ci --sandbox_add_mount_pair=/usr"],
        _get({"strict-sandbox": "/bin,/usr"}, "strict-sandbox")["flags"],
    )
    return unittest.end(env)

def _files_impl(ctx):
    env = unittest.begin(ctx)
    resolved = resolve({"one-analysis": off("CI mixes | flags", ticket = "#7")})
    rc = bazelrc(resolved, "//:s.update")
    asserts.true(env, "# one-analysis: off. CI mixes | flags" in rc)
    asserts.false(env, "common:ci --noallow_analysis_cache_discard" in rc)
    row = [line for line in markdown(resolved, "//:s.update") if "`one-analysis`" in line][0]
    asserts.true(env, "**off** (default: on)" in row)
    asserts.true(env, "CI mixes \\| flags #7" in row)
    return unittest.end(env)

_problems_test = unittest.make(_problems_impl)
_resolve_test = unittest.make(_resolve_impl)
_files_test = unittest.make(_files_impl)

def render_tests(name):
    unittest.suite(name, _problems_test, _resolve_test, _files_test)
