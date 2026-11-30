# Frontend Performance

Performance work divides into two kinds: the kind that follows a measurement and the kind that follows a guess. This document is about the first. It covers what the browser actually measures, what makes each metric move, and the specific frontend defects that cause the movement.

Reference: https://web.dev/articles/vitals · https://web.dev/articles/inp

## 1. Measurement precedes optimisation

> **Measure, then change one thing, then measure again. An unmeasured optimisation is a guess with a comment.**

Three rules that prevent most wasted work:

1. **Measure the real page with real content.** A local `localhost` build with an empty state optimises for a page that does not exist. Lazy-loaded content, a populated list, and a logged-in user change every number.
2. **Reproduce field data, not a synthetic benchmark.** Lab Lighthouse runs on your machine on a throttled CPU; CrUX/field data comes from real users on real phones. Optimise for the field, use the lab to find the cause.
3. **One change at a time.** Two changes in one commit leave you unable to attribute the improvement, and unable to revert the one that did nothing.

Before touching code, record: the metric, the value before, the profile it was measured at, and the threshold you are aiming for. `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.11 — performance awareness is the requirement; a reflex `useMemo` is not.

The three Core Web Vitals are reported as **percentiles (p75)**, not averages. The average user is not who you are optimising for.

## 2. Core Web Vitals

| Metric | Measures | Good | Where the budget is lost |
|---|---|---|---|
| **LCP** (Largest Contentful Paint) | When the largest visible element finishes rendering | ≤ 2.5 s | Server response time, render-blocking resources, image weight, font swap, client-side rendering |
| **INP** (Interaction to Next Paint) | Latency from input to the next painted frame | ≤ 200 ms | Long tasks on the main thread, expensive renders, hydration cost, third-party scripts |
| **CLS** (Cumulative Layout Shift score) | Unexpected layout movement | ≤ 0.1 | Images without dimensions, injected banners, late font swaps, content above lazy-loaded placeholders |

LCP is about **when content appears**. INP is about **when a click responds**. CLS is about **whether the page moved under the cursor**. They fail for different reasons and are fixed in different places.

### 2.1 LCP

The LCP element is usually the hero image, a heading block, or the largest text block. Find it before optimising anything: in the Performance panel it is marked, and Lighthouse names it.

| Cause | Fix |
|---|---|
| Slow TTFB | Server-side fix first (`skills/backend`), not a frontend bandage |
| Render-blocking CSS/JS in `<head>` | Inline critical CSS, defer the rest |
| Unoptimised hero image (a 4 MB PNG) | `next/image`, correct format, `sizes` (§5) |
| Client-side rendering of the hero | Render it on the server (`nextjs.md` §3.4) |
| Image not preloaded | `priority` on the LCP image only (`nextjs.md` §7.1) |

**LCP is not "time to first byte."** A page that paints its shell in 200 ms and its content in 4 s has a bad LCP and a good TTFB. The shell is not the content.

### 2.2 INP

INP replaced First Input Delay because "the main thread was busy at click time" was only half the story. INP covers the whole chain: event handling, the render it triggers, and the paint.

| Cause | Fix |
|---|---|
| A long task (≥ 50 ms) blocking the main thread | Break it up; yield (§8) |
| A large re-render on every keystroke | Debounce the state update, memoise the expensive subtree (`react.md` §4–§5) |
| Hydration blocking input | Stream the shell, hydrate the interactive part (`nextjs.md` §3.3) |
| A synchronous third-party script | Defer or remove it (§9) |
| Layout thrash from reading then writing DOM | Batch reads and writes |

The rule that follows: **anything you do on input must fit in the interaction budget — about 100 ms of work before the frame is late.** If a handler needs longer, show the pending state immediately (`useTransition`, `isPending`) and do the work after (`nextjs.md` §4).

### 2.3 CLS

Movement is a defect only when the user did not cause it and did not expect it. A click that intentionally expands a panel is not a shift; an ad that appears above the content is.

| Cause | Fix |
|---|---|
| `<img>` with no `width`/`height` | Always provide dimensions; reserve the box |
| Web font swapping to a larger fallback | `font-display: swap` **plus** metric-matched fallback, or preload (§6) |
| Content injected above existing content | Reserve the space in the design |
| Lazy-loaded content above the fold | Do not lazy-load the first screenful |
| Animation starting after layout | `content-visibility` and transforms do not move siblings; `top`/`margin` do |

Every shift must have a **named cause and a fixed owner** in the design, not an apologetic comment.

## 3. Layout shift and reserving space

Reserving space is a design decision expressed in CSS. The element's box exists before the content does.

```css
/* Bad: the box does not exist until the image arrives, pushing everything down */
.hero-image { width: 100%; }

