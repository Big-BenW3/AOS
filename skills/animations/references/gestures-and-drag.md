# Gestures and Drag

A gesture is continuous input that an element follows in real time. It is the most stateful motion in the interface: the element must track a pointer, respect constraints, and then carry the velocity it was released with into the next animation.

The rules here are about the input model, not the physics. For the release animation, see `references/spring-physics.md` §4; for the accessibility obligation, see §9 and `skills/frontend/references/accessibility.md`.

## 1. Pointer events are the unified model

Mouse, touch, and pen all fire the same five events. Write the handler once.

```ts
el.addEventListener("pointerdown", onDown);
el.addEventListener("pointermove", onMove);
el.addEventListener("pointerup", onUp);
el.addEventListener("pointercancel", onCancel);
```

| Event | Fires when | Why you need it |
|---|---|---|
| `pointerdown` | Contact begins | Start the drag, capture the pointer |
| `pointermove` | Contact moves | Track the position |
| `pointerup` | Contact ends cleanly | Release, commit, hand off velocity |
| `pointercancel` | The system cancels the gesture | **Always handle it.** A cancelled drag must end like a released one |

`pointercancel` is the event engineers forget, and it is the one that produces a stuck drag: the browser takes over the gesture (a system pinch-zoom, an incoming call, a scroll takeover), the element keeps following a pointer that no longer exists, and the user has to reload. Treat `pointercancel` exactly like `pointerup` without committing.

## 2. Pointer capture

Without capture, the drag ends the moment the pointer leaves the element — or the window.

```ts
function onDown(e: PointerEvent) {
  e.currentTarget.setPointerCapture(e.pointerId);
  // now every pointermove for this pointerId fires on this element,
  // even outside its bounds, until pointerup
}

function onUp(e: PointerEvent) {
  if (e.currentTarget.hasPointerCapture(e.pointerId)) {
    e.currentTarget.releasePointerCapture(e.pointerId);
  }
}
```

- **Capture is per `pointerId`**, so a two-finger gesture is two captures on two different targets. Release each independently.
- **Call `setPointerCapture` synchronously in `pointerdown`**, before any `await`, or the capture is refused.
- **Release on `pointerup` and `pointercancel`**, or the element listens to a pointer that is gone.

## 3. `touch-action`

`touch-action` is the declarative replacement for `preventDefault()` on touch. Set it, and the browser knows which gestures are yours.

```css
.draggable {
  touch-action: none;          /* the browser does not scroll, zoom, or pan — this drag owns it */
  user-select: none;           /* dragging must not select text */
  -webkit-user-drag: none;     /* the browser's own image drag must not fight you */
}
```

| Value | Effect |
|---|---|
| `none` | The browser performs no default touch behaviour; all of it is yours |
| `pan-x` / `pan-y` | Only that axis scrolls; the other is yours |
| `pinch-zoom` | Pinch zooms, other gestures are yours |

**Prefer `touch-action: none` over calling `preventDefault()` on `touchmove`.** `preventDefault` requires a non-passive listener, blocks the scroll synchronously, and works against the browser rather than with it. It is still sometimes necessary — but reach for it only after `touch-action` has failed, and never on a passive listener.

**Decide `touch-action` per element, not globally.** A `touch-action: none` on a scroll container stops the page from scrolling entirely.

## 4. Passive listeners

A passive listener promises not to call `preventDefault()` in it, letting the browser scroll immediately instead of waiting for the handler to return.

```js
// Default-ish, and correct: passive where you do not cancel
window.addEventListener("touchmove", onScrollish, { passive: true });

// Only where you genuinely must cancel — and only after touch-action has failed
el.addEventListener("touchmove", onDragMove, { passive: false });
```

`{ passive: true }` is the default for `touchstart` and `touchmove` on the **window**, `document`, and `document.body` in current browsers. Calling `preventDefault()` in one logs a console warning and does nothing. If you need to cancel, the listener must be `{ passive: false }` — and you should have used `touch-action` instead.

