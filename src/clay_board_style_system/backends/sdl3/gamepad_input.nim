## SDL handles belong to the renderer. Apps keep only the connection ID.
import std/[options, tables]
import ../../input/gamepad
import ../../vendor/sdl3

export gamepad

const
  initGamepad = SDL_InitFlags(0x00002000)
  sensorTypes = [SDL_SENSOR_ACCEL, SDL_SENSOR_GYRO]

static:
  doAssert GamepadButton.high.ord + 1 == SDL_GAMEPAD_BUTTON_COUNT.ord
  doAssert GamepadAxis.high.ord + 1 == SDL_GAMEPAD_AXIS_COUNT.ord

type
  Sdl3Gamepads* = ref object
    enabled: bool
    handles: Table[GamepadId, pointer]

proc enabled*(pads: Sdl3Gamepads): bool =
  not pads.isNil and pads.enabled

proc handle(pads: Sdl3Gamepads; id: GamepadId): pointer =
  if pads.enabled(): result = pads.handles.getOrDefault(id)

proc player(pad: pointer): Option[int] =
  let index = SDL3.getGamepadPlayerIndex(pad)
  if index >= 0: result = some(index.int)

proc connectedIds*(pads: Sdl3Gamepads): seq[GamepadId] =
  if pads.enabled():
    for id in pads.handles.keys: result.add id

proc info*(pads: Sdl3Gamepads; id: GamepadId): Option[GamepadInfo] =
  let pad = pads.handle(id)
  if pad.isNil: return
  let props = SDL3.getGamepadProperties(pad)
  var info = GamepadInfo(id: id, name: $SDL3.getGamepadName(pad),
    player: pad.player(), touchpads: max(0, SDL3.getNumGamepadTouchpads(pad).int),
    rumble: SDL3.getBooleanProperty(props, "SDL.joystick.cap.rumble", false),
    triggerRumble: SDL3.getBooleanProperty(props, "SDL.joystick.cap.trigger_rumble", false),
    rgbLed: SDL3.getBooleanProperty(props, "SDL.joystick.cap.rgb_led", false))
  for button in GamepadButton:
    if SDL3.gamepadHasButton(pad, SDL_GamepadButton(button.ord)):
      info.buttons.incl button
  for axis in GamepadAxis:
    if SDL3.gamepadHasAxis(pad, SDL_GamepadAxis(axis.ord)):
      info.axes.incl axis
  for sensor in GamepadSensor:
    if SDL3.gamepadHasSensor(pad, sensorTypes[sensor.ord]):
      info.sensors.incl sensor
  some(info)

proc assignPlayer*(pads: Sdl3Gamepads; id: GamepadId; index: Option[int]): bool =
  let pad = pads.handle(id)
  if index.isSome and index.get notin 0 .. cint.high.int: return false
  not pad.isNil and SDL3.setGamepadPlayerIndex(pad, index.get(-1).cint)

proc axisValue*(pads: Sdl3Gamepads; id: GamepadId;
                axis: GamepadAxis): Option[float32] =
  let pad = pads.handle(id)
  let native = SDL_GamepadAxis(axis.ord)
  if not pad.isNil and SDL3.gamepadHasAxis(pad, native):
    result = some(normalizedGamepadAxis(axis, SDL3.getGamepadAxis(pad, native)))

proc buttonDown*(pads: Sdl3Gamepads; id: GamepadId;
                 button: GamepadButton): Option[bool] =
  let pad = pads.handle(id)
  let native = SDL_GamepadButton(button.ord)
  if not pad.isNil and SDL3.gamepadHasButton(pad, native):
    result = some(SDL3.getGamepadButton(pad, native))

proc setSensorEnabled*(pads: Sdl3Gamepads; id: GamepadId;
                       sensor: GamepadSensor; enabled: bool): bool =
  let pad = pads.handle(id)
  let native = sensorTypes[sensor.ord]
  not pad.isNil and SDL3.gamepadHasSensor(pad, native) and
    SDL3.setGamepadSensorEnabled(pad, native, enabled)

proc rumble*(pads: Sdl3Gamepads; id: GamepadId; low, high: uint16;
             durationMs: uint32): bool =
  let pad = pads.handle(id)
  not pad.isNil and SDL3.rumbleGamepad(pad, low, high, durationMs)

proc rumbleTriggers*(pads: Sdl3Gamepads; id: GamepadId; left, right: uint16;
                     durationMs: uint32): bool =
  let pad = pads.handle(id)
  not pad.isNil and SDL3.rumbleGamepadTriggers(pad, left, right, durationMs)

