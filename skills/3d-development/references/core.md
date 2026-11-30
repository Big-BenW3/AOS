# 3D Development — The Core Discipline

3D on the web is a rendering problem with a design goal. Everything in this skill serves one outcome: scenes that load fast, hold their frame rate on the target device, degrade gracefully, and communicate something a flat composition could not. A scene that does only the last of those has not shipped.

This document is the entry point. Read it before any other reference in this folder, and before you write a line of scene code.

## 1. When to load this skill

Load `skills/3d-development` when the work involves any of:

- Building a Three.js or React Three Fiber scene
- Writing GLSL or a custom material
- Loading, converting, or reducing a 3D asset
- Implementing 3D animation, camera control, or physics
- Deciding whether a feature needs 3D at all
- Diagnosing a scene that stutters, loads slowly, or drains battery

Load only the references the task actually needs. `core.md` for the framing, `threejs.md` or `react-three-fiber.md` for mechanics, and the specific reference for the specific problem.

## 2. Rule one: 3D must be justified against a flat alternative

**Never build a scene because the request said "3D" or because the technology is available.** State the justification in one sentence before implementation, and record it. The test is not "is 3D impressive" but "does 3D communicate something a flat composition cannot."

The things 3D genuinely communicates:

| 3D is justified when it conveys | Example |
|---|---|
| Spatial relationship between parts | A mechanical assembly where position and occlusion carry the meaning |
| Form and shape at arbitrary viewing angles | A product the user should be able to turn over |
| Scale, relative to a known reference | A building model next to a human figure |
| A genuinely spatial interaction | Rotating a molecule, examining a room from inside, placing furniture |
| Volumetric or physical behaviour | Deformation, refraction, fluid behaviour, a physical simulation |

If none of those apply, build the flat version. **Say so in the handoff.** Per `RULEBOOK/CORE.md` §4, substituting 3D for a flat treatment on your own authority is a Level 3 decision (it changes what the user experiences), not an implementation detail — raise it, do not quietly deliver the cheaper scene.

Two cases recur and are worth naming:

- **"Can you make it 3D?"** — usually the honest answer is that a hero image with depth and motion communicates the same thing at a fraction of the load cost. CSS 3D transforms (`transform-style: preserve-3d`, `perspective`) give genuinely flat content depth without a renderer.
- **"Is the content static?"** — a static visualisation with a fixed camera is a rendered image or a video, not a runtime WebGL scene. Render it once, ship the still, and delete the renderer.

## 3. The render budget

A render budget is a set of numbers, chosen **before the asset is chosen**, that the shipped scene must meet. It is a constraint on the asset, not a description of it. Write it down next to the code; a budget that exists only in the conversation is not a budget.

The five axes:

| Axis | What it means concretely | Rule of thumb for a mobile-class target |
|---|---|---|
| **Triangles** | Vertex count submitted per frame, across all visible geometry | ≤ 250,000 total; ≤ 30,000 per hero object |
| **Draw calls** | One `drawElements`/`drawArrays` per unique mesh+material combination | ≤ 100; ≤ 30 for repeat geometry via instancing |
| **Texture memory** | VRAM held by uploaded textures, i.e. width×height×(bytes per pixel including mipmaps) | ≤ 128 MB on mobile, ≤ 256 MB desktop |
| **Lights** | Real-time lights whose contribution is evaluated per fragment in the lit pass | ≤ 2 dynamic; prefer 1 hemisphere + 1 directional |
| **Shadow passes** | Extra depth-only render passes, one per shadow-casting light | 1, and only what visibly needs it |

Three facts make this a budget rather than a wish list:

1. **The numbers interact.** A 250k-triangle scene with 200 draw calls and 6 shadow-casting lights will miss frame rate before the triangles matter. Raise one axis and you must lower another.
2. **You choose the budget from the device, not from the asset.** A 4M-triangle "hero" model is not a budget; it is a failure with a name. See §12 of `skills/3d-development/SKILL.md` — the asset gets reduced to the budget, offline.
3. **Only a measured number counts.** `renderer.info` is where you read it, per `references/performance.md`. An unmeasured budget is a guess that will lose to the asset.

## 4. The decision order

Work in this order. Skipping forward is the most expensive mistake available in 3D work.

```text
1. Is 3D necessary?        → If no, stop and build the flat version. (§2)
2. What is the budget?     → Triangles, draws, textures, lights, shadows. From the target device. (§3)
3. What is the asset?      → Format, source, and how it will be reduced to meet the budget. (references/3d-model-optimization.md)
4. What is the scene?      → Graph, camera, lights, instancing, culling, loading order. (references/threejs.md, lighting-and-materials.md)
5. What is the shader?     → Only if the built-in materials cannot express the look. (references/shaders.md)
```

The order encodes a cost hierarchy: **asset first, scene second, shader last.** Most "the scene is slow" tickets are asset problems that were going to be compensated for at runtime with a shader trick. That compensation never works — it adds per-frame cost to a frame that was already over budget.

## 5. The WebGL capability question

**WebGL is not universally available, and a missing or failed context is a normal condition, not an edge case.** `skills/3d-development/SKILL.md` §3.7 makes graceful degradation a principle; this is how you implement it.

Three.js ships different entry points for exactly this reason. Use the module build and check support before you construct a renderer:

```ts
import { WebGLRenderer } from "three";

function createRenderer(canvas: HTMLCanvasElement): WebGLRenderer | null {
  try {
    const probe = document.createElement("canvas").getContext("webgl2");
    if (!probe) return null;                    // no WebGL2 — fall back, or serve a 2D experience
    probe.getExtension("WEBGL_lose_context")?.loseContext(); // release the probe immediately
    return new WebGLRenderer({ canvas, antialias: true });
  } catch {
    return null;                                // context creation can throw on some drivers
  }
}
```

