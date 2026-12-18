## Optional detached physics wireframes and Canvas projection.
import std/math
import ./physics
import ./core/color
import ./paint/path_geometry
import ./runtime/canvas
export physics

type
  PhysicsDebugLine*[P] = object
    a*, b*: P
    color*: Color
  PhysicsDebugFrame*[P] = object
    lines*: seq[PhysicsDebugLine[P]]
    truncated*: bool
  PhysicsDebugProjector*[P] = proc(a, b: P; start, finish: var Vec2): bool {.closure.}

const maxPhysicsDebugLines* = 65_536

proc checkPhysicsDebugLimit*(limit: int) =
  if limit notin 1 .. maxPhysicsDebugLines:
    raise newException(ValueError, "physics debug line limit must be in 1..65536")

proc finite(p: Vec2): bool =
  p.x.classify notin {fcNan, fcInf, fcNegInf} and
    p.y.classify notin {fcNan, fcInf, fcNegInf}

proc drawPhysicsDebug*[P](canvas: Canvas2D; frame: PhysicsDebugFrame[P];
    project: PhysicsDebugProjector[P]; width = 1.0'f32) =
  ## Project and optionally clip complete segments. Return false to skip one.
  if project == nil or width <= 0 or width.classify in {fcNan, fcInf, fcNegInf}:
    raise newException(ValueError, "expected a projector and a finite positive line width")
  var path = initPath2D()
  var ink: Color
  for line in frame.lines:
    var start, finish: Vec2
    if not project(line.a, line.b, start, finish): continue
    if not start.finite or not finish.finite or start == finish: continue
    # Keep disjoint segments separate and preserve native drawing order.
    if path.segments.len > 0 and (line.color != ink or path.segments.len >= 128):
      canvas.strokePath(path, ink, width)
      path = initPath2D()
    ink = line.color
    path.moveTo(start)
    path.lineTo(finish)
  if path.segments.len > 0: canvas.strokePath(path, ink, width)

proc drawPhysicsDebug*[P: Vec2 | PhysicsPoint3D](canvas: Canvas2D;
    frame: PhysicsDebugFrame[P]; origin: Vec2; pixelsPerUnit: float32;
    width = 1.0'f32) =
  ## Orthographic XY view using the same Y-up convention as canvasTransform.
  if not origin.finite or pixelsPerUnit <= 0 or
      pixelsPerUnit.classify in {fcNan, fcInf, fcNegInf}:
    raise newException(ValueError, "invalid physics debug view")
  proc project(a, b: P; start, finish: var Vec2): bool =
    start = vec2(origin.x + a.x * pixelsPerUnit, origin.y - a.y * pixelsPerUnit)
    finish = vec2(origin.x + b.x * pixelsPerUnit, origin.y - b.y * pixelsPerUnit)
    true
  canvas.drawPhysicsDebug(frame, project, width)
