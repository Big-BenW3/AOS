# Spacing and Layout

Spacing is the most-used design decision in any product and the most frequently improvised. A scale exists so that two components padding a card arrive at the same number, and so that grouping and isolation are expressed by gap size rather than by borders. This document defines the scale, the layout primitives, and the responsive rules that let one composition survive every width.

Cross-reference: `design-systems.md` §2.2 for why the scale has gaps and what makes a token legitimate; `visual-hierarchy.md` §3 for grouping and §6 for density.

## 1. The governing rule

> **Spacing comes from the scale. A spacing value that is not on the scale is a decision that has not been made.**

A scale exists because "8 px" is a measurement and "the gap between a card title and its body" is a decision. Naming the decision is what makes it consistent, reviewable, and changeable in one place.

## 2. The scale, and why it has gaps

```css
:root {
  --space-0:  0;
  --space-1:  4px;    /* icon → label, inline control padding */
  --space-2:  8px;    /* within a group: label → input, chip → chip */
  --space-3:  12px;   /* small group separation, form row gap */
  --space-4:  16px;   /* standard component padding, card body gap */
  --space-5:  24px;   /* between related blocks, section head → content */
  --space-6:  32px;   /* between unrelated groups, panel padding */
  --space-7:  48px;   /* between major sections, page top padding */
  --space-8:  64px;   /* hero padding, section rhythm */
  --space-9:  96px;   /* marketing section separation */
  --space-10: 128px;  /* hero to next section */
}
```

Ten steps, with **visible gaps between them**. That is the property that matters: the difference between step n and step n+1 must be perceptible at a glance, and the ratio must not be so fine that two values look the same.

```css
/* Bad: a near-continuous scale. --space-8 and --space-9 are one decision and a
   rounding error, so any component may pick either and they will drift apart. */
--space-4: 4px;  --space-5: 5px;  --space-6: 6px;  --space-7: 7px;  --space-8: 8px;
--space-9: 9px;  --space-10: 10px; --space-11: 11px; --space-12: 12px;

/* Good: gaps you can see. 4/8/12/16 is a doubling, then a widening ratio. */
--space-1: 4px;  --space-2: 8px;  --space-3: 12px;  --space-4: 16px;
```

The test (`design-systems.md` §2.2): **would a designer looking at the two values side by side consider them the same decision?** If yes, they are one token.

### 2.1 Tokens versus ad-hoc values

| Use | When |
|---|---|
| Token | Any value that appears more than once, or would change in more than one place |
| Token | Any value that is a decision: padding, gap, margin, width, max-width, inset |
| Local literal | A one-off optical adjustment, with a comment saying why it is not on the scale |
| Never | The same value in both a token and a literal form |

```css
/* Bad: the scale exists, and the component ignores it */
.card { padding: 13px; gap: 7px; }

/* Good: the scale, with the exception documented if it truly exists */
.card { padding: var(--space-4); gap: var(--space-2); }
.card__footer { padding-top: 13px; }  /* optical: aligns the footer rule with the border */
```

An off-scale value is not a style problem; it is a value that no reviewer can map to a decision, so no future change will find it.

### 2.2 What the scale must cover

```css
:root {
  /* Spacing */        --space-1 … --space-10
  /* Radius */         --radius-sm: 4px;  --radius-md: 8px;  --radius-lg: 12px;
                      --radius-xl: 16px; --radius-full: 9999px;
  /* Borders */        --border-width: 1px;  --border-width-strong: 2px;
  /* Elevation */      --shadow-sm, --shadow-md, --shadow-lg  (three, ranked, named)
  /* Z-index layers */ --z-base: 0; --z-sticky: 10; --z-drawer: 20;
                      --z-modal: 30; --z-toast: 40; --z-tooltip: 50;
  /* Breakpoints */    --bp-sm … --bp-xl  (§4)
  /* Motion */         --duration-fast, --duration-normal, --duration-slow  (motion-design.md §2)
  /* Container */      --container-sm: 640px; --container-md: 768px; --container-lg: 1024px;
                      --container-xl: 1280px; --container-prose: 68ch;
}
```

Z-index as a **named layer set** rather than integers scattered across files. `z-index: 999` in one component and `9999` in another is a stacking war that will be fought by whoever ships last.

## 3. Grid and flex

Use the layout primitive that matches the relationship being expressed, not the one that was written last.

| Relationship | Primitive |
|---|---|
| Rows or columns with even distribution | **Flexbox** |
| A two-dimensional layout with named tracks | **CSS Grid** |
| Content that wraps into an unknown count of columns | **Flexbox with `flex-wrap`** or grid `auto-fill` |
| A page-level structure with a sidebar | **Grid** (`grid-template-columns: 16rem 1fr`) |
| Aligned columns of varying content | **Grid** — flexbox cannot align a column's baseline |

