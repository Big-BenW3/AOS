---
name: animations
description: Use when building any motion, transition, gesture, or animation in a web, mobile, or 3D interface — including deciding whether motion should exist at all, choosing the mechanism, picking easing and duration, interrupting it correctly, and animating exit.
---

# Animations

## 1. Skill identity and objective

Motion is not decoration. It orients the user, explains what changed, and gives an interaction its physical feel. This skill governs when to animate, what to animate, with what mechanism, and how it ends.

The objective is not "add motion." The objective is **purposeful, performant motion** — the kind that makes an interface legible rather than the kind that makes it slow.

## 2. Activation conditions

Load when:

- Adding a transition, keyframe, spring, gesture, drag, scroll effect, or entrance
- Choosing between CSS, a JS animation library, or a framework motion primitive
- Something feels janky, choppy, or abrupt
- Deciding whether an element should animate at all
- Respecting `prefers-reduced-motion`
- Animating 3D scenes (cross-reference `skills/3d-development/references/animation.md`)

## 3. Engineering principles

1. **Motion must have a purpose.** Orient, explain, confirm, or give physicality. If none of those apply, it is noise.
2. **Animate transform and opacity, not layout.** `transform` and `opacity` are composite-only and run off the main thread. Animating `width`, `top`, `margin`, or `box-shadow` forces layout and paint on every frame.
3. **Duration is earned.** Fast enough to not delay the user, slow enough to be perceived. Interruptible motion must be short.
4. **Every animation needs an exit.** An element that appears must also have a defined way to leave.
5. **Interruptibility over correctness.** A user who clicks twice must see the second click respond immediately, not wait for the first animation to finish.
6. **Reduced motion is a requirement, not an enhancement.** Honour `prefers-reduced-motion` — usually by removing the movement, not by making it faster.
7. **One mechanism per project.** Do not introduce GSAP, Anime.js, Motion, and Lottie into the same codebase because they are all available.
8. **The simplest mechanism that achieves the purpose.** CSS transitions handle most transitions. Reach for a library only when the sequencing genuinely requires one.

## 4. Domain-specific technical requirements

- **Choice of property** — what is actually being animated, and whether it forces layout, paint, or composite
- **Easing** — the curve, and why this curve rather than the default
- **Duration** — the number, and what it is relative to
- **Origin and direction** — where the element comes from, matching the gesture or spatial context
- **Interruption** — what happens if the user acts mid-animation
- **Exit** — how the element leaves, and that it actually unmounts
- **Reduced motion** — the defined behaviour
- **Performance budget** — that the animation holds its frame rate with the real content, not the placeholder

## 5. Decision-making guidance

The mechanism is a consequence of the requirement, not a preference:

| Requirement | Suitable consideration |
|---|---|
| Simple hover and transition effects | **CSS transitions** |
| React component transitions (mount/unmount, presence) | **Motion** (Framer Motion) |
| Complex coordinated timelines, scrubbing, sequencing | **GSAP** |
| Lightweight property animation | **Anime.js** |
| Designer-created vector animations | **Lottie** |
| 3D scene animation | **Three.js / React Three Fiber** |

These are starting points, not rigid rules. Evaluate the actual complexity and the integration cost. **The question to answer first is not "which library" but "what is the motion for."**

Cross-reference `skills/product-engineering/references/technology-selection.md` §10 — every dependency, including an animation library, must justify its existence against what the platform provides natively.

## 6. Native language/framework capabilities

Before reaching for a library, know what the platform gives you:

- **CSS transitions** — for state-to-state changes with `transition-*`
- **CSS `@keyframes` / `animation-*`** — for named, repeatable sequences
- **CSS `transition-behavior: allow-discrete`** — for animating to/from `display: none`
- **Web Animations API (`element.animate`)** — for imperative, composable animation without a library
- **View Transitions API** — for shared-element and cross-document transitions, increasingly the right answer for page and MPA transitions
- **Scroll-driven animations** (`animation-timeline: view()/scroll()`) — for scroll-linked effects with no JS
- **`prefers-reduced-motion`** — honoured in CSS and in JS

## 7. Recommended implementation patterns

- **State-to-state, hover, focus, expand**: CSS transition on `transform`/`opacity`.
- **Enter/exit of a component**: the framework's presence primitive, so unmount is deferred until the exit completes.
- **Gesture-driven drag** with release physics: a spring, with the velocity handed off from the gesture rather than restarted.
- **Stagger** only where it aids comprehension of a list; otherwise it delays the user.
- **Layout change**: animate a shared element or use a view transition rather than animating position by hand.
- **Springs for interruption-prone, physical motion**; eased durations for presentation and disclosure.

## 8. Anti-patterns

- **Motion everywhere.** If everything moves, nothing directs attention.
- **Animating `height`, `width`, `top`, `left`, `margin`, or `padding`** — forces layout on every frame.
- **Animating `box-shadow` or `filter: blur()`** on large surfaces — paint cost scales with area.
- **Long durations on anything interruptible.** A 500ms menu opening is 500ms of user waiting.
- **Uniform `ease` and uniform durations** across an interface — the result feels mechanical.
- **`linear` easing for UI motion** — real motion is never linear.
- **Entrance animation with no exit.** The element arrives and then vanishes instantly.
- **Animating before the user has perceived the thing it explains.**
- **Motion that cannot be disabled.**
- **A library for one transition.**

## 9. Good and bad examples

### Bad — animating layout, long, uninterruptible

