#!/usr/bin/env bash
# Guarded-delete and process boundaries; run from repo root.
set -euo pipefail

S=Packages/Clearly/Sources
fail=0

check() { # pattern, allowed dirs...
  local pattern=$1; shift
  local excludes=()
  for d in "$@"; do excludes+=(--exclude-dir="$d"); done
  local hits
  hits=$(grep -rnE "$pattern" "${excludes[@]}" "$S" App --include='*.swift' || true)
  if [ -n "$hits" ]; then
    echo "$hits"
    fail=1
  fi
}

# Directory names are unique across Sources, so --exclude-dir is safe.
check '\b(removeItem|trashItem|unlink|rmdir)\b' ClearlyCleaning ClearlyTestSupport
check '\b(Process|ProcessRunner|ProcessRunning)\b' ClearlySystem ClearlyCleaning ClearlyTestSupport

exit $fail
