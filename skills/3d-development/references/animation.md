# Animation — Scene Level

Motion inside a 3D scene is driven by the render loop, not by CSS. That single difference changes everything about interruption, timing, and cleanup: there is no compositor to hand work to, the frame budget is the whole frame, and the only clock that matters is the one you pass to the mixer.

For motion in the interface *around* the scene, read `skills/animations/references/core.md` — its purpose test and its cost vocabulary apply unchanged. This document is about what moves inside the canvas.

## 1. `AnimationMixer` and `AnimationAction`

`AnimationMixer` plays `AnimationClip`s against a root object. `AnimationAction` is one clip playing on one target, with its own weight, time scale, and loop mode.

```ts
import * as THREE from "three";

const mixer = new THREE.AnimationMixer(model);          // root = the gltf scene or any Object3D
const clip = gltf.animations[0];                        // an AnimationClip
const action = mixer.clipAction(clip);
action.reset();
action.setLoop(THREE.LoopRepeat, Infinity);
action.clampWhenFinished = true;                         // hold the last frame instead of snapping back
action.play();
```

| Method / property | What it does |
|---|---|
| `action.play()` | Starts it at weight 1, time 0 |
| `action.stop()` | Stops and resets |
| `action.pause()` / `action.paused` | Freezes progress; `resume()` continues |
| `action.time` / `action.timeScale` | Position within the clip; playback rate |
| `action.weight` | Blend weight, 0–1 |
| `action.fadeIn(duration)` / `fadeOut(duration)` | Ramps weight smoothly |
| `action.crossFadeTo(other, duration, warp)` | Fades this out and `other` in over `duration` seconds |
| `mixer.stopAllAction()` | Stops every action — the cleanup call before disposal |
| `mixer.uncacheClip(clip)` / `uncacheAction(action)` | Releases the internal binding cache |

**`weight` and `fadeIn`/`fadeOut` are the blending primitives.** `crossFadeTo` is built on them. Use `crossFadeTo` for state swaps (idle → walk, walk → run) and explicit `weight` for additive layers.

## 2. Tracks and interpolation

An `AnimationClip` is a named set of `KeyframeTrack`s. Each track targets one property of one node by name.

```ts
// Track types
new THREE.VectorKeyframeTrack(".position", times, values);   // vec3, 3 values per key
new THREE.QuaternionKeyframeTrack(".quaternion", t, v);     // quat, 4 values per key
new THREE.NumberKeyframeTrack(".morphTargetInfluences[0]", t, v); // scalar
```

- **Rotation tracks are quaternion tracks.** glTF exports them that way, and `QuaternionKeyframeTrack.interpolate` uses `slerp`. Never hand-build Euler rotation tracks and expect to match.
- **The track name is the property path**, resolved against the mixer's root (`.position`, `.quaternion`, `.scale`) or against a child object by name (`LeftArm.quaternion`). A track whose name does not resolve is silently ignored.
- **Interpolation is linear between keys by default.** There is no easing inside an `AnimationClip`; the shape comes from key density. To get an ease-out, add more keys near the end of the motion.
- **Uniform track names are required for blending.** Blending two clips resolves both against the same property paths; a clip that animates `ArmL.quaternion` and another that animates `LeftArm.quaternion` will not blend, they will fight.

## 3. Skeletal, morph, and transform animation

| Mechanism | How it works | Use for | Cost |
|---|---|---|---|
| **Skeletal** | A bone hierarchy deforms vertices through skin weights | Characters, rigged creatures, anything that bends | Per-vertex skinning in the vertex shader; bones are uniforms |
| **Morph target** | A fixed set of baked vertex positions blended by scalar influences | Facial expressions, a shape change, a specific deformation | One full vertex buffer per target in memory |
| **Transform** | Node position/rotation/scale animated directly | Machines, doors, vehicles, anything rigid | Free |

```ts
// Morph influence, direct control without a mixer
mesh.morphTargetInfluences[0] = 0.4;
mesh.morphTargetInfluences.needsUpdate = true;

// By name, via the dictionary the glTF loader attaches to the mesh
const smileIndex = mesh.morphTargetDictionary?.["Smile"];
if (smileIndex !== undefined) {
  mesh.morphTargetInfluences[smileIndex] = 0.7;
  mesh.morphTargetInfluences.needsUpdate = true;
}
```

- **Morph targets cost memory, not compute.** Eight targets is eight extra vertex buffers. A character with 40 facial morphs is a real memory line on the budget.
- **Skeletal skinning is cheap per vertex but the skinned mesh must be re-uploaded on the GPU every frame** if it is also being morphed. Prefer one mechanism or the other.
- **Transform animation is the cheapest and is frequently the right answer** for anything mechanical. Do not rig what can be rotated.

## 4. Blending and layers

Two ways to combine motion:

**Crossfade** — mutually exclusive states, weights summing to 1.

```ts
const idle = mixer.clipAction(idleClip);
const walk = mixer.clipAction(walkClip);
idle.play();
walk.play();
idle.setEffectiveWeight(0.85);      // effective weight = weight × timeScale-independent blend
walk.setEffectiveWeight(0.4);       // > 1 total is intentional and normalised
```

**Additive layers** — a secondary motion added on top of a base.

```ts
const breathe = mixer.clipAction(breatheClip);
breathe.setLoop(THREE.LoopRepeat, Infinity);
breathe.blendMode = THREE.AdditiveAnimationBlendMode;   // adds to the base pose
breathe.setEffectiveWeight(1);
breathe.play();
```