Then handle the two failure modes that occur after a successful start:

- **Context lost.** Listen for `webglcontextlost` on the canvas, call `preventDefault()` to allow restoration, and drop references to GPU resources; on `webglcontextrestored`, re-upload or reload the scene.
- **Context creation refused.** Render the fallback immediately — a poster image, a static composition, or an explicitly-2D feature. Never a blank rectangle.

```ts
canvas.addEventListener("webglcontextlost", (event) => {
  event.preventDefault();                       // required, or the context will not be restored
  onSceneSuspend();
});
canvas.addEventListener("webglcontextrestored", () => onSceneRebuild());
```

Decide the fallback's content with the product, not alone: the fallback is what a large slice of users will actually see. In React Three Fiber you can gate the whole `<Canvas>` behind a support check and a `Suspense` boundary so the fallback renders synchronously.

## 6. How this skill relates to the rest of the system

| Document | Relationship |
|---|---|
| `skills/frontend/references/performance.md` | The general frame-budget discipline this skill specialises. Read it for the React/DOM half of any page that also contains a scene. |
| `skills/animations/SKILL.md` | **Motion inside a scene.** Its mechanism-selection table and its purpose rule apply unchanged: motion orients, explains, confirms, or gives physicality — otherwise it is noise. Read `skills/animations/references/performance.md` for composite-property rules on any UI motion layered over the scene. |
| `skills/design/references/motion-design.md` | Motion as part of the visual language; camera moves inherit its easing and duration rules. |
| `skills/design/references/visual-hierarchy.md` | What the 3D must convey, compositionally. Lighting and framing are hierarchy decisions. |
| `skills/product-engineering/references/technology-selection.md` | Why Three.js / R3F over the alternatives, and the dependency-justification test applied to every addon and physics engine. |
| `skills/product-engineering/references/engineering-quality-review.md` | The 3D row of the review matrix. |
| `RULEBOOK/CODE-QUALITY.md` | §3 type safety, §4 implementation quality, §5 bloat. A scene file with no boundary between asset loading, graph construction, and frame logic fails §2's one-responsibility test. |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.11 performance awareness, §3 the anti-overengineering rules — which apply to every addon, helper, and post-processing pass. |
| `RULEBOOK/SECURITY.md` | §9 for any user-supplied asset path, §16 for the pre-delivery checklist. |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §4 — the evidence for a 3D change is a screenshot of the running scene, never a mockup or a render of the design. |

One rule of composition: **one renderer.** Adding a second 3D library to a project doubles the payload for no benefit (`SKILL.md` §3.4).

## 7. Which reference to read

| Situation | Reference |
|---|---|
| Starting any 3D work | `references/core.md` (this file) |
| Building a scene from scratch without React | `references/threejs.md` |
| 3D inside a React project | `references/react-three-fiber.md` |
| Writing a custom material or GLSL | `references/shaders.md` |
| The scene looks wrong, flat, or too dark | `references/lighting-and-materials.md` |
| Anything is too slow, or too heavy to load | `references/3d-model-optimization.md`, then `references/performance.md` |
| The scene must move | `references/animation.md` |
| Adding physical interaction | `references/physics.md` |
| The user must reach into the scene | `references/interaction.md` |

## 8. The load path is part of the feature

A 3D scene must show something meaningful before the heaviest asset arrives (`SKILL.md` §3.6). Loading is a designed state, not a gap between "requested" and "ready":

1. **Immediate** — the canvas mounts, the background and lighting are already correct, and a placeholder occupies the asset's place.
2. **Fast** — a low-poly or blurred proxy (50k triangles, 512px textures) that is squashed to fit the placeholder's place.
3. **Complete** — the reduced full asset replaces the proxy at the same world transform.

Each step is independently presentable. If step 3 fails, the user is still looking at step 2. Test all four states — placeholder, partial, complete, and the 404 — per `SKILL.md` §12.

## 9. Reference sources

- Three.js: https://threejs.org/docs/
- React Three Fiber: https://r3f.docs.pmnd.rs/
- `@react-three/drei`: https://drei.docs.pmnd.rs/
- glTF 2.0 specification: https://registry.khronos.org/glTF/

Where this skill states a default, a flag, or a behaviour that has changed across releases — light intensity semantics, `WebGLRenderer` parameter defaults, R3F's React version support — treat it as version-dependent and confirm against the installed version's migration guide. `RULEBOOK/PROBLEM-SOLVING.md` §5 governs how unverified claims are labelled.

## Failure modes

- **Building 3D because the request said 3D.** A "3D hero" that is a flat composition in disguise costs a renderer, a load, and an accessibility surface for nothing.
- **No stated justification.** The decision was made implicitly by whoever typed the code first, and nobody can defend it at review.
- **The budget chosen after the asset.** The model arrives, the number is written down to describe it, and the frame rate is someone else's problem.
- **Budgets measured on a desktop GPU and shipped to phones.** An order-of-magnitude error, in the direction that cannot be fixed in a bugfix.
- **Jumping to a shader to fix an asset problem.** The expensive asset is still expensive; now there is a custom material to maintain too.
- **No WebGL check, or a check with no fallback content.** The fallback is a blank rectangle on a device class you never tested.
- **`webglcontextlost` swallowed.** The tab dies on context loss with no restoration path, and the QA report says "randomly stopped working."
- **Everything loads before anything renders.** The user has already left; the renderer only ever ran on the developer's machine.
- **A second 3D library added for one feature.** Double payload, two sets of disposal rules, one codebase.