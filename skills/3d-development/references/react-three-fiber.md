# React Three Fiber — Declarative Three.js

React Three Fiber (R3F) is a custom React reconciler: it renders a React tree of JSX elements into a Three.js scene graph, and keeps the two in sync. It is the correct way to build a Three.js scene in a React project, and it is a trap for anyone who forgets that **the render target is still a WebGL renderer, not the DOM.**

Read `references/threejs.md` for the engine. This document is about the React-shaped surface on top of it.

## 1. `<Canvas>` and its props

`<Canvas>` creates the `WebGLRenderer`, mounts a canvas, and provides the Three.js state to the tree below it. **Every scene in the app has exactly one `<Canvas>` per render target.** It mounts and unmounts a WebGL context; a conditional `<Canvas>` in a fast-re-rendering parent is a context-creation storm.

```tsx
<Canvas
  shadows="soft"                          // boolean | "basic" | "percentage" | "soft" | "vsm"
  dpr={[1, 2]}                            // clamp devicePixelRatio into this range
  frameloop="demand"                      // "always" | "demand" | "never"
  flat                                    // disable tone mapping and use NoToneMapping
  linear                                  // disable sRGB output encoding
  orthographic                            // default camera becomes orthographic
  camera={{ fov: 45, near: 0.1, far: 100, position: [3, 2, 5] }}
  gl={{ antialias: true, powerPreference: "high-performance", stencil: false }}
  onCreated={(state) => { state.gl.setClearColor("#101418"); }}
  style={{ width: "100%", height: "100%" }}
>
  <Scene />
</Canvas>
```

| Prop | Governs |
|---|---|
| `shadows` | `renderer.shadowMap.enabled` and, for the string forms, the shadow map type |
| `dpr` | `renderer.setPixelRatio`, clamped to the device's ratio (§5) |
| `frameloop` | Whether a render loop runs continuously or only on `invalidate()` |
| `flat` / `linear` | Tone mapping and output colour space — set `flat` when you are doing your own post or a pixel-art look |
| `camera` | The default camera's constructor props; or pass an existing `THREE.Camera` as the `camera` prop directly |
| `gl` | Extra `WebGLRenderer` constructor parameters, merged over the defaults |
| `onCreated` | The hook for imperative renderer configuration after construction |

**Anything that must be configured on the renderer goes through `gl` or `onCreated`.** There is no JSX equivalent for `renderer.info.autoReset` or `renderer.toneMappingExposure`; use `useThree` to reach `state.gl`.

## 2. The reconciler

R3F implements React's reconciler for Three.js host objects. JSX elements become `Object3D` instances; props are applied by the reconciler to the live object; children are attached with `add`.

The mapping is direct and worth internalising:

```text
<mesh />             →  new THREE.Mesh()          (or the class named in `is`)
position={[1,2,3]}   →  mesh.position.set(1,2,3)
rotation={[0,0,1]}   →  mesh.rotation.set(0,0,1)
scale={2}            →  mesh.scale.setScalar(2)
<meshStandardMaterial/> → mesh.material = new THREE.MeshStandardMaterial()
color="hotpink"      →  material.color.set("hotpink")
args={[1, 2, 3]}     →  the constructor arguments for that object type
```

Two behaviours follow from this and explain most R3F surprises:

1. **Props are set imperatively on the live object.** A changing prop does not recreate the object; it writes the new value. This is why R3F scenes survive re-renders cheaply — and why a prop that constructs a sub-object (a material, a geometry) creates a new object every time.
2. **Unmount disposes.** Objects created by the reconciler are disposed on unmount when they expose `dispose()`. This is version-dependent behaviour — verify it against your installed version, and never rely on it for objects you created imperatively or share across instances.

## 3. `useFrame` — the render loop

`useFrame` registers a callback that runs once per rendered frame, **before** the render call. That ordering is deliberate: mutate the scene here and the mutation is in the frame you are about to see.