```css
/* Bad: flexbox used for a structure it cannot express. The third card's height
   does not match its siblings, and the columns are not aligned. */
.row { display: flex; gap: var(--space-4); }
.row > * { flex: 1; }

/* Good: grid. The tracks are declared, the gap is from the scale, and the
   alignment is a property of the grid, not of the content. */
.row {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(min(18rem, 100%), 1fr));
  gap: var(--space-4);
  align-items: start;
}
```

The `minmax(min(18rem, 100%), 1fr)` idiom is the responsive-grid pattern: it collapses to a single column below 18 rem without a media query, because the `min()` clamps the track to the container. Prefer it over four hand-written breakpoints.

## 4. Container queries and breakpoints

### 4.1 Media queries versus container queries

A media query asks **how wide is the viewport**. A container query asks **how wide is my container**. The second is almost always the question the component is asking.

```css
/* Bad: a component that changes at 768px because it assumes it is full-width,
   and then breaks when it is placed in a sidebar. */
@media (min-width: 768px) {
  .card { flex-direction: row; }
}

/* Good: the component responds to the space it is actually given. */
.card-container { container-type: inline-size; }

@container (min-width: 32rem) {
  .card { flex-direction: row; }
}
```

**Use container queries for components** — cards, forms, toolbars, tables that reflow. **Use media queries for page-level structure** — the shell, the navigation pattern, the page grid (`responsive-design.md` §3–§4).

`container-type: inline-size` makes the element a containment context; it cannot then be sized by its own contents, which is fine for a wrapper and wrong for a content-sized element.

### 4.2 Breakpoints as a token set

```css
:root {
  --bp-sm:  30rem;   /* 480px  — large phone */
  --bp-md:  48rem;   /* 768px  — tablet */
  --bp-lg:  64rem;   /* 1024px — small laptop */
  --bp-xl:  80rem;   /* 1280px — desktop */
  --bp-2xl: 96rem;   /* 1536px — wide desktop */
}
```

In `rem`, not `px` — so the breakpoints respect the user's font-size preference. Five or six breakpoints, not one per device.

**Mobile-first, always** (`responsive-design.md` §1): write the base styles for the narrow case and add `@media (min-width: ...)` upward. Desktop-first code inverts every rule and produces a file where the base case is the exception.

```css
/* Bad: desktop-first. The mobile rules are the overrides. */
.grid { display: grid; grid-template-columns: 1fr 1fr 1fr; gap: 16px; }
@media (max-width: 767px) { .grid { grid-template-columns: 1fr; } }

/* Good: mobile-first. The wide case is the enhancement. */
.grid { display: grid; grid-template-columns: 1fr; gap: var(--space-4); }
@media (min-width: var(--bp-md)) {
  .grid { grid-template-columns: repeat(3, 1fr); }
}
```

### 4.3 Layout primitives

```css
/* Page shell: a full-height grid with a scrollable main and a fixed header */
.app-shell {
  display: grid;
  grid-template-rows: auto 1fr auto;
  min-height: 100dvh;          /* dvh, not vh — vh excludes the mobile URL bar */
}

/* Constrained content: one measure, centred, with symmetric gutters */
.container {
  width: 100%;
  max-width: var(--container-lg);
  margin-inline: auto;
  padding-inline: var(--space-4);
}

/* Prose column: the measure enforced, so content cannot set its own */
.prose { max-width: 68ch; }

/* Stack: the vertical rhythm primitive, one gap for the whole region */
.stack { display: grid; gap: var(--space-4); align-content: start; }

/* Sidebar + content, collapsing to a drawer below --bp-lg */
.split {
  display: grid;
  gap: var(--space-6);
}
@media (min-width: var(--bp-lg)) {
  .split { grid-template-columns: 16rem 1fr; align-items: start; }
}
```

`100dvh` is the current correct unit for full-height mobile layouts; `100vh` produces the well-known overflow where the bottom of the page sits under the browser chrome. Verify support for the targeted browsers — `dvh` is broadly supported now, with `vh` as the fallback.

## 5. Density

Density is a per-region decision, and it is made by context (`visual-hierarchy.md` §6). Three rules:

- **Density is consistent within a region.** A table with 8 px rows next to a 32 px card is two densities and no system. Separate regions get a larger gap, not a different within-region rhythm.
- **Density does not change type size.** Reading comfort is a floor; density is achieved with space and grouping.
- **The shell is more spacious than the content.** Navigation and headings get generous space; data rows get tight space. That contrast is what makes the content feel dense on purpose.

## 6. Safe-area, notches, and viewport

```css
/* The content must not sit under a notch or under the home indicator */
.page {
  padding-top: max(var(--space-4), env(safe-area-inset-top));
  padding-bottom: max(var(--space-4), env(safe-area-inset-bottom));
  padding-left: max(var(--space-4), env(safe-area-inset-left));
  padding-right: max(var(--space-4), env(safe-area-inset-right));
}

/* Fixed bottom bars must extend under the safe area, not above it */
.bottom-bar {
  position: fixed;
  inset-inline: 0;
  bottom: 0;
  padding-bottom: calc(var(--space-3) + env(safe-area-inset-bottom));
}
```

