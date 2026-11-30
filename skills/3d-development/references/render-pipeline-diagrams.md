# Render Pipeline Diagrams

Diagrams for the shapes `threejs.md`, `react-three-fiber.md`, `performance.md`, and `lighting-and-materials.md` describe in prose. A render pipeline diagram is a budget claim: it asserts where the time goes, so a frame that misses 16.6 ms can be attributed to an axis rather than guessed at.

## 1. How to read these diagrams

**They are checkable claims.** Every box here corresponds to a number you can read from `renderer.info`, a profiler, or a frame recording. If the diagram says a cost lands in the rasteriser and the profile says the main thread, the diagram is wrong — fix it, then investigate.

**The level of abstraction.** One canvas, one renderer, one scene graph, one frame. The diagrams show graph structure, the frame loop, where costs land, and resource ownership. They do not show asset authoring, model optimisation, or the React binding's component patterns beyond where they touch the frame.

**What is deliberately omitted.** No shader source, no post-processing library configuration, no WebGL call sequences. Almost every 3D bug is a misunderstanding of one of two sentences, and these diagrams exist to make those two sentences undeniable: **the renderer is stateless per frame; the graph holds the state.**

**Conventions.**

| Mark | Meaning |
|---|---|
| `( )` cylinder | A GPU resource or an off-screen framebuffer |
| Solid arrow | The path work takes, or a synchronous call |
| Dashed arrow | A cost annotation, a defect path, or a resource that must be released |
| `stateDiagram-v2` | A lifecycle the application owns, not the engine |
| Subgraph | A scope: a thread, a loop mode, or a colour space |
| A `GATE:` or annotation | A rule the diagram encodes but cannot draw — read it as part of the figure |

## 2. The scene graph

```mermaid
graph TB
    SC["Scene<br/>the root Object3D"] --> G1["Group: robot<br/>a node with no geometry and no cost"]
    G1 --> G2["Group: arm"]
    G2 --> M1["Mesh: geometry plus material<br/>the only node type that draws"]
    G1 --> M2["Mesh"]
    SC --> CAM["Camera<br/>also an Object3D in the graph"]
    T["Transforms compose along the chain:<br/>position, quaternion, scale into matrixWorld<br/>applied top-down at updateMatrixWorld"] -.-> G2
    R1["add moves, it does not copy<br/>remove does not dispose"] -.-> G1
    R2["Depth is free; breadth is not<br/>fifty meshes of one geometry is fifty draw calls"] -.-> M1
```

**What this represents.** The one tree every scene is, and where transforms take effect.

**Significant elements.** `Object3D` is the only node type: `Mesh`, `Group`, `Camera`, `Light`, `Line`, and `Points` all inherit from it. The graph is a strict tree — one parent per node — and `parent` is read-only, changed only by `add` and `remove`. `Mesh` holds a geometry and a material and is the only node that produces a draw call. Transform properties are local; the composed world transform is derived, and `lookAt` must run after the parent's `updateMatrixWorld()` or it points at the wrong place.

**Why the design makes sense.** One geometry can back a thousand meshes. Share the geometry and the material and the scene becomes instancing material — a single `InstancedMesh` — rather than a draw-call problem. Conversely, a geometry created per mesh is a per-object VRAM leak with a name. Because `add` reparents rather than copies, two parents for one object is a bug in which one subtree silently vanishes from the render.

**Variants.** Do not call `scene.traverse()` in the frame loop; once is setup, every frame is a hidden O(n) tax that grows with the scene. Prefer named references or `getObjectByName`. Depth of empty groups is free and often makes the code readable; breadth of draw calls is not free and is what `InstancedMesh` is for.

**In the declarative binding.** `<primitive object={...} />` attaches an existing `Object3D` without the reconciler creating one, and it does not own the object's disposal. Anything that must survive a re-render with identity intact goes in `useMemo`; anything that is pure description goes in JSX. A `new THREE.MeshStandardMaterial()` written in a component body creates a new material and a new shader program on every render — which the profiler reports as "shader compile" and the budget feels as a frame hitch.

