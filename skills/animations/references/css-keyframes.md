# CSS Keyframes

A keyframe animation is a named, repeatable sequence of intermediate values. It plays on its own clock, independent of state changes, which is the whole difference from a transition (`references/css-transitions.md`). Reach for `@keyframes` when the motion has a shape of its own — a pulse, a shake, a loader spin, a staged entrance — not when an element moves between two states.

Read this after `references/core.md` §3, whose vocabulary table separates the two mechanisms.

## 1. The property set

```css
.spinner {
  animation-name: spin;
  animation-duration: 1s;
  animation-timing-function: linear;
  animation-delay: 0s;
  animation-iteration-count: infinite;
  animation-direction: normal;
  animation-fill-mode: none;
  animation-play-state: running;
}
```

| Longhand | What it sets | Notes |
|---|---|---|
| `animation-name` | The `@keyframes` block to play; `none` disables | A name that matches no `@keyframes` silently does nothing |
| `animation-duration` | Seconds or milliseconds per iteration | `0s` is the default — no motion |
| `animation-timing-function` | The curve **between each pair of keyframes** | See §6 |
| `animation-delay` | Wait before starting; negative starts mid-animation | The trick for staggering without JS |
| `animation-iteration-count` | A number, or `infinite` | `1` is the default |
| `animation-direction` | `normal` \| `reverse` \| `alternate` \| `alternate-reverse` | `alternate` is how you get a loop without authoring the return |
| `animation-fill-mode` | `none` \| `forwards` \| `backwards` \| `both` | The trap; see §7 |
| `animation-play-state` | `running` \| `paused` | The only property you can toggle without restarting |

The shorthand takes the form `animation: <name> <duration> <timing-function> <delay> <iteration-count> <direction> <fill-mode> <play-state>`, all optional except the name and duration. **The two time values are positional** — the first is the duration, the second the delay. Getting them backwards is a silent bug, exactly as with `transition`.

## 2. `@keyframes` syntax

```css
@keyframes entrance {
  from { transform: translateY(12px); opacity: 0; }
  to   { transform: none;             opacity: 1; }
}
```

Three keyframe selector forms, all equivalent:

- `from` / `to` — synonyms for `0%` / `100%`
- Percentages — `0%`, `50%`, `100%`
- A comma-separated selector list — `0%, 100% { ... }` for a value that holds at both ends

Rules that produce broken keyframes:

- **Every property in a keyframe must be animatable.** `display`, `content-visibility`, and `z-index` (in effect) cannot be interpolated; a keyframe that sets them does nothing.
- **The browser interpolates each property between the two keyframes that set it.** A property absent from a keyframe is carried forward from the previous one that set it — not defaulted. This is what lets you animate three properties in a five-keyframe sequence without repeating all of them.
- **Duplicate selectors merge.** Two `50%` blocks both apply.

## 3. `from`/`to` versus percentages

Use `from`/`to` for a two-state motion with no intermediate of interest. Use percentages as soon as the sequence has a shape — an overshoot, a hold, a pause, a two-stage move.

```css
/* from/to: fine for a simple fade or rotate */
@keyframes fade-in { from { opacity: 0; } to { opacity: 1; } }

/* Percentages: the overshoot is the point, and from/to cannot express it */
@keyframes pop-in {
  0%   { transform: scale(0.9); opacity: 0; }
  70%  { transform: scale(1.04); opacity: 1; }
  100% { transform: scale(1); }
}
```

Prefer percentages once there are more than two frames. `from`/`to` in a five-frame animation makes the intermediate frames harder to read, because the reader has to convert them.

## 4. Animating what you should animate

The same property classification from `references/css-transitions.md` §2 applies, unchanged:

```css
/* Bad: forces layout every frame for the whole duration */
@keyframes expand { from { height: 0; } to { height: 300px; } }

/* Good: composite-only */
@keyframes expand {
  from { transform: scaleY(0); transform-origin: top; opacity: 0; }
  to   { transform: scaleY(1); transform-origin: top; opacity: 1; }
}
```

