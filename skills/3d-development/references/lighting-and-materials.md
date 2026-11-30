# Lighting and Materials

Lighting is the difference between a scene that reads as an object in a space and a scene that reads as a grey shape. It is also the single most common source of a missed frame budget: every real-time light is evaluated per fragment in the lit pass, and every shadow-casting light adds a whole render pass.

Read this when the scene looks flat, plastic, wrong-coloured, or when the budget shows lights as the expensive axis. For the budget framework itself, see `core.md` §3 and `performance.md` §2.

## 1. The light types and what each costs

```ts
scene.add(new THREE.HemisphereLight(0xbfd4ff, 0x30251c, 0.8));
const key = new THREE.DirectionalLight(0xffffff, 2.0);
key.castShadow = true;
```

| Light | How it works | Real-time cost | Shadow cost |
|---|---|---|---|
| `AmbientLight` | Adds a constant term to every fragment, direction-independent | Free (one uniform) | None |
| `HemisphereLight` | Interpolates a sky colour from above and a ground colour from below along the normal | Free (one uniform) | None |
| `DirectionalLight` | One direction, no position, evaluated as if at infinity | One light in the lit shader | **One** depth pass, one map |
| `PointLight` | Radiates from a point, distance falloff, `distance`/`decay` | One light | **Six** depth passes (cube map) |
| `SpotLight` | Cone from a point, `penumbra`, `angle` | One light | **One** depth pass |
| `RectAreaLight` | A lit rectangle; physically correct diffuse only | One light, expensive shader | **Cannot cast shadows** |

Three facts that decide most lighting budgets:

1. **`AmbientLight` and `HemisphereLight` are the cheapest lighting available.** They are effectively one uniform each. A scene lit entirely by one hemisphere light plus an environment map is a legitimate look and costs almost nothing.
2. **A point light that casts shadows costs six passes.** Use a spot or a directional light for anything that must cast a shadow.
3. **Lights are independent of geometry.** Going from 1 to 6 dynamic lights costs nothing in triangles and everything in fragment shading and shadow passes. That is why the budget axis exists separately (`core.md` §3).

### The practical default

One ambient/hemisphere light for fill, one directional light for shape and a single shadow map, and an environment map for what the hemisphere light cannot fake. That is three light contributions, one shadow pass, and it covers almost every product scene.

```ts
scene.environment = pmremTexture;                        // image-based, no light object
scene.add(new THREE.HemisphereLight(0xdff0ff, 0x2b2418, 0.6));
const sun = new THREE.DirectionalLight(0xfff2e0, 2.2);
sun.castShadow = true;
sun.shadow.mapSize.set(1024, 1024);                      // not 4096 — see §3
scene.add(sun);
```

**Never place more than one or two shadow-casting lights in a mobile-class scene.** Each one is a pass over the casters, and the budget in `core.md` §3 says one.

## 2. `MeshStandardMaterial`: what each input actually changes

```ts
const material = new THREE.MeshStandardMaterial({
  color: 0x4488cc,          // albedo — the surface's reflectance for dielectrics
  roughness: 0.45,          // microsurface scatter width; 1 = matte, 0 = mirror
  metalness: 0.0,           // dielectric→metal switch; affects reflectance and specular tint
  map: albedoTexture,
  normalMap: normalTexture,
  normalScale: new THREE.Vector2(1, 1),
  roughnessMap: roughTexture,     // multiplies `roughness` via the G channel
  metalnessMap: metalTexture,     // multiplies `metalness` via the B channel
  aoMap: aoTexture,               // baked occlusion, samples the second UV channel
  emissive: 0x000000,
  emissiveMap: glowTexture,
  envMapIntensity: 1.0,
});
```

| Input | What it changes | Cost / notes |
|---|---|---|
| `color` / `map` | The albedo — diffuse reflectance for dielectrics, specular tint for metals | A texture costs VRAM (§5); `color` costs nothing |
| `roughness` / `roughnessMap` | How blurred the reflection is. Drives most of the "look" | One extra texture fetch when mapped |
| `metalness` / `metalnessMap` | Whether the surface treats albedo as reflectance (metal) or diffuse (dielectric) | Metals have almost no diffuse term |
| `normalMap` / `normalScale` | Per-pixel surface normals from a tangent-space normal map | Normals must exist; tangents come from the asset or `computeTangents()` |
| `aoMap` | Multiplies ambient/IBL contribution in crevices | Requires a second UV channel — `uv1` in current Three.js, `uv2` before r151 (**version-dependent**) |
| `emissive` / `emissiveMap` | Self-illumination, unaffected by lights | Goes through tone mapping; see §6 |
| `envMapIntensity` | Scales the IBL contribution | Free |
| `lightMap` | A second set of static UVs carrying baked indirect light | Rarely right on the web; prefer real-time IBL |

