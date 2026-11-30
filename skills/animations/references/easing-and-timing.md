# Easing and Timing

The curve and the number are the two decisions engineers most often leave to the default, and the two that most determine whether motion reads as intended. This document gives the curve families, what each one communicates, and the duration numbers.

For the purpose that selects the duration band, see `references/animation-principles.md` §5. For the property that determines whether any of this matters at the frame-rate level, see `references/performance.md`.

## 1. What a curve says

An easing curve is a statement about the physical character of the moving thing. Read the curve as acceleration:

- A curve that **starts fast and decelerates** says "this arrived quickly and settled" — decisive, responsive, controlled.
- A curve that **starts slow and accelerates** says "this is leaving" — attention moves on, the thing is gone.
- A curve that **starts and ends slowly** says "this travelled a distance deliberately" — considered, continuous, spatial.

The default `ease` (`cubic-bezier(0.25, 0.1, 0.25, 1)`) says "this is a browser property animating." It is a compromise curve designed to look acceptable on any motion, which means it is unconsidered for every specific one. It is also the reason an interface built on defaults feels mechanical: nothing about it was chosen.

### The rule

| Motion | Curve | Why |
|---|---|---|
| **Entrance** (an element arriving) | **ease-out** — decelerate into place | Arrives fast enough to feel responsive, settles gently enough to read as intentional |
| **Exit** (an element leaving) | **ease-in** — accelerate away | Mirrors the entrance; the object gathers speed and departs |
| **On-screen movement** (one position to another) | **ease-in-out** — accelerate then decelerate | Real objects do not start or stop at full speed |
| **Anything continuous or repeatable** | `linear` | Only for loops where the motion is a rate, not a journey |

Entrances and exits must be a **matched pair**. An entrance that decelerates and an exit that decelerates reads as the element being reluctant to leave. An entrance that decelerates and an exit that accelerates reads as one object arriving and departing.

```css
/* Matched pair: decelerate in, accelerate out */
.popover {
  transform: translateY(-6px) scale(0.98);
  opacity: 0;
  transition:
    transform 180ms cubic-bezier(0.32, 0.72, 0, 1),   /* ease-out, in */
    opacity 120ms cubic-bezier(0.32, 0.72, 0, 1);
}
.popover[data-open="true"] {
  transform: none;
  opacity: 1;
  /* the same property set, reversed, would use cubic-bezier(0.4, 0, 1, 1) */
}
```

## 2. The standard families

| Name | `cubic-bezier(...)` | Character | Use for |
|---|---|---|---|
| **Linear** | `linear` | Constant rate | Loops, colour fades, `steps()` sequences |
| `ease-out` | `cubic-bezier(0, 0, 0.2, 1)` | Sharp start, gentle settle | Entrances, reveals, most UI motion |
| `ease-in` | `cubic-bezier(0.42, 0, 1, 1)` | Gentle start, abrupt departure | Exits, dismissals |
| `ease-in-out` | `cubic-bezier(0.42, 0, 0.58, 1)` | Symmetric, deliberate | On-screen repositioning, large travel |
| **Emphasised ease-out** | `cubic-bezier(0.32, 0.72, 0, 1)` | Decisive start, long gentle settle | The default for entrances and sheets |
| **Emphasised ease-in** | `cubic-bezier(0.4, 0, 1, 1)` | Long acceleration, fast departure | Exits paired with emphasised ease-out |
| **Expo out** | `cubic-bezier(0.16, 1, 0.3, 1)` | Very sharp start, very long settle | Large entrances, hero reveals |
| **Standard** | `cubic-bezier(0.4, 0, 0.2, 1)` | Balanced, slightly symmetric | General-purpose movement |

Two families, not eight. Establish an **entrance curve**, an **exit curve**, and a **movement curve** in the design system, then use them. Adding a seventh curve per component is the easing equivalent of adding a seventh brand colour.

**The exit curve is not the entrance curve reversed in time.** Reversing `cubic-bezier(0.32, 0.72, 0, 1)` gives `cubic-bezier(1, 0, 0.28, 0.72)`, which overshoots in a way that reads as elastic rather than departing. Use the accelerating curve from the table.

### `linear()` for custom curves

CSS supports arbitrary piecewise-linear easing without a Bezier approximation, which is useful when you want a curve with a specific overshoot that a four-point Bezier cannot express.

```css
.card {
  transition: transform 220ms linear(
    0, 0.4, 0.6, 0.8, 1.02, 1.06, 1
  );
}
```

