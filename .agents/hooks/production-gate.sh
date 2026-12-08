#!/usr/bin/env bash
# PreToolUse hook on run_command: gates terraform/gcloud/prod deploys
# unless RELEASE_APPROVAL is set in the parent environment.

. "$(dirname "$0")/_lib.sh"

CMD="$(hook_field '.toolCall.args.CommandLine')" || hook_block "could not read the command from the hook payload."
[ -z "$CMD" ] && hook_allow

ALWAYS='terraform[[:space:]]+(apply|destroy|import)|pulumi[[:space:]]+(up|destroy)'
ALWAYS+='|gcloud[[:space:]]+((alpha|beta)[[:space:]]+)?(compute|container|run|bms|bare-metal-solution|network-connectivity|sql)[[:space:]](.*[[:space:]])?(create|delete|deploy|update|resize)([[:space:]]|$)'
VERBS='deploy|release|rollout|migrate|kubectl[[:space:]].*(apply|delete|scale|set|rollout)|helm[[:space:]]+(upgrade|install|rollback|uninstall)'
PROD='prod|production'
SAFE='cat|less|more|head|tail|grep|rg|ls|find|wc|file|stat|echo|printf|pwd|which|type|diff|mkdir|touch|git[[:space:]]+(log|show|diff|status|blame|grep|add|commit|stash|branch|switch|checkout|fetch)|gh[[:space:]]+(pr|issue)[[:space:]]+(view|list|create|comment|diff|checks)'

gated=0
if printf '%s' "$CMD" | grep -qiE "$ALWAYS"; then
  gated=1
elif printf '%s' "$CMD" | grep -qiE "$VERBS" && printf '%s' "$CMD" | grep -qiE "$PROD"; then
  gated=1
fi
[ "$gated" = 0 ] && hook_allow

only_safe() {
  case "$CMD" in
    *'$('*|*'`'*|*'<('*|*'>('*|*' -exec'*|*' -execdir'*|*' -ok '*) return 1 ;;
  esac
  local seg
  while IFS= read -r seg; do
    seg="${seg#"${seg%%[![:space:]]*}"}"
    [ -z "$seg" ] && continue
    printf '%s' "$seg" | grep -qE "^($SAFE)([[:space:]]|\$)" || return 1
  done < <(printf '%s\n' "$CMD" | sed -E 's/(&&|\|\||;|\|)/\n/g')
  return 0
}
only_safe && hook_allow

[ -n "${RELEASE_APPROVAL:-}" ] && hook_allow

hook_block "production deploys need a release authorization. Prepare the release, then stop and ask the release manager. Everything before this gate (staging, CI, the PR) is open to you."