```tsx
function Spinner() {
  const ref = useRef<THREE.Mesh>(null);

  useFrame((_, delta) => {
    if (!ref.current) return;
    ref.current.rotation.y += delta;                 // delta in seconds, already clamped by R3F
  });

  return <mesh ref={ref}><boxGeometry /><meshStandardMaterial /></mesh>;
}
```

- **The callback signature is `(state, delta)`.** `state` is the `useThree` store; `delta` is seconds since the previous frame. Use `delta`, never a frame counter, for anything that must look the same at 30fps and 120fps.
- **Priority orders callbacks.** `useFrame(cb, 1)` runs after priority-0 callbacks — use it for physics-driven motion that must see the object positions the animation callbacks just set.
- **No React re-render.** `useFrame` mutates the scene graph outside React's knowledge. That is the point, and it is also why you cannot inspect mesh state from a component body and expect it to be current.
- **A component that only registers a `useFrame` callback still re-renders.** Guard it with `React.memo` or split the callback into a child component so the parent's state changes do not re-run the frame callback's closure allocation.

## 4. `useThree` — reaching the engine

```tsx
const camera = useThree((state) => state.camera);
const gl = useThree((state) => state.gl);
const invalidate = useThree((state) => state.invalidate);
const size = useThree((state) => state.size);
const viewport = useThree((state) => state.viewport);   // in world units at distance 0
```

The selector form subscribes to a slice; passing no selector subscribes to the whole store and re-renders on every change — which in a render loop is every frame.

**`invalidate()` is how `frameloop="demand"` works.** Call it when something changed and the scene should redraw. A demand-mode scene that forgets to invalidate is a frozen scene.

```tsx
function CameraSetter() {
  const gl = useThree((state) => state.gl);
  const scene = useThree((state) => state.scene);
  useEffect(() => {
    gl.toneMappingExposure = 1.1;      // no JSX equivalent; set it once
    scene.fog = new THREE.Fog(0x101418, 8, 40);
  }, [gl, scene]);
  return null;
}
```

## 5. Attaching versus constructing

R3F distinguishes two kinds of component by convention, and confusing them is the source of most R3F performance defects.

**A configuring component** renders JSX. It owns nothing; it便宜ly describes what should exist.

```tsx
function Scene() {
  return (
    <>
      <mesh position={[0, 0.5, 0]} castShadow receiveShadow>
        <boxGeometry args={[1, 1, 1]} />
        <meshStandardMaterial roughness={0.4} metalness={0.1} color="#4488cc" />
      </mesh>
      <hemisphereLight args={[0xbfd4ff, 0x30251c, 1.2]} />
      <directionalLight position={[4, 6, 3]} intensity={2} castShadow shadow-mapSize={1024} />
    </>
  );
}
```

**A creating component** constructs an object imperatively and exposes it — usually through a ref, usually inside `useMemo`.

```tsx
function Instances({ matrices }: { matrices: THREE.Matrix4[] }) {
  const mesh = useMemo(() => {
    const geo = new THREE.BoxGeometry(0.2, 0.2, 0.2);
    const mat = new THREE.MeshStandardMaterial();
    const m = new THREE.InstancedMesh(geo, mat, matrices.length);
    matrices.forEach((matrix, i) => m.setMatrixAt(i, matrix));
    m.instanceMatrix.needsUpdate = true;
    return m;
  }, [matrices]);

  useEffect(() => () => mesh.dispose(), [mesh]);   // imperative objects: dispose is yours

  return <primitive object={mesh} />;
}
```

The rule: **anything that must survive a re-render with identity intact goes in `useMemo`; anything that is pure description goes in JSX.** `new THREE.MeshStandardMaterial()` written directly in a component body creates a new material on every render, which triggers a shader recompile and a GPU resource churn — the exact defect `references/performance.md` §6 measures.

`<primitive object={someInstance} />` attaches an existing `Object3D` without the reconciler creating one. It is the bridge between imperative Three.js code and the JSX tree, and it does **not** own the object's disposal.

`extend` registers a class the reconciler does not know about:

```tsx
import { useThree, extend } from "@react-three/fiber";
import { OrbitControls } from "three/examples/jsm/controls/OrbitControls.js";

extend({ OrbitControls });                    // once, at module scope

function Controls() {
  const { camera } = useThree();
  const ref = useRef<OrbitControls>(null);
  useFrame(() => ref.current?.update());
  return <orbitControls ref={ref} args={[camera, document.body]} />;
}
```

Registering at module scope avoids a re-registration per render. Prefer a maintained helper from `@react-three/drei` over `extend` when one exists (`<OrbitControls />` does).

## 6. `Suspense` for async loading

`useLoader` is suspending. Wrap anything that loads in `<Suspense>`, and give the fallback a real placeholder that matches the asset's eventual footprint — an empty box jumps visibly when the asset arrives.

```tsx
import { useGLTF } from "@react-three/drei";

function Model({ url }: { url: string }) {
  const { scene } = useGLTF(url);            // suspends; cached per (loader, url)
  return <primitive object={scene} />;
}

// at the app level
<Suspense fallback={<PlaceholderProxy />}>
  <Model url="/model-mobile.glb" />
</Suspense>
```

- **One `<Suspense>` boundary per loading step**, not one for the whole scene. A boundary around everything means the entire scene waits for the slowest asset — the exact anti-pattern in `SKILL.md` §8.
- **`useLoader` caches by loader and URL.** Two components requesting the same URL share one load and one object — and therefore one disposal. Do not dispose a shared asset from one consumer.
- **Handle load failure explicitly.** A rejected loader promise with no error boundary above it crashes the React tree. Nearest error boundary renders the 2D fallback.

## 7. `@react-three/drei`

`drei` supplies the helpers you would otherwise write. Use the ones that replace real code; every one you import is code the browser downloads and parses.

| Helper | Replaces | Cost note |
|---|---|---|
| `<OrbitControls />` | ~40 lines of pointer handling, and it calls `update()` for you | small; the right choice over `extend` |
| `useGLTF` | `GLTFLoader` setup and suspend semantics | small |
| `useTexture` | `TextureLoader` with suspend | small; watch colour space (§4 of lighting ref) |
| `<Environment preset="city" />` | An HDR load plus `PMREMGenerator` | **fetches an HDR from a CDN by default** — self-host it, or you have an external dependency and a privacy surface |
| `<Text />` | Signed-distance-field text generation | large; bundle size is significant for a single heading |
| `<Html />` | DOM content projected into the scene | renders real DOM into a 3D position; use sparingly |
| `<Bounds />`, `<Center />` | Fit-to-camera helpers | trivial; change framing silently, which surprises QA |
| `<Instances />` / `<Instance />` | `InstancedMesh` bookkeeping | trivial; see `references/3d-model-optimization.md` §6 |
| `<Stage />`, `SoftShadows`, `ContactShadows` | Studio lighting setups | shadow quality settings; each is a real cost |

`<Environment />` deserves the warning: the default preset URL is a network request to a third party at runtime. Either self-host the HDRI or accept that your scene has an external dependency, which per `RULEBOOK/CODE-QUALITY.md` §6 must be justified.

## 8. React reconciliation caveats

- **New material or geometry objects per render.** `args` are constructor arguments; props after the first render are applied imperatively. So a new `args` identity creates a new object; a changed `color` prop does not. Write expensive objects in `useMemo` (§5).
- **`args` identity matters.** `<boxGeometry args={[1,1,1]} />` with a fresh array literal every render is fine — the reconciler compares values, not identities — but `args={someArray}` where `someArray` is rebuilt per render will re-create the geometry.
- **Event handlers in JSX are re-registered on every render.** R3F's event system is built on a custom event dispatcher, not DOM events; keep the handler set small on interactive meshes.
- **Do not read scene state in a component body.** Use a ref, or `useFrame`. Reading `mesh.position` during render gives you last frame's value, and the value will differ between the render pass and the commit.
- **`useFrame` closures capture stale props.** Capture props in refs or pass them through the state slice if a frame callback must react to a changing prop.
- **Auto-disposal is not a licence to leak shared assets.** The reconciler disposes what it created. `useGLTF` results are cached and shared; disposing one consumer's scene removes the geometry for everyone.

