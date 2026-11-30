# Shaders

A shader is a small program that runs on the GPU, once per vertex and once per fragment. You write one when the built-in materials cannot express the look. That is the whole justification: **if a `MeshStandardMaterial` input can produce it, do not write a shader.**

This document assumes you already know when the decision is right (`core.md` §4, step 5) and that the asset and scene work is done. Reaching for a shader to fix an asset problem is the failure this document exists to prevent.

## 1. GLSL structure

A `ShaderMaterial` takes a vertex shader and a fragment shader as strings, plus uniforms.

```js
const material = new THREE.ShaderMaterial({
  uniforms: {
    uTime: { value: 0 },
    uColor: { value: new THREE.Color(0x4488cc) },
  },
  vertexShader: /* glsl */ `
    uniform float uTime;
    varying vec2 vUv;

    void main() {
      vUv = uv;
      vec3 displaced = position;
      displaced.z += sin(position.x * 4.0 + uTime) * 0.05;
      gl_Position = projectionMatrix * modelViewMatrix * vec4(displaced, 1.0);
    }
  `,
  fragmentShader: /* glsl */ `
    uniform vec3 uColor;
    varying vec2 vUv;

    void main() {
      gl_FragColor = vec4(uColor * (0.6 + 0.4 * vUv.y), 1.0);
    }
  `,
});
```

The vertex shader must write `gl_Position`. The fragment shader must write `gl_FragColor` (GLSL ES 1.0, which is what Three.js uses by default). Nothing else is optional.

## 2. `attribute` vs `uniform` vs `varying`

| Qualifier | Written by | Read by | Granularity |
|---|---|---|---|
| `attribute` | Per-vertex buffer data | Vertex shader | One value per vertex |
| `uniform` | JavaScript, per draw | Both shaders | One value for the whole draw call |
| `varying` | Vertex shader | Fragment shader | Interpolated across the triangle |

```glsl
attribute vec3 aOffset;      // custom per-vertex data you uploaded
attribute float aScale;      // a second float attribute
uniform mat4 uModelMatrix;   // one value for every vertex
uniform vec2 uResolution;
varying float vNoise;        // computed per vertex, interpolated per fragment
```

- **`attribute`** data comes from a `BufferAttribute` on the geometry with the exact same name. If the attribute is missing, the value is undefined — Three.js does not error, the shader just reads garbage or zero.
- **`uniform`** is the only way to send per-frame values. Updating a uniform is a driver call; updating 200 uniforms per mesh per frame is measurable overhead.
- **`varying`** is the bridge between stages. Anything the fragment shader needs that is not a texture must be passed this way. Interpolation is perspective-correct by default.

## 3. Precision

Fragment shaders must declare precision, or the value is undefined.

```glsl
precision highp float;    // or: mediump float
```

Three.js injects a default precision for `ShaderMaterial` based on the renderer's precision setting, but **declare it explicitly in any fragment shader you write.** The symptom of a missing or mismatched precision is subtle: `highp` in one stage and `mediump` in another produces values that differ in the last few bits, which shows up as a flickering artifact on mobile GPUs and nowhere on a desktop.

Rules:

- Use `highp` for anything positional, world-scale, or that accumulates error over a long animation.
- Use `mediump` for colour and UV arithmetic where the precision is irrelevant.
- **Vertex shaders default to `highp`; fragment shaders do not.** That asymmetry is the source of most mismatches.

## 4. Coordinate spaces

A vertex travels through four spaces. Know which one you are in.

```glsl
attribute vec3 position;      // model (object) space
uniform mat4 modelMatrix;     // model → world
uniform mat4 viewMatrix;      // world → view
uniform mat4 projectionMatrix;// view → clip
uniform mat4 modelViewMatrix; // model → view (cached product)
uniform mat3 normalMatrix;    // inverse-transpose, for normals under non-uniform scale
uniform vec3 cameraPosition;  // world space

vec4 viewPosition = modelViewMatrix * vec4(position, 1.0);   // now in view space
gl_Position = projectionMatrix * viewPosition;               // now in clip space
vViewPosition = viewPosition.xyz;
vWorldPosition = (modelMatrix * vec4(position, 1.0)).xyz;
```

Ordering is fixed: **model → world → view → clip.** Multiplying in the wrong order is not a subtle bug — it produces geometry that is recognisably scrambled, which is at least diagnosable.