### The two numbers that do most of the work

**`metalness` is not "how shiny."** It is a switch between two physically different behaviours. For a dielectric (plastic, wood, painted metal), albedo is the diffuse colour and specular is a fixed ~4% white. For a metal, albedo *is* the specular colour and there is no diffuse term. Setting `metalness: 0.5` gives you a surface that obeys neither model and looks like wet clay.

**`roughness` is the shininess** (inverted). Keep it accurate per material rather than uniform across a scene; a scene where every object is `roughness: 0.4` reads as one material.

**Rule: pure metals (`metalness: 1`) need an environment map to be visible at all.** Without IBL they reflect nothing and render black.

## 3. Shadow maps

A shadow map is a depth render of the scene from the light's point of view, then compared against the fragment's depth in the lit pass. Cost is therefore: one depth pass over the casters, plus one texture fetch per lit fragment.

```ts
sun.castShadow = true;
sun.shadow.mapSize.set(1024, 1024);        // resolution of the depth map
sun.shadow.camera.near = 0.5;              // tight bounds: wasted range is wasted precision
sun.shadow.camera.far = 50;
sun.shadow.camera.left = -10;              // only the region that actually needs shadows
sun.shadow.camera.right = 10;
sun.shadow.camera.top = 10;
sun.shadow.camera.bottom = -10;
sun.shadow.bias = -0.0005;                 // kills shadow acne on the caster itself
sun.shadow.normalBias = 0.02;              // the usual fix; prefer it over a large bias
sun.shadow.radius = 2;                     // only used by soft-filtering shadow types
```

- **Tighten the shadow camera.** An orthographic shadow camera spanning 1000 units for a table-sized scene throws away all the resolution. Set the bounds to the region that needs shadows.
- **`mapSize` is a per-pass cost, not a quality dial.** 2048 is four times the depth pass of 1024 and four times the shadow texture memory. 1024 covers most object-scale shadows.
- **Prefer `shadow.normalBias` over `shadow.bias`.** A large `bias` detaches shadows from their casters (peter-panning); `normalBias` offsets along the normal and is the correct fix for acne.
- **Not everything should cast.** Set `castShadow` only on objects that visibly block light. A ground plane that receives but does not cast costs nothing extra.
- **One shadow map shared by several objects is still one map.** The cost is per light, not per caster.

Soft shadows (`shadows="soft"` in R3F, or `renderer.shadowMap.type = THREE.PCFSoftShadowMap`) filter more samples per fragment. Budget one soft shadow pass; do not run three of them.

## 4. Colour: output space, texture space, and the number one cause of "it looks washed out"

Three.js applies colour management automatically, and it only works if textures are tagged correctly.

```ts
renderer.outputColorSpace = THREE.SRGBColorSpace;   // the default in current versions

const albedo = new THREE.TextureLoader().load("/albedo.jpg");
albedo.colorSpace = THREE.SRGBColorSpace;         // colour data: convert to linear on upload
albedo.anisotropy = renderer.capabilities.getMaxAnisotropy();
albedo.wrapS = albedo.wrapT = THREE.RepeatWrapping;

const normalMap = new THREE.TextureLoader().load("/normal.jpg");
normalMap.colorSpace = THREE.NoColorSpace;        // NON-colour data: never convert
```

| Texture type | `colorSpace` |
|---|---|
| Albedo, emissive, base colour | `THREE.SRGBColorSpace` |
| Normal, roughness, metalness, AO, light maps, data | `THREE.NoColorSpace` (the default) |
| HDR environment / light probe | `LinearSRGBColorSpace` or `HalfFloatType` data, not a JPEG |

The failure signature of getting this wrong is specific and worth memorising: **untagged sRGB albedo textures come out too dark and too saturated**, because the renderer treats them as already-linear, then the lighting maths double-processes them. That is the "washed out" or "washed in" look nobody can attribute.

**Never tag a normal or roughness map as sRGB.** The shader will read a normal as if it had been gamma-corrected and the surface will shade randomly.

## 5. Tone mapping and post-processing

