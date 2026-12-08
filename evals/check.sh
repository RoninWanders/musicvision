#!/usr/bin/env bash
# Runs one eval's checks in the current directory (the checkout the agent just worked in).
#   bash evals/check.sh <eval.json> [result.json]
# Exit 0 = the agent run did not error and every check passed. Needs python3.
set -u
EVAL="${1:?usage: check.sh <eval.json> [result.json]}"
RESULT="${2:-}"

field() { # field <file> <key> <default>
  python3 -c '
import json, sys
try:
    value = json.load(open(sys.argv[1])).get(sys.argv[2], sys.argv[3])
except Exception:
    value = sys.argv[3]
print(str(value).lower() if isinstance(value, bool) else value)
' "$1" "$2" "$3"
}

name="$(field "$EVAL" name "$(basename "$EVAL" .json)")"

if [ -n "$RESULT" ] && [ -s "$RESULT" ] && [ "$(field "$RESULT" is_error false)" = "true" ]; then
  echo "  FAIL  $name: the agent run reported an error"
  exit 1
fi

failed=0; count=0
while IFS= read -r check; do
  [ -z "$check" ] && continue
  count=$((count + 1))
  if bash -c "$check" >/dev/null 2>&1; then
    echo "  ok    $check"
  else
    echo "  FAIL  $check"
    failed=1
  fi
done < <(python3 -c '
import json, sys
for check in json.load(open(sys.argv[1])).get("checks", []):
    print(check)
' "$EVAL")

if [ "$count" = 0 ]; then
  echo "  FAIL  $name: eval defines no checks"
  exit 1
fi
exit "$failed"
