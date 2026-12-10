#!/usr/bin/env bash
# Guarded-delete and process boundaries; run from repo root.
set -euo pipefail

S=Packages/Clearly/Sources
fail=0

for d in "$S" App; do
  [ -d "$d" ] || { echo "missing dir: $d (run from repo root)" >&2; exit 2; }
done

check() { # pattern, allowed module names...
  local pattern=$1; shift
  local hits rc=0
  hits=$(grep -rnE "$pattern" "$S" App --include='*.swift') || rc=$?
  [ "$rc" -le 1 ] || { echo "grep failed ($rc)" >&2; exit 2; }
  # Drop hits under allowed full path prefixes
  for m in "$@"; do
    hits=$(printf '%s\n' "$hits" | grep -v "^$S/$m/" || true)
  done
  hits=$(printf '%s\n' "$hits" | sed '/^$/d')
  if [ -n "$hits" ]; then
    echo "$hits"
    fail=1
  fi
}

check '\b(removeItem|trashItem|unlink|rmdir)\b' ClearlyCleaning ClearlyTestSupport
check '\b(Process|ProcessRunner|ProcessRunning)\b' ClearlySystem ClearlyCleaning ClearlyTestSupport

exit $fail
