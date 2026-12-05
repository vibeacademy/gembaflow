#!/bin/bash
# scripts/codespace-postcreate.sh — Codespaces postCreate orchestrator.
#
# Replaces the silent `[ -f scripts/setup-solo-mode.sh ] && bash …; uv sync …`
# compound that previously lived in `.devcontainer/devcontainer.json`. Runs
# on every Codespace create AND rebuild — must be idempotent and
# non-interactive. Fail-tolerant on non-blocking warnings; surfaces those
# via WELCOME.md so the operator sees them on first VS Code load.

# Intentionally not using `set -e` — we want to continue past non-fatal
# failures and accumulate warnings into WELCOME.md.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib/version-stamp.sh
source "${SCRIPT_DIR}/lib/version-stamp.sh"

WELCOME="WELCOME.md"
WARNINGS=""

note_warning() {
    WARNINGS+="- $1"$'\n'
}

GITHUB_USER="${GITHUB_USER:-}"
GITHUB_REPOSITORY="${GITHUB_REPOSITORY:-}"

# ---------------------------------------------------------------------------
# git identity — name from $GITHUB_USER; email via post-2017 noreply form
# (`{id}+{login}@users.noreply.github.com`) so commits link back to the
# operator's GitHub profile.
# ---------------------------------------------------------------------------
if [ -n "$GITHUB_USER" ] && [ -z "$(git config --global user.name 2>/dev/null)" ]; then
    git config --global user.name "$GITHUB_USER" 2>/dev/null || true
fi

if [ -z "$(git config --global user.email 2>/dev/null)" ]; then
    if command -v gh >/dev/null 2>&1; then
        noreply=$(gh api user --jq '"\(.id)+\(.login)@users.noreply.github.com"' 2>/dev/null || echo "")
        if [ -n "$noreply" ]; then
            git config --global user.email "$noreply" 2>/dev/null || true
        elif [ -n "$GITHUB_USER" ]; then
            git config --global user.email "${GITHUB_USER}@users.noreply.github.com" 2>/dev/null || true
            note_warning "git user.email set with pre-2017 noreply form (gh api user did not return id); commits may not link back to your GitHub profile."
        fi
    fi
fi

# ---------------------------------------------------------------------------
# local git hooks — point at .githooks/ if present
# ---------------------------------------------------------------------------
if [ -d ".githooks" ]; then
    git config --local core.hooksPath .githooks 2>/dev/null || true
fi

# ---------------------------------------------------------------------------
# .mcp.json — copy from .mcp.example.json if missing
# ---------------------------------------------------------------------------
if [ ! -f ".mcp.json" ]; then
    if [ -f ".mcp.example.json" ]; then
        cp ".mcp.example.json" ".mcp.json"
    else
        note_warning ".mcp.example.json not found in template; .mcp.json not created. Run /bootstrap to set it up."
    fi
fi

# ---------------------------------------------------------------------------
# .gembaflow-version installedAt + version stamp (idempotent; only on first boot)
# ---------------------------------------------------------------------------
gembaflow_version_stamp
case $? in
    1)
        note_warning "version stamp deferred — \`gh release view\` could not reach upstream. Run \`/upgrade\` after \`/bootstrap\` to sync."
        ;;
esac

# ---------------------------------------------------------------------------
# .gembaflow-config.json — infer org/repo from $GITHUB_REPOSITORY; solo_mode default
# ---------------------------------------------------------------------------
if [ ! -f ".gembaflow-config.json" ] && [ -n "$GITHUB_REPOSITORY" ]; then
    org="${GITHUB_REPOSITORY%/*}"
    repo="${GITHUB_REPOSITORY#*/}"
    cat > .gembaflow-config.json <<EOF
{
  "org": "${org}",
  "repo": "${repo}",
  "solo_mode": true
}
EOF
fi

