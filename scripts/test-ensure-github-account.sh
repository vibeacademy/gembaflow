#!/usr/bin/env bash
# scripts/test-ensure-github-account.sh — routing tests for
# .claude/hooks/ensure-github-account.sh (bb-9hy).
#
# Run: ./scripts/test-ensure-github-account.sh
# Exit 0 if all cases pass, 1 otherwise.
#
# `gh` is stubbed on PATH, so no real account is ever switched. The stub
# reports an active account and records every `gh auth switch --user X` in a
# log file; each case asserts the hook's exit code and the switch it made.
# Fixture command strings live in this file (not on a Bash command line) so
# running the suite never trips the hook itself.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$SCRIPT_DIR/../.claude/hooks/ensure-github-account.sh"

if ! command -v jq >/dev/null 2>&1; then
    echo "jq not found on PATH (the hook requires it)"
    exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin"
SWITCH_LOG="$WORK/switch.log"

cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
if [ "$1" = "auth" ] && [ "$2" = "status" ]; then
    echo "github.com"
    echo "  ✓ Logged in to github.com account stub-other (keyring)"
    echo "  - Active account: true"
    exit 0
fi
if [ "$1" = "auth" ] && [ "$2" = "switch" ]; then
    echo "$4" >>"$SWITCH_LOG"
    exit 0
fi
exit 0
STUB
chmod +x "$WORK/bin/gh"

export PATH="$WORK/bin:$PATH"
export SWITCH_LOG
export GEMBAFLOW_WORKER_ACCOUNT=test-worker
export GEMBAFLOW_REVIEWER_ACCOUNT=test-reviewer

PASSED=0
FAILED=0

# run_case <name> <expected exit> <expected switch ("none" or account)> <command> [tool_name]
run_case() {
    local name="$1" want_exit="$2" want_switch="$3" command="$4" tool="${5:-Bash}"
    : >"$SWITCH_LOG"
    local input got_exit got_switch
    input=$(jq -n --arg t "$tool" --arg c "$command" '{tool_name: $t, tool_input: {command: $c}}')
    echo "$input" | bash "$HOOK" >/dev/null 2>"$WORK/stderr"
    got_exit=$?
    got_switch="$(tr -d '\n' <"$SWITCH_LOG")"
    [ -z "$got_switch" ] && got_switch="none"
    if [ "$got_exit" = "$want_exit" ] && [ "$got_switch" = "$want_switch" ]; then
        echo "  PASS: $name"
        PASSED=$((PASSED + 1))
    else
        echo "  FAIL: $name (exit $got_exit want $want_exit; switch '$got_switch' want '$want_switch')"
        FAILED=$((FAILED + 1))
    fi
}

NL=$'\n'

echo "ensure-github-account hook routing"
run_case "worker-only create"            0 test-worker   'gh pr create --title "x" --body-file b.md'
run_case "worker with env prefix"        0 test-worker   'GH_DEBUG=1 gh pr create --fill'
run_case "reviewer-only comment"         0 test-reviewer 'gh pr comment 8 --body-file review.md'
run_case "reviewer-only review"          0 test-reviewer 'gh pr review 8 --approve'
run_case "reviewer after &&"             0 test-reviewer 'gh api user --jq .login && gh pr comment 8 --body-file r.md'
run_case "both patterns blocked"         2 none          "gh pr create --fill${NL}gh pr comment 8 --body-file r.md"
run_case "both via && blocked"           2 none          'gh pr create --fill && gh pr review 8 --approve'
run_case "heredoc body line + post"      2 none          "cat > r.md <<'EOF'${NL}gh pr create${NL}EOF${NL}gh pr comment 8 --body-file r.md"
run_case "passthrough other gh"          0 none          'gh pr view 8 --json state'
run_case "passthrough non-gh"            0 none          'npm test'
run_case "read-only grep mention"        0 none          'grep -n "gh pr create" docs/x.md'
run_case "read-only jq mention of both"  0 none          "jq -r 'select(.cmd|test(\"gh pr create, gh pr comment\"))' log.json"
run_case "echo mention of both"          0 none          'echo "use gh pr create then gh pr review"'
run_case "if/then comment"               0 test-reviewer 'if true; then gh pr comment 8 --body-file r.md; fi'
run_case "then on new line"              0 test-reviewer "if true${NL}then gh pr comment 8 --body-file r.md${NL}fi"
run_case "brace group comment"           0 test-reviewer '{ gh pr comment 8 --body-file r.md; }'
run_case "negated review"                0 test-reviewer '! gh pr review 8 --approve'
run_case "loop do create"                0 test-worker   'for i in 1; do gh pr create --fill; done'
run_case "-R repo create"                0 test-worker   'gh -R o/r pr create --fill'
run_case "--repo= comment"               0 test-reviewer 'gh --repo=o/r pr comment 8 --body-file r.md'
run_case "--repo space review"           0 test-reviewer 'gh --repo o/r pr review 8 --approve'
run_case "keyword suffix no match"       0 none          'echo x; /x/redo gh pr comment 8'
run_case "identifier suffix no match"    0 none          'undo gh pr create --fill'
run_case "if at start review"            0 test-reviewer 'if gh pr review 8 --approve; then :; fi'
run_case "while at start comment"        0 test-reviewer 'while gh pr comment 8 --body-file r.md; do break; done'
run_case "until suffix no match"         0 none          'echo x; /x/until gh pr comment 8'
run_case "limit: xargs prefix"          0 none          'echo 8 | xargs gh pr comment'
run_case "non-Bash tool ignored"        0 none          'gh pr create' Edit

echo ""
echo "Passed: $PASSED  Failed: $FAILED"
[ "$FAILED" -eq 0 ]
