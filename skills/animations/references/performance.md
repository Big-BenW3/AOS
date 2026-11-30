# Performance — The Frame Budget and Motion

Motion is not free, and it is not uniformly expensive. The cost depends almost entirely on **which property you animate**, and that decision is made once, at the start, before any curve or duration matters.

The property classification here is the same one used in `references/css-transitions.md` §2 and `references/animation-principles.md` §5. This document is about what it costs and how to measure it.

## 1. The frame budget

A display refreshing at 60 Hz presents a new frame every **16.6 ms**. At 120 Hz, every **8.3 ms**. Everything the browser does — your JS, layout, style, paint, compositing, the GPU work — must fit inside that window, once per frame.

**A dropped frame is not a slower animation; it is a visible stutter.** The eye detects irregular frame delivery far more readily than it detects a consistent lower frame rate. 30 fps perfectly steady looks better than 60 fps with a dropped frame every tenth.

For motion, the budget is stricter than for a static page, because motion *consumes* the budget every frame rather than once. A layout-forcing animation does not cost one layout — it costs one layout per frame for the whole duration, and it competes with every other layout on the page.

## 2. The three property classes

| Class | Properties | Cost per frame |
|---|---|---|
| **Composite-only** | `transform`, `opacity` | Handled on the compositor thread; the main thread is free |
| **Paint-only** | `box-shadow`, `filter`, `backdrop-filter`, `background-position`, `border-radius` | Repaint per frame; **cost scales with surface area** |
| **Layout-forcing** | `width`, `height`, `top`, `right`, `bottom`, `left`, `margin`, `padding`, `border-width`, `font-size`, `flex-basis`, `inset`, `grid-template-rows` | Layout **and** paint, for the element **and its siblings** |

```css
/* Bad: three layout/paint properties, each forcing a layout every frame */
.panel { transition: height 400ms ease, box-shadow 400ms ease, margin-top 400ms ease; }

/* Good: two composite properties, the main thread free */
.panel {
  transform: translateY(var(--panel-y, 0));
  opacity: var(--panel-o, 1);
  transition: transform 160ms cubic-bezier(0.32, 0.72, 0, 1), opacity 120ms ease-out;
}
```

**The rule is a structural decision, not a tuning knob.** Choosing `height` at the property step cannot be rescued by a better curve — it has already decided the frame budget (`references/core.md` §4, step 2).

### The specific cost of `filter: blur()` and `box-shadow`

Both scale with the painted area. A blur on a 200×200 badge is trivial; the same blur on a full-viewport overlay is one of the most expensive per-frame operations available in CSS, and it runs on *every* frame of the animation. If a large blurred surface must move, move the surface and blur a smaller copy, or pre-blur it into a texture.

`backdrop-filter` is worse: it reads the backdrop, blurs it, and composites, every frame. Reserve it for a static element where the blur is applied once.

## 3. GPU layers and memory

Promoting an element to its own compositor layer is what makes `transform` and `opacity` cheap — and it is a resource with a real cost.

- **Each layer is a texture held by the compositor.** Layer count is memory. A page with fifty promoted elements holds fifty extra textures.
- **Layers that are too large are worse than useless.** A full-screen layer costs a full-screen texture.
- **Animating an element that is already promoted is nearly free.** Animating an element that needs promoting pays the promotion once, at the start of the animation.
- **Layers that persist after an animation ends are a leak**, holding memory for an element that is now static.

`will-change` is the declarative way to promote. Its cost is why it must not be permanent.

## 4. `will-change`

`will-change: transform` tells the browser to prepare for an animation — usually by promoting the element to its own layer, ahead of time.

```css
/* Applied for the duration of the motion, removed after */
.panel.is-animating { will-change: transform; }
```

What it actually does:

- It is a **hint**, not a switch. The browser may ignore it, especially on devices it judges memory-constrained.
- It **promotes the element now**, costing a layer creation and a texture allocation *before* the animation starts. That is a real one-off cost.
- Applied to many elements, it allocates many layers. **Permanent `will-change` on twenty elements is a memory leak with a name.**

Rules:

- **Apply it at the start of the interaction and remove it at the end** — on `pointerenter`/`pointerdown`, off on `transitionend`/`animationend`/`pointerup`.
- **Never put `will-change` in a base class** that matches many elements. That is the leak.
- **Never apply it speculatively** to "everything that might move."
- **Prefer a class you toggle** over an inline style, so the lifecycle is visible in the stylesheet.

```css
/* The working pattern: the class is added when the motion starts */
.list-item { transition: transform 160ms cubic-bezier(0.32, 0.72, 0, 1); }
.list-item[data-dragging="true"] { will-change: transform; }
```

