import jolt
import clay_board_style_system/physics_debug3d
when defined(joltDebugRenderer):
  import clay_board_style_system/runtime/canvas

proc exerciseDebug3D*() =
  var config = defaultWorldConfig()
  config.numThreads = 1
  let world = newPhysics3D(config = config)
  defer: world.close()
  let box = world.addBox((1'f32, 2'f32, 3'f32), (1'f32, 1'f32, 1'f32))
  doAssertRaises(ValueError): discard world.capturePhysicsDebug(maxLines = maxPhysicsDebugLines + 1)
  when defined(joltDebugRenderer):
    let frame = world.capturePhysicsDebug()
    doAssert frame.lines.len >= 12 and not frame.truncated
    doAssert world.capturePhysicsDebug(shapes = false).lines.len == 0
    doAssert world.capturePhysicsDebug(shapes = false, bounds = true).lines.len > 0
    let limited = world.capturePhysicsDebug(maxLines = 2)
    doAssert limited.lines.len == 2 and limited.truncated
    box.close()
    world.close()
    doAssertRaises(JoltError): discard world.capturePhysicsDebug()

    let canvas = newCanvas2D()
    canvas.drawPhysicsDebug(frame, vec2(100, 100), 12)
    doAssert canvas.commands.len > 0
    canvas.clear()
    var calls = 0
    proc project(a, b: PhysicsPoint3D; start, finish: var Vec2): bool =
      inc calls
      if calls > 1: return false
      start = vec2(a.x + a.z, a.y)
      finish = vec2(b.x + b.z, b.y)
      true
    canvas.drawPhysicsDebug(frame, project)
    doAssert calls == frame.lines.len
    doAssert canvas.commands.len == 1
    let first = frame.lines[0]
    doAssert canvas.commands[0].path.segments[0].endpoint == vec2(first.a.x + first.a.z, first.a.y)
    doAssert canvas.commands[0].pathColor == first.color
  else:
    doAssertRaises(JoltError): discard world.capturePhysicsDebug()
    doAssert box.isAlive
