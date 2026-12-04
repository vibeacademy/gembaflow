"""Antigravity run_workflow deterministic loop driver for /drain.

Replaces prompt-driven turn counting with deterministic Python orchestration:
- Processes the pre-flighted, sorted ready snapshot sequentially (one bead at a time).
- Enforces `safety:hot` refusal, `DRAIN_REVERSIBLES_WINDOW_MIN` rate limit between
  consecutive `safety:reversible` merges, `--max-tickets`, `--until` UTC deadline,
  3-consecutive-failure hard stop, >= 2 Merged-NotDeployed hard stop (#189), and
  production re-baseline degradation hard stop.
- Persists atomic `/tmp/drain-state-<drain_id>.json` checkpoints so `/drain --resume`
  remains fully compatible with `scripts/emit-drain-summary.mjs`.
"""

from datetime import datetime, timezone
import json
import os

drain_id = args["drain_id"]
drain_bead = args["drain_bead"]
snapshot = args["snapshot"]
baseline_errors_per_min = float(args.get("baseline_errors_per_min", 0.0))
include_reversible = bool(args.get("include_reversible", False))
reversibles_window_min = int(args.get("reversibles_window_min", 30))
max_tickets = args.get("max_tickets")
until_iso = args.get("until_iso")
public_base_url = args.get("public_base_url", "")
state_file = args.get("state_file") or f"/tmp/drain-state-{drain_id}.json"


def utc_now():
    return datetime.now(timezone.utc)


def utc_iso():
    return utc_now().strftime("%Y-%m-%dT%H:%M:%SZ")


def parse_iso(ts):
    return datetime.fromisoformat(ts.replace("Z", "+00:00"))


def save_state(state):
    """Best-effort atomic write to state_file (tmp + os.replace)."""
    state["lastWriteTime"] = utc_iso()
    try:
        tmp = f"{state_file}.tmp"
        with open(tmp, "w", encoding="utf-8") as fh:
            json.dump(state, fh, indent=2)
        os.replace(tmp, state_file)
    except OSError as exc:
        log(f"WARN: failed to persist drain state to {state_file}: {exc}")


CYCLE_RESULT_SCHEMA = {
    "type": "object",
    "required": [
        "bead_id",
        "outcome",
        "pr_number",
        "merge_sha",
        "deploy_id",
        "bridge_run_id",
        "gate_run_id",
        "rollback_run_id",
        "sentry_after",
        "rebaseline_ok",
        "reason",
    ],
    "properties": {
        "bead_id": {"type": "string"},
        "outcome": {
            "type": "string",
            "enum": [
                "Done",
                "Blocked",
                "Blocked-Rolled-Back",
                "Merged-NotDeployed",
                "Skipped",
            ],
        },
        "pr_number": {"type": ["integer", "null"]},
        "merge_sha": {"type": ["string", "null"]},
        "deploy_id": {"type": ["string", "null"]},
        "bridge_run_id": {"type": ["string", "null"]},
        "gate_run_id": {"type": ["string", "null"]},
        "rollback_run_id": {"type": ["string", "null"]},
        "sentry_after": {"type": ["number", "null"]},
        "rebaseline_ok": {"type": "boolean"},
        "reason": {"type": "string"},
    },
}


