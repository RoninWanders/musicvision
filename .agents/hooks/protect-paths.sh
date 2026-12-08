#!/usr/bin/env bash
# PreToolUse hook on write_file|edit_file: blocks edits to protected paths, and
# freezes test files while a bugfix is in flight.

. "$(dirname "$0")/_lib.sh"

FILE="$(hook_field '.toolCall.args.Path')" || hook_block "could not read the file path from the hook payload."
[ -z "$FILE" ] && hook_allow

FILE="${FILE//\\//}"
P="/${FILE#/}"

PROTECTED=(
  "*/generated/*"
  "*.generated.*"
  "*/.env"
  "*/.env.*"
)
case "$P" in */.env.template|*/.env.example) hook_allow ;; esac

for pat in "${PROTECTED[@]}"; do
  # shellcheck disable=SC2254
  case "$P" in
    $pat) hook_block "$FILE is protected ($pat). Change its source instead, or ask a human." ;;
  esac
done

is_test_file() {
  case "$1" in
    */tests/*|*/test/*|*/__tests__/*|*/e2e/*) return 0 ;;
  esac
  case "${1##*/}" in
    test_*.py|conftest.py|*_test.*|*.test.*|*.spec.*|*_spec.*|*Test.java|*Tests.cs) return 0 ;;
  esac
  return 1
}

ROOT="$(hook_root)"
if { [ -f "$ROOT/.agents/.bugfix-in-progress" ] || [ -f "$ROOT/.claude/.bugfix-in-progress" ]; } && is_test_file "$P"; then
  hook_block "test files are frozen while a bugfix is in progress. Fix the code. If the test itself is wrong, stop and tell the human."
fi

hook_allow
