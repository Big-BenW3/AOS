# Visual Hierarchy

Hierarchy is the answer to a question the user asks in the first second: **what is this, and what should I do next?** It is built from a small number of contrasts, applied in a deliberate order, spent in a limited budget. This document defines those contrasts, the order to spend them in, and the failure mode that ruins most interfaces — everything emphasised at once.

Cross-reference: `design-systems.md` §2 for the token layer these values come from, and `color-and-typography.md` for the type and colour scales themselves.

## 1. The governing rule

> **Every view has one primary element. If you cannot name it, the view has no hierarchy — it has content.**

Hierarchy is not visual ornament; it is the information architecture made visible. A user scanning a page reads the hierarchy first and the content second. When the hierarchy is absent, they read the page from the top-left corner and do the work themselves — which is the interface's job, delegated at an enormous cost.

## 2. The four contrasts

There are exactly four tools. Each costs the user something, and each has a correct order of application.

| Contrast | How it works | Cost to the user |
|---|---|---|
| **Size** | Larger reads as more important, and is read first | Space, and a risk of shouting |
| **Weight** | Heavier/bolder text gains presence at the same size | Legibility at small sizes; loses effect if overused |
| **Colour** | Distinct hue or saturation against a neutral field | Attention, and accessibility if used as the only channel (`color-and-typography.md` §3) |
| **Space** | Isolation and position — what is surrounded by nothing | Density; whitespace spent on one element is not available to the rest |
| **Position** | Top-left, centre, and the top of a column are read first | None — it is free, and it is the tool most often wasted |

**Spend them in this order: position, then size, then space, then colour.** Position and size are structural and cost nothing. Colour is the last resort because it is the loudest and the most easily overused — it is also the one that carries the accessibility requirement.

```css
/* Bad: colour and weight spent on everything, so nothing leads */
.section-title { font-size: 15px; font-weight: 700; color: #e11d48; }
.card-title   { font-size: 14px; font-weight: 700; color: #e11d48; }
.card-meta    { font-size: 14px; font-weight: 600; color: #be123c; }

/* Good: one primary, ordered by size and space, colour only on the semantic states */
.section-title { font-size: 20px; font-weight: 600; color: var(--color-text-primary); }
.card-title   { font-size: 15px; font-weight: 500; color: var(--color-text-primary); }
.card-meta    { font-size: 13px; font-weight: 400; color: var(--color-text-muted); }
```

The bad version uses three levels of emphasis for three levels of content, which is the definition of no hierarchy: the amount of emphasis is uniform, so the *relative* difference is what the user must calculate.

## 3. Grouping and proximity

Things that are close together are read as belonging together. This is the Gestalt law of proximity, and it is the cheapest structural tool available.

**The rule: distance encodes relationship.** Two elements 8 px apart are one thing; 8 px and 48 px are two groups. Use the spacing scale, and let the *size of the gap* carry the grouping, not the borders, the rules, and the background colours.

```css
/* Bad: three different grouping mechanisms fighting each other */
.card        { border: 1px solid #e5e7eb; border-radius: 8px;
               background: #fafafa; box-shadow: 0 1px 2px rgb(0 0 0 / 0.06); }
.card__title { border-bottom: 1px solid #e5e7eb; padding-bottom: 8px; margin-bottom: 12px; }

/* Good: the gap does the grouping; the border only where it must */
.card    { display: grid; gap: var(--space-2); }
.card__head { display: grid; gap: var(--space-1); }
.card__body { padding-top: var(--space-2); }   /* larger gap = a new group */
```

Prefer grouping by **consistent gap size** over decoration: a card whose title, meta, and body are separated by 4/4/16 px has two groups and no lines. Adding borders and backgrounds to a layout that already groups correctly adds visual noise without adding information.

## 4. Reading order

Users do not read screens linearly. They scan, and the path is predictable enough to design for.

| Pattern | Where it applies |
|---|---|
| **F-pattern** | Dense text: top line, then left edge, decreasing down |
| **Z-pattern** | Sparse pages and landing views: top-left → top-right → diagonal → bottom-right |
| **Layer-cake** | Result lists and feeds: read the headings, descend only where relevant |
| **Commitment** | Forms and checkout: a single column, one decision at a time |

Design *for* the pattern rather than fighting it:

- **Put the entry point where the pattern starts** — top-left for the label and the primary action.
- **Keep the primary path one column.** A two-column form is a reading order the user must construct.
- **Scan text is short.** If the heading does not work alone, the heading is not a heading.
- **Numbered and labelled steps beat implied order** for any sequence (`interaction-design.md` §5).

