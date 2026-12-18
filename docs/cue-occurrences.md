# Media markers and game events in Cue

Use the existing Signal trigger to start a Cue graph from a specific
occurrence. Dispatch on the UI thread after reading a clock, receiving a
meter measurement or advancing a simulation.

## Media clock

```nim
import clay_board_style_system
import clay_board_style_system/frontend_runtime
import clay_board_style_system/runtime/cue_media

proc play() =
  let runtime = initCueRuntime()
  defer: discard runtime.dispose()
  let track = newMediaMarkers([
    MediaMarker[string](position: 0, value: "Opening"),
    MediaMarker[string](position: 48000, value: "Verse")])
  let trigger = initCueTrigger(track.occurrences, runtime,
    proc(marker: MediaMarker[string]): CueGraph =
      cue(cueAction("caption", proc() = echo marker.value)))
  defer: discard trigger.dispose()
  track.advanceTo(0)
  track.advanceTo(48000)

play()
```

Use one integer unit for all positions on a track. The example uses audio
sample frames at 48 kHz. A video source could use presentation timestamps
in nanoseconds. Advancing the track emits crossed markers in order, including
the end position. Equal positions preserve declaration order. The marker
clock does not change Cue's monotonic scheduler clock.

Each call delivers up to 256 markers by default. Use `maxMarkers` to change
the limit. If `nextPosition` is still due, pump again on a later pass.
Calling `seek(position)` emits nothing and makes the destination eligible
for the next advance. Use it for loops and backward jumps. Reentrant
advances and seeks raise `ValueError`. A listener failure consumes the
current marker and leaves later ones pending.

For a meter, use `newMediaThreshold(high = 0.8, low = 0.4)` and attach a
trigger to its `occurrences`. On the UI thread, call `sample(level)`.
One reading at or above 0.8 triggers an occurrence. The gate re-arms at
or below 0.4. Non-finite samples are ignored. Keep audio processing and
continuous streams outside Cue.

## Game events

Import `clay_board_style_system/runtime/cue_game` and the corresponding
physics or sprite types. Bind a `Signal[PhysicsContact]` or
`Signal[SpriteFrameEvent]` with `initCueTrigger` or component-owned `cueOn`.

- After each physics advance, call
  `contacts.emitContacts(frame, {contactStarted}, some(playerKey))`.
  Either participant can match. The source preserves contact order and
  step numbers. Inspect `frame.droppedContacts` separately.
- Pass each result of `player.advance(scheduler, nowMs)` to
  `sprites.emitSpriteFrame(entry, some(2))` to trigger only on entry to
  frame 2. An unchanged sample produces no occurrence.

Omit the filters to forward all recorded occurrences. Dispose standalone
triggers before their runtime. A component-owned trigger unsubscribes
automatically on unmount.
