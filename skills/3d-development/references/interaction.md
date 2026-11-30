# Interaction

A 3D scene is an input surface, and every rule that governs 2D input applies to it: the user must know what is interactive, how to exit, and what to do when they cannot use the obvious gesture. Adding a third dimension adds ways to fail all three.

Read this before wiring up controls, drag, or picking. For the visual feedback that motion provides, see `skills/design/references/interaction-design.md`; for the motion itself, `skills/animations/references/gestures-and-drag.md`.

## 1. Camera controls

Orbit-style controls are the default for a product viewer. Every option exists to bound the user.

```ts
import { OrbitControls } from "three/examples/jsm/controls/OrbitControls.js";

const controls = new OrbitControls(camera, renderer.domElement);
controls.enableDamping = true;              // inertia after the release; requires update() per frame
controls.dampingFactor = 0.08;              // lower = longer glide
controls.target.set(0, 0.5, 0);             // the orbit pivot, not the camera
controls.minDistance = 1.5;                 // bound the zoom
controls.maxDistance = 12;
controls.maxPolarAngle = Math.PI / 2 - 0.05; // stop before the camera goes under the floor
controls.enablePan = false;                 // panning is how users get lost; disable unless required
controls.autoRotate = false;
controls.update();                         // required every frame when damping is on
```

| Option | What it does |
|---|---|
| `enableDamping` | Applies inertia after input ends; needs `controls.update()` in the loop |
| `dampingFactor` | How quickly the glide settles |
| `target` | The point the camera orbits; set it to the object's centre |
| `minDistance` / `maxDistance` | Zoom bounds — the single most important pair |
| `minPolarAngle` / `maxPolarAngle` | Vertical bounds; clamp below the horizon |
| `enablePan` | Off by default in most configurations; turning it on lets the user drag the object out of frame |
| `enableZoom` / `zoomSpeed` | Zoom on/off, and how fast |
| `rotateSpeed` | Sensitivity; lower it for a heavy object |
| `autoRotate` / `autoRotateSpeed` | A turntable; disable under `prefers-reduced-motion` |

Variants: `MapControls` (pan-first), `FlyControls` and `PointerLockControls` (free camera, requires a first-person exit hatch), `TrackballControls` (no up vector). **Use `OrbitControls` unless the interaction genuinely needs another.**

**Damping requires `update()` every frame**, which means the scene cannot use on-demand rendering without a re-render request on input. That is a real trade-off: `frameloop="demand"` and a damped orbit controls set fighting each other is a common combination that ends with a scene that stops updating.

## 2. Raycasting for picking

Raycasting is how a 2D pointer becomes a 3D selection. `Raycaster` and `Vector2` are the whole API.

```ts
const raycaster = new THREE.Raycaster();
const pointer = new THREE.Vector2();

function toNdc(event: PointerEvent, canvas: HTMLCanvasElement) {
  const rect = canvas.getBoundingClientRect();
  pointer.set(
    ((event.clientX - rect.left) / rect.width) * 2 - 1,
    -((event.clientY - rect.top) / rect.height) * 2 + 1   // NDC Y is bottom-left origin
  );
}

canvas.addEventListener("pointerdown", (event) => {
  toNdc(event, canvas);
  raycaster.setFromCamera(pointer, camera);
  const hits = raycaster.intersectObjects(pickableGroup.children, true);
  if (hits.length === 0) return;                             // clicked empty space
  select(hits[0].object);                                    // hits[0] is nearest
});
```

Rules that keep picking cheap and correct:

- **Keep pickable objects in a dedicated group.** Raycasting the whole scene tests every triangle in it.
- **Raycast a coarse proxy for expensive objects.** An invisible low-poly mesh the same size as the real one costs a fraction of the triangles and picks identically.
- **`intersectObjects` with `recursive: false` is faster** — pass the flattened list of meshes when the group is flat.
- **The nearest hit is `hits[0]`**, because the array is distance-sorted. Do not sort it yourself.
- **`Raycaster` is a stateful object** — reuse one and call `setFromCamera` per event rather than constructing per pointer move.
- **Raycast on `pointerdown`, not `pointermove`**, unless you are highlighting. Highlighting on move is a per-frame cost; throttle it or use a cheaper proximity test.

## 3. Pointer events in 3D (R3F)

React Three Fiber maps DOM pointer events onto mesh intersections. The handler fires only when the ray hits the object.