# ---------------------------------------------------------------------------
# bd (beads) CLI — pinned install. The version constant lives in
# scripts/lib/bd-version.sh; scripts/check-bd.sh is the gate that fails
# loudly on missing/mismatched versions. Here (non-interactive postCreate)
# failures downgrade to WELCOME.md warnings. See docs/BEADS.md.
# ---------------------------------------------------------------------------
# shellcheck source=scripts/lib/bd-version.sh
source "${SCRIPT_DIR}/lib/bd-version.sh"
if ! bash "${SCRIPT_DIR}/check-bd.sh" --quiet 2>/dev/null; then
    if command -v npm >/dev/null 2>&1; then
        npm install -g "@beads/bd@${GEMBAFLOW_BD_VERSION}" >/dev/null 2>&1 \
            || note_warning "\`npm install -g @beads/bd@${GEMBAFLOW_BD_VERSION}\` failed; install bd manually, then run \`scripts/check-bd.sh\` to verify."
        bash "${SCRIPT_DIR}/check-bd.sh" --quiet 2>/dev/null \
            || note_warning "bd version gate still failing after install — run \`scripts/check-bd.sh\` for details (pin: scripts/lib/bd-version.sh)."
    else
        note_warning "npm not found; bd (beads) was not installed. Install \`@beads/bd@${GEMBAFLOW_BD_VERSION}\` and verify with \`scripts/check-bd.sh\`."
    fi
fi

# ---------------------------------------------------------------------------
# .agents/plugins/gembaflow-flow/ — verify Antigravity plugin & hook bits.
#
# Antigravity loads the workspace plugin automatically from
# .agents/plugins/gembaflow-flow/. Verify hooks.json exists and ensure
# hook scripts are executable on container boot so safety guards, account
# routing, bd prime, and board regeneration work immediately.
# ---------------------------------------------------------------------------
_plugin_ready=false
_hooks_json=".agents/plugins/gembaflow-flow/hooks.json"
if [ -f "$_hooks_json" ]; then
    _plugin_ready=true
    chmod +x .agents/plugins/gembaflow-flow/hooks/*.sh 2>/dev/null || true
else
    note_warning "$_hooks_json not found; Antigravity safety gates, account guard, and board hooks are inactive."
fi

# ---------------------------------------------------------------------------
# Python dev deps — fail-tolerant (per SC5 of the quickstart plan)
# ---------------------------------------------------------------------------
if [ -f "pyproject.toml" ] && command -v uv >/dev/null 2>&1; then
    uv sync --extra dev 2>/dev/null || note_warning "\`uv sync --extra dev\` did not complete cleanly; run manually if Python dev deps are required."
fi

# ---------------------------------------------------------------------------
# WELCOME.md — re-written on every boot so warnings stay current. Gitignored
# (see .gitignore) so it never lands in the repo.
# ---------------------------------------------------------------------------
{
    echo "# Welcome to Gemba Flow"
    echo ""
    echo "Your Codespace is ready. **Next step:**"
    echo ""
    echo "1. Open this workspace in Antigravity (or your IDE agent)."
    echo "2. Run \`/bootstrap\` to walk through product → optional mockup → architecture → agent specialization → workflow activation."
    echo ""
    echo "After \`/bootstrap\`, you'll have a populated PRD, roadmap, technical architecture, specialized agents, and a Ready column."
    echo ""
    echo "---"
    echo ""
    echo "## Antigravity workspace plugin"
    echo ""
    if [ "$_plugin_ready" = "true" ]; then
        echo "Antigravity workspace plugin verified at \`.agents/plugins/gembaflow-flow/\` (\`hooks.json\` present and hook scripts executable)."
        echo "Safety guards, GitHub bot account routing, the beads context hook,"
        echo "and the board-render hooks are all active."
    else
        echo "Antigravity plugin hooks manifest (\`$_hooks_json\`) was not found."
        echo "Restore \`.agents/plugins/gembaflow-flow/\` from upstream before running agents."
    fi
    echo ""
    echo "---"
    echo ""
    echo "## Codespace setup notes"
    echo ""
    if [ -n "$WARNINGS" ]; then
        echo "The following non-blocking issues were detected during postCreate:"
        echo ""
        printf "%s" "$WARNINGS"
    else
        echo "_Setup completed cleanly — no warnings to surface._"
    fi
} > "$WELCOME"

exit 0
