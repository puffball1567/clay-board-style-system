import std/[options, unittest]
import clay_board_style_system

proc press(button: GamepadButton): GamepadEvent =
  GamepadEvent(id: 1, kind: gekButtonDown, button: button)

proc stick(id: GamepadId; value: float32): GamepadEvent =
  GamepadEvent(id: id, kind: gekAxis, axis: gaLeftX, value: value)

suite "mapped gamepad input":
  test "stick endpoints are symmetric and triggers never go negative":
    check normalizedGamepadAxis(gaLeftY, int16.low) == -1
    check normalizedGamepadAxis(gaRightX, int16.high) == 1
    check normalizedGamepadAxis(gaRightY, 0) == 0
    check normalizedGamepadAxis(gaLeftTrigger, -5) == 0
    check normalizedGamepadAxis(gaRightTrigger, int16.high) == 1

  test "navigation hysteresis is per connection and clears on removal and blur":
    var nav: GamepadNavigation
    check nav.navigationAction(stick(1, 0.5)) == gpaNone
    check nav.navigationAction(stick(1, 0.7)) == gpaRight
    check nav.navigationAction(stick(1, 0.45)) == gpaNone
    check nav.navigationAction(stick(1, 0.8)) == gpaNone
    check nav.navigationAction(stick(2, 0.8)) == gpaRight
    check nav.navigationAction(stick(1, -1)) == gpaLeft
    check nav.navigationAction(stick(1, 0)) == gpaNone
    check nav.navigationAction(stick(1, -1)) == gpaLeft
    discard nav.navigationAction(GamepadEvent(id: 1, kind: gekDisconnected))
    check nav.navigationAction(stick(1, -1)) == gpaLeft
    check nav.navigationAction(stick(2, 1)) == gpaNone
    nav.reset()
    check nav.navigationAction(stick(2, 1)) == gpaRight

  test "focus traversal, activation and cancellation respect the modal scope":
    let ui = initUiRoot()
    let a = ui.button("A")
    let b = ui.button("B")
    var clicks = 0
    b.onClick = proc(event: DispatchResult): EventOutcome =
      inc clicks
      stoppedEvent()
    var state = initInteractionState()
    var nav: GamepadNavigation
    check ui.dispatchGamepad(state, nav, press(gbDpadDown))
    check state.focusedTarget == some(a.container.nodeId)
    check ui.dispatchGamepad(state, nav, press(gbRightShoulder))
    check state.focusedTarget == some(b.container.nodeId)
    check ui.dispatchGamepad(state, nav, press(gbSouth))
    check clicks == 1
    check not ui.dispatchGamepad(state, nav, GamepadEvent(
      id: 1, kind: gekButtonUp, button: gbSouth))
    check clicks == 1
    let modal = ui.dialog(open = true, modal = true)
    discard ui.dispatchGamepad(state, nav, press(gbSouth))
    check clicks == 1
    check ui.dispatchGamepad(state, nav, press(gbEast))
    check not modal.isOpen()
    check ui.dispatchGamepad(state, nav, press(gbLeftShoulder))
    check state.focusedTarget == some(b.container.nodeId)

  test "Canvas receives raw input only while it owns input and is visible":
    let ui = initUiRoot()
    let scene = ui.canvas(newCanvas2D())
    let control = ui.button("Pause")
    scene.node.setFocusable()
    var inputs: seq[GamepadEvent]
    scene.canvas.onGamepad = proc(canvas: Canvas2D; event: GamepadEvent): bool =
      inputs.add event
      true
    let bounds = rect(0, 0, 100, 100)
    ui.surfaces.mountSurface(scene.surface, scene.node.nodeId,
      renderSurfacePlacement(bounds, bounds))
    var state = initInteractionState()
    var nav: GamepadNavigation
    discard state.capturePointer(scene.node.nodeId)
    check ui.dispatchGamepad(state, nav, stick(1, 0.25))
    check inputs.len == 1 and inputs[0].value == 0.25
    check ui.setFocus(state, some(control.container.nodeId))
    discard ui.dispatchGamepad(state, nav, press(gbSouth))
    check inputs.len == 1
    check ui.setFocus(state, some(scene.node.nodeId))
    check ui.dispatchGamepad(state, nav, press(gbSouth))
    check inputs.len == 2
    let modal = ui.dialog(open = true, modal = true)
    check ui.dispatchGamepad(state, nav, press(gbBack))
    check not modal.isOpen()
    check inputs.len == 2
    ui.surfaces.setSurfaceVisible(scene.surface, false)
    check not ui.dispatchGamepad(state, nav, stick(1, 0.2))
    ui.surfaces.unmountAllSurfaces()
    check not ui.dispatchGamepad(state, nav, stick(1, 0.3))
    check inputs.len == 2

# Release unittest's global console formatter before the Valgrind exit check.
resetOutputFormatters()
