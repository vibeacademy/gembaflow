#!/bin/bash
#
# Antigravity PreToolUse Hook: GitHub Account Switcher (Standalone)
#
# Automatically switches to the configured worker/reviewer GitHub account before
# PR creation (`gh pr create`) or review/comment (`gh pr review` / `gh pr comment`)
# commands. Refuses ambiguous commands invoking both worker and reviewer operations.
#
# Resolution order for bot accounts:
#   1. GEMBAFLOW_WORKER_ACCOUNT / GEMBAFLOW_REVIEWER_ACCOUNT (via scripts/lib/env-compat.sh)
#   2. .gembaflow-config.json (.bot.worker / .bot.reviewer) when present
#   3. env-compat.sh defaults
#
# Contract: Antigravity PreToolUse stdin is camelCase protojson; stdout must be
# JSON with {"decision": "allow"|"deny", "reason": "..."}.

set -euo pipefail

input=$(cat)

# Fast-exit gate: skip jq + subprocess for non-PR commands
if ! printf '%s' "$input" | grep -qE 'gh([[:space:]]+(-R|--repo)[=[:space:]][^[:space:]]+)?[[:space:]]+pr[[:space:]]+(create|review|comment)'; then
  printf '{"decision":"allow"}\n'
  exit 0
fi

tool_name=$(printf '%s' "$input" | jq -r '.toolCall.name // empty' 2>/dev/null || true)
tool_command=$(printf '%s' "$input" | jq -r '.toolCall.args.CommandLine // empty' 2>/dev/null || true)

if [ "$tool_name" != "run_command" ] || [ -z "$tool_command" ]; then
  printf '{"decision":"allow"}\n'
  exit 0
fi

nl=$'\n'
invoke_prefix="(^|[;&|(\`${nl}])[[:space:]]*(([!{]|if|while|until|then|do|else|elif|time)[[:space:]]+)*([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*"
gh_pr='gh([[:space:]]+(-R[[:space:]]*|--repo[=[:space:]])[^[:space:]]+)?[[:space:]]+pr[[:space:]]+'
invoke_end='([[:space:]]|$)'

wants_worker=0
wants_reviewer=0
if [[ "$tool_command" =~ ${invoke_prefix}${gh_pr}create${invoke_end} ]]; then
  wants_worker=1
fi
if [[ "$tool_command" =~ ${invoke_prefix}${gh_pr}(review|comment)${invoke_end} ]]; then
  wants_reviewer=1
fi

if [[ $wants_worker -eq 1 && $wants_reviewer -eq 1 ]]; then
  jq -n --arg r "Blocked: command invokes both PR creation (worker) and PR review/comment (reviewer). Split them and write bodies with write_file + --body-file." \
    '{decision: "deny", reason: $r}'
  exit 0
fi

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${HOOK_DIR}/../../../.." && pwd)"
# shellcheck source=../../../../scripts/lib/env-compat.sh
source "${REPO_ROOT}/scripts/lib/env-compat.sh"

WORKER_ACCOUNT="$(gf_worker_account)"
REVIEWER_ACCOUNT="$(gf_reviewer_account)"

# If env vars were unset and .gembaflow-config.json specifies bot logins, prefer them
if [ -f "${REPO_ROOT}/.gembaflow-config.json" ]; then
  if [ -z "${GEMBAFLOW_WORKER_ACCOUNT:-}" ] && [ -z "${AGILE_FLOW_WORKER_ACCOUNT:-}" ]; then
    cfg_w=$(jq -r '.bot.worker // empty' "${REPO_ROOT}/.gembaflow-config.json" 2>/dev/null || true)
    [ -n "$cfg_w" ] && [ "$cfg_w" != "your-worker-bot-account" ] && WORKER_ACCOUNT="$cfg_w"
  fi
  if [ -z "${GEMBAFLOW_REVIEWER_ACCOUNT:-}" ] && [ -z "${AGILE_FLOW_REVIEWER_ACCOUNT:-}" ]; then
    cfg_r=$(jq -r '.bot.reviewer // empty' "${REPO_ROOT}/.gembaflow-config.json" 2>/dev/null || true)
    [ -n "$cfg_r" ] && [ "$cfg_r" != "your-reviewer-bot-account" ] && REVIEWER_ACCOUNT="$cfg_r"
  fi
fi

required_account=""
if [[ $wants_worker -eq 1 ]]; then
  required_account="$WORKER_ACCOUNT"
elif [[ $wants_reviewer -eq 1 ]]; then
  required_account="$REVIEWER_ACCOUNT"
else
  printf '{"decision":"allow"}\n'
  exit 0
fi

current_account=$(gh auth status 2>&1 | grep -B2 "Active account: true" | grep "Logged in to" | sed 's/.*account \([^ ]*\).*/\1/' || true)

if [[ "$current_account" != "$required_account" ]]; then
  if ! switch_err=$(gh auth switch --user "$required_account" 2>&1); then
    jq -n --arg r "GitHub account switch to '${required_account}' failed: ${switch_err}. Ensure it is logged in via gh auth login --user ${required_account}." \
      '{decision: "deny", reason: $r}'
    exit 0
  fi
fi

printf '{"decision":"allow"}\n'
