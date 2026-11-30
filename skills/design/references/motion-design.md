# Motion Design

Motion is part of the design language, not a finishing pass. It orients the user, explains what changed, and gives an interaction its physical feel. This document decides **that** motion exists, what it communicates in the design vocabulary, its duration and easing **tokens**, and how it choreographs. The technique — which mechanism, which curve value, the frame budget — belongs to `skills/animations/`.

Reference: https://motion.dev/ · https://developer.mozilla.org/en-US/docs/Web/CSS/CSS_transitions

## 1. The governing rule

> **Every motion has a purpose: orient, explain, confirm, or give physicality. Motion without one of those four is decoration, and decoration is the first thing removed when a screen is busy.**

`skills/animations/SKILL.md` §3 is the engineering authority on purpose; this document is the design vocabulary that purpose is expressed in. The two are not interchangeable: this file decides that a sheet's entrance should read as *arriving and settling*; `skills/animations/references/easing-and-timing.md` decides the curve is `cubic-bezier(0.32, 0.72, 0, 1)`.

## 2. Motion tokens

Motion is a token set, exactly like colour and space. Three durations and two curves cover an entire product; anything outside them is a decision to justify.

```css
:root {
  /* Durations — three, with a visible gap between them */
  --duration-fast:   120ms;   /* feedback on a direct action: hover, press, toggle, checkbox */
  --duration-normal: 200ms;   /* entrances and exits: popover, tooltip, dropdown, toast */
  --duration-slow:   320ms;   /* large movement: sheet, page transition, layout change */

  /* Curves — an entrance/exit pair and a movement curve */
  --ease-out:      cubic-bezier(0.32, 0.72, 0, 1);   /* emphasised ease-out: most entrances */
  --ease-in:       cubic-bezier(0.4, 0, 1, 1);       /* emphasised ease-in: most exits */
  --ease-in-out:   cubic-bezier(0.4, 0, 0.2, 1);     /* on-screen repositioning */

  /* Stagger — one value, used rarely */
  --stagger-item: 40ms;
}
```

The mapping, and why each band exists:

| Duration | Because |
|---|---|
| **120 ms fast** | Feedback on an action the user just took must land inside their perception of "immediate." Anything longer reads as lag |
| **200 ms normal** | Long enough to perceive as a transition, short enough that the user does not wait for it |
| **320 ms slow** | Only for large surfaces that travel a distance. A 500 ms menu opening is 500 ms of user waiting |
| **Never > 400 ms** for anything interruptible | The user's patience for something they can interrupt is bounded by the interaction, not by the design |

**Two curves, not eight.** Establish an entrance curve, an exit curve, and a movement curve, then use them. A seventh curve per component is the easing equivalent of a seventh brand colour (`skills/animations/references/easing-and-timing.md` §2).

The exit curve is **not** the entrance curve reversed in time — reversing `cubic-bezier(0.32, 0.72, 0, 1)` produces `cubic-bezier(1, 0, 0.28, 0.72)`, which overshoots and reads as elastic rather than departing. Use the accelerating curve.

## 3. What motion communicates

Each of the four purposes has a signature, and the signature is what the user reads.

| Purpose | What it answers | Signature |
|---|---|---|
| **Orient** | "Where did that come from?" | Origin matches the trigger — a menu drops from its button; a sheet slides from the edge it is anchored to |
| **Explain** | "What changed, and what is it now?" | The element that changed moves, and the rest holds still |
| **Confirm** | "Did my action work?" | Immediate, short, and at the point of action — a press state, a check, a row flash |
| **Give physicality** | "This behaves like a real object" | Springs, momentum, and velocity carry-over on gesture-driven motion |

**Direction carries meaning.** Something that enters from the bottom is arriving from below (a notification, a toast). Something entering from the top is a system-level surface (a banner, a dropdown). Something that expands in place is a disclosure. Motion that moves in a direction the element did not come from contradicts the explanation it is supposed to give.

```css
/* Bad: a dropdown that fades and scales from the centre. It communicates nothing
   about where it came from or what it is attached to. */
.dropdown { opacity: 0; transform: scale(0.95); }

/* Good: origin matches the trigger. The menu is visibly the button's menu. */
.dropdown { opacity: 0; transform: translateY(-6px) scale(0.98); transform-origin: top; }
.dropdown[data-open="true"] { opacity: 1; transform: none; }
```

## 4. Choreography: what moves, and what stays still

> **The element that changed moves. Everything else holds still.** Motion is attention, and attention spent on the wrong element is spent on the wrong thing.

Three rules:

1. **One moving thing per state change.** Two elements moving simultaneously is a race, and the user cannot tell which one is the response to their action.
2. **The trigger holds still.** If a button animates while its dropdown also animates, neither reads as the cause of the other.
3. **Containers hold still while their contents reorganise.** A grid reordering its items should animate the items between their positions, not the grid's own edges (`skills/animations/references/easing-and-timing.md` §7).

