# CSS Transitions

A CSS transition is a state-to-state animation between two known values. It is the default mechanism for interface motion: it is interruptible by construction, requires no JS, no lifecycle, and no cleanup, and it runs on the compositor when it animates composite-only properties.

Use this document when the motion is a state change — hover, focus, open, selected, disabled, expanded. If the motion is a named sequence that repeats, see `references/css-keyframes.md`. If it follows a gesture, see `references/gestures-and-drag.md` and `references/spring-physics.md`.

## 1. The property set

```css
.button {
  transition-property: transform, opacity;
  transition-duration: 160ms, 120ms;
  transition-timing-function: cubic-bezier(0.32, 0.72, 0, 1), ease-out;
  transition-delay: 0ms;
}
```

| Longhand | What it sets | Notes |
|---|---|---|
| `transition-property` | Which properties animate; `all` animates every transitionable change | `all` is almost always wrong — see §2 |
| `transition-duration` | How long. First time value in the shorthand | `0s` is the default: no motion |
| `transition-timing-function` | The curve, applied per property | See `references/easing-and-timing.md` |
| `transition-delay` | Wait before starting. Second time value in the shorthand | Negative delays start mid-transition |
| `transition-behavior` | `normal` or `allow-discrete` | Enables transition of discrete properties like `display` |

The shorthand takes the form `transition: <property> <duration> <timing-function> <delay>`, with the two time values distinguished by position, not by name. Getting that backwards — writing a duration where a delay is expected — is a silent bug: a `transition: transform 0 200ms` reads as duration `0`, delay `200ms`, and the element snaps.

**Lists are positional, not parallel by name.** `transition-property: transform, opacity` with a single `transition-duration: 160ms` applies `160ms` to *both* properties. To give them different durations, supply the same number of values in each list:

```css
.panel {
  transition-property: transform, opacity;
  transition-duration: 160ms, 120ms;
  transition-timing-function: cubic-bezier(0.32, 0.72, 0, 1), ease-out;
}
```

A list that is shorter than `transition-property` repeats cyclically. That is spec behaviour and it is how mismatched lists produce surprising timings — count the values.

## 2. What animates cheaply

The property you choose at this step decides whether the transition runs on the compositor or forces layout and paint on every frame. This is a structural decision, not a tuning knob.

| Class | Properties | Cost |
|---|---|---|
| **Composite-only** | `transform`, `opacity` | Handled off the main thread; no layout, no paint |
| **Paint-only (expensive by area)** | `box-shadow`, `filter`, `backdrop-filter`, `background-position`, `border-radius` | Repaints the element every frame; cost scales with surface area |
| **Layout-forcing** | `width`, `height`, `top`, `right`, `bottom`, `left`, `margin`, `padding`, `border-width`, `font-size`, `flex-basis`, `inset` | Recomputes layout for the element and its siblings every frame |
| **Discrete** | `display`, `content-visibility`, `z-index` (in effect) | Not interpolable; see §3 |

```css
/* Bad: three layout/paint properties and the layout is recomputed every frame */
.panel {
  transition: height 400ms ease, box-shadow 400ms ease, margin-top 400ms ease;
}

/* Good: composite-only, short, interruptible */
.panel {
  transform: translateY(var(--panel-y, 0));
  opacity: var(--panel-o, 1);
  transition: transform 160ms cubic-bezier(0.32, 0.72, 0, 1),
              opacity 120ms ease-out;
}
```

There is a real distinction between a property being **transitionable** (it has a defined interpolation between two values) and being **animatable cheaply**. `width` is transitionable between two lengths. It is still the wrong choice, because the interpolation is performed by the layout engine.

**Never write `transition-property: all`** unless every transitionable change on that element is intentional, of the same duration, and of the same curve. `all` picks up `background-color`, `border-color`, `box-shadow`, and every transform change, animates them all at one duration, and then animates them again when a hover state adds a fifth property nobody planned for.

**Name the properties.** `transition: transform 160ms, opacity 120ms` is one line longer than `transition: all 160ms` and it does not animate things you did not decide to animate.