`linear()` is supported in current Chromium and WebKit; verify availability before relying on it, and provide a `cubic-bezier` fallback in the preceding declaration (version-dependent).

## 3. Why `linear` is almost never right for UI

Real objects do not move at constant velocity. They start from rest and end at rest, which means their velocity is zero at both endpoints and non-zero in between. A `linear` transition from `opacity: 0` to `opacity: 1` spends exactly as long at the "nearly invisible" end as at the "nearly opaque" end, so the element appears to hang at nothing before it appears to arrive.

The specific symptoms of `linear` in an interface:

- An abrupt start. The element is at position A, then instantly at position A+15%, which the eye reads as a jump rather than a movement.
- An abrupt end. The element stops dead at its target instead of settling.
- A mechanical feel across a whole interface, because the error is identical everywhere.

`linear` is correct for exactly three things: continuous loops (a spinner, a marquee), crossfades where the perceptual change is not positional, and stepped sequences built with `steps()` where discrete values are the point. See `references/css-keyframes.md` §5.

```css
/* Wrong: the pulse reads as a stutter, because it starts and stops dead. */
.pulse { animation: pulse 1200ms linear infinite; }
@keyframes pulse { from { opacity: 0.4; } to { opacity: 1; } }

/* Right: the opacity change is continuous and the loop is seamless. */
.pulse { animation: pulse 1200ms ease-in-out infinite; }
@keyframes pulse { 0%, 100% { opacity: 0.4; } 50% { opacity: 1; } }
```

## 4. Spring or duration-based easing

| | Eased duration | Spring |
|---|---|---|
| **Defined end time** | Yes — lands exactly at `duration` | No — settles when physics says it settles |
| **Interruptible mid-flight** | Restarts from current value with a new curve | Re-targets next frame, velocity preserved |
| **Needs precise value** | Yes | Approximate — it settles *near* the target, never exactly on a schedule |
| **Needs velocity** | No | Yes — the reason it exists |
| **Cost** | Runs on the compositor with no JS | Runs an integrator per frame, usually in JS |

**Use an eased duration for presentation and disclosure.** A tooltip, a panel, a fade, a reveal: the element goes from state A to state B, the end value is known, and nobody is going to drag it.

**Use a spring for interruption-prone, physical motion.** A drag release, a bottom sheet settling after a swipe, a card that snaps back when it fails a threshold, an element that follows a pointer and then continues. The spring is not chosen for its look — it is chosen because the target keeps changing.

The practical consequence: if you find yourself writing a spring for a hover effect, you are paying for a velocity you will never have. If you find yourself writing a `cubic-bezier` for a drag release, you are about to discard the velocity the user just gave you.

## 5. The duration numbers

Bands from `references/animation-principles.md` §5, made concrete. These are the outer bounds; the design system's tokens are the values to use.

| Motion | Duration | Easing |
|---|---|---|
| Press feedback, active state | 80–100ms | ease-out |
| Checkbox / toggle / radio state | 100–150ms | ease-out |
| Colour or background change | 100–150ms | linear or ease-out |
| Tooltip | 120–180ms | ease-out |
| Dropdown / menu / popover | 150–250ms | emphasised ease-out |
| Card or list-item entrance | 150–250ms | ease-out |
| Modal / sheet enter | 200–300ms | emphasised ease-out |
| Modal / sheet exit | 150–250ms | emphasised ease-in |
| Full-page or route transition | 250–400ms | ease-in-out |
| Layout / shared-element transition | 250–400ms | ease-in-out |

Three rules that hold across all of them:

**Shorter for exits than entrances.** The entrance is carrying information and the user is waiting for it. The exit is the user leaving, and they have already decided. An exit longer than its entrance feels like an obligation.

**Composite-only properties tolerate slightly longer durations than layout-forcing ones**, because a composite animation holds its frame rate without competing with anything. That is a reason to be *stricter* about layout-forcing durations, not more permissive about the ones you should not have used.

**Measure the total, not the per-property number.** Three properties each transitioning at 200ms in sequence — because of delays — is a 600ms interaction. Sum the delays, not just the longest duration.

## 6. Mobile and desktop

Mobile and desktop do not get the same numbers.

- **Desktop**: slightly faster. The pointer is precise, the target is small, and the user is in a fast input loop. Prefer the low end of each band.
- **Mobile**: slightly slower — add roughly 30–50ms to the same band — for two reasons. Travel distances are larger in proportion to the screen, and the finger is less precise, so the eye needs a fraction more time to follow the movement. A full-screen sheet is also covering content the user was reading, and the motion has to let them reorient.
- **Touch**: any motion that a finger is resting on must not be long, because the finger is already part of the interaction and drag-driven motion should be handed to a spring, not to a duration.

