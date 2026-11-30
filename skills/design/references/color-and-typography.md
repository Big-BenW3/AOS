# Colour and Typography

Colour and type are the two systems a user reads before they read a word. Both are token systems, not sets of preferences: a palette and a type scale exist so that no component has to re-decide a colour or a font size, and so that dark mode and a brand change are one edit rather than an audit.

Cross-reference: `design-systems.md` §2 for the token layer that holds these values, and `frontend/references/accessibility.md` §9 for the keyboard and contrast mechanics.

## 1. The governing rule

> **Every colour and every type value is a semantic token. Literal values in components are defects.**

Not because `#3B82F6` is ugly — because `#3B82F6`, `#3b83f6`, `rgb(59 130 246)`, and `--blue-400` are four representations of one decision, and a brand change has to find all four.

## 2. Colour

### 2.1 Semantic over literal

Name the **job**, not the appearance.

```css
/* Bad: literal names. A dark theme becomes a component audit, because
   --color-white is not a surface, it is a white. */
:root {
  --color-white: #ffffff;
  --color-gray-100: #f3f4f6;
  --color-gray-900: #111827;
  --color-blue-500: #3b82f6;
  --color-red-500: #ef4444;
}

/* Good: semantic names. A dark theme is a token change. */
:root {
  --color-surface-base: #ffffff;
  --color-surface-raised: #f9fafb;
  --color-surface-sunken: #f3f4f6;
  --color-text-primary: #111827;
  --color-text-secondary: #4b5563;
  --color-text-muted: #6b7280;
  --color-border-subtle: #e5e7eb;
  --color-border-strong: #d1d5db;
  --color-action-primary: #2563eb;
  --color-action-primary-hover: #1d4ed8;
  --color-danger: #dc2626;
  --color-success: #059669;
  --color-warning: #d97706;
}
```

The semantic name carries intent, so a future change knows what it is changing. `--color-white` could be a surface, a text colour, a border, or an accident.

### 2.2 Palette structure

A palette has five groups. Adding a sixth is a decision to justify.

| Group | What it names | Count |
|---|---|---|
| **Surface** | `surface-base`, `surface-raised`, `surface-sunken`, `surface-inverse` | 3–4 |
| **Text** | `text-primary`, `text-secondary`, `text-muted`, `text-inverse` | 3–4 |
| **Border** | `border-subtle`, `border-strong` | 2 |
| **Semantic state** | `danger`, `success`, `warning`, `info` — each with a surface and a text variant | 4 states × 2 tones |
| **Brand** | `action-primary`, plus its hover and disabled states | 1–2 |

**The palette is the smallest set that distinguishes every state, not a ramp of every colour.** A 200-step OKLCH ramp permits any value and enforces nothing; a palette of 18 decisions with gaps between them makes the absent values a compile error.

```css
/* Bad: a 200-step ramp. Every component picks a different step, and they are
   all "close", which is the definition of drift. */
--color-blue-50 … --color-blue-500 … --color-blue-950;

/* Good: a ramp with gaps, so only the named steps are legal */
--color-blue-300: #93c5fd;   /* text on dark */
--color-blue-500: #3b82f6;   /* accent */
--color-blue-700: #1d4ed8;   /* action on light */
--color-blue-900: #1e3a8a;   /* text on light */
```

### 2.3 Contrast is a requirement, not a preference

WCAG 2.2 minimums, verified at every combination that actually exists:

| Content | Ratio |
|---|---|
| Body text, most UI text | **4.5:1** against its background |
| Large text (≥ 24 px, or ≥ 18.66 px bold) | **3:1** |
| UI components and graphical objects — icons, focus rings, input borders, chart marks | **3:1** |
| Disabled controls | Exempt — but if a disabled control is the only path, the design is wrong (`interaction-design.md` §3) |
| Focus indicator | **3:1** against both the component and the page |

