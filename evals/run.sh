#!/usr/bin/env bash
# Runs evals, each in its own throwaway git worktree at HEAD, and reports the pass rate.
#   bash evals/run.sh                 # every evals/*.json
#   bash evals/run.sh evals/foo.json  # just these
# Env: EVAL_MIN_PASS  pass-rate percent required to exit 0 (default 100)
# Needs: git, python3, and the claude CLI with ANTHROPIC_API_KEY (or a logged-in session).
set -u

ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "evals need a git repository"; exit 1; }
command -v claude >/dev/null 2>&1 || { echo "claude CLI not found on PATH"; exit 1; }

shopt -s nullglob
if [ "$#" -gt 0 ]; then EVALS=("$@"); else EVALS=("$ROOT"/evals/*.json); fi
if [ "${#EVALS[@]}" -eq 0 ]; then
  echo "no evals in evals/*.json yet; nothing to run"
  exit 0
fi

RUNS="$ROOT/evals/.runs"
rm -rf "$RUNS"; mkdir -p "$RUNS"
git -C "$ROOT" worktree prune

field() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get(sys.argv[2], sys.argv[3]))' "$1" "$2" "$3"; }

pass=0; total=0
for eval_file in "${EVALS[@]}"; do
  eval_file="$(realpath "$eval_file")"
  name="$(basename "$eval_file" .json)"
  total=$((total + 1))
  tree="$RUNS/$name"

  if ! git -C "$ROOT" worktree add --quiet --detach "$tree" HEAD; then
    echo "FAIL  $name (could not create worktree)"
    continue
  fi

  prompt="$(field "$eval_file" prompt "")"
  tools="$(field "$eval_file" allowed_tools "Read,Edit,Bash(make test)")"
  echo "RUN   $name"
  ( cd "$tree" && claude -p "$prompt" --allowedTools "$tools" --output-format json \
      > "$RUNS/$name.result.json" 2> "$RUNS/$name.stderr" )

  if ( cd "$tree" && bash "$ROOT/evals/check.sh" "$eval_file" "$RUNS/$name.result.json" ); then
    pass=$((pass + 1)); echo "PASS  $name"
  else
    echo "FAIL  $name (agent output kept in evals/.runs/)"
  fi
  git -C "$ROOT" worktree remove --force "$tree"
done

rate=$((pass * 100 / total))
echo
echo "$pass/$total evals passed ($rate%), required ${EVAL_MIN_PASS:-100}%"
[ "$rate" -ge "${EVAL_MIN_PASS:-100}" ]
