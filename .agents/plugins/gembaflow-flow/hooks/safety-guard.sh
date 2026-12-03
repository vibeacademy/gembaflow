#!/bin/bash
#
# Antigravity PreToolUse Hook: Gemba Flow + Beads Safety Guard
#
# Enforces project-level safety boundaries from AGENTS.md:
#   DENY:
#     - gh pr merge (only humans merge PRs)
#     - git push --no-verify (pre-push hook is mandatory)
#     - bd edit / bd create-form (interactive; hangs agents)
#     - bd delete (destructive; close or defer beads instead)
#     - Direct access to .beads/*.jsonl via file tools or shell commands
#     - Reading/writing secret files (.env, .env.* except .env.example/.sample/.template,
#       *.key, *.pem, credentials.json, secrets.json, *secret*, *credentials*)
#   ASK:
#     - bd dolt push / bd dolt pull (operator-authorized remote tracker sync)
#     - bd init (can overwrite tracker data)
#     - bd close (workers never close; operator-only post-merge)
#     - Plain git push --force / -f (--force-with-lease on non-main branches allowed)
#     - curl (SEC-01 fetch-and-execute guardrail)
#
# Contract: Antigravity PreToolUse stdin is camelCase protojson; stdout must be
# JSON with {"decision": "allow"|"deny"|"ask", "reason": "..."}.

set -euo pipefail

input=$(cat)

emit_decision() {
  local decision="$1"
  local reason="${2:-}"
  if [ -n "$reason" ]; then
    jq -n --arg d "$decision" --arg r "$reason" '{decision: $d, reason: $r}'
  else
    printf '{"decision":"%s"}\n' "$decision"
  fi
}

tool_name=$(printf '%s' "$input" | jq -r '.toolCall.name // empty' 2>/dev/null || true)

is_secret_path() {
  local p="$1"
  local base
  base="$(basename "$p")"
  case "$base" in
    .env.example|.env.sample|.env.template) return 1 ;;
    .env|.env.*) return 0 ;;
    *.key|*.pem|credentials.json|secrets.json) return 0 ;;
  esac
  case "$base" in
    *.md|*.mdx|*.txt|*.sh|*.ts|*.tsx|*.js|*.mjs|*.py) return 1 ;;
    *credentials*|*secret*) return 0 ;;
  esac
  return 1
}