## 3. The render loop

```mermaid
graph LR
    subgraph "Continuous"
        A1["setAnimationLoop"] --> U["update the scene<br/>delta-clamped, allocated outside the loop"]
        U --> R1["render(scene, camera)"]
        R1 --> P["the browser presents"]
        P --> A1
    end
    subgraph "On demand — a static or slowly changing scene"
        A2["setAnimationLoop"] --> Q{"needsRender?"}
        Q -->|"yes"| R2["render once"]
        Q -->|"no"| A2
        INV["controls change, texture resolved, state changed"] -->|"invalidate()"| Q
    end
    VIS["visibilitychange: pause the loop<br/>a hidden tab renders nothing anyone can see"] -.-> A2
    DEL["A delta left unclamped: after a tab switch<br/>or a GC pause every animation teleports"] -.-> U
```

**What this represents.** The two loop modes, and what each one requires of you.

**Significant elements.** `setAnimationLoop` is the hook, not `requestAnimationFrame`: it synchronises with presentation, handles XR sessions, and is where flow control belongs. `delta` is in seconds and must be clamped — a tab switch otherwise produces a delta of seconds and teleports the scene. In the on-demand mode, `invalidate()` must be called for every change that affects the image, and a forgotten invalidate is a frozen scene with no error.

**Why on-demand is drawn as a mode, not an optimisation.** It is the single largest saving available to a static scene. A cube viewer that only moves when the user drags it should not run a render loop at full rate. In React Three Fiber this is `frameloop="demand"`, and the same obligation applies — the `invalidate` from `useThree` is the call.

**Variants.** Damped controls call `update()` every frame, which is incompatible with on-demand rendering unless damping is stopped — choose one, deliberately. Pause on `visibilitychange` regardless of the mode.

**The React Three Fiber form of the same loop.** `useFrame` registers a callback that runs once per rendered frame, before the render call — mutate the scene there and the mutation is in the frame you are about to see. The callback signature is `(state, delta)`, and `delta` is in seconds: use it, never a frame counter, for anything that must look the same at 30 fps and 120 fps. Priority orders callbacks, so physics-driven motion that must see the positions the animation callbacks just set runs at a higher priority. There is no React re-render inside a frame callback, which is the point and also why mesh state read during render is last frame's value.

## 4. The frame budget

```mermaid
graph LR
    JS["JavaScript<br/>update, animation, physics, raycasting<br/>on the main thread, competing with input"] --> UP["Upload<br/>geometry, texture, and buffer transfer"]
    UP --> DC["Draw calls<br/>CPU-to-GPU overhead, one per submitted mesh"]
    DC --> LIT["Lighting and shadow passes<br/>per fragment for each real-time light,<br/>one depth pass per shadow-casting light"]
    LIT --> PP["Post-processing<br/>each pass is a full-screen fragment shader"]
    PP --> COMP["Composite<br/>the canvas blended with the page"]
    COMP --> OUT["One presented frame"]
    B["16.6 ms at 60 fps<br/>every axis above competes for it"] -.-> JS
    DPR["A pixel ratio of 3 costs nine times<br/>the fragment work of 1"] -.-> LIT
    SHAD["Shader compilation is synchronous and blocks the frame:<br/>pre-compile in the loading state, not on first interaction"] -.-> DC
```

**What this represents.** Where the frame time can be spent, and which knob reduces which axis.

**Significant elements.** The order is the order of dependency, not of cost — the cost distribution is almost never even. `JS` is the axis that competes with input responsiveness, so a long task there is INP loss. `DC` is independent of geometry size: fifty small meshes is fifty calls and one `InstancedMesh` is one. `LIT` scales with lights, not geometry, so going from one to six dynamic lights costs nothing in triangles and everything in fragment shading. `PP` is the most expensive thing you can add to a scene that was already at budget.

**Why the budget is stated as numbers.** The numbers interact: 250k triangles with 200 draw calls and 6 shadow casters misses frame rate before the triangles matter. Raising one axis means lowering another. State the budget as a constant next to the code, before the asset is chosen, and measure it from `renderer.info` rather than estimating it.

