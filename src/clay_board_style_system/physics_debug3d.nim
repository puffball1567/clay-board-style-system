## Optional Jolt wireframe capture. Requires a matching debug renderer build.
import jolt
import ./core/color
import ./physics3d, ./physics_debug
export physics3d, physics_debug

proc capturePhysicsDebug*(world: jolt.World; shapes = true; joints = true;
    bounds = false; velocities = false; maxLines = 4096;
    camera: PhysicsPoint3D = (0'f32, 0'f32, 0'f32)): PhysicsDebugFrame[PhysicsPoint3D] =
  checkPhysicsDebugLimit(maxLines)
  var options = defaultDebugDrawOptions()
  options.cameraPosition = jolt.vec3(camera.x, camera.y, camera.z)
  options.drawBodies = shapes or bounds or velocities
  options.bodySettings.drawShape = shapes
  options.bodySettings.drawShapeWireframe = true
  options.bodySettings.drawBoundingBox = bounds
  options.bodySettings.drawVelocity = velocities
  options.drawConstraints = joints
  options.limits = DebugDrawLimits(maxLines: maxLines.uint)
  let captured = world.captureDebugDraw(options)
  result.truncated = captured.droppedLines > 0
  result.lines = newSeq[PhysicsDebugLine[PhysicsPoint3D]](captured.lines.len)
  for i, line in captured.lines:
    let a = line.fromPosition
    let b = line.toPosition
    let c = line.color
    result.lines[i] = PhysicsDebugLine[PhysicsPoint3D](a: (a.x, a.y, a.z), b: (b.x, b.y, b.z),
      color: rgba(c.r.float32 / 255, c.g.float32 / 255, c.b.float32 / 255, c.a.float32 / 255))
