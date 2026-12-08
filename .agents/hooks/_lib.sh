#!/usr/bin/env bash
# Shared helpers for Antigravity (.agents/hooks.json) hooks. Sourced, never run directly.
# Reads the camelCase hook payload once from stdin and outputs JSON decisions on stdout.

if command -v jq >/dev/null 2>&1; then
  HOOK_PARSER=jq
elif command -v python3 >/dev/null 2>&1; then
  HOOK_PARSER=python3
else
  printf '{"decision":"deny","reason":"BLOCKED: this hook needs jq or python3."}\n'
  exit 0
fi

HOOK_INPUT="$(cat)"

hook_block() {
  local msg="BLOCKED: $*"
  if [ "$HOOK_PARSER" = jq ]; then
    jq -cn --arg r "$msg" '{"decision":"deny","reason":$r}'
  else
    python3 -c 'import json,sys; print(json.dumps({"decision":"deny","reason":sys.argv[1]}))' "$msg"
  fi
  exit 0
}

hook_allow() {
  printf '{"decision":"allow"}\n'
  exit 0
}

# hook_field '.toolCall.args.CommandLine' -> prints string value, or nothing if absent.
# Returns non-zero when the payload is not valid JSON.
hook_field() {
  if [ "$HOOK_PARSER" = jq ]; then
    printf '%s' "$HOOK_INPUT" | jq -e -r "$1 // empty" 2>/dev/null
  else
    printf '%s' "$HOOK_INPUT" | python3 -c '
import json, sys
try:
    value = json.load(sys.stdin)
    for key in sys.argv[1].strip(".").split("."):
        if isinstance(value, dict):
            value = value.get(key)
        elif isinstance(value, list) and key.isdigit():
            idx = int(key)
            value = value[idx] if idx < len(value) else None
        else:
            value = None
    if isinstance(value, str):
        sys.stdout.write(value)
except Exception:
    sys.exit(3)
' "$1"
  fi
}

hook_root() {
  local root
  root="$(hook_field '.cwd')" || true
  if [ -z "$root" ]; then
    root="$(hook_field '.workspacePaths.0')" || true
  fi
  printf '%s' "${root:-.}"
}
