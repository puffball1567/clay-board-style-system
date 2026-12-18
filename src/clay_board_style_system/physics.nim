## Optional, backend-independent bridge from a fixed-step simulation to CBSS.
## The application owns the world, elapsed time and event handling.
import std/[math, options]
import ./core/geometry
import ./runtime/frame_scheduler
import ./physics_layers
export physics_layers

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

  PhysicsBodyOptions* = object
    ## Leave mass and density at zero for the engine defaults.
    mass*, density*: float32
    friction*, restitution*: Option[float32]
    layer*: Option[int]  ## Omit for static layer 0 or dynamic layer 1.

  PhysicsSpring* = object
    ## The zero value gives a rigid joint. A damping ratio of 1 is critical.
    frequencyHz*, dampingRatio*: float32

  PhysicsRayHit*[Point] = object
    bodyKey*: uint64
    position*: Point
    fraction*: float32  ## Zero at the start and one at the end of the segment.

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

proc validate*(options: PhysicsBodyOptions; dynamic: bool) =
  for v in [options.mass, options.density, options.friction.get(0),
            options.restitution.get(0)]:
    if v.classify in {fcNan, fcInf, fcNegInf} or v < 0:
      raise newException(ValueError, "body properties must be finite and non-negative")
  if options.restitution.get(0) > 1:
    raise newException(ValueError, "restitution must be in [0, 1]")
  if options.mass > 0 and options.density > 0:
    raise newException(ValueError, "choose either mass or density")
  if not dynamic and (options.mass > 0 or options.density > 0):
    raise newException(ValueError, "mass and density require a dynamic body")

proc validate*(spring: PhysicsSpring) =
  for v in [spring.frequencyHz, spring.dampingRatio]:
    if v.classify in {fcNan, fcInf, fcNegInf} or v < 0:
      raise newException(ValueError, "spring settings must be finite and non-negative")
  if spring.frequencyHz == 0 and spring.dampingRatio != 0:
    raise newException(ValueError, "damping requires a positive spring frequency")

proc checkPhysicsDistanceJoint*[P: Vec2 | PhysicsPoint3D](anchorA, anchorB: P;
    length: float32; spring: PhysicsSpring) =
  spring.validate()
  if length.classify in {fcNan, fcInf, fcNegInf} or length <= 0:
    raise newException(ValueError, "joint length must be finite and positive")
  let dx = anchorB.x - anchorA.x
  let dy = anchorB.y - anchorA.y
  var squared = dx * dx + dy * dy
  when P is PhysicsPoint3D:
    let dz = anchorB.z - anchorA.z
    squared += dz * dz
  if squared.classify in {fcNan, fcInf, fcNegInf} or squared == 0:
    raise newException(ValueError, "joint anchors need a finite, non-zero separation")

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

proc advancePhysics*[W](clock: var PhysicsClock; world: W; elapsedNs: int64;
    beforeStep: proc(seconds: float32) {.closure.} = nil): PhysicsFrame =
  ## Reapply continuous forces in beforeStep, once per executed tick.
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
  let seconds = 1'f32 / clock.hz.float32
  for i in 1 .. int(min(due, clock.maxSteps.int64)):
    result.steps = i
    if beforeStep != nil: beforeStep(seconds)
    stepPhysics(world, seconds, result)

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