/* Good: the ratio is reserved up front — the box exists, the image fills it */
.hero-image {
  aspect-ratio: 16 / 9;
  width: 100%;
  height: auto;      /* derived from the reserved ratio */
}
```

```css
/* Bad: the ad slot collapses to zero and expands into the article */
.ad-slot { min-height: 0; }

/* Good: the slot is a designed part of the layout */
.ad-slot {
  min-height: 280px;
  contain: layout paint;    /* the ad cannot push siblings even if it overflows */
}
```

Three techniques, in order of preference:

1. **`aspect-ratio`** — the modern, simplest reservation for media.
2. **Explicit `width`/`height`** on the element — still correct for `<img>`, and required by `next/image`.
3. **`contain: layout paint`** — for third-party embeds whose size you do not control.

**Do not reserve space with a placeholder that occupies a different height than the content.** A skeleton card 180 px tall over a real card 240 px tall is a layout shift wearing a costume.

## 4. Bundle size and code splitting

The client bundle is the cost every user pays before anything happens. Reduce it before anything else: no runtime optimisation matters on a page that has not loaded.

### 4.1 Find out what you are shipping

```bash
next build              # prints the route-by-route bundle sizes
```

Next.js reports First Load JS per route. The recurring defects visible in that output: a route with 400 kB of JS on a static marketing page, a "use client" layout carrying a chart library into every route (`nextjs.md` §2.2), and an icon library imported in full.

### 4.2 Code splitting

- **Route-level** — automatic in App Router. Keep each route small; a shared layout is the part that loads once.
- **Component-level** — `next/dynamic` or `React.lazy` for anything below the fold, behind a disclosure, or behind a conditional:

```tsx
import dynamic from "next/dynamic";

// The chart library loads only when the chart is rendered, not with the route.
const RevenueChart = dynamic(() => import("./revenue-chart"), {
  loading: () => <ChartSkeleton />,          // a designed, dimension-reserved state
  ssr: false,                               // version-dependent: prefer omitting unless the component needs browser APIs
});
```

- **Conditional imports** — a `dialog`, a `date-picker`, a rich-text editor, an export-to-PDF library. None belong in the initial bundle.

### 4.3 Tree-shaking

Tree-shaking removes unused **exports of ES modules** that bundlers can statically analyse. It fails on:

```ts
// Bad: a CommonJS barrel re-export — the bundler cannot tell what is used, so it ships all of it
import { zip } from "lodash";               // the whole library
import _ from "date-fns";                    // ditto

// Good: named ESM imports
import { zip } from "lodash-es";
import { format } from "date-fns";
```

- **Barrel files** (`index.ts` re-exporting a folder of components) pull in whole subtrees. Import the specific module.
- **Side-effectful modules** cannot be shaken. Check the package's `sideEffects` field before assuming it can.
- **`process.env` and dead branches** are only removed if the build defines and replaces them.

### 4.4 The budget rule

Set a numeric budget per route and fail the build when it is exceeded. A budget that exists only in a wiki page is a wish. The threshold comes from `RULEBOOK/DELIVERY-STANDARDS.md`: a build that regresses the bundle by 300 kB without a stated reason is a finding, not a footnote.

## 5. Image optimisation

Images are the largest byte cost on most pages and the commonest LCP cause.

| Technique | Rule |
|---|---|
| **Format** | AVIF or WebP. Never a raw PNG or JPEG for a photograph; never a PNG for a photo at all |
| **Responsive sizes** | `srcset`/`sizes`, or `next/image` with a correct `sizes` (`nextjs.md` §7.1) |
| **Right dimensions** | Do not serve a 2000 px image into a 400 px box and downscale in the browser |
| **Lazy loading** | `loading="lazy"` **only below the fold** |
| **`decoding="async"`** | On non-LCP images, so decoding does not block the main thread |
| **`fetchpriority`** | High on the LCP image, low on the rest |

```html
<!-- Bad: one 2400px PNG for every screen, loaded eagerly, above the fold -->
<img src="/hero.png" alt="Team working in the warehouse" />

<!-- Good: responsive sources, correct format, LCP prioritised -->
<img
  src="/hero-1600.avif"
  srcset="/hero-800.avif 800w, /hero-1600.avif 1600w, /hero-2400.avif 2400w"
  sizes="(max-width: 768px) 100vw, 50vw"
  alt="Team working in the warehouse"
  width="1600"
  height="900"
  fetchpriority="high"
  decoding="async"
