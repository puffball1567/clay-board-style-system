## Standard 3D adapter. The returned worlds and bodies are native joltnim objects.
when not defined(cpp):
  {.error: "physics3d requires nim cpp, joltnim and a matching Jolt library".}

import std/options
import jolt
import ./physics
export physics, jolt.close, jolt.isOpen, jolt.isAlive

proc newPhysics3D*(gravity: PhysicsPoint3D = (0'f32, -9.81'f32, 0'f32);
    config = defaultWorldConfig()): jolt.World =
  result = newWorld(config)
  try:
    result.setGravity(jolt.vec3(gravity.x, gravity.y, gravity.z))
  except CatchableError:
    result.close()
    raise

proc addBox*(world: jolt.World; center, halfSize: PhysicsPoint3D;
    dynamic = true): jolt.Body =
  let position = jolt.vec3(center.x, center.y, center.z)
  let shape = boxShape(jolt.vec3(halfSize.x, halfSize.y, halfSize.z), convexRadius = 0)
  if dynamic: world.addDynamicBody(shape, position)
  else: world.addStaticBody(shape, position)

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
