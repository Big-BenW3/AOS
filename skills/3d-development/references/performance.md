# Performance — The Render Budget Methodology

A render budget is a set of numbers you commit to before the asset is chosen, and then hold the shipped scene against. This document is the methodology: how to state the budget, how to measure against it, which knobs reduce which axis, and how to verify on the device that actually matters.

The budget's definition and the decision order that precedes it are in `core.md` §3–4. The asset-side reductions are in `references/3d-model-optimization.md`. This file is what you do after there is a scene.

## 1. State the budget, then measure

Write the numbers down, next to the code, before the asset is chosen:

```ts
// Budget — phone-class target, verified on [device] on [date]. Do not raise without a measurement.
export const BUDGET = {
  triangles: 250_000,
  drawCalls: 100,
  textureMemoryMB: 128,
  lights: 2,
  shadowCasters: 1,
  frameTimeMs: 16.6,        // 60 fps on the target device
};

export function checkBudget(info: THREE.WebGLRenderer["info"]) {
  return {
    triangles: info.render.triangles <= BUDGET.triangles,
    drawCalls: info.render.calls <= BUDGET.drawCalls,
    geometries: info.memory.geometries,
    textures: info.memory.textures,
  };
}
```

Two rules make this a budget rather than a comment:

1. **The numbers interact.** 250k triangles with 200 draw calls and 6 shadow casters misses frame rate before the triangles matter. Raising one axis means lowering another.
2. **An unmeasured budget is a guess that will lose to the asset.** Every number below comes from `renderer.info` or a profiler, not from an estimate.

## 2. `renderer.info`

The renderer reports what it actually submitted. This is the primary instrument.

```ts
renderer.info.autoReset = false;             // reset manually, so a render pass is fully counted

renderer.render(scene, camera);

const { render, memory } = renderer.info;
console.log({
  calls: render.calls,            // draw calls this frame
  triangles: render.triangles,    // triangles submitted (post-cull, pre-raster)
  lines: render.lines,
  points: render.points,
  geometries: memory.geometries,  // live geometry objects — includes un-disposed ones
  textures: memory.textures,      // live GPU textures — includes un-disposed ones
});

renderer.info.reset();            // then reset for the next pass
```

| Field | What it tells you | The action it implies |
|---|---|---|
| `render.calls` | Draw call count | Instance or merge (`3d-model-optimization.md` §6–7) |
| `render.triangles` | Submitted triangles | Decimate, add LOD, tighten frustum culling |
| `memory.geometries` | Live geometries | Dispose on unmount — a rising number is a leak |
| `memory.textures` | Live textures | Dispose on unmount; check for textures uploaded and never released |

**`renderer.info.autoReset = false` when you render more than once per frame** (a shadow pass counted separately, a post-processing render target, a minimap). The default resets at the start of every `render()`, so a second render overwrites the first's numbers.

**`memory.textures` counts every uploaded texture, not the VRAM.** For VRAM, use the renderer's texture memory instrumentation or the Chrome GPU tab.

## 3. Profiling tools

| Tool | Use for |
|---|---|
| `stats.js` | FPS, frame time, and memory; the fastest signal that a budget is missed |
| Chrome DevTools → **Performance** | Frame-by-frame breakdown: which JS function, which layout, which paint |
| Chrome DevTools → **Rendering → Frame Rendering Stats** | FPS, GPU memory, and a live frame graph |
| `chrome://gpu` | Which renderer is active, and whether the compositor is falling back to software |
| `renderer.getContext().getExtension("WEBGL_debug_renderer_info")` | The actual GPU string, so "tested on a device" means a specific device |
| Spector.js / WebGL Inspector | Frame capture with per-draw-call state; the tool for shader and state bugs |

**Profile on the target device class.** A desktop profiling session against a mobile budget is the single most reliable way to ship a scene that stutters on half your users (`SKILL.md` §10).

## 4. First-frame and shader-compilation hitches

The first frames are disproportionate: geometry upload, shader compilation, and (in a loader pipeline) decode. This is where a scene "stutters only at the start" comes from.

- **Shader compilation is synchronous and blocks the frame.** A `ShaderMaterial` or an `onBeforeCompile` patch compiles on first use, and a complex fragment shader can take tens of milliseconds.
- **Warm up deliberately.** Render the material off-screen once, or pre-compile the programs before the user can interact:

```ts
// Pre-compile before the loading overlay is dismissed, so the compile cost is not on the first interaction
renderer.compileAsync(scene, camera).then(() => hideLoadingOverlay());
```

