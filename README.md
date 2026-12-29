# Nala

Settings that make Bazel faster and its results safer to reuse in CI, each one a switch you can turn on or off.

You choose the switches in a BUILD file.
The module writes the Bazel flags for them, and a list that says what each switch does, whether it is on, and why you turned one off.
So when a setting causes trouble, you can turn off that one, note the reason, and come back to it.

Version 0.3.0 has 28 switches. All but one are plain Bazel flags, and `pr-starts-from-main` is a script; [what comes next](#not-built-yet) needs more than flags.

## Use it in your repo

`MODULE.bazel`:

```starlark
bazel_dep(name = "nala", version = "0.3.0", dev_dependency = True)
git_override(  # it isn't on the Bazel Central Registry
    module_name = "nala",
    remote = "https://github.com/Novosapiens/nala.git",
    tag = "v0.3.0",
)
```

`tools/BUILD.bazel`:

```starlark
load("@nala//:defs.bzl", "nala", "off", "on")

nala(
    name = "switches",
    settings = {
        "disk-cache": "/var/cache/bazel",
        "retries": on(),
        "no-network": off(
            "Our login tests call a real server.",
            ticket = "https://github.com/example/project/issues/12",
        ),
    },
)
```

Write the files:

```sh
touch tools/switches.bazelrc   # the first time only, so .bazelrc can import it
bazel run //tools:switches.update
```

`.bazelrc`, with the import first so that your own lines win:

```
import %workspace%/tools/switches.bazelrc
```

Then run `bazel test //...` once and commit everything, **`MODULE.bazel.lock` included**.
CI stops without that file, or when it is out of date (`locked-versions`), and a smaller command can leave entries out of it.
If your project doesn't commit it, turn the switch off:

```starlark
"locked-versions": off("We don't commit MODULE.bazel.lock."),
```

In CI, name the kind of run:

```sh
bazel test //... --config=nala-ci-main                        # the main branch
bazel test //... --config=nala-ci-pr                          # a pull request
bazel test //... --config=nala-ci-pr --config=nala-remote     # the same, on remote machines
bazel test //... --config=nala-ci-main --config=nala-full-run   # a nightly run that reuses no test result
```

Outside CI, only `stable-keys` applies.

Each config's name starts with `nala-`, as many projects have a `ci` or `remote` of their own, and Bazel would add the two together.
For other names, give `nala(...)` a `config_prefix`: `""` makes them `ci-pr`, `remote` and so on.

## Turn a switch on or off

| You write | It means |
|---|---|
| nothing | the switch keeps its default |
| `on()` | on, with its default value if it takes one |
| `"value"` or `on("value")` | on, with this value |
| `off("why")` | off, with the reason |

`on` and `off` also take `why` and `ticket`, a link to the work behind the choice.
Turning off a switch that is on by default needs a reason: without one, the build stops and says so.
It also stops on a switch that doesn't exist, or a missing value.

After a change, run the update again. A test fails while the files are out of date.

## The files it writes

| File | For |
|---|---|
| `switches.bazelrc` | Bazel: the flags, each under the name of its switch |
| `switches.md` | people: every switch, its state and value, and the reason ([an example](tests/e2e/switches.md)) |
| `switches.json` | other tools: the same list, with each switch's flags |
| `switches.start-pr.sh` | CI, only with `pr-starts-from-main` on: [the copy from main's cache](#start-pull-requests-from-mains-cache) |

## The switches

### Cache

| Switch | Default | What it does |
|---|---|---|
| `main-writes-cache` | on | Runs on main fill the remote cache; pull requests only read it, so unmerged code can't put a result where main's runs take theirs |
| `disk-cache` | on, `~/.cache/nala` | Keeps results in a folder, one for main and one for pull requests. CI must keep the folder between runs. Off with `--config=nala-remote` |
| `disk-cache-limit` | on, `10G` | Deletes the results used longest ago once the disk cache is over this size. Main's folder and the pull requests' each have this limit, so allow for twice as much disk |
| `pr-starts-from-main` | off | Writes a script that copies main's disk cache to the pull requests' before a run ([how](#start-pull-requests-from-mains-cache)) |
| `stable-keys` | on | Keeps the machine's PATH, the date and the commit out of every result, so two machines can share one. A test that needs your PATH, such as one that runs Bazel itself, then can't find its programs: add `test --test_env=PATH` to your `.bazelrc` |
| `image-in-key` | off, needs a value | Gives each test this environment variable. Set it to the CI image's digest and a new image reruns the tests |
| `fetch-less` | on | With remote machines: downloads only each test's report |
| `compression` | off | Compresses cache traffic. The cache must support zstd |

`compression` is off because it didn't help when measured over 2 hours on one project with BuildBuddy: downloads were 62% of their raw size without it and 65% with it.

`main-writes-cache` needs a remote cache: turn on `remote-run`, or set `--remote_cache` in your `.bazelrc`.
It is a setting, not a lock. To keep pull requests from writing, also give them a key that can only read.

#### Start pull requests from main's cache

Main and pull requests have a disk cache each, so a pull request's first run builds everything that main has built already.
Turn on `pr-starts-from-main`, run the update, and add one line before Bazel in a pull request's CI run:

```sh
bash tools/switches.start-pr.sh
bazel test //... --config=nala-ci-pr
```

The first run of [Gazelle](https://github.com/bazel-contrib/bazel-gazelle)'s 205 tests on a pull request took 508 seconds without main's results and 14 with them (2 cores, 2026-12-29).

It copies files between two folders on the CI machine, and only from main to pull requests.
It is off by default, and does nothing for a remote cache such as BuildBuddy's: pull requests read that one already, and what they fetch counts towards your plan's transfer limit.

### Remote machines

These apply only with `--config=nala-remote`.

| Switch | Default | What it does |
|---|---|---|
| `remote-run` | off, needs an address | Runs the work on remote machines, such as BuildBuddy's |
| `remote-jobs` | off, needs a number | How many pieces of work go there at once |
| `remote-only` | on | Fails work the remote machines can't run, instead of quietly running it on the CI machine |
| `local-exceptions` | on | Adds `--config=nala-local-tests`, for a command whose tests must run on the CI machine. Name it after `nala-remote` |
| `remote-timeouts` | on, `10m` | Gives up on a remote call after this long, and keeps an idle connection open |
| `remote-retries` | on, `10` | Tries a failed remote call this many more times, up to 10 seconds apart. Bazel's own 5 tries are over in a few seconds |
| `results-in-background` | off, `fully_async` | Ends a command without waiting for its results page to be sent. A CI step that ends right after can cut the page off |

The module never handles your key. Pass it with Bazel's `--credential_helper`.

### Sandbox

| Switch | Default | What it does |
|---|---|---|
| `no-network` | on | In CI, tests and build steps can't reach the network, unless a target is tagged `requires-network` |
| `strict-sandbox` | off, `/bin,/usr,/lib,/lib64,/etc` | On Linux, a test sees the files it declares and these system folders, nothing else |
| `separate-sandbox-disk` | off, needs a folder | Puts the sandbox in this folder, on another disk than the build |

Turn on `strict-sandbox` and `separate-sandbox-disk` together:

- On one disk, `strict-sandbox` links files instead of copying them, and Bazel fails with "modified during execution".
- Mount a temporary disk for it, such as `mount -t tmpfs tmpfs /bazel-sandbox`. `/dev/shm` doesn't work, as Bazel mounts that itself.
- On an arm64 machine with no `/lib64`, leave that folder out: Bazel stops on a missing one.

### Bazel's server

| Switch | Default | What it does |
|---|---|---|
| `one-analysis` | off | Stops when a command's flags differ from the one before, which would make Bazel plan the whole build again. For a CI job that gives all its commands the same flags; `bazel coverage` after `bazel test` stops too |
| `core-limit` | off, needs a number | Uses this many cores of a CI machine that other jobs share |

### Downloads

| Switch | Default | What it does |
|---|---|---|
| `patient-downloads` | on, `2` | Multiplies Bazel's download timeouts by this |
| `locked-versions` | on | Fails when `MODULE.bazel.lock` is out of date or missing |
| `download-mirror` | off, `https://bcr.cloudflaremirrors.com` | Downloads each Bazel module from this mirror first |
| `remote-downloads` | off, needs an address | Has the remote cache's server do the downloads |

### Tests

| Switch | Default | What it does |
|---|---|---|
| `time-limits` | off, needs a value | Seconds a short, moderate, long and eternal test may run, such as `180,300,900,3600` |
| `retries` | off, `2` | How many times a failing test runs before it counts as failed. This can hide a flaky test |
| `parallel-tests` | off, needs a number | How many tests run at once on the CI machine |
| `full-run` | on | Adds `--config=nala-full-run`: every test runs again, past failures, and Bazel names those with far too long a time limit |

## Not built yet

These need a rule, a command or a wrapper around Bazel, not only flags:

| Switch | What it will do |
|---|---|
| `affected-tests` | Run only the tests a change can reach |
| `bats-shards` | Split a slow [bats](https://github.com/bats-core/bats-core) file into parts that run side by side |
| `shard-counts` | Set the number of parts from measured times |
| `balanced-shards` | Share a file's tests between the parts by how long each takes |
| `cached-lint` | Lint each file as a cached step, so only changed files are linted again |
| `no-sandbox-escape` | Refuse the tags that let a test out of the sandbox |
| `tools-in-image` | Take tools from the remote machines' image instead of sending them with each test |
| `small-client` | Limit Bazel's own memory when the work runs elsewhere |
| `ignore-home-settings` | Keep the CI machine's own `~/.bazelrc` out of the build |
| `ipv4-only` | Use IPv4 alone, for networks that can't route IPv6 |

## From 0.2.0 to 0.3.0

- **Config names start with `nala-`.** Change `--config=ci-pr` to `--config=nala-ci-pr`, and the others the same way, or keep the old names with `config_prefix = ""`.
- **`one-analysis` is off** unless you turn it on.
- **`no-network` applies only in CI.** To keep it everywhere, add `common --nosandbox_default_allow_network` to your `.bazelrc`.
- **`disk-cache-limit` is 10 GB**, not 2, for each of the two folders.
- **`remote-retries` is new and on.**
- Nala no longer raises your project's `bazel_lib` and `bazel_skylib` to the newest versions.

## What it doesn't do

- **Bazel's general recommended flags** come from [bazelrc-preset.bzl](https://github.com/bazel-contrib/bazelrc-preset.bzl). To use both, import the preset first and this file after it.
- **BUILD files** are [Gazelle](https://github.com/bazel-contrib/bazel-gazelle)'s work.
- **Your CI server** still decides which run is main's and which is a pull request's, and keeps the cache folder.

## Tests

`tests/run.sh` runs them, on Linux with [Bazelisk](https://github.com/bazelbuild/bazelisk) installed as `bazel`:

| Part | What it checks |
|---|---|
| `tests/run.sh unit` | the checks on the settings, and the flags they turn into |
| `tests/run.sh files` | real Bazel takes every switch's flags, and a hand-edited file is caught. Needs a temporary disk at `/bazel-sandbox` |
| `tests/run.sh cache` | main and pull requests keep their results apart, a second run reuses the first one's, and a pull request can start from main's |

Tested with Bazel 9.3.2 on Linux x86-64.
Bazel 8 is allowed but not tested, and the remote switches are tested only as far as Bazel accepting them and calling the address.

To add a switch, add an entry to [`private/catalogue.bzl`](private/catalogue.bzl) and a row here.

## License

[Apache 2.0](LICENSE)