## 5. Tracking position and velocity

Track the pointer in a `useRef` or a closure variable, not in React state. React state per pointer move is a re-render per input event.

```ts
type Drag = { pointerId: number; startX: number; startY: number; x: number; y: number };

const drag = useRef<Drag | null>(null);
const samples = useRef<Array<{ x: number; t: number }>>([]);

function onDown(e: PointerEvent) {
  e.currentTarget.setPointerCapture(e.pointerId);
  drag.current = { pointerId: e.pointerId, startX: e.clientX, startY: e.clientY, x: 0, y: 0 };
  samples.current = [{ x: e.clientX, t: performance.now() }];
}

function onMove(e: PointerEvent) {
  const d = drag.current;
  if (!d || e.pointerId !== d.pointerId) return;
  d.x = e.clientX - d.startX;
  d.y = e.clientY - d.startY;
  samples.current.push({ x: e.clientX, t: performance.now() });
  if (samples.current.length > 6) samples.current.shift();   // a rolling window
}

// Velocity in px/s over the sampled window, not the last frame
function releaseVelocity(): number {
  const s = samples.current;
  if (s.length < 2) return 0;
  const first = s[0];
  const last = s[s.length - 1];
  const dt = (last.t - first.t) / 1000;
  return dt > 0 ? (last.x - first.x) / dt : 0;
}
```

- **Estimate velocity over a window, not a frame.** A single-frame delta is dominated by pointer jitter and produces a release velocity that is either dead or explosive.
- **Keep the window short.** 100ms of samples is enough; longer and a deliberate pause before release poisons the estimate.
- **Write to the DOM directly** (`el.style.transform = ...`) or to a motion value, not to state, while tracking.

## 6. Drag constraints and axes

Constrain before you animate. The three constraint types:

```ts
// Axis lock — the simplest constraint
function onMove(e: PointerEvent) {
  d.x = e.clientX - d.startX;   // y ignored: horizontal only
}

// Range clamp
const MIN = -200, MAX = 200;
d.x = Math.max(MIN, Math.min(MAX, e.clientX - d.startX));
```

In Motion, both are declarative:

```tsx
<motion.div
  drag="x"                                  // axis lock: "x" | "y" | true (both)
  dragConstraints={{ left: -200, right: 200 }}
  dragElastic={0.15}                        // past the limit, the element resists
  dragMomentum={false}                      // the release is yours (a spring), not inertia
  dragTransition={{ power: 0.3, timeConstant: 200 }}
/>
```

- **Lock the axis as early as you can.** A drag that moves in both directions until it crosses a threshold reads as imprecise. Lock on the first few pixels of movement if the intent is single-axis.
- **Elastic constraints** (`dragElastic`) let the element move *past* the limit with resistance, which is how a real constrained object behaves. Without elasticity, a hard clamp makes the element stop dead mid-gesture.
- **An unconstrained drag is a bug waiting to happen.** Without constraints the user can drag an element out of the viewport and lose it.

## 7. The release point, and velocity handoff

The release animation is a spring seeded with the release velocity (`references/spring-physics.md` §4).

```tsx
<motion.div
  drag
  dragConstraints={{ left: 0, right: 0, top: 0, bottom: 0 }}
  onDragEnd={(event, info) => {
    // info.offset and info.velocity are supplied by Motion, in px and px/s
    if (info.velocity.y < -500 || info.offset.y < -80) dismiss();
    else springBack();
  }}
/>
```

- **A threshold must be a combination of distance and velocity.** Velocity alone means a slow, long drag dismisses; distance alone means a fast short flick does not. Use both, and make the threshold generous enough that a normal gesture passes.
- **The release animation carries the velocity.** A spring seeded from rest produces a visible stop-then-go, which is the fingerprint of a missing handoff.
- **A dismissed element exits, and it actually unmounts.** An element that fades to `opacity: 0` and stays in the DOM still occupies layout, still shifts under the keyboard, and still confuses assistive technology (`references/animation-principles.md` §2).