This is an adjustment of the band, not a different band. A tooltip is still a tooltip. When in doubt, err shorter on desktop and err shorter still on anything that responds to a repeated input.

## 7. Do not animate what you can transition

A keyframe animation and a transition are not interchangeable, and choosing the wrong one makes the motion harder to interrupt, harder to disable, and harder to reason about.

A **transition** is bound to a state change. It is interruptible by construction: if the state changes again before it finishes, the transition reverses from its current computed value. It needs no lifecycle, no cleanup, no naming, and no JS.

A **keyframe animation** is a named sequence playing on its own clock. It cannot be interrupted by changing state — calling `animate` again restarts it, and the element keeps moving to the end of the sequence regardless. It has to be cancelled, removed, or overridden, and it persists its final value if `fill-mode` says so (see `references/css-keyframes.md` §7).

```css
/* Transition: bound to the state, interruptible, nothing to clean up */
.panel { transition: transform 200ms cubic-bezier(0.32, 0.72, 0, 1); }
.panel[data-open="true"] { transform: none; }
.panel { transform: translateY(12px); }

/* Keyframes: the same static state change, now unstoppable and in need of cleanup */
.panel[data-open="true"] { animation: open 200ms cubic-bezier(0.32, 0.72, 0, 1) forwards; }
@keyframes open { from { transform: translateY(12px); } to { transform: none; } }
```

Reach for `@keyframes` when the motion is genuinely a sequence — a multi-stage entrance, a stagger, a loop, a stepped indicator — not because `animation` felt like the more "animation-shaped" property.

## 8. Stagger

Stagger delays each item in a list by a fixed increment so they arrive one after another. It is the most over-used motion technique in interface work.

**When it helps:** a list of several items entering together, where the stagger lets the user see the individual items rather than a block that appeared. The limit is roughly when comprehension is genuinely aided by seeing the items separately — small menus (≤5 items), a short notification stack, a set of chips.

**Why it usually hurts:** the delay is additive. Five items at an 80ms stagger is 400ms before the last one lands, and 320ms before the user can read the last item. The user reads the first item immediately and then waits for the rest, during which they could have been acting.

**The rules:**

- **Cap the total.** Stagger delay × item count should not exceed roughly 150–200ms. Beyond that the user is waiting for motion instead of content.
- **Never stagger on exit.** Exit is the user leaving; delaying it by five items is punishing them for leaving.
- **Never stagger anything the user re-triggers rapidly.** A filter result that staggers on every keystroke is unstoppable motion on a high-frequency interaction.
- **Prefer a shared curve over a stagger when the goal is a block appearing.** One transition on the container, if the container animates at all, is usually better.

```css
/* Bad: 6 items × 90ms = 540ms before the last row is readable */
.item { animation: rise 200ms ease-out both; }
.item:nth-child(1) { animation-delay: 0ms; }
.item:nth-child(2) { animation-delay: 90ms; }
/* ... through :nth-child(6) at 450ms */

/* Better: the container appears once; the content is not delayed by it */
.list { transition: opacity 120ms ease-out; }
.list[data-loaded="true"] { opacity: 1; }
```

If a stagger is genuinely right, implement it with `animation-delay` on a shared keyframe (CSS) or with `delayChildren`/`staggerChildren` on variants (Motion) — not with per-element JS timers, which couple every item to a manual schedule.

## Failure modes

- **`ease` used because it was the default**, on every transition in the codebase, producing an interface that feels uniform and mechanical.
- **`linear` on positional motion**, resulting in a jump at the start and a dead stop at the end.
- **An exit curve that decelerates**, so the element appears to hover on its way out.
- **A duration outside the band its purpose requires** — a 600ms page transition, a 400ms toggle.
- **Durations not derived from tokens**, so the same interaction has three durations in three files.
- **Delays summed rather than totalled**, producing a sequence that is far longer than any single number in it.
- **A keyframe animation used for a static state change**, which then cannot be interrupted by state and has to be manually cancelled.
- **A stagger with no cap on total delay**, delaying the last item by hundreds of milliseconds.
- **Stagger on exit**, or on an interaction the user repeats quickly.
- **A spring with a bounce on a hover state**, paying for physics that has nothing to be physical about.