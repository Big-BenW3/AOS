# The Web Animations API (WAAPI)

WAAPI is the browser's native animation engine, exposed to JavaScript. `element.animate()` creates an `Animation` object you control imperatively: start, pause, seek, change rate, read state, and await completion.

Reach for it when CSS cannot express what you need — a timeline you drive from code, an animation whose progress depends on runtime values, a composable primitive without a library. If a transition or a keyframe set covers it, use those instead: CSS is declarative, has no cleanup, and is easier to disable.

## 1. `element.animate()`

```ts
const animation = element.animate(
  [
    { transform: "translateY(12px)", opacity: 0 },
    { transform: "none", opacity: 1 },
  ],
  {
    duration: 220,
    easing: "cubic-bezier(0.32, 0.72, 0, 1)",
    fill: "both",
    delay: 0,
  },
);
```

Two arguments: a keyframe array (or a single-keyframe object of property → `[from, to]`), and an options object.

| Option | Values | Notes |
|---|---|---|
| `duration` | ms, or `Infinity` | Required for a finite animation |
| `easing` | A keyword, `cubic-bezier(...)`, `steps(n, term)`, or **an array per keyframe** | Matches CSS |
| `delay` | ms | Negative starts mid-animation |
| `endDelay` | ms | Hold after the last iteration, before `finished` |
| `fill` | `none` \| `forwards` \| `backwards` \| `both` \| `auto` | Same semantics as `animation-fill-mode` |
| `direction` | `normal` \| `reverse` \| `alternate` \| `alternate-reverse` | |
| `iterations` | A number, or `Infinity` | Default `1` |
| `composite` | `replace` \| `add` \| `accumulate` | How it combines with other animations |
| `pseudoElement` | A string | For `::before` / `::after` targets |

Keyframes use the same property syntax as CSS, with offsets included:

```ts
element.animate(
  [
    { opacity: 0, offset: 0 },
    { opacity: 0.8, offset: 0.7 },      // explicit offset — the shape of the sequence
    { opacity: 1, offset: 1 },
  ],
  { duration: 400, easing: "ease-out" },
);
```

- **Offsets are optional and must be in ascending order.** Omitted, they are distributed evenly.
- **The automatic easing is applied between each pair of keyframes**, exactly as in CSS.
- **`duration` is required** for a finite animation; omitting it defers the duration to any CSS `animation-duration` on the element, which is almost never what you want.

## 2. The `Animation` object

```ts
animation.play();          // start or resume
animation.pause();
animation.cancel();        // remove it entirely, releasing any effect
animation.finish();        // jump to the end and resolve `finished`
animation.reverse();
animation.playbackRate = 2;   // speed multiplier; negative plays backwards
animation.currentTime = 100;  // seek, in ms
animation.startTime = 500;    // when the active phase begins
```

State you can read:

| Property | Values |
|---|---|
| `playState` | `idle` \| `running` \| `paused` \| `finished` |
| `currentTime` | ms into the animation, or `null` before it starts |
| `startTime` | The timeline time the animation begins at, or `null` if pending |
| `pending` | `true` while a play/pause operation is waiting to take effect |
| `effect.getComputedTiming().progress` | 0–1 through the active duration; the value to scrub against |

`progress` lives on the effect's computed timing, not on the `Animation` — read `animation.effect.getComputedTiming()` for it. Do not reach for a property that does not exist and call it a seek.

**`cancel()` is the cleanup call.** An animation with `fill: "forwards"` that is never cancelled holds its end value on the element forever, overriding any subsequent style change. Cancel when the effect is no longer valid — on unmount, on state change, on replacement.

## 3. `commitStyles()`

`fill: "forwards"` holds the final value *while the animation exists*. To make that value the element's own inline style — so the animation can be cancelled without reverting — call `commitStyles()`:

```ts
animation.onfinish = () => {
  animation.commitStyles();     // the end value becomes an inline style
  animation.cancel();           // now safe: the value persists
};
```

Without `commitStyles()`, cancelling after `finish()` reverts the element to its pre-animation styles. This is the single most common WAAPI bug: a snapshot of the state is held by the animation, not by the element, and the cleanup undoes the work.

**`commitStyles()` is limited to a small number of properties** (it throws for properties it cannot store as inline styles), and it overwrites existing inline styles for those properties. Read the error.

## 4. The `finished` promise

```ts
await animation.finished;   // resolves at the end, rejects on cancel()
```

- **It rejects if the animation is cancelled.** An `await animation.finished` without a `catch` produces an unhandled rejection on any cancel path, which is exactly the path a user interaction creates.
- **`finished` does not resolve if the animation is paused** mid-flight and never resumed.

```ts
try {
  await animation.finished;
  onComplete();
} catch {
  // cancelled: treat as "did not complete", not as an error to surface
}
```

## 5. Composing, measuring, and the rest of the API