Verify against the real backgrounds, not the base surface. `--color-text-muted` on `--color-surface-base` may pass while the same pair on `--color-surface-raised` fails — it is a 30 % difference that will not show up in a screenshot of the default theme.

```css
/* Bad: both of these fail 4.5:1 on --color-surface-base (#ffffff) */
--color-text-muted: #9ca3af;      /* 2.5:1 — body copy, not muted text */
--color-border-subtle: #f3f4f6;    /* 1.2:1 — a border that is invisible */

/* Good: they pass, and they are still quieter than the primary pair */
--color-text-muted: #6b7280;       /* 4.6:1 */
--color-text-secondary: #4b5563;   /* 7.5:1 */
--color-border-subtle: #d1d5db;    /* 1.9:1 as a border — decorative, fine;
                                      but --color-border-strong is 3:1 for inputs */
```

**Never pass contrast by making text bigger.** "Large text" is a lower bar for a reason, and using it to ship 16 px grey body copy is the failure it was written to prevent.

### 2.4 Colour is never the only channel

Status conveyed by hue alone is invisible to a colour-blind user and to a monochrome printout. Roughly 1 in 12 men has a colour-vision deficiency, and protanopia and deuteranopia collapse red/green — which is exactly the pair status indicators reach for.

```tsx
// Bad: red dot versus green dot. Two states, one channel.
<span className={paid ? "dot dot--green" : "dot dot--red"} />

// Good: hue + geometry + text. Three redundant channels.
<span className={`badge badge--${tone}`}>
  {paid ? <CheckIcon aria-hidden /> : <AlertIcon aria-hidden />}
  {paid ? "Paid" : "Failed"}
</span>
```

Pairs of hue must also be distinguishable as **shape, text, or position**, not merely as adjacent steps on the ramp. A success and a warning that differ only by `--color-success` versus `--color-warning` at the same size and weight are not two states.

### 2.5 Dark mode is a token set, not an inversion

```css
/* Bad: inversion. Text becomes #000 on #fff's inverse, which fails contrast
   immediately, and every brand colour shifts under the user. */
@media (prefers-color-scheme: dark) {
  :root { filter: invert(1); }
}

/* Good: a second token set, with the same semantic names. */
@media (prefers-color-scheme: dark) {
  :root {
    --color-surface-base: #0b1220;
    --color-surface-raised: #151d2e;
    --color-surface-sunken: #070c16;
    --color-text-primary: #f8fafc;
    --color-text-secondary: #cbd5e1;
    --color-text-muted: #94a3b8;
    --color-border-subtle: #1e293b;
    --color-border-strong: #334155;
    --color-action-primary: #60a5fa;   /* lighter: saturated dark hues fail on dark surfaces */
    --color-danger: #f87171;
    --color-success: #34d399;
    --color-warning: #fbbf24;
  }
}
```

Rules for the second set:

- **Brand and semantic colours are re-picked, not reused.** A hue that passes 4.5:1 on white usually fails on `#0b1220`; shift it lighter.
- **Elevation inverts.** On light surfaces, `raised` is lighter than `base`. On dark surfaces, `raised` is *lighter than base* but `sunken` is darker — depth is relative, not absolute.
- **Shadows weaken on dark surfaces.** A heavy `box-shadow` on a dark theme reads as a smear; prefer a border and a small shadow.
- **The user's choice wins over the system preference** when both exist, and it persists across sessions.
- **Images and illustrations need their own dark treatment** — an illustration with a white background is a light-mode element on a dark surface.

## 3. Typography

### 3.1 The type scale

A scale is a set of steps with a **visible ratio between them**, so that the difference between levels is unambiguous. A near-continuous set of sizes is a drift engine.

```css
:root {
  --text-xs:   0.75rem;    /* 12px — meta, captions, table cells */
  --text-sm:   0.875rem;   /* 14px — secondary body, UI labels */
  --text-base: 1rem;       /* 16px — body copy, form inputs */
  --text-lg:   1.125rem;   /* 18px — lead paragraphs, card titles */
  --text-xl:   1.5rem;     /* 24px — section headings */
  --text-2xl:  2rem;       /* 32px — page titles */
  --text-3xl:  2.75rem;    /* 44px — hero */
  --text-4xl:  3.5rem;      /* 56px — display, one per page at most */
}
```

