# Scroll-Driven Animations

Scroll-linked motion binds an animation's progress to a scroll position instead of to a clock. Done in CSS, it runs with no JavaScript at all and — when it animates composite properties — on the compositor. Done badly, it is the most expensive and most disliked pattern on the web.

Read this after `references/core.md` §3, whose vocabulary row defines the mechanism.

## 1. CSS scroll-driven animations

Two timelines exist, set on `animation-timeline`:

| Timeline | Meaning |
|---|---|
| `scroll()` | Progress through a **scroll container's** scroll range |
| `view()` | Progress of an element's **visibility** through its scrollport |

```css
/* Reveal as the card enters the viewport */
.card {
  animation: reveal linear both;
  animation-timeline: view();
  animation-range: entry 0% cover 40%;
}

@keyframes reveal {
  from { opacity: 0; transform: translateY(24px); }
  to   { opacity: 1; transform: none; }
}
```

- **`animation-timeline` replaces the clock.** The animation has no `animation-duration` in any meaningful sense — its progress is the scroll position. (A duration can still be set but the timeline governs.)
- **`both` for fill mode** is important: without it, the element renders its base styles before the range begins.
- **The `linear` timing function** is the standard convention for scroll-driven work, because the *user's* scroll gesture is the easing. Adding an ease on top of a scroll-linked motion double-eases it. Use a non-linear timing function only when you are deliberately re-shaping the mapping.

### `animation-range`

`animation-range` selects which part of the timeline the animation covers.

| Named range | Meaning |
|---|---|
| `entry` | The element is entering the scrollport |
| `exit` | The element is leaving the scrollport |
| `contain` | The element is fully contained within the scrollport |
| `cover` | The whole time the element is in the scrollport |

```css
animation-range: entry 0%, cover 50%;       /* from "just started entering" to "halfway through containment" */
animation-range: 0%, 100%;                 /* percentages of the whole range */
```

`contain` is the middle of the three. A common mistake is ranging from `entry` to `exit`, which stretches the animation across the entire time the element is on screen, so the reveal has completed long before the element is actually readable.

## 2. `scroll()` for container progress

```css
.progress-bar {
  transform-origin: left;
  animation: grow linear both;
  animation-timeline: scroll(root block);   /* the nearest scroll container, or `root` for the page */
}

@keyframes grow { from { transform: scaleX(0); } to { transform: scaleX(1); } }
```

| Form | Scrolls |
|---|---|
| `scroll()` | The nearest scrollable ancestor |
| `scroll(root)` | The document's root scroller |
| `scroll(nearest block)` | Nearest ancestor, block axis |
| `scroll(nearest inline)` | Nearest ancestor, inline axis |

**`scroll(root block)` is the one for a page-level progress bar.** A progress bar with `scroll()` inside a scrollable section will track that section, not the page.

## 3. Support and the fallback

CSS scroll-driven animations are **current-generation CSS and version-dependent**. They shipped in Chromium 115 (July 2023) and in WebKit later; confirm support for your target browsers before relying on them.

```css
@supports (animation-timeline: view()) {
  .card { animation: reveal linear both; animation-timeline: view(); animation-range: entry 0% cover 40%; }
}
/* Without the @supports block, the fallback is simply the resting state — which is correct. */
```

A progressive-enhancement shape works well here: declare the resting state, then add the animation inside `@supports`. A browser without support shows the content in its final state — which is a perfectly good page.

## 4. The IntersectionObserver alternative

When scroll timing must drive something other than a CSS property, or when support must be broad, use an observer that reveals state, not one that animates.

```ts
const observer = new IntersectionObserver(
  (entries) => {
    for (const entry of entries) {
      entry.target.classList.toggle("is-visible", entry.isIntersecting);
      // Or: set a custom property from the intersection ratio
      if (entry.intersectionRatio > 0.5) entry.target.classList.add("is-revealed");
    }
  },
  { threshold: [0, 0.5, 1], rootMargin: "0px 0px -10% 0px" },
);

document.querySelectorAll(".reveal").forEach((el) => observer.observe(el));
```

```css
.reveal { opacity: 0; transform: translateY(16px); transition: opacity 220ms ease-out, transform 220ms cubic-bezier(0.32, 0.72, 0, 1); }
.reveal.is-visible { opacity: 1; transform: none; }
```

- **Observer + CSS class + a transition** is the robust pattern. It degrades to a plain reveal when the observer is unavailable, it is interruptible, and it puts the motion in CSS where the property cost rules apply.
- **`rootMargin` tunes when the reveal fires.** A negative bottom margin means the element must come further into the viewport before it reveals, which is usually what you want for content below the fold.
- **Thresholds are the reveal points.** `0.5` means "reveal when half visible."
- **Never compute the scroll position in a `scroll` listener.** That is the performance failure — see §5.

### When each is right