## 8. Scroll versus drag conflict

A drag on a page that scrolls is two gestures competing.

- **`touch-action` decides the winner per element.** `none` on the drag target means a touch that begins there never scrolls the page; `pan-y` means vertical scroll stays with the page.
- **Require a deliberate start.** Many implementations require the drag to move past a small threshold before it begins, so a vertical scroll starting on the element still scrolls. This is what the browser does natively with a touch that starts on a scroll container.
- **Never `preventDefault` on `wheel` globally** to stop the page scrolling through a scroll-driven drag. The user loses the page.
- **Never scroll-jack**: a scroll position driven by the drag, or a drag driven by scroll, fighting each other (`references/scroll-driven-animations.md` §5).

## 9. Multi-touch

Two or more pointers means two or more gestures, and they must not share state.

```ts
const pointers = new Map<number, HTMLElement>();

function onDown(e: PointerEvent) {
  if (pointers.size >= 2) return;             // a third finger is ignored, or handled as a pinch
  pointers.set(e.pointerId, e.currentTarget);
}
function onMove(e: PointerEvent) {
  if (!pointers.has(e.pointerId)) return;     // this pointer is not ours
}
```

- **Track by `pointerId`.** A single `drag` variable shared by two pointers is a corrupted drag; the element jumps between the two fingers.
- **A two-finger gesture is a different gesture.** If two fingers means pinch-zoom, detect it in `onMove` (two active pointers) and take over the gesture deliberately, rather than letting both drags run.
- **`pointercancel` fires for each finger independently.** Clean each one up.

## 10. The accessibility obligation

**Every gesture must have a non-gesture path.** A swipe-to-dismiss with no delete button is a control unavailable to keyboard and assistive-technology users, and a hidden control is not a removed one (`RULEBOOK/SECURITY.md` §3.1's principle, `skills/frontend/references/accessibility.md`).

```tsx
function Item({ onDismiss }: { onDismiss: () => void }) {
  return (
    <li>
      <motion.div drag="x" dragConstraints={{ left: -120, right: 0 }} onDragEnd={handle}>
        {children}
      </motion.div>
      {/* the same action, reachable without a gesture */}
      <button type="button" onClick={onDismiss}>Dismiss</button>
    </li>
  );
}
```

- **A button, a key handler, or a menu item** that performs the same action. Not a hint, not documentation — an actual control.
- **The alternative must be the same action at the same state.** A long-press that opens a context menu needs a "More options" button.
- **Never rely on hover** for a reveal or a control — hover does not exist on touch (`skills/design/references/interaction-design.md`).
- **Drag-and-drop is the hardest case.** Its accessible equivalent is a "move up / move down" pair of buttons or a keyboard reordering handler. There is no shortcut; the keyboard path has to be written.
- **Announce the outcome**, not the gesture: what was dismissed, what moved where.

## Failure modes

- **`pointercancel` unhandled**, so a system interruption leaves a permanently stuck drag.
- **No `setPointerCapture`**, so the drag dies when the pointer leaves the element.
- **Pointer capture never released**, so the element listens to a pointer that no longer exists.
- **`touch-action` left at the default**, so the browser scrolls the page instead of dragging.
- **`preventDefault()` in a passive `touchmove` listener**, which does nothing and logs a warning.
- **A single-frame velocity estimate**, producing a dead or explosive release animation.
- **A drag tracked in React state**, re-rendering the component on every pointer move.
- **No axis lock**, so a horizontal drag also moves vertically and feels broken.
- **No constraints**, so the user can drag the element out of the viewport and lose it.
- **A hard clamp with no elasticity**, so the element stops dead mid-gesture.
- **A velocity-only dismiss threshold**, so a slow long drag dismisses a card that should have snapped back.
- **A dismissed element that never unmounts**, leaving a layout box and a screen-reader ghost.
- **A single drag variable shared by two pointers**, so a two-finger touch corrupts the gesture.
- **A gesture with no non-gesture equivalent**, making the action unreachable for keyboard users.