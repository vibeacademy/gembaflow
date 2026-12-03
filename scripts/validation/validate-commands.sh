#!/bin/bash

# Validate Antigravity skill files have required frontmatter and no legacy Claude primitives
# Each skill file must have YAML frontmatter with a description

set -e

SKILLS_DIR=".agents/plugins/gembaflow-flow/skills"
ERRORS=0

echo "Validating skill files..."
echo ""

for file in "$SKILLS_DIR"/*/SKILL.md; do
    if [ ! -f "$file" ]; then
        continue
    fi

    skill_name=$(basename "$(dirname "$file")")

    # Check for YAML frontmatter
    if ! head -1 "$file" | grep -q "^---$"; then
        echo "FAIL: $skill_name/SKILL.md - Missing YAML frontmatter (must start with ---)"
        ERRORS=$((ERRORS + 1))
        continue
    fi

    # Extract frontmatter and check for description
    # Use awk for cross-platform compatibility (macOS head -n -1 not supported)
    frontmatter=$(awk '/^---$/{if(++c==2)exit}c==1' "$file")

    if ! echo "$frontmatter" | grep -q "^description:"; then
        echo "FAIL: $skill_name/SKILL.md - Missing 'description' in frontmatter"
        ERRORS=$((ERRORS + 1))
        continue
    fi

    # Check description is not empty
    description=$(echo "$frontmatter" | grep "^description:" | sed 's/^description:[[:space:]]*//')
    if [ -z "$description" ]; then
        echo "FAIL: $skill_name/SKILL.md - Empty description"
        ERRORS=$((ERRORS + 1))
        continue
    fi

    # Reject legacy Claude Code primitives in active skill definitions
    if grep -qE 'AskUserQuestion|TodoWrite|SubagentType|\.claude/|CLAUDE\.md' "$file"; then
        echo "FAIL: $skill_name/SKILL.md - Contains legacy Claude Code reference"
        ERRORS=$((ERRORS + 1))
        continue
    fi

    echo "PASS: $skill_name/SKILL.md"
done

echo ""
if [ $ERRORS -gt 0 ]; then
    echo "FAILED: $ERRORS skill file(s) have issues"
    exit 1
else
    echo "SUCCESS: All skill files valid"
    exit 0
fi
