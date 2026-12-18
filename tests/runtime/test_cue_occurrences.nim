import std/[options, unittest]
import clay_board_style_system
import clay_board_style_system/[frontend_runtime, physics]
import clay_board_style_system/runtime/[cue_game, cue_media, sprite_animation]

suite "media and game Cue occurrences":
  test "skipped frames, same-frame markers, bounded catch-up and loop seeks":
    type Section = enum intro, beat, caption, finish
    var entries = [
      MediaMarker[Section](position: 0, value: intro),
      MediaMarker[Section](position: 48000, value: beat),
      MediaMarker[Section](position: 48000, value: caption),
      MediaMarker[Section](position: 96000, value: finish)]
    let track = newMediaMarkers(entries)
    entries[0].value = finish
    let runtime = initCueRuntime()
    defer: discard runtime.dispose()
    var seen: seq[Section]
    let trigger = initCueTrigger(track.occurrences, runtime,
      proc(marker: MediaMarker[Section]): CueGraph =
        cue(cueAction("show", proc() = seen.add marker.value)))
    check track.nextPosition == some(0'i64)
    check track.advanceTo(0) == 1
    check track.advanceTo(0) == 0
    check track.advanceTo(100000, maxMarkers = 1) == 1
    check seen == @[intro, beat]
    check track.nextPosition == some(48000'i64)
    check track.advanceTo(100000) == 2
    check seen == @[intro, beat, caption, finish]
    check track.nextPosition.isNone
    check runtime.nextDeadline.isNone
    expect ValueError: track.advanceTo(0)
    track.seek(48000)
    check track.advanceTo(48000) == 2
    check seen == @[intro, beat, caption, finish, beat, caption]
    check trigger.dispose()
    check track.occurrences.listenerCount == 0
    track.seek(0)
    track.advanceTo(96000)
    check seen.len == 6

  test "invalid tracks and reentrant clock changes fail without losing the next marker":
    expect ValueError: discard newMediaMarkers([MediaMarker[int](position: -1)])
    expect ValueError:
      discard newMediaMarkers([MediaMarker[int](position: 3), MediaMarker[int](position: 2)])
    let track = newMediaMarkers([MediaMarker[int](position: 0), MediaMarker[int](position: 1)])
    expect ValueError: track.advanceTo(0, 0)
    let subscription = track.occurrences.subscribe(proc(value: MediaMarker[int]) =
      track.seek(value.position))
    expect ValueError: track.advanceTo(2)
    discard track.occurrences.unsubscribe(subscription)
    check track.nextPosition == some(1'i64)
    check track.advanceTo(2) == 1

  test "a sustained audio level starts a single Cue until it re-arms":
    expect ValueError: discard newMediaThreshold(1, 1)
    expect ValueError: discard newMediaThreshold(Inf, 1)
    let gate = newMediaThreshold(0.8, 0.4)
    let runtime = initCueRuntime()
    defer: discard runtime.dispose()
    var count = 0
    let trigger = initCueTrigger(gate.occurrences, runtime,
      cue(cueAction("flash", proc() = inc count)))
    defer: discard trigger.dispose()
    for value in [0.1'f32, 0.81, 0.76, 0.88, NaN, 0.5, 1.0]:
      gate.sample(value)
    check count == 1
    check not gate.sample(0.4)
    check gate.sample(0.8)
    check count == 2

  test "physics filtering preserves step order and never publishes missed sprite frames":
    let runtime = initCueRuntime()
    defer: discard runtime.dispose()
    let contacts = initSignal[PhysicsContact]()
    var steps: seq[int]
    let trigger = initCueTrigger(contacts, runtime,
      proc(contact: PhysicsContact): CueGraph =
        cue(cueAction("impact", proc() = steps.add contact.step)))
    defer: discard trigger.dispose()
    var frame = PhysicsFrame(steps: 1)
    frame.addContact(contactStarted, 7, 9)
    frame.addContact(contactStarted, 6, 8)
    frame.steps = 2
    frame.addContact(contactEnded, 7, 9)
    frame.addContact(contactStarted, 8, 7)
    check contacts.emitContacts(frame, {contactStarted}, some(7'u64)) == 2
    check steps == @[1, 2]
    let entries = initSignal[SpriteFrameEvent]()
    var hits = 0
    let flash = initCueTrigger(entries, runtime,
      cue(cueAction("hit", proc() = inc hits)))
    defer: discard flash.dispose()
    check not entries.emitSpriteFrame(none(SpriteFrameEvent))
    let entry = some(SpriteFrameEvent(index: 2, iteration: 3))
    check not entries.emitSpriteFrame(entry, some(1))
    check entries.emitSpriteFrame(entry, some(2))
    check hits == 1

resetOutputFormatters()
