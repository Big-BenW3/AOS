# Spring Physics

A spring is motion driven by an integrator rather than by a duration and a curve. It exists for one reason: **it can be interrupted without restarting**, and it can carry the velocity it already had. Everything else in this document follows from that.

Use this when the motion is interruption-prone or gesture-driven. Use an eased duration (`references/easing-and-timing.md` §4) for presentation and disclosure, where the end value is known and nothing is going to drag it.

## 1. Why springs and durations are different systems

| | Eased duration | Spring |
|---|---|---|
| End time | Fixed — lands exactly at `duration` | Unknown — settles when the physics says |
| Interrupted | Restarts from the current value with a new curve | Re-targets next frame, velocity preserved |
| Velocity | None — the motion has no memory | Native — it is the whole point |
| Precise value | Yes | Approximate; it settles *near* the target |
| Cost | Compositor, no JS | An integrator per frame, usually in JS |

The practical consequences:

- **A spring cannot be summarised as a number.** "The sheet opens with a 300ms spring" is not a statement about anything. It has a config.
- **A duration cannot carry velocity.** A drag release with a `cubic-bezier` discards the speed the user just supplied and starts the exit from rest, which reads as the object being dropped.
- **Interruptibility is the reason to choose the spring**, not the bounce. If nobody will interrupt it, an ease is cheaper and lands predictably.

## 2. Stiffness, damping, mass

The standard spring model is `force = -stiffness × (position - target) - damping × velocity`, integrated with `acceleration = force / mass`.

```ts
type SpringConfig = { stiffness: number; damping: number; mass: number };

// A frame-rate independent semi-implicit Euler integrator.
function stepSpring(
  state: { value: number; velocity: number },
  target: number,
  { stiffness, damping, mass }: SpringConfig,
  dt: number,
): void {
  // Sub-step so the integrator stays stable on long frames
  const steps = Math.max(1, Math.ceil(dt / (1 / 240)));
  const h = dt / steps;

  for (let i = 0; i < steps; i++) {
    const force = -stiffness * (state.value - target) - damping * state.velocity;
    const acceleration = force / mass;
    state.velocity += acceleration * h;
    state.value += state.velocity * h;
  }
}
```

| Parameter | What it changes in feel | Range notes |
|---|---|---|
| **Stiffness** | How hard it is pulled toward the target. Higher = faster, more aggressive | Motion's default is around 100–500 for UI |
| **Damping** | How quickly the motion loses energy. Higher = less overshoot | Below critical → overshoot; at critical → fastest settle without overshoot |
| **Mass** | Inertia. Higher = slower to start and slower to stop, for the same stiffness and damping | The least-used and most-misunderstood parameter; leave it at 1 |

**Mass is a multiplier on inertia, not a magic "heaviness" dial.** Raising mass with stiffness and damping fixed makes the spring slower *and* lazier, which is rarely what "heavy" should mean. For a heavier feel, raise stiffness and damping together so the object moves decisively but travels further.

## 3. Under-, over-, and critically damped

The damping ratio is `ζ = damping / (2 × sqrt(stiffness × mass))`.

| Damping ratio | Behaviour | When it is right |
|---|---|---|
| `ζ < 1` — under-damped | Overshoots, then oscillates back, settling | A playful snap; a drag release with a bounce |
| `ζ = 1` — critically damped | Fastest approach **with no overshoot** | **The default target for UI** |
| `ζ > 1` — over-damped | Slow approach, no overshoot, no oscillation | Feels sluggish; use only for very large mass |

**Critically damped is usually the target.** It reaches the value as fast as physics permits without overshooting, so it never reads as a bounce that was not asked for. Work out the damping for `ζ = 1` and then adjust:

```ts
// Critically damped damping for a given stiffness and mass
const criticalDamping = 2 * Math.sqrt(stiffness * mass);
```

With Motion (`references/framer-motion.md`), the spring transition takes `stiffness`, `damping`, and `mass` directly, plus `bounce` as an alternative shorthand. `bounce: 0` is critically damped:

```tsx
transition={{ type: "spring", stiffness: 400, damping: 30 }}  // slightly under-damped, settles
transition={{ type: "spring", bounce: 0.4 }}                 // the same idea, expressed as bounce
```

`bounce` and `stiffness`/`damping` are two ways to configure the same system — **do not set all of them**, they conflict.

## 4. Velocity handoff from a gesture

The reason the spring exists. A gesture produces a velocity; the release animation must start with that velocity, not from rest.

```tsx
import { motion, useMotionValue, useSpring, useTransform } from "motion/react";

function Draggable() {
  const x = useMotionValue(0);
  // useSpring attaches to the motion value and carries its velocity on release
  const springX = useSpring(x, { stiffness: 500, damping: 40, mass: 1 });

  return (
    <motion.div
      drag="x"
      dragConstraints={{ left: -200, right: 200 }}
      dragElastic={0.2}
      style={{ x: springX }}
      onDragEnd={() => x.set(0)}        // spring back, with the release velocity preserved
    />
  );
}
```

Without `useSpring`, `onDragEnd` would start a new animation from velocity zero — the object stops dead, then moves. **That stop-then-go is the fingerprint of a missing velocity handoff.**

Hand-rolled, the same handoff:

```ts
const state = { value: 0, velocity: 0 };

// During the drag: track the pointer directly, and estimate velocity
let lastX = 0;
function onPointerMove(e: PointerEvent) {
  const now = performance.now();
  const dt = Math.max(1, now - lastTime) / 1000;
  state.velocity = (e.clientX - lastX) / dt;      // px per second
  lastX = e.clientX;
  lastTime = now;
  state.value = e.clientX - startX;
}

// On release: stop tracking, let the integrator run toward the target
function onPointerUp() {
  // the loop below takes over with state.velocity already populated
}
```

