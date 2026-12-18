## Standard 3D adapter. The returned worlds and bodies are native joltnim objects.
when not defined(cpp):
  {.error: "physics3d requires nim cpp, joltnim and a matching Jolt library".}

import std/[algorithm, math, options]
import jolt
import ./physics
export physics, jolt.close, jolt.isOpen, jolt.isAlive

proc newPhysics3D*(gravity: PhysicsPoint3D = (0'f32, -9.81'f32, 0'f32);
    config = defaultWorldConfig(); layers = default(PhysicsLayers)): jolt.World =
  if layers.len == 0:
    # Preserve collision rules supplied via a native WorldConfig.
    result = newWorld(config)
  else:
    var settings = config
    settings.collisionLayers = @[]
    settings.collisionPairs = @[]
    for a in 0 ..< layers.len:
      settings.collisionLayers.add collisionLayerConfig(if a == staticPhysicsLayer: 0 else: 1)
      for b in a ..< layers.len:
        if layers.canCollide(a, b):
          settings.collisionPairs.add collisionPair(CollisionLayer(a), CollisionLayer(b))
    result = newWorld(settings)
  try:
    result.setGravity(jolt.vec3(gravity.x, gravity.y, gravity.z))
  except CatchableError:
    result.close()
    raise

proc native(point: PhysicsPoint3D): jolt.Vec3 =
  jolt.vec3(point.x, point.y, point.z)

proc point(v: jolt.Vec3): PhysicsPoint3D = (v.x, v.y, v.z)

proc addShape(world: jolt.World; center: PhysicsPoint3D; shape: jolt.Shape;
    volume: float64; dynamic: bool; options: PhysicsBodyOptions): jolt.Body =
  options.validate(dynamic)
  var config = defaultBodyConfig()
  config.friction = options.friction.get(config.friction)
  config.restitution = options.restitution.get(config.restitution)
  config.mass = options.mass
  if options.density > 0:
    config.mass = float32(volume * options.density)
    if config.mass <= 0 or config.mass.classify in {fcNan, fcInf, fcNegInf}:
      raise newException(ValueError, "invalid mass from density")
  let layer = CollisionLayer(options.layer.bodyLayer(dynamic))
  if dynamic: world.addDynamicBody(shape, center.native, layer = layer, config = config)
  else: world.addStaticBody(shape, center.native, layer = layer, config = config)

proc addBox*(world: jolt.World; center, halfSize: PhysicsPoint3D;
    dynamic = true; options = PhysicsBodyOptions()): jolt.Body =
  let volume = 8.0 * halfSize.x.float64 * halfSize.y * halfSize.z
  world.addShape(center, boxShape(halfSize.native, convexRadius = 0),
    volume, dynamic, options)

proc addSphere*(world: jolt.World; center: PhysicsPoint3D; radius: float32;
    dynamic = true; options = PhysicsBodyOptions()): jolt.Body =
  let volume = (4.0 / 3.0) * PI * radius * radius * radius
  world.addShape(center, sphereShape(radius), volume, dynamic, options)

proc addCapsule*(world: jolt.World; center: PhysicsPoint3D; halfHeight, radius: float32;
    dynamic = true; options = PhysicsBodyOptions()): jolt.Body =
  let volume = PI * radius * radius * (2.0 * halfHeight + (4.0 / 3.0) * radius)
  world.addShape(center, capsuleShape(halfHeight, radius), volume, dynamic, options)

proc requireDynamic(body: jolt.Body) =
  if not body.isAlive or body.motionType != MotionType.Dynamic:
    raise newException(ValueError, "operation requires a live dynamic body")

proc physicsMass*(body: jolt.Body): float32 =
  body.requireDynamic()
  body.mass

proc physicsVelocity*(body: jolt.Body): PhysicsPoint3D = body.linearVelocity.point

proc setPhysicsVelocity*(body: jolt.Body; velocity: PhysicsPoint3D) =
  body.requireDynamic()
  body.setLinearVelocity(velocity.native)

proc physicsAngularVelocity*(body: jolt.Body): PhysicsPoint3D = body.angularVelocity.point

proc setPhysicsAngularVelocity*(body: jolt.Body; velocity: PhysicsPoint3D) =
  body.requireDynamic()
  body.setAngularVelocity(velocity.native)

proc applyForce*(body: jolt.Body; force: PhysicsPoint3D) =
  body.requireDynamic()
  body.addForce(force.native)

proc applyForce*(body: jolt.Body; force, point: PhysicsPoint3D) =
  body.requireDynamic()
  body.addForceAtPosition(force.native, point.native)

proc applyAcceleration*(body: jolt.Body; acceleration: PhysicsPoint3D) =
  let mass = body.physicsMass
  body.applyForce((acceleration.x * mass, acceleration.y * mass, acceleration.z * mass))

proc applyImpulse*(body: jolt.Body; impulse: PhysicsPoint3D) =
  body.requireDynamic()
  body.addImpulse(impulse.native)

proc applyImpulse*(body: jolt.Body; impulse, point: PhysicsPoint3D) =
  body.requireDynamic()
  body.addImpulseAtPosition(impulse.native, point.native)

proc applyTorque*(body: jolt.Body; torque: PhysicsPoint3D) =
  body.requireDynamic()
  body.addTorque(torque.native)

proc applyAngularImpulse*(body: jolt.Body; impulse: PhysicsPoint3D) =
  body.requireDynamic()
  body.addAngularImpulse(impulse.native)

proc setPhysicsSpring*(joint: jolt.Constraint; spring: PhysicsSpring) =
  spring.validate()
  if joint.kind != ConstraintKind.Distance:
    raise newException(ValueError, "expected a distance joint")
  joint.setLimitSpring(springSettings(spring.frequencyHz, spring.dampingRatio))

proc addDistanceJoint*(a, b: jolt.Body; anchorA, anchorB: PhysicsPoint3D;
    length: float32; spring = PhysicsSpring()): jolt.Constraint =
  ## Keep the returned constraint alive until the joint is no longer needed.
  checkPhysicsDistanceJoint(anchorA, anchorB, length, spring)
  if a.motionType != MotionType.Dynamic and b.motionType != MotionType.Dynamic:
    raise newException(ValueError, "joint requires at least one dynamic body")
  result = addDistanceConstraint(a, b, anchorA.native, anchorB.native, length, length)
  # Setting the spring also wakes the attached moving bodies.
  result.setPhysicsSpring(spring)

proc addDistanceJoint*(a, b: jolt.Body; length: float32;
    spring = PhysicsSpring()): jolt.Constraint =
  addDistanceJoint(a, b, a.centerOfMassPosition.point, b.centerOfMassPosition.point,
    length, spring)

proc queryLayers(layers: openArray[int]): QueryLayerSet =
  var ids: array[maxPhysicsLayers, CollisionLayer]
  var seen: set[0 .. maxPhysicsLayers - 1]
  var n = 0
  for layer in layers:
    checkPhysicsLayer(layer)
    if layer notin seen:
      seen.incl(layer)
      ids[n] = CollisionLayer(layer)
      inc n
  queryLayerSet(ids.toOpenArray(0, n - 1))

proc overlapResult(hits: openArray[jolt.OverlapHit]; maxHits: int): PhysicsOverlap =
  # Jolt returns one closest hit per body. Ask for one extra to detect overflow.
  result.truncated = hits.len > maxHits
  result.bodyKeys = newSeq[uint64](min(hits.len, maxHits))
  for i in 0 ..< result.bodyKeys.len:
    result.bodyKeys[i] = uint64(uint32(hits[i].bodyId))
  result.bodyKeys.sort()

proc overlapPhysics*(world: jolt.World; center, halfSize: PhysicsPoint3D;
    layers: openArray[int] = []; maxHits = 256): PhysicsOverlap =
  checkPhysicsQueryLimit(maxHits)
  let shape = boxShape(halfSize.native, convexRadius = 0)
  let hits = if layers.len == 0:
    world.overlapShape(shape, center.native, maxHits = maxHits + 1)
  else:
    world.overlapShape(shape, center.native, queryLayers(layers), maxHits = maxHits + 1)
  overlapResult(hits, maxHits)

proc overlapPhysics*(world: jolt.World; center: PhysicsPoint3D; radius: float32;
    layers: openArray[int] = []; maxHits = 256): PhysicsOverlap =
  checkPhysicsQueryLimit(maxHits)
  let hits = if layers.len == 0:
    world.overlapSphere(center.native, radius, maxHits = maxHits + 1)
  else:
    world.overlapSphere(center.native, radius, queryLayers(layers), maxHits = maxHits + 1)
  overlapResult(hits, maxHits)

proc castPhysicsRay*(world: jolt.World; start, finish: PhysicsPoint3D;
    layers: openArray[int] = []):
    Option[PhysicsRayHit[PhysicsPoint3D]] =
  let delta = jolt.vec3(finish.x - start.x, finish.y - start.y, finish.z - start.z)
  let length = sqrt(delta.x * delta.x + delta.y * delta.y + delta.z * delta.z)
  let hit = if layers.len == 0: world.castRay(start.native, delta, length)
            else: world.castRay(start.native, delta, length, queryLayers(layers))
  if hit.isSome:
    let h = hit.get
    result = some(PhysicsRayHit[PhysicsPoint3D](bodyKey: uint64(uint32(h.bodyId)),
      position: h.position.point, fraction: h.fraction))

proc bodyKey*(body: jolt.Body): uint64 = uint64(uint32(body.id))

proc physicsPose*(body: jolt.Body): PhysicsPose3D =
  let state = body.snapshot()
  let p = state.position
  let q = state.rotation
  PhysicsPose3D(position: (p.x, p.y, p.z), rotation: [q.x, q.y, q.z, q.w])

proc stepPhysics*(world: jolt.World; seconds: float32; frame: var PhysicsFrame) =
  let errors = world.step(seconds)
  if errors != {}:
    raise newException(JoltError, "Jolt simulation capacity exceeded: " & $errors)
  # Drain the native queue on the caller's thread after the workers have joined.
  while true:
    let next = world.pollEvent()
    if next.isNone: break
    let event = next.get
    if event.kind in {ContactAdded, ContactRemoved}:
      frame.addContact(if event.kind == ContactAdded: contactStarted else: contactEnded,
        uint64(uint32(event.body1)), uint64(uint32(event.body2.get)))
  frame.droppedContacts += world.droppedEventCount(reset = true)
