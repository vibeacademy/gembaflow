# Mockup Templates (framework-internal)

Skeleton HTML templates and the named-style registry consumed by the
`/mockup` slash command. This directory is classified as `framework`
in `docs/DISTRIBUTION.md` — it is overwritten by `/upgrade`. Operator
output lives in `docs/mockups/` (user-content, never touched by sync).

## Directory layout

```
.agents/plugins/gembaflow-flow/skills/mockup/references/templates/
├── README.md            — this file
├── styles.json          — registry of 5 named styles
├── dashboard/skeleton.html
├── wizard/skeleton.html
├── editor/skeleton.html
├── marketplace/skeleton.html
└── landing/skeleton.html
```

## Skeleton format

Each `skeleton.html` is a **complete, browser-openable HTML file**:

- Single self-contained file. The only external dependency is
  `<script src="https://cdn.tailwindcss.com"></script>`. No other
  scripts, stylesheets, fonts, or images — ever.
- Desktop-oriented at a 1440px viewport (`<meta name="viewport"
  content="width=1440">` + `min-width: 1440px` on `body`).
- Semantic HTML: `<header>`, `<nav>`, `<main>`, `<aside>`,
  `<section>`, `<footer>`, `<article>`, `<form>` — not div soup.
- **Layout** via Tailwind utility classes; **all colors, fonts, and
  radii** via CSS variables (`var(--primary)`, `bg-[var(--surface)]`,
  `rounded-[var(--radius)]`, ...). This split is what makes styles
  swap cleanly: substituting one variables block restyles the whole
  file without touching markup.
- Each skeleton visibly renders at least one **empty state**, one
  **loading state** (`.shimmer` blocks with `aria-busy="true"`), and
  one **error state** (banner or inline field validation using
  `var(--error)`).