/>
```

**Without `sizes` the browser picks the largest candidate.** A `srcset` with no `sizes` is a responsive image that downloads the desktop asset on a phone.

Icon sets: an SVG sprite or a single `<Icon>` component with named imports. Importing an icon library as `import { Icon } from "package"` pulls the whole set.

## 6. Font loading

```css
@font-face {
  font-family: "Brand Sans";
  src: url("/fonts/brand-sans.woff2") format("woff2");
  font-display: swap;          /* text renders immediately, swaps when the font lands */
  unicode-range: U+0000-00FF;  /* latin subset only — do not ship glyphs you never render */
}
```

| Decision | Rule |
|---|---|
| **Format** | `woff2` only. It is universally supported and roughly 30 % smaller than `woff` |
| **`font-display`** | `swap` for UI text (instant paint, brief shift); `optional` for non-critical decorative text (no swap, no shift) |
| **Fallback metrics** | A fallback with different metrics produces a shift on swap; match `size-adjust`/`ascent-override` or accept the shift as a designed decision |
| **Subsetting** | Ship the character ranges the page uses |
| **Count** | Two families maximum. Each added family is a render-blocking decision (`nextjs.md` §7.2`) |
| **Preload** | Only the one font actually used above the fold, in `woff2` |

`font-display: block` hides text for up to 3 s waiting for the font. It trades a shift for invisible content, which is worse: the user sees nothing.

**Use `next/font`** in a Next.js app — it self-hosts, subsets at build time, and removes the external origin (`nextjs.md` §7.2).

## 7. Measuring in the browser

| Tool | Use it for |
|---|---|
| **Lighthouse** (lab) | A first pass: LCP/CLS/INP estimates, render-blocking resources, image weight, unused JS |
| **Chrome Performance panel** | A recording of the real interaction: long tasks, layout, paint, script time per event |
| **React Profiler** | Why *this component* rendered and what it cost — the only tool that knows about React (`react.md` §4) |
| **Network panel (Slow 3G)** | Real byte cost and request count |
| **CrUX / field data** | What users actually experience — the metric you are accountable for |
| **Chrome DevTools `performance.measure` / `mark`** | Named, self-reported timings surfaced in traces |

The workflow: **Lighthouse finds the resource, the Performance panel finds the frame, the React Profiler finds the component.** All three exist because each answers a different question, and using one to answer another's question is how "remove the `useMemo`" becomes the fix for a 4 MB image.

```ts
// Mark the boundary you care about, so the trace shows it by name
performance.mark("invoice-render:start");
renderInvoiceTable(rows);
performance.mark("invoice-render:end");
performance.measure(
  "invoice-render",
  "invoice-render:start",
  "invoice-render:end"
);
```

Reduced motion is also a performance path — removing motion is the cheapest optimisation available (`skills/animations/references/performance.md`).

## 8. Main thread, long tasks, and yielding

A long task is any task ≥ 50 ms. During one, the main thread cannot respond to input — which is INP loss. The fix is not "make it faster"; it is **let the browser breathe between chunks**.

```ts
// Bad: one 40 ms- per-item loop over 20k rows blocks input for 800 ms
for (const row of rows) renderRow(row);
```

```ts
// Good: chunked, with the main thread returned to the browser between chunks
async function renderInChunks(rows: Row[]) {
  const CHUNK = 50;
  for (let i = 0; i < rows.length; i += CHUNK) {
    rows.slice(i, i + CHUNK).forEach(renderRow);
    await scheduler.yield?.() ?? new Promise((r) => setTimeout(r, 0));
  }
}
```

`scheduler.yield()` (`scheduler.postTask`) is the modern primitive; `setTimeout(0)` is the fallback and yields less precisely. **Label version-dependent** — `scheduler.yield` is not in every browser; check support before relying on it.

### 8.1 `content-visibility`

`content-visibility: auto` lets the browser skip rendering work for off-screen content until it approaches the viewport. It is the single cheapest win on long lists — and it causes layout shift if the skipped section has no intrinsic size.

```css
.card-list__group {
  content-visibility: auto;
  contain-intrinsic-size: auto 480px;   /* a plausible height, so nothing shifts */
}
```

`contain-intrinsic-size` is mandatory: without it the browser assumes zero height for unrendered sections, and scrolling jumps.

### 8.2 `loading="lazy"` pitfalls

- **Above the fold:** lazy loading delays the LCP image. It is a defect, not a saving.
- **Layout shift:** lazy content with no reserved dimensions shifts the page when it loads.
- **`loading="lazy"` on background images** does nothing — it is an `<img>`/`<iframe>` attribute.
- **In a `content-visibility` section** it is redundant; the section is already skipped.
- **For screen readers:** lazy-loaded images are still in the accessibility tree once loaded, but a lazy `<iframe>` delays its content. Do not lazy-load an iframe that is the primary content of the page.

### 8.3 Virtualising long lists

