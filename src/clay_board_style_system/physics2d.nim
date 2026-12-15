## Standard 2D adapter. Only this import pulls in box2d.nim and its C sources.
import std/math
import box2d
import ./physics
export physics

type
  BoxWorldState = object
    id: b2WorldId
  BoxWorld* = ref BoxWorldState
  BoxBody* = object
    owner: BoxWorld
    id: b2BodyId

proc release(world: var BoxWorldState) =
  if world.id.index1 != 0 and b2World_IsValid(world.id):
    b2DestroyWorld(world.id)
  world.id = default(b2WorldId)

proc `=destroy`(world: var BoxWorldState) = world.release()
proc `=copy`(dest: var BoxWorldState; src: BoxWorldState) {.error.}

proc close*(world: BoxWorld) =
  if not world.isNil: world[].release()

proc isOpen*(world: BoxWorld): bool =
  not world.isNil and world.id.index1 != 0 and b2World_IsValid(world.id)

proc isAlive*(body: BoxBody): bool =
  body.owner.isOpen and b2Body_IsValid(body.id)

proc close*(body: BoxBody) =
  if body.isAlive: b2DestroyBody(body.id)

proc nativeId*(world: BoxWorld): b2WorldId =
  if not world.isOpen: raise newException(ValueError, "closed Box2D world")
  world.id

proc nativeId*(body: BoxBody): b2BodyId =
  if not body.isAlive: raise newException(ValueError, "closed Box2D body")
  body.id

proc key(id: b2BodyId): uint64 =
  (uint64(id.index1) shl 32) or (uint64(id.world0) shl 16) or uint64(id.revision)

proc bodyKey*(body: BoxBody): uint64 = key(body.nativeId)

proc native(v: Vec2): b2Vec2 =
  if v.x.classify in {fcNan, fcInf, fcNegInf} or
      v.y.classify in {fcNan, fcInf, fcNegInf}:
    raise newException(ValueError, "non-finite Box2D vector")
  b2Vec2(x: v.x, y: v.y)

proc newPhysics2D*(gravity = vec2(0, -9.81)): BoxWorld =
  var settings = b2DefaultWorldDef()
  settings.gravity = gravity.native
  new(result)
  result.id = b2CreateWorld(addr settings)
  if not result.isOpen: raise newException(ValueError, "could not create Box2D world")

proc addBox*(world: BoxWorld; center, halfSize: Vec2; dynamic = true): BoxBody =
  let id = world.nativeId
  let size = halfSize.native
  if size.x <= 0 or size.y <= 0:
    raise newException(ValueError, "box half sizes must be positive")
  var settings = b2DefaultBodyDef()
  settings.position = center.native
  settings.bodyType = if dynamic: b2_dynamicBody else: b2_staticBody
  var shape = b2DefaultShapeDef()
  shape.enableContactEvents = true
  var polygon = b2MakeBox(size.x, size.y)
  result = BoxBody(owner: world, id: b2CreateBody(id, addr settings))
  if not result.isAlive: raise newException(ValueError, "could not create Box2D body")
  if not b2Shape_IsValid(b2CreatePolygonShape(result.id, addr shape, addr polygon)):
    result.close()
    raise newException(ValueError, "could not create Box2D shape")

proc physicsPose*(body: BoxBody): PhysicsPose2D =
  let transform = b2Body_GetTransform(body.nativeId)
  PhysicsPose2D(position: vec2(transform.p.x, transform.p.y),
    radians: arctan2(transform.q.s, transform.q.c))

proc record(frame: var PhysicsFrame; phase: ContactPhase; a, b: b2ShapeId) =
  # An end event can refer to a shape destroyed since the previous step.
  if b2Shape_IsValid(a) and b2Shape_IsValid(b):
    frame.addContact(phase, key(b2Shape_GetBody(a)), key(b2Shape_GetBody(b)))
  else:
    inc frame.droppedContacts

proc stepPhysics*(world: BoxWorld; seconds: float32; frame: var PhysicsFrame) =
  if seconds.classify in {fcNan, fcInf, fcNegInf} or seconds <= 0:
    raise newException(ValueError, "invalid physics interval")
  let id = world.nativeId
  b2World_Step(id, seconds, 4)
  let events = b2World_GetContactEvents(id)
  let starts = cast[ptr UncheckedArray[b2ContactBeginTouchEvent]](events.beginEvents)
  let ends = cast[ptr UncheckedArray[b2ContactEndTouchEvent]](events.endEvents)
  for i in 0 ..< events.beginCount:
    frame.record(contactStarted, starts[i].shapeIdA, starts[i].shapeIdB)
  for i in 0 ..< events.endCount:
    frame.record(contactEnded, ends[i].shapeIdA, ends[i].shapeIdB)
