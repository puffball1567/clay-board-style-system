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

resetOutputFormatters()
