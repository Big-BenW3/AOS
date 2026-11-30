# Animation Principles

The rules in this skill are not taste. Each one exists because of how people perceive change, where they expect things to be, and how long they will wait for something before assuming it broke. This document gives the reasoning behind the rules so that applying them to an unfamiliar case is a judgement rather than a lookup.

The entry framework — the purpose test, the vocabulary, and the decision order — is in `references/core.md`.

## 1. Motion is orientation

A person builds a spatial model of an interface continuously and unconsciously. They know where the menu is, where the settings panel came from, and which card a detail view expanded out of. When a state change happens instantly, that model is invalidated and must be rebuilt from scratch: the user has to re-read the screen to work out what happened.

Motion preserves the model. If a menu slides down from the button that opened it, the user does not need to re-read anything — the change is continuous with what they already knew.

```css
/* Orient: the menu comes from the button that opened it */
.menu {
  transform-origin: top left;
  transform: scale(0.96) translateY(-8px);
  opacity: 0;
  transition: transform 160ms cubic-bezier(0.32, 0.72, 0, 1),
              opacity 120ms ease-out;
}
.menu[data-open="true"] { transform: none; opacity: 1; }
```

Scale from `transform-origin` plus a small translate reads as "emerging from that corner." A 200px fade-in with no position change reads as "appeared from nowhere," which forces the re-read motion was supposed to prevent.

**Direction carries the meaning.** A panel that opens from the right and closes to the right is two states of one object. A panel that opens from the right and closes to the left is two objects, and the user will think one was replaced.

## 2. Motion is explanation

Some changes cannot be read from their end state. If a list reorders, or an item is removed, or a confirmation replaces a form, the end state does not tell the user what moved or what was lost.

- A deleted row that fades out and lets the rows below slide up tells the user which item left and that nothing else moved.
- A deleted row that vanishes instantly leaves the user counting rows to work out what happened, or worse, not noticing that something was deleted.
- A reordered list that animates position shows the user *why* it reordered — which item overtook which.

This is why exit animation is mandatory for anything the user might otherwise miss. It is also why an exit must actually complete and unmount: a row that fades to `opacity: 0` and stays in the DOM is a row that still occupies a grid cell, still shifts under the keyboard, and still confuses screen readers. See `references/framer-motion.md` on presence primitives.

```tsx
// The exit explains the removal; the delay defers unmount until it finishes.
<AnimatePresence>
  {rows.map((row) => (
    <motion.tr
      key={row.id}
      exit={{ opacity: 0, height: 0 }}
      transition={{ duration: 0.18, ease: [0.4, 0, 1, 1] }}
    />
  ))}
</AnimatePresence>
```

## 3. Motion is confirmation

Input without feedback is the single most common source of repeated clicks, duplicate submissions, and support tickets. The user presses, nothing changes visibly for 300ms, so they press again — and now there are two.

The confirmation motion must therefore be the fastest motion in the interface. It is standing directly between the user and their next action, and every millisecond of it is a millisecond of uncertainty.

```css
.button:active { transform: scale(0.97); }
.button { transition: transform 90ms ease-out; }
```

Ninety milliseconds is below the threshold of conscious perception but above the threshold of *feeling* unresponsive. It does not explain anything, so it does not need to be watched; it only needs to land.

**Anything the user might repeat deserves confirmation.** A save, a toggle, a submit, a swipe-to-action, a drag that commits. If the action's real effect is asynchronous, confirm the *input* immediately with motion and show progress separately — do not hold the press feedback until the network responds. See `skills/design/references/interaction-design.md` §6.

## 4. Motion is physicality

Physical interfaces have weight. They accelerate before they reach speed, they overshoot and settle, they resist and give. Motion that reproduces even a fraction of that behaviour makes an interface feel like an object rather than a projection of a database.

Three properties of real motion, and how they are used:

| Physical property | In the interface | Mechanism |
|---|---|---|
| **Weight** | A heavy sheet or a large modal moves more deliberately than a small badge | Duration and curve slope, or spring mass |
| **Inertia** | A dragged element keeps moving in the direction it was thrown | Velocity handoff from gesture into release |
| **Resistance** | Dragging past a constraint decelerates and springs back | Elastic constraints (`dragElastic`) |

This is the purpose that justifies springs over eased durations. A duration-based animation can imitate weight, but it cannot imitate inertia, because inertia depends on the velocity the object arrived with — and that velocity is a runtime value, not a number in the stylesheet. See `references/spring-physics.md`.

```tsx
transition={{ type: "spring", stiffness: 400, damping: 32 }}
```

Physicality is also the purpose that is most often faked and most often wrong. A `bounce` that is not driven by real velocity looks like a malfunction, not like a physical object. Only give an element inertia if you can hand off the velocity it actually had.

## 5. The four timing bands

Durations are not a continuous scale. They are four bands, and picking the wrong band is the error — the exact value inside the band matters far less.

