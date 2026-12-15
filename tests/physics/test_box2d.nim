import std/math
import clay_board_style_system/physics2d
import box2d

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
