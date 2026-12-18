import std/[math, options, unittest]
import clay_board_style_system
import clay_board_style_system/physics

type TestWorld = ref object
  calls: int
  seconds: float64

proc stepPhysics(world: TestWorld; dt: float32; frame: var PhysicsFrame) =
  inc world.calls
  world.seconds += dt
  frame.addContact(contactStarted, 12, 34)

suite "backend-independent physics":
  test "a third-party world shares exact 60 Hz timing and ordered contacts":
    var clock = initPhysicsClock()
    let world = TestWorld()
    var total = 0
    for i in 0 ..< 100:
      let frame = clock.advancePhysics(world, 10_000_000)
      total += frame.steps
      check frame.contacts.len == frame.steps
      check frame.alpha >= 0 and frame.alpha < 1
    check total == 60 and world.calls == 60
    check abs(world.seconds - 1) < 0.000001
    let burst = clock.advancePhysics(world, 50_000_000)
    check burst.steps == 3 and burst.skippedSteps == 0
    check burst.contacts[2] == PhysicsContact(phase: contactStarted, first: 12,
      second: 34, step: 3)

  test "bounded catch-up preserves the fractional step and earlier UI deadlines":
    var clock = initPhysicsClock(hz = 100, maxSteps = 2)
    let world = TestWorld()
    let burst = clock.advancePhysics(world, 55_000_000)
    check burst.steps == 2 and burst.skippedSteps == 3
    check burst.alpha == 0.5 and burst.nextStepInNs == 5_000_000
    var scheduler = initFrameScheduler()
    burst.requestNextFrame(scheduler, 0)
    check scheduler.nextDeadline.get == 0.005
    burst.requestNextFrame(scheduler, 1)
    check scheduler.nextDeadline.get == 0.005
    check clock.advancePhysics(world, 4_999_999).steps == 0
    check clock.advancePhysics(world, 1).steps == 1
    check clock.advancePhysics(world, high(int64)).steps == 2

  test "invalid input does not step and event storage stays bounded":
    let world = TestWorld()
    var clock: PhysicsClock
    expect ValueError: discard clock.advancePhysics(world, 0)
    expect ValueError: discard initPhysicsClock(0)
    expect ValueError: discard initPhysicsClock(maxSteps = 0)
    clock = initPhysicsClock()
    expect ValueError: discard clock.advancePhysics(world, -1)
    check world.calls == 0
    var frame: PhysicsFrame
    for i in 0 .. maxPhysicsContacts: frame.addContact(contactEnded, 1, 2)
    check frame.contacts.len == maxPhysicsContacts and frame.droppedContacts == 1

  test "continuous controls run before each simulated tick only":
    let world = TestWorld()
    var clock = initPhysicsClock(hz = 100, maxSteps = 2)
    var calls = 0
    proc control(seconds: float32) =
      check world.calls == calls
      check seconds == 0.01'f32
      inc calls
    check clock.advancePhysics(world, 1, control).steps == 0
    check calls == 0
    check clock.advancePhysics(world, 50_000_000, control).skippedSteps == 3
    check calls == 2 and world.calls == 2

  test "reject ambiguous mass and invalid material values":
    PhysicsBodyOptions(friction: some(0'f32), restitution: some(1'f32)).validate(false)
    for invalid in [
        PhysicsBodyOptions(mass: 1, density: 2),
        PhysicsBodyOptions(mass: -1),
        PhysicsBodyOptions(density: Inf),
        PhysicsBodyOptions(friction: some(-1'f32)),
        PhysicsBodyOptions(restitution: some(1.1'f32)),
        PhysicsBodyOptions(restitution: some(NaN.float32))]:
      expect ValueError: invalid.validate(true)
    expect ValueError: PhysicsBodyOptions(mass: 1).validate(false)

  test "layer rules are symmetric, bounded and copied by value":
    var layers = initPhysicsLayers(maxPhysicsLayers)
    check not layers.canCollide(0, 0)
    check layers.canCollide(0, 1) and layers.canCollide(1, 1)
    check layers.canCollide(31, 31)
    let original = layers
    layers.setCollision(31, 0, false)
    check not layers.canCollide(0, 31)
    check not layers.canCollide(31, 0)
    check original.canCollide(0, 31)
    layers.setCollision(0, 31, true)
    check layers.canCollide(31, 0)
    layers.setCollision(31, 31, false)
    check not layers.canCollide(31, 31)
    expect ValueError: layers.setCollision(1, 32, false)
    expect ValueError: discard layers.canCollide(-1, 0)
    expect ValueError: discard initPhysicsLayers(1)
    expect ValueError: discard initPhysicsLayers(maxPhysicsLayers + 1)

  test "display retains the last pair through skipped ticks and zero-step frames":
    var clock = initPhysicsClock(hz = 100, maxSteps = 2)
    let world = TestWorld()
    var previous: PhysicsPose2D
    proc snapshot(): PhysicsPose2D =
      PhysicsPose2D(position: vec2(world.calls.float32, 0))
    proc remember(seconds: float32) =
      previous = snapshot()
    let burst = clock.advancePhysics(world, 55_000_000, remember)
    check burst.steps == 2 and burst.skippedSteps == 3
    check interpolatePose(previous, snapshot(), burst.alpha).position.x == 1.5
    let idle = clock.advancePhysics(world, 2_500_000, remember)
    check idle.steps == 0
    check interpolatePose(previous, snapshot(), idle.alpha).position.x == 1.75
    check world.calls == 2

  test "2D interpolation takes the short turn across the angle wrap":
    let a = PhysicsPose2D(position: vec2(-1, 4), radians: degToRad(170.0).float32)
    let b = PhysicsPose2D(position: vec2(3, 2), radians: degToRad(-170.0).float32)
    check interpolatePose(a, b, 0) == a
    check interpolatePose(a, b, 1) == b
    let mid = interpolatePose(a, b, 0.5)
    check mid.position == vec2(1, 3)
    check abs(mid.radians - PI) < 0.00001
    check abs(interpolatePose(b, a, 0.5).radians + PI) < 0.00001
    let halfTurn = PhysicsPose2D(radians: PI.float32)
    check abs(interpolatePose(PhysicsPose2D(), halfTurn, 0.5).radians - PI / 2) < 0.00001

  test "3D quaternion interpolation follows the short arc at uniform angular speed":
    let a = PhysicsPose3D(position: (1'f32, 3'f32, -1'f32), rotation: [0'f32, 0, 0, 1])
    # A negative representative of a 120 degree turn about Y.
    let b = PhysicsPose3D(position: (9'f32, -1'f32, 3'f32),
      rotation: [0'f32, -sqrt(0.75'f32), 0, -0.5])
    let quarter = interpolatePose(a, b, 0.25)
    check quarter.position == (3'f32, 2'f32, 0'f32)
    check abs(quarter.rotation[1] - sin(PI / 12)) < 0.000001
    check abs(quarter.rotation[3] - cos(PI / 12)) < 0.000001
    check interpolatePose(a, b, 0) == a
    let last = interpolatePose(a, b, 1)
    check last.position == b.position
    check abs(last.rotation[1] + b.rotation[1]) < 0.000001
    check abs(last.rotation[3] + b.rotation[3]) < 0.000001

  test "equivalent and almost identical rotations stay normalized":
    let a = PhysicsPose3D(rotation: [0'f32, 0, 0, 1])
    let negative = PhysicsPose3D(rotation: [0'f32, 0, 0, -1])
    check interpolatePose(a, negative, 0.5) == a
    let near = PhysicsPose3D(rotation: [0.001'f32, 0, 0, 1])
    let q = interpolatePose(a, near, 0.5).rotation
    check abs(q[0] - 0.0005) < 0.000001
    check abs(q[0] * q[0] + q[3] * q[3] - 1) < 0.000001

  test "invalid interpolation inputs fail before drawing":
    let a = PhysicsPose2D()
    let b = PhysicsPose3D(rotation: [0'f32, 0, 0, 1])
    for invalid in [-0.1, 1.1, Inf, NegInf, NaN]:
      expect ValueError: discard interpolatePose(a, a, invalid)
      expect ValueError: discard interpolatePose(b, b, invalid)
    expect ValueError: discard interpolatePose(a, PhysicsPose2D(radians: Inf), 0)
    expect ValueError: discard interpolatePose(PhysicsPose2D(position: vec2(0, NaN)), a, 1)
    expect ValueError: discard interpolatePose(b, PhysicsPose3D(), 0.5)
    var bad = b
    bad.rotation[2] = Inf
    expect ValueError: discard interpolatePose(bad, b, 0.5)
    bad = b
    bad.position.z = NaN
    expect ValueError: discard interpolatePose(b, bad, 0.5)

  test "Y-up poses map to pixel positions and clockwise Canvas coordinates":
    let pose = PhysicsPose2D(position: vec2(1, 2), radians: PI / 2)
    let origin = vec2(10, 100)
    let transform = pose.canvasTransform(origin, 20)
    check transform.transformPoint(vec2(0, 0)) == vec2(30, 60)
    check transform.transformPoint(vec2(5, 0)) == vec2(30, 55)
    expect ValueError: discard pose.canvasTransform(origin, 0)
    expect ValueError: discard pose.canvasTransform(vec2(NaN, 1), 1)

resetOutputFormatters()
