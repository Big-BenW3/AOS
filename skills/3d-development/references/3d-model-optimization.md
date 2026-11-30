# 3D Model Optimization

Most scenes that miss frame rate are not badly rendered — they are badly loaded. The asset pipeline is where the budget is met or lost, and it is where the work is cheapest: every reduction you make offline is free at runtime, and every reduction you skip is paid per frame on the user's device.

The order of work is fixed (`core.md` §4): **asset → scene → shader.** A runtime trick applied to an unoptimised asset adds cost to a frame that is already over budget.

## 1. The format: glTF / GLB

Ship `.glb` (binary glTF 2.0). It is the web's native transport format: one file, binary buffers, interleaved data, and it carries geometry, materials, animations, and scene structure without a second manifest.

| Format | Verdict |
|---|---|
| `.glb` | **Ship this.** Binary glTF 2.0, one request, GPU-ready data layout |
| `.gltf` + `.bin` + textures | Same capability, more requests; use only when debugging a pipeline |
| `.fbx` | Proprietary, heavy, ASCII option. Convert offline, never ship |
| `.obj` | No materials hierarchy, no animation, no PBR. Acceptable only for dumb static geometry |
| `.dae` (Collada) | XML, large. Convert |
| `.blend`, `.max`, `.ma` | DCC source. Never shipped to a browser |

**Never export a raw 1:1 DCC scene.** A Blender or Maya export contains the author's helper objects, their naming, their unused modifiers, their double-sided materials, and enough triangles to render convincingly at print resolution. The web version is a different asset with the same silhouette.

```ts
import { GLTFLoader } from "three/examples/jsm/loaders/GLTFLoader.js";

const loader = new GLTFLoader();
const gltf = await loader.loadAsync("/model.glb");
scene.add(gltf.scene);
```

## 2. Decimation, and its artefacts

Decimation reduces triangle count by collapsing edges that contribute least to the silhouette. It is the highest-yield reduction available.

```bash
# gltfpack (meshoptimizer) — simplify to a target ratio, then re-encode
npx @gltf-transform/cli optimize model.glb model.opt.glb --simplify true --texture-compress ktx2
```

| Reduction | What it preserves | What it destroys |
|---|---|---|
| Collapse edges by quadric error | Silhouette at target distance, smooth shading | Thin structures, hard edges, UV seams |
| Merge coincident vertices | Triangle budget, file size | The ability to un-merge later — it is lossy |
| Drop below target without checking | The number | Sharp corners become visible facets; text on a model becomes mush |

**Decimation artefacts are distance-dependent, so the target is distance-dependent.** A model viewed from two metres tolerates a fraction of the triangles of one viewed from twenty centimetres. Reduce until the artefact is invisible *at the smallest distance the user will actually see it*, then stop.

Concrete rules:

- **Decimate before you count.** An artist delivering 4M triangles has not thought about your budget; the reduction is your job, and it belongs in the pipeline.
- **Protect hard edges.** Decimation averages normals across collapsed edges and rounds off corners that are meant to be sharp. Reduce, read the result at real distance, and selectively restore.
- **Do not decimate below what the silhouette needs** for the closest usable camera distance. A model with 30,000 triangles that looks like the 500,000-triangle original at the target distance is a success; one with 15,000 that visibly faceted is a failure with a smaller number.

## 3. Level of detail

When camera distance genuinely varies, build a chain and switch on it.

```ts
import { LOD } from "three";

const lod = new LOD();
lod.addLevel(highPolyMesh, 0);      // closest, no distance limit
lod.addLevel(midPolyMesh, 8);       // from 8 units away
lod.addLevel(lowPolyMesh, 20);      // from 20 units away
lod.addLevel(imposterPlane, 50);    // a billboard for the far case
scene.add(lod);
```

- **Three to four levels is the practical maximum.** More than that and the switches are invisible while the memory and the build cost are not.
- **Switch distances come from the target screen size**, not from arbitrary numbers: the switch happens where the lower-poly version stops being distinguishable at the current pixel density.
- **A low-poly level still needs its own textures.** A 5,000-triangle mesh with a 4K texture has saved the wrong budget axis.
- **`LOD` is per object.** An instanced crowd with 400 instances of one mesh cannot use per-instance LOD — reduce the shared mesh, or split the crowd into distance bands.

## 4. Textures: size, and what a texture actually costs

Texture memory is `width × height × bytes-per-pixel`, **plus roughly 33% for the mip chain.**

| Resolution | RGBA8 uncompressed | RGBA8 + mipmaps | Notes |
|---|---|---|---|
| 512×512 | 1 MB | 1.4 MB | UI icons, small props |
| 1024×1024 | 4 MB | 5.4 MB | Most hero objects |
| 2048×2048 | 16 MB | 21.4 MB | Ground, large surfaces |
| 4096×4096 | 64 MB | 85.4 MB | Almost never right on the web |