| | CSS scroll-driven | IntersectionObserver |
|---|---|---|
| Progress-bound (a bar, a parallax, a scrub) | **Correct choice** — no JS, compositor | Awkward; you are fighting the observer |
| Reveal-on-entrance | Works, but overkill | **The default** — simplest robust solution |
| Support requirement | Current-generation browsers | Universal |
| Animating a CSS property | Ideal | Works, via a class |
| Coordinating with JS state | Not possible | Natural |

**Most "scroll animation" work is a reveal, and a reveal is an observer plus a transition.** Reach for `animation-timeline` when the motion's progress genuinely *is* the scroll position.

## 5. The performance rule: compositor, or nothing

Scroll motion is only free when it animates composite-only properties.

```css
/* Good: transform and opacity — the compositor handles it, the main thread is untouched */
.parallax { animation: drift linear both; animation-timeline: view(); }
@keyframes drift { from { transform: translateY(40px); opacity: 0.2; } to { transform: none; opacity: 1; } }

/* Bad: forces layout and paint every frame, on the scroll thread's budget */
.bad { animation: badgrow linear both; animation-timeline: view(); }
@keyframes badgrow { from { height: 100px; } to { height: 400px; } }
```

- **`transform` and `opacity` are composite-only.** Everything else forces layout or paint, and a scroll-linked layout animation runs that cost on *every scroll event*, not once per animation.
- **A scroll handler that reads layout forces a synchronous reflow.** Reading `offsetTop`/`getBoundingClientRect()` after a style write inside a `scroll` handler is layout thrash, and it will drop frames at a scroll speed the user generates constantly.
- **Never animate `box-shadow`, `filter: blur()`, or `background-position` on scroll.** Paint cost scales with area, and scroll multiplies it by the number of scroll events.
- **If you must measure in JS, read first, then write**, and debounce to `requestAnimationFrame`.

## 6. Scroll-jacking

Scroll-jacking is taking over the user's scroll to drive something else. It is almost always wrong, and the reasons are specific:

1. **The user's input is the one thing they control.** Replacing their scroll velocity with an animation curve removes it.
2. **It breaks momentum scroll** on touch, which is a physical expectation on every phone.
3. **It breaks scrollbar dragging, keyboard scrolling, and find-in-page.** All three drive the scroll position independently of your handler, and a hijacked scroll puts the animation and the scroll position in conflict.
4. **It fails on trackpads and high-frequency input** that fire scroll events far faster than a `scroll` handler can keep up with.

The legitimate version is `scroll-snap`, which is declarative and lets the browser keep the physics:

```css
.carousel {
  scroll-snap-type: x mandatory;
  overflow-x: auto;
}
.carousel > * { scroll-snap-align: center; }
```

**Use `scroll-snap` when you want scroll destinations. Use `animation-timeline` when the motion's progress is the scroll. Never prevent the scroll itself.**

## 7. Reduced motion

A scroll-linked motion is still motion, and it is still removed under the preference.

```css
@media (prefers-reduced-motion: reduce) {
  .card, .parallax { animation: none; }
  .card { opacity: 1; transform: none; }      /* the resting state, declared */
}
```

Scroll-linked motion is a special case worth thinking about: the user is controlling the scroll, so a *small* parallax tied to their own gesture is closer to feedback than to decoration. The rule still holds — **remove the movement, not the reveal.** A reveal is fine; a parallax that drifts as the user scrolls is motion they did not ask for, and it is the exact pattern that triggers vestibular symptoms.

Also disable smooth scrolling, which is a scroll animation and affects the same users:

```css
@media (prefers-reduced-motion: reduce) {
  html { scroll-behavior: auto; }
  * { scroll-behavior: auto !important; }
}
```

The full treatment is in `references/reduced-motion.md`.

## Failure modes

- **A `scroll` listener that reads layout**, forcing a synchronous reflow on every scroll event.
- **Animating `height`, `top`, or `background-position` on scroll**, forcing layout or paint on every scroll event.
- **`animation-range` from `entry` to `exit`**, stretching the animation across the whole time the element is visible so it finishes before it is readable.
- **`scroll()` instead of `scroll(root)`** on a page progress bar, tracking a nested scroller.
- **An `animation-duration` set on a scroll-driven animation**, implying a clock that the timeline overrides.
- **No `@supports` guard**, so an unsupported browser renders an element whose base state is mid-animation.
- **`ease-out` on a scroll-linked motion**, double-easing a gesture that already has its own curve.
- **A reveal implemented with a `scroll` handler** instead of an `IntersectionObserver`, for support that was never needed.
- **An IntersectionObserver that never unobserves**, so every reveal stays observed for the life of the page.
- **Scroll-jacking** — `preventDefault` on `wheel`, or a scroll position driven by the animation.
- **`scroll-behavior: smooth` left on under `prefers-reduced-motion: reduce`.**
- **A parallax reveal left running under the preference**, because "the user controls the scroll so it's fine" was assumed rather than asked.
- **A scroll-linked animation on an element that also has a CSS transition on the same property**, so the two fight.