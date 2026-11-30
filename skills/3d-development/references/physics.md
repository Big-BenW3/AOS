# Physics

**A physics engine is a dependency that must justify itself, and most of the time it is overkill.** It is a large library, it adds a dependency to the bundle (`RULEBOOK/CODE-QUALITY.md` §6, `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3), it adds a per-frame cost, and it introduces non-determinism and an upgrade surface into a scene that had none.

This document exists to help you decide *not* to use one, and to cover the integration contract when the answer is that you must.

## 1. The dependency test

A physics engine is justified when the scene has **many interacting bodies whose outcomes cannot be predicted in advance**. If you can enumerate what happens, you do not need a solver.

| Situation | Engine? | Why |
|---|---|---|
| An object falls, bounces once, and settles | No | One integration with a floor clamp; you know the answer |
| A door swings open to a limit | No | Rotate toward a clamped target |
| A card snaps back past a threshold | No | That is a spring (`skills/animations/references/spring-physics.md`) |
| A character walks on flat ground | No | Kinematic movement with a ground ray |
| A thrown object that must collide with arbitrary geometry | Yes | The outcome is genuinely undetermined |
| A stacking puzzle, a ragdoll, a vehicle, a crowd | Yes | Many bodies, many contacts |
| A product the user can drag and drop onto a surface | Maybe | Only if the drop must respond to what is already there |

**Write the non-engine version first.** Manual integration in a 3D scene is often 15 lines and covers falling, friction, bouncing, and a floor. If that covers the requirement, ship it and skip the dependency.

## 2. Manual integration

For anything with known behaviour, integrate by hand in the render loop.

```ts
// Velocity integration with a floor, a bounce, and drag — no engine
const velocity = new THREE.Vector3();
const position = new THREE.Vector3(0, 3, 0);
const gravity = new THREE.Vector3(0, -9.8, 0);
const FLOOR = 0.25;
const RESTITUTION = 0.4;
const DRAG = 0.02;                        // per-second velocity decay

renderer.setAnimationLoop(() => {
  const delta = Math.min(clock.getDelta(), 0.1);      // clamp, see references/animation.md §5

  velocity.addScaledVector(gravity, delta);
  velocity.multiplyScalar(Math.max(0, 1 - DRAG * delta));
  position.addScaledVector(velocity, delta);

  if (position.y < FLOOR && velocity.y < 0) {         // the floor clamp
    position.y = FLOOR;
    velocity.y = -velocity.y * RESTITUTION;
    if (Math.abs(velocity.y) < 0.05) velocity.y = 0;  // settle, or it jitters forever
  }

  mesh.position.copy(position);
  renderer.render(scene, camera);
});
```

This handles falling, floor collision, restitution, air drag, and settling. It is deterministic, it costs nothing, and it has no dependency. It fails the moment the object must collide with something whose presence is not known at authoring time — which is the boundary at which an engine becomes correct.

## 3. Body types

| Type | Behaviour | Use for |
|---|---|---|
| **Static** | Never moves; infinite mass. Costs nothing to simulate | Terrain, walls, a fixed platform |
| **Kinematic** | Moved by code, not by forces. Pushes dynamic bodies; is not pushed by them | A moving platform, a player character, a door |
| **Dynamic** | Fully simulated; responds to forces and collisions | Debris, dropped objects, ragdolls |

**Making a body kinematic when it should be static, or static when it should be kinematic, is the commonest integration error.** A player character driven by input is kinematic — it must push objects without being pushed off course by them. Terrain is static — simulating it wastes a body's worth of CPU every frame.

```ts
// Rapier (the usual choice for a Three.js project)
import RAPIER from "@dimforge/rapier3d-compat";

await RAPIER.init();
const world = new RAPIER.World({ x: 0, y: -9.81, z: 0 });

const groundDesc = RAPIER.RigidBodyDesc.fixed();
const groundBody = world.createRigidBody(groundDesc);
const groundCollider = RAPIER.ColliderDesc.cuboid(10, 0.1, 10);
world.createCollider(groundCollider, groundBody);

const boxDesc = RAPIER.RigidBodyDesc.dynamic().setTranslation(0, 4, 0);
const boxBody = world.createRigidBody(boxDesc);
world.createCollider(RAPIER.ColliderDesc.cuboid(0.5, 0.5, 0.5), boxBody);
```

Apis differ per engine (`cannon-es`, `ammo.js`, `Rapier`, Jolt). **Read the installed engine's own docs** — do not generalise the constructor names across engines, and label any specific call as version-dependent where the engine is a moving target.

## 4. Stepping: fixed timestep and determinism

```ts
const FIXED = 1 / 120;
let accumulator = 0;

renderer.setAnimationLoop(() => {
  const delta = Math.min(clock.getDelta(), 0.1);
  accumulator += delta;

  while (accumulator >= FIXED) {
    world.step();                     // advance exactly FIXED seconds
    accumulator -= FIXED;
  }
  applyBodiesToMeshes();
  renderer.render(scene, camera);
});
```

- **Step the world at a fixed timestep**, not once per rendered frame. A variable step makes the simulation non-deterministic: the same inputs produce different outcomes on a 30 Hz and a 144 Hz device.
- **Clamp the accumulator.** After a pause, `delta` is large; an unbounded accumulator runs hundreds of catch-up steps in one frame and freezes the tab. Clamping `delta` (as above) and capping the number of substeps is the standard fix.
- **Interpolate the render transform** between the last two physics states so the meshes move smoothly even though the world steps at a lower rate than the display. Without this, a 60 Hz render of a 120 Hz world looks uneven.
- **`world.step()` takes no timestep in Rapier** (it uses the world's or the engine's fixed step); `cannon-es` takes `world.step(fixedStep, delta, maxSubSteps)`. Confirm the signature for your engine.

## 5. Cost

A physics step is CPU work on the main thread, in the same frame as your render call. It competes directly with the frame budget.

- **Cost scales with the number of *potential* contact pairs**, not the number of bodies. Broad-phase collision detection is the first cost, narrow-phase solving is the second.
- **Sleeping bodies cost nothing.** A settled body is excluded from the step until something touches it (`§6`).
- **A high-precision step is expensive.** Stepping at 1/240 is twice the cost of 1/120. Choose the lowest rate that keeps contacts stable.
- **Boxes are cheap; spheres are cheaper; convex hulls are expensive; triangle meshes are the most expensive.** Prefer primitive colliders, and stand in a proxy box for a complex mesh.

## 6. Sleeping

Sleeping is the mechanism that makes a scene with many settled objects affordable.

- A body with velocity below a threshold for a time is put to sleep and excluded from simulation.
- Contact with a moving body wakes it. Rapier: `body.sleep()`, `body.wakeUp()`, `body.isSleeping()`; call `wakeUp()` when you teleport a body.
- **Teleporting a sleeping body's position without waking it** produces an object that is visible in the wrong place and does not fall. This is a genuinely common and genuinely invisible bug.

```ts
body.setTranslation({ x: 0, y: 6, z: 0 }, true);
body.wakeUp();                        // or the body sleeps in mid-air
```

## 7. Collision layers and filtering

Not everything should collide with everything.

```ts
// Rapier: a 32-bit membership/mask pair
const ENEMY = 0b0001;
const DEBRIS = 0b0010;
const TRIGGER = 0b0100;

const debrisDesc = RAPIER.ColliderDesc.cuboid(0.1, 0.1, 0.1)
  .setCollisionGroups((DEBRIS << 16) | (ENEMY | DEBRIS));   // membership | mask
```

- **`membership` says what the body is; `mask` says what it collides with.** Both are 16-bit halves of a 32-bit word.
- **Set filters on the collider, not the body.** One body can have several colliders with different filters, which is how you model a shield or a weak point.
- **Without filtering, every body pair is tested** and the broad-phase cost grows quadratically. Filtering is a performance feature before it is a correctness one.

## 8. Trigger volumes vs collision response

A trigger reports overlap; it does not stop anything.

```ts
const triggerDesc = RAPIER.ColliderDesc.cuboid(1, 1, 1).setSensor(true);
const triggerBody = world.createRigidBody(RAPIER.RigidBodyDesc.fixed());
world.createCollider(triggerDesc, triggerBody);
```

- **Use a sensor for anything that only needs to know something entered a region** — a checkpoint, a scoring zone, an area that starts a sound. A full collision response for that is paying for a solver you did not need.
- **A trigger does not change motion.** If the object must *stop* at the boundary, that is a collision response, and it needs a non-sensor collider.
- **The two are not interchangeable** and the difference is a one-word flag, which is why it gets set wrong: a "trigger" that was meant to stop a ball becomes a ball that sails through everything.

## 9. Determinism

If the outcome must be reproducible — a replay, a lockstep multiplayer session, a test that asserts a final position — the simulation must be deterministic:

- **Fixed timestep** (`§4`), always, with the same step count.
- **Fixed step order** over bodies, with no iteration over an unordered set whose order varies between runs.
- **No `Math.random()` inside the step.** Generate the sequence up front and consume it.
- **Floating-point determinism is not guaranteed across platforms or compiler settings.** For genuine lockstep determinism you need a fixed-point library and a purpose-built engine, not Rapier. Treat that as a Level 3 architecture decision, not an integration detail.

## 10. Integrating with Three.js

```ts
// The sync is the part that leaks memory if you get it wrong
const bodies = new Map<THREE.Object3D, Rapier.RigidBody>();

function sync() {
  for (const [mesh, body] of bodies) {
    const t = body.translation();
    const r = body.rotation();
    mesh.position.set(t.x, t.y, t.z);
    mesh.quaternion.set(r.x, r.y, r.z, r.w);
  }
}
```

- **One mesh per body, one body per mesh, tracked in a map.** A mesh with no body and a body with no mesh are both defects; the map is what makes both visible at cleanup.
- **Remove both halves together.** Disposing the mesh without removing the body leaves a body simulating forever; removing the body without disposing the mesh leaks GPU resources. Do them in the same cleanup function.
- **Never read the physics state inside `useFrame` from React state.** Read it from the engine, write it to the object, and let React own the mount/unmount lifecycle only.
- **Prefer an existing bridge** (`@react-three/rapier`) over a hand-rolled synchronization layer, but read `RULEBOOK/CODE-QUALITY.md` §6 before adding it: it is still a dependency, and a per-frame React state sync is the thing it exists to prevent.

## Failure modes

- **A physics engine added for an object falling onto a floor.** One integration loop would have done it, with no dependency.
- **A dynamic body where a kinematic one was needed**, so the player character is pushed around by the objects it is meant to push.
- **A static body that is actually moved**, so collision response never updates and objects pass through it.
- **A variable timestep** (`world.step(delta)`), producing behaviour that differs per device.
- **No accumulator clamp**, so a long frame runs dozens of catch-up steps and the tab hangs.
- **`setTranslation` without `wakeUp()`**, leaving a body asleep in mid-air.
- **A sensor used where a collision response was required**, so nothing collides and the "trigger" is a ghost.
- **A trigger used where a sensor would have done**, paying for a solver to detect an area entry.
- **No collision filters**, so every pair is tested and the frame budget is spent on broad-phase.
- **Meshes synced without a body→mesh map**, so the cleanup disposes half the objects and the other half simulate forever.
- **React state updated every frame from the physics step**, so every simulation tick is a re-render.
- **`Math.random()` inside the physics step**, destroying any hope of a reproducible replay.