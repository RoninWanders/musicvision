#!/usr/bin/env bash
# PostToolUse hook on write_file|edit_file: formats ONLY the changed file if its
# committed version was already clean. Expects {} on stdout.

. "$(dirname "$0")/_lib.sh"

FILE="$(hook_field '.toolCall.args.Path')" || { printf '{}\n'; exit 0; }
FILE="${FILE//\\//}"
[ -n "$FILE" ] && [ -f "$FILE" ] || { printf '{}\n'; exit 0; }

ROOT="$(hook_root)"
has() { command -v "$1" >/dev/null 2>&1; }

RUFF=""
if [ -x "$ROOT/.venv/bin/ruff" ]; then RUFF="$ROOT/.venv/bin/ruff"; elif has ruff; then RUFF=ruff; fi

was_clean() {
  local rel="${FILE#"$ROOT"/}"
  git -C "$ROOT" cat-file -e "HEAD:$rel" 2>/dev/null || return 0
  git -C "$ROOT" show "HEAD:$rel" | "$RUFF" format --check -q --stdin-filename "$rel" -
}

{
  case "$FILE" in
    *.py)  [ -n "$RUFF" ] && {
             was_clean && "$RUFF" format -q "$FILE"
             "$RUFF" check -q --fix --unfixable F401,F841 "$FILE"
           } ;;
    *.go)  has gofmt && gofmt -w "$FILE" ;;
    *.rs)  has rustfmt && rustfmt -q "$FILE" ;;
    *.ts|*.tsx|*.js|*.jsx|*.css)
           [ -x "$ROOT/node_modules/.bin/prettier" ] && "$ROOT/node_modules/.bin/prettier" --write "$FILE" ;;
  esac
} >/dev/null 2>&1

printf '{}\n'
exit 0
