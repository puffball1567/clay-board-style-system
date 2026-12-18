## Forward completed simulation steps and sampled sprite entries to typed
## Signals. No native physics engine or device is initialized by this module.
import std/options
import ../physics
import ./[signal, sprite_animation]

proc emitContacts*(source: Signal[PhysicsContact]; frame: PhysicsFrame;
                   phases = {contactStarted, contactEnded};
                   body = none(uint64)): int {.discardable.} =
  ## Call once after advancePhysics. Match either participant and preserve
  ## the order and step numbers recorded by the simulation.
  if source.isNil: return
  for contact in frame.contacts:
    if contact.phase notin phases: continue
    if body.isSome and contact.first != body.get and contact.second != body.get:
      continue
    source.emit(contact)
    inc result

proc emitSpriteFrame*(source: Signal[SpriteFrameEvent];
                      entry: Option[SpriteFrameEvent];
                      index = none(int)): bool {.discardable.} =
  ## Pass the return value of advance or pause. Unchanged samples are absent.
  if source.isNil or entry.isNone: return false
  if index.isSome and entry.get.index != index.get: return false
  source.emit(entry.get)
  true