- Placeholder copy is product-neutral but plausible ("Sample record
  alpha", "Metric one"), so the raw skeleton renders coherently
  before any fill pass.

## Marker contract

Markers are HTML comments. They are instructions to the LLM at
`/mockup` command time — there is no string-templating runtime.

### Metadata comments (top of file, above `<html>`)

| Marker | Meaning |
|--------|---------|
| `<!-- mockup:archetype <name> -->` | Pre-set per skeleton (dashboard, wizard, editor, marketplace, landing). Left as-is. |
| `<!-- mockup:primary-color __FILL__ -->` | LLM replaces `__FILL__` with the resolved primary hex (style default or `--color` override). |
| `<!-- mockup:a11y-target __FILL__ -->` | LLM replaces `__FILL__` with the chosen target: `none`, `best-effort`, `WCAG-AA`, `WCAG-AAA`. |

These mirror `docs/mockups/mockup.meta.yaml` on purpose — the YAML is
the contract, the HTML comments are the fallback for downstream
scrapers (`/bootstrap-architecture`, `/bootstrap-agents`).

### Style substitution marker

Inside the `<style>` block in `<head>`, on its own line:

```css
/* <!-- mockup:style-vars --> */
```

The `/mockup` command replaces this line with a `:root { ... }` block
containing the chosen style's `css_vars` from `styles.json` (and
appends the style's `body_class` to `<body>`). The defaults declared
**above** the marker stay in place, so an unfilled skeleton still
renders; the substituted block wins by cascade order. Semantic vars
(`--success`, `--warning`, `--error`) are declared **below** the
marker and are not part of the style registry.

### Fill markers

`<!-- mockup:fill <key> -->` sits **inside** the element it fills,
directly before neutral placeholder content. The LLM replaces the
placeholder content (and may repeat/trim sibling elements, e.g. table
rows or feature cards) while keeping the surrounding structure,
classes, and CSS-variable references intact.

Common to every archetype:

| Key | Fills |
|-----|-------|
| `product-name` | Product/brand name in header or sidebar |
| `primary-cta-label` | Label of the primary call-to-action button |
| `empty-state-copy` | Body copy of the empty-state panel |

Per archetype:

| Archetype | Keys |
|-----------|------|
| dashboard | `nav-items`, `stats-row`, `table-columns`, `table-rows`, `modal-title` |
| wizard | `wizard-title`, `step-labels`, `form-fields`, `help-copy` |
| editor | `toolbar-actions`, `tree-items`, `canvas-placeholder`, `properties-fields` |
| marketplace | `category-tabs`, `filter-groups`, `card-items`, `detail-flyout-content` |
| landing | `hero-headline`, `hero-subcopy`, `features`, `pricing-tiers`, `footer-links` |

## The fill contract (what the LLM must and must not do)

When `/mockup` fills a skeleton, the LLM:

1. **Replaces** the placeholder content adjacent to each
   `mockup:fill` marker with product-specific content derived from
   `docs/PRODUCT-REQUIREMENTS.md` (e.g. dashboard `stats-row` = 3-5
   metrics from the PRD's success-metrics section).
2. **Keeps** the semantic structure, Tailwind layout classes, and all
   `var(--*)` color/font/radius references. Structural edits are
   limited to repeating or trimming sibling items within a marked
   region (rows, cards, steps, tiers).
3. **Substitutes** the `mockup:style-vars` line with the chosen
   style's variables and applies `body_class`.
4. **Resolves** the `__FILL__` metadata placeholders.
5. **Never adds external dependencies.** No extra `<script>`, no
   `<link>`, no webfont imports, no image URLs. Tailwind CDN remains
   the only network fetch.
6. **Never breaks browser-openability.** The output (like the input)
   must open in a browser with zero console errors at every point in
   its life. This is the invariant Tier 2 CI checks assert.
7. Emits `docs/mockups/mockup.meta.yaml` in the same pass, so HTML
   and sidecar YAML never drift.

Fill markers may be left in place (before the filled content) or
removed after filling — downstream consumers rely on the metadata
comments and the sidecar YAML, not on fill markers.

## styles.json schema

```json
{
  "<style-name>": {
    "description": "One-sentence aesthetic summary and what it suits.",
    "css_vars": {
      "--primary": "#hex",
      "--bg": "#hex",
      "--surface": "#hex",
      "--text": "#hex",
      "--text-muted": "#hex",
      "--border": "#hex",
      "--radius": "<px>",
      "--font-heading": "<font stack>",
      "--font-body": "<font stack>"
    },
    "body_class": "space-separated Tailwind classes appended to <body>"
  }
}
```

Shipped styles: `linear` (minimal/cool), `notion` (warm/light,
serif headings), `stripe` (professional navy/blurple), `vercel`
(dark-mode-default), `consumer-warm` (friendly, large radii). All
nine `css_vars` keys are required for every style; font stacks must
degrade to system fonts since no webfonts are loaded. A `--color`
flag on `/mockup` overrides only `--primary` after style resolution.

## Adding an archetype

1. Create `.agents/plugins/gembaflow-flow/skills/mockup/references/templates/<name>/skeleton.html` following
   the skeleton format above (copy an existing one as a starting
   point; keep the same `<style>` block including the
   `mockup:style-vars` marker and semantic vars).
2. Set `<!-- mockup:archetype <name> -->` in the metadata block.
3. Include the three common fill keys plus 3-6 archetype-specific
   ones; document them in the per-archetype table above.
4. Include visible empty, loading, and error states.
5. Add the archetype to the option list and per-fill guidance in
   `.agents/plugins/gembaflow-flow/skills/mockup/SKILL.md`, and to the `archetype` enum in
   `docs/mockups/SCHEMA.md`.
6. Verify: opens in a browser with no console errors; only external
   fetch is the Tailwind CDN; all colors/fonts/radii go through
   CSS variables.

## Adding a style

1. Add a new top-level key to `styles.json` with all nine `css_vars`
   and a `body_class` (may be just `"antialiased"`).
2. Sanity-check contrast: `--text` on `--bg` and on `--surface`, and
   white text on `--primary`, should be readable in every skeleton.
3. Add the style to the option list in `.agents/plugins/gembaflow-flow/skills/mockup/SKILL.md`
   and to the `style` enum in `docs/mockups/SCHEMA.md`.
4. Validate the JSON (`python3 -m json.tool styles.json`) and eyeball
   each archetype with the new variables substituted.

## Invariant

**Skeletons stay browser-openable at all times.** Raw (unfilled),
mid-edit, and filled — every state of these files must open directly
in a browser and render a coherent layout with no errors and no
dependency beyond the Tailwind CDN. Any change that requires a build
step, a second network dependency, or JavaScript to render layout is
out of contract.