## 9. SSR and Next.js

`<Canvas>` cannot be server-rendered — it needs `window`, `document`, and a WebGL context. Import the whole Three.js stack as a client-only chunk:

```tsx
// app/Scene.tsx
"use client";

import dynamic from "next/dynamic";

const Scene = dynamic(() => import("./SceneCanvas"), {
  ssr: false,
  loading: () => <div className="scene-placeholder" aria-hidden="true" />,
});

export default function Scene() {
  return <Scene />;
}
```

- **`ssr: false` keeps the renderer out of the server bundle and out of the hydration tree.** The placeholder renders immediately, so the layout does not shift when the canvas appears.
- **Keep the client boundary narrow.** Only the canvas component needs `"use client"`; the page, the data fetching, and the fallback stay on the server.
- **Size the placeholder to the canvas's final size.** A collapsed placeholder followed by a full-height canvas is a layout shift (`skills/frontend/references/performance.md`).
- **The fallback content is a real accessibility obligation**, not a loading screen — see `references/interaction.md` §8.

## 10. Component patterns

Three shapes cover almost everything:

```tsx
// 1. Pure description — no refs, no frame callback.
function Ground() {
  return (
    <mesh rotation={[-Math.PI / 2, 0, 0]} receiveShadow>
      <planeGeometry args={[40, 40]} />
      <meshStandardMaterial color="#2a2f36" />
    </mesh>
  );
}

// 2. A ref plus a frame callback — something that animates itself.
function Bobbing({ speed = 1 }) {
  const ref = useRef<THREE.Mesh>(null);
  useFrame((state) => {
    if (!ref.current) return;
    ref.current.position.y = Math.sin(state.clock.elapsedTime * speed) * 0.15;
  });
  return <mesh ref={ref}><sphereGeometry args={[0.3, 24, 16]} /><meshStandardMaterial /></mesh>;
}

// 3. A component that bridges imperative state — controls, loaders, sync with React state.
function Selected({ id, onSelect }: { id: string | null; onSelect: (id: string) => void }) {
  const { nodes } = useGLTF("/model.glb");
  const selected = useRef<THREE.Object3D | null>(null);
  useEffect(() => { selected.current = id ? nodes[id] ?? null : null; }, [id, nodes]);
  return <primitive object={selected.current ?? undefined} />;
}
```

Keep `useFrame` out of components that re-render often. Hoist the callback into a leaf that receives only what it needs.

## Failure modes

- **`<Canvas>` inside a component that re-mounts.** Each mount creates a WebGL context; the browser caps them and the older scenes render as black rectangles.
- **`useThree()` with no selector in a component that also uses `useFrame`.** Re-renders on every frame of every state change, including pointer moves.
- **`new THREE.MeshStandardMaterial()` in the component body.** One material and one shader program per render; the frame cost is real and the profiler shows it as "shader compile."
- **`invalidate()` forgotten under `frameloop="demand"`.** The scene renders once and then never again, and the ticket says "the model disappeared after I moved the mouse."
- **`useLoader` outside `<Suspense>`.** Suspense throws to the nearest boundary; with no boundary the tree unmounts.
- **Disposing a `useGLTF` result from one consumer.** Every other component using that URL now has a disposed geometry and a blank scene.
- **Importing Three.js tree into a Next.js page without `dynamic({ ssr: false })`.** Hydration error, then a blank canvas.
- **`<Environment preset="..."/>` left at its default CDN.** A third-party runtime dependency in a production scene, unnoticed until the CDN changes.
- **Extending for something `drei` already provides.** You have re-implemented and now maintain an `<orbitControls />`.
- **Assuming R3F's auto-disposal covers imperative objects.** It does not; the leak appears on the second route change.
- **Using `viewport` (world units) as pixel measurements.** One is distance-dependent, the other is not.