is_beads_jsonl_path() {
  local p="$1"
  case "$p" in
    */.beads/*.jsonl|.beads/*.jsonl) return 0 ;;
  esac
  return 1
}

case "$tool_name" in
  read_file|edit_file|write_file)
    target_path=$(printf '%s' "$input" | jq -r '.toolCall.args.Path // .toolCall.args.path // empty' 2>/dev/null || true)
    if [ -n "$target_path" ] && is_secret_path "$target_path"; then
      emit_decision "deny" "Blocked by Gemba Flow safety guard: access to secret file '$target_path' is denied."
      exit 0
    fi
    if [ -n "$target_path" ] && is_beads_jsonl_path "$target_path"; then
      emit_decision "deny" "Blocked by Gemba Flow safety guard: direct access to '$target_path' is denied; use bd show/list --json instead."
      exit 0
    fi
    emit_decision "allow"
    exit 0
    ;;

  run_command)
    cmd=$(printf '%s' "$input" | jq -r '.toolCall.args.CommandLine // empty' 2>/dev/null || true)

    # 1. Hard denies
    if printf '%s' "$cmd" | grep -qE '(^|[;&|[:space:]])gh([[:space:]]+(-R|--repo)[=[:space:]][^[:space:]]+)?[[:space:]]+pr[[:space:]]+merge([[:space:];&|]|$)'; then
      emit_decision "deny" "Blocked by Gemba Flow Critical Rule 4: only humans merge PRs (gh pr merge is denied for all agents)."
      exit 0
    fi

    if printf '%s' "$cmd" | grep -qE '(^|[;&|[:space:]])git[[:space:]]+push([[:space:]][^;&|]*)?--no-verify([[:space:];&|]|$)'; then
      emit_decision "deny" "Blocked by Gemba Flow Critical Rule 2: git push --no-verify is forbidden."
      exit 0
    fi

    if printf '%s' "$cmd" | grep -qE '(^|[;&|[:space:]])bd[[:space:]]+(edit|create-form)([[:space:];&|]|$)'; then
      emit_decision "deny" "Blocked by Gemba Flow Critical Rule 10: bd edit and bd create-form are interactive and hang agents; use bd update flags instead."
      exit 0
    fi

    if printf '%s' "$cmd" | grep -qE '(^|[;&|[:space:]])bd[[:space:]]+delete([[:space:];&|]|$)'; then
      emit_decision "deny" "Blocked by Gemba Flow safety guard: bd delete is destructive; close or defer beads instead."
      exit 0
    fi

    if printf '%s' "$cmd" | grep -qE '(^|[[:space:]/'"'"'"])\.beads/[^[:space:]/'"'"'"]+\.jsonl([[:space:];&|'"'"'"]|$)'; then
      emit_decision "deny" "Blocked by Gemba Flow safety guard: direct shell access to .beads/*.jsonl is denied; use bd show/list --json instead."
      exit 0
    fi

    if printf '%s' "$cmd" | grep -qE '(^|[;&|[:space:]])(cat|head|tail|less|more|bat|sed|awk|grep|cp|mv|tee)([[:space:]]|[[:space:]][^;&|]*[[:space:]/])(\.env(\.[A-Za-z0-9_-]+)?|[^[:space:]/]+\.(key|pem)|credentials\.json|secrets\.json)([[:space:];&|]|$)'; then
      if ! printf '%s' "$cmd" | grep -qE '\.env\.(example|sample|template)'; then
        emit_decision "deny" "Blocked by Gemba Flow safety guard: reading or copying secret files (.env*, *.key, *.pem, credentials/secrets.json) via shell is denied."
        exit 0
      fi
    fi

    # 2. Explicit operator confirmation gates
    if printf '%s' "$cmd" | grep -qE '(^|[;&|[:space:]])bd[[:space:]]+dolt[[:space:]]+(push|pull)([[:space:];&|]|$)'; then
      emit_decision "ask" "Beads remote sync (bd dolt push/pull) requires explicit operator authorization."
      exit 0
    fi

    if printf '%s' "$cmd" | grep -qE '(^|[;&|[:space:]])bd[[:space:]]+init([[:space:];&|]|$)'; then
      emit_decision "ask" "bd init can overwrite tracker data and requires explicit operator authorization."
      exit 0
    fi

    if printf '%s' "$cmd" | grep -qE '(^|[;&|[:space:]])bd[[:space:]]+close([[:space:];&|]|$)'; then
      emit_decision "ask" "Workers never bd close directly; confirm PR merge is verified before closing a bead."
      exit 0
    fi

    if printf '%s' "$cmd" | grep -qE '(^|[;&|[:space:]])git[[:space:]]+push([[:space:]][^;&|]*)?([[:space:]]--force([[:space:];&|]|$)|[[:space:]]-f([[:space:];&|]|$))'; then
      if ! printf '%s' "$cmd" | grep -qE -- '--force-with-lease'; then
        emit_decision "ask" "Plain git push --force/-f requires explicit operator authorization (prefer --force-with-lease on epic/* branches)."
        exit 0
      fi
    fi

    if printf '%s' "$cmd" | grep -qE '(^|[;&|[:space:]])curl([[:space:];&|]|$)'; then
      emit_decision "ask" "SEC-01 guardrail: curl requires operator approval."
      exit 0
    fi

    emit_decision "allow"
    exit 0
    ;;

  *)
    emit_decision "allow"
    exit 0
    ;;
esac
