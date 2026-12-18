## Exercise the same world-space constraints in both solvers, without gravity.
import clay_board_style_system/physics

proc exerciseJoints*[W, P](world: W; point: proc(x, y: float32): P; halfSize: P) =
  mixin addBox, addDistanceJoint, applyImpulse, close, isAlive, physicsPose,
    physicsVelocity, setPhysicsSpring, stepPhysics
  let fixed = world.addBox(point(1, 2), halfSize, dynamic = false)
  let other = world.addBox(point(1, 8), halfSize, dynamic = false)
  let bob = world.addBox(point(1, 5), halfSize, options = PhysicsBodyOptions(mass: 1))
  var clock = initPhysicsClock()
  template tick() = discard clock.advancePhysics(world, 16_666_667)
  doAssertRaises(ValueError): discard addDistanceJoint(fixed, other, 1)
  doAssertRaises(ValueError): discard addDistanceJoint(bob, bob, point(1, 2), point(1, 3), 1)
  doAssertRaises(ValueError): discard addDistanceJoint(fixed, bob, point(0, 0), point(0, 0), 2)
  doAssertRaises(ValueError): discard addDistanceJoint(fixed, bob, point(NaN, 0), point(1, 2), 2)
  for bad in [0'f32, -1'f32, Inf.float32, NaN.float32]:
    doAssertRaises(ValueError): discard addDistanceJoint(fixed, bob, bad)
  for bad in [PhysicsSpring(frequencyHz: -1), PhysicsSpring(frequencyHz: Inf),
              PhysicsSpring(frequencyHz: 2, dampingRatio: NaN),
              PhysicsSpring(frequencyHz: 2, dampingRatio: -1),
              PhysicsSpring(dampingRatio: 1)]:
    doAssertRaises(ValueError): discard addDistanceJoint(fixed, bob, 2, bad)

  # The attachment points are 2 m apart while the centres are 3 m apart.
  let rod = addDistanceJoint(fixed, bob, point(1, 2.5), point(1, 4.5), 2)
  doAssert rod.isAlive
  bob.applyImpulse(point(0, 4))
  for i in 1 .. 30: tick()
  doAssert abs(bob.physicsPose.position.y - 5) < 0.02
  rod.close()
  rod.close()
  doAssert not rod.isAlive

  let spring = addDistanceJoint(fixed, bob, 2, PhysicsSpring(frequencyHz: 2, dampingRatio: 0.2))
  tick()
  doAssert bob.physicsVelocity.y < 0 and bob.physicsPose.position.y > 4.5
  var overshot = false
  for i in 1 .. 24:
    tick()
    if bob.physicsPose.position.y < 3.95: overshot = true
  doAssert overshot
  doAssertRaises(ValueError): spring.setPhysicsSpring(PhysicsSpring(frequencyHz: NaN))
  spring.setPhysicsSpring(PhysicsSpring(frequencyHz: 2, dampingRatio: 1))
  for i in 1 .. 90: tick()
  doAssert abs(bob.physicsPose.position.y - 4) < 0.01
  doAssert abs(bob.physicsVelocity.y) < 0.01
  spring.setPhysicsSpring(PhysicsSpring())
  bob.applyImpulse(point(0, 5))
  for i in 1 .. 10: tick()
  doAssert abs(bob.physicsPose.position.y - 4) < 0.02
  spring.close()
  bob.applyImpulse(point(0, 5))
  for i in 1 .. 10: tick()
  doAssert bob.physicsPose.position.y > 4.5
  bob.close()
