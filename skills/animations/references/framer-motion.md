# Motion (Framer Motion)

Motion is the React animation library: declarative props on `motion.*` components, with presence, layout animation, gesture props, and a spring engine built in. It is the right mechanism for React component transitions — mount and unmount, shared-element layout changes, presence — and the wrong mechanism for a hover effect that CSS handles in one line.

This document assumes you have already decided a library is justified (`skills/product-engineering/references/technology-selection.md` §10) and that the purpose and property decisions are made (`references/core.md` §4). API names below are from the `motion` package; the older `framer-motion` package exposes the same API under that name (**the package was renamed — confirm which one your project installs**).

## 1. `motion.*`

```tsx
import { motion } from "motion/react";

<motion.div
  initial={{ opacity: 0, y: 12 }}
  animate={{ opacity: 1, y: 0 }}
  exit={{ opacity: 0, y: -8 }}
  transition={{ duration: 0.22, ease: [0.32, 0.72, 0, 1] }}
/>
```

`motion.<element>` exists for every HTML and SVG element. `animate` accepts an object of properties, an array of keyframe objects, or the name of a variant.

- **`initial`** — the starting state, applied on mount.
- **`animate`** — the target state. Re-assigning a new object animates from wherever the element is.
- **`transition`** — the per-property config; can be a single object or a map keyed by property name.
- **Style props not in `animate`** are normal CSS and are not animated.

```tsx
transition={{
  default: { duration: 0.2 },
  opacity: { duration: 0.12 },
  y: { type: "spring", stiffness: 400, damping: 30 },
}}
```

Per-property transitions are how a component gets an ease for its fade and a spring for its position in one change.

## 2. Variants and propagation

A variant is a named state object. Defining them on a parent and animating the parent propagates the change to children — **the propagation stops at any child that defines its own `animate`.**

```tsx
const list = {
  hidden: { opacity: 0 },
  show: { opacity: 1, transition: { staggerChildren: 0.05, delayChildren: 0.1 } },
};

const item = {
  hidden: { opacity: 0, y: 16 },
  show: { opacity: 1, y: 0, transition: { duration: 0.22 } },
};

<motion.ul initial="hidden" animate="show" variants={list}>
  {items.map((i) => (
    <motion.li key={i.id} variants={item} />
  ))}
</motion.ul>
```

- **Propagation is the reason variants exist**: one state change on the parent animates the whole subtree.
- **A child without `variants` still inherits the animation** if it has no `animate` prop; a child with its own `animate` prop does not.
- **`staggerChildren` and `delayChildren`** are the stagger. Read `references/easing-and-timing.md` §8 before using them: stagger delay is additive, and the total is what the user waits through.
- **Variants are objects, not functions**, unless you use dynamic variants — `custom` passes a value to every variant function in the subtree.

## 3. `AnimatePresence` — enter and exit

Exit animation requires presence, because React unmounts immediately while the exit needs to play.

```tsx
import { AnimatePresence } from "motion/react";

<AnimatePresence mode="wait">
  {isOpen && (
    <motion.div
      key="panel"
      initial={{ opacity: 0 }}
      animate={{ opacity: 1 }}
      exit={{ opacity: 0 }}
    />
  )}
</AnimatePresence>
```

| `mode` | Behaviour | Use for |
|---|---|---|
| `sync` (default) | The exiting and entering elements both render simultaneously | Most cases; overlapping transitions |
| `wait` | The new element waits for the exit to complete | One-at-a-time swaps where overlap would look wrong |
| `popLayout` | The exiting element is popped out of layout so siblings move immediately | List item removal, where the gap should close at once |

The pitfalls:

- **`mode="wait"` doubles the perceived duration.** The exit plays, then the entrance plays. For anything interruptible, that is a long wait — see `references/easing-and-timing.md` §5.
- **`AnimatePresence` needs a stable `key` per child**, or React reuses a DOM node and the exit never plays.
- **`exit` only fires on unmount**, not on a style change. If the element stays mounted and you animate it away with `animate`, there is no exit.
- **An exit that does not complete still unmounts the element if the parent is removed** — the presence is best-effort, and a parent that unmounts takes its children with it.

## 4. Interruption

Interruption is automatic, and it is the reason to use the library.

- **Changing `animate` mid-animation animates from the current value**, not from the start. The user's second click responds on the first frame after it.
- **A spring transition is re-targeted**, not restarted, so velocity is preserved (`references/spring-physics.md` §6).
- **Removing an element mid-entrance** cancels the entrance and plays the exit from wherever it got to — which is what "responds immediately" means in practice.

## 5. Layout animation

`layout` animates layout changes by measuring the element before and after and animating the delta — the FLIP technique, without writing it.

```tsx
<motion.div layout />                          // animates any layout change this element causes
<motion.div layoutId="card-1" />               // shared element: the same id across components
```

- **`layout` animates position and size changes caused by layout**, not by your `animate` object.
- **`layoutId` is the shared-element transition**: two positions in the tree with the same `layoutId` animate between each other as one mounts and the other unmounts.
- **`layout` forces a layout measurement on the change**, which is a cost — but a one-off measurement per change, not per frame, because the resulting animation is a transform.
- **`layout` distorts children unless they also opt in or you use `layout="position"`.** Scaling a container scales its children; `layout="position"` animates only position and leaves size alone.
- **Layout animation has no CSS equivalent.** This is the case that justifies the library (`references/core.md` §5).

## 6. Motion values: `useMotionValue`, `useSpring`, `useTransform`

Motion values update **outside React's render cycle**. This is what makes them the correct place for any per-frame value.

```tsx
const x = useMotionValue(0);
const opacity = useTransform(x, [-100, 0, 100], [0, 1, 0]);   // mapped range
const springX = useSpring(x, { stiffness: 500, damping: 40 }); // spring attached to x
```