`THREE.AdditiveAnimationBlendMode` is the only additive option; `NormalAnimationBlendMode` is the default. Additive blending is how you put a breathing cycle or a head-turn on top of a body animation without authoring every combination.

## 5. The `update(delta)` contract

```ts
const clock = new THREE.Clock();

renderer.setAnimationLoop(() => {
  const delta = Math.min(clock.getDelta(), 0.1);   // clamp, always
  mixer.update(delta);
  controls.update();
  renderer.render(scene, camera);
});
```

- **`mixer.update(delta)` is the whole contract.** The mixer advances every active action by `delta` seconds. Pass it a fixed number and the animation runs at the wrong speed on every device that does not hit that frame rate.
- **A fixed delta causes drift, and the drift is visible.** `mixer.update(1 / 60)` on a 30 Hz device plays every clip at half speed and never catches up. On a 144 Hz monitor the same code plays at 2.4× speed. The clip's declared duration stops meaning anything.
- **Clamp the delta anyway.** After a tab switch, a GC pause, or a backgrounded scene, `getDelta()` returns seconds. An unclamped delta teleports every animation to its end frame in one step, which is worse than a stutter.
- **`delta` vs elapsed time.** Use `clock.getDelta()` for anything that advances over time — animation, physics, procedural motion. Use `clock.getElapsedTime()` for anything that must be absolute (a shader's `uTime`, an event scheduled to fire at t = 3s). Mixing them up produces animations that restart after a pause.

## 6. Camera animation

The camera is an `Object3D`. Animate it exactly like any other node.

```ts
const cameraClip = new THREE.AnimationClip("camera", 3, [
  new THREE.VectorKeyframeTrack(".position", [0, 1.5, 3],
    [2, 1, 4,  0, 0.8, 3,  0, 0.4, 2]),
]);
// add to the scene graph root, not to the camera, or the track path will not resolve
scene.add(camera);
const cameraMixer = new THREE.AnimationMixer(camera);
```

- **One mixer per root.** A camera rig (`Group` with a `Camera` child) can be animated by the same mixer if the track names resolve from the mixer's root. Do not create a second mixer for the same object unless you are deliberately running two independent timelines.
- **A camera move is an orient/explain motion and inherits the duration bands** from `skills/animations/references/easing-and-timing.md` §5 — but with the caveat below.
- **Interruptibility has to be designed in.** A glTF clip cannot be interrupted by the user changing their mind; it plays to its end. If the user can take control mid-move (orbit, drag, scroll), either end the camera clip on the first user input, or never use a clip for user-visible camera motion — drive it from input velocity instead.

```ts
controls.addEventListener("start", () => cameraMixer.stopAllAction());  // user takes over
```

## 7. Procedural vs baked

| | Baked clip | Procedural |
|---|---|---|
| Authored | In a DCC tool, exact | In code, approximate |
| Interruptible | No, without a crossfade | Yes — it is a function of input and time |
| Cost per frame | Cheap: uniform updates | Cheap to moderate: per-frame maths |
| Right for | A fixed intro, a character cycle, a product turntable | Anything following the user, damping, noise, spring-like motion |

**Bake what is fixed; drive what responds.** A loading turntable, an intro fly-in, a character walk cycle — bake them. A camera that follows a pointer, a panel that settles after a drag — drive them procedurally, because their target changes.

Procedural motion must use delta, not frame count:

```ts
// Bad: frame-rate dependent
mesh.rotation.y += 0.02;

// Good: frame-rate independent
mesh.rotation.y += 0.02 * (60 * delta);   // 0.02 per 1/60 s
```

## 8. Mixing scene motion with UI motion

A 3D scene and the DOM around it are two different animation systems with two different frame budgets, and they compete for the same GPU and the same main thread.

- **Do not run a 60 fps UI animation and a scene animation simultaneously unless you have measured it.** The DOM motion runs on the compositor; the scene motion does not.
- **Never block a UI interaction on a scene animation.** A scene transition that takes 400ms is an entrance animation, and `skills/animations/references/animation-principles.md` §5 caps large motion at 300–500ms. A user waiting for a camera move before they can click a button is a user waiting on your render loop.
- **`prefers-reduced-motion` applies to the scene too.** A turntable, a parallax drift, an ambient float: remove them, do not shorten them. Cross-reference `skills/animations/references/reduced-motion.md`.
- **Share the clock.** One `THREE.Clock` (or one React Three Fiber `useFrame`) driving everything, so a pause affects the whole scene at once.

## Failure modes

- **`mixer.update(1 / 60)` hardcoded**, so the animation runs at the wrong speed on every other refresh rate.
- **`delta` unclamped**, so a tab switch teleports every clip to its end.
- **A track name that does not resolve**, which is silently ignored and produces an animation that never appears to play.
- **Euler rotation tracks hand-authored** and blended against quaternion clips, producing a fight rather than a blend.
- **`stopAllAction()` never called**, or the mixer kept alive after the model is removed, so a disposed object keeps being animated.
- **A camera clip playing while the user drags**, so the user fights the camera and loses.
- **An additive layer with no base clip**, so it adds to identity and the limb flies off.
- **`morphTargetInfluences` mutated without `needsUpdate = true`**, which uploads nothing and changes nothing, with no error.
- **Two mixers over the same object** with track names that collide.
- **Baking a camera move that should have followed input**, then discovering it cannot be interrupted.
- **Assuming a scene animation inherits CSS transition semantics** — there is no compositor, no automatic interruption, and no reduced-motion query applied for you.