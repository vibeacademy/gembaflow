#!/bin/bash
#
# Antigravity SessionStart Hook:
#   1. Unconditionally refreshes .gembaflow-boards/{kanban,techtree}.html
#   2. Injects `bd prime` tracker context via Antigravity injectSteps

set -uo pipefail

cat >/dev/null || true

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${HOOK_DIR}/../../../.." && pwd)"
RENDERER="${REPO_ROOT}/scripts/render-boards.mjs"

if [ -f "$RENDERER" ] && command -v node >/dev/null 2>&1; then
  node "$RENDERER" >/dev/null 2>&1 || true
fi

if [ -d "${REPO_ROOT}/.beads" ] && command -v bd >/dev/null 2>&1; then
  prime_text=$(cd "$REPO_ROOT" && bd prime 2>/dev/null || true)
  if [ -n "$prime_text" ]; then
    jq -n --arg msg "$prime_text" '{
      injectSteps: [
        {
          systemMessage: {
            systemMessage: $msg
          }
        }
      ]
    }'
    exit 0
  fi
fi

printf '{}\n'