## 5. Action priority: primary, secondary, tertiary

A view may have many actions. It promotes exactly one.

| Level | Count per view | Treatment |
|---|---|---|
| **Primary** | **One** | Filled, brand or action colour, the strongest size, placed on the primary path |
| **Secondary** | A few | Outlined or neutral-filled, same or smaller size, adjacent to primary |
| **Tertiary** | Many | Text-only, muted, grouped in an overflow menu or a footer row |

```tsx
// Bad: two filled buttons of equal weight, so the user must choose by reading both
<div>
  <Button variant="primary">Save draft</Button>
  <Button variant="primary">Publish</Button>
</div>

// Good: one primary, the alternative is subordinate and does not compete
<div>
  <Button variant="ghost">Save draft</Button>
  <Button variant="primary">Publish</Button>
</div>
```

When two actions are genuinely equal — a true either/or, such as "Confirm" and "Cancel" — they may share weight, but never the same treatment as a *primary* action. A destructive action is a primary action with a destructive colour, not a louder version of a neutral one.

**The overflow menu is the correct home for everything that is not primary or secondary.** A toolbar of nine buttons is nine un-prioritised decisions. Reveal advanced functionality when the user needs it (`interaction-design.md` §5).

## 6. Density and whitespace

Density is a legitimate design choice; it is a choice, not an accident.

| Context | Density |
|---|---|
| Data tables, admin tools, monitoring dashboards | High — more rows, tighter rows, information first |
| Marketing pages, onboarding, consumer flows | Low — more space, fewer elements, one idea per screen |
| Mixed document/application views | Medium — generous around headings, tight within data |

Rules that hold at every density:

- **Whitespace is structure, not absence.** It groups, separates, and creates the focal point. Removing it does not add information; it removes the ability to parse it.
- **Spacing between groups is larger than spacing within groups** — the scale's gap should be visible (`spacing-and-layout.md` §1).
- **Density is consistent within a region.** A table with 8 px rows next to a 32 px card is two densities and no system.
- **Do not solve density with smaller type.** Reading comfort is the floor; density is achieved with space and grouping, not by shrinking the user's text below the legible size.

```css
/* Bad: uniform spacing — nothing groups */
.list > * + * { margin-top: 8px; }

/* Good: within-group compact, between-group generous */
.list      { display: grid; gap: var(--space-3); }   /* between groups */
.list__group { display: grid; gap: var(--space-1); } /* within a group */
```

## 7. Focal points

> **One focal point per view. A second is a second question, and two questions do not read as one hierarchy.**

A focal point is created by making one element strongest on **several** contrasts at once — size *and* space *and* position. Emphasising on one contrast alone produces a strong element, not a focal point; the eye lands and moves on.

How to build one:

```css
.hero {
  display: grid;
  gap: var(--space-6);        /* the isolation — the strongest tool available */
  justify-items: start;
  max-width: 42rem;           /* the measure */
}
.hero__title {
  font-size: var(--text-4xl); /* the largest type on the page */
  font-weight: 600;
  line-height: 1.1;
}
```

Position (first in the DOM and the reading order), size (the largest type), and space (nothing within 48 px of it) together produce the focal point. Colour is not required, and adding it late is the usual sign that the structural work was skipped.

**Zero or many focal points are both failures.** Zero means nothing leads, so the user's eye wanders a busy surface. Many means every element is shouting, which is precisely equivalent to silence.

## 8. How hierarchy fails

### Everything emphasised

```css
/* The failure, in full. Every element is bold, red, boxed, and capitalised. */
.page-title  { font-size: 28px; font-weight: 800; color: #dc2626; }
.section     { font-size: 22px; font-weight: 700; color: #dc2626; text-transform: uppercase; }
.card-title  { font-size: 18px; font-weight: 700; color: #b91c1c; background: #fee2e2; }
.note        { font-size: 14px; font-weight: 600; color: #dc2626; border-left: 4px solid #dc2626; }
```

When everything is emphasised, emphasis carries no information — the contrast the user needs is *between* levels, and four emphasised elements have removed the space between them. The page reads as equally urgent throughout, which is the same as having no urgency, and the user's only available strategy is to read everything.

### Nothing emphasised

The mirror failure: a wall of 14 px medium-grey text. Nothing is wrong, nothing is findable, and the user's eye has no landing. It is the most common failure in generated layouts, because removing emphasis is the safe-looking edit.

