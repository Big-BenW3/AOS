# Animation — Core Framework

This is the entry document for the `skills/animations` skill. It covers what the skill owns, when to load it, the vocabulary it uses, and the order in which the decisions are made. Every other document in `references/` answers one step of that order in depth.

Motion is not decoration. It orients the user, explains what changed, confirms that an action registered, and gives an interaction its physical feel. The skill's objective is not "add motion" — it is **purposeful, performant motion**: the kind that makes an interface legible rather than the kind that makes it slow.

## 1. When to load this skill

Load it when:

- Adding a transition, keyframe sequence, spring, gesture, drag effect, scroll effect, or entrance animation
- Choosing between CSS, the Web Animations API, and a framework motion primitive
- Something feels janky, choppy, or abrupt
- Deciding whether an element should animate at all
- Respecting `prefers-reduced-motion`
- Animating a 3D scene — cross-reference `skills/3d-development/references/animation.md`

Do not load it for a one-off `opacity` change that already exists and already works. Load it when motion is being designed, chosen, or debugged.

## 2. The purpose test

Every animation must pass one of four purposes. Answer in one sentence, out loud, before writing code.

| Purpose | What it does | The question it answers for the user |
|---|---|---|
| **Orient** | Preserves spatial continuity across a state change | "Where did that come from, and where did it go?" |
| **Explain** | Shows what changed and why | "What just happened?" |
| **Confirm** | Registers an input immediately | "Did that work?" |
| **Give physicality** | Adds weight, inertia, and resistance | "Is this thing real, and what does it want to do?" |

If none of the four applies, the motion is noise and the correct implementation is an instant state change. A border-radius that animates because it was easy to animate is not orienting, explaining, confirming, or adding weight.

The purpose also determines the duration budget. A **confirm** animation is over in under 100ms, because it is standing between the user and their next action. An **orient** animation can afford 200–300ms, because it is carrying information the user is actively decoding. See `references/easing-and-timing.md`.

## 3. Vocabulary

Use these terms consistently. One term per concept, matching the surrounding code (`RULEBOOK/CODE-QUALITY.md` §2).

| Term | Meaning | Mechanism |
|---|---|---|
| **Transition** | A state-to-state change between two known values | CSS `transition-*`, WAAPI |
| **Keyframe animation** | A named, repeatable sequence of intermediate values | CSS `@keyframes` + `animation-*` |
| **Spring** | Physics-driven motion to a target, interruptible by construction | Motion `useSpring`, a custom integrator |
| **Gesture** | Continuous input that the element follows in real time | Pointer events, `drag` props |
| **View transition** | A cross-document or cross-element continuity animation | View Transitions API |
| **Scroll-driven animation** | Motion whose progress is bound to scroll position | `animation-timeline` |

The distinction that matters most is **transition vs keyframe animation**. A transition describes *two states and the path between them*; a keyframe animation describes *a sequence of named frames that can repeat*. Use a transition when the element has a state (`open`, `closed`, `hovered`). Use a keyframe animation when the motion has a shape of its own (a pulse, a shake, a loader spin, a staged entrance). Details: `references/css-transitions.md`, `references/css-keyframes.md`.

## 4. The decision order

Make these decisions in this order. Each step constrains the next. Skipping ahead — choosing the library first — is the most common failure in motion work.

| # | Decision | The question | Answered in |
|---|---|---|---|
| 1 | **Purpose** | Orient, explain, confirm, or physicality? | This document, §2 |
| 2 | **Property** | What actually changes, and does it force layout, paint, or composite? | `references/performance.md` |
| 3 | **Mechanism** | Transition, keyframes, spring, gesture, view transition, or library? | §5 below |
| 4 | **Curve** | What easing communicates the right physics for this motion? | `references/easing-and-timing.md` |
| 5 | **Duration** | How long, and what is it relative to? | `references/easing-and-timing.md` |
| 6 | **Interruption** | What happens if the user acts mid-animation? | `references/spring-physics.md`, `references/framer-motion.md` |
| 7 | **Exit** | How does the element leave, and does it actually unmount? | `references/framer-motion.md` §AnimatePresence |
| 8 | **Reduced motion** | What is the defined behaviour when the preference is set? | `references/reduced-motion.md` |

Step 2 is not optional and not a polish step. Choosing `height: auto` at step 2 cannot be rescued at step 4 by a nicer curve; it has already decided the frame budget. Choose the property first, then the mechanism that can animate that property.

