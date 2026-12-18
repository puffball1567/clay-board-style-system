## Capture Box2D diagnostics synchronously, outside the simulation step.
import std/math
import box2d
import ./core/color
import ./physics2d, ./physics_debug
export physics2d, physics_debug

type Collector = object
  frame: PhysicsDebugFrame[Vec2]
  limit: int

proc segment(a, b: b2Vec2; color: b2HexColor; ctx: pointer) {.cdecl, raises: [].} =
  let sink = cast[ptr Collector](ctx)
  if sink.frame.lines.len >= sink.limit:
    sink.frame.truncated = true
    return
  let c = ord(color)
  let ink = rgb(float32((c shr 16) and 255) / 255, float32((c shr 8) and 255) / 255,
    float32(c and 255) / 255)
  sink.frame.lines.add PhysicsDebugLine[Vec2](a: vec2(a.x, a.y), b: vec2(b.x, b.y), color: ink)

proc polygon(xf: b2Transform; vertices: ptr b2Vec2; count: cint; radius: cfloat;
    color: b2HexColor; ctx: pointer) {.cdecl, raises: [].} =
  if count < 2: return
  let points = cast[ptr UncheckedArray[b2Vec2]](vertices)
  var last = b2TransformPoint(xf, points[count - 1])
  for i in 0 ..< count:
    let p = b2TransformPoint(xf, points[i])
    segment(last, p, color, ctx)
    last = p

proc outline(vertices: ptr b2Vec2; count: cint; color: b2HexColor;
    ctx: pointer) {.cdecl, raises: [].} =
  polygon(b2Transform(q: b2Rot(c: 1)), vertices, count, 0, color, ctx)

proc capsule(a, b: b2Vec2; radius: cfloat; color: b2HexColor;
    ctx: pointer) {.cdecl, raises: [].} =
  # Walk the two semicircles and join their tangents. Coincident ends form a circle.
  if cast[ptr Collector](ctx).frame.truncated: return
  const halfSteps = 12
  let angle = if a == b: 0'f32 else: arctan2(b.y - a.y, b.x - a.x)
  var first, last: b2Vec2
  for side in 0 .. 1:
    let center = if side == 0: b else: a
    for i in 0 .. halfSteps:
      let theta = angle + PI.float32 * (side.float32 - 0.5'f32 + i.float32 / halfSteps)
      let p = b2Vec2(x: center.x + radius * cos(theta), y: center.y + radius * sin(theta))
      if side == 0 and i == 0: first = p
      elif i != 0 or a != b: segment(last, p, color, ctx)
      last = p
  if a != b: segment(last, first, color, ctx)

proc circle(center: b2Vec2; radius: cfloat; color: b2HexColor;
    ctx: pointer) {.cdecl, raises: [].} =
  capsule(center, center, radius, color, ctx)

proc solidCircle(xf: b2Transform; radius: cfloat; color: b2HexColor;
    ctx: pointer) {.cdecl, raises: [].} =
  circle(xf.p, radius, color, ctx)
  segment(xf.p, b2TransformPoint(xf, b2Vec2(x: radius)), color, ctx)

proc marker(p: b2Vec2; size: cfloat; color: b2HexColor;
    ctx: pointer) {.cdecl, raises: [].} =
  let r = size * 0.01'f32
  segment(b2Vec2(x: p.x - r, y: p.y), b2Vec2(x: p.x + r, y: p.y), color, ctx)
  segment(b2Vec2(x: p.x, y: p.y - r), b2Vec2(x: p.x, y: p.y + r), color, ctx)

proc capturePhysicsDebug*(world: BoxWorld; shapes = true; joints = true;
    bounds = false; contacts = false; maxLines = 4096): PhysicsDebugFrame[Vec2] =
  checkPhysicsDebugLimit(maxLines)
  var sink = Collector(limit: maxLines)
  var draw = b2DefaultDebugDraw()
  draw.context = addr sink
  draw.drawShapes = shapes
  draw.drawJoints = joints
  draw.drawAABBs = bounds
  draw.drawContacts = contacts
  draw.drawContactNormals = contacts
  draw.DrawPolygon = outline
  draw.DrawSolidPolygon = polygon
  draw.DrawCircle = circle
  draw.DrawSolidCircle = solidCircle
  draw.DrawSolidCapsule = capsule
  draw.DrawSegment = segment
  draw.DrawPoint = marker
  b2World_Draw(world.nativeId, addr draw)
  result = move(sink.frame)
