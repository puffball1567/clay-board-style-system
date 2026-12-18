## Click a column to launch its top box. B lifts boxes near the floor.
## D toggles physics diagnostics, Space drops a box, R resets and Escape exits.
import std/[monotimes, options, os, strutils, times]
import clay_board_style_system
import clay_board_style_system/physics_debug2d
import clay_board_style_system/backends/sdl3/renderer

const
  scale = 40'f32
  palette = [rgb(0.22, 0.84, 0.75), rgb(1, 0.61, 0.3),
    rgb(0.62, 0.58, 1), rgb(1, 0.39, 0.53)]
  lanes = [-1.8'f32, 0, 1.8, -0.3, 2.3, -2.5, 0.8]

proc run() =
  var window = initSdl3Renderer("CBSS Drop | Click to launch   B bounce   D debug   Space drop   R reset",
    640, 400, resizable = false)
  defer: window.close()
  let world = newPhysics2D()
  defer: world.close()
  discard world.addBox(vec2(0, -0.5), vec2(8, 0.5), dynamic = false)
  for side in [-1, 1]:
    discard world.addBox(vec2(side.float32 * 8, 5), vec2(0.5, 5), dynamic = false)
  var boxes: seq[tuple[body: BoxBody, previousPose: PhysicsPose2D]]
  proc drop() =
    let x = lanes[boxes.len mod lanes.len]
    for box in boxes:
      let p = box.body.physicsPose.position
      if p.y > 7 and abs(p.x - x) < 1.6: return
    let body = world.addBox(vec2(x, 8.5), vec2(0.6, 0.6))
    boxes.add (body, body.physicsPose)
  proc reset() =
    for box in boxes: box.body.close()
    boxes.setLen(0)
    for i in 0 ..< 3: drop()

  reset()
  let smoke = getEnv("CBSS_PHYSICS_SMOKE") == "1"
  var showDebug = false
  let canvas = newCanvas2D()
  let origin = vec2(320, 360)
  proc launch(pixelX: float32) =
    let x = (pixelX - origin.x) / scale
    let hit = world.castPhysicsRay(vec2(x, 12), vec2(x, -1), layers = [dynamicPhysicsLayer])
    if hit.isNone: return
    for box in boxes:
      if box.body.bodyKey == hit.get.bodyKey:
        box.body.applyImpulse(vec2(0, 6 * box.body.physicsMass), hit.get.position)
        break

  proc bounce() =
    let nearFloor = world.overlapPhysics(vec2(0, 0.5), vec2(8, 0.5),
      layers = [dynamicPhysicsLayer])
    for box in boxes:
      if box.body.bodyKey in nearFloor.bodyKeys:
        box.body.applyImpulse(vec2(0, 5 * box.body.physicsMass))

  proc rememberPoses(seconds: float32) =
    # Capture every executed tick, including the last tick of a catch-up frame.
    for box in boxes.mitems: box.previousPose = box.body.physicsPose

  let rim = rgb(0.19, 0.25, 0.36)
  var clock = initPhysicsClock()
  let start = getMonoTime()
  var previous = start
  var steps, contacts: int
  while true:
    let now = getMonoTime()
    let elapsed =
      if not smoke: (now - previous).inNanoseconds
      elif steps == 0: 25_000_000'i64  # Render halfway through a tick.
      else: 16_666_667'i64
    previous = now
    let frame = clock.advancePhysics(world, elapsed, rememberPoses)
    steps += frame.steps
    contacts += frame.contacts.len
    canvas.clear()
    for x in countup(40, 600, 40):
      for y in countup(40, 320, 40):
        canvas.fillRect(rect(x.float32, y.float32, 2, 2), rim)
    canvas.fillRect(rect(0, 360, 640, 40), rim)
    for x in [0, 620]: canvas.fillRect(rect(x.float32, 0, 20, 360), rim)
    for i, box in boxes:
      let current = box.body.physicsPose
      let displayed = interpolatePose(box.previousPose, current, frame.alpha)
      if smoke and steps == 1:
        doAssert current.position.y < displayed.position.y
        doAssert displayed.position.y < box.previousPose.position.y
      canvas.save()
      canvas.transform(displayed.canvasTransform(origin, scale))
      canvas.fillRect(rect(-23, -23, 46, 46), palette[i mod palette.len])
      canvas.fillRect(rect(-16, -16, 32, 5), rgb(1, 0.96, 0.85))
      canvas.fillRect(rect(-16, 14, 12, 3), rim)
      canvas.restore()
    if showDebug or (smoke and steps == 120):
      let debug = world.capturePhysicsDebug(contacts = true)
      let count = canvas.commands.len
      canvas.drawPhysicsDebug(debug, origin, scale, width = 2)
      if smoke: doAssert canvas.commands.len > count and not debug.truncated
    window.render(canvas.paintCommands(NodeId(1), rect(0, 0, 640, 400)), rgb(0.07, 0.1, 0.17))
    if smoke:
      if steps == 60: drop()
      if steps == 100: launch(origin.x + lanes[2] * scale)
      if steps >= 120:
        doAssert boxes.len == 4 and contacts >= 3
        doAssert boxes[0].body.physicsPose.position.y < 1
        doAssert boxes[2].body.physicsPose.position.y > 1.5
        let airborne = boxes[2].body.physicsVelocity
        bounce()
        doAssert boxes[0].body.physicsVelocity.y > 4
        doAssert boxes[2].body.physicsVelocity == airborne
        return
      continue
    var scheduler = initFrameScheduler()
    frame.requestNextFrame(scheduler, (now - start).inNanoseconds.float64 / 1e9)
    while true:
      let timeout = scheduler.waitTimeoutMs((getMonoTime() - start).inNanoseconds.float64 / 1e9)
      var event: Sdl3Event
      if timeout == 0 or not window.waitEventTimeout(event, timeout): break
      case event.kind
      of sekQuit: return
      of sekExpose, sekResize: break
      of sekPointerDown:
        launch(event.buttonX)
        break
      of sekKeyDown:
        case event.key.toLowerAscii()
        of "escape": return
        of " ": drop()
        of "b":
          if not event.repeat: bounce()
        of "d":
          if not event.repeat: showDebug = not showDebug
        of "r": reset()
        else: continue
        break
      else: discard

when isMainModule: run()
