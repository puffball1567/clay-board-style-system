## Standard 2D adapter. Only this import pulls in box2d.nim and its C sources.
import std/[algorithm, math, options, sets]
import box2d
import ./physics
export physics

type
  BoxWorldState = object
    id: b2WorldId
    layers: PhysicsLayers
  BoxWorld* = ref BoxWorldState
  BoxBody* = object
    owner: BoxWorld
    id: b2BodyId
  BoxDistanceJoint* = object
    owner: BoxWorld
    id: b2JointId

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

proc newPhysics2D*(gravity = vec2(0, -9.81); layers = initPhysicsLayers()): BoxWorld =
  if layers.len == 0: raise newException(ValueError, "uninitialized physics layers")
  var settings = b2DefaultWorldDef()
  settings.gravity = gravity.native
  new(result)
  result.layers = layers
  result.id = b2CreateWorld(addr settings)
  if not result.isOpen: raise newException(ValueError, "could not create Box2D world")

proc requirePositive(value: float32) =
  if value <= 0 or value.classify in {fcNan, fcInf, fcNegInf}:
    raise newException(ValueError, "expected a finite positive value")

# Box2D matches category and mask in both directions. Reserve a query bit
# so a layer with every contact disabled can still be picked.
const queryBit = 1'u64 shl 63

proc addShape[T](world: BoxWorld; center: Vec2; geometry: T; dynamic: bool;
    options: PhysicsBodyOptions): BoxBody =
  let id = world.nativeId
  options.validate(dynamic)
  var settings = b2DefaultBodyDef()
  settings.position = center.native
  settings.bodyType = if dynamic: b2_dynamicBody else: b2_staticBody
  var shape = b2DefaultShapeDef()
  shape.enableContactEvents = true
  let layer = options.layer.bodyLayer(dynamic)
  shape.filter.maskBits = queryBit or uint64(world.layers.collisionMask(layer))
  shape.filter.categoryBits = 1'u64 shl layer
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

proc isAlive*(joint: BoxDistanceJoint): bool =
  joint.owner.isOpen and b2Joint_IsValid(joint.id)

proc close*(joint: BoxDistanceJoint) =
  if joint.isAlive: b2DestroyJoint(joint.id)

proc nativeId*(joint: BoxDistanceJoint): b2JointId =
  if not joint.isAlive: raise newException(ValueError, "closed Box2D joint")
  joint.id

proc addDistanceJoint*(a, b: BoxBody; anchorA, anchorB: Vec2; length: float32;
    spring = PhysicsSpring()): BoxDistanceJoint =
  ## Capture world-space anchors in the bodies' local frames.
  checkPhysicsDistanceJoint(anchorA, anchorB, length, spring)
  if length < 0.005'f32 * b2GetLengthUnitsPerMeter():
    raise newException(ValueError, "joint length below Box2D's linear slop")
  var settings = b2DefaultDistanceJointDef()
  settings.bodyIdA = a.nativeId
  settings.bodyIdB = b.nativeId
  if a.owner != b.owner or a.id == b.id:
    raise newException(ValueError, "joint requires distinct bodies in the same world")
  if b2Body_GetType(a.id) != b2_dynamicBody and b2Body_GetType(b.id) != b2_dynamicBody:
    raise newException(ValueError, "joint requires at least one dynamic body")
  settings.localAnchorA = b2Body_GetLocalPoint(a.id, anchorA.native)
  settings.localAnchorB = b2Body_GetLocalPoint(b.id, anchorB.native)
  settings.length = length
  settings.enableSpring = spring.frequencyHz > 0
  settings.hertz = spring.frequencyHz
  settings.dampingRatio = spring.dampingRatio
  settings.collideConnected = true
  result = BoxDistanceJoint(owner: a.owner, id: b2CreateDistanceJoint(a.owner.id, addr settings))
  b2Joint_WakeBodies(result.nativeId)

proc addDistanceJoint*(a, b: BoxBody; length: float32;
    spring = PhysicsSpring()): BoxDistanceJoint =
  let p = b2Body_GetWorldCenterOfMass(a.nativeId)
  let q = b2Body_GetWorldCenterOfMass(b.nativeId)
  addDistanceJoint(a, b, vec2(p.x, p.y), vec2(q.x, q.y), length, spring)

proc setPhysicsSpring*(joint: BoxDistanceJoint; spring: PhysicsSpring) =
  spring.validate()
  let id = joint.nativeId
  b2DistanceJoint_SetSpringHertz(id, spring.frequencyHz)
  b2DistanceJoint_SetSpringDampingRatio(id, spring.dampingRatio)
  b2DistanceJoint_EnableSpring(id, spring.frequencyHz > 0)
  b2Joint_WakeBodies(id)

proc queryFilter(world: BoxWorld; layers: openArray[int]): b2QueryFilter =
  result.categoryBits = high(uint64)
  if layers.len == 0:
    result.maskBits = high(uint64)
  else:
    for layer in layers:
      checkPhysicsLayer(layer, world.layers.len)
      result.maskBits = result.maskBits or (1'u64 shl layer)

type BoxMatches = object
  seen: HashSet[uint64]
  limit: int
  truncated: bool

proc collectMatch(shape: b2ShapeId; context: pointer): bool {.cdecl, raises: [].} =
  let matches = cast[ptr BoxMatches](context)
  if matches.truncated: return false
  let body = key(b2Shape_GetBody(shape))
  if body in matches.seen: return true
  if matches.seen.len == matches.limit:
    matches.truncated = true
    return false
  matches.seen.incl(body)
  true

proc overlap[T](world: BoxWorld; center: Vec2; shape: T; layers: openArray[int];
    maxHits: int): PhysicsOverlap =
  let id = world.nativeId
  checkPhysicsQueryLimit(maxHits)
  let filter = world.queryFilter(layers)
  let transform = b2Transform(p: center.native, q: b2Rot(c: 1))
  var geometry = shape
  var matches = BoxMatches(seen: initHashSet[uint64](maxHits), limit: maxHits)
  when T is b2Circle:
    discard b2World_OverlapCircle(id, addr geometry, transform, filter, collectMatch, addr matches)
  else:
    discard b2World_OverlapPolygon(id, addr geometry, transform, filter, collectMatch, addr matches)
  result.truncated = matches.truncated
  result.bodyKeys = newSeqOfCap[uint64](matches.seen.len)
  for body in matches.seen: result.bodyKeys.add(body)
  result.bodyKeys.sort()

proc overlapPhysics*(world: BoxWorld; center, halfSize: Vec2;
    layers: openArray[int] = []; maxHits = 256): PhysicsOverlap =
  requirePositive(halfSize.x)
  requirePositive(halfSize.y)
  world.overlap(center, b2MakeBox(halfSize.x, halfSize.y), layers, maxHits)

proc overlapPhysics*(world: BoxWorld; center: Vec2; radius: float32;
    layers: openArray[int] = []; maxHits = 256): PhysicsOverlap =
  requirePositive(radius)
  world.overlap(center, b2Circle(radius: radius), layers, maxHits)

proc castPhysicsRay*(world: BoxWorld; start, finish: Vec2;
    layers: openArray[int] = []): Option[PhysicsRayHit[Vec2]] =
  let id = world.nativeId
  let delta = vec2(finish.x - start.x, finish.y - start.y).native
  if delta.x == 0 and delta.y == 0:
    raise newException(ValueError, "ray must have non-zero length")
  let hit = b2World_CastRayClosest(id, start.native, delta, world.queryFilter(layers))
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