**Variants.** Set `renderer.info.autoReset = false` when rendering more than once per frame — a shadow pass, a post-processing target, a minimap — or only the last render's numbers are counted. `memory.textures` counts uploaded textures, not VRAM. Profile on the target device class: a desktop profiling session against a mobile budget is the most reliable way to ship a scene that stutters on half your users.

## 5. The render-target and post-processing chain

```mermaid
graph LR
    SC["Scene"] --> RT1[("Render target<br/>an off-screen framebuffer")]
    RT1 --> PASS1["Pass 1: bloom<br/>a full-screen fragment shader"]
    PASS1 --> RT2[("Intermediate target<br/>ping-ponged between two")]
    RT2 --> PASS2["Pass 2: colour grading"]
    PASS2 --> OUT["Output framebuffer<br/>tone map, then output colour space"]
    NOTE["Each pass scales with pixels:<br/>bloom at 3x is nine times the cost of bloom at 1x"] -.-> PASS1
    DIS["renderTarget.dispose() on teardown"] -.-> RT2
    TONE["Tone mapping is in the material shader and costs almost nothing;<br/>bloom is a pass. They are not the same thing."] -.-> OUT
```

**What this represents.** What happens when the rendered image is not the presented image.

**Significant elements.** The scene renders into a render target rather than the screen; each pass is a full-screen fragment shader reading the previous target; the chain ends at the output framebuffer where tone mapping and the output colour space are applied. Ping-ponging between two targets is what makes a chain possible — you cannot read and write the same target in one pass.

**Why the chain is drawn as a chain.** Each link multiplies the pixel cost. A scene with bloom and no shadows reads better than a scene with shadows and a frame rate of 24, and if adding the pass means dropping the shadow budget, drop the pass. If the adding is meant to fix a dull scene, check the lighting first: bloom added as the fix for a lighting problem removes the frame budget and leaves the cause.

**Variants.** Tone mapping is not post-processing — it is applied in the material shader and is nearly free. Emissive is not bloom: an emissive material renders bright pixels, and bloom is the pass that makes them bleed. A `PMREMGenerator` used for image-based lighting has its own `dispose()` after `fromScene` or `fromEquirectangular`.

## 6. The GPU resource lifecycle

```mermaid
stateDiagram-v2
    [*] --> created: geometry, material, texture, render target constructed
    created --> uploaded: the first render transfers it to the GPU
    uploaded --> used: referenced by live meshes
    used --> disposed: dispose in the same cleanup that removed the object
    disposed --> [*]
    used --> leaked: removed from the graph without dispose
    leaked --> killed: the GPU process is terminated
```

**What this represents.** The lifecycle of every GPU resource, and the one transition that is missing by default.

**Significant elements.** `remove()` detaches from the graph and does not release anything — the method name tells you exactly what happens. The disposal transition is the one you must write, and it belongs in the cleanup function that removed the object, not in a later pass. The `leaked` branch is invisible until it is terminal: `memory.geometries` and `memory.textures` climb, VRAM grows, and the GPU process is eventually killed.

**Why the diagram ends in a failure state.** A GPU resource that is allocated and never released is a leak with the shape of a growing counter, and it only appears under load or on the second route change. React Three Fiber's reconciler disposes what it created — that is version-dependent behaviour, and it does not cover objects you created imperatively or share across instances.

**Variants.** Dispose every texture-valued material property, not just `map`: `normalMap`, `roughnessMap`, `aoMap`, `emissiveMap`, and `envMap` each hold GPU memory. Do not dispose a shared resource — if two meshes share a geometry, the first one's cleanup must not dispose it. Full teardown calls `renderer.dispose()` and loses the context.

## 7. The material and PBR input flow

