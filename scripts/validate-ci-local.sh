#!/usr/bin/env bash
# scripts/validate-ci-local.sh — run the cheap, local-runnable CI validators.
#
# Mirrors the non-Node, non-Python steps of .github/workflows/ci.yml so that
# /deliver (final checks) and /validate-epic (local gate) catch locally what CI
# would otherwise catch after a push. Canonical description and the "keep in
# sync with ci.yml" rule: docs/EPIC-BRANCH-WORKFLOW.md § "Local CI gate".
#
# Usage: npm run validate     (or ./scripts/validate-ci-local.sh)
# Runs every check even after a failure, prints a summary, and exits 1 if any
# failed. Requires shellcheck (as CI does).
# Not included (CI-only): lint/typecheck/test/build (npm scripts), python job.

set -uo pipefail

cd "$(dirname "$0")/.." || exit 1

if ! command -v shellcheck >/dev/null 2>&1; then
    echo "✗ shellcheck not found on PATH (CI requires it; validate-scripts needs it)."
    echo "  Install it, e.g. 'brew install shellcheck' (macOS) or 'apt-get install shellcheck'."
    exit 1
fi

FAILED=""

run() {
    local name="$1"
    shift
    echo "-> $name"
    if "$@"; then
        echo "   ok: $name"
    else
        echo "   FAIL: $name"
        FAILED="$FAILED $name"
    fi
}

if [ -x "node_modules/.bin/markdownlint-cli2" ]; then
    run markdownlint npx --no-install markdownlint-cli2 '**/*.md' '!node_modules' '!starters/**'
elif command -v markdownlint-cli2 >/dev/null 2>&1; then
    run markdownlint markdownlint-cli2 '**/*.md' '!node_modules' '!starters/**'
else
    echo "-> markdownlint (skipped: markdownlint-cli2 not installed)"
fi

run validate-json ./scripts/validation/validate-json.sh
run validate-version-parity ./scripts/validation/validate-version-parity.sh
run validate-scripts ./scripts/validation/validate-scripts.sh
run validate-commands ./scripts/validation/validate-commands.sh
run validate-agents ./scripts/validation/validate-agents.sh
run check-template-cleanliness ./scripts/check-template-cleanliness.sh
run validate-agent-policies ./scripts/validation/validate-agent-policies.sh
run lint-agent-policies ./scripts/lint-agent-policies.sh
run test-account-hook ./scripts/test-ensure-github-account.sh
run verify-agent-restrictions-protocol ./scripts/verify-agent-restrictions.sh --test protocol
run verify-agent-restrictions-docs ./scripts/verify-agent-restrictions.sh --test docs
if [ -d ".beads" ]; then
    run render-boards-check node ./scripts/render-boards.mjs --check
else
    run render-boards-fixture-check node ./scripts/render-boards.mjs --check --fixture scripts/fixtures/boards/happy
fi

if [ -n "$FAILED" ]; then
    echo "✗ CI validators failed:$FAILED"
    exit 1
fi
echo "→ All CI validators passed"