def build_bead_prompt(item):
    bead_id = item["id"]
    title = item["title"]
    safety = item["safety_class"]
    return f"""Execute exactly ONE /drain per-iteration cycle for bead `{bead_id}` ({title}).

Drain context:
- `drain_id`: {drain_id}
- `drain_bead`: {drain_bead}
- `bead_id`: {bead_id}
- `safety_class`: {safety}
- `baseline_errors_per_min`: {baseline_errors_per_min}
- `PUBLIC_BASE_URL`: {public_base_url or "(resolve from environment)"}
- `DRAIN_CONTEXT`: true

Follow `.agents/plugins/gembaflow-flow/skills/drain/SKILL.md` per-iteration cycle steps 3–13 strictly:
1. Refuse immediately (outcome="Skipped") if the bead belongs to an `epic/*` branch (carries `committed` or has an open `epic/*` PR) or carries `safety:hot`.
2. Claim atomically (`bd update {bead_id} --claim`). If already claimed by another worker, return outcome="Skipped".
3. Execute `/work-ticket {bead_id}` with `DRAIN_CONTEXT=true` (implement, test, PR with `Bead: {bead_id}` + copied `{safety}` label, watch CI up to 3 attempts, chained `/review-pr`).
4. If CI stays red after 3 attempts or `/review-pr` returns NO-GO: label `drain-blocked`, post `bd comment {bead_id}`, never close, return outcome="Blocked".
5. Refuse `epic/*` PR heads. Otherwise dispatch `drain-merge-bridge.yml` via `repository_dispatch` (`event_type=drain-merge`, `client_payload[pr_number]=<PR>`). NEVER invoke `gh pr merge`.
6. If the merge gate denies, label `drain-blocked`, post `bd comment`, return outcome="Blocked".
7. Poll `node scripts/deploy-status/interface.mjs "$MERGE_SHA"` (up to 10m with `#194` auto-trigger fallback after 5 consecutive `pending`). On terminal deploy failure with no rollback target, label `drain-stuck-on-deploy`, post `bd comment`, return outcome="Merged-NotDeployed".
8. Validate live production (`@smoke-production` Playwright or lightweight health + entity-safe curl marker for `safety:internal`).
9. On pass: independently verify `gh pr view <N> --json state,mergedAt` confirms `MERGED`, then `bd close {bead_id}` with provenance, post audit comments on `{bead_id}` and `{drain_bead}`, and return outcome="Done".
10. On validation failure after a live deploy: run `rollback-production.yml`, label `drain-blocked`, re-baseline Sentry (`node scripts/sentry-baseline.mjs`), set `rebaseline_ok` accurately, post audit comments on `{bead_id}` and `{drain_bead}`, and return outcome="Blocked-Rolled-Back".

Return your final structured JSON payload via `finish`.
"""


state = {
    "drainId": drain_id,
    "drainBead": drain_bead,
    "startTime": utc_iso(),
    "lastWriteTime": utc_iso(),
    "baselineErrorsPerMin": baseline_errors_per_min,
    "snapshotOrder": [item["id"] for item in snapshot],
    "currentCycle": 0,
    "currentCycleStep": "snapshot",
    "currentTicket": None,
    "shipped": [],
    "blocked": [],
    "rolledBack": [],
    "mergedNotDeployed": [],
    "skipped": [],
    "haltReason": None,
    "productionStatus": {
        "baselineBefore": baseline_errors_per_min,
        "baselineAfter": baseline_errors_per_min,
        "healthy": True,
    },
}
save_state(state)

consecutive_failures = 0
merged_not_deployed_count = 0
processed_count = 0
last_reversible_merge_at = None
until_dt = parse_iso(until_iso) if until_iso else None

phase(f"Drain Execution ({len(snapshot)} beads)")
pending = list(snapshot)