```ts
// Everything currently animating this element
const running = element.getAnimations();

// A playback-rate multiplier applied to a set of them
for (const a of running) a.playbackRate = 0.5;

// The document timeline, for anything that must be absolute
const now = document.timeline.currentTime;   // ms since the document was created
```

`getAnimations()` (on the element, and on `document`) returns WAAPI animations **including CSS ones** — a transition or a keyframe set created in CSS shows up in that array with its own `Animation` object. That makes CSS and WAAPI animations inspectable and cancellable from one place, and it is the reason WAAPI can *replace* a CSS animation's lifecycle without replacing the CSS. Group-level objects beyond that are not something the platform provides portably; drive a set of `Animation`s yourself rather than reaching for a construct with uneven support.

## 6. When WAAPI is the right answer

| Requirement | Why WAAPI |
|---|---|
| The animation depends on a runtime value | The keyframes are computed in JS |
| You must pause, seek, or change speed | `Animation` gives you all three |
| You must compose several animations as one object | `AnimationGroup`, or a shared timeline |
| You must await completion without a library | `animation.finished` |
| You must measure what is actually running | `element.getAnimations()` |
| You must build a primitive for the app | No dependency, native engine |

```ts
// Scroll-linked or input-linked progress: the pattern CSS cannot express
let animation: Animation | undefined;

function update(progress: number) {
  if (!animation) {
    animation = element.animate(
      [{ transform: "scale(1)" }, { transform: "scale(1.5)" }],
      { duration: 1000, fill: "forwards" },
    );
  }
  animation.currentTime = progress * 1000;   // seek; a CSS keyframe set cannot do this
}
```

That seek pattern is the reason WAAPI exists. A CSS keyframe animation can only be paused, restarted, or finished — it cannot be *scrubbed* to an arbitrary progress cheaply.

## 7. When plain CSS would have been enough

```ts
// Bad: a one-shot fade, hand-written in WAAPI, needing cleanup
useEffect(() => {
  const a = el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 200 });
  return () => a.cancel();
}, []);

// Good: the same thing in CSS, with no lifecycle at all
```

```css
.card { animation: enter 200ms ease-out both; }
@keyframes enter { from { opacity: 0; } to { opacity: 1; } }
```

**A one-shot entrance in WAAPI is a lifecycle to manage, a cleanup to write, a reduced-motion case to handle separately, and a re-render to avoid — for something CSS does in one line with none of them.** Reach for WAAPI when the imperative control is the requirement, not when CSS "felt less programmatic."

## 8. Reduced motion

```ts
const prefersReducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)");

function reveal(el: HTMLElement) {
  if (prefersReducedMotion.matches) {
    el.style.opacity = "1";                      // no animation, final state only
    return;
  }
  el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 180, easing: "ease-out" });
}
```

- **WAAPI does not honour the preference for you.** The media query is a separate check in JS, and forgetting it is the most common WAAPI accessibility defect.
- **Read the query at the moment of the animation**, not at module load: the preference can change while the page is open, and a cached `true` is a stale value.
- Removing the movement still means the end state — set it directly, do not skip the update.

## 9. Limits

- **No layout animation.** WAAPI animates the properties you name. It has no shared-element transition, no automatic `layout` measurement, no FLIP. For layout animation, use the View Transitions API or a library (`references/framer-motion.md` §5).
- **No React integration.** WAAPI does not know about components, mounting, or unmounting. The lifecycle is entirely yours, and a cancelled-on-unmount cleanup must be written by hand in every component that uses it.
- **It is not a substitute for a transition.** A transition bound to a state change is interruptible by construction and has no lifecycle; a WAAPI animation you start imperatively has to be cancelled, tracked, and cleaned up.
- **Compositor-only properties still apply.** Animating `width` through WAAPI is still a layout animation, and it will still drop frames.

## Failure modes

- **A WAAPI animation for a one-shot CSS-expressible motion**, with a lifecycle and cleanup that CSS did not need.
- **`animation.cancel()` after `finish()` without `commitStyles()`**, which reverts the element to its pre-animation state.
- **`await animation.finished` with no `catch`**, producing an unhandled rejection on every cancel path.
- **`duration` omitted**, leaving the duration undefined or inherited from CSS.
- **`fill: "forwards"` on an animation that is never cancelled**, pinning the element's end state over later style changes.
- **`currentTime` set by hand on an animation that was cancelled**, which does nothing.
- **Seeking with a fresh `animate()` call each frame**, allocating a new `Animation` per scroll event instead of reusing one.
- **The preference checked once at module load**, so a later change is ignored.
- **No reduced-motion branch at all**, because "WAAPI is native so it respects the preference" — it does not.
- **Animating layout properties through WAAPI** for the convenience of the imperative API.
- **A CSS transition left in place alongside a WAAPI animation on the same property**, so the two fight and the winner is undefined.