| Band | Range | For | Why |
|---|---|---|---|
| **Micro** | < 100ms | Press feedback, state toggles, colour changes | Below conscious perception; keeps up with rapid input |
| **Transition** | 150–250ms | Menus, tooltips, panels, cards entering a view | Long enough to track the movement, short enough not to wait |
| **Large / complex** | 300–500ms | Full-screen sheets, route transitions, layout changes | Carries more spatial information; the user is watching, not acting |
| **Never** | — | Anything interruptible, above the band its purpose requires | A 500ms menu is 500ms of user waiting, every time |

**Never longer than the band requires.** Interruptible motion must be short, because the user will interrupt it — by clicking the toggle again, by pressing Escape, by clicking somewhere else. If the animation is 500ms and the user's patience is 200ms, the second click is already spent before the first animation has finished responding.

**Duration is relative to distance and size.** A large element travelling a long distance needs more time than a small element travelling a short distance to feel equally fast. A 24px badge and a 400px sheet should not share a duration. The bands above are the outer bounds, not a shared constant.

Tokens, not literals: `--motion-fast`, `--motion-normal`, `--motion-slow` per `skills/design/references/design-systems.md` §2. If a project has motion tokens, use them and do not add a third duration next to the two that exist.

## 6. Motion that orients and motion that decorates

Both pass the "it moves" test. Only one survives the purpose test.

| Orients / explains / confirms / has weight | Decorates |
|---|---|
| Comes from the element that triggered it | Appears from the centre of nowhere |
| Duration matches the size of the change | Uniform duration for a toast and a route change |
| Stops where the user's mental model expects | Overshoots on a state the user reads as binary |
| Exit mirrors entrance | Entrance exists, exit is instant |
| Can be interrupted and lands sensibly | Plays to completion regardless of input |
| Removed under reduced motion | Reduced by speeding it up |

A quick field test: watch the interface with your eyes on the *destination*, not on the moving element. If you can tell what changed without following the movement, the motion is doing real work. If you had to watch the movement to understand the interface, the motion was the content — which means it was decoration wearing the costume of an explanation.

## 7. When not to animate

Animate by exception, not by default. These cases do not get motion:

**Keyboard-driven actions.** A user pressing keys is in a fast, repetitive loop and is not looking at the surface to be entertained. `Cmd+K`, arrow keys through a list, Tab between fields, typing that filters a list: the feedback is the result, immediately. Animation here adds latency to every keystroke.

**High-frequency interactions.** A stepper clicked five times, a slider dragged continuously, a set of toggles flipped in sequence. Motion that has not finished before the next input arrives is pure latency, and it will visibly lag behind the input.

```tsx
// The input is repeated and fast. Respond instantly; animate nothing.
onValueChange={(v) => setQuantity(v)}
```

**Data the user reads repeatedly.** A table, a chart, a status that updates on a poll. If the value changes twice a minute, an animation between values makes the number harder to read, not easier, and produces motion that the user has already stopped noticing.

**Anything that delays the actual task.** The user came to send the message, not to watch it send. If the motion sits on the critical path — before the next input is accepted, before the content is visible, before the result is readable — it is a cost, not a feature.

**Presentational repetition with no state change.** An infinite pulse, a shimmer, a floating logo. None of the four purposes apply, and it competes for the attention the interface needs for real changes.

## 8. The "motion everywhere" anti-pattern

The failure compounds quietly. One entrance animation is added because it looks nice. Then a second, for the next screen. Then hover states, then skeletons, then a loading spinner that spins while a crossfade plays while the header slides in. Each addition was individually defensible. The result is an interface where everything is moving and therefore nothing is.

Three costs, all real:

1. **Attention is a fixed resource and motion consumes it.** When four things animate, the user's gaze has no anchor, and the one change that mattered — the error message, the new row — is competing with three that did not.
2. **Time is spent repeatedly.** A user who performs an action forty times a day has watched that 300ms entrance forty times. Forty × 300ms is twelve seconds of waiting per day, per animation, for information the user no longer needs after the third viewing.
3. **Every animation is a maintenance and a frame-budget liability.** Each one is code to keep, a reduced-motion case to handle, and a property that can force layout on a slower device.

The discipline: **name the motion you are adding, and the purpose it serves.** If it is not in the four categories, delete it and ship the instant state change. An interface that moves only where movement means something reads as fast, precise, and confident. An interface that moves everywhere reads as slow no matter what its frame rate is.

## Failure modes

- **Motion that decorates but is described as explaining.** "It draws the eye to the new card" — when the card was already the only change on screen.
- **Uniform duration across scales** — a toast, a modal, and a page transition all at 250ms.
- **Direction left to the default.** A bottom sheet that animates from the centre, a dropdown that fades rather than emerging from its trigger.
- **A confirmation animation long enough to be watched** (200ms+), or none at all.
- **A spring with `bounce` on something that was never dragged** — fake physicality.
- **Entrance animation on a keyboard-driven flow**, adding latency to every key press.
- **An infinite decorative animation** on a page with real content.
- **Exit that fades opacity without unmounting**, leaving a DOM node that occupies space and confuses assistive technology.
- **A second purpose bolted on.** The entrance was for orientation; the stagger was added for delight; now neither works.