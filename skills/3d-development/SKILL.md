---
name: 3d-development
description: Use when building interactive 3D on the web — Three.js scenes, React Three Fiber components, shaders, lighting, model loading, 3D animation, physics, and render-budget decisions. Also use when deciding whether 3D is appropriate at all.
---

# 3D Development

## 1. Skill identity and objective

3D on the web is a rendering problem with a design goal. This skill covers how to build interactive scenes that load fast, run at frame rate, and degrade gracefully — and how to recognise when 3D is the wrong answer.

The objective is **appropriate assets and rendering budgets**, not maximum visual ambition. A heavy model without optimisation is not a better experience; it is an abandoned page.

## 2. Activation conditions

Load when:

- Building a Three.js or React Three Fiber scene
- Writing shaders (GLSL) or custom materials
- Loading and optimising 3D models
- Implementing 3D animation, camera control, or physics
- Deciding whether a feature needs 3D at all
- Diagnosing a scene that stutters, loads slowly, or drains battery

## 3. Engineering principles

1. **Decide whether 3D is necessary before building it.** 3D adds a renderer, a load cost, a battery cost, and an accessibility surface. If the same goal is achievable with a flat composition, a 2D treatment is the correct engineering decision.
2. **Budget before you build.** Triangle count, texture memory, draw calls, and shadow passes are budgets. Decide them from the target device, not from the asset.
3. **Optimise the asset, then the scene, then the shader.** Most 3D performance problems are asset problems.
4. **One renderer.** Three.js / React Three Fiber. Adding a second 3D library to a project doubles the payload for no benefit.
5. **Dispose everything.** Geometries, materials, textures, and render targets are GPU resources. Leaking them leaks GPU memory, which is invisible until the tab dies.
6. **Progressive loading, always.** A 3D scene must show something meaningful before the heaviest asset arrives.
7. **Design for the failure case.** WebGL unavailable, context lost, or a device too slow to hold frame rate are normal conditions, not edge cases.

## 4. Domain-specific technical requirements

- **Scene budget** — triangles, draw calls, textures, lights, shadow-casting lights, post-processing passes
- **Asset pipeline** — format, compression, LODs, and how each asset was reduced to meet the budget
- **Material and texture discipline** — which maps are actually needed; texture size; mipmaps; colour space
- **Lighting** — how many lights, which kind, and what each costs
- **Camera and interaction** — controls, limits, and how the user exits the interaction
- **Animation** — what moves, and by what mechanism
- **Physics** — whether a physics engine is needed, or whether simple integration suffices
- **Loading strategy** — what is synchronous, what streams, what shows while waiting
- **Accessibility** — what the 3D conveys to a user who cannot perceive it
- **Failure behaviour** — context loss, WebGL unavailable, low frame rate

## 5. Decision-making guidance

The first decision is whether 3D is appropriate. Answer these honestly:

- **Does 3D communicate something a flat composition cannot?** Spatial relationship, form, scale, or a genuinely spatial interaction.
- **What is the target device?** A desktop-only showcase and a phone-first product page have different budgets by an order of magnitude.
- **What is the load budget?** A 3D scene that arrives after the user has left has shipped nothing.
- **What does 3D cost the user** in battery, data, and accessibility?
- **Is the content static?** A static visualisation does not need a runtime renderer.

**If the answer is "3D is not necessary," say so and build the 2D version.** That is a valid and frequently correct outcome, not a failure to deliver the request.

For animation within the scene, cross-reference `skills/animations/SKILL.md` — the mechanism-selection table and the purpose rule apply unchanged.

## 6. Native language/framework capabilities

- **Three.js** — the renderer, scene graph, materials, and loaders
- **React Three Fiber** — declarative Three.js in a React tree; the right choice for React projects
- **GLSL shaders** — custom materials when the built-ins cannot express the look
- **`@react-three/drei`** — the common helpers (controls, loaders, environment, text) that save writing them
- **WebGL2** — the API surface the renderer targets; know that it is not universally available
- **CSS 3D transforms** — for genuinely flat content that needs depth, without a renderer

## 7. Recommended implementation patterns

