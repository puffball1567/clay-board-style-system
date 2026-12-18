import std/[math, options]
import ./debug3d
import clay_board_style_system/physics3d
import jolt
import ./query_contract, ./joint_contract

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
    if i == 1:
      let current = falling.physicsPose
      let halfway = interpolatePose(start, current, 0.5)
      doAssert current.position.y < halfway.position.y and halfway.position.y < start.position.y
      doAssert abs(halfway.rotation[3]) > 0.999
      doAssert falling.physicsPose == current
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
exerciseDebug3D()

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

proc queries() =
  var layers = initPhysicsLayers(3, enableAll = false)
  layers.setCollision(0, 1, true)
  var config = defaultWorldConfig()
  config.numThreads = 1
  let world = newPhysics3D(config = config, layers = layers)
  defer: world.close()
  layers.setCollision(1, 2, true)
  doAssert config.collisionLayers.len == 2 and config.collisionPairs.len == 2
  proc point(x, y: float32): PhysicsPoint3D = (x, y, 0'f32)
  exerciseQueries(world, point, (0.5'f32, 0.5'f32, 0.5'f32))
  world.close()
  doAssertRaises(JoltError): discard world.overlapPhysics(point(0, 0), 1)

queries()

proc nativeLayers() =
  var config = defaultWorldConfig()
  config.numThreads = 1
  config.collisionLayers.add collisionLayerConfig(1)
  let world = newPhysics3D(config = config)
  defer: world.close()
  const center = (0'f32, 0'f32, 0'f32)
  let body = world.addSphere(center, 1, options = PhysicsBodyOptions(layer: some(2)))
  doAssert body.collisionLayer == 2
  doAssert world.overlapPhysics(center, 2, layers = [2]).bodyKeys == @[body.bodyKey]

nativeLayers()

proc joints() =
  proc point(x, y: float32): PhysicsPoint3D = (x, y, 0'f32)
  var config = defaultWorldConfig()
  config.numThreads = 1
  let world = newPhysics3D(point(0, 0), config)
  defer: world.close()
  exerciseJoints(world, point, (0.25'f32, 0.25'f32, 0.25'f32))
  let a = world.addSphere(point(5, 5), 0.25)
  let b = world.addSphere((5'f32, 5'f32, 2'f32), 0.25)
  let other = newPhysics3D(config = config)
  defer: other.close()
  let foreign = other.addSphere(point(9, 5), 0.25)
  doAssertRaises(JoltError): discard addDistanceJoint(a, foreign, 1)
  let joint = addDistanceJoint(a, b, 2)
  doAssert joint.distanceLimits == (2'f32, 2'f32)
  joint.setPhysicsSpring(PhysicsSpring(frequencyHz: 3, dampingRatio: 0.5))
  doAssert joint.limitSpring == springSettings(3, 0.5)
  doAssertRaises(JoltError): a.close()
  world.close()
  doAssert not joint.isAlive
  doAssertRaises(JoltError): joint.setPhysicsSpring(PhysicsSpring())
  joint.close()

joints()
