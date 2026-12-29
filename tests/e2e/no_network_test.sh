#!/usr/bin/env bash
# With no network the sandbox has only the loopback interface.
others=$(tail -n +3 /proc/net/dev | grep -vc '^ *lo:')
[[ ${others} -eq 0 ]] || { echo "the test sees ${others} network interface(s)"; exit 1; }