`env(safe-area-inset-*)` is zero on desktop and non-zero in a notch or on a device with a home indicator, so the `max()` costs nothing where it does not apply. The viewport meta must include `viewport-fit=cover` for the insets to be reported at all.

Related viewport rules:

- **`100dvh` for full-height layouts; `100svh` where the bar must always be visible.**
- **`min-height` on a scrollable region, `overflow-y: auto`, and `overscroll-behavior: contain`** to stop a nested scroller from dragging the page.
- **Never lock `overflow: hidden` on `<body>` to "prevent scroll"** — it breaks keyboard navigation, screen-reader reading order, and the user's ability to reach content. A modal needs focus trapping, not a scroll lock (`accessibility.md` §4).

## 7. Content width and measure

```css
:root {
  --container-sm: 40rem;    /* 640px  — forms, single-column content */
  --container-md: 48rem;    /* 768px  — detail views */
  --container-lg: 64rem;    /* 1024px — standard app width */
  --container-xl: 80rem;    /* 1280px — wide dashboards */
  --container-prose: 68ch;   /* the reading measure, in characters */
}
```

- **Constrain, do not stretch.** A 400 px input on a 1600 px screen is unreadable; the input is not the problem, the container is.
- **The measure is a content decision.** `68ch` is the prose measure (`color-and-typography.md` §3.2); a data table has no measure and should fill its container.
- **Forms cap at `--container-sm`.** A 600 px wide name field is a layout defect, not a preference.

## 8. Layout shift is a design failure

Layout shift is a design decision, not a runtime accident. Every element that arrives after first paint must have had its space reserved (`performance.md` §3).

| Cause | Design responsibility |
|---|---|
| Image with no dimensions | The component declares `aspect-ratio`; the design supplies the ratio |
| Web font swapping | Metric-matched fallback or `preload` (`color-and-typography.md` §3.6) |
| Content injected above existing content | Reserve the slot in the layout, with exact dimensions |
| A lazy-loaded block above the fold | Do not lazy-load the first screenful |
| An accordion expanding | Expected — the user caused it. Everything else is a defect |
| A skeleton a different height than the content | The skeleton is designed from the real content's dimensions |

**A skeleton that is not the size of the content it replaces is a layout shift wearing a costume.** Build it from the real component's dimensions, or the CLS you removed from the image moves to the skeleton.

## 9. Review checklist

- [ ] Every spacing value in the diff is on the scale.
- [ ] The scale has visible gaps between steps; no two adjacent steps look identical.
- [ ] Z-index comes from the named layer set, not from integers.
- [ ] Grid used for two-dimensional structure; flexbox for one-dimensional distribution.
- [ ] Components respond to container queries; pages respond to media queries.
- [ ] Breakpoints are `rem`-based tokens, five or six of them, mobile-first.
- [ ] Every layout is `min-width` upward — no desktop-first base case.
- [ ] Content width is constrained; prose has a `ch` measure.
- [ ] `dvh` used for full-height layouts, with a `vh` fallback.
- [ ] Safe-area insets applied with `env()` and `viewport-fit=cover`.
- [ ] Every late-arriving element has reserved space, and skeletons match real dimensions.
- [ ] Density is consistent within each region and chosen for its context.

## 10. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/DELIVERY-STANDARDS.md` | §4 visual proof — the layout verified at every profile (`skills/testing/references/playwright.md`) |
| `skills/design/references/design-systems.md` | §2.2 token granularity; the scale's justification |
| `skills/design/references/visual-hierarchy.md` | §3 grouping by proximity; §6 density |
| `skills/design/references/responsive-design.md` | Mobile-first reasoning, breakpoint selection, container queries in use |
| `skills/frontend/references/performance.md` | §3 layout shift, reserving space, `content-visibility` |
| `skills/frontend/references/accessibility.md` | §4 focus, §12 skip links — layout obligations to keyboard users |
| `skills/design/references/motion-design.md` | Layout-change choreography |

## 11. Failure modes

- `padding: 13px` next to `--space-3`, and a scale that 90 % of the components ignore.
- A 200-step scale where any two adjacent values are interchangeable.
- `z-index: 999` in one file and `9999` in another, with a modal behind a toast.
- Flexbox used for a structure it cannot express, so card heights do not align.
- A component with a `@media (min-width: 768px)` rule that breaks in a sidebar.
- A breakpoint added per device, so the file has nine breakpoints and no system.
- Desktop-first code, where the mobile rules are overrides and the base case is wrong on a phone.
- `100vh` for a full-height layout, with the bottom of the page under the browser chrome.
- `overflow: hidden` on `<body>` as a modal scroll lock.
- A content column at 1600 px wide with a 200-character measure.
- A skeleton card 180 px tall over a 240 px real card.
- `@container` on an element that is sized by its own contents, which silently does nothing.