# bazel_switches

Settings that make Bazel faster and its results safer to reuse in CI, each one a switch you can turn on or off.

You choose the switches in a BUILD file.
The module writes the Bazel flags for them, and a list that says what each switch does, whether it is on, and why you turned one off.
So when a setting causes trouble, you can turn off that one, note the reason, and come back to it.

Version 0.1.0 has 23 switches. All of them are plain Bazel flags; [what comes next](#not-built-yet) needs more than flags.

## Use it in your repo

`MODULE.bazel`:

```starlark
bazel_dep(name = "bazel_switches", version = "0.1.0", dev_dependency = True)
git_override(  # it isn't on the Bazel Central Registry
    module_name = "bazel_switches",
    remote = "https://github.com/Novosapiens/bazel-switches.git",
    tag = "v0.1.0",
)
```

`tools/BUILD.bazel`:

```starlark
load("@bazel_switches//:defs.bzl", "bazel_switches", "off", "on")

bazel_switches(
    name = "switches",
    settings = {
        "disk-cache": "/var/cache/bazel",
        "retries": on(),
        "one-analysis": off(
            "Our test script passes different flags to each command.",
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

Then run `bazel test //...` once and commit everything, `MODULE.bazel.lock` included.
A smaller command can leave entries out of the lock file, and CI then stops on it (`locked-versions`).

In CI, name the kind of run:

```sh
bazel test //... --config=ci-main                   # the main branch
bazel test //... --config=ci-pr                     # a pull request
bazel test //... --config=ci-pr --config=remote     # the same, on remote machines
bazel test //... --config=ci-main --config=full-run # a nightly run that reuses no test result
```

Outside CI, only `stable-keys` and `no-network` apply.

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

## The switches

### Cache

| Switch | Default | What it does |
|---|---|---|
| `main-writes-cache` | on | Runs on main fill the remote cache; pull requests only read it, so unmerged code can't put a result where main's runs take theirs |
| `disk-cache` | on, `~/.cache/bazel-switches` | Keeps results in a folder, one for main and one for pull requests. CI must keep the folder between runs. Off with `--config=remote` |
| `disk-cache-limit` | on, `2G` | Deletes the results used longest ago once the disk cache is over this size |
| `stable-keys` | on | Keeps the machine's PATH, the date and the commit out of every result, so two machines can share one |
| `image-in-key` | off, needs a value | Gives each test this environment variable. Set it to the CI image's digest and a new image reruns the tests |
| `fetch-less` | on | With remote machines: downloads only each test's report |
| `compression` | off | Compresses cache traffic. The cache must support zstd |

`compression` is off because it didn't help when measured over 2 hours on one project with BuildBuddy: downloads were 62% of their raw size without it and 65% with it.

`main-writes-cache` needs a remote cache: turn on `remote-run`, or set `--remote_cache` in your `.bazelrc`.
It is a setting, not a lock. To keep pull requests from writing, also give them a key that can only read.

### Remote machines

These apply only with `--config=remote`.

| Switch | Default | What it does |
|---|---|---|
| `remote-run` | off, needs an address | Runs the work on remote machines, such as BuildBuddy's |
| `remote-jobs` | off, needs a number | How many pieces of work go there at once |
| `remote-only` | on | Fails work the remote machines can't run, instead of quietly running it on the CI machine |
| `local-exceptions` | on | Adds `--config=local-tests`, for a command whose tests must run on the CI machine. Name it after `remote` |
| `remote-timeouts` | on, `10m` | Gives up on a remote call after this long, and keeps an idle connection open |

The module never handles your key. Pass it with Bazel's `--credential_helper`.

### Sandbox

| Switch | Default | What it does |
|---|---|---|
| `no-network` | on | Tests and build steps can't reach the network, unless a target is tagged `requires-network` |
| `strict-sandbox` | off, `/bin,/usr,/lib,/lib64,/etc` | On Linux, a test sees the files it declares and these system folders, nothing else |
| `separate-sandbox-disk` | off, needs a folder | Puts the sandbox in this folder, on another disk than the build |

Turn on `strict-sandbox` and `separate-sandbox-disk` together:

- On one disk, `strict-sandbox` links files instead of copying them, and Bazel fails with "modified during execution".
- Mount a temporary disk for it, such as `mount -t tmpfs tmpfs /bazel-sandbox`. `/dev/shm` doesn't work, as Bazel mounts that itself.
- On an arm64 machine with no `/lib64`, leave that folder out: Bazel stops on a missing one.

### Bazel's server

| Switch | Default | What it does |
|---|---|---|
| `one-analysis` | on | Stops when a command's flags differ from the one before, which would make Bazel plan the whole build again |
| `core-limit` | off, needs a number | Uses this many cores of a CI machine that other jobs share |

### Downloads

| Switch | Default | What it does |
|---|---|---|
| `patient-downloads` | on, `2` | Multiplies Bazel's download timeouts by this |
| `locked-versions` | on | Fails when `MODULE.bazel.lock` is out of date |

### Tests

| Switch | Default | What it does |
|---|---|---|
| `time-limits` | off, needs a value | Seconds a short, moderate, long and eternal test may run, such as `180,300,900,3600` |
| `retries` | off, `2` | How many times a failing test runs before it counts as failed. This can hide a flaky test |
| `parallel-tests` | off, needs a number | How many tests run at once on the CI machine |
| `full-run` | on | Adds `--config=full-run`: every test runs again, past failures, and Bazel names those with far too long a time limit |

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
| `tests/run.sh cache` | main and pull requests keep their results apart, and a second run reuses the first one's |

Tested with Bazel 9.3.2 on Linux x86-64.
Bazel 8 is allowed but not tested, and the remote switches are tested only as far as Bazel accepting them and calling the address.

To add a switch, add an entry to [`private/catalogue.bzl`](private/catalogue.bzl) and a row here.

## License

[Apache 2.0](LICENSE)