## 5. The mechanism table

A restatement of the selection table, for use at step 3.

| Requirement | Suitable consideration |
|---|---|
| Simple hover and transition effects | **CSS transitions** |
| React component transitions (mount/unmount, presence) | **Motion** (Framer Motion) |
| Complex coordinated timelines, scrubbing, sequencing | **GSAP** |
| Lightweight property animation | **Anime.js** |
| Designer-created vector animations | **Lottie** |
| 3D scene animation | **Three.js / React Three Fiber** |

These are **starting points, not rules**. Evaluate the actual complexity and the integration cost before committing. A page with one entrance animation does not need GSAP; a React app with three mount/unmount components probably does need Motion rather than a hand-rolled presence hook.

The governing rule is **the simplest mechanism that achieves the purpose**. CSS transitions handle most transitions. Reach for a library only when the sequencing genuinely requires one, and when you do, read `skills/product-engineering/references/technology-selection.md` §10 first — every dependency, including an animation library, must justify its existence against what the platform provides natively.

**One mechanism per project.** Do not add GSAP, Anime.js, Motion, and Lottie to the same codebase because they are all available. A second animation library is a permanent tax on bundle size, on every future motion task, and on the next engineer's ability to predict how a given animation behaves.

```tsx
// The library was the first decision, so the purpose was never examined.
import gsap from "gsap";
useEffect(() => { gsap.from(".card", { y: 20, opacity: 0, duration: 0.4 }); }, []);
// A one-shot entrance that a single CSS class would have done.
```

## 6. Boundaries with adjacent documents

This skill owns motion technique. It does not own the visual language that motion must match, the accessibility obligation it must satisfy, or the 3D scene it may run inside.

| Document | What it owns that this skill does not |
|---|---|
| `skills/design/references/motion-design.md` | Motion as part of the visual language; the motion-duration token requirement. Duration values come from the design system's tokens, not from this skill. |
| `skills/design/references/interaction-design.md` | Motion as feedback: every action produces feedback, and no critical interaction depends on hover alone. |
| `skills/design/references/design-systems.md` | The token layer, including why `--motion-fast`/`--motion-normal`/`--motion-slow` exist and why ad-hoc values do not. |
| `skills/3d-development/references/animation.md` | Scene-level animation: camera moves, keyframe tracks, skeletal and shader-driven motion. This skill's CSS/spring guidance does not transfer into a render loop unchanged. |
| `skills/frontend/references/performance.md` | The frame budget and composite properties in the general frontend performance context. |
| `skills/frontend/references/accessibility.md` | Keyboard and assistive-technology requirements that every gesture path must also satisfy. |
| `skills/mobile-development/references/native-capabilities.md` | Touch-first interaction on device, including platform gesture conventions. |
| `skills/product-engineering/references/technology-selection.md` | Whether a library dependency is justified at all. |

The practical reading: this skill tells you *how* to build the motion; the design references tell you *which* motion, and the reduction of it, is part of the system.

## 7. Reference URLs

Primary sources for the mechanisms named in §5. Read these rather than a tutorial blog when an API detail matters.

- Motion (Framer Motion) — https://motion.dev/
- GSAP — https://gsap.com/docs/
- Anime.js — https://animejs.com/documentation/
- Lottie — https://airbnb.io/lottie/
- Three.js — https://threejs.org/docs/
- React Three Fiber — https://r3f.docs.pmnd.rs/

For platform primitives, MDN is the authoritative reference: CSS transitions and `@keyframes`, `element.animate`, `matchMedia('(prefers-reduced-motion: reduce)')`, and `animation-timeline`.

## Failure modes

- **Choosing the library before the purpose.** "We'll use GSAP for the animation" is a mechanism decision made at step 3 before steps 1 and 2 have been answered.
- **A purpose sentence that is really a description.** "It looks nice" is not a purpose. If it does not orient, explain, confirm, or add weight, it is decoration.
- **Skipping the property decision.** Reaching for `height`, `top`, or `box-shadow` because they are the properties that obviously express the change.
- **No exit.** The entrance animation is written and the element is removed instantly. An entrance and an exit are one decision, made once.
- **A second animation library added to a project that already has one**, for one component.
- **Duration copied from a tutorial** rather than taken from the project's motion tokens or chosen deliberately for the purpose.
- **Reduced motion left to the end**, then discovered to require rewriting the motion rather than disabling it.