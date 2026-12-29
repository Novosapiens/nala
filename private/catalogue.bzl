"""The switches: the one list of what each does, its default and the Bazel flags it writes.

A new switch is one more entry here, and one more row in README.md.
"""

# The named groups of flags (Bazel configs) the switches write into. A CI run picks one of ci-main
# and ci-pr with --config; both start from ci. The others are added after it. In the file each name
# has the project's config_prefix before it, "nala-" unless it chose another.
CI = "ci"
MAIN = "ci-main"
PR = "ci-pr"
REMOTE = "remote"
LOCAL_TESTS = "local-tests"
FULL_RUN = "full-run"
ALWAYS = ""

def _switch(name, group, what, flags, on = True, value = None, needs_value = False, evidence = ""):
    # flags: (config, flag) pairs. {value} in a flag is the switch's value; a flag with {item} is
    # written once for each part of a value with commas in it. {prefix} in what is the config_prefix.
    # needs_value: the switch takes a value and has no default one.
    return struct(
        name = name,
        group = group,
        what = what,
        flags = flags,
        on = on,
        value = value,
        needs_value = needs_value,
        evidence = evidence,
    )

SWITCHES = [
    _switch(
        "main-writes-cache",
        "Cache",
        "Runs on the main branch fill the remote cache; pull requests only read it, so code that isn't merged can't put a result where main's runs take theirs.",
        [(MAIN, "--remote_upload_local_results"), (PR, "--noremote_upload_local_results")],
    ),
    _switch(
        "disk-cache",
        "Cache",
        "Keeps results in a folder on the CI machine, one for main and one for pull requests. Off in the remote config, where the remote cache does this.",
        [(MAIN, "--disk_cache={value}/main"), (PR, "--disk_cache={value}/pr"), (REMOTE, "--disk_cache=")],
        value = "~/.cache/nala",
    ),
    _switch(
        "disk-cache-limit",
        "Cache",
        "Deletes the results used longest ago once the disk cache is over this size, 5 seconds after a command ends.",
        [(CI, "--experimental_disk_cache_gc_max_size={value}"), (CI, "--experimental_disk_cache_gc_idle_delay=5s")],
        value = "10G",
    ),
    _switch(
        "pr-starts-from-main",
        "Cache",
        "Writes a script that CI runs before a pull request's Bazel. It copies what main's disk cache has and the pull requests' lacks, so a pull request's first run doesn't build it all again. Nothing goes from a pull request to main. It does nothing for a remote cache.",
        [],
        on = False,
    ),
    _switch(
        "stable-keys",
        "Cache",
        "Keeps the machine's own PATH, and the date and commit, out of every result, so two machines can share one.",
        [(ALWAYS, "--incompatible_strict_action_env"), (ALWAYS, "--nostamp")],
    ),
    _switch(
        "image-in-key",
        "Cache",
        "Gives each test this environment variable. Set it to the CI image's digest and a new image reruns the tests.",
        [(CI, "--test_env={value}")],
        on = False,
        needs_value = True,
    ),
    _switch(
        "fetch-less",
        "Cache",
        "Leaves results on the remote machines and downloads only each test's report (test.xml).",
        [(REMOTE, "--remote_download_outputs=minimal"), (REMOTE, "--remote_download_regex=.*/testlogs/.*/test[.]xml$")],
    ),
    _switch(
        "compression",
        "Cache",
        "Compresses what goes to and from the remote cache. The cache must support zstd.",
        [(REMOTE, "--remote_cache_compression")],
        on = False,
        evidence = "Measured over 2 hours on one project with BuildBuddy, 2026-12-24: downloads were 62% of their raw size without it and 65% with it.",
    ),
    _switch(
        "remote-run",
        "Remote machines",
        "Runs the work on remote machines, such as BuildBuddy's, at this address.",
        [(REMOTE, "--remote_executor={value}")],
        on = False,
        needs_value = True,
    ),
    _switch(
        "remote-jobs",
        "Remote machines",
        "How many pieces of work go to the remote machines at once.",
        [(REMOTE, "--jobs={value}")],
        on = False,
        needs_value = True,
    ),
    _switch(
        "remote-only",
        "Remote machines",
        "Fails work the remote machines can't run, instead of quietly running it on the CI machine.",
        [(REMOTE, "--spawn_strategy=remote"), (REMOTE, "--strategy=TestRunner=remote"), (REMOTE, "--noremote_local_fallback")],
    ),
    _switch(
        "local-exceptions",
        "Remote machines",
        "Adds the {prefix}local-tests config, for a command whose tests must run on the CI machine. Name it after {prefix}remote.",
        [(LOCAL_TESTS, "--strategy=TestRunner=sandboxed")],
    ),
    _switch(
        "remote-timeouts",
        "Remote machines",
        "Gives up on a remote call after this long, and keeps an idle connection open.",
        [(REMOTE, "--remote_timeout={value}"), (REMOTE, "--grpc_keepalive_time=30s")],
        value = "10m",
    ),
    _switch(
        "remote-retries",
        "Remote machines",
        "Tries a remote call that failed this many more times, up to 10 seconds apart. Bazel's own 5 tries are over in a few seconds, less than a short outage lasts.",
        [(REMOTE, "--remote_retries={value}"), (REMOTE, "--remote_retry_max_delay=10s")],
        value = "10",
    ),
    _switch(
        "results-in-background",
        "Remote machines",
        "Ends a command without waiting for its results page to be sent (--bes_backend). A CI step that ends right after can cut the page off, so check your pages after turning it on.",
        [(REMOTE, "--bes_upload_mode={value}")],
        on = False,
        value = "fully_async",
    ),
    _switch(
        "no-network",
        "Sandbox",
        "In CI, tests and build steps can't reach the network, unless a target is tagged requires-network.",
        [(CI, "--nosandbox_default_allow_network")],
    ),
    _switch(
        "strict-sandbox",
        "Sandbox",
        "On Linux, a test sees the files it declares and these system folders, nothing else. Turn on separate-sandbox-disk with it. Leave out /lib64 on arm64 machines that have none: Bazel stops on a missing folder.",
        [(CI, "--experimental_use_hermetic_linux_sandbox"), (CI, "--sandbox_add_mount_pair={item}")],
        on = False,
        value = "/bin,/usr,/lib,/lib64,/etc",
    ),
    _switch(
        "separate-sandbox-disk",
        "Sandbox",
        "Puts the sandbox in this folder, which must be on another disk than the build, such as a temporary one (tmpfs) mounted for it; not /dev/shm, which Bazel mounts itself. strict-sandbox then copies files instead of linking them; on one disk its links make Bazel fail with \"modified during execution\".",
        [(CI, "--sandbox_base={value}")],
        on = False,
        needs_value = True,
    ),
    _switch(
        "one-analysis",
        "Bazel's server",
        "Stops when a command's flags differ from the one before, which would make Bazel plan the whole build again. bazel coverage after bazel test is such a command.",
        [(CI, "--noallow_analysis_cache_discard")],
        on = False,
    ),
    _switch(
        "core-limit",
        "Bazel's server",
        "Uses this many cores of a CI machine that other jobs share.",
        [(CI, "--local_resources=cpu={value}")],
        on = False,
        needs_value = True,
    ),
    _switch(
        "patient-downloads",
        "Downloads",
        "Multiplies Bazel's download timeouts by this.",
        [(CI, "--http_timeout_scaling={value}")],
        value = "2",
    ),
    _switch(
        "download-mirror",
        "Downloads",
        "Downloads each Bazel module from this mirror first, and from its own address when the mirror doesn't have it.",
        [(CI, "--module_mirrors={value}")],
        on = False,
        value = "https://bcr.cloudflaremirrors.com",
    ),
    _switch(
        "remote-downloads",
        "Downloads",
        "Has the remote cache's server at this address do the downloads, and does them here when it can't.",
        [(REMOTE, "--experimental_remote_downloader={value}"), (REMOTE, "--experimental_remote_downloader_local_fallback")],
        on = False,
        needs_value = True,
    ),
    _switch(
        "locked-versions",
        "Downloads",
        "Fails when MODULE.bazel.lock is out of date, so CI never builds with versions nobody committed. Write the file with a full bazel test //..., as a smaller command leaves entries out.",
        [(CI, "--lockfile_mode=error")],
    ),
    _switch(
        "time-limits",
        "Tests",
        "Seconds a short, moderate, long and eternal test may run, such as 180,300,900,3600.",
        [(CI, "--test_timeout={value}")],
        on = False,
        needs_value = True,
    ),
    _switch(
        "retries",
        "Tests",
        "How many times a failing test runs before it counts as failed. A retry can hide a flaky test.",
        [(CI, "--flaky_test_attempts={value}")],
        on = False,
        value = "2",
    ),
    _switch(
        "parallel-tests",
        "Tests",
        "How many tests run at once on the CI machine.",
        [(CI, "--local_test_jobs={value}")],
        on = False,
        needs_value = True,
    ),
    _switch(
        "full-run",
        "Tests",
        "Adds the {prefix}full-run config, for a nightly run: every test runs again, past failures, and Bazel names each one whose time limit is far too long.",
        [(FULL_RUN, "--nocache_test_results"), (FULL_RUN, "--keep_going"), (FULL_RUN, "--test_verbose_timeout_warnings")],
    ),
]