**The rendering order in the pipeline:** vertex shader → clipping → rasterisation → fragment shader. You cannot pass a computed value backwards, and you cannot know in the fragment shader which triangle you are inside without a varying.

## 5. Built-in uniforms and attributes Three.js provides

Do not redeclare these — they are injected into every material's shader.

| Provided | Kind |
|---|---|
| `position`, `normal`, `uv` | attributes |
| `modelMatrix`, `viewMatrix`, `projectionMatrix`, `modelViewMatrix` | uniforms |
| `normalMatrix`, `cameraPosition` | uniforms |
| `isOrthographic` | uniform (boolean) |

Anything else you want must be declared and supplied yourself. A common mistake is writing `uniform mat4 modelMatrix;` again in a `ShaderMaterial` — it is already declared, and a duplicate declaration is a compile error.

## 6. `ShaderMaterial` vs `onBeforeCompile`

There are two ways to customise a material, and the second is almost always the better one.

### `ShaderMaterial` — full control, nothing else

You own the entire program. You also lose every built-in behaviour: no fog, no tone mapping, no lights, no shadows, no morph targets, no instancing. Every one of those must be re-implemented.

```js
const material = new THREE.ShaderMaterial({
  uniforms, vertexShader, fragmentShader,
  fog: true,        // opts into the fog uniforms; you must then apply them yourself
});
```

### `onBeforeCompile` — patch a built-in

You take a `MeshStandardMaterial` and modify its generated source. You keep lights, shadows, tone mapping, and fog, and you change one thing.

```js
material.onBeforeCompile = (shader) => {
  shader.uniforms.uTime = uTimeUniform;              // add your uniform to the program

  shader.vertexShader = shader.vertexShader.replace(
    "#include <begin_vertex>",
    `#include <begin_vertex>
     transformed.y += sin(transformed.x + uTime) * 0.1;`
  );

  shader.fragmentShader = shader.fragmentShader.replace(
    "#include <dithering_fragment>",
    `#include <dithering_fragment>
     gl_FragColor.rgb = mix(gl_FragColor.rgb, uColor, 0.25);`
  );
};
```

Three rules make this safe:

1. **The replacement must match an existing `#include` chunk.** `#include <begin_vertex>` and `#include <dithering_fragment>` are real chunk names; verify the exact token for your version, because chunk names change between releases (**version-dependent**).
2. **`replace` silently does nothing if the target is absent.** That is the number one `onBeforeCompile` bug: the code looks right, the `.replace` is called, and no error is ever thrown. Log or assert the replacement result.
3. **Set `material.customProgramCacheKey`** so two patched variants do not share one cached program:

```js
material.customProgramCacheKey = () => "wave-v1";
```

Without a cache key, Three.js may reuse a program compiled for a different patch, and the wrong shader runs on the wrong mesh.

## 7. Passing data between stages

`varying` is the only path. Declare the same name, type-compatible, in both stages:

```glsl
// vertex
varying vec3 vWorldNormal;
void main() {
  vWorldNormal = normalize(mat3(modelMatrix) * normal);
  gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
}

// fragment
varying vec3 vWorldNormal;
void main() {
  gl_FragColor = vec4(vWorldNormal * 0.5 + 0.5, 1.0);
}
```

- **A `varying` written in some paths and not others is undefined in the others.** Initialise it at the top of `main()` before any branch.
- **Do not use a `varying` for data the fragment shader can compute from a uniform.** Passing it doubles nothing, but it does add an interpolator, and interpolators are a limited resource on some mobile GPUs.
- **For data that varies per instance**, use an `InstancedBufferAttribute` and read it in the vertex shader; that is the mechanism that makes instanced variation work.

## 8. Updating uniforms

```js
const uniforms = { uTime: { value: 0 } };
const material = new THREE.ShaderMaterial({ uniforms, ... });

renderer.setAnimationLoop((time) => {
  uniforms.uTime.value = time * 0.001;      // plain assignment; the upload happens at draw
  renderer.render(scene, camera);
});
```

