# Optional physics

The application chooses an engine by import. The standard GUI import has
no physics initialization, compiler flags or engine dependencies. Both
simulations run on the CPU. They can supply poses to any renderer.

| Import under `clay_board_style_system/` | Purpose | Native dependency |
| --- | --- | --- |
| `physics` | Fixed steps, scheduler deadlines, contacts and pose values | None |
| `physics2d` | 2D default | box2d.nim 0.1.1 with its Box2D submodule |
| `physics3d` | 3D default | joltnim 0.2.0 and Jolt Physics 5.6.0 |
| `physics_debug` | Detached line frames and Canvas projection | None |
| `physics_debug2d` | Box2D wireframes and contact diagnostics | Same as `physics2d` |
| `physics_debug3d` | Jolt wireframes and velocity diagnostics | `physics3d` with the debug renderer |

The native examples and CI target Linux x86-64. The Jolt build below uses
GCC, C++17, CMake, Ninja and AVX2. Other native targets and CPU profiles
need their own matching build options and verification. The bindings and
engines are separate downloads. See the [notices](../THIRD_PARTY_NOTICES.md)
for the license files to include when distributing a binary.

## Try Box2D

From a CBSS development checkout with the usual SDL3 demo prerequisites, run

```sh
nimble install box2d@0.1.1
nimble physicsBoxes
```

Click a column to launch its top box or press B to bounce boxes near the
floor. D toggles collision outlines, contact points and normals. Space
drops a box, R resets and Escape exits. Set
`CBSS_PHYSICS_SMOKE=1` for a finite test. The [demo](../examples/physics_boxes.nim)
uses the monotonic time between frames and schedules the next simulation tick.

```nim
import clay_board_style_system/physics2d

proc simulate() =
  let world = newPhysics2D()
  defer: world.close()
  let floor = world.addBox(vec2(0, -0.5), vec2(5, 0.5), dynamic = false)
  let box = world.addBox(vec2(0, 3), vec2(0.5, 0.5))
  var clock = initPhysicsClock()
  for i in 1 .. 120:
    let frame = clock.advancePhysics(world, 16_666_667)
    for contact in frame.contacts:
      if contact.phase == contactStarted and floor.bodyKey in [contact.first, contact.second]:
        echo "Touched the floor"
  let transform = box.physicsPose.canvasTransform(vec2(320, 360), 40)
  echo transform

simulate()
```

Positions and half sizes use metres with positive Y up. The transform places
the world origin at the given pixel position, flips the Y axis for position
and rotation, and takes local drawing coordinates in pixels. Use it between
`canvas.save()` and `canvas.restore()`. Import `box2d` for additional operations
on `world.nativeId` and `box.nativeId`. The world owns Box2D bodies. Use
`close()` on CBSS handles for early removal.

## Try Jolt

Run the following from the checkout root. Use the same headers, defines,
CPU features and library for the entire C++ build.

```sh
git clone --depth 1 -b v0.2.0 https://github.com/puffball1567/jolt-nim.git nimcache/joltnim
git clone --depth 1 -b v5.6.0 https://github.com/jrouwe/JoltPhysics.git nimcache/jolt
CBSS_JOLT_NIM_SRC=$(sh tools/physics/prepare_joltnim.sh nimcache/joltnim/src)
export CBSS_JOLT_NIM_SRC
export CBSS_JOLT_ROOT="$PWD/nimcache/jolt"
export CBSS_JOLT_LIB="$PWD/nimcache/jolt-build/libJolt.a"
sh tools/physics/build_jolt.sh
sh tools/physics/jolt_cpp.sh -r --path:src --out:nimcache/check_jolt tests/physics/test_jolt.nim
```

The preparation step verifies the pinned Nim source and creates a private
copy under `nimcache`. It patches the rigid body, constraint and world destructors to
release managed fields under ARC and ORC. Keep that directory for subsequent
builds. The original checkout and Nimble packages stay unchanged. Recheck
the patch and Valgrind tests before upgrading the binding.

