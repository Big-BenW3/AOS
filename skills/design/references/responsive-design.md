# Responsive Design

Responsive design is not a desktop layout narrowed. It is the same task, accomplished on a different device, with a different input, a different attention budget, and different conventions. This document establishes mobile-first, breakpoint selection driven by content rather than device lists, the container query, responsive images and type, and the pattern change that navigation must undergo.

Cross-reference: `spacing-and-layout.md` §4 for the breakpoint tokens and layout primitives, `skills/testing/references/playwright.md` §2–§3 for the verification profiles.

## 1. The governing rule

> **Mobile-first. Write the narrow case as the base, and add the wide case as an enhancement.**

Mobile-first is a technical rule with a design consequence. Written narrow-first, the base stylesheet is the constrained one, so the code is smaller for the majority of users and the progressive enhancements are the exceptions rather than the corrections.

```css
/* Bad: desktop-first. The mobile rules are overrides of a base that is wrong on a phone. */
.grid   { grid-template-columns: repeat(3, 1fr); }
.nav    { display: flex; gap: var(--space-4); }
@media (max-width: 768px) {
  .grid { grid-template-columns: 1fr; }
  .nav  { display: none; }
}

/* Good: mobile-first. One column and a disclosure nav are the design;
   the wide case adds the columns and reveals the full nav. */
.grid { display: grid; grid-template-columns: 1fr; gap: var(--space-4); }
@media (min-width: var(--bp-md)) {
  .grid { grid-template-columns: repeat(3, 1fr); }
}
```

Desktop-first has a second cost: the "mobile version" is derived by subtraction, so it inherits desktop assumptions — hover, multi-column navigation, fixed widths — and each is a bug to discover on a phone.

## 2. Fluid versus fixed

| | Fluid | Fixed |
|---|---|---|
| Scales with the viewport | Yes | No |
| Predictable at every width | No — must be verified at the extremes | Yes, at one width |
| Right for | Content regions, grids, cards, page padding | Media aspect ratios, avatars, icon sizes, button heights |

The correct answer is **fluid where the content is fluid, fixed where the component has an intrinsic size**, and fluid with **constraints** at both ends:

```css
.page__content {
  width: 100%;
  max-width: var(--container-lg);      /* the upper constraint */
  min-width: 0;                        /* allows a flex/grid child to shrink below its content */
  padding-inline: var(--space-4);
}
```

`min-width: 0` on a grid or flex child is the fix for the commonest responsive bug: a child that refuses to shrink below its content width, forcing a horizontal scrollbar in its parent. `min-width: auto` is the default and it is almost never what you want inside a track.

## 3. Breakpoint selection is driven by content

> **Add a breakpoint when the content breaks. Never add one because a device exists with that width.**

A device list produces a breakpoint per device — eight breakpoints, six of which exist only to serve one phone model — and it breaks the day a new width ships. Content breakpoints are self-justifying: you can see the layout failing.

The procedure:

1. **Build the layout at the narrowest width you support** (320 px is the floor worth testing).
2. **Widen it slowly and find where the content stops working** — where a line becomes too long, a table needs to reflow, a navigation no longer fits, a card becomes too wide to scan.
3. **Add a breakpoint at that width**, in `rem`, as a token (`spacing-and-layout.md` §4.2).
4. **If two breakpoints are within ~10 % of each other, one of them is wrong.**

```css
:root {
  /* Five content-driven breakpoints, in rem so they respect user font size */
  --bp-sm:  30rem;   /* 480px  — the layout gained room for a second column */
  --bp-md:  48rem;   /* 768px  — the table no longer fits as a single column */
  --bp-lg:  64rem;   /* 1024px — the sidebar no longer needs to collapse */
  --bp-xl:  80rem;   /* 1280px — the measure becomes uncomfortable unconstrained */
}
```

**320 px is the smallest width worth designing for.** Below it, the layout degrades; above it, you are designing for a real device. Also test **200 % zoom** at desktop width, which is the equivalent constraint for a sighted user who needs larger text (`accessibility.md` §13.2).