```css
.panel {
  transition: height 400ms ease, box-shadow 400ms ease, margin-top 400ms ease;
}
```

Three layout-forcing properties, a long duration, and a curve that makes the start and end feel sluggish.

### Better — composite-only, short, interruptible

```css
.panel {
  transform: translateY(var(--panel-y, 0));
  opacity: var(--panel-o, 1);
  transition: transform 160ms cubic-bezier(0.32, 0.72, 0, 1),
              opacity 120ms ease-out;
  will-change: transform;          /* only while the transition is active */
}
```

Two composite properties, a curve that starts decisively and settles, and short durations so an interruption lands inside the user's patience.

### Bad — ignoring reduced motion

```tsx
<motion.div animate={{ x: [0, 20, 0] }} transition={{ repeat: Infinity }} />
```

### Better — respecting it

```tsx
const reduce = useReducedMotion();
<motion.div
  animate={reduce ? {} : { x: [0, 20, 0] }}
  transition={reduce ? { duration: 0 } : { repeat: Infinity, duration: 1.6 }}
/>
```

The motion survives for users who want it and disappears for users who have asked it to.

## 10. Performance considerations

- **Composite-only properties**: `transform`, `opacity`, and `filter` (the last is expensive on large areas). Everything else forces layout or paint.
- **`will-change` is a hint, not a switch.** Applying it permanently to many elements creates layers and memory pressure. Apply it for the duration of the motion.
- **Measure with a profiler, not by feel.** If the frame budget is missed, find which property is forcing layout.
- **Motion on GPU-heavy pages competes with the 3D renderer** — cross-reference `skills/3d-development/references/performance.md`.
- **`prefers-reduced-motion` is also a performance path**: removing motion is the cheapest optimisation available.

## 11. Security considerations

- Motion does not create a security boundary. An element hidden by an animation is still in the DOM and still reachable by keyboard and assistive technology.
- Never gate a security-revealing disclosure on animation alone (`RULEBOOK/SECURITY.md` §3.1).
- Lottie files and animation assets are untrusted input if user-supplied — treat them as files (`RULEBOOK/SECURITY.md` §9).

## 12. Testing expectations

- Assert **what the user sees and can do**, not implementation details — that the panel is open, that the item unmounts after the exit, not that a class changed.
- Test **the completed state** and **the interrupted state**. Interruption is the defect that live in production.
- Test that **exit actually unmounts** — a leaked DOM node is a defect, and a screenshot will not reveal it.
- Capture evidence per `RULEBOOK/DELIVERY-STANDARDS.md` §4, including loading and empty states.

## 13. Related skills

| Skill | Relationship |
|---|---|
| `skills/frontend/references/performance.md` | Frame budget and composite properties |
| `skills/design/references/motion-design.md` | Motion as part of the visual language and the token system |
| `skills/design/references/interaction-design.md` | Motion as feedback, and reduced-motion as accessibility |
| `skills/3d-development/references/animation.md` | Scene-level animation |
| `skills/mobile-development/references/native-capabilities.md` | Gesture-driven motion on touch |
| `skills/product-engineering/references/technology-selection.md` | When an animation library is justified |

## 14. Required reference documents

| Reference | Provides | Read when |
|---|---|---|
| `references/core.md` | The entry framework: purpose, vocabulary, and the decision order | Starting any motion work |
| `references/animation-principles.md` | Why each rule exists; the perception and orientation argument | Deciding whether to animate |
| `references/easing-and-timing.md` | Curves, durations, and the numbers | Choosing an easing and duration |
| `references/css-transitions.md` | The transition property set in full | State-to-state motion |
| `references/css-keyframes.md` | Keyframe sequences and animation properties | Named, repeatable sequences |
| `references/spring-physics.md` | Springs, stiffness/damping, and physical interruption | Interruptible or gesture-driven motion |
| `references/gestures-and-drag.md` | Pointer events, drag, and velocity handoff | Building a drag or swipe |
| `references/scroll-driven-animations.md` | Scroll-linked effects without JS | Parallax, reveal-on-scroll |
| `references/framer-motion.md` | Motion's API, presence, layout animation | React component transitions |
| `references/waapi.md` | The Web Animations API directly | Imperative animation without a library |
| `references/performance.md` | The frame budget and property costs | Anything that stutters |
| `references/reduced-motion.md` | Honouring the preference correctly | Every animation, without exception |

## 15. Completion and quality criteria

A motion implementation is complete when:

- [ ] Its purpose is one of: orient, explain, confirm, give physicality.
- [ ] Only composite-only properties animate (`transform`, `opacity`).
- [ ] Easing and duration are chosen deliberately, not defaulted.
- [ ] Duration is short enough to interrupt inside the user's patience.
- [ ] Interruption responds immediately.
- [ ] Exit is defined and actually unmounts.
- [ ] `prefers-reduced-motion` is honoured — by removing motion, not shortening it.
- [ ] The frame rate holds with real content, verified in a profiler.
- [ ] The mechanism is the simplest one that achieves the purpose.
- [ ] No second animation library was added to a project that already has one.
- [ ] Behaviour tests cover completion and interruption, not just appearance.

**Reference sources:** Motion https://motion.dev/ · GSAP https://gsap.com/docs/ · Anime.js https://animejs.com/documentation/ · Lottie https://airbnb.io/lottie/ · Three.js https://threejs.org/docs/ · React Three Fiber https://r3f.docs.pmnd.rs/ · React https://react.dev/