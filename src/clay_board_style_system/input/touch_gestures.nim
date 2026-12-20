## Gestures for one target. Feed raw window coordinates and timestamps in
## nanoseconds from the same monotonic clock used to advance long presses.
import std/[math, options]
import ../core/geometry

type
  TouchGestureContact* = tuple[deviceId, fingerId: uint64]

  TouchGestureSampleKind* = enum
    tgsDown, tgsMove, tgsUp, tgsCancel

  TouchGestureSample* = object
    kind*: TouchGestureSampleKind
    contact*: TouchGestureContact
    position*: Vec2
    timestamp*: uint64

  TouchGestureKind* = enum
    tgPan, tgTransform, tgTap, tgDoubleTap, tgLongPress, tgSwipe

  TouchSwipeDirection* = enum
    tsdNone, tsdLeft, tsdRight, tsdUp, tsdDown

  TouchGesturePhase* = enum
    tgpBegin, tgpUpdate, tgpEnd, tgpCancel

  TouchGesture* = object
    kind*: TouchGestureKind
    phase*: TouchGesturePhase
    timestamp*: uint64
    center*: Vec2
    translation*: Vec2 ## Total displacement from the gesture origin.
    scale*: float64 ## Total scale relative to the original finger separation.
    rotation*: float64 ## Total rotation in radians, clockwise in window coordinates.
    direction*: TouchSwipeDirection ## Set for tgSwipe.

  TouchGestureEvents* = object
    gesture*, swipe*: Option[TouchGesture]

  TouchGestureRecognizer* = object
    contacts: array[2, TouchGestureSample]
    count: int
    suppressed: bool
    active: Option[TouchGesture]
    lastTap: Option[TouchGestureSample]
    startCenter: Vec2
    startDistance, previousAngle: float64
    panThreshold: float32
    startTime, doubleTapIntervalNs, longPressDelayNs: uint64
    swipeDistance: float32
    swipeDurationNs: uint64

const
  defaultTouchPanThreshold* = 6'f32
  defaultDoubleTapIntervalNs* = 300_000_000'u64
  defaultLongPressDelayNs* = 500_000_000'u64
  defaultSwipeDistance* = 40'f32
  defaultSwipeDurationNs* = 350_000_000'u64
  maxSwipeReleaseDelayNs = 80_000_000'u64
  minimumFingerSeparation = 1.0

proc finite(value: SomeFloat): bool =
  value.classify notin {fcNan, fcInf, fcNegInf}

proc initTouchGestureRecognizer*(
    panThreshold = defaultTouchPanThreshold;
    doubleTapIntervalNs = defaultDoubleTapIntervalNs;
    longPressDelayNs = defaultLongPressDelayNs;
    swipeDistance = defaultSwipeDistance;
    swipeDurationNs = defaultSwipeDurationNs
): TouchGestureRecognizer =
  if not panThreshold.finite or panThreshold < 0:
    raise newException(ValueError, "Pan threshold must be finite and non-negative")
  result.panThreshold = panThreshold
  result.doubleTapIntervalNs = doubleTapIntervalNs
  result.longPressDelayNs = longPressDelayNs
  if not swipeDistance.finite or swipeDistance < 0:
    raise newException(ValueError, "Swipe distance must be finite and non-negative")
  result.swipeDistance = swipeDistance
  result.swipeDurationNs = swipeDurationNs

proc distance(a, b: Vec2): float64 =
  hypot(b.x.float64 - a.x.float64, b.y.float64 - a.y.float64)

proc nextLongPressDeadline*(recognizer: TouchGestureRecognizer): Option[uint64] =
  ## Only the first stationary contact can arm a long press. Zero delay
  ## disables long presses. An unrepresentable deadline stays unarmed.
  let delay = recognizer.longPressDelayNs
  if recognizer.count == 1 and not recognizer.suppressed and
      recognizer.active.isNone and delay != 0 and
      delay <= uint64.high - recognizer.startTime:
    result = some(recognizer.startTime + delay)

proc advanceTouchTime*(
    recognizer: var TouchGestureRecognizer; nowNs: uint64
): Option[TouchGesture] =
  let due = recognizer.nextLongPressDeadline()
  if due.isNone or nowNs < due.get:
    return
  recognizer.suppressed = true
  recognizer.lastTap = none(TouchGestureSample)
  some(TouchGesture(kind: tgLongPress, phase: tgpEnd, timestamp: due.get,
    center: recognizer.contacts[0].position, scale: 1))