`renderer.compileAsync` returns a promise and avoids blocking a single frame with the whole compilation. It is **version-dependent** — confirm the method exists in your installed version; older releases have `renderer.compile(scene, camera)` instead.
- **Split materials so programs are not recompiled.** Two `MeshStandardMaterial`s with different maps are two programs. Sharing material *configuration* where possible reduces the program count.
- **The first texture upload is also a hitch.** Upload during the loading state, not on first render.
- **`THREE.Vector3`/`Quaternion` allocation in the loop** also shows up as a first-frame-adjacent GC pause. Allocate once, outside the loop.

## 5. Draw-call reduction

A draw call is CPU-to-GPU overhead independent of how much geometry it carries. Fifty small meshes is fifty calls; one `InstancedMesh` is one.

- **Instance repeated geometry** (`3d-model-optimization.md` §6). The single most effective draw-call reduction.
- **Merge static geometry that shares a material** (§7 there). Remember the culling trade-off.
- **Share materials.** Two meshes with identical material configuration can share one material object; differing configuration means differing programs.
- **Set `castShadow` only where needed.** Every shadow caster is a draw call in a separate pass.

## 6. Triangle reduction

- **Decimate offline** (`3d-model-optimization.md` §2) — the only reduction that is free at runtime.
- **Add LOD where camera distance varies** (§3 there).
- **Tighten frustum culling.** It is on by default; the failure is putting a whole level in one bounds object so it never culls.
- **Fewer segments on procedural geometry.** A sphere appearing 200px on screen does not need 48 width segments (`threejs.md` §4).

## 7. Texture-memory reduction

- **Resize to screen coverage** (`3d-model-optimization.md` §4). This is usually a bigger win than compression.
- **KTX2/Basis** (§5 there), which is the only way to reduce VRAM held rather than download size.
- **Drop unused maps.** `roughnessMap` on a uniformly rough surface; a 4K `specularMap` on a `metalness: 0` mesh.
- **Aspect-correct mipmaps.** Mipmaps cost ~33% extra and improve both quality and cache behaviour; the exception is a texture that is never minified.

## 8. Device pixel ratio, and its 9× cost

`dpr` multiplies pixels, and fragment cost scales with pixels.

| DPR | Pixels vs. 1× | When it is right |
|---|---|---|
| 1 | 1× | Mobile, or any fill-rate-bound scene |
| 1.5 | 2.25× | A reasonable desktop compromise |
| 2 | 4× | Retinal-quality desktop where fill rate allows |
| 3 | **9×** | Almost never for a full-screen 3D scene |

```ts
renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
```

```tsx
<Canvas dpr={[1, 1.5]} />   {/* R3F: a range, not a number — clamped to the maximum */}
```

- **A pixel ratio of 3 costs nine times the fragment work of 1.** At 3×, a scene that held 60 fps at 1× holds roughly 7 fps — the frame budget is spent entirely in the rasteriser.
- **Post-processing passes scale with pixels too.** Bloom at 3× is nine times the cost of bloom at 1×.
- **A capped range is better than a fixed number** — `[1, 2]` gives a mid-range device something between, and gives the cheapest device the floor.
- **Antialiasing interacts.** MSAA at a high pixel ratio is the same cost spent twice; consider a lower DPR with `antialias: true` instead of a higher DPR without it.

## 9. On-demand rendering

Render only when something changed. For a static or slowly-changing scene this is often the largest single saving available (`SKILL.md` §7).

```tsx
<Canvas frameloop="demand">   {/* renders only when invalidate() is called */}
```

```ts
// Plain Three.js
let needsRender = true;
const invalidate = () => { needsRender = true; };

renderer.setAnimationLoop(() => {
  if (!needsRender) return;
  renderer.render(scene, camera);
  needsRender = false;
});

controls.addEventListener("change", invalidate);      // any change that affects the image
```

- **`frameloop="demand"` requires an `invalidate()` call for every change that affects the image.** Controls, animation state, hover state, a resolved texture. A forgotten invalidate is a frozen scene with no error.
- **Damped controls require `update()` every frame**, which is incompatible with on-demand rendering unless you stop damping. Choose one.
- **Pause on `visibilitychange`** regardless — a hidden tab renders nothing anyone can see (`threejs.md` §8).

## 10. Power preference and context flags

