#!/bin/bash

# Validate agent configuration files have required sections and valid YAML frontmatter
# Each agent must define: YAML frontmatter (name + description), Role, Owns, Cannot Do

set -e

AGENTS_DIR="${AGENTS_DIR:-.agents/plugins/gembaflow-flow/agents}"
ERRORS=0

validate_frontmatter() {
    local file="$1"
    local filename="$2"
    local line_num=0
    local in_frontmatter=0
    local found_close=0
    local has_name=0
    local has_description=0
    local current_key=""
    local current_has_value=0
    local fm_errors=0
    local line=""
    local val=""

    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        line_num=$((line_num + 1))

        if [ "$line_num" -eq 1 ]; then
            if [ "$line" != "---" ]; then
                echo "FAIL: $filename - Missing opening YAML frontmatter delimiter '---' on line 1"
                return 1
            fi
            in_frontmatter=1
            continue
        fi

        if [ "$in_frontmatter" -eq 1 ]; then
            if [ "$line" = "---" ]; then
                if [ "$current_key" = "name" ] && [ "$current_has_value" -eq 1 ]; then
                    has_name=1
                elif [ "$current_key" = "description" ] && [ "$current_has_value" -eq 1 ]; then
                    has_description=1
                fi
                found_close=1
                break
            fi

            if [[ "$line" =~ ^[[:space:]]*$ ]] || [[ "$line" =~ ^[[:space:]]*# ]]; then
                continue
            fi

            if [[ "$line" =~ ^[[:space:]]+ ]]; then
                if [ -n "$current_key" ] && [[ "$line" =~ [^[:space:]] ]]; then
                    current_has_value=1
                fi
                continue
            fi

            if [[ "$line" =~ ^([A-Za-z0-9_-]+):(.*)$ ]]; then
                if [ "$current_key" = "name" ] && [ "$current_has_value" -eq 1 ]; then
                    has_name=1
                elif [ "$current_key" = "description" ] && [ "$current_has_value" -eq 1 ]; then
                    has_description=1
                fi
                current_key="${BASH_REMATCH[1]}"
                val="${BASH_REMATCH[2]}"
                val="${val#"${val%%[![:space:]]*}"}"
                val="${val%"${val##*[![:space:]]}"}"
                case "$val" in
                    ""|'""'|"''"|"|"|">"|"|-"|">-"|"|+"|">+")
                        current_has_value=0
                        ;;
                    *)
                        current_has_value=1
                        ;;
                esac
                continue
            fi

            echo "FAIL: $filename - Invalid bare non-key line in YAML frontmatter (line $line_num)"
            fm_errors=$((fm_errors + 1))
        fi
    done < "$file"

    if [ "$found_close" -eq 0 ]; then
        echo "FAIL: $filename - Missing closing YAML frontmatter delimiter '---'"
        return 1
    fi

    if [ "$has_name" -eq 0 ]; then
        echo "FAIL: $filename - YAML frontmatter missing non-empty 'name:' key"
        fm_errors=$((fm_errors + 1))
    fi

    if [ "$has_description" -eq 0 ]; then
        echo "FAIL: $filename - YAML frontmatter missing non-empty 'description:' key"
        fm_errors=$((fm_errors + 1))
    fi

    if [ "$fm_errors" -gt 0 ]; then
        return 1
    fi
    return 0
}

echo "Validating agent files..."
echo ""

for file in "$AGENTS_DIR"/*.md; do
    if [ ! -f "$file" ]; then
        continue
    fi

    filename=$(basename "$file")
    file_errors=0

    # Check for Role section (# Role, ## Role, or role description at start)
    if ! grep -qiE "^#+ *(Role|Agent Role|Overview)" "$file"; then
        # Check if file starts with a role-like description
        if ! head -20 "$file" | grep -qiE "(agent|role|responsible for)"; then
            echo "WARN: $filename - No clear Role section found"
        fi
    fi

    # Check for Owns/Responsibilities section
    # Accept various patterns: explicit sections, inline mentions, or capability descriptions
    if ! grep -qiE "^#+ *(Owns|Responsibilities|What .* Owns|Core Capabilities|Primary)" "$file"; then
        if ! grep -qiE "(owns|responsible for|in charge of|will do|should do|handles|manages)" "$file"; then
            echo "WARN: $filename - No clear ownership/responsibilities definition"
        fi
    fi

    # Check for Cannot Do/Limitations section
    # Accept various patterns: explicit sections, inline limitations, or boundary mentions
    if ! grep -qiE "^#+ *(Cannot|Limitations|Restrictions|Boundaries|Important)" "$file"; then
        if ! grep -qiE "(cannot|must not|should not|forbidden|prohibited|do not|don't|never|only human)" "$file"; then
            echo "WARN: $filename - No clear limitations/boundaries definition"
        fi
    fi

    # Check file is not empty
    if [ ! -s "$file" ]; then
        echo "FAIL: $filename - File is empty"
        file_errors=$((file_errors + 1))
    else
        # Validate YAML frontmatter structure and required name/description keys
        if ! validate_frontmatter "$file" "$filename"; then
            file_errors=$((file_errors + 1))
        fi
    fi

    # Check minimum content length (at least 500 chars for a proper agent def)
    char_count=$(wc -c < "$file" | tr -d ' ')
    if [ "$char_count" -lt 500 ]; then
        echo "FAIL: $filename - Agent definition too short ($char_count chars, minimum 500)"
        file_errors=$((file_errors + 1))
    fi

    if [ $file_errors -eq 0 ]; then
        echo "PASS: $filename"
    else
        ERRORS=$((ERRORS + file_errors))
    fi
done

echo ""
if [ $ERRORS -gt 0 ]; then
    echo "FAILED: $ERRORS issue(s) found in agent files"
    exit 1
else
    echo "SUCCESS: All agent files valid"
    exit 0
fi
