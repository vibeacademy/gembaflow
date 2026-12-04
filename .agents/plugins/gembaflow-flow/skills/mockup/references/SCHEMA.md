# `mockup.meta.yaml` Schema (format version 1)

The sidecar YAML is the **machine-readable contract** between `/mockup` and
its consumers (`/bootstrap-architecture`, `/bootstrap-agents`, or any
third-party tool). The HTML comment markers inside `index.html`
(`<!-- mockup:* -->`) mirror a subset of these fields and serve as a
fallback only; **the YAML is authoritative**.

## Consumer rules

1. Read `mockup_format_version` first. Version 1 is documented here.
2. **Forward compatibility:** unknown fields are ignored; missing optional
   fields are treated as null/empty.
3. If `mockup_format_version` is higher than the consumer understands,
   print a warning and proceed reading the fields it does understand.
4. **Version-bump policy:** the version increments only on breaking changes
   (field removed, type changed, allowed values narrowed). Additive fields
   do NOT bump the version.

## Fields

| Field | Type | Required | Allowed values / format | Consumer |
|-------|------|----------|-------------------------|----------|
| `mockup_format_version` | int | yes | `1` | all (dispatch) |
| `last_generated_at` | ISO 8601 timestamp | yes | — | staleness checks |
| `generated_by` | string | yes | e.g. `gembaflow/mockup v1 (downstream port)` | provenance/debugging |
| `archetype` | string | yes | `dashboard` \| `wizard` \| `editor` \| `marketplace` \| `landing` | architect (routing shape) |
| `style` | string | yes | `linear` \| `notion` \| `stripe` \| `vercel` \| `consumer-warm` \| `custom` | architect (design tokens) |
| `primary_color` | string | yes | hex, quoted, e.g. `"#2563eb"` | architect (theme seed) |
| `typography.heading_scale` | string | no | `small` \| `medium` \| `large` | architect (density signal) |
| `typography.body_font` | string | no | `sans` \| `serif` \| `mono` | architect (theme seed) |
| `a11y_target` | string | yes | `none` \| `best-effort` \| `WCAG-AA` \| `WCAG-AAA` | bootstrap-agents → a11y-engineer; pr-reviewer checklist |
| `i18n` | string | yes | `single-locale` \| `multi-locale` \| `rtl` | bootstrap-agents → i18n-engineer |
| `state_needs` | list of string | no | zero+ of `realtime`, `collaborative-editing` | system-architect (real-time ADR) |
| `data_viz` | string | yes | `none` \| `light` \| `heavy` | bootstrap-agents → data-viz-engineer |
| `compliance_ui` | list of string | no | zero+ of `HIPAA`, `SOC2`, `PCI` | bootstrap-agents → compliance-engineer; pr-reviewer DoD |
| `components` | list of string | no | free-form component names (`card`, `table`, `badge`, `modal`, `sidebar-nav`, ...) | architect (component decomposition seed) |
| `navigation.pattern` | string | no | `flat` \| `sidebar` \| `tabs` \| `breadcrumb` | architect (routing shape) |
| `navigation.depth` | int | no | max breadcrumb depth observed | architect |
| `information_density` | string | no | `sparse` \| `medium` \| `dense` | architect (data-fetching choice) |
| `architect_notes` | multiline string | no | free-form flags for the architect | architect |

## Example

```yaml
mockup_format_version: 1
last_generated_at: 2026-07-05T18:30:00Z
generated_by: gembaflow/mockup v1 (downstream port)
archetype: dashboard
style: linear
primary_color: "#2563eb"
typography:
  heading_scale: medium
  body_font: sans
a11y_target: WCAG-AA
i18n: single-locale
state_needs:
  - realtime
data_viz: heavy
compliance_ui: []
components:
  - card
  - table
  - badge
  - modal
  - sidebar-nav
navigation:
  pattern: sidebar
  depth: 2
information_density: dense
architect_notes: |
  The dashboard includes a 12-column data table.
  Consider virtualization in the data-fetching architecture.
```

## Redundancy rule

`index.html` carries HTML comment markers (`<!-- mockup:archetype ... -->`,
`<!-- mockup:primary-color ... -->`, `<!-- mockup:a11y-target ... -->`,
`<!-- mockup:component ... -->`, `<!-- mockup:state-needs ... -->`) mirroring
the YAML. Consumers scrape them only when the YAML is missing or a field is
unset, and should print a one-line warning when falling back.