proc finishTap(
    recognizer: var TouchGestureRecognizer; sample: TouchGestureSample
): Option[TouchGesture] =
  if recognizer.suppressed or recognizer.count != 1 or
      sample.timestamp < recognizer.startTime or
      recognizer.startCenter.distance(sample.position) > recognizer.panThreshold:
    recognizer.lastTap = none(TouchGestureSample)
    return
  let longPress = recognizer.advanceTouchTime(sample.timestamp)
  if longPress.isSome:
    return longPress
  var kind = tgTap
  if recognizer.lastTap.isSome and recognizer.doubleTapIntervalNs != 0:
    let previous = recognizer.lastTap.get
    if previous.contact.deviceId == sample.contact.deviceId and
        recognizer.startTime >= previous.timestamp and
        sample.timestamp - previous.timestamp <= recognizer.doubleTapIntervalNs and
        previous.position.distance(sample.position) <= recognizer.panThreshold.float64 * 2:
      kind = tgDoubleTap
  recognizer.lastTap = if kind == tgTap: some(sample) else: none(TouchGestureSample)
  some(TouchGesture(kind: kind, phase: tgpEnd, timestamp: sample.timestamp,
    center: sample.position, scale: 1))

proc contactIndex(recognizer: TouchGestureRecognizer; contact: TouchGestureContact): int =
  for i in 0 ..< recognizer.count:
    if recognizer.contacts[i].contact == contact:
      return i
  -1

proc midpoint(a, b: Vec2): Vec2 =
  vec2(a.x * 0.5'f32 + b.x * 0.5'f32, a.y * 0.5'f32 + b.y * 0.5'f32)

proc distanceAndAngle(recognizer: TouchGestureRecognizer): tuple[distance, angle: float64] =
  let a = recognizer.contacts[0].position
  let b = recognizer.contacts[1].position
  let dx = b.x.float64 - a.x.float64
  let dy = b.y.float64 - a.y.float64
  (hypot(dx, dy), arctan2(dy, dx))

proc setTransformOrigin(recognizer: var TouchGestureRecognizer) =
  let pair = recognizer.distanceAndAngle()
  recognizer.startCenter = midpoint(recognizer.contacts[0].position,
    recognizer.contacts[1].position)
  recognizer.startDistance = pair.distance
  recognizer.previousAngle = pair.angle

proc finish(
    recognizer: var TouchGestureRecognizer; phase: TouchGesturePhase;
    timestamp: uint64
): Option[TouchGesture] =
  if recognizer.active.isSome:
    var last = recognizer.active.get
    last.phase = phase
    last.timestamp = timestamp
    recognizer.active = none(TouchGesture)
    result = some(last)

proc cancel*(recognizer: var TouchGestureRecognizer; timestamp: uint64): Option[TouchGesture] =
  ## Cancel on window blur, target removal or loss of gesture ownership.
  result = recognizer.finish(tgpCancel, timestamp)
  recognizer.count = 0
  recognizer.suppressed = false
  recognizer.lastTap = none(TouchGestureSample)

proc update(
    recognizer: var TouchGestureRecognizer; timestamp: uint64;
    allowBegin: bool
): Option[TouchGesture] =
  if recognizer.suppressed:
    return
  let phase = if recognizer.active.isSome: tgpUpdate else: tgpBegin
  if phase == tgpBegin and not allowBegin:
    return
  var event = TouchGesture(phase: phase, timestamp: timestamp, scale: 1)
  if recognizer.count == 1:
    event.kind = tgPan
    event.center = recognizer.contacts[0].position
    event.translation = vec2(event.center.x - recognizer.startCenter.x,
      event.center.y - recognizer.startCenter.y)
    if phase == tgpBegin and
        hypot(event.translation.x.float64, event.translation.y.float64) <= recognizer.panThreshold.float64:
      return
  else:
    event.kind = tgTransform
    let pair = recognizer.distanceAndAngle()
    if recognizer.startDistance < minimumFingerSeparation:
      recognizer.setTransformOrigin()
      return
    event.center = midpoint(recognizer.contacts[0].position, recognizer.contacts[1].position)
    event.translation = vec2(event.center.x - recognizer.startCenter.x,
      event.center.y - recognizer.startCenter.y)
    event.scale = pair.distance / recognizer.startDistance
    if recognizer.active.isSome:
      event.rotation = recognizer.active.get.rotation
    if pair.distance >= minimumFingerSeparation:
      var delta = pair.angle - recognizer.previousAngle
      if delta > PI: delta -= 2 * PI
      if delta < -PI: delta += 2 * PI
      event.rotation += delta
      recognizer.previousAngle = pair.angle
    if phase == tgpBegin and event.scale == 1 and event.rotation == 0 and
        event.translation == vec2(0, 0):
      return
  if not event.translation.x.finite or not event.translation.y.finite:
    return
  recognizer.active = some(event)
  some(event)

