## Standard 2D adapter. Only this import pulls in box2d.nim and its C sources.
import std/[math, options]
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

proc requirePositive(value: float32) =
  if value <= 0 or value.classify in {fcNan, fcInf, fcNegInf}:
    raise newException(ValueError, "expected a finite positive value")

proc addShape[T](world: BoxWorld; center: Vec2; geometry: T; dynamic: bool;
    options: PhysicsBodyOptions): BoxBody =
  let id = world.nativeId
  options.validate(dynamic)
  var settings = b2DefaultBodyDef()
  settings.position = center.native
  settings.bodyType = if dynamic: b2_dynamicBody else: b2_staticBody
  var shape = b2DefaultShapeDef()
  shape.enableContactEvents = true
  shape.friction = options.friction.get(shape.friction)
  shape.restitution = options.restitution.get(shape.restitution)
  var data = geometry
  when T is b2Polygon:
    template computeMass(): untyped = b2ComputePolygonMass(addr data, 1)
    template attach(): untyped = b2CreatePolygonShape(result.id, addr shape, addr data)
  elif T is b2Circle:
    template computeMass(): untyped = b2ComputeCircleMass(addr data, 1)
    template attach(): untyped = b2CreateCircleShape(result.id, addr shape, addr data)
  elif T is b2Capsule:
    template computeMass(): untyped = b2ComputeCapsuleMass(addr data, 1)
    template attach(): untyped = b2CreateCapsuleShape(result.id, addr shape, addr data)
  if options.mass > 0:
    let area = computeMass().mass
    requirePositive(area)
    shape.density = options.mass / area
    requirePositive(shape.density)
  elif options.density > 0:
    shape.density = options.density
  result = BoxBody(owner: world, id: b2CreateBody(id, addr settings))
  if not result.isAlive: raise newException(ValueError, "could not create Box2D body")
  if not b2Shape_IsValid(attach()):
    result.close()
    raise newException(ValueError, "could not create Box2D shape")

proc addBox*(world: BoxWorld; center, halfSize: Vec2; dynamic = true;
    options = PhysicsBodyOptions()): BoxBody =
  requirePositive(halfSize.x)
  requirePositive(halfSize.y)
  world.addShape(center, b2MakeBox(halfSize.x, halfSize.y), dynamic, options)

proc addCircle*(world: BoxWorld; center: Vec2; radius: float32; dynamic = true;
    options = PhysicsBodyOptions()): BoxBody =
  requirePositive(radius)
  world.addShape(center, b2Circle(radius: radius), dynamic, options)

proc addCapsule*(world: BoxWorld; center: Vec2; halfHeight, radius: float32;
    dynamic = true; options = PhysicsBodyOptions()): BoxBody =
  requirePositive(halfHeight)
  requirePositive(radius)
  let capsule = b2Capsule(center1: b2Vec2(y: -halfHeight),
    center2: b2Vec2(y: halfHeight), radius: radius)
  world.addShape(center, capsule, dynamic, options)

proc addConvexPolygon*(world: BoxWorld; center: Vec2; vertices: openArray[Vec2];
    dynamic = true; options = PhysicsBodyOptions()): BoxBody =
  ## Reject concave or redundant vertices rather than silently changing the outline.
  var points: array[8, b2Vec2]
  if vertices.len notin 3 .. points.len:
    raise newException(ValueError, "a convex polygon needs 3 to 8 local vertices")
  for i, v in vertices: points[i] = v.native
  var hull = b2ComputeHull(addr points[0], vertices.len.int32)
  if hull.count != vertices.len or not b2ValidateHull(addr hull):
    raise newException(ValueError, "vertices must form a non-degenerate convex hull")
  world.addShape(center, b2MakePolygon(addr hull, 0), dynamic, options)

proc dynamicId(body: BoxBody): b2BodyId =
  result = body.nativeId
  if b2Body_GetType(result) != b2_dynamicBody:
    raise newException(ValueError, "operation requires a dynamic body")

proc physicsMass*(body: BoxBody): float32 = b2Body_GetMass(body.dynamicId)

proc physicsVelocity*(body: BoxBody): Vec2 =
  let v = b2Body_GetLinearVelocity(body.nativeId)
  vec2(v.x, v.y)

proc setPhysicsVelocity*(body: BoxBody; velocity: Vec2) =
  b2Body_SetLinearVelocity(body.dynamicId, velocity.native)

proc physicsAngularVelocity*(body: BoxBody): float32 =
  b2Body_GetAngularVelocity(body.nativeId)

proc checked(value: float32): float32 =
  if value.classify in {fcNan, fcInf, fcNegInf}:
    raise newException(ValueError, "expected a finite angular value")
  value

proc setPhysicsAngularVelocity*(body: BoxBody; velocity: float32) =
  b2Body_SetAngularVelocity(body.dynamicId, velocity.checked)

proc applyForce*(body: BoxBody; force: Vec2) =
  b2Body_ApplyForceToCenter(body.dynamicId, force.native, true)

proc applyForce*(body: BoxBody; force, point: Vec2) =
  b2Body_ApplyForce(body.dynamicId, force.native, point.native, true)

proc applyAcceleration*(body: BoxBody; acceleration: Vec2) =
  let mass = body.physicsMass
  body.applyForce(vec2(acceleration.x * mass, acceleration.y * mass))

proc applyImpulse*(body: BoxBody; impulse: Vec2) =
  b2Body_ApplyLinearImpulseToCenter(body.dynamicId, impulse.native, true)

proc applyImpulse*(body: BoxBody; impulse, point: Vec2) =
  b2Body_ApplyLinearImpulse(body.dynamicId, impulse.native, point.native, true)

proc applyTorque*(body: BoxBody; torque: float32) =
  b2Body_ApplyTorque(body.dynamicId, torque.checked, true)

proc applyAngularImpulse*(body: BoxBody; impulse: float32) =
  b2Body_ApplyAngularImpulse(body.dynamicId, impulse.checked, true)

proc castPhysicsRay*(world: BoxWorld; start, finish: Vec2): Option[PhysicsRayHit[Vec2]] =
  let delta = vec2(finish.x - start.x, finish.y - start.y).native
  if delta.x == 0 and delta.y == 0:
    raise newException(ValueError, "ray must have non-zero length")
  let hit = b2World_CastRayClosest(world.nativeId, start.native, delta, b2DefaultQueryFilter())
  if hit.hit:
    result = some(PhysicsRayHit[Vec2](bodyKey: key(b2Shape_GetBody(hit.shapeId)),
      position: vec2(hit.point.x, hit.point.y), fraction: hit.fraction))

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