Rules:

- **Size the texture to the pixels it occupies on screen**, not to the source image. An object that renders 300 pixels wide does not benefit from a 2048 texture; it is paying 21 MB for detail nobody sees.
- **Budget texture memory as a total**, per `core.md` §3: ≤ 128 MB mobile, ≤ 256 MB desktop. Ten 2048 textures is 214 MB and that is the whole mobile budget gone.
- **`anisotropy` improves grazing-angle quality and costs fill rate.** Set it to the renderer's maximum only on surfaces that are actually viewed at a grazing angle (floors, roads).
- **Never ship a texture the material does not sample.** A 4K `specularMap` on a mesh with `metalness: 0` is 21 MB for nothing.
- **Check whether the texture even needs to be RGBA.** An opacity mask is one 8-bit channel; ship it as a separate grayscale map, not as an alpha channel on an RGB texture.

## 5. Texture compression: KTX2 / Basis

KTX2 with Basis Universal is the only texture compression the web has. It is GPU-compressed (ETC1S/UASTC transcoded to the device's native block format), so the GPU reads less memory and the decompression cost is zero per-frame.

```ts
import { KTX2Loader } from "three/examples/jsm/loaders/KTX2Loader.js";

const ktx2 = new KTX2Loader()
  .setTranscoderPath("/basis/")
  .detectSupport(renderer);              // picks ETC1S / UASTC / BC7 per device
ktx2.load("/albedo.ktx2", (texture) => {
  material.map = texture;
  material.needsUpdate = true;
});
```

| | Uncompressed PNG/JPEG | KTX2 / Basis |
|---|---|---|
| VRAM held by the GPU | `w × h × 4` bytes | ~4 bits–8 bits per pixel |
| Download | Smaller than VRAM for JPEG | Comparable or smaller |
| Per-frame cost | Texture fetch cost scales with bytes | Fetch cost scales with the compressed size |
| Server effort | Serve the file | Transcode at build time; serve the `.ktx2` |

**KTX2 is a build-time decision, not a runtime one.** The transcoder path must be deployed, and `detectSupport` must be called or the loader will pick a format the device cannot decode. Label the transcoder path as a deployment dependency in the handoff.

If you cannot add a compression pipeline, the fallback is **smaller uncompressed textures plus a lower pixel ratio**, which is cheaper than the fix but loses both quality and VRAM.

## 6. Instancing

Fifty meshes of the same geometry are fifty draw calls. One `InstancedMesh` is one.

```ts
const geometry = new THREE.CapsuleGeometry(0.2, 1, 4, 8);
const material = new THREE.MeshStandardMaterial({ color: 0xccaa66 });
const count = 200;
const mesh = new THREE.InstancedMesh(geometry, material, count);

const matrix = new THREE.Matrix4();
for (let i = 0; i < count; i++) {
  matrix.compose(
    new THREE.Vector3(Math.random() * 10 - 5, 0, Math.random() * 10 - 5),
    new THREE.Quaternion(),
    new THREE.Vector3(1, 1, 1)
  );
  mesh.setMatrixAt(i, matrix);
}
mesh.instanceMatrix.needsUpdate = true;
mesh.castShadow = true;
scene.add(mesh);
```

- **Reuse the geometry and material across the instances.** Creating a material per instance defeats the entire point.
- **Per-instance variation is free within limits** — position, rotation, non-uniform scale, and `InstancedBufferAttribute` colour. Per-instance *material* variation is not; that is a different draw call.
- **`instanceMatrix.needsUpdate = true`** after mutation or the CPU-side change never reaches the GPU. This is a silent failure: nothing errors, the mesh just does not move.
- **Raycasting against an `InstancedMesh` works** and returns `instanceId`. Do not raycast against 200 separate meshes.
- **Instanced shadows are one shadow pass**, not 200.

## 7. Merging static geometry

If objects never move relative to each other and share a material, merge them into one geometry.

```ts
import * as BufferGeometryUtils from "three/examples/jsm/utils/BufferGeometryUtils.js";

const merged = BufferGeometryUtils.mergeGeometries(
  parts.map((part) => part.geometry.clone().applyMatrix4(part.matrixWorld)),
  false                                       // useGroups=false: one material for all
);
```

- **`mergeGeometries` requires identical attribute sets.** If one geometry has vertex colours and another does not, the merge produces a geometry with undefined attributes. Normalise the attributes first, or merge per material group.
- **Merging bakes the transforms.** The objects become unmovable relative to each other. Merge only what is genuinely static.
- **Merging defeats frustum culling for the merged set.** One mesh has one bounding sphere: if any part of it is on screen, the whole thing is drawn. Do not merge a city into one mesh.
- **Culling is the reason merging is a trade-off, not a free win.** Merge objects that are close together and always visible together; do not merge a level.

## 8. Removing data you do not need

Every attribute on every vertex is memory and upload bandwidth.

```bash
# Strip vertex colours, second UV channels, and unused animation tracks
npx @gltf-transform/cli optimize model.glb model.opt.glb
```

| Data | Keep when | Cost of keeping |
|---|---|---|
| `position` | Always | — |
| `normal` | Lit, or normal-mapped | 12 bytes/vertex |
| `uv` | Any texture map | 8 bytes/vertex |
| `tangent` | Normal mapping with a custom shader that needs them | 16 bytes/vertex |
| `color` (vertex colours) | The shader or material actually samples them | 16 bytes/vertex |
| Second UV channel (`uv1`) | `aoMap` or `lightMap` | 8 bytes/vertex |
| Animation tracks | The clip is used | CPU-side; also per-frame uniform upload |
| Unused materials / nodes | — | File size, upload, and traversal cost |

**Remove the second UV channel if you are not using `aoMap`.** It is 8 bytes per vertex that you are uploading and holding for nothing.

## 9. Draco vs meshopt

| | Draco | meshopt (gltfpack) |
|---|---|---|
| Compresses | Geometry attributes | Geometry, and optionally textures (KTX2) |
| Ratio | Higher on complex geometry | Slightly lower, much faster |
| Decode cost | Higher CPU on load | Very low |
| Output format | `KHR_draco_mesh_compression` | `EXT_meshopt_compression` |
| Web support | `DRACOLoader` decoder script | `MeshoptDecoder` wasm |

```ts
import { DRACOLoader } from "three/examples/jsm/loaders/DRACOLoader.js";
const draco = new DRACOLoader().setDecoderPath("/draco/");
loader.setDRACOLoader(draco);
```

**Prefer meshopt when you can.** It decodes faster, it produces GPU-ready data, and it also handles the simplification and texture compression steps, so it is one tool instead of three. Draco remains the choice for geometry with dense, organic attributes where its ratio advantage is real.

Both are **deployment dependencies**: the decoder path must be shipped, exactly like the KTX2 transcoder.

## 10. Measuring before and after

A reduction you did not measure is a guess. Record the numbers both sides.

```ts
renderer.render(scene, camera);

const info = renderer.info;
console.log({
  calls: info.render.calls,
  triangles: info.render.triangles,
  geometries: info.memory.geometries,
  textures: info.memory.textures,
});
```

A concrete before/after for a hero product model:

| Axis | Raw DCC export | Optimised | Budget |
|---|---|---|---|
| Triangles | 1,850,000 | 96,000 | ≤ 250,000 |
| Draw calls | 214 | 38 | ≤ 100 |
| Texture memory | 412 MB (5 × 4096) | 21 MB (3 × 2048, KTX2) | ≤ 128 MB |
| Shadow casters | 62 | 9 | 1 shadow map over all |
| Download | 148 MB | 6.2 MB | — |
| Frame time (mobile) | 84 ms | 11 ms | ≤ 16.6 ms |

The budget column is the target; the "before" column is what the artist delivered; the "after" column is the pipeline. **A handoff that does not contain this table has not demonstrated the asset was optimised** — it has asserted it.

## Failure modes

- **Shipping the DCC export.** The commonest 3D delivery failure, and the one with the largest single number attached to it.
- **No triangle budget before the asset is chosen**, so the reduction is constrained by whatever arrived rather than by the target device.
- **A 4K texture on an object that renders 300 pixels wide.**
- **Uncompressed textures on a mobile target**, with the KTX2 decision deferred to "later" and never made.
- **`InstancedMesh` with a material created per instance**, which is 200 draw calls wearing an instance's clothing.
- **`instanceMatrix.needsUpdate` forgotten**, so the instances never move and nothing reports an error.
- **`mergeGeometries` on geometries with different attribute sets**, producing garbage vertices.
- **Merging a whole level into one mesh**, which defeats frustum culling and makes the whole level draw whenever any part is visible.
- **Decimation run to a number nobody looked at**, producing a faceted silhouette nobody checked at real viewing distance.
- **LOD chains with shared high-poly textures**, saving the triangle budget and ignoring the memory one.
- **A decoder or transcoder path that works in dev and 404s in production**, because the `public/basis/` and `public/draco/` folders were never deployed.
- **Optimising the scene before the asset**, which is the order reversed and produces a scene that is fast on the developer's machine only until the asset loads.