`will-change: opacity` is the other legitimate value. Anything else is either ignored or a way of promoting an element for no benefit.

## 5. Measuring

| Tool | Use for |
|---|---|
| Chrome **Performance** panel | Record a motion, then read the frame breakdown: which function, which layout, which paint |
| **Rendering → Paint flashing** | Highlights repainted regions in real time — the fastest way to see a layout-forcing animation |
| **Rendering → Frame Rendering Stats** | Live FPS, GPU memory, layer count |
| **FPS meter** (`chrome://flags` or DevTools) | A quick "is it 60" check |
| **Rendering → Layer borders** | Shows compositor layers, so a layer leak is visible |
| `element.getAnimations()` | What WAAPI animations are actually running on the element |
| Chrome **Lighthouse** performance audit | The coarse score; use it for a smoke test, not for diagnosing a dropped frame |

The measurement that matters: **record the actual interaction** and read the flame chart for the frames that exceed the budget. Then find the purple/layout work or the green/paint work in the offending frames, and look at which property caused it.

## 6. React re-renders during motion

Every animation driven through React state re-renders the component on every frame.

```tsx
// Bad: a state update per frame, re-rendering the component (and its children) every frame
const [x, setX] = useState(0);
const onPointerMove = (e) => setX(e.clientX - startX);
return <div style={{ transform: `translateX(${x}px)` }} />;

// Good: the ref holds the value; the DOM is written directly
const x = useRef(0);
const onPointerMove = (e) => {
  x.current = e.clientX - startX;
  elRef.current.style.transform = `translateX(${x}px)`;
};
```

Rules:

- **Never store an animation's per-frame value in state.** Write to a ref, a motion value, or the DOM directly.
- **`useMotionValue` / `useSpring` in Motion exist precisely for this** — they update outside React's render cycle (`references/framer-motion.md` §6).
- **Animating a list re-renders the list.** If each item animates, the animation must be per-item, driven by a value, not by a parent re-render.
- **`memo` does not save you here** — the re-render is the cost, and it is triggered by the state update, not by the prop.
- **A CSS transition is cheaper than any JS animation** for the same visual, because there is no JS frame at all.

## 7. Scrolling with a 3D renderer on the same page

A 3D scene and DOM motion compete for the same GPU and the same main thread (`skills/3d-development/references/performance.md` §9).

- **A scroll handler that drives a scene re-render is a scroll handler that runs the render loop.** Cap it, throttle it, or bind the scene to `animation-timeline` instead.
- **The compositor can run CSS motion while the main thread is busy rendering a scene** — which is the reason to prefer CSS transitions over JS animation on a page that also has a `<Canvas>`.
- **`will-change` on many elements plus a 3D scene is a memory problem.** The scene holds VRAM; the layers hold system memory; a mid-range device has less of both.
- **Pause the scene when it is off-screen or the tab is hidden.** The same `visibilitychange` pause from `skills/3d-development/references/threejs.md` §8.

## 8. Removing motion is the cheapest optimisation

Every animation removed is:

- one fewer frame-budget consumer,
- one fewer layer and one fewer texture,
- one fewer reduced-motion case to handle,
- one fewer dependency, if it was provided by a library,
- and, for the user, less waiting.

**If the frame budget is missed, first ask whether the motion needs to exist.** The purpose test in `references/core.md` §2 deletes more animations than any optimisation saves. A decorative entrance that costs 3 ms per frame is not worth 3 ms of anything; delete it and the budget problem is gone.

After that, in order: fix the property (`transform`/`opacity`), then the layer strategy (`will-change` lifecycle), then the duration (shorter means fewer frames of cost), then the element count (fewer animated elements), and only then reach for a library that promises to be faster.

## Failure modes

- **Animating `height`, `width`, `top`, `margin`, or `padding`** — the single most common motion performance defect.
- **`box-shadow` or `filter: blur()` animated on a large surface**, where the paint cost scales with area.
- **Permanent `will-change` in a base class**, allocating a layer per matching element for the life of the page.
- **`will-change` applied speculatively** to elements that never animate.
- **A motion value in React state**, re-rendering the component and its children every frame.
- **A list where each item re-renders** when one item animates.
- **Paint flashing never checked**, so a layout-forcing animation is assumed to be composite-only.
- **Diagnosing by feel** instead of recording the interaction in the Performance panel.
- **A scroll handler that re-renders a scene** on every scroll event.
- **A dropped frame attributed to the curve**, when the cause was a layout-forcing property.
- **An animation library added to solve a property choice that CSS could not fix.**
- **The motion never removed**, even though no purpose applied to it.