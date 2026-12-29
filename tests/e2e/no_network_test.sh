#!/usr/bin/env bash
# With no network the sandbox has no route out. Counting its interfaces doesn't tell: some kernels put
# idle tunnels into every one.
routes=$(tail -n +2 /proc/net/route)
[[ -z ${routes} ]] || { echo "the test has a route out: ${routes}"; exit 1; }
if (exec 3<>/dev/tcp/1.1.1.1/443) 2>/dev/null; then echo "the test reached 1.1.1.1"; exit 1; fi
