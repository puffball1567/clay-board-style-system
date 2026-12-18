## UI-thread occurrences from an application-owned media clock or meter.
## Time is an integer in one caller-selected unit (samples, frames or ticks).
import std/[math, options]
import ./signal

type
  MediaMarker*[T] = object
    position*: int64
    value*: T
  MediaMarkers*[T] = ref object
    entries: seq[MediaMarker[T]]
    next: int
    last: int64
    delivering: bool
    source: Signal[MediaMarker[T]]
  MediaThreshold* = ref object
    high, low: float32
    armed: bool
    source: Signal[float32]

proc newMediaMarkers*[T](entries: openArray[MediaMarker[T]]): MediaMarkers[T] =
  ## Preserve author order for markers sharing a position.
  var previous = 0'i64
  for marker in entries:
    if marker.position < previous:
      raise newException(ValueError, "Media markers must be non-negative and ordered")
    previous = marker.position
  MediaMarkers[T](entries: @entries, source: initSignal[MediaMarker[T]]())

proc occurrences*[T](track: MediaMarkers[T]): Signal[MediaMarker[T]] =
  track.source

proc nextPosition*[T](track: MediaMarkers[T]): Option[int64] =
  if track.next < track.entries.len: result = some(track.entries[track.next].position)

proc seek*[T](track: MediaMarkers[T]; position: int64) =
  ## Reposition silently. The next advance includes markers exactly at position.
  if track.delivering or position < 0:
    raise newException(ValueError, "Invalid or reentrant media seek")
  var first = 0
  var past = track.entries.len
  while first < past:
    let mid = first + (past - first) div 2
    if track.entries[mid].position < position: first = mid + 1
    else: past = mid
  track.next = first
  track.last = position

proc advanceTo*[T](track: MediaMarkers[T]; position: int64;
                   maxMarkers = 256): int {.discardable.} =
  ## A late tick can cross several markers. Bound each pump and keep the
  ## remainder pending, even when another marker has the same timestamp.
  if track.delivering or position < track.last or maxMarkers <= 0:
    raise newException(ValueError, "Invalid or reentrant media advance")
  track.last = position
  track.delivering = true
  defer: track.delivering = false
  while track.next < track.entries.len and result < maxMarkers:
    let marker = track.entries[track.next]
    if marker.position > position: break
    inc track.next
    inc result
    track.source.emit(marker)

proc newMediaThreshold*(high, low: float32): MediaThreshold =
  ## Emit on reaching high, then require a return to low before re-arming.
  for value in [high, low]:
    if value.classify in {fcNan, fcInf, fcNegInf}:
      raise newException(ValueError, "Media threshold must be finite")
  if low >= high:
    raise newException(ValueError, "Media reset threshold must be below the trigger")
  MediaThreshold(high: high, low: low, armed: true, source: initSignal[float32]())

proc occurrences*(gate: MediaThreshold): Signal[float32] =
  gate.source

proc sample*(gate: MediaThreshold; value: float32): bool {.discardable.} =
  ## Consume a meter reading on the UI thread, outside the audio callback.
  if value.classify in {fcNan, fcInf, fcNegInf}: return false
  if value <= gate.low:
    gate.armed = true
  elif gate.armed and value >= gate.high:
    gate.armed = false
    gate.source.emit(value)
    return true