Rendering 20 000 DOM nodes is wrong regardless of how cheap each one is. Render the viewport plus a small overscan, and keep the scroll container's height reserved. Virtualisation is a measured decision — a 100-item list does not need it (`ENGINEERING-PHILOSOPHY.md` §3).

## 9. Third-party scripts

Every third-party script is code you do not control, running in your origin, on your main thread.

| Cost | Control |
|---|---|
| **Blocking `<script>` in `<head>`** | Use `async` or `defer`, or load after interaction |
| **Main-thread work** | Measure the script's own long tasks in the Performance panel |
| **Bundle weight** | It is not in your bundle and Lighthouse may not attribute it |
| **Layout shift** | Embeds inject content — reserve the box (§3) |
| **INP degradation** | Analytics tags firing on scroll or input are the classic cause |
| **Network contention** | Each origin is a DNS + TLS + request cost |

```tsx
// Bad: analytics loaded eagerly in the head, blocking first paint
<script src="https://analytics.example.com/tag.js" />
```

```tsx
// Better: loaded after the page is interactive, never blocking first paint
"use client";
useEffect(() => {
  const id = setTimeout(() => {
    const script = document.createElement("script");
    script.src = "https://analytics.example.com/tag.js";
    script.async = true;
    document.head.append(script);
  }, 1500);
  return () => clearTimeout(id);
}, []);
```

A tag manager container is the same decision with a larger surface: it lets someone inject arbitrary script into your origin (`frontend-security.md` §7).

Also treat every third-party script as untrusted input: it runs in your origin with access to your DOM, cookies, and `localStorage` (`frontend-security.md` §7). A tag manager that lets a marketer inject arbitrary JavaScript is a supply-chain decision, not a convenience.

## 10. Review checklist

- [ ] A measurement exists before every performance change, with before/after values and the profile used.
- [ ] p75 field data was consulted; the page was measured with real content and a logged-in state.
- [ ] LCP element identified and its cost traced to a cause in §2.1.
- [ ] INP measured on the real interactions, not only on page load.
- [ ] No layout shift is unexplained; every shifting element has reserved dimensions.
- [ ] Route bundle sizes were read from the build output, not estimated.
- [ ] Below-the-fold and conditional code is dynamically imported.
- [ ] Tree-shaking is not defeated by barrel files or CJS defaults.
- [ ] Every image has a correct format, dimensions, and a `sizes` attribute when responsive.
- [ ] The LCP image is eager and prioritised; everything below the fold is not.
- [ ] At most two font families, `woff2`, `font-display: swap`, subset to the ranges used.
- [ ] `content-visibility` sections carry `contain-intrinsic-size`.
- [ ] Every third-party script has a stated purpose, an async/deferred load, and a reserved box.
- [ ] No `useMemo`/`useCallback`/`memo` was added without a measured cost it removes.
- [ ] Reduced-motion was honoured, since removing motion is the cheapest optimisation (`skills/animations/references/performance.md`).

## 11. Related documents

| Document | Relationship |
|---|---|
| `skills/frontend/references/react.md` | §4–§5 re-render and memoisation — what to fix when the Profiler finds the component |
| `skills/frontend/references/nextjs.md` | §7 images and fonts, §9 build output — the platform mechanisms |
| `skills/frontend/references/state-management.md` | §2.1 derived state and §3.1 server state as render-cost causes |
| `skills/animations/references/performance.md` | The frame budget, composite properties, `will-change` |
| `skills/animations/references/reduced-motion.md` | Motion removal as a performance path |
| `skills/3d-development/references/performance.md` | GPU budgets when a scene is on the page |
| `skills/design/references/responsive-design.md` | Responsive images and `srcset` for layout intent |
| `skills/testing/references/playwright.md` | Capturing the state the optimisation must preserve |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §4 requires the evidence and §2.1 requires the build |

## 12. Failure modes

- Optimising without a measurement, then defending a number in the handoff.
- Measuring a `localhost` build with an empty state and declaring the page fast.
- Chasing re-renders in the React Profiler while a 4 MB hero PNG is the actual LCP cause.
- `loading="lazy"` on the LCP image, delaying the largest paint by design.
- A `srcset` with no `sizes`, so a phone downloads the desktop image and downscales it.
- A font with `font-display: block`, trading a visible shift for invisible text.
- A `content-visibility: auto` section with no `contain-intrinsic-size`, producing a jump on scroll.
- `useMemo` on a string concatenation, added because it looked like a performance rule.
- A barrel `index.ts` that defeats tree-shaking and ships an icon library into every route.
- A third-party analytics tag loaded synchronously in `<head>` because that is how the snippet was pasted.
- A skeleton placeholder a different height from the real content, which shifts the page when it resolves.
- Two optimisations in one commit, so neither is attributable and neither can be reverted alone.