#!/usr/bin/env bash
# Checks that this machine can run the kit (WSL2 or any Linux). Changes nothing.
#   bash scripts/doctor.sh
KIT="$(cd "$(dirname "$0")/.." && pwd)"
problems=0; warnings=0
ok()   { printf '  ok    %s\n' "$1"; }
warn() { printf '  WARN  %s\n' "$1"; warnings=$((warnings + 1)); }
bad()  { printf '  FAIL  %s\n' "$1"; problems=$((problems + 1)); }
has()  { command -v "$1" >/dev/null 2>&1; }

echo "Environment"
if grep -qi microsoft /proc/version 2>/dev/null; then ok "running inside WSL2"; else ok "running on Linux/macOS (not WSL)"; fi
case "$KIT" in
  /mnt/[a-z]/*) warn "kit is on the Windows drive ($KIT). File I/O is slow there and file watching is unreliable; clone it under ~ inside WSL instead." ;;
  *)            ok "kit is on the Linux filesystem" ;;
esac

echo "Tools"
if has git; then ok "git"; else bad "git is missing (sudo apt install git): the artifact chain is git commits"; fi
if has jq; then ok "jq (hook JSON parser)"
elif has python3; then ok "python3 (hook JSON parser; jq is optional)"
else bad "neither jq nor python3: hooks will block every call (sudo apt install jq)"; fi
if has python3; then ok "python3 (evals)"; else warn "python3 is missing: evals/run.sh and evals/check.sh need it"; fi
if has claude; then ok "claude CLI"; else warn "claude CLI not on PATH inside this shell: install Claude Code in this distro"; fi
if has make; then ok "make"; else warn "make is missing: the example commands and evals assume it"; fi
if has node; then ok "node (workflow logic tests)"; else warn "node is missing: the review-fanout logic tests are skipped"; fi

echo "Repository"
if git -C "$KIT" rev-parse --git-dir >/dev/null 2>&1; then
  ok "inside a git repository"
  [ "$(git -C "$KIT" config --get core.autocrlf)" = "true" ] && warn "core.autocrlf=true can rewrite line endings; .gitattributes pins LF, keep it committed"
else
  warn "not a git repository yet: run git init before using the artifact chain"
fi

crlf=0
while IFS= read -r f; do
  if grep -q $'\r' "$f"; then bad "CRLF line endings in ${f#"$KIT"/}: bash will fail on it (fix: sed -i 's/\r\$//' <file>)"; crlf=1; fi
done < <(find "$KIT/.claude/hooks" "$KIT/scripts" "$KIT/evals" -name '*.sh' 2>/dev/null)
[ "$crlf" = 0 ] && ok "all shell scripts use LF line endings"

if python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$KIT/.claude/settings.json" 2>/dev/null; then
  ok ".claude/settings.json is valid JSON"
else
  bad ".claude/settings.json is not valid JSON: no hook will load"
fi

echo "Hooks"
if out="$(bash "$KIT/scripts/test-hooks.sh" 2>&1)"; then
  ok "hook regression suite: $(printf '%s\n' "$out" | tail -1)"
else
  bad "hook regression suite: $(printf '%s\n' "$out" | tail -1)"
  printf '%s\n' "$out" | grep FAIL | sed 's/^/        /'
fi

if has node; then
  shown=0
  for wf in review-fanout plan-panel; do
    [ -f "$KIT/scripts/test-$wf.mjs" ] || continue
    [ "$shown" = 0 ] && { echo "Workflows"; shown=1; }
    if out="$(node "$KIT/scripts/test-$wf.mjs" 2>&1)"; then
      ok "$wf logic: $(printf '%s\n' "$out" | tail -1)"
    else
      bad "$wf logic: $(printf '%s\n' "$out" | tail -1)"
      printf '%s\n' "$out" | grep FAIL | sed 's/^/        /'
    fi
  done
fi

echo
echo "$problems problem(s), $warnings warning(s)"
[ "$problems" = 0 ]
