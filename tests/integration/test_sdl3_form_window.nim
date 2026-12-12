import std/[options, os, unittest]

import clay_board_style_system
import clay_board_style_system/backends/sdl3/[form_window, renderer]
import clay_board_style_system/vendor/sdl3
import ../../examples/first_form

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

# Release unittest's global console formatter before the Valgrind exit check.
resetOutputFormatters()