```tsx
<mesh
  onPointerDown={(e) => {
    e.stopPropagation();                 // prevent the parent mesh also receiving the event
    setSelected(true);
  }}
  onPointerMove={(e) => {
    e.stopPropagation();
    setHovered(true);
  }}
  onPointerUp={(e) => { e.stopPropagation(); }}
  onClick={(e) => { e.stopPropagation(); activate(e.object); }}
  onPointerOut={() => setHovered(false)}
/>
```

- **`stopPropagation()` is not optional.** Without it, a pointerdown on a child also fires on the parent group, and nested interactive objects double-fire. This is the most common R3F interaction bug.
- **The event object carries the intersection**, not just coordinates: `e.object`, `e.point`, `e.distance`, `e.face`, plus the original DOM event's properties.
- **`onClick` fires on `pointerup` over the same object as the `pointerdown`.** If you need press-and-hold behaviour, use the pointer events directly.
- **Touch is pointer events here too** — R3F's pointer handling is unified; you do not write separate touch handlers.

## 4. Drag and drop

Dragging in 3D is a projection problem, not a mesh-follow problem. **Project the pointer onto a plane or an axis, never onto the surface.**

```tsx
const dragPlane = new THREE.Plane(new THREE.Vector3(0, 1, 0), 0);
const offset = new THREE.Vector3();

function onPointerDown(e: ThreeEvent<PointerEvent>) {
  e.stopPropagation();
  const p = new THREE.Vector3();
  e.ray.intersectPlane(dragPlane, p);        // where the pointer ray hits the plane
  offset.subVectors(e.object.position, p);   // the grab offset, so it does not snap to the cursor
  e.target.setPointerCapture(e.pointerId);   // keep receiving moves outside the canvas
}

function onPointerMove(e: ThreeEvent<PointerEvent>) {
  if (!dragging) return;
  const p = new THREE.Vector3();
  e.ray.intersectPlane(dragPlane, p);
  e.object.position.copy(p.add(offset));
}
```

- **A plane perpendicular to the camera through the object is the most predictable plane** for a viewer. A world-space horizontal plane is right for a ground-grid scene and wrong for a wall.
- **Halve the drag, do not grab the centre.** Without an offset the object jumps to the cursor on the first move.
- **`setPointerCapture`** makes the drag survive the pointer leaving the canvas — essential, because users drag past the edge constantly.
- **Constrain to an axis** by projecting onto a `THREE.Line3` or by zeroing the other two components after the plane intersection.
- **Hand off to a spring on release** if the object must settle, carrying the velocity the user gave it (`skills/animations/references/spring-physics.md`).

## 5. Touch on mobile

- **Pointer events are the unified model.** `pointerdown`/`pointermove`/`pointerup` cover mouse, touch, and pen. Write them once. `event.pointerType` tells you which.
- **`touch-action: none` on the canvas**, or the browser's own pan and pinch-zoom will steal the gesture from your drag:

```css
canvas { touch-action: none; }
```

- **Multi-touch means one pointer per finger**, each with its own `pointerId`. Track a `Map<pointerId, target>` so a two-finger drag is two drags, not one confused one.
- **Never use passive listeners for a gesture you need to preventDefault on.** A passive `touchmove` listener cannot block the browser's scroll:

```js
canvas.addEventListener("touchmove", handler, { passive: false });  // only if you must preventDefault
```

Prefer `touch-action: none` over `preventDefault()` — it is declarative, it does not fight the browser, and it works for pointer events that were never touch events.
- **Orbit and pinch conflict.** Two-finger pinch on a canvas is either a browser zoom or a scene zoom, never both. Decide, and set `touch-action` to match.

## 6. Keyboard interaction

A 3D interaction must be reachable without a pointer, or it fails the accessibility obligation in `SKILL.md` §11.

```tsx
<div
  role="application"
  tabIndex={0}
  aria-label="Product viewer. Use arrow keys to rotate, plus and minus to zoom."
  onKeyDown={(e) => {
    switch (e.key) {
      case "ArrowLeft":  orbitBy(-0.1, 0); break;
      case "ArrowRight": orbitBy(0.1, 0); break;
      case "ArrowUp":    orbitBy(0, -0.1); break;
      case "ArrowDown":  orbitBy(0, 0.1); break;
      case "+": case "=": zoomBy(-0.5); break;
      case "-": case "_": zoomBy(0.5); break;
      case "Escape": resetView(); break;
    }
  }}
>
  <Canvas />
</div>
```