- **`useMotionValue`** — a value you set imperatively (`x.set(...)`, `x.get()`). No re-render.
- **`useSpring`** — a motion value driven by a spring, seeded from the source's velocity on release (`references/spring-physics.md` §4).
- **`useTransform`** — derives one or more values from another, with a mapping range.
- **Never store these in state.** The whole point is that updating them does not re-render (`references/performance.md` §6).
- **`useMotionValue` can be attached to `style`** and the DOM update happens directly.

```tsx
function Tracker() {
  const x = useMotionValue(0);
  return (
    <>
      <motion.div drag="x" style={{ x }} />
      <input type="range" onChange={(e) => x.set(Number(e.target.value))} />
    </>
  );
}
```

## 7. Gesture props

```tsx
<motion.div
  whileHover={{ scale: 1.03 }}
  whileTap={{ scale: 0.97 }}
  whileFocus={{ outlineColor: "#2680eb" }}
  drag
  dragConstraints={{ left: -200, right: 200 }}
  dragElastic={0.2}
  dragMomentum={false}
  onDragStart={() => {}}
  onDrag={(event, info) => {}}
  onDragEnd={(event, info) => {
    if (info.offset.x < -100 || info.velocity.x < -500) dismiss();
  }}
/>
```

- **`whileHover` / `whileTap` / `whileFocus`** are the same as `animate` but bound to the gesture, and they revert automatically when the gesture ends. Interruption is handled.
- **`info.offset`** (total movement) and **`info.velocity`** (px/s) on drag events are the values you need for a release decision (`references/gestures-and-drag.md` §7).
- **`whileFocus` replaces nothing** — a focus ring is a focus ring. Use `:focus-visible` in CSS for the ring's existence, and Motion only for what it animates.
- **Every gesture prop needs a non-gesture equivalent** (`references/gestures-and-drag.md` §10).

## 8. `useReducedMotion`

```tsx
const reduce = useReducedMotion();
<motion.div
  initial={reduce ? false : { opacity: 0, y: 12 }}
  animate={{ opacity: 1, y: 0 }}
  // with initial === false, the element renders at its animate target with no motion
/>
```

- **`useReducedMotion()` returns the live media query state** and re-renders when it changes, unlike a `matchMedia` read at module load.
- **`transition={{ duration: 0 }}` is not the treatment.** Remove the movement, do not shorten it (`references/reduced-motion.md`).
- **`MotionConfig` with `reducedMotion="user"`** applies the preference to every descendant automatically: it disables transform and layout animations while leaving opacity. That is the easiest correct default, and the easiest thing to forget.

```tsx
<MotionConfig reducedMotion="user">
  <App />
</MotionConfig>
```

## 9. The cost

Motion is a dependency. Its costs are specific and worth stating in the handoff:

- **Bundle size.** Motion is one of the larger UI dependencies. `LazyMotion` with `domAnimation` (or `domMax`) features loads the animation engine on demand and renders `m` instead of `motion`:

```tsx
import { LazyMotion, domAnimation, m } from "motion/react";

<LazyMotion features={domAnimation}>
  <m.div animate={{ opacity: 1 }} />
</LazyMotion>;
```

  `m` supports `animate`, `exit`, variants, and gesture props; it does **not** support layout animation or drag. That is a genuine trade, and it is usually the right one.
- **React re-renders.** Avoidable with motion values; unavoidable if you drive everything through `animate` objects bound to state.
- **A second animation library is a permanent tax** (`references/core.md` §5) — Motion plus GSAP in one codebase is two engines, two interruption models, two reduced-motion paths.

## 10. When plain CSS would have been enough

```tsx
// Bad: a hover effect with a library
<motion.button whileHover={{ scale: 1.05 }} transition={{ duration: 0.15 }} />
// Good: the same hover, no dependency, no render
```

```css
.button { transition: transform 150ms cubic-bezier(0.32, 0.72, 0, 1); }
.button:hover { transform: scale(1.05); }
```

Motion is the answer for:

| Requirement | Why Motion |
|---|---|
| An exit that actually completes and unmounts | `AnimatePresence` — CSS cannot defer an unmount |
| A shared-element or layout change | `layout` / `layoutId` — the FLIP technique, native |
| Gesture-driven motion with velocity handoff | `drag` + `useSpring` + `info.velocity` |
| Propagation across a tree | Variants |
| Orchestrated, spring-based sequences | The transition and variants system |

Plain CSS is the answer for: hover, focus, a state-to-state transition, a keyframe loop, a one-shot entrance that can be authored with a base state plus a class. **CSS is the default; Motion is for the four cases above.**

## Failure modes

- **Motion added for a hover effect** that CSS handles with no dependency and no render.
- **`mode="wait"` on an interruptible element**, so exit and entrance serialise into a long wait.
- **No `key` on an AnimatePresence child**, so React reuses the DOM node and the exit never plays.
- **An `exit` defined for an element that never unmounts**, which can never fire.
- **`layout` used without `layout="position"`** on a container, so its children scale.
- **`layoutId` collisions** across unrelated components, producing a transition between the wrong two elements.
- **A `useMotionValue` mirrored into state**, which re-introduces the per-frame re-render the API exists to avoid.
- **`transition={{ duration: 0 }}` as reduced-motion treatment**, which removes the motion by making it zero rather than by removing the movement's meaning.
- **`useReducedMotion()` read once and cached**, so a preference change while the page is open is ignored.
- **No `MotionConfig reducedMotion="user"`**, leaving every descendant to handle the preference individually — and most of them not handling it.
- **GSAP or Anime.js added alongside Motion**, for one component.
- **The full `motion` build used where `m` with `LazyMotion` would do.**