```css
/* Bad: the whole card lifts and shifts when a child toggles. The card did not change. */
.card { transition: transform var(--duration-normal) var(--ease-in-out); }
.card[data-expanded="true"] { transform: translateY(-4px); }

/* Good: the disclosure moves; the surface is inert. */
.disclosure__panel {
  display: grid;
  grid-template-rows: 0fr;
  transition: grid-template-rows var(--duration-normal) var(--ease-out);
}
.disclosure[data-expanded="true"] .disclosure__panel { grid-template-rows: 1fr; }
.disclosure__panel > * { overflow: hidden; }
```

That `grid-template-rows: 0fr → 1fr` transition is the modern way to animate a height that is not known in advance, and it avoids the `height: auto` transition that does not work. Verify browser support for the target; version-dependent.

### 4.1 Stagger

Stagger delays a list's items by `--stagger-item` each, so the list reads as a sequence rather than a block appearing. Use it only where the sequence aids comprehension — a list of results, a stage of steps, a set of chips.

```css
/* Stagger on a list entrance, capped so a long list does not take forever */
.list > * { animation: item-in var(--duration-normal) var(--ease-out) backwards; }
.list > *:nth-child(1) { animation-delay: 0ms; }
.list > *:nth-child(2) { animation-delay: var(--stagger-item); }
.list > *:nth-child(3) { animation-delay: calc(var(--stagger-item) * 2); }
/* ... and so on, or generated with a custom property */
```

**Cap the total.** A 20-item list at 40 ms per item is 800 ms before the last one arrives, which is 800 ms of the user waiting for content they can already see. Cap at 5–6 items, or drop to a simultaneous entrance beyond that.

### 4.2 Layout change

When content moves because other content appeared, the user must be able to follow what moved. Two techniques:

- **Shared-element / FLIP** — the element that persisted moves from its old position to its new one, so identity is preserved.
- **View Transitions** (`document.startViewTransition`) for cross-document and route-level transitions, where the whole viewport changes.

Never animate a container's `height`, `width`, `top`, `left`, `margin`, or `padding` — all force layout on every frame (`skills/animations/SKILL.md` §3).

## 5. Entrance and exit as designed states

> **Every animated entrance has a designed exit. An element that appears must have a defined way to leave.**

An exit is not `display: none` on a timer. It is a designed state with its own duration and curve, and it must actually unmount.

```tsx
import { AnimatePresence, motion } from "motion/react";

// The element is removed from the DOM only after the exit completes.
<AnimatePresence>
  {open && (
    <motion.div
      key="toast"
      initial={{ opacity: 0, y: -8 }}
      animate={{ opacity: 1, y: 0 }}
      exit={{ opacity: 0, y: -8, transition: { duration: 0.15, ease: [0.4, 0, 1, 1] } }}
    />
  )}
</AnimatePresence>
```

Three rules:

- **The exit curve is the accelerating one, and it is shorter than or equal to the entrance.** Something leaving takes slightly less time than something arriving — it is not the main event.
- **The exit duration is the component's, not the animation library's default.** Name the token.
- **Interrupt motion immediately.** A user who clicks twice must see the second click respond now, not wait for the first animation (`skills/animations/SKILL.md` §3, rule 5).

## 6. Loading and progress states

Motion on a loading state is feedback, and it is the most commonly over-animated surface in a product.

| State | Treatment |
|---|---|
| **Skeleton placeholder** | A subtle opacity pulse at `--duration-slow` (2 s loop), or a shimmer. **No movement across the page** — it competes with content |
| **Spinner** | Only when the wait is unbounded. Give it an accessible name (`aria-label="Loading invoices"`) and reserve its exact dimensions |
| **Progress bar** | When progress is known. Never a fake progress bar — it is a lie the user will catch |
| **Button pending** | An inline indicator inside the button, keeping its width. **Never a spinner that replaces the label and changes the button's width** |

```css
/* Bad: a full-width skeleton that shifts and a spinner that changes the layout */
.skeleton { animation: pulse 1.5s infinite; height: 12px; }
.is-loading .submit { width: 32px; }   /* the button collapses and the page shifts */

/* Good: a reserved, quiet placeholder and a width-stable button */
.skeleton {
  block-size: 12px;                    /* the real component's dimensions */
  border-radius: var(--radius-sm);
  background: var(--color-surface-sunken);
}
.submit[data-pending="true"] { min-width: 8rem; }   /* width held; a spinner shares it with the label */
```

Reserve the dimensions before the content arrives — that is where motion design and CLS meet (`performance.md` §3).

## 7. Reduced motion is a designed alternative