proc setLed*(pads: Sdl3Gamepads; id: GamepadId; r, g, b: uint8): bool =
  let pad = pads.handle(id)
  not pad.isNil and SDL3.setGamepadLED(pad, r, g, b)

proc addMapping*(pads: Sdl3Gamepads; mapping: string): bool =
  pads.enabled() and SDL3.addGamepadMapping(mapping.cstring) >= 0

proc close*(pads: Sdl3Gamepads) =
  if not pads.enabled(): return
  for pad in pads.handles.values: SDL3.closeGamepad(pad)
  pads.handles.clear()
  pads.enabled = false
  SDL3.quitSubSystem(initGamepad)

proc connect(pads: Sdl3Gamepads; id: GamepadId): bool =
  if id in pads.handles: return false
  let pad = SDL3.openGamepad(id)
  if pad.isNil: return false
  pads.handles[id] = pad
  true

proc openSdl3Gamepads*(): Sdl3Gamepads =
  if not SDL3.initSubSystem(initGamepad): return nil
  result = Sdl3Gamepads(enabled: true)
  # SDL can already be running, with its initial device events consumed.
  var count: cint
  let ids = cast[ptr UncheckedArray[SDL_JoystickID]](SDL3.getGamepads(addr count))
  if ids.isNil:
    result.close()
    return nil
  defer: SDL3.free(ids)
  for i in 0 ..< count:
    discard result.connect(ids[i])

proc readGamepadEvent*(pads: Sdl3Gamepads; raw: SDL_Event;
                       event: var GamepadEvent): bool =
  if not pads.enabled(): return false
  let kind = SDL_EventType(raw.`type`)
  # All SDL gamepad event records begin with the same header and instance ID.
  let id = raw.gdevice.which
  if kind == SDL_EVENT_GAMEPAD_ADDED:
    if not pads.connect(id): return false
  let pad = pads.handle(id)
  if pad.isNil: return false
  case kind
  of SDL_EVENT_GAMEPAD_ADDED:
    event = GamepadEvent(kind: gekConnected)
  of SDL_EVENT_GAMEPAD_REMOVED:
    event = GamepadEvent(kind: gekDisconnected)
  of SDL_EVENT_GAMEPAD_REMAPPED:
    event = GamepadEvent(kind: gekRemapped)
  of SDL_EVENT_GAMEPAD_BUTTON_DOWN, SDL_EVENT_GAMEPAD_BUTTON_UP:
    if raw.gbutton.button.int > GamepadButton.high.ord: return false
    let button = GamepadButton(raw.gbutton.button)
    if kind == SDL_EVENT_GAMEPAD_BUTTON_DOWN:
      event = GamepadEvent(kind: gekButtonDown, button: button)
    else:
      event = GamepadEvent(kind: gekButtonUp, button: button)
  of SDL_EVENT_GAMEPAD_AXIS_MOTION:
    if raw.gaxis.axis.int > GamepadAxis.high.ord: return false
    let axis = GamepadAxis(raw.gaxis.axis)
    event = GamepadEvent(kind: gekAxis, axis: axis,
      value: normalizedGamepadAxis(axis, raw.gaxis.value))
  of SDL_EVENT_GAMEPAD_TOUCHPAD_DOWN .. SDL_EVENT_GAMEPAD_TOUCHPAD_UP:
    let t = raw.gtouchpad
    let touchKind: range[gekTouchDown .. gekTouchUp] = case kind
      of SDL_EVENT_GAMEPAD_TOUCHPAD_DOWN: gekTouchDown
      of SDL_EVENT_GAMEPAD_TOUCHPAD_UP: gekTouchUp
      else: gekTouchMove
    event = GamepadEvent(kind: touchKind, touchpad: t.touchpad.int,
      finger: t.finger.int, x: t.x, y: t.y, pressure: t.pressure)
  of SDL_EVENT_GAMEPAD_SENSOR_UPDATE:
    let s = raw.gsensor
    let sensor = case s.sensor
      of SDL_SENSOR_ACCEL.ord: gsAccelerometer
      of SDL_SENSOR_GYRO.ord: gsGyro
      else: return false
    event = GamepadEvent(kind: gekSensor, sensor: sensor, data: s.data,
      sensorTimestamp: s.sensor_timestamp)
  else:
    return false
  event.id = id
  event.timestamp = raw.common.timestamp
  event.player = pad.player()
  if kind == SDL_EVENT_GAMEPAD_REMOVED:
    pads.handles.del(id)
    SDL3.closeGamepad(pad)
  true
