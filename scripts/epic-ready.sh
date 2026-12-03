#!/usr/bin/env bash
# scripts/epic-ready.sh — list the beads in an epic that /deliver can take next.
#
# `bd ready` under-reports inside an epic-branch epic: a committed bead stays
# open (claimed) until the epic PR merges (docs/EPIC-BRANCH-WORKFLOW.md §
# "Bead lifecycle"), so everything it blocks looks blocked. This script treats
# a blocker as satisfied when it is closed, OR when it is a child of THIS epic
# and carries the `committed` label (its code is on this epic's branch). A
# blocker committed under a different epic lives on a different, unmerged
# branch, so it only counts once closed.
#
# Usage:
#   ./scripts/epic-ready.sh <epic-id>          # tab-separated: id, priority, title
#   ./scripts/epic-ready.sh <epic-id> --check <bead-id>
#                                              # exit 0 if that bead is deliverable,
#                                              # 1 with the unmet blockers otherwise
# Exit 2 on any bd or parse failure — never reports "ready" on an error.
#
# Follows docs/BEADS-CONVENTIONS.md § "Script conventions": --json only,
# sanitize before jq, --limit 0, fail loudly on parse errors, bash 3.2 safe.

set -euo pipefail

EPIC="${1:?usage: $0 <epic-id> [--check <bead-id>]}"
CHECK=""
if [ "${2:-}" = "--check" ]; then
    CHECK="${3:?usage: $0 <epic-id> --check <bead-id>}"
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

die() {
    echo "epic-ready: $*" >&2
    exit 2
}

# bd JSON -> sanitized JSON in file $1; returns non-zero if bd fails or the
# output is empty.
bd_json() {
    local dest="$1"
    shift
    bd "$@" --json >"$TMP/raw.json" 2>"$TMP/err" || { cat "$TMP/err" >&2; return 1; }
    perl -pe 's/[\x00-\x09\x0b\x0c\x0e-\x1f]/ /g' "$TMP/raw.json" >"$dest"
    [ -s "$dest" ]
}

bd_json "$TMP/epic.json" show "$EPIC" || die "cannot read epic $EPIC"
jq -e '.[0].issue_type == "epic"' "$TMP/epic.json" >/dev/null || die "$EPIC is not an epic"

bd_json "$TMP/children.json" list --parent "$EPIC" --status all --limit 0 \
    || die "cannot list children of $EPIC"
jq -r '.[].id' "$TMP/children.json" >"$TMP/child-ids" || die "failed to parse children of $EPIC"

# Writes the unmet blockers of a bead ("id status") to $TMP/unmet; empty = deliverable.
unmet_blockers() {
    bd_json "$TMP/deps.json" dep list "$1" || die "cannot read dependencies of $1"
    jq -r --rawfile kids "$TMP/child-ids" '
        ($kids | split("\n") | map(select(length > 0))) as $children
        | .[]
        | select(.dependency_type == "blocks")
        | select(
            .status != "closed"
            and ((((.labels // []) | index("committed")) != null and (.id as $i | $children | index($i)) != null) | not)
          )
        | "\(.id) \(.status)"' "$TMP/deps.json" >"$TMP/unmet" \
        || die "failed to parse dependencies of $1"
}

if [ -n "$CHECK" ]; then
    grep -qxF "$CHECK" "$TMP/child-ids" || die "$CHECK is not a child of $EPIC"
    unmet_blockers "$CHECK"
    if [ -s "$TMP/unmet" ]; then
        echo "$CHECK is blocked by:"
        cat "$TMP/unmet"
        exit 1
    fi
    exit 0
fi

jq -r '.[] | select(.status == "open") | "\(.id)\t\(.priority)\t\(.title)"' "$TMP/children.json" \
    >"$TMP/open.tsv" || die "failed to parse children of $EPIC"

: >"$TMP/ready.tsv"
while IFS="$(printf '\t')" read -r id priority title; do
    [ -n "$id" ] || continue
    unmet_blockers "$id"
    if [ ! -s "$TMP/unmet" ]; then
        printf '%s\t%s\t%s\n' "$id" "$priority" "$title" >>"$TMP/ready.tsv"
    fi
done <"$TMP/open.tsv"

sort -t "$(printf '\t')" -k2,2n -k1,1 "$TMP/ready.tsv"