The steps are approximately a 1.25–1.33 ratio at small sizes, widening to ~1.5 at display sizes, which is where the differences need to be legible at a glance. Six to eight steps cover almost every product; a scale with twelve steps is a scale without gaps.

**16 px is the floor for body text and inputs.** Below it, mobile users pinch to zoom, and `font-size < 16px` on an input causes iOS Safari to zoom the viewport on focus — a responsive defect created by a type decision.

### 3.2 Measure and leading

**Measure** — characters per line — is the single most commonly violated typographic rule.

| Content | Measure | Leading |
|---|---|---|
| Body copy | 45–75 characters (66 ideal) | 1.5–1.75 |
| UI labels, table cells | Unconstrained, short | 1.2–1.4 |
| Headings | Short — one or two lines | 1.1–1.25 |
| Long-form reading | 60–75 characters | 1.6–1.8 |

```css
/* Bad: 180 characters per line. The eye loses its place on every return sweep. */
.prose { max-width: 100%; }

/* Good: the measure is enforced by the container, not by the content */
.prose { max-width: 68ch; line-height: 1.65; }
```

`max-width` in `ch` units is the correct tool: it is measured in characters, which is what the rule is about. Leading tightens as size increases — a heading at 32 px needs 1.15, not 1.6, and body copy at 16 px cannot be read at 1.2.

### 3.3 Tracking and weight discipline

| Size | Tracking | Weight |
|---|---|---|
| Display ≥ 32 px | Tighten (`letter-spacing: -0.02em`) | 600–700 |
| Headings 18–32 px | Slight tighten or none | 500–600 |
| Body ≤ 18 px | None | 400–500 |
| Small caps / labels ≥ 12 px uppercase | **Widen** (`letter-spacing: 0.08em`) | 500–600 |

Uppercase text must be widened or it becomes a block. Body copy must not be tracked loose or the return sweeps fail.

**Weight discipline: use two or three weights, maximum.** A family at 400, 500, and 700 covers the hierarchy defined in `visual-hierarchy.md` §2. Six weights means six weights were downloaded, and the differences between 400/500/600 are imperceptible at body size, so the hierarchy was spent on a channel that carries nothing.

```css
/* Bad: two adjacent weights used as two emphasis levels. The user cannot see the difference. */
.a { font-weight: 400; }
.b { font-weight: 500; }   /* visually ~identical at 14px on most screens */

/* Good: 400 versus 700 — a real difference; 500 reserved for UI chrome only */
.a { font-weight: 400; }
.b { font-weight: 700; }
```

### 3.4 Variable fonts and the number of families

**Two families maximum.** One for text, one optional for display. Each additional family is a render-blocking decision, a second `font-display` behaviour, and a second fallback to metric-match (`performance.md` §6).

```css
@font-face {
  font-family: "Brand Sans";
  src: url("/fonts/brand-sans.woff2") format("woff2-variations");
  font-weight: 300 700;            /* one file covers the whole range */
  font-display: swap;
  font-style: normal;
}
```

A variable font replaces four static files with one, but does not license six weights — it makes them *available*, which is the opposite of discipline.

### 3.5 Fluid type

Scale type between breakpoints with `clamp()`, so the display size shrinks without a breakpoint jump.

```css
:root {
  /* min 2rem at 360px, scales with the viewport to 3.5rem at 1440px */
  --text-3xl: clamp(2rem, 1.2rem + 3.2vw, 3.5rem);
}

.hero__title {
  font-size: var(--text-3xl);
  /* The measure scales with the type, so the line length stays in range */
  max-width: 28ch;
}
```

Rules for `clamp()`:

