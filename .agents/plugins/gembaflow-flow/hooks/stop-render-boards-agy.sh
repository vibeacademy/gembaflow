#!/bin/bash
#
# Antigravity Stop Hook:
#   Regenerates .gembaflow-boards/{kanban,techtree}.html once per turn.

set -uo pipefail

cat >/dev/null || true

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${HOOK_DIR}/../../../.." && pwd)"
RENDERER="${REPO_ROOT}/scripts/render-boards.mjs"

if [ -f "$RENDERER" ] && command -v node >/dev/null 2>&1; then
  node "$RENDERER" >/dev/null 2>&1 || true
fi

printf '{"decision":"allow"}\n'
