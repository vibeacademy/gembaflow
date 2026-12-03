# feedback-chat-output-format

Two formatting preferences for all direct main-session chat replies to the operator:

1. **Clickable PR and web links:** Always format PR references and web URLs as clickable Markdown links (e.g., `[PR #523](https://github.com/{{org}}/my-repo/pull/523)`), never wrapped in backticks (`\`https://...\``).
2. **No `Result:` endmatter in chat:** Omit the structured `Result:` footer block in direct main-session chat replies to the operator, even when a slash-command skill template ends with one.

**Why:** 2026-11-29 operator feedback: backticking URLs suppresses clickable / side-panel link previews in chat, and the `Result:` endmatter block repeats information already stated conversationally without helping.

**How to apply:**
- Main-session chat replies: use clickable Markdown links for PRs/URLs and end naturally with concise next steps — no `--- / **Result:** ...` footer.
- Subagent-to-orchestrator handoffs (`bead-worker`, `bead-reviewer`, `review-adjudicator`, `pr-reviewer`, `epic-reviewer`, etc.): keep the structured `Result:` block so orchestrator workflows can parse outcomes cleanly.
