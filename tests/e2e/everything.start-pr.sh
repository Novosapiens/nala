#!/usr/bin/env bash
# Written by nala: don't edit it. To change it, edit the switches
# in the BUILD file and run: bazel run //:everything.update
# Run it before a pull request's Bazel: bash <this file>. It copies what main's disk cache has and
# the pull requests' lacks. Nothing is written to main's.
set -euo pipefail
cache='/tmp/nala-everything'
if [[ ! -d ${cache}/main ]]; then
  echo "main's cache is empty: nothing to start from"
  exit 0
fi
mkdir -p "${cache}/pr"
new=$(mktemp -d "${cache}/new.XXXXXX")
trap 'rm -rf "${new}"' EXIT
files() { (cd "$1" && find "$2" -type f 2>/dev/null | LC_ALL=C sort) || true; }
copied=0
for part in cas ac; do
  LC_ALL=C comm -23 <(files "${cache}/main" "${part}") <(files "${cache}/pr" "${part}") >"${new}/list"
  [[ -s ${new}/list ]] || continue
  # Bazel may delete an old file meanwhile: tar then goes on with the rest.
  { tar -C "${cache}/main" -cf - -T "${new}/list" 2>/dev/null || true; } | tar -C "${new}" -xf -
  while IFS= read -r folder; do
    mkdir -p "${cache}/pr/${folder}"
    mv -f "${new}/${folder}"/* "${cache}/pr/${folder}/"
  done < <(sed 's|/[^/]*$||' "${new}/list" | sort -u)
  copied=$((copied + $(wc -l <"${new}/list")))
done
echo "copied ${copied} files from main's cache"
