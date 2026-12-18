import std/[math, options]
import ./debug2d
import clay_board_style_system/physics2d
import box2d
import ./query_contract, ./joint_contract

proc run() =
  let world = newPhysics2D()
  defer: world.close()
  let ground = world.addBox(vec2(0, -0.5), vec2(5, 0.5), dynamic = false)
  let falling = world.addBox(vec2(0, 3), vec2(0.5, 0.5))
  let start = falling.physicsPose
  var clock = initPhysicsClock()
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
  b2Body_SetLinearVelocity(falling.nativeId, b2Vec2(y: 8))
  var separated = false
  for i in 1 .. 10:
    for event in clock.advancePhysics(world, 16_666_667).contacts:
      if event.phase == contactEnded: separated = true
  doAssert separated
  falling.close()
  falling.close()
  doAssert not falling.isAlive
  doAssertRaises(ValueError): discard falling.physicsPose
  doAssertRaises(ValueError): discard world.addBox(vec2(0, 0), vec2(-1, 1))
  doAssertRaises(ValueError): discard world.addBox(vec2(NaN, 0), vec2(1, 1))
  world.close()
  doAssert not ground.isAlive
  doAssertRaises(ValueError): discard clock.advancePhysics(world, 16_666_667)

run()
exerciseDebug2D()

proc controls() =
  let zero = vec2(0, 0)
  let world = newPhysics2D(zero)
  defer: world.close()
  let ball = world.addCircle(zero, 0.5, options = PhysicsBodyOptions(
    mass: 2, friction: some(0.4'f32), restitution: some(0.8'f32)))
  doAssert abs(ball.physicsMass - 2) < 0.0001
  var shape: b2ShapeId
  doAssert b2Body_GetShapes(ball.nativeId, addr shape, 1) == 1
  doAssert b2Shape_GetFriction(shape) == 0.4'f32
  doAssert b2Shape_GetRestitution(shape) == 0.8'f32
  let capsule = world.addCapsule(vec2(4, 0), 1, 0.5, options = PhysicsBodyOptions(density: 2))
  doAssert abs(capsule.physicsMass - 2 * (2 + PI / 4)) < 0.0001
  let wall = world.addConvexPolygon(vec2(-4, 0),
    [vec2(0, 1), vec2(-1, -1), vec2(1, -1)], dynamic = false)
  let hit = world.castPhysicsRay(vec2(-2, 0), vec2(8, 0)).get
  doAssert hit.bodyKey == ball.bodyKey
  doAssert abs(hit.position.x + 0.5) < 0.0001 and abs(hit.fraction - 0.15) < 0.0001
  doAssert world.castPhysicsRay(vec2(4, 3), vec2(4, 0)).get.bodyKey == capsule.bodyKey
  doAssert world.castPhysicsRay(vec2(-4, 3), vec2(-4, 0)).get.bodyKey == wall.bodyKey
  doAssert world.castPhysicsRay(vec2(-2, 3), vec2(8, 3)).isNone

  ball.applyImpulse(vec2(4, 0))
  doAssert abs(ball.physicsVelocity.x - 2) < 0.0001
  ball.applyImpulse(vec2(1, 0), vec2(0, 0.25))
  doAssert ball.physicsAngularVelocity < 0
  ball.setPhysicsVelocity(zero)
  ball.setPhysicsAngularVelocity(0)
  ball.applyAngularImpulse(0.1)
  doAssert ball.physicsAngularVelocity > 0
  ball.setPhysicsAngularVelocity(0)
  var clock = initPhysicsClock()
  let frame = clock.advancePhysics(world, 50_000_000, proc(dt: float32) =
    ball.applyAcceleration(vec2(1, 0))
    ball.applyForce(vec2(2, 0))
    ball.applyForce(vec2(0, 2), vec2(0.25, 0))
    ball.applyTorque(1))
  doAssert frame.steps == 3
  doAssert abs(ball.physicsVelocity.x - 0.1) < 0.0001
  doAssert abs(ball.physicsVelocity.y - 0.05) < 0.0001
  doAssert ball.physicsAngularVelocity > 0

  doAssertRaises(ValueError): wall.applyForce(vec2(1, 0))
  doAssertRaises(ValueError): ball.setPhysicsAngularVelocity(Inf)
  doAssertRaises(ValueError): ball.applyImpulse(vec2(NaN, 1))
  doAssertRaises(ValueError): discard world.castPhysicsRay(zero, zero)
  doAssertRaises(ValueError): discard world.addCircle(zero, -1)
  doAssertRaises(ValueError): discard world.addCapsule(zero, 0, 1)
  doAssertRaises(ValueError):
    discard world.addConvexPolygon(zero, [zero, vec2(1, 0), vec2(2, 0)])
  ball.close()
  doAssertRaises(ValueError): ball.applyTorque(1)

