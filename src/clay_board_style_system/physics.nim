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
    alpha*: float64  ## Fraction of the next tick, for interpolatePose.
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

proc checkAlpha(alpha: float64) =
  if not (alpha >= 0 and alpha <= 1):
    raise newException(ValueError, "physics interpolation requires alpha in [0, 1]")

proc mixCoordinate(a, b: float32; alpha: float64): float32 =
  # Blend in float64 so opposite finite float32 extremes are safe.
  if a.classify in {fcNan, fcInf, fcNegInf} or b.classify in {fcNan, fcInf, fcNegInf}:
    raise newException(ValueError, "non-finite physics coordinate")
  float32((1 - alpha) * a.float64 + alpha * b.float64)

proc interpolatePose*(previous, current: PhysicsPose2D; alpha: float64): PhysicsPose2D =
  ## Blend two successive snapshots for display, taking the shortest turn.
  checkAlpha(alpha)
  result.position = vec2(mixCoordinate(previous.position.x, current.position.x, alpha),
    mixCoordinate(previous.position.y, current.position.y, alpha))
  let a = previous.radians.float64
  let b = current.radians.float64
  if (b - a).classify in {fcNan, fcInf, fcNegInf}:
    raise newException(ValueError, "non-finite physics angle")
  if alpha == 0: return previous
  if alpha == 1: return current
  var delta = b - a
  if abs(delta) > PI:
    delta = delta mod (2 * PI)
    # Compare at snapshot precision to preserve the sign of a half-turn.
    if delta.float32 > PI.float32: delta -= 2 * PI
    elif delta.float32 < -PI.float32: delta += 2 * PI
  result.radians = float32(a + alpha * delta)

proc unitRotation[T: float32 | float64](q: array[4, T]): array[4, float64] =
  var squared = 0.0
  for v in q: squared += v.float64 * v.float64
  if squared == 0 or squared.classify in {fcNan, fcInf, fcNegInf}:
    raise newException(ValueError, "expected a finite non-zero quaternion")
  let scale = 1 / sqrt(squared)
  for i in 0 .. 3: result[i] = q[i].float64 * scale

proc interpolatePose*(previous, current: PhysicsPose3D; alpha: float64): PhysicsPose3D =
  ## Shortest-arc spherical interpolation of XYZW rotations.
  checkAlpha(alpha)
  result.position = (mixCoordinate(previous.position.x, current.position.x, alpha),
    mixCoordinate(previous.position.y, current.position.y, alpha),
    mixCoordinate(previous.position.z, current.position.z, alpha))
  let a = unitRotation(previous.rotation)
  var b = unitRotation(current.rotation)
  var dot = 0.0
  for i in 0 .. 3: dot += a[i] * b[i]
  # q and -q encode the same rotation. Keep both in the same hemisphere.
  if dot < 0:
    dot = -dot
    for v in b.mitems: v = -v
  var left = 1 - alpha
  var right = alpha
  # Use normalized linear interpolation near zero to avoid dividing by sin(0).
  if dot < 0.9995:
    let angle = arccos(dot)
    let scale = 1 / sin(angle)
    left = sin(left * angle) * scale
    right = sin(right * angle) * scale
  var blended: array[4, float64]
  for i in 0 .. 3: blended[i] = left * a[i] + right * b[i]
  let rotation = unitRotation(blended)
  for i in 0 .. 3: result.rotation[i] = float32(rotation[i])

proc canvasTransform*(pose: PhysicsPose2D; origin: Vec2; pixelsPerUnit: float32): Affine2D =
  ## Convert a Y-up pose to a Y-down Canvas. Local sprite geometry uses pixels.
  for v in [origin.x, origin.y, pose.position.x, pose.position.y, pose.radians, pixelsPerUnit]:
    if v.classify in {fcNan, fcInf, fcNegInf}:
      raise newException(ValueError, "non-finite physics transform")
  if pixelsPerUnit <= 0:
    raise newException(ValueError, "pixels per unit must be positive")
  translationAffine2D(origin.x + pose.position.x * pixelsPerUnit,
    origin.y - pose.position.y * pixelsPerUnit) * rotationAffine2D(-pose.radians)
