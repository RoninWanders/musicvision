#!/usr/bin/env bash
# Regression tests for Antigravity (.agents/hooks/) hooks.
# Feeds camelCase PreToolUse/PostToolUse payloads and checks decision ("allow" vs "deny").
set -u

KIT="$(cd "$(dirname "$0")/.." && pwd)"
HOOKS="$KIT/.agents/hooks"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/.agents"

pass=0; fail=0
t() { # want_decision (allow|deny), label, script, payload, [VAR=value]
  local out decision
  if [ -n "${5:-}" ]; then
    out="$(printf '%s' "$4" | env "$5" bash "$HOOKS/$3" 2>/dev/null)"
  else
    out="$(printf '%s' "$4" | bash "$HOOKS/$3" 2>/dev/null)"
  fi
  decision="$(printf '%s' "$out" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("decision",""))' 2>/dev/null || true)"
  if [ "$decision" = "$1" ]; then
    pass=$((pass + 1)); printf '  ok    %s\n' "$2"
  else
    fail=$((fail + 1)); printf '  FAIL  %s (want %s, got %s | raw=%s)\n' "$2" "$1" "$decision" "$out"
  fi
}

cmd_payload() {
  python3 -c 'import json,sys; print(json.dumps({"cwd":sys.argv[1],"toolCall":{"id":"t1","name":"run_command","args":{"CommandLine":sys.argv[2]}}}))' "$WORK" "$1"
}
path_payload() {
  python3 -c 'import json,sys; print(json.dumps({"cwd":sys.argv[1],"toolCall":{"id":"t1","name":"edit_file","args":{"Path":sys.argv[2]}}}))' "$WORK" "$1"
}

echo "production-gate.sh (.agents/hooks)"
G=production-gate.sh
t deny  "terraform apply is blocked"                 $G "$(cmd_payload 'terraform apply -auto-approve')"
t deny  "gcloud compute instances create is blocked" $G "$(cmd_payload 'gcloud compute instances create md-1 --zone us-south1-a')"
t deny  "deploy to production is blocked"            $G "$(cmd_payload './scripts/deploy.sh --env production')"
t deny  "command substitution inside echo blocked"   $G "$(cmd_payload 'echo $(terraform apply)')"
t deny  "malformed JSON payload is blocked"          $G '{"toolCall":{"args":{"CommandLine":"ls"'
t allow "approved session passes the gate"           $G "$(cmd_payload './scripts/deploy.sh --env production')" "RELEASE_APPROVAL=REL-1"
t allow "terraform plan is allowed"                  $G "$(cmd_payload 'terraform -chdir=deploy/terraform plan')"
t allow "ordinary command is allowed"                $G "$(cmd_payload 'git status')"

echo "protect-paths.sh (.agents/hooks)"
P=protect-paths.sh
t deny  "generated directory is protected"           $P "$(path_payload '/repo/generated/foo.py')"
t deny  "*.generated.* file is protected"            $P "$(path_payload '/repo/src/schema.generated.ts')"
t deny  ".env is protected"                          $P "$(path_payload '/repo/.env')"
t deny  "malformed JSON payload is blocked"          $P '{"toolCall":{"args":{"Path":"/repo/src/app.py"'
t allow ".env.template is allowed"                   $P "$(path_payload '/repo/.env.template')"
t allow "ordinary source file is allowed"            $P "$(path_payload '/repo/src/app.py')"
t allow "test file allowed without bugfix marker"    $P "$(path_payload '/repo/tests/test_app.py')"
touch "$WORK/.agents/.bugfix-in-progress"
t deny  "test file frozen during bugfix"             $P "$(path_payload '/repo/tests/test_app.py')"
rm -f "$WORK/.agents/.bugfix-in-progress"

echo "lint-changed.sh (.agents/hooks)"
L=lint-changed.sh
lint_out="$(path_payload "$WORK/nonexistent.py" | bash "$HOOKS/$L")"
if [ "$lint_out" = "{}" ]; then
  pass=$((pass + 1)); printf '  ok    lint-changed outputs {}\n'
else
  fail=$((fail + 1)); printf '  FAIL  lint-changed outputs {} (got %s)\n' "$lint_out"
fi

echo
printf 'Results: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