### The mid-list failure

Emphasis applied to a level that should have inherited it. A card title bolder than its section heading; a meta line larger than the label it describes. The order of importance is inverted, so the hierarchy actively misleads — worse than none, because the user trusts it and goes to the wrong place.

### The nested-emphasis failure

Bold inside a heading, inside a box, inside a coloured band. Each layer adds emphasis without removing any, and the result is a nested set of equal-weights that cancel out.

## 9. Alignment and the grid

Alignment is the invisible structure that makes a layout legible.

- **Every element shares at least one edge with another.** A layout where each element is independently centred is a layout with no structure.
- **One alignment axis for text.** Left-align body copy. Centre or right-align only single lines that are genuinely centred (a price in a narrow cell, a table's numeric column — right or decimal-aligned).
- **Align to a grid, not to the eye.** The `visual-hierarchy` "nudge it 3 px" is a defect in the grid, not a fix.
- **Consistent edge** — the left edges of a form's labels, inputs, and buttons form one line. A ragged form reads as a broken form.

```css
/* Bad: independent centring; no shared edge, no structure */
.stat      { text-align: center; }
.stat + .stat { margin-left: 12px; }

/* Good: a grid column shared by every stat, one alignment, one rhythm */
.stats     { display: grid; grid-template-columns: repeat(3, 1fr); gap: var(--space-4); }
.stat      { text-align: left; }
```

A 12-column grid on desktop and a 4-column grid on mobile are the standard starting points; `spacing-and-layout.md` §3–§5 covers the grid, breakpoints, and the layout primitives.

## 10. Choosing the single most important element

The choice is made by the task, not by the design.

1. **What did the user come to do?** The action that completes it is the primary action, and the element serving it is the primary element.
2. **Where are they in the flow?** First visit, empty state, and mid-task are different views with different primaries — the empty state's primary is the invitation, not the data.
3. **What is the risk of getting it wrong?** If the consequence is destructive, the primary element must communicate the consequence before it is taken (`interaction-design.md` §3).
4. **What is the most useful next step when the user has no goal?** On an unlabelled view (a dashboard with no pending items), the primary element is the next action, not the historical data.

If two elements both survive these questions, one of two things is true: the view is doing two jobs and should be two views, or the primary/secondary distinction has not been decided. Decide it — an undecided hierarchy is a decided one, made by the DOM order.

## 11. Review checklist

- [ ] The single primary element of the view is named, and it can be identified by a first-time user.
- [ ] Emphasis is spent in the order: position, size, space, colour.
- [ ] Grouping is expressed by gap size before it is expressed by borders and backgrounds.
- [ ] One primary action; secondary count is small; everything else is tertiary and in an overflow.
- [ ] Consistent density within each region, chosen deliberately for the context.
- [ ] One focal point, built on more than one contrast.
- [ ] Reading order matches a pattern the user can follow — one column on the primary path.
- [ ] Every element shares an edge with another; text shares one alignment axis.
- [ ] No level of emphasis is inverted (a card title bolder than its section heading).
- [ ] Emphasis is not nested additively.

## 12. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/CORE.md` | §1.3 — the user's outcome, not the screen's existence |
| `skills/design/references/interaction-design.md` | The task that selects the primary element; §5 reducing cognitive load |
| `skills/design/references/color-and-typography.md` | The type scale and the colour contrast requirement this hierarchy spends |
| `skills/design/references/spacing-and-layout.md` | The spacing scale that expresses grouping and isolation |
| `skills/design/references/design-systems.md` | The tokens that hold the type and space values |
| `skills/design/references/anti-patterns.md` | §2 everything emphasised — this failure, documented |
| `skills/frontend/references/component-architecture.md` | The component-level parallel: no prop to distinguish callers |

## 13. Failure modes

- Four levels of emphasis that are all bold, all coloured, and all boxed — the contrast between them removed.
- A wall of undifferentiated 14 px grey text, where the primary element cannot be found.
- A card title heavier than the section heading it sits under.
- Two filled primary buttons competing, with the user expected to resolve it by reading both.
- Every element independently centred, producing a layout with no shared edge and no structure.
- Grouping done with borders and backgrounds on a layout that already groups correctly by gap.
- A focal point built on colour alone, which reads as a strong element and not as a lead.
- Density solved by shrinking the type below the legible size.
- A focal point count above one, so the user is asked several questions at once.
- The primary element chosen by what was easiest to make prominent, rather than by the task.