```nim
import clay_board_style_system/physics3d

proc simulate() =
  let world = newPhysics3D()
  defer: world.close()
  let box = world.addBox((0'f32, 3'f32, 0'f32), (0.5'f32, 0.5'f32, 0.5'f32))
  var clock = initPhysicsClock()
  discard clock.advancePhysics(world, 16_666_667)
  echo box.physicsPose

simulate()
```

Keep Jolt body handles alive for as long as the bodies should exist.
These are native `jolt.World` and `jolt.Body` references. Import `jolt` for
engine-specific features. The pose contains position and an XYZW quaternion.
The application supplies its 3D rendering and camera.

## Shapes and motion

Use `addBox` or `addCapsule` in either dimension. Capsules run along local Y,
with `halfHeight` measured from the centre to each cap centre. The full
height is twice the sum of half height and radius. Box2D also supports
`addCircle` and `addConvexPolygon` with 3 to 8 distinct hull vertices in
local coordinates. Jolt supports `addSphere`.

Pass `options = PhysicsBodyOptions(...)` when creating a body. A positive
`mass` specifies kilograms. Alternatively set `density` in kg/m² for 2D or
kg/m³ for 3D. Leaving both zero preserves the engine default. Static bodies
accept neither override. Set `friction` and `restitution` with `some(value)`
from `std/options`. Friction must be non-negative and restitution must be
between zero and one. Omitting either keeps its native default.

```nim
import std/options
import clay_board_style_system/physics2d

proc launch() =
  let world = newPhysics2D(vec2(0, 0))
  defer: world.close()
  let ball = world.addCircle(vec2(0, 0), 0.5,
    options = PhysicsBodyOptions(mass: 2, restitution: some(0.75'f32)))
  let hit = world.castPhysicsRay(vec2(-2, 0), vec2(2, 0))
  if hit.isSome and hit.get.bodyKey == ball.bodyKey:
    ball.applyImpulse(vec2(4, 0))
  var clock = initPhysicsClock()
  discard clock.advancePhysics(world, 50_000_000, proc(seconds: float32) =
    ball.applyAcceleration(vec2(0, 1)))
  doAssert abs(ball.physicsVelocity.x - 2) < 0.001
  doAssert abs(ball.physicsVelocity.y - 0.05) < 0.001

launch()
```

- Read `physicsMass` on a dynamic body. Read or set `physicsVelocity` and
  `physicsAngularVelocity` with their corresponding `setPhysicsVelocity` and
  `setPhysicsAngularVelocity` procedures. Units are metres per second and
  radians per second.
- Use `applyImpulse` or `applyAngularImpulse` once per discrete action. Pass an
  optional world-space point to `applyImpulse` or `applyForce` to push away
  from the centre of mass and produce rotation.
- Use `applyAcceleration`, `applyForce` and `applyTorque` in the optional
  `beforeStep` callback for continuous input. It runs once per simulated
  tick, including catch-up ticks. Skipped ticks and frames without steps
  do not run the callback. Both engines integrate forces over time.
- Motion controls require a live dynamic body. Linear values are `Vec2` or
  `PhysicsPoint3D`. Angular values are a scalar in 2D and a vector in 3D.
- `castPhysicsRay(start, finish)` returns the closest hit along a world-space
  segment, or `none`. The hit contains the body key, position and fraction
  of the segment travelled. Use distinct endpoints and start outside the
  target. Initial overlaps follow the engine's native query rules.

## Distance joints and springs

Use `addDistanceJoint(a, b, length)` to keep the centres of mass a fixed
distance apart. A positive spring frequency lets the joint stretch and
compress. This example starts one metre beyond the spring's rest length.

```nim
import clay_board_style_system/physics2d

proc bounce() =
  let world = newPhysics2D(vec2(0, 0))
  defer: world.close()
  let pivot = world.addCircle(vec2(0, 0), 0.1, dynamic = false)
  let bob = world.addCircle(vec2(0, -3), 0.25)
  let joint = addDistanceJoint(pivot, bob, 2,
    PhysicsSpring(frequencyHz: 2, dampingRatio: 0.25))
  defer: joint.close()
  var clock = initPhysicsClock()
  for tick in 1 .. 120:
    if tick == 60:
      joint.setPhysicsSpring(PhysicsSpring(frequencyHz: 2, dampingRatio: 1))
    discard clock.advancePhysics(world, 16_666_667)
  echo bob.physicsPose

bounce()
```