- **The floor is the legible size at the smallest viewport** — a 11 px hero title on a phone is a defect.
- **Never fluid-scale body copy.** Body type stays at 16 px; fluidity is for display sizes, where the change is readable as a scale change.
- **Pair it with a fluid measure** (`ch`-based), or the line length breaks at the extremes.
- **One fluid scale per product**, not one per component (`motion-design.md` §2 is the same pattern for durations).

### 3.6 System versus web fonts

| | System stack | Web font |
|---|---|---|
| **Cost** | Zero, no request, no shift | One request, a swap, a subset download |
| **Identity** | Platform-generic | Brand-specific |
| **Consistency** | Varies by OS | Identical everywhere |
| **Metrics** | Varies per platform — a `fallback` metric mismatch is guaranteed | Controllable |
| **Use for** | Dense application UI, admin tools, anything where the platform's own font is the convention | Marketing surfaces, brand-forward products, display type |

```css
/* System stack: the platform's own UI font, which is the correct choice for dense app UI */
--font-sans: system-ui, -apple-system, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif;
--font-mono: ui-monospace, SFMono-Regular, "SF Mono", Menlo, Consolas, monospace;
```

Use `next/font` when a web font is justified — it self-hosts, subsets at build time, and removes the external origin (`nextjs.md` §7.2). Use `font-display: swap` for UI text and `optional` for decorative display type where a swap would shift the hero.

## 4. Review checklist

- [ ] Every colour and type value in the diff comes from a semantic token.
- [ ] No literal hex, `rgb()`, `font-size`, or `letter-spacing` in a component.
- [ ] The palette has the five groups, and every semantic state has both a surface and a text variant.
- [ ] Contrast verified at 4.5:1 / 3:1 across every real surface combination, in both themes.
- [ ] No status is conveyed by hue alone.
- [ ] Dark mode is a second token set, with colours re-picked for the dark surfaces — not an inversion.
- [ ] Body text and inputs are ≥ 16 px.
- [ ] The measure is 45–75 characters, enforced with `ch`-based `max-width`.
- [ ] Leading matches the size band; display sizes are tightened.
- [ ] Two or three weights maximum; two families maximum.
- [ ] `clamp()` is used only for display type, with a floor that is legible at the smallest viewport.
- [ ] The font is `woff2`, subset, with `font-display: swap` (or `next/font`).

## 5. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/CODE-QUALITY.md` | §2 structure, §3 type safety — the token object and its `satisfies` check (`typescript.md` §6) |
| `skills/design/references/design-systems.md` | §2 the token layer this document fills; §2.2 the granularity rule |
| `skills/design/references/visual-hierarchy.md` | Where these tokens are spent — emphasis order and focal points |
| `skills/frontend/references/accessibility.md` | §9 contrast, non-colour signalling, §10 alt text |
| `skills/frontend/references/performance.md` | §5 images, §6 fonts — the cost of these decisions |
| `skills/frontend/references/nextjs.md` | §7.2 `next/font`, §6 metadata |
| `skills/design/references/responsive-design.md` | Responsive typography and where fluid type belongs |

## 6. Failure modes

- `#3B82F6` in three spellings across four files, and a brand change that finds three of them.
- `--color-white` used as a surface token, so the dark theme requires an audit of every component.
- Muted body text at 2.5:1 because it "looks muted."
- A contrast check run on the base surface only, missing the raised-surface failures.
- Status as a red dot and a green dot, with no second channel.
- Dark mode implemented as `filter: invert(1)`.
- Body copy at 13 px, or an input at 14 px that zooms the viewport on iOS focus.
- A `.prose` at 100 % width on a 1600 px screen — 180 characters per line.
- `font-weight: 500` used as an emphasis level against `400` at 14 px, spending the hierarchy on an invisible difference.
- Seven weights downloaded because the family offers them.
- `clamp()` on body copy, producing 13 px text on a small phone.
- A fifth font family added for a "moment" on one page.
- A web font with no fallback metrics, guaranteeing a shift on swap.