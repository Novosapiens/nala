# Bazel switches

<!-- Written by bazel_switches: don't edit it. To change it, edit the switches in the BUILD file and run: bazel run //:switches.update -->

| Switch | State | Value | What it does | Why, and what is known |
|---|---|---|---|---|
| `main-writes-cache` | on |  | Runs on the main branch fill the remote cache; pull requests only read it, so code that isn't merged can't put a result where main's runs take theirs. |  |
| `disk-cache` | on | `/tmp/bazel-switches-e2e` | Keeps results in a folder on the CI machine, one for main and one for pull requests. Off in the remote config, where the remote cache does this. |  |
| `disk-cache-limit` | on | `2G` | Deletes the results used longest ago once the disk cache is over this size, 5 seconds after a command ends. |  |
| `stable-keys` | on |  | Keeps the machine's own PATH, and the date and commit, out of every result, so two machines can share one. |  |
| `image-in-key` | off |  | Gives each test this environment variable. Set it to the CI image's digest and a new image reruns the tests. |  |
| `fetch-less` | on |  | Leaves results on the remote machines and downloads only each test's report (test.xml). |  |
| `compression` | off |  | Compresses what goes to and from the remote cache. The cache must support zstd. | Measured over 2 hours on one project with BuildBuddy, 2026-12-24: downloads were 62% of their raw size without it and 65% with it. |
| `remote-run` | off |  | Runs the work on remote machines, such as BuildBuddy's, at this address. |  |
| `remote-jobs` | **on** (default: off) | `5` | How many pieces of work go to the remote machines at once. | the plan's limit |
| `remote-only` | on |  | Fails work the remote machines can't run, instead of quietly running it on the CI machine. |  |
| `local-exceptions` | on |  | Adds the local-tests config, for a command whose tests must run on the CI machine. Name it after remote. |  |
| `remote-timeouts` | on | `10m` | Gives up on a remote call after this long, and keeps an idle connection open. |  |
| `no-network` | on |  | Tests and build steps can't reach the network, unless a target is tagged requires-network. |  |
| `strict-sandbox` | off |  | On Linux, a test sees the files it declares and these system folders, nothing else. Turn on separate-sandbox-disk with it. Leave out /lib64 on arm64 machines that have none: Bazel stops on a missing folder. |  |
| `separate-sandbox-disk` | off |  | Puts the sandbox in this folder, which must be on another disk than the build, such as a temporary one (tmpfs) mounted for it; not /dev/shm, which Bazel mounts itself. strict-sandbox then copies files instead of linking them; on one disk its links make Bazel fail with "modified during execution". |  |
| `one-analysis` | on |  | Stops when a command's flags differ from the one before, which would make Bazel plan the whole build again. |  |
| `core-limit` | off |  | Uses this many cores of a CI machine that other jobs share. |  |
| `patient-downloads` | on | `2` | Multiplies Bazel's download timeouts by this. |  |
| `locked-versions` | on |  | Fails when MODULE.bazel.lock is out of date, so CI never builds with versions nobody committed. Write the file with a full bazel test //..., as a smaller command leaves entries out. |  |
| `time-limits` | off |  | Seconds a short, moderate, long and eternal test may run, such as 180,300,900,3600. |  |
| `retries` | off |  | How many times a failing test runs before it counts as failed. A retry can hide a flaky test. |  |
| `parallel-tests` | off |  | How many tests run at once on the CI machine. |  |
| `full-run` | on |  | Adds the full-run config, for a nightly run: every test runs again, past failures, and Bazel names each one whose time limit is far too long. |  |