The same calls work with Jolt bodies. To attach at specific points, use
`addDistanceJoint(a, b, anchorA, anchorB, length, spring)`. Supply two
distinct world-space points (`Vec2` or `PhysicsPoint3D`) at creation time.
Each anchor then moves with its body. Both bodies must belong to the same
world and at least one must be dynamic. Their collision layers still apply.

- Use a positive rest length in metres. Box2D requires at least 0.005 m
  with its default unit scale.
- A damping ratio of zero gives an undamped spring and one gives critical
  damping. Use finite non-negative settings. Keep the frequency well below
  half the simulation tick rate. To make the joint rigid again, call
  `joint.setPhysicsSpring(PhysicsSpring())`.
- Keep the handle and call `joint.close()` before closing either body.
  Box2D owns the joint and removes it automatically if a body is destroyed.
  Jolt uses a reference-counted `jolt.Constraint` and rejects explicit body
  removal while the joint is live. Both adapters expose `joint.isAlive`.
  For engine-specific controls use `joint.nativeId` in 2D or the constraint
  itself in 3D.

## Collision layers and area queries

A layer answers two independent questions. Which bodies should collide
during simulation? Which bodies should a tool, camera or game rule find?
An item can be visible to a pickup query while the player walks through it.

```nim
import std/options
import clay_board_style_system/physics2d

proc findItem() =
  const items = 2
  var layers = initPhysicsLayers(3, enableAll = false)
  layers.setCollision(staticPhysicsLayer, dynamicPhysicsLayer, true)
  let world = newPhysics2D(layers = layers)
  defer: world.close()
  let item = world.addCircle(vec2(1, 0), 0.25, dynamic = false,
    options = PhysicsBodyOptions(layer: some(items)))
  let nearby = world.overlapPhysics(vec2(0, 0), radius = 2, layers = [items])
  doAssert item.bodyKey in nearby.bodyKeys
  let hit = world.castPhysicsRay(vec2(-2, 0), vec2(2, 0), layers = [items])
  doAssert hit.get.bodyKey == item.bodyKey

findItem()
```

Configure 2 to 32 layers, numbered from zero. Static bodies default to
layer 0 and dynamic bodies to layer 1. By default all pairs except layer
0 with itself are enabled. To start with an empty table, pass
`enableAll = false`. Set a pair once with `setCollision(a, b, enabled)`.
The rule applies in both directions. Pass the finished table to
`newPhysics2D` or `newPhysics3D`. Each world keeps a snapshot of the rules.
A body's motion type still controls whether it can move.

Pass `center` and a positive `radius` to search a circle or sphere.
Pass `center` and a vector `halfSize` to search an axis-aligned rectangle
or box. Use world coordinates in metres. Both overloads test the actual
shapes. An empty or omitted `layers` list searches every layer. A nonempty
list includes just those layers, even when their contacts are disabled.
Ray queries filter candidates before choosing the closest hit.

`PhysicsOverlap.bodyKeys` contains unique, sorted body keys. The default
limit is 256 bodies. Set `maxHits` between 1 and 4096. When `truncated` is
true, the engine selected a subset. Increase the limit or narrow the query
before relying on a complete set. The subset has no distance ordering.

When mixing these APIs with native calls, Box2D uses category bit N for
layer N and reserves mask bit 63 for queries. Jolt uses object layer N.
Providing a CBSS layer table replaces the native Jolt layer and pair tables
for the new world. Omitting it preserves the supplied `WorldConfig`.

## Debug drawing

