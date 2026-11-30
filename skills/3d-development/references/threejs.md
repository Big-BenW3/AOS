# Three.js — Renderer, Scene Graph, and the Core API

Three.js is a scene graph, a set of geometries and materials, and a WebGL renderer that walks the graph and issues draw calls. The renderer is stateless per frame; the graph holds the state. Almost every 3D bug is a misunderstanding of one of those two sentences.

This document assumes plain Three.js. For the React binding, read `references/react-three-fiber.md` instead — the engine is the same, the lifecycle is not.

## 1. The renderer

`WebGLRenderer` owns the canvas, the WebGL context, the shader program cache, and the shadow maps. It is the most expensive object you will construct; create exactly one.

```ts
import { WebGLRenderer, ACESFilmicToneMapping, SRGBColorSpace } from "three";

const renderer = new WebGLRenderer({
  canvas: document.querySelector<HTMLCanvasElement>("#scene")!,
  antialias: true,                        // MSAA; free on desktop, a real cost on mobile
  alpha: false,                           // set true only when the page behind must show through
  powerPreference: "high-performance",   // tells a dual-GPU laptop to prefer the discrete one
  stencil: false,                         // disable unless you need it; saves memory
  depth: true,
});
renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
renderer.setSize(width, height, false);   // false: do not set the canvas CSS style, you own it
renderer.outputColorSpace = SRGBColorSpace;
renderer.toneMapping = ACESFilmicToneMapping;
renderer.toneMappingExposure = 1.0;
```

The parameters that matter to your budget:

| Parameter | Effect |
|---|---|
| `antialias` | Multisampling on the default framebuffer. On mobile it costs fill rate; consider `false` plus a cheap post-pass, or accept the aliasing. |
| `powerPreference` | `"default"` \| `"high-performance"` \| `"low-power"`. A hint, not a guarantee. |
| `alpha` | A transparent default framebuffer forces the compositor to blend the canvas with the page. Leave it `false` when you do not need it. |
| `stencil`, `depth` | Off unless something in your post-processing or clipping needs them. |

## 2. The scene graph

`Object3D` is the only node type. `Mesh`, `Group`, `Camera`, `Light`, `Line`, and `Points` all inherit from it. The graph is a strict tree: one parent per node, `children` on the parent, `parent` on the child.

```ts
const group = new THREE.Group();
group.name = "robot";
scene.add(group);                         // attach to the scene root
const mesh = new THREE.Mesh(geometry, material);
group.add(mesh);                          // attach to the group
group.remove(mesh);                        // detach without disposing geometry or material
mesh.parent                                // read-only; use add/remove to change it
mesh.removeFromParent();                   // equivalent to scene.remove(mesh)
```

The rules that make this safe:

- **`add` moves, it does not copy.** Adding an object that already has a parent reparents it. Two parents is a bug, not a feature.
- **`remove` does not dispose.** Geometry and material are shared GPU resources; the method name tells you exactly what happens. Call `.dispose()` yourself (`references/performance.md`).
- **Traverse only what you own.** `scene.traverse()` visits every descendant including lights and helpers. Prefer named references or `getObjectByName` over full traversal in the frame loop.

```ts
scene.traverse((obj) => {
  obj.frustumCulled = false;              // only for objects whose bounds you have verified
});
```

- **Depth is free; breadth is not.** A deep chain of empty groups reads well in the code and costs nothing at runtime. Fifty meshes of the same geometry cost fifty draw calls — use `InstancedMesh` instead (`references/3d-model-optimization.md` §6).

## 3. Cameras

| | `PerspectiveCamera(fov, aspect, near, far)` | `OrthographicCamera(left, right, top, bottom, near, far)` |
|---|---|---|
| Projects | Converging frustum | Parallel projection, no perspective foreshortening |
| Feels like | A human eye | An engineering drawing or an isometric game |
| Use for | Walkthroughs, product viewers, most scenes | Isometric views, CAD, UI-style 3D, 2.5D games where parallel lines must stay parallel |
| Cost | Same | Same |