- **Assigning `uniforms.uTime.value` is cheap.** The driver upload happens once per draw, not per frame property.
- **Replacing the `.value` object (`uniforms.uColor.value = new THREE.Color(...)`) allocates per frame.** Do not allocate inside a render loop; mutate the existing object.
- **Uniform count is a real limit.** Every uniform is a location lookup and an upload. Consolidate related values into `vec2`/`vec4` rather than adding four separate floats.
- **`material.uniforms` is the same object you constructed with** — read it back from the renderer, never re-create the material per frame.

## 9. Debugging shaders

### Colourize the output

The fastest debugging technique in GLSL is to stop trying to look at the final colour and print intermediate values directly. Every number you are unsure about, map it to RGB and render it.

```glsl
void main() {
  gl_FragColor = vec4(abs(vWorldNormal), 1.0);      // are my normals right?
  gl_FragColor = vec4(vUv, 0.0, 1.0);               // are my UVs right?
  gl_FragColor = vec4(vec3(vHeight + 0.5), 1.0);    // the signed thing, offset into view
}
```

Read the output as data. A normal map that shows as black on one side of a mesh tells you immediately that the normals are wrong, without any guesswork.

### Shader error reporting

```js
renderer.debug.checkShaderErrors = true;    // the default; keep it on in development
```

Three.js compiles shaders lazily and logs a detailed error with line numbers and the expanded source. **Turn this off only in production**, where the console output is wasted work; in development, leave it on, because a shader that fails to compile renders nothing and gives you no other signal.

`renderer.debug.checkShaderErrors` is **version-dependent** — the `debug` surface has been reorganised between Three.js releases, so confirm the property path against your installed version.

### The other debugging techniques

- **Render the material alone** on a single mesh with a plain background, so nothing else contributes to the pixels you are reading.
- **Bisect the shader.** Comment out halves until the artifact disappears, then read the half that caused it. This is faster than reasoning.
- **Check the attribute exists** before you wonder why the value is garbage: `geometry.getAttribute("aOffset")` should return a `BufferAttribute`.

## 10. When NOT to write a shader

The default answer to "can I get this with a built-in?" is yes more often than engineers expect.

| You want | Use instead |
|---|---|
| A gradient background | A `MeshBasicMaterial` with a gradient texture, or CSS behind a transparent canvas |
| Vertex displacement over time | Morph targets baked offline, or a `MeshStandardMaterial` plus `onBeforeCompile` |
| A wobble or pulse | Scale and rotation animation on the object (`references/animation.md`) |
| Fresnel rim light | `MeshPhysicalMaterial` with `sheen`, or an additive shell mesh |
| Dissolve between two states | A texture mask with `alphaMap`/`alphaTest` on two stacked meshes |
| Colour grading | Tone mapping plus a post-processing pass, not a fragment rewrite |

A custom shader is permanent maintenance: it does not inherit fixes to lighting, it must be re-verified against every renderer upgrade, and it is a second implementation of anything the engine later adds. Write one when the look is genuinely not expressible, and prefer `onBeforeCompile` over `ShaderMaterial` when it is expressible as a modification.

## Failure modes

- **Writing a `ShaderMaterial` to fix a slow asset.** The asset is still slow; now there is a hand-written shader to maintain as well.
- **No `precision` statement in a fragment shader**, or `mediump` in one stage and `highp` in the other.
- **A `varying` written only inside a conditional branch**, leaving it undefined in the other branch.
- **Multiplying matrices in the wrong order** (`viewMatrix * modelMatrix` instead of `modelViewMatrix`), producing scrambled geometry.
- **Declaring a built-in uniform (`modelMatrix`, `cameraPosition`) again**, which is a duplicate-declaration compile error.
- **`onBeforeCompile` `.replace()` on a chunk name that does not exist in this version**, silently producing no change and no error.
- **No `customProgramCacheKey`** on a patched material, so two different patches share one program.
- **Reading an attribute that was never uploaded**, which returns garbage rather than erroring.
- **Allocating inside the render loop** (`new THREE.Color()` per frame for a uniform value).
- **Assuming a tangent-space normal map works without tangents.** Three.js does not generate them; call `geometry.computeTangents()` or take them from the glTF.
- **Dividing by a value that can be zero** — a length, a dot product against a view vector, a roughness. Guard with a small epsilon and a comment stating why.
- **Leaving `renderer.debug.checkShaderErrors` off in development**, so a failed compile renders a black object with no diagnostic.