Import the debug adapter for your engine. It re-exports the corresponding
physics adapter. Capture on the world owner thread after stepping, then
draw over your scene before submitting the Canvas. The returned frame owns
its coloured line segments in world coordinates. No body references, native
pointers or callbacks survive capture. The frame remains usable after the
world closes. Skip capture when the overlay is hidden.

```nim
import clay_board_style_system
import clay_board_style_system/physics_debug2d

let world = newPhysics2D()
discard world.addCircle(vec2(0, 1), 0.5)
let frame = world.capturePhysicsDebug(bounds = true, contacts = true)
world.close()
let canvas = newCanvas2D()
canvas.drawPhysicsDebug(frame, vec2(320, 360), 40, width = 2)
doAssert canvas.commands.len > 0
```

Both engines draw shapes and joints by default. Pass `shapes = false` or
`joints = false` to disable either. Use `bounds = true` for axis-aligned
bounding boxes. Box2D offers contact crosses and normals with `contacts = true`.
Jolt offers velocity lines with `velocities = true`. The overlay shows the
current simulation state. It can lead interpolated artwork by one tick.

Each capture keeps up to `maxLines` segments (default 4096, range 1 to
65536). Check `frame.truncated` to detect discarded lines. The limit bounds
stored geometry. The native engine still visits the scene. Native text and
filled triangles are omitted. Consecutive lines of one colour share Canvas
paths in groups of up to 64 segments.

### Jolt debug build