## 4. Container queries for components

A media query asks how wide the viewport is. A container query asks how wide the component's container is — which is the question the component is actually asking.

```css
.card-shell { container-type: inline-size; }

/* The card is horizontal when it has room, regardless of the viewport.
   The same component works in a full-width page and in a 320px sidebar. */
.card { display: grid; gap: var(--space-3); }

@container (min-width: 32rem) {
  .card { grid-template-columns: 12rem 1fr; align-items: center; }
}
```

Use a container query when the component may appear at more than one width; use a media query when the thing changing is the page structure. The failure mode of container queries is a component that has no container query and assumes full width — it will be placed in a sidebar within a sprint.

## 5. The navigation pattern changes across sizes

This is the requirement most often missed. **A smaller nav is not a responsive nav.** The pattern itself changes.

| Width | Pattern | Why |
|---|---|---|
| **Mobile** | Bottom tab bar (3–5 destinations) or a hamburger | Thumb reach; the bottom bar needs no targeting precision |
| **Tablet** | Collapsed icon rail, or a drawer opened by a visible toggle | Room for icons but not full labels |
| **Desktop** | Persistent sidebar with labels, or a top bar | The destinations can be read without a click |

Three rules:

- **The destinations available at mobile are the destinations available at desktop.** A pattern change is not a content change. If four sections fit in the mobile tab bar, the desktop sidebar shows those four — hiding sections behind a hamburger that were visible in a rail is a different product.
- **A hamburger on desktop is an anti-pattern** (`anti-patterns.md` §3). Hiding the primary navigation behind a click on a screen with room to show it costs a click on every navigation and hides the product's structure from a first-time user.
- **The current location is marked at every size** (`interaction-design.md` §4). The pattern changes; the "where am I" answer does not.

```tsx
// The navigation pattern is a design decision made per width, and both are
// first-class. Neither is a degraded version of the other.
<nav className="nav">
  <ul className="nav__list nav__list--mobile">{primaryDestinations.map(Tab)}</ul>
  <ul className="nav__list nav__list--desktop">{primaryDestinations.map(SidebarLink)}</ul>
</nav>
```

## 6. Responsive images

Serve the source that matches the rendered size, so a phone does not download a desktop image and downscale it.

```tsx
// next/image — the sizes attribute is what makes this work.
<Image
  src="/hero.png"
  alt="Warehouse worker scanning a pallet"
  fill
  sizes="(max-width: 768px) 100vw, (max-width: 1280px) 50vw, 800px"
  priority
/>
```

```html
<!-- Vanilla: the same contract, in markup -->
<img
  src="/hero-800.avif"
  srcset="/hero-400.avif 400w, /hero-800.avif 800w, /hero-1600.avif 1600w"
  sizes="(max-width: 768px) 100vw, 50vw"
  alt="Warehouse worker scanning a pallet"
  width="1600"
  height="900"
  fetchpriority="high"
/>
```

Rules:

- **`sizes` is mandatory for any image that is not a fixed pixel width.** Without it the browser picks the largest candidate — a responsive image that downloads the desktop asset on a phone.
- **`sizes` describes the layout, not the image.** It is a pair of conditions and the image's rendered width at each.
- **`art direction` where the crop should change** — a 16:9 hero on desktop and a 4:5 crop on mobile are two images, selected with `<picture>` and `<source media>`.
- **LCP image is eager and prioritised**; everything below the fold is lazy (`performance.md` §5).
- **The aspect ratio is reserved** at every breakpoint, so the swap cannot shift the layout.

## 7. Responsive typography

Two things scale: the display sizes and the measure. Body copy does not.

```css
:root {
  /* Body copy: fixed at the legible floor. */
  --text-base: 1rem;

  /* Display: fluid between the smallest legible size and the largest design size. */
  --text-2xl: clamp(1.5rem, 1.2rem + 1.6vw, 2rem);
  --text-3xl: clamp(2rem, 1.4rem + 3vw, 3.5rem);
}

.hero__title {
  font-size: var(--text-3xl);
  max-width: 28ch;         /* the measure scales with the type */
  text-wrap: balance;      /* evens the last lines of a short heading */
}

.prose { max-width: 68ch; }
```