`scaleY` is not a free substitute for `height`: it scales the contents too, so text distorts. Use it only where the content distortion is acceptable, and prefer the grid-rows method from `references/css-transitions.md` §4 when the height is genuinely the content height.

## 5. `steps()` and stepped motion

`steps(n, jump-term)` produces a staircase instead of a curve.

```css
@keyframes tick { to { transform: rotate(360deg); } }

.odometer { animation: tick 1s steps(12, jump-end) infinite; }
```

| Form | Behaviour |
|---|---|
| `steps(4)` / `steps(4, jump-end)` | Four steps; the value jumps **at the end** of each interval |
| `steps(4, jump-start)` | Jumps at the **start** of each interval — reaches the final value immediately |
| `steps(4, jump-none)` | Holds each value for the whole interval |
| `steps(4, jump-both)` | Jumps at both ends |

`jump-start` is the one that surprises: it shows the final value at 0% if you are not listening. When in doubt, write the keyword explicitly.

**Stepped motion is right when the motion is genuinely discrete** — a sprite sheet, an odometer, a frame-by-frame indicator, a value that has no in-between. It is wrong for anything that is physically continuous: a stepped rotation reads as a stutter, not as a mechanical device.

## 6. Timing functions inside keyframes

`animation-timing-function` applies **between each pair of adjacent keyframes**, not across the whole sequence.

```css
@keyframes bounce {
  0%   { transform: translateY(0); }
  50%  { transform: translateY(-40px); }
  100% { transform: translateY(0); }
}

.ball {
  animation: bounce 900ms ease-in-out infinite;
  /* ease-in-out applies on the way up AND on the way down */
}
```

To give each leg its own curve, put the curve in the keyframe:

```css
@keyframes bounce {
  0%   { transform: translateY(0);        animation-timing-function: ease-in; }
  50%  { transform: translateY(-40px);   animation-timing-function: ease-out; }
  100% { transform: translateY(0); }
}
```

The per-keyframe `animation-timing-function` is legal, rarely known, and the correct tool when the legs differ. This is why `linear` on a positional loop reads as a machine rather than a body.

## 7. The `fill-mode` trap

`fill-mode` decides what happens **outside** the animation's active period.

| Value | Before the delay | After the last iteration |
|---|---|---|
| `none` | Element uses its normal styles | Reverts to normal styles — the "snap back" |
| `forwards` | Normal styles | **Holds the last keyframe's values** |
| `backwards` | Holds the **first** keyframe's values (during the delay) | Normal styles |
| `both` | Backwards behaviour **and** forwards behaviour | Holds the last keyframe's values |

The trap has two halves:

1. **`forwards` makes the end state persist.** That is usually what you want for a one-shot entrance, and it is exactly wrong for a hover effect that will later be restyled by a transition, because the animation's held value overrides the stylesheet until it is removed.
2. **`none` after a one-shot entrance reverts the element to its pre-animation styles.** An entrance with `fill-mode: none` and no matching base styles makes the element vanish or jump on the frame the animation ends. This is the classic "it flickers at the end" bug.

```css
/* Bad: the entrance ends and the element reverts to opacity: 1 from the stylesheet,
   but the transform was only ever defined inside the keyframes */
.card { animation: enter 240ms ease-out; }

/* Good: the base state is declared, so `backwards` covers the delay and
   the end state is the stylesheet's own */
.card { opacity: 0; transform: translateY(12px); animation: enter 240ms ease-out both; }
@keyframes enter { to { opacity: 1; transform: none; } }
```

Prefer **declaring the end state in the stylesheet** and using `backwards` or `both`, so the animation and the resting state cannot disagree.

## 8. Multiple animations

Comma-separate the whole list. Lists are positional and match up by index:

```css
.notification {
  animation:
    slide-in 220ms cubic-bezier(0.32, 0.72, 0, 1) both,
    pulse 2.4s ease-in-out 600ms infinite;
}
```

Two animations on one element is the limit of usefulness. Beyond that, the sequencing is a decision — see `references/easing-and-timing.md` §8 on stagger, and consider whether the motion should be split across child elements or driven by a library (`references/framer-motion.md`).

## 9. Pausing

```css
.spinner { animation: spin 1s linear infinite; }
.spinner[data-paused="true"] { animation-play-state: paused; }
```

`animation-play-state: paused` is the only animation property that can be toggled **without restarting the animation** — it resumes from where it stopped. Changing `animation-name` or removing the class restarts from the beginning.

Use pausing for: a loader while a request is in flight, an animation suspended while the user is reading, and — importantly — a suspension hook for `prefers-reduced-motion` (§10).

`animation-play-state` cannot be smoothly resumed to a specific progress; for that, use the Web Animations API (`references/waapi.md` §3).

## 10. Reduced motion

A keyframe animation must be **removed**, not shortened, when the preference is set. `animation: none` under the query, with the resting state declared in the stylesheet.

```css
.hero { animation: drift 6s ease-in-out infinite alternate; }

@media (prefers-reduced-motion: reduce) {
  .hero { animation: none; }         /* the resting state must be a real stylesheet state */
}

/*Fallback for the element that only exists during the animation:*/
@keyframes shimmer { from { opacity: 0.4; } to { opacity: 1; } }
.skeleton { animation: shimmer 1.2s ease-in-out infinite alternate; }
@media (prefers-reduced-motion: reduce) {
  .skeleton { animation: none; opacity: 0.55; }   /* a static, still-visible placeholder */
}
```

An infinite animation left running under `prefers-reduced-motion: reduce` is a defect, and it is the most common reduced-motion failure in interface code. The full treatment is in `references/reduced-motion.md`.

## 11. Keyframe sequence versus state transition

| | Keyframe animation | Transition |
|---|---|---|
| Bound to | Its own clock | A state change |
| Interruptible by state change | **No** — it plays to its end | Yes — restarts from the current value |
| Repeatable | Yes, `iteration-count` | No |
| Needs cleanup | Yes — remove the class, or the held value persists | No |
| Right for | Loops, sequences, staged entrances, anything with a shape | State changes: open/closed, hover, selected |

**If the element has a state, use a transition.** A keyframe animation for an open/closed panel cannot be interrupted by the user clicking the toggle again — it plays to completion and then reverts, which reads as the interface ignoring the user.

The test is one question: *does this motion have a shape of its own, or is it the path between two states?* Shape → keyframes. Path → transition.

## Failure modes

- **A keyframe animation for a state change**, which cannot be interrupted and reverts unannounced when the animation is removed.
- **`animation-duration` and `animation-delay` swapped** in the shorthand.
- **`fill-mode: none` on a one-shot entrance** whose end state exists only inside the keyframes, so the element reverts at the end.
- **`animation-name` matching no `@keyframes` block**, which does nothing and reports nothing.
- **Animating `height`, `width`, `top`, or `left`**, forcing layout on every frame of the sequence.
- **`linear` on a positional loop**, producing a mechanical stutter.
- **`steps(4)` written without the jump term**, then surprised by `jump-end`'s off-by-one.
- **`animation-timing-function` expected to apply across the whole sequence** rather than per keyframe pair.
- **Three or more animations on one element**, where the sequencing is actually a design decision nobody made.
- **`animation-play-state` toggled along with the name**, which restarts the animation instead of pausing it.
- **An infinite animation with no reduced-motion treatment.**
- **`transition` and `animation` both targeting the same property**, so the two fight and the winner depends on declaration order.
- **A keyframe sequence used for a hover state**, where the animation cannot be reversed by the pointer leaving.