## 3. Discrete properties: `allow-discrete` and `@starting-style`

`display` is not interpolable. An element that is `display: none` has no box, so there is nothing to animate *from*. `transition-behavior: allow-discrete` makes such properties transitionable by flipping the discrete value at the correct end of the transition and animating the properties that *are* interpolable alongside it.

```css
.dialog {
  opacity: 0;
  transform: scale(0.98);
  transition:
    opacity 180ms cubic-bezier(0.32, 0.72, 0, 1),
    transform 180ms cubic-bezier(0.32, 0.72, 0, 1),
    display 180ms allow-discrete;
  display: none;
}
.dialog[data-open="true"] {
  opacity: 1;
  transform: none;
  display: block;
}
```

The `display` flip happens at the start when entering (so the element exists for the whole transition) and at the end when exiting (so it stays until the fade is finished). Without it, an exit transition to `display: none` is invisible: the element disappears instantly.

**Entering also needs a start style.** An element coming out of `display: none` has no previous value to transition from, so the browser needs one supplied. `@starting-style` provides it:

```css
@starting-style {
  .dialog[data-open="true"] {
    opacity: 0;
    transform: scale(0.98);
  }
}
```

Both features are current-generation CSS. Verify support in the target browsers before relying on them; `allow-discrete` and `@starting-style` shipped in Chrome 117 (September 2023) and Safari 17.4 (March 2024), and only reached Baseline in August 2024 once Firefox 129 landed — so they are **version-dependent**, and Firefox support is the floor to check. The fallback is a transition on `opacity` only, with the mount/unmount handled by the framework's presence primitive.

## 4. Animating to `auto`

`height: auto` is a keyword, not a length, so it does not interpolate. Three options, in order of preference.

### The grid-rows method (best supported)

Animate `grid-template-rows` from `0fr` to `1fr` on a single-row grid. The content keeps its natural height, and the constraint is what animates.

```css
.collapsible {
  display: grid;
  grid-template-rows: 0fr;
  transition: grid-template-rows 220ms cubic-bezier(0.32, 0.72, 0, 1);
}
.collapsible[data-open="true"] { grid-template-rows: 1fr; }
.collapsible > * { overflow: hidden; }
```

The child must have `overflow: hidden`, or it will paint outside the collapsed row. Note that `grid-template-rows` is **not composite-only** — it forces layout each frame — so keep the duration short and the content small.

### `interpolate-size` (version-dependent)

Newer engines allow `auto` to interpolate directly:

```css
:root { interpolate-size: allow-keywords; }

.collapsible {
  height: 0;
  overflow: hidden;
  transition: height 220ms cubic-bezier(0.32, 0.72, 0, 1);
}
.collapsible[data-open="true"] { height: auto; }
```

`interpolate-size: allow-keywords` and the related `calc-size()` function are newer than the grid method; treat them as **version-dependent** and check current browser support. Ship the grid method when support must be broad.

### What not to do

```css
/* Bad: the duration is a guess that is wrong for every content height */
.panel { max-height: 0; transition: max-height 400ms ease; }
.panel[data-open="true"] { max-height: 600px; }
```

The guessed ceiling produces visible dead time at the end of every animation, and a hard clip if the content exceeds it. It is the most common "it works on the demo content" transition in interface work.

## 5. Multiple transitions and ordering

One element can carry several transitions, and the per-property lists make them independent. Order the list by importance, not by property name, because the list is read by the next engineer.

Two ordering behaviours matter:

- **Duration order.** Properties that arrive at different times — a shadow settling after a panel — are expressed with different durations, not delays. A delay on the *same* state change makes the element feel like it is reacting in stages.
- **Delay order across an element's set.** Use delay only where a genuine sequence exists (a stagger, a multi-stage reveal). Otherwise a positive delay on a transition is latency the user waits through, every time.

```css
/* Three properties, one state change, all landing together at different rates */
.toast {
  transition:
    opacity 120ms ease-out,
    transform 200ms cubic-bezier(0.16, 1, 0.3, 1),
    filter 200ms ease-out;
}
```