```ts
const renderer = new THREE.WebGLRenderer({
  powerPreference: "high-performance",   // favour the discrete GPU on dual-GPU laptops
  antialias: true,
  alpha: false,                          // a transparent canvas forces a composite every frame
  stencil: false,                        // unless your post-processing needs it
  depth: true,
});
```

`powerPreference` is a **hint, not a guarantee** — the browser may ignore it, and it is not a licence to exceed the budget. `alpha: true` is a real per-frame cost on a full-screen canvas: leave it off unless the page must show through.

## 11. Verify on a real device of the target class

The budget is a claim until it is measured on hardware.

- **Record the device**, the OS, the browser, and the GPU string. "Verified on mobile" is not a measurement; "60 fps sustained over 60s on [device], 96k triangles, 38 calls, 21 MB textures" is.
- **Measure with the real content.** Placeholder geometry has no materials, no textures, and no morph targets; a scene that holds frame rate with the placeholder tells you nothing about the scene.
- **Measure sustained, not the first frame.** Thermal throttling shows up after thirty seconds. Profile for a minute.
- **Test the failure path too**: no WebGL, context lost, and a device below the target class (`core.md` §5, `SKILL.md` §12).
- **Report the numbers in the handoff** (`RULEBOOK/DELIVERY-STANDARDS.md` §2.2 — what you ran, and the actual result).

## 12. Disposal discipline

Every GPU resource you allocate is leaked if it is not explicitly released. This is invisible until the GPU process is killed.

```ts
function disposeObject(obj: THREE.Object3D) {
  obj.traverse((child) => {
    const mesh = child as THREE.Mesh;
    mesh.geometry?.dispose();
    const material = mesh.material;
    if (Array.isArray(material)) material.forEach((m) => disposeMaterial(m));
    else if (material) disposeMaterial(material);
  });
}

function disposeMaterial(material: THREE.Material) {
  for (const value of Object.values(material)) {
    // Every texture-valued property must be disposed individually
    if (value && (value as THREE.Texture).isTexture) (value as THREE.Texture).dispose();
  }
  material.dispose();
}
```

| Resource | Dispose call | Leak symptom |
|---|---|---|
| Geometry | `geometry.dispose()` | `memory.geometries` climbs |
| Material | `material.dispose()` | Programs and uniforms retained |
| Texture | `texture.dispose()` | `memory.textures` climbs; VRAM grows |
| Render target | `renderTarget.dispose()` | Framebuffer and its attachments leak |
| `PMREMGenerator` | `pmrem.dispose()` after `fromScene`/`fromEquirectangular` | The generator's internal resources stay alive |
| Animation mixer | `mixer.stopAllAction()` | Actions keep advancing a disposed object |
| Physics body | `world.removeRigidBody(body)` | Simulation runs forever (`references/physics.md` §10) |

- **Dispose on unmount, in the same cleanup function that removed the object.** React Three Fiber's `useEffect` cleanup is the natural place; in plain Three.js, dispose at the point you `remove()`.
- **Dispose every texture-valued material property**, not just `map`. `normalMap`, `roughnessMap`, `aoMap`, `emissiveMap`, `envMap` — each holds GPU memory.
- **Do not dispose a shared resource.** If two meshes share a geometry, the first one's cleanup must not dispose it. Track sharing explicitly or dispose at the parent scope.
- **`renderer.dispose()`** on full teardown, and lose the context if the scene is being destroyed entirely.

## Failure modes

- **A budget stated after the asset was chosen**, so the numbers describe what arrived instead of constraining it.
- **Numbers never measured**, so "under budget" is a belief that loses to the first real device.
- **A high DPR left in place** because the desktop looks fine: nine times the fragment cost, invisible until the phone.
- **`renderer.info.autoReset` left on** with two renders per frame, so only the last one is counted and the first pass's cost is invisible.
- **A forgotten `invalidate()`** in a `frameloop="demand"` scene, freezing it with no error.
- **Damped controls in an on-demand scene**, so the scene renders once and then stops.
- **No `visibilitychange` pause**, rendering a full scene for minutes in a background tab.
- **Shader compile cost on the first user interaction** instead of in the loading state.
- **`memory.geometries` and `memory.textures` climbing** over a navigation cycle, which is the definition of the leak.
- **Disposing a geometry shared by another live mesh**, which turns a leak into a rendering bug.
- **Disposing the material but not its textures**, so VRAM still climbs.
- **Profiling on a desktop GPU and shipping to phones**, then reporting the desktop numbers.
- **A release build with `renderer.debug.checkShaderErrors` and verbose logging left on.**