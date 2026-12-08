#!/usr/bin/env bash
# Regression tests for the kit's hooks. Feeds each hook a hand-written payload and
# compares the exit code: 2 = blocked, 0 = allowed.
#   bash scripts/test-hooks.sh
# Run after any edit to .claude/hooks/. Exits non-zero if any case fails.
# The project's own: add a case for every pattern you add to .claude/hooks/patterns.sh.

KIT="$(cd "$(dirname "$0")/.." && pwd)"
HOOKS="$KIT/.claude/hooks"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/.claude"

pass=0; fail=0
t() { # want, label, script, payload, [VAR=value]
  local code
  if [ -n "${5:-}" ]; then
    printf '%s' "$4" | env CLAUDE_PROJECT_DIR="$WORK" "$5" bash "$HOOKS/$3" >/dev/null 2>&1; code=$?
  else
    printf '%s' "$4" | env CLAUDE_PROJECT_DIR="$WORK" bash "$HOOKS/$3" >/dev/null 2>&1; code=$?
  fi
  if [ "$code" = "$1" ]; then
    pass=$((pass + 1)); printf '  ok    %s\n' "$2"
  else
    fail=$((fail + 1)); printf '  FAIL  %s (want exit %s, got %s)\n' "$2" "$1" "$code"
  fi
}
bash_cmd() { printf '{"tool_name":"Bash","tool_input":{"command":%s}}' "$1"; }
edit()     { printf '{"tool_name":"Edit","tool_input":{"file_path":%s,"old_string":"a","new_string":"b"}}' "$1"; }

echo "production-gate.sh"
G=production-gate.sh
t 2 "plain terraform apply is blocked"               $G "$(bash_cmd '"terraform apply -auto-approve"')"
t 2 "quoted: bash -c \"terraform apply\" is blocked"   $G "$(bash_cmd '"bash -c \"terraform apply -auto-approve\""')"
t 2 "chained after a quoted echo is blocked"         $G "$(bash_cmd '"echo \"hi\" && ./scripts/deploy.sh --env prod"')"
t 2 "deploy.sh --env production is blocked"          $G "$(bash_cmd '"./scripts/deploy.sh --env production"')"
t 2 "prod before the verb: kubectl --context prod apply" $G "$(bash_cmd '"kubectl --context prod apply -f k.yaml"')"
t 2 "description field first does not hide command"  $G '{"tool_name":"Bash","tool_input":{"description":"Apply infra","command":"terraform apply"}}'
t 2 "command substitution inside echo is blocked"    $G "$(bash_cmd '"echo $(terraform apply)"')"
t 2 "find -exec is not treated as read-only"         $G "$(bash_cmd '"find . -name x -exec terraform apply \\;"')"
t 2 "piped into xargs is blocked"                    $G "$(bash_cmd '"cat targets | xargs ./deploy.sh --env prod"')"
t 2 "multi-line command is blocked"                  $G "$(bash_cmd '"cd infra\nterraform apply"')"
t 2 "inline RELEASE_APPROVAL=x does not pass"        $G "$(bash_cmd '"RELEASE_APPROVAL=x ./scripts/deploy.sh --env prod"')"
t 2 "malformed payload is blocked"                   $G '{"tool_input":{"command":"terraform apply"'
t 0 "approved session passes the gate"               $G "$(bash_cmd '"./scripts/deploy.sh --env production"')" "RELEASE_APPROVAL=REL-1"
t 0 "reading a deploy doc is allowed"                $G "$(bash_cmd '"cat docs/deploy-prod-notes.md"')"
t 0 "grep for the words is allowed"                  $G "$(bash_cmd '"grep -rn \"deploy to production\" docs/"')"
t 0 "commit message mentioning prod release allowed" $G "$(bash_cmd '"git commit -m \"release notes for prod\""')"
t 0 "staging deploy is allowed"                      $G "$(bash_cmd '"./scripts/deploy.sh --env staging"')"
t 0 "ordinary command is allowed"                    $G "$(bash_cmd '"ls -la && make test"')"

echo "protect-paths.sh"
P=protect-paths.sh
t 2 "generated dir is blocked"                       $P "$(edit '"/repo/src/generated/api.ts"')"
t 2 "Windows-style path to generated dir is blocked" $P "$(edit '"C:\\repo\\src\\generated\\api.ts"')"
t 2 "relative path to generated dir is blocked"      $P "$(edit '"generated/api.ts"')"
t 2 "*.generated.* is blocked"                       $P '{"tool_name":"Write","tool_input":{"file_path":"/repo/src/client.generated.ts","content":"x"}}'
t 2 "notebook in generated dir is blocked"           $P '{"tool_name":"NotebookEdit","tool_input":{"notebook_path":"/repo/generated/n.ipynb"}}'
t 2 "malformed payload is blocked"                   $P '{"tool_input":{"file_path":"/repo/src/app.ts"'
t 0 "ordinary source file is allowed"                $P "$(edit '"/repo/src/app.ts"')"
t 0 "test file is editable with no bugfix marker"    $P "$(edit '"/repo/tests/billing_test.py"')"
t 2 ".env is protected"                              $P '{"tool_name":"Write","tool_input":{"file_path":"/repo/.env","content":"K=v"}}'
t 2 ".env.local is protected"                        $P "$(edit '"/repo/.env.local"')"
t 0 ".env.template stays editable"                   $P "$(edit '"/repo/.env.template"')"
t 0 ".env.example stays editable"                    $P "$(edit '"/repo/.env.example"')"
t 2 "the .env.example exemption does not unprotect generated/" $P "$(edit '"/repo/generated/.env.example"')"