while pending:
    if until_dt and utc_now() >= until_dt:
        state["haltReason"] = f"until-deadline ({until_iso})"
        log(f"Halting drain: deadline {until_iso} reached")
        break

    if max_tickets is not None and processed_count >= int(max_tickets):
        state["haltReason"] = f"max-tickets ({max_tickets})"
        log(f"Halting drain: max_tickets={max_tickets} reached")
        break

    if consecutive_failures >= 3:
        state["haltReason"] = "consecutive-failure threshold (3)"
        log("Halting drain: 3 consecutive failures")
        break

    if merged_not_deployed_count >= 2:
        state["haltReason"] = "merged-not-deployed accumulation (>=2)"
        log("Halting drain: >=2 Merged-NotDeployed outcomes")
        break

    # Pick first eligible bead respecting reversible rate limit
    picked_index = None
    for idx, candidate in enumerate(pending):
        safety = candidate.get("safety_class", "")
        if safety == "safety:hot":
            picked_index = idx
            break
        if safety == "safety:reversible":
            if not include_reversible:
                picked_index = idx
                break
            if last_reversible_merge_at is not None:
                elapsed_min = (utc_now() - last_reversible_merge_at).total_seconds() / 60.0
                if elapsed_min < reversibles_window_min:
                    continue
        picked_index = idx
        break

    if picked_index is None:
        # Only rate-limited reversibles remain
        for rem in pending:
            state["skipped"].append(
                {
                    "id": rem["id"],
                    "title": rem["title"],
                    "safetyClass": rem.get("safety_class"),
                    "reason": (
                        f"rate-limited ({reversibles_window_min}m window between "
                        "safety:reversible merges)"
                    ),
                }
            )
        log("Remaining beads are rate-limited safety:reversible; deferring to next run")
        break

    item = pending.pop(picked_index)
    bead_id = item["id"]
    safety = item.get("safety_class", "")

    if safety == "safety:hot" or (safety == "safety:reversible" and not include_reversible):
        reason = (
            "safety:hot — always skipped by drain"
            if safety == "safety:hot"
            else "safety:reversible — --include-reversible not set"
        )
        state["skipped"].append(
            {
                "id": bead_id,
                "title": item["title"],
                "safetyClass": safety,
                "reason": reason,
            }
        )
        log(f"Skipped {bead_id}: {reason}")
        save_state(state)
        continue

    state["currentCycle"] += 1
    state["currentTicket"] = bead_id
    state["currentCycleStep"] = "dispatch"
    save_state(state)

    log(f"Cycle {state['currentCycle']}: starting {bead_id} ({safety})")
    result = await agent(
        build_bead_prompt(item),
        schema=CYCLE_RESULT_SCHEMA,
        role=f"Drain {bead_id}",
        type_name="self",
        workspace="inherit",
    )
    processed_count += 1

    outcome = result["outcome"]
    entry = {
        "id": bead_id,
        "title": item["title"],
        "safetyClass": safety,
        "prNumber": result["pr_number"],
        "mergeSha": result["merge_sha"],
        "deployId": result["deploy_id"],
        "bridgeRunId": result["bridge_run_id"],
        "gateRunId": result["gate_run_id"],
        "rollbackRunId": result["rollback_run_id"],
        "reason": result["reason"],
    }

    if result["sentry_after"] is not None:
        state["productionStatus"]["baselineAfter"] = result["sentry_after"]

    if outcome == "Done":
        state["shipped"].append(entry)
        consecutive_failures = 0
        if safety == "safety:reversible":
            last_reversible_merge_at = utc_now()
    elif outcome == "Blocked":
        state["blocked"].append(entry)
        consecutive_failures += 1
    elif outcome == "Merged-NotDeployed":
        state["mergedNotDeployed"].append(entry)
        consecutive_failures += 1
        merged_not_deployed_count += 1
    elif outcome == "Blocked-Rolled-Back":
        state["rolledBack"].append(entry)
        consecutive_failures += 1
        if not result["rebaseline_ok"]:
            state["productionStatus"]["healthy"] = False
            state["haltReason"] = "re-baseline failure after rollback"
            save_state(state)
            log(f"Halting drain: re-baseline failed after rollback of {bead_id}")
            break
    else:
        state["skipped"].append(entry)

    state["currentCycleStep"] = f"recorded:{outcome}"
    save_state(state)
    log(f"Cycle {state['currentCycle']} finished: {bead_id} -> {outcome}")

phase("Drain Complete")
state["currentCycleStep"] = "complete"
save_state(state)

print(
    json.dumps(
        {
            "drainId": drain_id,
            "drainBead": drain_bead,
            "stateFile": state_file,
            "processed": processed_count,
            "shipped": len(state["shipped"]),
            "blocked": len(state["blocked"]),
            "rolledBack": len(state["rolledBack"]),
            "mergedNotDeployed": len(state["mergedNotDeployed"]),
            "skipped": len(state["skipped"]),
            "haltReason": state["haltReason"],
            "productionHealthy": state["productionStatus"]["healthy"],
        },
        indent=2,
    )
)