Velocity estimation needs a window, not a single frame — a noisy single-frame delta produces a violent release velocity. Average over the last 50–100ms, or use the framework's own velocity tracking (`info.velocity` in Motion's `onDragEnd`).

## 5. Rest state and settling

A spring never reaches its target exactly, so it must be declared settled.

```ts
function isSettled(state: { value: number; velocity: number }, target: number) {
  return Math.abs(state.value - target) < 0.01 && Math.abs(state.velocity) < 0.01;
}

// In the loop: once settled, stop the loop and snap to the target
if (isSettled(state, target)) {
  state.value = target;
  state.velocity = 0;
  stopLoop();                       // otherwise the integrator runs forever
}
```

- **The epsilon must be smaller than a visible pixel at the render resolution**, or the object visibly stops short.
- **Snap to the target on settling**, or the value drifts a fraction off and never exactly matches.
- **Stop the loop when settled.** An integrator that runs forever is a frame-budget leak, and on an on-demand render path it is the difference between rendering and idling.
- **Rest position is the resting state of the object**, not a spring property. A spring to `0` and a spring to the element's natural position are the same system with different targets.

## 6. Why a spring is interruptible by construction

An eased duration encodes a start, an end, and a clock. Changing the target mid-flight means starting a new animation from wherever it happens to be, with a new curve — and if you do that badly, the motion visibly changes character mid-flight.

A spring has no start, no end, and no clock. It has a current position, a current velocity, and a target. **Change the target and the next integration step handles it.** There is no special case for "the user changed their mind mid-animation," because that is the normal operating mode.

This is why the spring is the right mechanism for anything the user can re-trigger: a bottom sheet, a drag release, a snap-back past a threshold, a card that follows a pointer and then continues.

```ts
// The interrupt is nothing more than changing a number.
function onDragMove(e) { target.value = clamp(e.clientX, min, max); }
function onDragEnd()    { target.value = 0; }   // spring home; velocity is preserved automatically
```

## 7. When a spring is wrong

- **A presentational reveal.** A tooltip, a dropdown, a static panel fade: nothing is going to interrupt it, nothing has velocity, and the end time is known. An ease is cheaper and lands predictably.
- **Anything that must land on a precise value.** A spring settles near the target; a measurement readout, an alignment, a scroll position must be exact. Use a duration.
- **Anything that must finish by a known time.** A transition coordinated with a network response, a scheduled state change. A spring's duration is a property of its config and its start velocity, not a guarantee.
- **A hover state.** There is no velocity in a hover, and a spring on a hover pays for physics and produces a wobble on a motion the user did not initiate.
- **A bounce that was not earned.** `bounce` on an element the user never dragged reads as a malfunction, not as weight (`references/animation-principles.md` §4).

## 8. A configurable spring in a real framework idiom

The complete motion value, in Motion's React API — the configurable case, with the target driven by state:

```tsx
import { motion, useMotionValue, useSpring, useTransform } from "motion/react";
import { useState } from "react";

const CONFIG = { stiffness: 420, damping: 32, mass: 1 };   // the two numbers you tune

export function SnapPanel({ open }: { open: boolean }) {
  const x = useMotionValue(open ? 0 : 100);
  const springX = useSpring(x, CONFIG);
  const opacity = useTransform(springX, [0, 100], [1, 0]);

  x.set(open ? 0 : 100);         // the interrupt: any change of `open`, mid-flight, is handled

  return (
    <motion.aside style={{ x: springX, opacity }} aria-hidden={!open}>
      Panel content
    </motion.aside>
  );
}
```

The same thing without a library, as a hook, so the mechanism is legible:

```ts
function useSpringValue(target: number, config = { stiffness: 400, damping: 40, mass: 1 }) {
  const ref = useRef({ value: target, velocity: 0 });
  const [rendered, setRendered] = useState(target);

  useEffect(() => {
    let raf = 0;
    let last = performance.now();

    const tick = (now: number) => {
      const dt = Math.min((now - last) / 1000, 0.1);
      last = now;
      stepSpring(ref.current, target, config, dt);

      if (isSettled(ref.current, target)) {
        ref.current.value = target;
        ref.current.velocity = 0;
        setRendered(target);
        return;                                   // stop: no integrator running at rest
      }
      setRendered(ref.current.value);
      raf = requestAnimationFrame(tick);
    };

    raf = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(raf);
  }, [target, config.stiffness, config.damping, config.mass]);

  return rendered;
}
```

Note what the hook does *not* do: it does not re-render on every frame in a way that cannot be interrupted. Each frame reads the current state, integrates, and returns — a target change during a frame is just the next frame's target.

**A hand-rolled integrator in React state is a per-frame re-render.** Prefer the library's motion values, or write directly to a DOM style in a `useRef`, for anything that runs continuously (`references/performance.md` §6).

## Failure modes

- **A `cubic-bezier` on a drag release**, discarding the velocity the user supplied.
- **A spring on a hover or a tooltip**, paying for physics with nothing to be physical about.
- **`bounce` set on an element nobody dragged**, reading as a malfunction.
- **`stiffness`, `damping`, and `bounce` all set**, which conflict.
- **No settle epsilon**, so the integrator runs forever or the object visibly stops short of the target.
- **No snap to the target on settle**, so the value permanently drifts a fraction off.
- **A fixed timestep integrator fed an unclamped delta**, so a long frame destabilises it (visible as a violent flick).
- **A single-frame velocity estimate**, producing a release animation that is either dead or explosive.
- **Mass raised alone to make something "heavier"**, making it slower and lazier rather than more deliberate.
- **A spring where the end time matters** — a value that must land exactly, or by a known time.
- **A hand-rolled integrator updating React state every frame**, turning every animation frame into a render.