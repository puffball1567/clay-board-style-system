# Gamepads in forms and Canvas

Run `nimble tiledGarden` with a mapped SDL3 controller. Press the west face
button to zoom, then use the d-pad or left stick to pan. South toggles the
garden layer and east closes the demo. The keyboard also works.

## Forms

```nim
import clay_board_style_system
import clay_board_style_system/backends/sdl3/form_window

let ui = initUiRoot()
let start = ui.button("Start")
start.onClick = proc(event: DispatchResult): EventOutcome =
  echo "Start"
  stoppedEvent()
ui.runFormWindow("Menu", 320, 180, gamepads = true)
```

Gamepad support is off by default. The form host enables it explicitly and
resets navigation on window blur. Use the d-pad to focus Start, then press
the south face button. Positions refer to the physical layout.

| Input | Default form action |
| --- | --- |
| D-pad or left stick | Send an arrow key to the focused control. An unhandled direction steps through focus order. |
| South | Enter |
| East or Back | Escape |
| Left or right shoulder | Previous or next focus target |

The stick activates at 60% deflection and re-arms within 35% of center.
Each axis and connection has independent state. A direction reversal also
counts as a new action. Actions generate single presses without key repeat.

## Sharing a window with a game

```nim
let scene = ui.canvas(newCanvas2D())
scene.node.setFocusable()
scene.canvas.onGamepad = proc(canvas: Canvas2D; event: GamepadEvent): bool =
  if event.kind == gekAxis and event.axis == gaLeftX:
    echo event.id, " steering ", event.value
    return true
  false
```

The form host reserves the shoulders for traversal. A focused Canvas gets
the other raw events first. Returning true consumes the event. Returning
false permits the default form action. A focused control or a modal scope
takes priority over a Canvas holding pointer capture. Without focus or a
modal, the captured surface can receive gamepad input. Hidden, unmounted
and device-lost surfaces receive no raw input. Custom render surfaces use
`RenderSurfaceCallbacks.onGamepad`.

Clear held controls on blur and disconnection. A form's `afterEvent`
observer sees events regardless of which control consumed them, so use
the surface callback for gameplay. For a custom event loop, pass
`event.gamepad` from `sekGamepad` to
`ui.dispatchGamepad(interaction, navigation, event.gamepad)`. Keep a
`GamepadNavigation` per window, call `navigation.reset()` on blur and
ignore gameplay input until focus returns.

## Devices and feedback

For a custom SDL3 host, call `renderer.enableGamepads()` on the main thread
and check its boolean result. The renderer queues connections for devices
already present and reports hotplug and remapping through `sekGamepad`.
`renderer.disableGamepads()` and `renderer.close()` release the open handles.

- `renderer.gamepads.connectedIds()` lists connection IDs. Reconnection can
  assign a new ID. Use `assignPlayer(id, some(0))` to assign the first
  player or `assignPlayer(id, none(int))` to clear the assignment.
- `info(id)` returns the currently mapped buttons, axes, sensors, touchpad
  count and feedback capabilities. Refresh it on `gekRemapped`.
  `addMapping(mapping)` accepts one SDL mapping string.
- `buttonDown(id, button)` and `axisValue(id, axis)` return `none` for absent
  controls. Sticks span −1 to 1 and triggers span 0 to 1. Raw values have
  no navigation threshold applied.
- `setSensorEnabled(id, gsGyro, true)` opts into gyro samples. Use
  `gsAccelerometer` for acceleration. Sensor events carry three values
  and the sensor timestamp. Touch events carry pad and finger indices,
  normalized coordinates and pressure.
- `rumble`, `rumbleTriggers` and `setLed` return a success flag. Motor
  amplitudes are unsigned 16-bit values, durations are milliseconds and
  RGB channels are unsigned bytes. Check the flags even after querying
  capabilities because a device may have been unplugged.

The native tests use SDL virtual controllers with a dummy video driver.
Physical controller mappings and feedback depend on the device and platform.
