import std/[math, options, unittest]
import clay_board_style_system/core/geometry
import clay_board_style_system/input/touch_gestures

proc feedAt(
    recognizer: var TouchGestureRecognizer; kind: TouchGestureSampleKind;
    finger: uint64; x, y: float32; timestamp = 0'u64; device = 1'u64
): Option[TouchGesture] =
  recognizer.feed(TouchGestureSample(kind: kind, contact: (device, finger),
    position: vec2(x, y), timestamp: timestamp))

suite "continuous touch gestures":
  test "jitter stays below threshold and a pan ends at the released position":
    var gesture = initTouchGestureRecognizer(panThreshold = 5)
    check gesture.feedAt(tgsMove, 1, 10, 10).isNone
    check gesture.feedAt(tgsDown, 1, 10, 10).isNone
    check gesture.feedAt(tgsMove, 1, 13, 14).isNone
    let started = gesture.feedAt(tgsMove, 1, 16, 12, 2).get
    check started.kind == tgPan and started.phase == tgpBegin
    check started.center == vec2(16, 12)
    check started.translation == vec2(6, 2)
    check started.timestamp == 2
    check gesture.feedAt(tgsMove, 1, 20, 15).get.phase == tgpUpdate
    let ended = gesture.feedAt(tgsUp, 1, 21, 16, 3).get
    check ended.phase == tgpEnd and ended.timestamp == 3
    check ended.translation == vec2(11, 6)
    check gesture.feedAt(tgsUp, 1, 21, 16).isNone

  test "the second contact cancels pan and starts scaling and rotating around its midpoint":
    var gesture = initTouchGestureRecognizer()
    discard gesture.feedAt(tgsDown, 1, 0, 0)
    check gesture.feedAt(tgsMove, 1, 8, 0).get.kind == tgPan
    let canceled = gesture.feedAt(tgsDown, 1, 18, 0, device = 2).get
    check canceled.kind == tgPan and canceled.phase == tgpCancel
    let pinch = gesture.feedAt(tgsMove, 1, 8, 20, device = 2).get
    check pinch.kind == tgTransform and pinch.phase == tgpBegin
    check pinch.center == vec2(8, 10)
    check pinch.translation == vec2(-5, 10)
    check pinch.scale == 2
    check abs(pinch.rotation - PI / 2) < 1e-8

    check gesture.feedAt(tgsDown, 3, 40, 40).isNone
    check gesture.feedAt(tgsUp, 3, 40, 40).isNone
    check gesture.feedAt(tgsUp, 1, 8, 20, device = 2).get.phase == tgpEnd
    check gesture.feedAt(tgsMove, 1, 50, 50).isNone
    check gesture.feedAt(tgsUp, 1, 50, 50).isNone
    check gesture.feedAt(tgsDown, 1, 0, 0).isNone
    check gesture.feedAt(tgsMove, 1, 8, 0).get.kind == tgPan

  test "rotation is continuous at the angle boundary and cancel discards both contacts":
    var gesture = initTouchGestureRecognizer()
    discard gesture.feedAt(tgsDown, 1, 0, 0)
    discard gesture.feedAt(tgsDown, 2, -10, 1)
    let moved = gesture.feedAt(tgsMove, 2, -10, -1).get
    check moved.rotation > 0 and moved.rotation < 0.25
    check gesture.cancel(8).get.phase == tgpCancel
    check gesture.cancel(9).isNone
    check gesture.feedAt(tgsMove, 2, -5, 15).isNone
    check gesture.feedAt(tgsUp, 1, 0, 0).isNone

  test "coincident fingers wait for a usable scale origin":
    var gesture = initTouchGestureRecognizer()
    discard gesture.feedAt(tgsDown, 1, 0, 0)
    discard gesture.feedAt(tgsDown, 2, 0, 0)
    check gesture.feedAt(tgsMove, 2, 4, 0).isNone
    check gesture.feedAt(tgsMove, 2, 8, 0).get.scale == 2
    check gesture.feedAt(tgsCancel, 2, NaN.float32, 0).get.phase == tgpCancel
    check gesture.feedAt(tgsMove, 1, 20, 20).isNone

  test "a second nearby tap from the same device emits one double tap":
    var gesture = initTouchGestureRecognizer(doubleTapIntervalNs = 100)
    discard gesture.feedAt(tgsDown, 1, 10, 20, 10)
    let first = gesture.feedAt(tgsUp, 1, 11, 20, 20).get
    check first.kind == tgTap and first.phase == tgpEnd
    check first.center == vec2(11, 20)
    discard gesture.feedAt(tgsDown, 2, 12, 20, 30)
    check gesture.feedAt(tgsUp, 2, 12, 20, 40).get.kind == tgDoubleTap
    discard gesture.feedAt(tgsDown, 3, 12, 20, 50)
    check gesture.feedAt(tgsUp, 3, 12, 20, 55).get.kind == tgTap
    discard gesture.feedAt(tgsDown, 4, 12, 20, 60, device = 2)
    check gesture.feedAt(tgsUp, 4, 12, 20, 65, device = 2).get.kind == tgTap
    discard gesture.feedAt(tgsDown, 5, 40, 20, 70, device = 2)
    check gesture.feedAt(tgsUp, 5, 40, 20, 75, device = 2).get.kind == tgTap
    discard gesture.feedAt(tgsDown, 6, 40, 20, 176, device = 2)
    check gesture.feedAt(tgsUp, 6, 40, 20, 181, device = 2).get.kind == tgTap

  test "a timer fires a long press once before release":
    var gesture = initTouchGestureRecognizer(longPressDelayNs = 50)
    discard gesture.feedAt(tgsDown, 1, 10, 20, 100)
    discard gesture.feedAt(tgsMove, 1, 11, 22, 120)
    check gesture.nextLongPressDeadline == some(150'u64)
    check gesture.advanceTouchTime(149).isNone
    let held = gesture.advanceTouchTime(160).get
    check held.kind == tgLongPress and held.timestamp == 150
    check held.center == vec2(11, 22)
    check gesture.nextLongPressDeadline.isNone
    check gesture.advanceTouchTime(170).isNone
    check gesture.feedAt(tgsMove, 1, 80, 22, 175).isNone
    check gesture.feedAt(tgsUp, 1, 80, 22, 180).isNone
    discard gesture.feedAt(tgsDown, 2, 10, 20, 200)
    let released = gesture.feedAt(tgsUp, 2, 10, 20, 251).get
    check released.kind == tgLongPress and released.timestamp == 250

  test "movement, another finger, and cancellation disarm long press":
    var gesture = initTouchGestureRecognizer(longPressDelayNs = 50)
    discard gesture.feedAt(tgsDown, 1, 10, 20, 100)
    check gesture.feedAt(tgsMove, 1, 17, 20, 110).get.kind == tgPan
    check gesture.nextLongPressDeadline.isNone
    check gesture.advanceTouchTime(150).isNone
    check gesture.feedAt(tgsUp, 1, 10, 20, 155).get.kind == tgPan
    discard gesture.feedAt(tgsDown, 1, 10, 20, 200)
    discard gesture.feedAt(tgsDown, 2, 20, 20, 225)
    check gesture.nextLongPressDeadline.isNone
    check gesture.feedAt(tgsUp, 2, 20, 20, 245).isNone
    check gesture.advanceTouchTime(275).isNone
    check gesture.feedAt(tgsUp, 1, 10, 20, 280).isNone
    discard gesture.feedAt(tgsDown, 3, 10, 20, 300)
    check gesture.feedAt(tgsCancel, 3, 10, 20, 330).isNone
    check gesture.nextLongPressDeadline.isNone
    check gesture.advanceTouchTime(400).isNone

  test "a fast directional swipe follows pan end and a pause only ends the pan":
    for stopped in [false, true]:
      var gesture = initTouchGestureRecognizer()
      discard gesture.feedAt(tgsDown, 1, 80, 40, 100_000_000)
      check gesture.feedAt(tgsMove, 1, 20, 45, 140_000_000).get.phase == tgpBegin
      let ended = gesture.feedEvents(TouchGestureSample(kind: tgsUp,
        contact: (1'u64, 1'u64), position: vec2(20, 45),
        timestamp: if stopped: 240_000_000'u64 else: 150_000_000'u64))
      check ended.gesture.get.kind == tgPan and ended.gesture.get.phase == tgpEnd
      if stopped:
        check ended.swipe.isNone
      else:
        check ended.swipe.get.kind == tgSwipe and ended.swipe.get.direction == tsdLeft
        check ended.swipe.get.translation == vec2(-60, 5)
      check gesture.feedAt(tgsUp, 1, 20, 45).isNone

resetOutputFormatters()