controls()

proc queries() =
  var layers = initPhysicsLayers(3, enableAll = false)
  layers.setCollision(0, 1, true)
  let world = newPhysics2D(layers = layers)
  defer: world.close()
  layers.setCollision(1, 2, true)
  proc point(x, y: float32): Vec2 = vec2(x, y)
  exerciseQueries(world, point, vec2(0.5, 0.5))
  world.close()
  doAssertRaises(ValueError): discard world.overlapPhysics(vec2(0, 0), 1)

queries()

proc compoundQuery() =
  let world = newPhysics2D(layers = initPhysicsLayers(maxPhysicsLayers))
  defer: world.close()
  let center = vec2(0, 0)
  let body = world.addBox(center, vec2(0.5, 0.5),
    options = PhysicsBodyOptions(layer: some(31)))
  var first: b2ShapeId
  doAssert b2Body_GetShapes(body.nativeId, addr first, 1) == 1
  var settings = b2DefaultShapeDef()
  settings.filter = b2Shape_GetFilter(first)
  var circle = b2Circle(center: b2Vec2(x: 1), radius: 0.25)
  doAssert b2Shape_IsValid(b2CreateCircleShape(body.nativeId, addr settings, addr circle))
  let hit = world.overlapPhysics(center, 2, layers = [31], maxHits = 1)
  doAssert hit.bodyKeys == @[body.bodyKey] and not hit.truncated

compoundQuery()

proc joints() =
  let world = newPhysics2D(vec2(0, 0))
  defer: world.close()
  proc point(x, y: float32): Vec2 = vec2(x, y)
  exerciseJoints(world, point, vec2(0.25, 0.25))
  let a = world.addCircle(point(5, 5), 0.25)
  let b = world.addCircle(point(7, 5), 0.25)
  let other = newPhysics2D()
  defer: other.close()
  let foreign = other.addCircle(point(9, 5), 0.25)
  doAssertRaises(ValueError): discard addDistanceJoint(a, foreign, 1)
  doAssertRaises(ValueError): discard addDistanceJoint(a, b, 0.001)
  let joint = addDistanceJoint(a, b, 2)
  doAssert b2DistanceJoint_GetLength(joint.nativeId) == 2
  joint.setPhysicsSpring(PhysicsSpring(frequencyHz: 3, dampingRatio: 0.5))
  doAssert b2DistanceJoint_IsSpringEnabled(joint.nativeId)
  doAssert b2DistanceJoint_GetSpringHertz(joint.nativeId) == 3
  doAssert b2DistanceJoint_GetSpringDampingRatio(joint.nativeId) == 0.5
  a.close()
  doAssert not joint.isAlive
  doAssertRaises(ValueError): joint.setPhysicsSpring(PhysicsSpring())
  let last = addDistanceJoint(b, world.addCircle(point(9, 5), 0.25), 2)
  world.close()
  doAssert not last.isAlive
  last.close()

joints()