Choose by whether parallel lines should converge. An isometric game with a perspective camera and an exaggerated fov will produce geometry that no artist intended.

```ts
const camera = new THREE.PerspectiveCamera(45, width / height, 0.1, 100);
camera.position.set(3, 2, 5);
camera.lookAt(0, 0, 0);
```

**Set `near` as large as you can tolerate and `far` as small as you can tolerate.** Depth precision is non-linearly distributed: nearly all of it sits near the camera, so a near plane of `0.001` with a far plane of `1000` spends almost all of its precision on a region you cannot see. This is the cause of most z-fighting at distance.

## 4. Geometry and material are separate

A geometry holds attribute buffers (`position`, `normal`, `uv`, and any custom attribute). A material holds the shading program and its uniforms. The combination is the mesh.

```ts
const geometry = new THREE.BoxGeometry(1, 1, 1);
const material = new THREE.MeshStandardMaterial({ color: 0x8899aa, roughness: 0.6 });
```

The consequence that governs architecture: **one geometry can back a thousand meshes.** Share the geometry and the material across every repeated object, and the scene becomes instancing material (a single `InstancedMesh`) rather than a draw-call problem. Conversely, a geometry created per mesh is a per-object VRAM leak with a name.

The common geometries:

| Geometry | Use |
|---|---|
| `BoxGeometry(w,h,d, seg, seg, seg)` | Rooms, panels, crates |
| `SphereGeometry(r, widthSeg, heightSeg)` | Planets, balls, anything round and uniformly lit |
| `PlaneGeometry(w,h, seg, seg)` | Ground, water, cards — segments only if you need vertex deformation |
| `CylinderGeometry(rTop, rBottom, h, radial)` | Pipes, pillars, cans |
| `CapsuleGeometry(r, length, capSeg, radialSeg)` | Characters, pills, anything with rounded ends |
| `TorusGeometry(r, tube, radial, tubular)` | Rings, gaskets, bearings |
| `LatheGeometry(points, segments)` | Anything with a rotationally symmetric profile — vases, bottles, lamps |
| `ExtrudeGeometry(shape, {depth, bevelEnabled})` | Text shapes, chips, logos from 2D paths |

Prefer fewer segments. A sphere that will appear 200 pixels on screen does not need 48 width segments.

## 5. Transform semantics

`Object3D` stores `position`, `quaternion`, and `scale`, and composes them into `matrix` on demand.

```ts
mesh.position.set(1, 2, 3);               // local space, relative to the parent
mesh.rotation.set(0, Math.PI / 4, 0);    // Euler, in radians, XYZ order
mesh.scale.setScalar(1.5);
mesh.updateMatrix();                     // recompose matrix from the three components
mesh.updateMatrixWorld(true);            // walk up and refresh world transforms
```

Facts worth memorising:

- **Rotation is stored as a quaternion.** `rotation` is a convenience Euler view over it; writing `mesh.rotation.y = x` rewrites the quaternion.
- **`lookAt` and `translateX` mutate world-space-relative transforms, not the stored components.** `lookAt` sets the quaternion from the object's world position toward a target, so it must run after the parent's `updateMatrixWorld()`.
- **`scale` is not rotation-safe.** A non-uniform scale makes the `normalMatrix` (`inverseTranspose` of the model-view matrix) necessary for correct lighting, and it will distort child rotations.

## 6. Matrix4, Quaternion, Euler

Use `Quaternion` for anything you store, interpolate, or compose. Reasons:

- **Composition order is unambiguous.** Euler multiplication is order-dependent in a way that invites bugs; quaternion multiplication composes in the documented order and always means the same thing.
- **Interpolation behaves.** `Quaternion.slerp` takes the shortest arc. Euler interpolation passes through gimbal-lock singularity regions where a degree of freedom disappears and the object spins unexpectedly.
- **It is the storage format.** `AnimationClip` rotation tracks are `QuaternionKeyframeTrack`s; glTF skeletal rotations are quaternions.