```mermaid
graph LR
    AL["Albedo<br/>color and map, tagged SRGBColorSpace"] --> MF["Material inputs<br/>roughness and metalness, plus their maps"]
    MF --> SH["Shading<br/>direct lights plus image-based lighting"]
    SH --> TM["Tone mapping<br/>ACESFilmic, exposure, in the material shader"]
    TM --> OC["Output colour space<br/>SRGBColorSpace, applied by the renderer"]
    NM["normalMap, roughnessMap, metalnessMap, aoMap<br/>tagged NoColorSpace"] -.->|"per-pixel inputs"| SH
    ENV["scene.environment: one PMREM texture,<br/>the highest value per byte available"] -.->|"IBL"| SH
    BUG["An untagged sRGB albedo texture comes out<br/>too dark and too saturated"] -.-> AL
    BUG2["A normal or roughness map tagged sRGB<br/>shades the surface randomly"] -.-> MF
    MET["Pure metals need an environment map to be visible at all:<br/>metalness 1 with no IBL renders black"] -.-> SH
```

**What this represents.** What `MeshStandardMaterial` does with its inputs, in the order it does it.

**Significant elements.** Albedo is the reflectance for dielectrics and the specular tint for metals — which is why `metalness` is a switch between two physically different behaviours and not a "shininess" dial; `metalness: 0.5` gives a surface that obeys neither model. Roughness is the shininess, inverted. The shading step combines direct lights and image-based lighting, and IBL is what makes metalness work. Tone mapping applies a filmic rolloff, and the output colour space converts for display.

**Why the colour tags are on the diagram.** Three.js applies colour management automatically, and it only works if the textures are tagged correctly. The failure signature is specific: untagged sRGB albedo textures come out too dark and too saturated, because the renderer treats them as already-linear and then the lighting maths double-processes them. That is the "washed out" look nobody can attribute.

**Variants.** Choose the flatter material when the shading *is* the style: an isometric scene, a data visualisation, a wireframe, or a UI panel gains nothing from PBR, and `MeshBasicMaterial` or `MeshLambertMaterial` removes the entire lighting budget. Prefer the cheapest lighting that works: ambient and hemisphere lights are effectively one uniform each, a point light that casts shadows costs six depth passes, and an environment map supplies ambient from all directions with one texture.

Keep the material set small for a reason beyond quality: two `MeshStandardMaterial`s with different maps are two programs, and shader compilation is synchronous and blocks the frame. Warm up deliberately with `renderer.compileAsync` before the loading overlay is dismissed, so the compile cost is not on the first interaction.

## 9. Failure modes

- **Reading the frame-budget chain as a universal breakdown.** The proportions are per scene and per device.
- **Optimising the stage that looks heaviest** rather than the one the profiler names.
- **Assuming the on-demand render loop is safe for animated scenes.** It is not; it is for static ones.
- **Ignoring the disposal arrow.** A leaked GPU resource is invisible until the tab dies.
- **Taking the PBR flow as a reason to add every map.** Normals and AO have real cost and often no visible payoff.
- **Reading the scene-graph diagram as a guarantee about transform order.** Composition order is the caller's decision.

## 10. Related documents

| Document | Relationship |
|---|---|
| `skills/3d-development/references/threejs.md` | §1 the renderer, §2 the scene graph, §5 transforms, §8 the loop, §11 version-dependent behaviour |
| `skills/3d-development/references/react-three-fiber.md` | §1 `<Canvas>`, §3 `useFrame`, §4 `useThree` and `invalidate`, §5 attaching versus constructing |
| `skills/3d-development/references/performance.md` | §2 `renderer.info`, §8 pixel ratio, §9 on-demand rendering, §12 disposal |
| `skills/3d-development/references/lighting-and-materials.md` | §2 the material inputs, §3 shadow maps, §4 colour spaces, §5 tone mapping |
| `skills/3d-development/references/3d-model-optimization.md` | Decimation, LOD, instancing, merging, and texture compression |
| `skills/frontend/references/performance.md` | The DOM-side frame budget, long tasks, and layout shift on the same page |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §2 the budget and profiling evidence the handoff owes |
| `RULEBOOK/COMMUNICATION.md` §5 | The rule that governs every diagram in this file |