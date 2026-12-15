import std/[math, options]
import clay_board_style_system/physics3d
import jolt

proc run() =
  var config = defaultWorldConfig()
  config.numThreads = 1
  let world = newPhysics3D(config = config)
  defer: world.close()
  let ground = world.addBox((0'f32, -0.5'f32, 0'f32), (5'f32, 0.5'f32, 5'f32), dynamic = false)
  let falling = world.addBox((0'f32, 3'f32, 0'f32), (0.5'f32, 0.5'f32, 0.5'f32))
  var clock = initPhysicsClock()
  let start = falling.physicsPose
  var contacted = false
  for i in 1 .. 120:
    let frame = clock.advancePhysics(world, 16_666_667)
    doAssert frame.steps == 1 and frame.droppedContacts == 0
    for event in frame.contacts:
      if event.phase == contactStarted:
        doAssert (event.first == ground.bodyKey and event.second == falling.bodyKey) or
          (event.second == ground.bodyKey and event.first == falling.bodyKey)
        contacted = true
  doAssert contacted and start.position.y == 3
  doAssert abs(falling.physicsPose.position.y - 0.5) < 0.04
  doAssert abs(falling.physicsPose.rotation[3]) > 0.99
  falling.setLinearVelocity(jolt.vec3(0, 8, 0))
  var separated = false
  for i in 1 .. 10:
    for event in clock.advancePhysics(world, 16_666_667).contacts:
      if event.phase == contactEnded: separated = true
  doAssert separated
  falling.close()
  doAssert not falling.isAlive
  world.close()
  doAssert not ground.isAlive

run()

proc controls() =
  const zero = (0'f32, 0'f32, 0'f32)
  var config = defaultWorldConfig()
  config.numThreads = 1
  let world = newPhysics3D(zero, config)
  defer: world.close()
  let ball = world.addSphere(zero, 0.5, options = PhysicsBodyOptions(
    mass: 2, friction: some(0.4'f32), restitution: some(0.8'f32)))
  doAssert abs(ball.physicsMass - 2) < 0.0001
  doAssert ball.friction == 0.4'f32 and ball.restitution == 0.8'f32
  let capsule = world.addCapsule((4'f32, 0'f32, 0'f32), 1, 0.5,
    options = PhysicsBodyOptions(density: 2))
  doAssert abs(capsule.physicsMass - 2 * (PI / 2 + PI / 6)) < 0.0001
  let wall = world.addBox((-4'f32, 0'f32, 0'f32), (1'f32, 1'f32, 1'f32), dynamic = false)
  let hit = world.castPhysicsRay((-2'f32, 0'f32, 0'f32), (8'f32, 0'f32, 0'f32)).get
  doAssert hit.bodyKey == ball.bodyKey
  doAssert abs(hit.position.x + 0.5) < 0.0001 and abs(hit.fraction - 0.15) < 0.0001
  doAssert world.castPhysicsRay((4'f32, 3'f32, 0'f32),
    (4'f32, 0'f32, 0'f32)).get.bodyKey == capsule.bodyKey
  doAssert world.castPhysicsRay((-2'f32, 3'f32, 0'f32), (8'f32, 3'f32, 0'f32)).isNone

  ball.applyImpulse((4'f32, 0'f32, 0'f32))
  doAssert abs(ball.physicsVelocity.x - 2) < 0.0001
  ball.applyImpulse((1'f32, 0'f32, 0'f32), (0'f32, 0.25'f32, 0'f32))
  doAssert ball.physicsAngularVelocity.z < 0
  ball.setPhysicsVelocity(zero)
  ball.setPhysicsAngularVelocity(zero)
  ball.applyAngularImpulse((0'f32, 0'f32, 0.1'f32))
  doAssert ball.physicsAngularVelocity.z > 0
  ball.setPhysicsAngularVelocity(zero)
  var clock = initPhysicsClock()
  let frame = clock.advancePhysics(world, 50_000_000, proc(dt: float32) =
    ball.applyAcceleration((1'f32, 0'f32, 0'f32))
    ball.applyForce((2'f32, 0'f32, 0'f32))
    ball.applyForce((0'f32, 2'f32, 0'f32), (0.25'f32, 0'f32, 0'f32))
    ball.applyTorque((0'f32, 0'f32, 1'f32)))
  doAssert frame.steps == 3
  # Jolt applies a small amount of damping by default.
  doAssert abs(ball.physicsVelocity.x - 0.1) < 0.001
  doAssert abs(ball.physicsVelocity.y - 0.05) < 0.001
  doAssert ball.physicsAngularVelocity.z > 0

  doAssertRaises(ValueError): wall.applyForce(zero)
  doAssertRaises(ValueError): ball.applyImpulse((NaN.float32, 0'f32, 0'f32))
  doAssertRaises(ValueError): discard world.castPhysicsRay(zero, zero)
  doAssertRaises(ValueError): discard world.addSphere(zero, -1)
  doAssertRaises(ValueError): discard world.addCapsule(zero, 0, 1)
  ball.close()
  doAssertRaises(ValueError): ball.applyTorque(zero)

controls()
