# Optional physics

The application chooses an engine by import. The standard GUI import has
no physics initialization, compiler flags or engine dependencies. Both
simulations run on the CPU. They can supply poses to any renderer.

| Import under `clay_board_style_system/` | Purpose | Native dependency |
| --- | --- | --- |
| `physics` | Fixed steps, scheduler deadlines, contacts and pose values | None |
| `physics2d` | 2D default | box2d.nim 0.1.1 with its Box2D submodule |
| `physics3d` | 3D default | joltnim 0.2.0 and Jolt Physics 5.6.0 |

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

Press Space to drop a box, R to reset and Escape to exit. Set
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
copy under `nimcache`. It patches the rigid body and world destructors to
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
