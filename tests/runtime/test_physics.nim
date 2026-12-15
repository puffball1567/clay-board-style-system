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

  test "Y-up poses map to pixel positions and clockwise Canvas coordinates":
    let pose = PhysicsPose2D(position: vec2(1, 2), radians: PI / 2)
    let origin = vec2(10, 100)
    let transform = pose.canvasTransform(origin, 20)
    check transform.transformPoint(vec2(0, 0)) == vec2(30, 60)
    check transform.transformPoint(vec2(5, 0)) == vec2(30, 55)
    expect ValueError: discard pose.canvasTransform(origin, 0)
    expect ValueError: discard pose.canvasTransform(vec2(NaN, 1), 1)

resetOutputFormatters()