`prefers-reduced-motion` is honoured by **removing the movement, not by making it faster** (`skills/animations/references/reduced-motion.md`).

```css
/* Bad: a fast version of the same motion. The user asked for no movement. */
@media (prefers-reduced-motion: reduce) {
  .panel { transition-duration: 50ms; }
}

/* Good: the movement is removed; the state change is instant */
@media (prefers-reduced-motion: reduce) {
  .panel { transition-duration: 1ms; }        /* 1ms, not 0 — transitionend still fires */
  .sheet { animation: none; }
  .auto-carousel { animation-play-state: paused; }
}
```

Three implementation rules:

- **`1ms`, not `0ms`.** A `0ms` duration does not fire `transitionend`, and any handler waiting on it never runs.
- **Opacity crossfades are usually acceptable.** Fading is not movement; sliding and scaling are.
- **Auto-playing motion is the thing reduced-motion users most need removed** — carousels, marquees, looping video, parallax. Pause it, do not shorten it.

Reduced motion is also the cheapest performance optimisation available (`performance.md` §7) — a design decision and a performance decision that point the same way.

## 8. How motion ties to `skills/animations/`

| Decision | Owner |
|---|---|
| **That** motion exists, and what it communicates | **This document** |
| The duration and easing **tokens** | **This document** |
| The choreography — what moves, what stays | **This document** |
| The mechanism — CSS transition, keyframes, spring, WAAPI, view transitions, library | `skills/animations/SKILL.md` §5 |
| The property choice and its frame-rate cost | `skills/animations/references/performance.md` |
| Interruption and exit mechanics | `skills/animations/references/spring-physics.md`, `framer-motion.md` |
| Reduced-motion implementation | `skills/animations/references/reduced-motion.md` |
| Where motion hooks into React's lifecycle (`AnimatePresence`, `useTransition`) | `skills/frontend/references/react.md` §11 |

**Never choose an animation library in a design document.** The design specifies intent and tokens; `skills/animations/` selects the mechanism, and every library must justify itself against what the platform provides natively.

## 9. Review checklist

- [ ] Every motion serves one of: orient, explain, confirm, give physicality.
- [ ] Durations and curves come from the token set; nothing is a library default.
- [ ] No interruptible motion exceeds 400 ms.
- [ ] The entrance/exit pair is matched: decelerating in, accelerating out.
- [ ] Origin matches the trigger.
- [ ] One moving thing per state change; the trigger holds still.
- [ ] Every entrance has a designed exit that actually unmounts.
- [ ] No layout-forcing property is animated (`transform`/`opacity` only).
- [ ] Stagger is capped, and absent where it does not aid comprehension.
- [ ] Loading states reserve their dimensions and do not shift the layout.
- [ ] Buttons hold their width while pending.
- [ ] Reduced motion removes the movement, at `1ms`, and pauses auto-playing motion.
- [ ] The mechanism was chosen by `skills/animations/`, not here.

## 10. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/DELIVERY-STANDARDS.md` | §4 — the states, including the animated ones, captured as evidence |
| `skills/animations/SKILL.md` | §3 purpose, §5 mechanism selection — the engineering authority |
| `skills/animations/references/easing-and-timing.md` | The curve families and the duration numbers behind these tokens |
| `skills/animations/references/reduced-motion.md` | The preference implemented correctly |
| `skills/animations/references/performance.md` | The frame budget and property costs |
| `skills/design/references/visual-hierarchy.md` | Where motion fits into emphasis — attention spent deliberately |
| `skills/design/references/interaction-design.md` | §6 motion as feedback, and the timing of a loading state |
| `skills/design/references/design-systems.md` | §2 motion duration tokens in the token layer |
| `skills/frontend/references/performance.md` | §3 layout shift, §8 main thread and yielding |
| `skills/frontend/references/react.md` | §11 concurrent features; where motion meets the render lifecycle |

## 11. Failure modes

- Motion added because an element felt static, with no purpose it serves.
- Library default durations and easings, so the product has eleven different curves.
- A 500 ms menu opening, of which 480 ms is the user waiting.
- The entrance curve used for the exit as well, so the element appears reluctant to leave.
- An entrance animation with no exit; the element vanishes instantly on dismissal.
- A dropdown that fades from the centre, communicating nothing about what it belongs to.
- Two elements moving at once, so the user cannot tell which is the response.
- A stagger over 20 items at 40 ms, delaying content that is already visible.
- A skeleton a different height from the real content, so the shift moved rather than disappeared.
- A submit button that collapses to a spinner and shifts the form.
- Uniform `ease` and uniform durations across the whole interface — the result feels mechanical.
- Reduced motion implemented as a shorter duration instead of a removed one, or as `0ms` so `transitionend` never fires.
- An animation library chosen in the design document, for one transition.