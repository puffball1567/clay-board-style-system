## Optional, backend-independent bridge from a fixed-step simulation to CBSS.
## The application owns the world, elapsed time and event handling.
import std/math
import ./core/geometry
import ./runtime/frame_scheduler

export geometry.Vec2, geometry.vec2, geometry.Affine2D

type
  PhysicsClock* = object
    hz, maxSteps: int
    remainder: int64

  ContactPhase* = enum
    contactStarted, contactEnded

  PhysicsContact* = object
    phase*: ContactPhase
    first*, second*: uint64  ## Opaque body keys scoped to one live world.
    step*: int             ## One-based step within this advance.

  PhysicsFrame* = object
    steps*: int
    skippedSteps*: int64
    alpha*: float64
    nextStepInNs*: int64
    contacts*: seq[PhysicsContact]
    droppedContacts*: uint64

  PhysicsPose2D* = object
    position*: Vec2
    radians*: float32

  PhysicsPoint3D* = tuple[x, y, z: float32]
  PhysicsPose3D* = object
    position*: PhysicsPoint3D
    rotation*: array[4, float32]  ## Unit quaternion in x, y, z, w order.

const
  maxPhysicsContacts* = 4096
  nanosPerSecond = 1_000_000_000'i64

proc initPhysicsClock*(hz = 60; maxSteps = 8): PhysicsClock =
  ## Bound catch-up work after stalls, retaining the fractional step.
  if hz notin 1 .. 1000 or maxSteps notin 1 .. 1024:
    raise newException(ValueError, "invalid physics rate or catch-up limit")
  PhysicsClock(hz: hz, maxSteps: maxSteps)

proc addContact*(frame: var PhysicsFrame; phase: ContactPhase; first, second: uint64) =
  if frame.contacts.len >= maxPhysicsContacts:
    inc frame.droppedContacts
    return
  frame.contacts.add PhysicsContact(phase: phase, first: first, second: second,
    step: frame.steps)

proc advancePhysics*[W](clock: var PhysicsClock; world: W; elapsedNs: int64): PhysicsFrame =
  ## Adapters implement stepPhysics(world, seconds: float32, frame: var PhysicsFrame).
  ## Split the interval before multiplying to handle even high(int64) safely.
  mixin stepPhysics
  if clock.hz == 0 or elapsedNs < 0:
    raise newException(ValueError, "uninitialized physics clock or negative interval")
  let partial = clock.remainder + (elapsedNs mod nanosPerSecond) * clock.hz
  let due = (elapsedNs div nanosPerSecond) * clock.hz + partial div nanosPerSecond
  clock.remainder = partial mod nanosPerSecond
  result.skippedSteps = max(0'i64, due - clock.maxSteps)
  result.alpha = clock.remainder.float64 / nanosPerSecond.float64
  result.nextStepInNs = (nanosPerSecond - clock.remainder + clock.hz - 1) div clock.hz
  for i in 1 .. int(min(due, clock.maxSteps.int64)):
    result.steps = i
    stepPhysics(world, 1'f32 / clock.hz.float32, result)

proc requestNextFrame*(frame: PhysicsFrame; scheduler: var FrameScheduler;
    nowSeconds: float64) =
  if frame.nextStepInNs > 0:
    scheduler.requestDeadline(nowSeconds + frame.nextStepInNs.float64 / nanosPerSecond.float64)

proc canvasTransform*(pose: PhysicsPose2D; origin: Vec2; pixelsPerUnit: float32): Affine2D =
  ## Convert a Y-up pose to a Y-down Canvas. Local sprite geometry uses pixels.
  for v in [origin.x, origin.y, pose.position.x, pose.position.y, pose.radians, pixelsPerUnit]:
    if v.classify in {fcNan, fcInf, fcNegInf}:
      raise newException(ValueError, "non-finite physics transform")
  if pixelsPerUnit <= 0:
    raise newException(ValueError, "pixels per unit must be positive")
  translationAffine2D(origin.x + pose.position.x * pixelsPerUnit,
    origin.y - pose.position.y * pixelsPerUnit) * rotationAffine2D(-pose.radians)
