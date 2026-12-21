import std/[options, os, unittest]

import clay_board_style_system
import clay_board_style_system/backends/sdl3/[form_window, renderer, touch_pan_queue]
import clay_board_style_system/vendor/sdl3
import ../../examples/[first_form, touch_canvas]

# This file runs in its own test process. Exercise the real SDL queue and
# software renderer without opening a desktop window or contacting an IME.
putEnv("SDL_VIDEODRIVER", "dummy")
putEnv("SDL_RENDER_DRIVER", "software")

proc push(event: var SDL_Event) =
  doAssert SDL3.pushEvent(addr event)

proc key(code: uint32; time: uint64; shift = false) =
  var event: SDL_Event
  event.key = SDL_KeyboardEvent(`type`: SDL_EVENT_KEY_DOWN, timestamp: time,
    key: code, down: true, `mod`: (if shift: 1'u16 else: 0'u16))
  push(event)

proc commit(text: cstring; time: uint64) =
  var event: SDL_Event
  event.text = SDL_TextInputEvent(`type`: SDL_EVENT_TEXT_INPUT,
    timestamp: time, text: text)
  push(event)

proc preedit(text: cstring; time: uint64) =
  var event: SDL_Event
  event.edit = SDL_TextEditingEvent(`type`: SDL_EVENT_TEXT_EDITING,
    timestamp: time, text: text)
  push(event)

proc finish() =
  var event: SDL_Event
  event.`type` = uint32(SDL_EVENT_QUIT)
  push(event)

proc quitOnTimeout(data: pointer; id: SDL_TimerID; delay: uint32): uint32 {.cdecl.} =
  var event: SDL_Event
  event.`type` = uint32(SDL_EVENT_QUIT)
  discard SDL3.pushEvent(addr event)
  0

proc hasText(ui: UiRoot; text: string): bool =
  for node in ui.tree.nodes:
    if node.text == text:
      return true