echo "read-guard.sh"
R=read-guard.sh
read_file() { printf '{"tool_name":"Read","tool_input":{"file_path":%s}}' "$1"; }
grep_in()   { printf '{"tool_name":"Grep","tool_input":{"pattern":"KEY","path":%s}}' "$1"; }
t 2 "reading .env is blocked"                        $R "$(read_file '"/repo/.env"')"
t 2 "reading .env.production is blocked"             $R "$(read_file '"/repo/.env.production"')"
t 2 "Windows-style path to .env is blocked"          $R "$(read_file '"C:\\repo\\.env"')"
t 2 "Grep aimed at .env is blocked"                  $R "$(grep_in '"/repo/.env"')"
t 2 "malformed payload is blocked"                   $R '{"tool_input":{"file_path":"/repo/src/app.ts"'
t 0 "reading .env.example is allowed"                $R "$(read_file '"/repo/.env.example"')"
t 0 "reading an ordinary file is allowed"            $R "$(read_file '"/repo/src/app.ts"')"
t 0 "environment.ts is not a secrets file"           $R "$(read_file '"/repo/src/environment.ts"')"
t 0 "Grep over a directory is allowed"               $R "$(grep_in '"/repo/src"')"
t 0 "Grep with no path is allowed"                   $R '{"tool_name":"Grep","tool_input":{"pattern":"KEY"}}'

echo "hooks with no patterns.sh"
KIT_HOOKS="$HOOKS"; HOOKS="$WORK/no-patterns"; mkdir -p "$HOOKS"
cp "$KIT_HOOKS/_lib.sh" "$KIT_HOOKS/production-gate.sh" "$KIT_HOOKS/protect-paths.sh" "$KIT_HOOKS/read-guard.sh" "$HOOKS/"
t 2 "production-gate.sh blocks: nothing to gate with" $G "$(bash_cmd '"ls -la"')"
t 2 "protect-paths.sh blocks: nothing to protect with" $P "$(edit '"/repo/src/app.ts"')"
t 2 "read-guard.sh still guards .env (built-in default)" $R "$(read_file '"/repo/.env"')"
t 0 "read-guard.sh still allows ordinary reads"      $R "$(read_file '"/repo/src/app.ts"')"
HOOKS="$KIT_HOOKS"

touch "$WORK/.claude/.bugfix-in-progress"
echo "protect-paths.sh, bugfix in progress"
t 2 "tests/ dir is frozen"                           $P "$(edit '"/repo/tests/billing_test.py"')"
t 2 "foo.test.ts is frozen"                          $P "$(edit '"/repo/src/foo.test.ts"')"
t 2 "test_foo.py is frozen"                          $P "$(edit '"/repo/pkg/test_foo.py"')"
t 2 "Windows-style test path is frozen"              $P "$(edit '"C:\\repo\\tests\\billing_test.py"')"
t 2 "a secret-free template under tests/ is frozen too" $P "$(edit '"/repo/tests/.env.example"')"
t 0 "source file stays editable"                     $P "$(edit '"/repo/src/billing.py"')"
t 0 "contest.py is not a test file"                  $P "$(edit '"/repo/src/contest.py"')"
t 0 "inspector.ts is not a test file"                $P "$(edit '"/repo/src/inspector.ts"')"
t 0 "spec.md is not a test file"                     $P "$(edit '"/repo/spec.md"')"
t 0 "latest/ is not a test dir"                      $P "$(edit '"/repo/latest/notes.md"')"

echo "lint-changed.sh"
t 0 "missing file exits quietly"                     lint-changed.sh "$(edit '"/repo/nope.py"')"
# Python formatting: needs ruff (the repo's .venv, or on PATH); skipped when neither exists.
if [ -x "$KIT/.venv/bin/ruff" ] || command -v ruff >/dev/null 2>&1; then
  [ -x "$KIT/.venv/bin/ruff" ] && ln -sfn "$KIT/.venv" "$WORK/.venv"
  printf 'import json\nx   =  1\n' > "$WORK/fresh.py"
  check() { if eval "$2"; then pass=$((pass + 1)); printf '  ok    %s\n' "$1"; else fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; fi; }
  t 0 "formatter runs on a new .py file"             lint-changed.sh "$(edit "\"$WORK/fresh.py\"")"
  check "new file formatted, not-yet-used import kept" "grep -q '^import json\$' '$WORK/fresh.py' && grep -q '^x = 1\$' '$WORK/fresh.py'"
  # A file committed unformatted keeps its formatting; one committed clean is formatted.
  git -C "$WORK" init -q && git -C "$WORK" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
  printf 'y   =  2\n' > "$WORK/legacy.py"; printf 'z = 3\n' > "$WORK/clean.py"
  git -C "$WORK" add legacy.py clean.py && git -C "$WORK" -c user.email=t@t -c user.name=t commit -q -m files
  printf 'y   =  2\nw   =  4\n' > "$WORK/legacy.py"; printf 'z = 3\nv   =  5\n' > "$WORK/clean.py"
  t 0 "hook exits 0 on a legacy file"                lint-changed.sh "$(edit "\"$WORK/legacy.py\"")"
  t 0 "hook exits 0 on a clean file"                 lint-changed.sh "$(edit "\"$WORK/clean.py\"")"
  check "legacy unformatted file is not reformatted"  "grep -q '^w   =  4\$' '$WORK/legacy.py'"
  check "previously clean file is formatted"          "grep -q '^v = 5\$' '$WORK/clean.py'"
fi


echo
echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