- **Never fluid-scale body copy.** It produces 13 px text on a phone and violates the legibility floor (`color-and-typography.md` §3.1).
- **Pair a fluid size with a fluid measure** (`ch`), or the line length breaks at the extremes.
- **`text-wrap: balance`** on short headings and `text-wrap: pretty` on paragraphs — the modern fix for orphaned single words, with no JavaScript.
- **Inputs stay ≥ 16 px** or iOS Safari zooms the viewport on focus.

## 8. Touch, hover, and the pointer

Hover is a desktop affordance. It is unavailable on touch, unavailable on keyboard, and unavailable to a large part of the population.

| | Desktop | Touch |
|---|---|---|
| Hover | Available for previews, tooltips, and secondary detail | **Unavailable** — never the only disclosure |
| Target size | Comfortable at ~24 px | **Minimum 44 × 44 px** |
| Right-click | Context menus | Long-press, or nothing — never the only path |
| Drag | Available | Available, with momentum |

```css
/* Bad: the only way to reveal the action row is hover */
.row-actions { opacity: 0; }
.row:hover .row-actions { opacity: 1; }

/* Good: always visible on touch, and hover only enhances on precise pointers */
.row-actions { opacity: 1; }
@media (hover: hover) and (pointer: fine) {
  .row-actions { opacity: 0; }
  .row:hover .row-actions,
  .row:focus-within .row-actions { opacity: 1; }
}
```

**Touch targets: 44 × 44 px minimum, with 8 px between adjacent targets.** Padding achieves it without changing the visual size — a 24 px icon in a 44 px hit area is the standard fix.

## 9. Mobile is a designed experience, not a compressed desktop

The requirement in one sentence: **the mobile view preserves the workflow rather than shrinking the desktop one** (`interaction-design.md` §8).

| Desktop assumption | The mobile reality |
|---|---|
| Multi-column navigation | One primary path, bottom reachable |
| Hover for detail | Detail is inline, or behind an explicit affordance |
| Wide tables | Tables reflow, or hide secondary columns behind a row expansion |
| Side-by-side primary and secondary actions | A stacked order, with the primary last (thumb-reachable) |
| Dense data with small targets | Fewer items per screen, larger targets |
| Precise pointer | Thumb, one-handed, in motion |
| Full attention | Interrupted, one-handed, possibly standing |

**Test the workflow, not the screenshot.** Can the user complete the primary task on a phone, one-handed, including the error path? If the answer is "yes, but they have to rotate it," the mobile view is compressed desktop.

## 10. Horizontal overflow and other responsive failures

**No horizontal scrollbar** unless the component is deliberately horizontally scrollable (`skills/testing/references/playwright.md` §3). The usual causes:

| Cause | Fix |
|---|---|
| A `min-width: auto` flex/grid child | `min-width: 0` |
| A fixed `width` on a child | `max-width: 100%` |
| `100vw` inside a container with a scrollbar | `100%`, or `width: 100dvw` avoided entirely |
| A long unbreakable string (a URL, an id) | `overflow-wrap: anywhere` or `word-break: break-word` |
| `white-space: nowrap` on content that must wrap | Remove it, or allow wrapping at the breakpoint |
| Negative margins wider than the container | Contain them |
| An image or video without a max width | `max-width: 100%; height: auto;` |
| A `position: absolute` element off-screen | Use `transform` or clip it intentionally |

Also verify at each profile:

- **Zoom to 200 %** — nothing is lost, overlapped, or clipped.
- **Landscape on mobile** — the viewport is short and wide; a full-height layout loses its bottom.
- **The breakpoint itself** — resize across it and confirm nothing is left mid-transition or duplicated (`playwright.md` §3).
- **Fonts at the user's preferred size** — `rem`-based breakpoints hold; `px`-based ones do not.

## 11. Testing profiles