```ts
const q = new THREE.Quaternion();
q.setFromEuler(new THREE.Euler(0, Math.PI / 2, 0, "YXZ"));
mesh.quaternion.slerp(q, 0.1);            // frame-rate independent only if 0.1 is scaled by delta
mesh.rotateOnAxis(new THREE.Vector3(0, 1, 0), angle);
const euler = new THREE.Euler().setFromQuaternion(mesh.quaternion, "YXZ");
```

`Matrix4` is for composing transforms in bulk and for projection:

```ts
const m = new THREE.Matrix4().compose(position, quaternion, scale);
position.setFromMatrixPosition(m);
m.decompose(position, quaternion, scale);          // requires no shear
geometry.applyMatrix4(m);                           // bake a transform into vertex data
```

`applyMatrix4` is the correct way to bake a placement into a geometry before merging — it removes a node from the graph and a draw call, at the cost of making that transform un-editable at runtime.

## 7. Raycasting

`Raycaster` is the picking primitive. It tests a ray against a list of objects, optionally recursive:

```ts
import { Raycaster, Vector2, Plane } from "three";

const raycaster = new Raycaster();
const pointer = new Vector2();

function pick(clientX: number, clientY: number, rect: DOMRect) {
  pointer.set(
    ((clientX - rect.left) / rect.width) * 2 - 1,
    -((clientY - rect.top) / rect.height) * 2 + 1   // Y flip: NDC origin is bottom-left
  );
  raycaster.setFromCamera(pointer, camera);
  const hits = raycaster.intersectObjects([scene], true);   // recursive
  return hits.length > 0 ? hits[0] : null;                 // sorted nearest-first
}
```

- **Cost is linear in triangles tested, unless you give it a bounding hierarchy.** Keep pickable geometry in a separate group, and raycast against a coarse proxy (an invisible low-poly mesh) when the real object is heavy.
- **`recursive: true` walks the whole subtree.** Narrow the list.
- **Ignore invisible and non-renderable objects** by calling `raycaster.layers.set(n)` and assigning objects to layers, or by passing an explicit array.

For dragging, project onto a plane rather than the mesh surface — see `references/interaction.md` §4.

## 8. `render()` versus `setAnimationLoop`

```ts
// Option A — continuous:
renderer.setAnimationLoop((time) => {
  renderer.render(scene, camera);
});

// Option B — on demand:
function requestRender() { needsRender = true; }
renderer.setAnimationLoop(() => {
  if (needsRender) { renderer.render(scene, camera); needsRender = false; }
});
```

Always prefer `setAnimationLoop` over `requestAnimationFrame`: it synchronises with the browser's presentation, handles XR sessions, and is the hook that `THREE.VRR`-style flow control needs.

**On-demand rendering is the single largest saving available to a static scene** (`SKILL.md` §7). A cube viewer that only moves when the user drags it should not run a render loop at full rate — it should render once per change. Further detail in `references/performance.md` §7.

Pause when the page is not visible. Nothing else in the page is being looked at:

```ts
document.addEventListener("visibilitychange", () => {
  if (document.hidden) renderer.setAnimationLoop(null);
  else renderer.setAnimationLoop(tick);
});
```

## 9. Coordinate systems

- **Object (local) space** — the coordinate system of a single object, origin at its own pivot.
- **World space** — after all parent transforms are applied; the scene's coordinates.
- **View (eye) space** — after the camera's inverse world matrix.
- **Clip space** — after projection; homogeneous, w-clipped to [-1, 1].

Three.js is **right-handed, Y-up**. `+X` right, `+Y` up, `+Z` toward the viewer. Most DCC exports (Blender is Z-up by default) require a -90° X rotation on the root node, which `GLTFLoader` does for you — a raw FBX or OBJ import will not.

Convert between spaces with the matrix stack, not by hand:

```ts
const world = new THREE.Vector3();
mesh.getWorldPosition(world);
const view = world.clone().applyMatrix4(camera.matrixWorldInverse);
const ndc = world.clone().project(camera);
```

## 10. A minimal working scene

```ts
import * as THREE from "three";

const canvas = document.querySelector<HTMLCanvasElement>("#scene")!;
const renderer = new THREE.WebGLRenderer({ canvas, antialias: true });
renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
renderer.setSize(canvas.clientWidth, canvas.clientHeight, false);
renderer.outputColorSpace = THREE.SRGBColorSpace;

const scene = new THREE.Scene();
scene.background = new THREE.Color(0x101418);

const camera = new THREE.PerspectiveCamera(45, canvas.clientWidth / canvas.clientHeight, 0.1, 100);
camera.position.set(2.5, 1.8, 3.5);
camera.lookAt(0, 0.5, 0);

scene.add(new THREE.HemisphereLight(0xbfd4ff, 0x30251c, 1.2));
const key = new THREE.DirectionalLight(0xffffff, 2.0);
key.position.set(4, 6, 3);
scene.add(key);

const geometry = new THREE.BoxGeometry(1, 1, 1);
const material = new THREE.MeshStandardMaterial({ color: 0x4488cc, roughness: 0.4, metalness: 0.1 });
const cube = new THREE.Mesh(geometry, material);
cube.position.y = 0.5;
scene.add(cube);

const clock = new THREE.Clock();
renderer.setAnimationLoop(() => {
  const delta = Math.min(clock.getDelta(), 0.1);   // clamp: a tab switch must not teleport the scene
  cube.rotation.y += delta;
  renderer.render(scene, camera);
});
```

Fifteen lines to a running scene. Everything else in this skill is about not making those fifteen lines slow.

## 11. Version-dependent behaviour

Three.js has changed defaults that matter to these rules. Confirm against your installed version's migration guide (`RULEBOOK/PROBLEM-SOLVING.md` §5):

- **Light intensity semantics and the removal of legacy lights** — point and spot intensities are in candela with `decay` defaulting to 2; older projects using legacy intensities will look wrong after an upgrade.
- **Colour management** — `outputColorSpace` defaults to `SRGBColorSpace` in current versions; textures must be tagged `THREE.SRGBColorSpace` when they carry colour data (`references/lighting-and-materials.md` §4).
- **WebGL2-only builds** — `WebGLRenderer` in current releases targets WebGL2. The WebGL1 fallback path is gone.

## Failure modes

- **Creating a `WebGLRenderer` per scene, or per remount.** Multiple contexts exhaust the browser's context limit; only one remains live.
- **Two parents for one object.** `parent` is silently overwritten and one subtree vanishes from the render.
- **`remove()` assumed to dispose.** VRAM grows until the GPU process is killed. This is the most common leak in the library.
- **`near: 0.0001, far: 100000`.** All depth precision wasted in the first metre; the far geometry z-fights with itself.
- **A perspective camera for an isometric scene.** Parallel lines converge and the whole composition fights the design.
- **Euler rotation for anything interpolated or accumulated.** Gimbal lock appears as a random spin nobody can reproduce.
- **`scene.traverse()` in the frame loop.** Once is a setup cost; every frame is a hidden O(n) tax that grows with the scene.
- **`raycaster.intersectObjects(scene.children)` without recursion, or with a recursive flag on a deep scene.** Either nothing is picked or the pick costs a millisecond per frame.
- **`requestAnimationFrame` instead of `setAnimationLoop`.** The app breaks the moment an XR session is added, and it never received the presentation-time argument.
- **A render loop that never pauses** — not when the scene is static, not when the tab is hidden.
- **`clock.getDelta()` unadded and unclamped.** After a tab switch or a long GC pause, `delta` is seconds long and every animation teleports.
- **Assuming a DCC export's coordinate system.** The model is on its side and the fix is a root rotation nobody documented.