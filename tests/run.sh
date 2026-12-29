#!/usr/bin/env bash
# tests/run.sh [unit|files|cache]: this module's tests; all of them with no argument. Linux, with
# Bazelisk as `bazel` on the PATH. The parts don't depend on each other: run them side by side in
# separate checkouts.
#   unit   the checks of the settings and what they turn into
#   files  real Bazel in tests/e2e, a project that uses the module: its written files are up to
#          date, a hand edit is caught, and Bazel takes every switch's flags in every config.
#          Needs a temporary disk (tmpfs) mounted at /bazel-sandbox, for separate-sandbox-disk
#   cache  the same project: main and pull requests keep their results apart, a second run takes
#          the first one's, and one-analysis stops a changed flag
set -euo pipefail
cd "$(dirname "$0")/.."

LOG=$(mktemp)
fail() { cat "${LOG}" >&2; echo "FAIL: $*" >&2; exit 1; }
ok() { echo "ok: $*"; }
# quiet <what> <command>...: runs it, showing its output only when it fails.
quiet() { local what=$1; shift; "$@" >"${LOG}" 2>&1 || fail "${what}"; }
# refused <what> <text> <command>...: the command must fail, and its output must hold the text.
refused() {
  local what=$1 text=$2; shift 2
  if "$@" >"${LOG}" 2>&1; then fail "${what}: it passed"; fi
  grep -q -- "${text}" "${LOG}" || fail "${what}: it failed for another reason"
}
results() { [[ ! -d $1 ]] || find "$1" -type f; }

unit() { bazel test //...; }

files() {
  local config
  mountpoint -q /bazel-sandbox || fail "no temporary disk at /bazel-sandbox: mount -t tmpfs tmpfs /bazel-sandbox"
  cd tests/e2e
  quiet "the project's own tests" bazel test //... --config=nala-ci-pr
  ok "its files are up to date, and a test can't reach the network"

  for config in nala-ci-main nala-ci-pr nala-remote nala-local-tests nala-full-run; do
    quiet "--config=${config}" bazel info release --config="${config}"
  done
  ok "Bazel takes every config"
  for config in nala-ci-main nala-ci-pr nala-local-tests nala-full-run; do
    quiet "every switch on, --config=${config}" bazel --bazelrc=everything.bazelrc test //:passes_test --config="${config}"
  done
  # No server is at that address, so the run must get as far as calling it.
  refused "every switch on, --config=nala-remote" "127.0.0.1:1" \
    bazel --bazelrc=everything.bazelrc test //:passes_test --config=nala-remote
  ok "Bazel takes every switch's flags"

  cp switches.bazelrc /tmp/kept.bazelrc
  echo "# edited" >>switches.bazelrc
  refused "a flags file edited by hand" "switches.update" bazel test //...
  quiet "the update" bazel run //:switches.update
  cmp switches.bazelrc /tmp/kept.bazelrc >"${LOG}" 2>&1 || fail "the update didn't put the file back"
  ok "a file edited by hand fails, and the update puts it back"
}

cache() {
  local cache=/tmp/nala-e2e before
  cd tests/e2e
  rm -rf "${cache}"
  # Each run starts clean, so a result can only come from the disk cache.
  quiet "a pull request's run" bazel test --config=nala-ci-pr //:passes_test
  [[ -n $(results "${cache}/pr") ]] || fail "a pull request's run kept no result"
  [[ -z $(results "${cache}/main") ]] || fail "a pull request's run wrote main's cache"
  bazel clean
  quiet "main's first run" bazel test --config=nala-ci-main //:passes_test
  if grep -q 'disk cache hit' "${LOG}"; then fail "main's run read the pull request's cache"; fi
  ok "a pull request's results stay out of main's cache"
  bazel clean
  quiet "main's second run" bazel test --config=nala-ci-main //:passes_test
  grep -q 'disk cache hit' "${LOG}" || fail "the second run took nothing from the cache"
  ok "a second run takes the first one's results"

  # The pull request's cache is emptied first, so a hit there can only have come from main's.
  rm -rf "${cache}/pr"
  before=$(results "${cache}/main" | sort)
  quiet "the copy from main's cache" bash switches.start-pr.sh
  [[ -n $(results "${cache}/pr") ]] || fail "the copy from main's cache copied nothing"
  [[ $(results "${cache}/main" | sort) == "${before}" ]] || fail "the copy changed main's cache"
  quiet "a second copy" bash switches.start-pr.sh
  grep -q 'copied 0 files' "${LOG}" || fail "a second copy found something to copy"
  bazel clean
  quiet "a pull request's run after the copy" bazel test --config=nala-ci-pr //:passes_test
  grep -q 'disk cache hit' "${LOG}" || fail "a pull request's run took nothing from the copy"
  [[ -z $(find "${cache}" -maxdepth 1 -name 'new.*') ]] || fail "the copy left its own folder behind"
  ok "a pull request's run starts from main's results"

  refused "a flag that differs from the command before" "analysis cache" \
    bazel test --config=nala-ci-main --define=x=1 //:passes_test
  ok "one-analysis stops a command whose flags changed"
}

case ${1:-all} in
  unit | files | cache) "$1" ;;
  all) unit; (files); (cache) ;;
  *) echo "usage: tests/run.sh [unit|files|cache]" >&2; exit 2 ;;
esac