proc feedGesture(
    recognizer: var TouchGestureRecognizer; sample: TouchGestureSample
): Option[TouchGesture] =
  ## Track up to two fingers. A surviving finger must lift before another
  ## gesture starts, so releasing a pinch cannot accidentally start a pan.
  let index = recognizer.contactIndex(sample.contact)
  if sample.kind in {tgsDown, tgsMove} and
      (not sample.position.x.finite or not sample.position.y.finite):
    return
  case sample.kind
  of tgsDown:
    if index >= 0 or recognizer.count == recognizer.contacts.len or
        recognizer.suppressed:
      return
    recognizer.contacts[recognizer.count] = sample
    inc recognizer.count
    if recognizer.count == 1:
      recognizer.startCenter = sample.position
      recognizer.startTime = sample.timestamp
    else:
      recognizer.lastTap = none(TouchGestureSample)
      result = recognizer.finish(tgpCancel, sample.timestamp)
      recognizer.setTransformOrigin()
  of tgsMove:
    if index >= 0 and sample.position != recognizer.contacts[index].position:
      recognizer.contacts[index] = sample
      result = recognizer.update(sample.timestamp, allowBegin = true)
      if result.isSome:
        recognizer.lastTap = none(TouchGestureSample)
  of tgsUp, tgsCancel:
    if index < 0:
      return
    let canRelease = sample.kind == tgsUp and sample.position.x.finite and
      sample.position.y.finite
    if canRelease:
      recognizer.contacts[index] = sample
      discard recognizer.update(sample.timestamp, allowBegin = false)
    result = recognizer.finish(
      if canRelease: tgpEnd else: tgpCancel, sample.timestamp)
    if result.isNone and canRelease:
      result = recognizer.finishTap(sample)
    elif not canRelease:
      recognizer.lastTap = none(TouchGestureSample)
    if index == 0 and recognizer.count == 2:
      recognizer.contacts[0] = recognizer.contacts[1]
    dec recognizer.count
    recognizer.suppressed = recognizer.count > 0

proc feedEvents*(
    recognizer: var TouchGestureRecognizer; sample: TouchGestureSample
): TouchGestureEvents =
  ## A successful swipe follows the end of its pan in the same input batch.
  let swipeCandidate = sample.kind == tgsUp and recognizer.count == 1 and
    recognizer.contacts[0].contact == sample.contact and
    sample.timestamp >= recognizer.contacts[0].timestamp and
    sample.timestamp - recognizer.contacts[0].timestamp <= maxSwipeReleaseDelayNs and
    sample.timestamp >= recognizer.startTime and recognizer.swipeDurationNs != 0 and
    sample.timestamp - recognizer.startTime <= recognizer.swipeDurationNs
  result.gesture = recognizer.feedGesture(sample)
  if swipeCandidate and result.gesture.isSome:
    var pan = result.gesture.get
    let x = pan.translation.x
    let y = pan.translation.y
    if pan.kind == tgPan and pan.phase == tgpEnd and
        max(abs(x), abs(y)) >= recognizer.swipeDistance:
      pan.kind = tgSwipe
      pan.direction =
        if abs(x) >= abs(y):
          if x < 0: tsdLeft else: tsdRight
        elif y < 0: tsdUp
        else: tsdDown
      result.swipe = some(pan)

proc feed*(
    recognizer: var TouchGestureRecognizer; sample: TouchGestureSample
): Option[TouchGesture] =
  ## Use feedEvents to receive the additional swipe notification.
  recognizer.feedGesture(sample)