```ts
renderer.toneMapping = THREE.ACESFilmicToneMapping;   // filmic rolloff, good default
renderer.toneMappingExposure = 1.0;
```

| Tone mapping | Character |
|---|---|
| `NoToneMapping` | Linear clip. Light values blow out to white; correct only for a deliberately flat look |
| `LinearToneMapping` | Linear scale then clip |
| `ReinhardToneMapping` | Soft, desaturated highlights |
| `ACESFilmicToneMapping` | Film-like contrast with highlight rolloff; the usual default |
| `NeutralToneMapping` | Neutral, low-saturation rolloff (Khronos PBR Neutral) |
| `AgXToneMapping` | Aggressive highlight desaturation, used for HDR pipelines |

`NeutralToneMapping` and `AgXToneMapping` are **newer than ACES and version-dependent** — verify availability in your installed version before relying on them.

**Tone mapping is not post-processing.** It is applied in the material shader and costs almost nothing. Bloom, depth of field, SSAO, and colour grading are post-processing passes: each one is a full-screen fragment shader, and a chain of them is the most expensive thing you can add to a scene that was already at budget.

**Emissive is not bloom.** An emissive material renders bright pixels; bloom is the pass that makes them bleed. If you want the bleed, add the pass — and if adding it means dropping the shadow budget, drop the bloom instead. A scene with bloom and no shadows reads better than a scene with shadows and a frame rate of 24.

## 6. Image-based lighting (IBL)

An environment map supplies ambient light from all directions at once, which is what makes metalness work and removes the need for several real-time lights.

```ts
import { RoomEnvironment } from "three/examples/jsm/environments/RoomEnvironment.js";

const pmrem = new THREE.PMREMGenerator(renderer);
pmrem.compileEquirectangularShader();
const env = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
scene.environment = env;
```

- **`scene.environment` applies IBL to every `MeshStandardMaterial`/`MeshPhysicalMaterial` in the scene** with one texture. It is the highest-value-per-byte lighting decision available.
- **`PMREMGenerator` pre-filters the environment once**, at load; the per-frame cost is one texture fetch.
- **`scene.environment` does not cast shadows.** It lights; it does not occlude. Something must still occlude, or surfaces read as floating.
- An `.hdr` environment is a large download. Budget it as an asset and prefer a small pre-filtered environment over a 2K HDR.

## 7. Flat versus PBR, and when flat is the right answer

| | `MeshBasicMaterial` | `MeshLambertMaterial` | `MeshStandardMaterial` |
|---|---|---|---|
| Lighting | None — pure albedo | Cheap diffuse | Full PBR with IBL |
| Shadows | No | Yes | Yes |
| Cost | Lowest | Low | Highest |
| Use for | Unlit UI-style 3D, stylised, always front-facing | Low-poly stylised, baked look | Product, metal, glass, anything that must look real |

**Flat is right when the shading IS the style.** An isometric game, a data visualisation, a wireframe, a UI panel — none of these gain from PBR, and `MeshBasicMaterial` or `MeshLambertMaterial` removes the entire lighting budget. Choosing the flatter material is a performance decision that also happens to be a design decision; make it deliberately rather than by defaulting to `MeshStandardMaterial` because it is the material in every example.

## Failure modes

- **Six real-time lights "because they were cheap to add."** Each is a fragment-shader cost and they are evaluated whether or not anything is in range.
- **A point light with `castShadow`** — six depth passes for one shadow.
- **A shadow camera spanning the whole world** for a table-sized scene; the 1024 map is spent on empty space and the shadows are blocky.
- **`metalness: 0.5`** on a dielectric, producing a surface that is neither diffuse nor metallic.
- **A metal with `metalness: 1` and no environment map**, rendering black and getting reported as a texture bug.
- **Albedo textures not tagged `SRGBColorSpace`**, so everything comes out too dark — the commonest single-colour bug in Three.js.
- **Normal or roughness maps tagged sRGB**, producing random shading.
- **`aoMap` used with no second UV channel**, silently doing nothing because the attribute does not exist.
- **Bloom added as the fix for a dull scene** when the actual cause was lighting, then the frame budget is gone.
- **`shadow.bias` raised until the acne stops**, detaching every shadow from its caster.
- **A full-screen post-processing chain on a mobile target** with no measurable benefit over the plain render.
- **Uniform `roughness` and `envMapIntensity` across every material**, so the scene reads as one plastic material.