Use the pinned source, prepared binding and environment in [Try Jolt](#try-jolt).
Build a separate library with the Jolt debug renderer enabled. Set the same
flag for the Nim build to keep the C++ definitions aligned.

```sh
export CBSS_JOLT_DEBUG_LIB="$PWD/nimcache/jolt-debug-build/libJolt.a"
CBSS_JOLT_DEBUG_RENDERER=1 sh tools/physics/build_jolt.sh nimcache/jolt-debug-build
CBSS_JOLT_DEBUG_RENDERER=1 CBSS_JOLT_LIB="$CBSS_JOLT_DEBUG_LIB" \
  sh tools/physics/jolt_cpp.sh -r --path:src --out:nimcache/check_debug tests/physics/test_jolt.nim
```

Without that build option, Jolt capture raises `JoltError`. The ordinary
physics adapter still works. With both library paths set, the native test
script below checks the standard and debug builds separately.

The built-in projection uses the XY plane, flips Y and takes a pixel origin
and pixels per metre. For another camera, pass a procedure that clips and
projects each segment into Canvas coordinates. Return false to skip it.
The optional `camera` argument to Jolt capture sets the native camera position
for level of detail. Your projector controls the actual view.

```nim
import clay_board_style_system
import clay_board_style_system/physics_debug3d

proc topDown(a, b: PhysicsPoint3D; start, finish: var Vec2): bool =
  start = vec2(320 + 40 * a.x, 180 + 40 * a.z)
  finish = vec2(320 + 40 * b.x, 180 + 40 * b.z)
  true

proc preview() =
  let world = newPhysics3D()
  defer: world.close()
  let body = world.addBox((0'f32, 0'f32, 0'f32), (1'f32, 1'f32, 1'f32))
  let canvas = newCanvas2D()
  canvas.drawPhysicsDebug(world.capturePhysicsDebug(), topDown)
  doAssert body.isAlive and canvas.commands.len > 0

preview()
```

## Frame contract and other engines

Keep the world and clock on their owner thread. Pass elapsed nanoseconds
once per update. The default clock runs at 60 Hz and executes at most eight
steps per update. It reports discarded whole steps in `skippedSteps`, retains
the fractional remainder in `alpha` and exposes `nextStepInNs`.
Use `frame.requestNextFrame(scheduler, nowSeconds)` to schedule the next tick
alongside earlier UI deadlines. The application decides when to pause or stop.

A custom adapter only needs the following operation in scope. The clock
accepts a reference or another handle to mutable engine state.

```nim
import clay_board_style_system/physics

type MyWorld = ref object
  elapsed: float32

proc stepPhysics(world: MyWorld, seconds: float32, frame: var PhysicsFrame) =
  world.elapsed += seconds
  # Step the engine here. Copy notifications with frame.addContact(...).

var clock = initPhysicsClock()
let world = MyWorld()
doAssert clock.advancePhysics(world, 50_000_000).steps == 3
```

Publish poses as `PhysicsPose2D` or `PhysicsPose3D` values. Process contacts
after each advance. The two body keys are opaque, scoped to one live world
and unordered. Events carry the one-based step within this frame. Multiple
shape pairs can report the same bodies. The adapter copies at most 4096
events per frame. `droppedContacts` includes overflow and unresolvable
Box2D shapes. The Jolt adapter drains the whole native event queue and
includes all native queue losses in that counter. Only contact starts and
ends are forwarded. Applications that require the full native stream can
provide their own step operation.

## Interpolate poses for display

Pass two consecutive poses and `frame.alpha` to `interpolatePose`. Save the
previous pose **before each executed step**. When a frame catches up on
several steps, this keeps the final pair. A frame with no steps retains both
poses and advances only the fraction. Initialize the previous pose when a
body spawns and reset it after a teleport.

```nim
import clay_board_style_system/physics2d

proc preview() =
  let world = newPhysics2D(vec2(0, 0))
  defer: world.close()
  let ball = world.addCircle(vec2(0, 0), 0.25)
  ball.setPhysicsVelocity(vec2(6, 0))
  var previous = ball.physicsPose
  var clock = initPhysicsClock()
  proc remember(seconds: float32) =
    previous = ball.physicsPose

  for elapsedNs in [25_000_000'i64, 4_000_000, 40_000_000]:
    let frame = clock.advancePhysics(world, elapsedNs, remember)
    let displayed = interpolatePose(previous, ball.physicsPose, frame.alpha)
    echo displayed.canvasTransform(vec2(320, 360), 40)

preview()
```

Interpolation adds one simulation tick of display latency. Continue to use
the live body for collisions, queries and controls. See the
[Box2D demo](../examples/physics_boxes.nim) for multiple bodies.

Both overloads blend positions linearly and take the shorter rotation.
The 2D result can cross the ±π boundary. The 3D overload normalizes XYZW
quaternions, treats opposite signs as equivalent and uses spherical
interpolation with a normalized linear fallback for nearly equal rotations.
The helper rejects non-finite values, fractions outside [0, 1] and zero
quaternions. It only reads snapshots and works with custom adapters.

## Native regression suite

With the Jolt environment above and Valgrind, binutils and Cargo installed,
run

```sh
git clone --depth 1 --recurse-submodules -b v0.1.1 https://github.com/jon-edward/box2d.nim.git nimcache/box2d-nim
export CBSS_BOX2D_SRC="$PWD/nimcache/box2d-nim/src"
sh tests/physics/run_native.sh
```

The suite checks the GUI binary for accidental engine linkage, runs both
adapters under Valgrind with ARC and ORC, then exercises the SDL3 demo with
the dummy video driver. The regular suite covers timing, a custom adapter,
event limits, scheduling and Canvas transforms without native dependencies.
The [joint tests](../tests/physics/joint_contract.nim) exercise offset anchors,
oscillation, damping, switching back to a rigid joint and releasing the joint
in both engines.

### Checking the joltnim 0.2.0 cleanup patch

This standalone case uses only the binding. Run it with Nim 2.2.10,
`nim cpp --mm:arc -d:useMalloc` and the flags in `tools/physics/jolt_cpp.sh`.
Compare `valgrind --leak-check=full` with `CBSS_JOLT_NIM_SRC` pointing first
to the original source and then to the prepared copy. Recompile for each
run. On Linux x86-64 the original lost 240 bytes directly and 12 indirectly.
The prepared copy freed all allocations.

```nim
import jolt

proc run() =
  var config = defaultWorldConfig()
  config.numThreads = 1
  let world = newWorld(config)
  let shape = boxShape(vec3(0.5, 0.5, 0.5))
  let body = world.addDynamicBody(shape, vec3(0, 1, 0))
  body.close()
  world.close()

run()
```