- **The focusable element is the container, not the canvas.** A `<canvas>` has no implicit keyboard behaviour; the wrapper carries `tabIndex` and the handler.
- **Give the keyboard path the same capabilities as the gesture path** — rotate, zoom, select, and reset.
- **Announce the state change** that the gesture produces, because the visual change is invisible to a screen reader.

## 7. The escape hatch

Every 3D interaction needs a defined, discoverable way out. This is not a nicety; it is the difference between a scene and a trap.

- **Escape cancels.** Escape ends a drag, exits full-screen, closes the detail panel. Wire it on the container.
- **A visible reset control.** Zoomed in, rotated under the floor, dragged off-screen: a reset button returns the user to a known state.
- **Clicking empty space deselects.** Raycast returns nothing → clear selection. Users do this instinctively, and a scene that keeps the selection feels broken.
- **The controls are bounded.** `minDistance`, `maxDistance`, `maxPolarAngle` exist precisely so the user cannot get lost. Set them.
- **Pointer capture is released.** `releasePointerCapture` on `pointerup`, or the drag continues after the finger lifts.
- **Never trap the pointer** (`PointerLockControls`) without a stated exit and a visible one. Pointer lock is a full-screen commitment and needs a deliberate opt-in.

## 8. Scroll and page conflict

A scene on a page that scrolls is two scroll surfaces fighting.

- **`touch-action: none` on the canvas** stops the page scrolling from a drag on the scene — and also stops the user scrolling *past* the scene with a touch that starts on it. That is usually the right trade; make it knowingly.
- **Never `preventDefault` on `wheel` globally** to stop the page scrolling through a zoom. The user loses the page and cannot get it back.
- **Never scroll-jack.** A scroll position driven by the scene, or a scene driven by scroll, with the two fighting, is the worst interaction on the web (`skills/animations/references/scroll-driven-animations.md` §5).
- **A full-viewport scene should suspend its render loop while the page scrolls** if the scene is not the scroll target — the user is looking at something else.

## 9. The accessibility obligation

A 3D scene must have a non-3D equivalent for everything it conveys (`SKILL.md` §11, `RULEBOOK/SECURITY.md` §3.1's principle: a hidden control is not a removed one).

- **A text alternative to the visual.** `aria-label` on the container describing what the scene shows, or a `<figcaption>` next to it. "Interactive 3D model of the XJ-9 assembly; rotate with arrow keys" is a description, "3D model" is not.
- **Every access-gated control has a non-3D path.** If the only way to choose an option is to drag in the scene, the option is unavailable to a keyboard user.
- **Selection state is exposed in the DOM**, not only as a colour change on a mesh. The scene is not a place assistive technology can look.
- **Motion is reduced** under `prefers-reduced-motion` (`skills/animations/references/reduced-motion.md`), including auto-rotate and parallax drift.
- **The fallback path is real content** when WebGL is unavailable (`core.md` §5), not a blank rectangle.

## Failure modes

- **No `stopPropagation()` on nested pointer handlers**, so a single click selects the child and the parent and the grandparent.
- **Dragging by following the mesh surface instead of a plane**, so the object slides off sideways the moment the ray grazes a corner.
- **A drag with no grab offset**, so the object snaps to the cursor on the first move.
- **No `setPointerCapture`**, so the drag dies the moment the pointer leaves the canvas.
- **`touch-action` left at the default**, so the browser scrolls the page instead of dragging the object.
- **A passive `touchmove` handler calling `preventDefault()`**, which does nothing and logs a console warning.
- **Damping enabled without `controls.update()` in the loop**, so the orbit stops dead after the first frame.
- **`enablePan` left on**, letting the user drag the object out of frame with no way back.
- **No `minDistance`/`maxDistance`**, so the user can zoom inside the geometry and see the inside of the mesh.
- **A `maxPolarAngle` above the horizon**, so the camera goes under the floor and the scene inverts.
- **Raycasting the whole scene on every `pointermove`.**
- **The canvas given `tabIndex` directly**, with no keyboard handler and no announced state.
- **A scene with no Escape binding and no reset control**, from which the user cannot recover a known state.
- **`wheel` prevented globally**, so the page no longer scrolls at all.