Verification is at defined profiles, captured as evidence (`RULEBOOK/DELIVERY-STANDARDS.md` §4; `skills/testing/references/playwright.md` §2–§3):

| Profile | Example viewport | What it must prove |
|---|---|---|
| **Desktop** | 1440 × 900 | Full layout, multi-column composition, persistent navigation |
| **Tablet** | 768 × 1024 | Intermediate breakpoint behaviour, the navigation transition |
| **Mobile** | 390 × 844 | Single-column layout, touch targets, no horizontal overflow |

A real project extends these per its requirements: an internal tool may only run at 1920×1080; a consumer app earns a 320 px sanity check and a notch safe-area profile. **The profiles are the application's requirements, not a default.**

At each profile, verify layout integrity, navigation usability, forms, dialogs, touch targets, text wrapping, image scaling, horizontal overflow, scroll behaviour, the breakpoint transition itself, and the accessibility-relevant behaviour — focus order and visible focus, which change with the pattern.

## 12. Review checklist

- [ ] The base styles are the narrow case; the wide case is an enhancement.
- [ ] Every breakpoint was added because content broke, in `rem`, as a token.
- [ ] No breakpoint exists for a device model.
- [ ] Components respond to container queries where they appear at more than one width.
- [ ] The navigation pattern changes across sizes, and the same destinations are available at every size.
- [ ] No hamburger on desktop; the current location is marked at every size.
- [ ] Every responsive image has a `sizes`; art direction uses `<picture>` where the crop changes.
- [ ] Display type is fluid with a legible floor; body copy is fixed.
- [ ] The measure is constrained in `ch` at every width.
- [ ] Hover is never the only disclosure of an action; `@media (hover: hover)` guards hover enhancement.
- [ ] Touch targets are ≥ 44 × 44 px with ≥ 8 px separation.
- [ ] No horizontal overflow at any profile.
- [ ] 200 % zoom and mobile landscape verified.
- [ ] Evidence captured at the required profiles with assertions.

## 13. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/DELIVERY-STANDARDS.md` | §4 visual proof at the required profiles |
| `RULEBOOK/CORE.md` | §1.3 the user's outcome; §6.2 version discipline for `clamp()`, `:has()`, `dvh` |
| `skills/design/references/spacing-and-layout.md` | §4 the breakpoint tokens, container queries, and layout primitives |
| `skills/design/references/color-and-typography.md` | §3.5 fluid type and the measure |
| `skills/design/references/interaction-design.md` | §5 cognitive load, §8 the mobile workflow validation |
| `skills/frontend/references/performance.md` | §5 responsive images, §3 layout shift |
| `skills/frontend/references/nextjs.md` | §7.1 `next/image` and `sizes` |
| `skills/frontend/references/accessibility.md` | §13 zoom and the keyboard pass at every profile |
| `skills/mobile-development/references/native-capabilities.md` | Touch-first interaction on device |
| `skills/testing/references/playwright.md` | The profiles and the evidence contract |

## 14. Failure modes

- A desktop layout with `@media (max-width: 768px)` overrides, so the mobile case is a set of corrections.
- A breakpoint added because a device exists at that width.
- A component with a media query that assumes full width, placed in a sidebar and broken.
- A hamburger menu on a 1440 px desktop that had room for the full navigation.
- A responsive image with `srcset` and no `sizes`, downloading the desktop asset on a phone.
- `clamp()` on body copy, producing 13 px text on a small phone.
- An action row revealed only by hover, invisible on touch.
- A 24 px icon touch target with no padding, so taps land on the neighbouring control.
- A horizontal scrollbar caused by `min-width: auto` on a grid child.
- `100vw` inside a container that has a scrollbar, producing a permanent horizontal overflow.
- A table with seven columns at 390 px, each cell truncated to two characters.
- A mobile view where the primary action is at the top of the screen, out of thumb reach.
- Evidence captured only at 1440 × 900, with the mobile profile claimed as "verified."
- The breakpoint resized across and left mid-transition or duplicated content.