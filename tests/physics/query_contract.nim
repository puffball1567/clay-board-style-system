## The same scene and assertions run against the real 2D and 3D engines.
import std/[algorithm, options]
import clay_board_style_system/physics

proc exerciseQueries*[W, P](world: W; point: proc(x, y: float32): P;
    halfSize: P) =
  mixin addBox, bodyKey, castPhysicsRay, close, overlapPhysics, physicsPose, stepPhysics
  let floor = world.addBox(point(0, -0.5), halfSize, dynamic = false)
  let item = world.addBox(point(0, 1.5), halfSize, dynamic = false,
    options = PhysicsBodyOptions(layer: some(2)))
  let player = world.addBox(point(0, 3), halfSize)
  let center = point(0, 1.5)
  let top = point(0, 5)
  let bottom = point(0, -2)
  let keys = @[floor.bodyKey, item.bodyKey, player.bodyKey].sorted
  doAssert world.overlapPhysics(center, 3).bodyKeys == keys
  doAssert world.overlapPhysics(center, halfSize).bodyKeys == @[item.bodyKey]
  doAssert world.overlapPhysics(center, halfSize, layers = [1, 0]).bodyKeys.len == 0
  doAssert world.overlapPhysics(center, 3, layers = [2, 0, 2]).bodyKeys ==
    @[item.bodyKey, floor.bodyKey].sorted
  doAssert world.overlapPhysics(center, 3, layers = [1]).bodyKeys == @[player.bodyKey]
  doAssert world.overlapPhysics(point(0.9, 2.4), 0.5, layers = [2]).bodyKeys.len == 0
  doAssert world.overlapPhysics(point(0.9, 2.4), halfSize, layers = [2]).bodyKeys ==
    @[item.bodyKey]
  let limited = world.overlapPhysics(center, 3, maxHits = 2)
  doAssert limited.truncated and limited.bodyKeys.len == 2
  doAssert not world.overlapPhysics(center, 3, maxHits = 3).truncated
  doAssert world.castPhysicsRay(top, bottom).get.bodyKey == player.bodyKey
  doAssert world.castPhysicsRay(top, bottom, layers = [0, 2]).get.bodyKey == item.bodyKey
  doAssert world.castPhysicsRay(top, bottom, layers = [0]).get.bodyKey == floor.bodyKey

  doAssertRaises(ValueError): discard world.overlapPhysics(center, 0)
  doAssertRaises(ValueError): discard world.overlapPhysics(center, 1, maxHits = 0)
  doAssertRaises(ValueError): discard world.overlapPhysics(center, halfSize, maxHits = 4097)
  doAssertRaises(ValueError): discard world.overlapPhysics(center, 1, layers = [3])
  doAssertRaises(ValueError): discard world.castPhysicsRay(top, bottom, layers = [-1])
  doAssertRaises(ValueError):
    discard world.addBox(center, halfSize, options = PhysicsBodyOptions(layer: some(3)))

  # The item can be picked but must let the player fall through to the floor.
  var clock = initPhysicsClock()
  var landed = false
  for tick in 1 .. 120:
    let frame = clock.advancePhysics(world, 16_666_667)
    doAssert frame.droppedContacts == 0
    for event in frame.contacts:
      doAssert event.first != item.bodyKey and event.second != item.bodyKey
      if event.phase == contactStarted:
        doAssert @[event.first, event.second].sorted == @[floor.bodyKey, player.bodyKey].sorted
        landed = true
  doAssert landed and abs(player.physicsPose.position.y - 0.5) < 0.04
  item.close()
  doAssert world.overlapPhysics(center, 3, layers = [2]).bodyKeys.len == 0
  doAssert world.castPhysicsRay(top, bottom, layers = [2]).isNone