suite "SDL3 form window":
  test "validation returns focus, Japanese composition commits once and updates the badge":
    let ui = buildBadgeForm()
    var before: Sdl3CapturedFrame
    var reported = false
    var composing = false
    proc observe(event: Sdl3Event) =
      if event.kind == sekKeyDown and event.key == "Enter":
        reported = reported or ui.hasText("Enter your name.")
      if event.kind == sekCompositionUpdate:
        composing = true
        check not ui.hasText("Badge updated for あおい")
    proc exercise(layout: LayoutResult; frame: Sdl3CapturedFrame): bool =
      before = frame
      key(9, 10)
      key(13, 20)
      preedit("あおい", 30)
      commit("葵", 40)
      key(9, 50)
      key(13, 60)
      finish()
      false
    ui.runFormWindow("Badge", 424, 398, afterEvent = observe, captureFirstFrame = exercise)
    check reported
    check composing
    check ui.hasText("Badge updated for 葵")
    proc verify(layout: LayoutResult; frame: Sdl3CapturedFrame): bool =
      require frame.width == 424 and frame.height == 398
      # Compare only the name inside the Canvas, away from controls and messages.
      var changed = 0
      for y in 86 ..< 150:
        for x in 50 ..< 360:
          let offset = (y * frame.width + x) * 3
          if before.pixels[offset] != frame.pixels[offset]:
            inc changed
      check changed > 0
      true
    ui.runFormWindow("Badge", 424, 398, captureFirstFrame = verify)

  test "focus changes drop stale commits and preserve newer queued text":
    let ui = initUiRoot()
    let page = ui.box(uiStyle([width(300), height(150), flexDirection(fdColumn)]))
    ui.pushParent(page)
    let first = ui.textInput(TextInputParams(), style = uiStyle([width(260), height(40)]))
    let second = ui.textInput(TextInputParams(), style = uiStyle([width(260), height(40)]))
    ui.popParent()
    ui.configureClipboardTextProvider(proc(): string = "restored")
    ui.requestFocus(some(first.container.id))
    proc exercise(layout: LayoutResult; frame: Sdl3CapturedFrame): bool =
      preedit("か", 10)
      key(9, 20)
      commit("OLD", 19)
      key(97, 21)
      commit("a", 22)
      key(9, 30, shift = true)
      commit("戻る", 31)
      finish()
      false
    ui.runFormWindow("Focus", 300, 150, captureFirstFrame = exercise)
    check first.value == "戻る"
    check second.value == "a"
    check not first.state.composingActive
    check not first.state.focused
    check ui.clipboardText() == "restored"

  test "window blur cancels preedit and pointer submission uses the restored focus":
    let ui = buildBadgeForm()
    proc exercise(layout: LayoutResult; frame: Sdl3CapturedFrame): bool =
      var button, field: Rect
      for box in layout.boxes:
        let node = ui.tree.nodes[box.node.nodeIndex]
        if node.hasGroup("button"):
          button = box.rect
        if node.hasGroup("text-input"):
          field = box.rect
      check field.w == 360 and field.x == button.x and field.w == button.w
      preedit("仮", 10)
      var event: SDL_Event
      event.window = SDL_WindowEvent(`type`: SDL_EVENT_WINDOW_FOCUS_LOST, timestamp: 20)
      push(event)
      commit("ignored", 21)
      event.window = SDL_WindowEvent(`type`: SDL_EVENT_WINDOW_FOCUS_GAINED, timestamp: 22)
      push(event)
      commit("Aoi", 30)
      for kind in [SDL_EVENT_MOUSE_BUTTON_DOWN, SDL_EVENT_MOUSE_BUTTON_UP]:
        event.button = SDL_MouseButtonEvent(`type`: kind, button: 1,
          down: kind == SDL_EVENT_MOUSE_BUTTON_DOWN,
          x: button.x + button.w / 2, y: button.y + button.h / 2)
        push(event)
      finish()
      false
    ui.runFormWindow("Pointer", 424, 398, captureFirstFrame = exercise)
    check ui.hasText("Badge updated for Aoi")

  test "opt-in gamepad traverses and activates controls through the SDL queue":
    let ui = initUiRoot()
    let start = ui.button("Start")
    var clicks = 0
    start.onClick = proc(event: DispatchResult): EventOutcome =
      inc clicks
      stoppedEvent()
    proc exercise(layout: LayoutResult; frame: Sdl3CapturedFrame): bool =
      var desc = SDL_VirtualJoystickDesc(version: sizeof(SDL_VirtualJoystickDesc).uint32,
        `type`: SDL_JOYSTICK_TYPE_GAMEPAD.ord.uint16, name: "CBSS form pad",
        naxes: 6, nbuttons: 15)
      let id = SDL3.attachVirtualJoystick(addr desc)
      doAssert id != 0
      for button in [gbDpadDown, gbSouth]:
        var event: SDL_Event
        event.gbutton = SDL_GamepadButtonEvent(`type`: SDL_EVENT_GAMEPAD_BUTTON_DOWN,
          which: id, button: button.ord.uint8, down: true)
        push(event)
      finish()
      false
    ui.runFormWindow("Gamepad", 128, 64, captureFirstFrame = exercise, gamepads = true)
    check clicks == 1

  test "SDL finger events activate a form control and blur cancels Canvas contacts":
    let ui = initUiRoot()
    let page = ui.box(uiStyle([width(160), height(140), flexDirection(fdColumn)]))
    ui.pushParent(page)
    let start = ui.button("Start")
    let surface = ui.canvas(newCanvas2D(), uiStyle([width(64), height(48)]))
    ui.popParent()
    var clicks = 0
    var samples: seq[(InputEventKind, uint64, bool)]
    start.onClick = proc(event: DispatchResult): EventOutcome =
      inc clicks
      stoppedEvent()
    surface.canvas.onInput = proc(canvas: Canvas2D; input: RenderSurfaceInput): bool =
      if input.event.kind in {iekTouchStart, iekTouchMove, iekTouchEnd, iekTouchCancel}:
        samples.add (input.event.kind, input.event.pointer.get.deviceId, input.captured)
        check input.event.touchDeviceId == 123
        return true
      false

    proc finger(kind: SDL_EventType; id: uint64; x, y: float32) =
      var event: SDL_Event
      event.tfinger = SDL_TouchFingerEvent(
        `type`: kind, touchID: 123, fingerID: cast[SDL_FingerID](id),
        x: x / 160, y: y / 140, pressure: 0.75)
      push(event)

    proc exercise(layout: LayoutResult; frame: Sdl3CapturedFrame): bool =
      var button, canvas: Rect
      for box in layout.boxes:
        if box.node == start.container.nodeId: button = box.rect
        if box.node == surface.node.nodeId: canvas = box.rect
      doAssert button.w > 0 and canvas.w > 0
      let buttonPoint = vec2(button.x + button.w / 2, button.y + button.h / 2)
      let canvasPoint = vec2(canvas.x + canvas.w / 2, canvas.y + canvas.h / 2)
      finger(SDL_EVENT_FINGER_DOWN, 1, buttonPoint.x, buttonPoint.y)
      finger(SDL_EVENT_FINGER_DOWN, 2, canvasPoint.x, canvasPoint.y)
      finger(SDL_EVENT_FINGER_MOTION, 2, 150, 130)
      finger(SDL_EVENT_FINGER_UP, 1, buttonPoint.x, buttonPoint.y)
      var event: SDL_Event
      event.window = SDL_WindowEvent(`type`: SDL_EVENT_WINDOW_FOCUS_LOST)
      push(event)
      event.window = SDL_WindowEvent(`type`: SDL_EVENT_WINDOW_FOCUS_GAINED)
      push(event)
      finger(SDL_EVENT_FINGER_MOTION, 2, canvasPoint.x, canvasPoint.y)
      finger(SDL_EVENT_FINGER_UP, 2, canvasPoint.x, canvasPoint.y)
      finish()
      false
    ui.runFormWindow("Touch", 160, 140, captureFirstFrame = exercise)
    check clicks == 1
    check samples == @[(iekTouchStart, 2'u64, false), (iekTouchMove, 2'u64, true),
      (iekTouchCancel, 2'u64, true)]

  test "Canvas recognizes SDL taps and cancels a two-finger transform on blur":
    let ui = initUiRoot()
    let surface = ui.canvas(newCanvas2D(), uiStyle([width(160), height(160)]))
    var gestures: seq[TouchGesture]
    surface.canvas.onTouchGesture = proc(canvas: Canvas2D; gesture: TouchGesture) =
      gestures.add gesture

    proc finger(kind: SDL_EventType; id: uint64; x, y: float32) =
      var event: SDL_Event
      event.tfinger = SDL_TouchFingerEvent(
        `type`: kind, touchID: 1, fingerID: cast[SDL_FingerID](id),
        x: x, y: y, pressure: 0.75)
      push(event)

    proc exercise(layout: LayoutResult; frame: Sdl3CapturedFrame): bool =
      finger(SDL_EVENT_FINGER_DOWN, 3, 0.25, 0.25)
      finger(SDL_EVENT_FINGER_UP, 3, 0.25, 0.25)
      finger(SDL_EVENT_FINGER_DOWN, 4, 0.25, 0.25)
      finger(SDL_EVENT_FINGER_UP, 4, 0.25, 0.25)
      finger(SDL_EVENT_FINGER_DOWN, 1, 0.25, 0.25)
      finger(SDL_EVENT_FINGER_DOWN, 2, 0.50, 0.25)
      finger(SDL_EVENT_FINGER_MOTION, 2, 0.25, 0.75)
      var event: SDL_Event
      event.window = SDL_WindowEvent(`type`: SDL_EVENT_WINDOW_FOCUS_LOST)
      push(event)
      finish()
      false

    ui.runFormWindow("Pinch", 160, 160, captureFirstFrame = exercise)
    require gestures.len == 4
    check gestures[0].kind == tgTap
    check gestures[1].kind == tgDoubleTap
    check gestures[2].kind == tgTransform and gestures[2].phase == tgpBegin
    check gestures[2].center == vec2(40, 80)
    check abs(gestures[2].scale - 2) < 1e-8
    check abs(gestures[2].rotation - 1.57079632679) < 1e-8
    check gestures[3].phase == tgpCancel

  test "touch Canvas demo responds to keys and keeps Tab and Enter for the form":
    let demo = buildTouchCanvas()
    var transforms: seq[Affine2D]
    proc observe(event: Sdl3Event) =
      if event.kind != sekKeyDown:
        return
      var current = identityAffine2D()
      for command in demo.view.canvas.commands:
        if command.kind == cckPushTransform:
          current = command.transform
      transforms.add current

    proc exercise(layout: LayoutResult; frame: Sdl3CapturedFrame): bool =
      key(0x4000004f'u32, 1) # Right
      key(122, 2) # Z
      key(113, 3) # Q
      key(9, 4) # Tab to Reset view
      key(101, 5) # E must leave the Canvas unchanged while the button has focus.
      key(13, 6) # Enter on Reset view
      key(9, 7, shift = true)
      key(0x40000050'u32, 8) # Left, back on the Canvas
      finish()
      false

    demo.ui.runFormWindow("Touch Canvas keyboard", 480, 442,
      afterEvent = observe, captureFirstFrame = exercise)
    require transforms.len == 8
    check transforms[0].tx == 16
    check abs(transforms[1].m11 - 1.15) < 1e-5
    check transforms[2].m12 < 0
    check transforms[3] == transforms[2]
    check transforms[4] == transforms[3]
    check transforms[5] == identityAffine2D()
    check transforms[6] == identityAffine2D()
    check transforms[7].tx == -16

  test "SDL3 wakes an otherwise idle Canvas for a long press":
    let ui = initUiRoot()
    let surface = ui.canvas(newCanvas2D(), uiStyle([width(160), height(160)]))
    var timer: SDL_TimerID
    var held: Option[TouchGesture]
    var startedAt = 0'u64
    surface.canvas.onTouchGesture = proc(canvas: Canvas2D; gesture: TouchGesture) =
      if gesture.kind == tgLongPress:
        held = some(gesture)
        discard SDL3.removeTimer(timer)
        finish()
    proc observe(event: Sdl3Event) =
      if event.kind == sekTouchStart:
        startedAt = event.timestamp
    proc exercise(layout: LayoutResult; frame: Sdl3CapturedFrame): bool =
      timer = SDL3.addTimer(2500, quitOnTimeout, nil)
      doAssert timer != 0
      var event: SDL_Event
      event.tfinger = SDL_TouchFingerEvent(
        `type`: SDL_EVENT_FINGER_DOWN, touchID: 1, fingerID: 1,
        x: 0.25, y: 0.25, pressure: 0.75)
      push(event)
      false
    ui.runFormWindow("Long press", 160, 160, afterEvent = observe,
      captureFirstFrame = exercise)
    require held.isSome
    check held.get.center == vec2(40, 40)
    check held.get.timestamp == startedAt + defaultLongPressDelayNs

  test "touch scroll cancels a button press while a short tap still clicks":
    let ui = initUiRoot()
    let viewport = ui.box(uiStyle([width(160), height(120), flexDirection(fdColumn),
      decl("overflow-y", keyword("auto"))]))
    ui.pushParent(viewport)
    let control = ui.button("Open", uiStyle([width(100), height(100), minHeight(100)]))
    discard ui.box(uiStyle([height(200), minHeight(200)]))
    ui.popParent()
    var clicks, cancels, scrolls, scrollEnds: int
    control.onClick = proc(event: DispatchResult): EventOutcome =
      inc clicks
      stoppedEvent()
    control.container.onTouchCancel = proc(event: DispatchResult): EventOutcome =
      inc cancels
      handledEvent()
    viewport.onScroll = proc(event: DispatchResult): EventOutcome =
      inc scrolls
      ignoredEvent()
    viewport.onScrollEnd = proc(event: DispatchResult): EventOutcome =
      inc scrollEnds
      ignoredEvent()

    proc finger(kind: SDL_EventType; id: uint64; x, y: float32; stamp: uint64) =
      var event: SDL_Event
      event.tfinger = SDL_TouchFingerEvent(
        `type`: kind, timestamp: stamp, touchID: 1, fingerID: cast[SDL_FingerID](id),
        x: x / 160, y: y / 120, pressure: 0.75)
      push(event)

    proc exercise(layout: LayoutResult; frame: Sdl3CapturedFrame): bool =
      let stamp = SDL3.getTicksNS()
      finger(SDL_EVENT_FINGER_DOWN, 1, 25, 70, stamp)
      finger(SDL_EVENT_FINGER_MOTION, 1, 25, 55, stamp)
      finger(SDL_EVENT_FINGER_MOTION, 1, 25, 45, stamp)
      finger(SDL_EVENT_FINGER_MOTION, 1, 25, 25, stamp)
      finger(SDL_EVENT_FINGER_MOTION, 1, 25, 30, stamp)
      finger(SDL_EVENT_FINGER_UP, 1, 25, 30, stamp)
      finger(SDL_EVENT_FINGER_DOWN, 2, 25, 20, stamp)
      finger(SDL_EVENT_FINGER_UP, 2, 25, 20, stamp)
      finish()
      false
    ui.runFormWindow("Touch scroll", 160, 120, captureFirstFrame = exercise)
    check abs(ui.scroll.scrollOffset(viewport.nodeId).y - 40) < 0.001
    check clicks == 1
    check cancels == 1
    check scrolls == 3 # The initial claim and reversal are separate dispatches.
    check scrollEnds == 1

  test "a Canvas accepting touch keeps its pan inside a scroll view":
    let ui = initUiRoot()
    let viewport = ui.box(uiStyle([width(160), height(120), flexDirection(fdColumn),
      decl("overflow-y", keyword("auto"))]))
    ui.pushParent(viewport)
    let view = ui.canvas(newCanvas2D(), uiStyle([width(100), height(100), minHeight(100)]))
    discard ui.box(uiStyle([height(200), minHeight(200)]))
    ui.popParent()
    var gestures: seq[TouchGesture]
    view.canvas.onTouchGesture = proc(canvas: Canvas2D; gesture: TouchGesture) =
      gestures.add gesture
    proc exercise(layout: LayoutResult; frame: Sdl3CapturedFrame): bool =
      for kind in [SDL_EVENT_FINGER_DOWN, SDL_EVENT_FINGER_MOTION, SDL_EVENT_FINGER_UP]:
        var event: SDL_Event
        event.tfinger = SDL_TouchFingerEvent(
          `type`: kind, touchID: 1, fingerID: 1, x: 0.25,
          y: (if kind == SDL_EVENT_FINGER_DOWN: 0.50 else: 0.25), pressure: 0.75)
        push(event)
      finish()
      false
    ui.runFormWindow("Canvas over scroll", 160, 120, captureFirstFrame = exercise)
    require gestures.len == 2
    check gestures[0].kind == tgPan and gestures[0].phase == tgpBegin
    check gestures[1].kind == tgPan and gestures[1].phase == tgpEnd
    check ui.scroll.scrollOffset(viewport.nodeId).y == 0

  test "a released touch keeps scrolling until the SDL form reaches the boundary":
    let ui = initUiRoot()
    let viewport = ui.box(uiStyle([width(160), height(120), flexDirection(fdColumn),
      decl("overflow-y", keyword("auto"))]))
    discard ui.box(uiStyle([height(280), minHeight(280)]), parent = some(viewport))
    var
      released: bool
      framesAfterRelease, ends: int
      timer: SDL_TimerID
    viewport.onScroll = proc(event: DispatchResult): EventOutcome =
      if released:
        inc framesAfterRelease
      ignoredEvent()
    viewport.onScrollEnd = proc(event: DispatchResult): EventOutcome =
      inc ends
      discard SDL3.removeTimer(timer)
      finish()
      ignoredEvent()
    proc observe(event: Sdl3Event) =
      if event.kind == sekTouchEnd:
        released = true
    proc exercise(layout: LayoutResult; frame: Sdl3CapturedFrame): bool =
      timer = SDL3.addTimer(2500, quitOnTimeout, nil)
      doAssert timer != 0
      let start = SDL3.getTicksNS()
      for i, kind in [SDL_EVENT_FINGER_DOWN, SDL_EVENT_FINGER_MOTION, SDL_EVENT_FINGER_UP]:
        var event: SDL_Event
        event.tfinger = SDL_TouchFingerEvent(
          `type`: kind, timestamp: start + i.uint64 * 20_000_000,
          touchID: 1, fingerID: 1, x: 0.25,
          y: (if kind == SDL_EVENT_FINGER_DOWN: 0.65 else: 0.35), pressure: 0.75)
        push(event)
      false
    ui.runFormWindow("Touch inertia", 160, 120, afterEvent = observe,
      captureFirstFrame = exercise)
    check framesAfterRelease >= 2
    check ends == 1
    check ui.scroll.scrollOffset(viewport.nodeId).y == 160
    check not ui.scroll.metricsFor(viewport.nodeId).get.scrolling

  test "a held text touch selects text and the edit menu copies it":
    let ui = initUiRoot()
    let page = ui.box(uiStyle([width(260), height(240)]))
    ui.pushParent(page)
    let field = ui.textInput(TextInputParams(value: "alpha"),
      style = uiStyle([width(200), height(40)]))
    ui.popParent()
    var
      timer: SDL_TimerID
      menus, clicks, copies: int
      queuedCopy: bool
      copied: string
    field.container.onClick = proc(event: DispatchResult): EventOutcome =
      inc clicks
      ignoredEvent()
    field.container.onContextMenu = proc(event: DispatchResult): EventOutcome =
      inc menus
      key(0x40000045, SDL3.getTicksNS()) # F12 wakes the observer after the menu opens.
      ignoredEvent()
    field.container.onCopy = proc(event: DispatchResult): EventOutcome =
      inc copies
      check field.selectedText == "alpha"
      discard SDL3.removeTimer(timer)
      finish()
      ignoredEvent()
    proc observe(event: Sdl3Event) =
      if event.kind == sekKeyDown and ui.defaultContextMenuOpen and not queuedCopy:
        queuedCopy = true
        check ui.defaultContextMenuTarget == some(field.container.nodeId)
        let menu = ui.defaultContextMenuRect()
        let point = vec2(menu.x + 20, menu.y + menu.h * 0.3'f32)
        check ui.defaultContextMenuItemAt(point) == some(1)
        for kind in [SDL_EVENT_FINGER_DOWN, SDL_EVENT_FINGER_UP]:
          var press: SDL_Event
          press.tfinger = SDL_TouchFingerEvent(`type`: kind, touchID: 1, fingerID: 2,
            x: point.x / 260, y: point.y / 240, pressure: 0.75)
          push(press)
      if event.kind == sekTouchEnd and copies > 0:
        copied = ui.clipboardText()
    proc exercise(layout: LayoutResult; frame: Sdl3CapturedFrame): bool =
      timer = SDL3.addTimer(2500, quitOnTimeout, nil)
      doAssert timer != 0
      var event: SDL_Event
      event.tfinger = SDL_TouchFingerEvent(
        `type`: SDL_EVENT_FINGER_DOWN, touchID: 1, fingerID: 1,
        x: 25'f32 / 260, y: 20'f32 / 240, pressure: 0.75)
      push(event)
      false
    ui.runFormWindow("Touch editing", 260, 240, afterEvent = observe, captureFirstFrame = exercise)
    check clicks == 0
    check menus == 1
    check copies == 1
    check copied == "alpha"
    check not ui.defaultContextMenuOpen

  test "owned scroll motion merges only neighboring samples in the same direction":
    let pointer = some(touchPointerData(1, 0.7, true))
    var aggregate = Sdl3Event(kind: sekTouchMove, timestamp: 10_000_000, pointer: pointer,
      touchDeviceId: 11, touchY: 50, touchDy: -5)
    var next = Sdl3Event(kind: sekTouchMove, timestamp: 15_000_000, pointer: pointer,
      touchDeviceId: 11, touchY: 40, touchDy: -10)
    check aggregate.mergeTouchPanMotion(next, tpaVertical, -1)
    check aggregate.touchY == 40 and aggregate.touchDy == -15
    next.touchY = 44
    check not aggregate.mergeTouchPanMotion(next, tpaVertical, -1)
    next.touchY = 34
    next.touchDeviceId = 12
    check not aggregate.mergeTouchPanMotion(next, tpaVertical, -1)
    next.touchDeviceId = 11
    next.timestamp = 45_000_000
    check not aggregate.mergeTouchPanMotion(next, tpaVertical, -1)
    check not aggregate.mergeTouchPanMotion(Sdl3Event(kind: sekTouchEnd), tpaVertical, -1)

  test "SDL pen pressure samples arrive unchanged during secondary touch":
    for policy in [prDisabled, prWhilePenDown]:
      let ui = initUiRoot()
      let canvas = ui.canvas(newCanvas2D(), uiStyle([width(120), height(120)]))
      var pressures: seq[float32]
      var touchStarts, touchEnds: int
      canvas.canvas.onInput = proc(drawing: Canvas2D; input: RenderSurfaceInput): bool =
        let event = input.event
        if event.kind == iekPointerMove and event.pointer.isSome and
            paPressure in event.pointer.get.axes:
          check input.captured
          pressures.add event.pointer.get.pressure
        elif event.kind == iekTouchStart:
          inc touchStarts
        elif event.kind == iekTouchEnd:
          inc touchEnds
        true
      proc exercise(layout: LayoutResult; frame: Sdl3CapturedFrame): bool =
        var raw: SDL_Event
        raw.ptouch = SDL_PenTouchEvent(`type`: SDL_EVENT_PEN_DOWN, which: 7, x: 30, y: 30,
          pen_state: SDL_PenInputFlags(1), down: true)
        push(raw)
        raw.tfinger = SDL_TouchFingerEvent(`type`: SDL_EVENT_FINGER_DOWN,
          touchID: 6, fingerID: 1, x: 0.5, y: 0.5, pressure: 0.4)
        push(raw)
        for value in [0.25'f32, 0.5'f32]:
          raw.paxis = SDL_PenAxisEvent(`type`: SDL_EVENT_PEN_AXIS, which: 7, x: 35, y: 35,
            pen_state: SDL_PenInputFlags(1), axis: SDL_PEN_AXIS_PRESSURE, value: value)
          push(raw)
        raw.tfinger = SDL_TouchFingerEvent(`type`: SDL_EVENT_FINGER_UP,
          touchID: 6, fingerID: 1, x: 0.5, y: 0.5)
        push(raw)
        raw.paxis = SDL_PenAxisEvent(`type`: SDL_EVENT_PEN_AXIS, which: 7, x: 121, y: 35,
          pen_state: SDL_PenInputFlags(1), axis: SDL_PEN_AXIS_PRESSURE, value: 0.75)
        push(raw)
        raw.ptouch = SDL_PenTouchEvent(`type`: SDL_EVENT_PEN_UP, which: 7, x: 121, y: 35)
        push(raw)
        finish()
        false
      ui.runFormWindow("Pen pressure", 120, 120, palmRejection = policy,
        captureFirstFrame = exercise)
      check pressures == @[0.25'f32, 0.5'f32, 0.75'f32]
      check touchStarts == (if policy == prDisabled: 1 else: 0)
      check touchEnds == touchStarts

# Release unittest's global console formatter before the Valgrind exit check.
resetOutputFormatters()
