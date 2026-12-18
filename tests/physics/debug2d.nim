import clay_board_style_system/physics_debug2d
import clay_board_style_system/backends/ppm/raster
import clay_board_style_system/core/[color, geometry, node]
import clay_board_style_system/runtime/canvas

proc exerciseDebug2D*() =
  let world = newPhysics2D()
  defer: world.close()
  let floor = world.addBox(vec2(1, -1), vec2(2, 1), dynamic = false)
  let frame = world.capturePhysicsDebug(maxLines = 4)
  doAssert frame.lines.len == 4 and not frame.truncated
  doAssert world.capturePhysicsDebug(shapes = false).lines.len == 0
  doAssert world.capturePhysicsDebug(shapes = false, bounds = true).lines.len == 4
  doAssertRaises(ValueError): discard world.capturePhysicsDebug(maxLines = 0)
  let limited = world.capturePhysicsDebug(maxLines = 3)
  doAssert limited.truncated and limited.lines.len == 3
  for line in frame.lines:
    doAssert line.a.x in [-1'f32, 3'f32] and line.a.y in [-2'f32, 0'f32]
    doAssert line.a != line.b and line.color.a == 1

  let ball = world.addCircle(vec2(1, 0.5), 0.5)
  doAssert world.capturePhysicsDebug().lines.len == 4 + 25
  var clock = initPhysicsClock()
  discard clock.advancePhysics(world, 16_666_667)
  let contacts = world.capturePhysicsDebug(shapes = false, contacts = true)
  doAssert contacts.lines.len >= 3
  ball.close()
  floor.close()
  discard world.addCapsule(vec2(3, 5), 1, 0.5)
  let capsule = world.capturePhysicsDebug()
  doAssert capsule.lines.len == 26
  var bottom, top: bool
  for line in capsule.lines:
    if abs(line.a.y - 3.5) < 0.0001: bottom = true
    if abs(line.a.y - 6.5) < 0.0001: top = true
  doAssert bottom and top
  world.close()
  doAssertRaises(ValueError): discard world.capturePhysicsDebug()

  # Detached geometry is still usable after native objects have gone away.
  let canvas = newCanvas2D()
  canvas.drawPhysicsDebug(frame, vec2(10, 20), 4, width = 2)
  doAssert canvas.commands.len == 1
  let command = canvas.commands[0]
  doAssert command.kind == cckStrokePath and command.pathWidth == 2
  doAssert command.path.segments.len == 8
  for i, line in frame.lines:
    doAssert command.path.segments[2 * i].endpoint == vec2(10 + line.a.x * 4, 20 - line.a.y * 4)
    doAssert command.path.segments[2 * i + 1].endpoint == vec2(10 + line.b.x * 4, 20 - line.b.y * 4)
  let image = render(canvas.paintCommands(NodeId(0), rect(0, 0, 32, 32)), 32, 32, rgb(0, 0, 0))
  template green(x, y: int): uint8 = image.pixels[3 * (32 * y + x) + 1]
  doAssert green(6, 24) > 0 and green(14, 20) > 0
  doAssert green(14, 24) == 0 and green(14, 16) == 0
  doAssertRaises(ValueError): canvas.drawPhysicsDebug(frame, vec2(0, 0), 0)
  doAssertRaises(ValueError): canvas.drawPhysicsDebug(frame, vec2(0, 0), 1, width = NaN)
  doAssert canvas.commands.len == 1

  # Consecutive segments share paths up to the batch limit. Colour changes
  # preserve order and invalid segments cannot join the next valid pair.
  var many: PhysicsDebugFrame[Vec2]
  for i in 0 .. 64: many.lines.add(frame.lines[i mod 4])
  var changed = frame.lines[0]
  changed.color.a = 0.5
  many.lines.add(changed)
  changed.a.x = NaN
  many.lines.add(changed)
  canvas.clear()
  canvas.drawPhysicsDebug(many, vec2(0, 0), 1)
  doAssert canvas.commands.len == 3
  doAssert canvas.commands[0].path.segments.len == 128
  doAssert canvas.commands[1].path.segments.len == 2
  doAssert canvas.commands[2].path.segments.len == 2
  doAssert canvas.commands[2].pathColor.a == 0.5