- **A budget first**: target triangles, texture memory, draw calls, and lights, written down before the asset is chosen.
- **Asset reduction over runtime tricks**: decimate, resize textures, bake what can be baked, merge static meshes.
- **Instanced rendering** for repeated objects. Fifty meshes of the same geometry is fifty draw calls; an instance is one.
- **Level of detail** where the camera distance varies.
- **Sensible culling**: rely on frustum culling, and avoid putting the whole world in one bounds object.
- **Lights sparingly**: real-time lighting is expensive; prefer baked lighting and a small number of dynamic lights.
- **Post-processing last**, and never as a substitute for a good render.
- **`on-demand` rendering** where the scene is static — render only when something changes, which is often the single largest saving available.
- **Progressive load**: placeholder → low-poly → full, with each step independently presentable.

## 8. Anti-patterns

- **Shipping an unoptimised model.** The most common 3D delivery failure.
- **A raw 1:1 export from a DCC tool** into a web scene.
- **Hundreds of separate draw calls** for repeated geometry instead of instancing.
- **Many real-time shadow-casting lights.** Each one is a render pass.
- **Full-screen post-processing chains** on a mobile budget.
- **No disposal** — every material, geometry, and texture leaks.
- **A single render loop that never stops**, including when the scene is static or the tab is hidden.
- **Loading everything before showing anything.**
- **No fallback** when WebGL is unavailable.
- **3D where a flat treatment would have communicated the same thing.**

## 9. Good and bad examples

### Bad — unoptimised, undisposed, always-on

```tsx
// One 4M-triangle mesh, 4K textures, 6 shadow-casting lights,
// a render loop that never pauses, and nothing disposed on unmount.
function Scene({ model }) {
  return (
    <Canvas shadows dpr={[1, 3]}>
      <ambientLight />
      {[...Array(6)].map((_, i) => (
        <directionalLight key={i} castShadow position={[i, i, i]} />
      ))}
      <Model url="/massive-model.glb" />
    </Canvas>
  );
}
```

### Better — budgeted, instanced, pausable, disposed

```tsx
const TRIANGLE_BUDGET = 250_000;   // mobile-class target

function Scene({ items }) {
  return (
    <Canvas
      shadows="soft"
      dpr={[1, 1.5]}                       // capped: never render above the budget need
      frameloop="demand"                   // render only when something changes
      gl={{ antialias: true, powerPreference: "high-performance" }}
    >
      <hemisphereLight intensity={0.4} />   {/* one cheap light */}
      <directionalLight castShadow position={[5, 8, 3]} shadow-mapSize={1024} />
      <Suspense fallback={<Placeholder />}>
        <Model url="/model-mobile.glb" />    {/* pre-reduced to TRIANGLE_BUDGET */}
      </Suspense>
      <Instances items={items} />            {/* one draw call, not fifty */}
    </Canvas>
  );
}
```

The differences are decisions, not style: a stated budget, geometry reduced offline, a capped pixel ratio, an on-demand render loop, one shadow caster, and instancing for repetition.

## 10. Performance considerations

- **Frame budget is the budget.** Every millisecond is spent on something: geometry upload, shader compilation, draw calls, lighting, post-processing.
- **Draw calls** — merge and instance. Each call is CPU-to-GPU overhead independent of its size.
- **Triangles** — decimate. Past a point, more triangles do not make a visible difference at the target resolution.
- **Texture memory** — resize to what the screen actually shows; use compression; avoid unnecessary maps.
- **Lights and shadows** — each dynamic light and each shadow map is a pass. Bake lighting where it does not change.
- **Shader compilation** — stutters on first frame; warm up or split materials to avoid a visible hitch.
- **Pixel ratio** — rendering at 3× DPI costs 9× the pixels. Cap it by device.
- **On mobile, verify on the device.** A profiler on a desktop GPU will not reveal a mobile bottleneck.

Cross-reference `skills/3d-development/references/performance.md` for the full budget methodology, and `skills/animations/references/performance.md` for the composite-property rules that apply to any UI motion layered over the scene.

## 11. Security considerations

