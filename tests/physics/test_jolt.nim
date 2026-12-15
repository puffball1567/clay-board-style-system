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