## 6. Transition events

Four events fire on the element, in this order:

| Event | Fires when |
|---|---|
| `transitionrun` | The transition is queued (including during the delay) |
| `transitionstart` | The transition begins animating (after the delay) |
| `transitionend` | The transition completes |
| `transitioncancel` | The transition is interrupted or the property change is replaced |

```js
panel.addEventListener("transitionend", (event) => {
  if (event.propertyName !== "transform") return; // fires per property
});
```

`transitionend` is unreliable as a "the animation is over" signal, for five specific reasons:

1. **It fires once per property.** A transition on `transform` and `opacity` fires twice. A handler that unmounts on the first event removes the element while the second property is still animating.
2. **It does not fire when the transition is interrupted.** If the state changes again, you get `transitioncancel` instead. A handler that only listens for `transitionend` will never run for the interrupted case — which is exactly the case that needs handling.
3. **It does not fire at all** if the element becomes `display: none`, is removed from the document, or the computed value does not actually change.
4. **It fires after the visual completion**, at the next task, so a callback that reads layout in it is measuring a frame that has already been committed.
5. **It does not fire for `duration: 0`** or for transitions suppressed by `prefers-reduced-motion` — a silent path that leaves "after the animation" code permanently unexecuted.

**Do not use `transitionend` for control flow.** Use it for one thing: sequencing an effect that must follow the motion (focus after a panel opens). For mount/unmount, use the framework's presence primitive, which handles the interrupted and cancelled cases. For anything else, prefer `setTimeout` scaled to the duration or — better — a design where the exit is not required to complete before the next state is valid.

## 7. Which property: the decision tree

Answer in order. Stop at the first yes.

1. **Is the change a switch between two discrete states?** Yes → transition. No → is it a value the user sets continuously? If so, that is a gesture, not a transition (`references/gestures-and-drag.md`).
2. **Does the visual change need `width`, `height`, `top`, `left`, `margin`, `padding`, `font-size`, or `box-shadow`?** Yes → stop. Re-express it as `transform`/`opacity` (a `scaleY` instead of a height change, a `translateY` instead of a `top` change) before going further. If it genuinely cannot be re-expressed, use the shortest duration the purpose will bear and accept the layout cost knowingly.
3. **Is the end value a keyword (`auto`, `max-content`, `none`)?** Yes → §4. Prefer the grid-rows method.
4. **Does the element start from `display: none`?** Yes → §3, `allow-discrete` plus `@starting-style`, or a presence primitive.
5. **Is the motion a repeatable sequence?** Yes → it is not a transition. See `references/css-keyframes.md`.
6. **Does the motion need velocity the user supplied?** Yes → see `references/spring-physics.md`.

Then: choose the curve and duration from `references/easing-and-timing.md`, check interruption behaviour by changing the state twice during the transition, and define the reduced-motion behaviour from `references/reduced-motion.md`.

## Failure modes

- **`transition: all 200ms`**, which animates every property change including the ones nobody planned.
- **Duration and delay swapped in the shorthand**, producing a snap followed by a pause.
- **Per-property lists of different lengths**, so properties silently share a duration intended for one of them.
- **Animating `height`, `top`, `margin`, or `box-shadow`** because they literally express the change.
- **`transitionend` used as a control-flow signal**, then never firing on the interrupted path.
- **`transitionend` handlers that assume one event per transition**, unmounting on the first of two properties.
- **An exit transition to `display: none` without `allow-discrete`**, so the element vanishes immediately and the exit was never seen.
- **An enter transition from `display: none` without `@starting-style`**, so the browser has no start value and the element just appears.
- **`max-height` with a guessed ceiling**, producing dead time or clipped content.
- **`grid-template-rows` animated without `overflow: hidden` on the child**, so the content paints outside the collapsed row.
- **A positive `transition-delay` used to fake a sequence**, adding latency to a single state change.
- **Animating a property the element does not have a change in**, so nothing happens and the reason is invisible.