- **User-supplied 3D assets are untrusted files.** Validate type, size, and count; serve from a separate origin so uploaded content cannot execute in your application's origin (`RULEBOOK/SECURITY.md` §9).
- **Shader source and model files can carry payloads** if constructed maliciously; treat any externally-fetched shader or asset as input.
- **A model's contents are not guaranteed by its format.** A `.glb` can reference external URIs — validate the loading path.
- **3D never creates a security boundary.** An element hidden behind a mesh, or a control only reachable by dragging in 3D, must have an accessible equivalent.

## 12. Testing expectations

- **Visual evidence must be a real render.** Under `RULEBOOK/DELIVERY-STANDARDS.md` §4, a screenshot of the running scene — never a mockup or a rendered image of the design.
- **Test on the target device class**, at the target resolution, with the real content. Desktop numbers do not transfer.
- **Test the loading path**: placeholder, partial, complete, and the failure when an asset 404s.
- **Test interaction**: rotation limits, zoom limits, touch on the device, and exiting the interaction.
- **Test the fallback**: no WebGL, context lost, reduced frame rate.
- **Assert on behaviour** — that the model is present, that controls are bounded — not on scene internals.
- **Record the measured budget**: triangles, draw calls, texture memory, and frame time. A budget you did not measure is a guess.

## 13. Related skills

| Skill | Relationship |
|---|---|
| `skills/frontend/references/performance.md` | The general frame-budget discipline |
| `skills/animations/SKILL.md` | Motion, easing, interruption, and reduced motion |
| `skills/frontend/references/react.md`, `nextjs.md` | The React tree the scene lives in |
| `skills/design/references/motion-design.md` | Motion as part of the visual language |
| `skills/design/references/visual-hierarchy.md` | What the 3D conveys, compositionally |
| `skills/product-engineering/references/engineering-quality-review.md` | The 3D row of the quality matrix |
| `skills/product-engineering/references/technology-selection.md` | Why Three.js / R3F, and when a 2D treatment is right |

## 14. Required reference documents

| Reference | Provides | Read when |
|---|---|---|
| `references/core.md` | The entry framework: budgets, the pipeline, and the decision order | Starting any 3D work |
| `references/threejs.md` | The renderer, scene graph, cameras, and the core API | Building a scene from scratch |
| `references/react-three-fiber.md` | Declarative R3F, the React reconciler, and its lifecycle | 3D inside a React project |
| `references/shaders.md` | GLSL, uniforms, and the render pipeline | Writing custom materials |
| `references/lighting-and-materials.md` | Light types, shadow maps, PBR inputs, and their costs | Making the scene legible |
| `references/3d-model-optimization.md` | Decimation, LODs, texture budgets, instancing, glTF pipeline | Any scene that is too slow or too heavy |
| `references/animation.md` | Scene animation, skeletal and morph targets, camera moves | Making the scene move |
| `references/physics.md` | Rigid bodies, collision, and when a physics engine is overkill | Adding physical interaction |
| `references/interaction.md` | Controls, raycasting, dragging, and exiting the interaction | User interaction in 3D |
| `references/performance.md` | The full render-budget methodology and profiling | Any scene that stutters |

## 15. Completion and quality criteria

A 3D implementation is complete when:

- [ ] The decision to use 3D was justified against a flat alternative, and stated.
- [ ] A budget exists — triangles, draw calls, texture memory, lights — and the asset was reduced to meet it.
- [ ] The asset was optimised offline, not compensated for at runtime.
- [ ] Repeated geometry is instanced, not duplicated.
- [ ] Lighting is baked where static; shadow casters are few.
- [ ] The render loop pauses when the scene is static or the tab is hidden.
- [ ] Loading is progressive, with something meaningful visible before the heaviest asset.
- [ ] Everything is disposed on unmount.
- [ ] No-WebGL and context-loss paths were exercised.
- [ ] Frame rate verified **on a device of the target class**, with real content, and the numbers recorded.
- [ ] The visual evidence is a real render, per `RULEBOOK/DELIVERY-STANDARDS.md` §4.
- [ ] 3D content has a non-3D accessible equivalent.

**Reference sources:** Three.js https://threejs.org/docs/ · React Three Fiber https://r3f.docs.pmnd.rs/ · React https://react.dev/