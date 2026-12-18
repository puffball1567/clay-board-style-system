import std/[options, os, unittest]
import clay_board_style_system/backends/sdl3/renderer
import clay_board_style_system/vendor/sdl3

putEnv("SDL_VIDEODRIVER", "dummy")
putEnv("SDL_RENDER_DRIVER", "software")

proc next(renderer: var Sdl3Renderer; id: GamepadId;
          kind: GamepadEventKind): GamepadEvent =
  var event: Sdl3Event
  for attempt in 0 ..< 8:
    while renderer.pollEvent(event):
      if event.kind == sekGamepad and event.gamepad.id == id and
          event.gamepad.kind == kind:
        doAssert event.gamepad.timestamp == event.timestamp
        return event.gamepad
  raise newException(ValueError, "missing " & $kind & " for device " & $id)

suite "SDL3 mapped virtual gamepad":
  test "hotplug, assignment, mapped input, capability queries and teardown":
    var renderer = initSdl3Renderer("gamepad", 64, 64)
    defer: renderer.close()
    check not renderer.gamepads.enabled()
    require renderer.enableGamepads()
    require renderer.enableGamepads()
    var touch = SDL_VirtualJoystickTouchpadDesc(nfingers: 2)
    var desc = SDL_VirtualJoystickDesc(version: sizeof(SDL_VirtualJoystickDesc).uint32,
      `type`: SDL_JOYSTICK_TYPE_GAMEPAD.ord.uint16, name: "CBSS virtual pad",
      naxes: 6, nbuttons: 15, ntouchpads: 1, touchpads: addr touch)
    let id = SDL3.attachVirtualJoystick(addr desc)
    require id != 0
    discard renderer.next(id, gekConnected)
    let pads = renderer.gamepads
    check id in pads.connectedIds()
    let info = pads.info(id).get()
    check gbSouth in info.buttons
    check gaLeftX in info.axes
    check info.touchpads == 1
    check not info.rumble and not info.triggerRumble and not info.rgbLed
    check not pads.setSensorEnabled(id, gsGyro, true)
    check pads.buttonDown(id, gbMisc6).isNone
    check pads.buttonDown(id, gbSouth) == some(false)
    check pads.axisValue(id, gaLeftX) == some(0'f32)
    check not pads.assignPlayer(id, some(-1))
    check pads.assignPlayer(id, some(3))
    check pads.info(id).get.player == some(3)

    let stick = SDL3.openJoystick(id)
    require not stick.isNil
    require SDL3.setJoystickVirtualButton(stick, 0, true)
    SDL3.updateJoysticks()
    let down = renderer.next(id, gekButtonDown)
    check down.button == gbSouth
    check down.player == some(3)
    check pads.buttonDown(id, gbSouth) == some(true)
    require SDL3.setJoystickVirtualButton(stick, 0, false)
    SDL3.updateJoysticks()
    check renderer.next(id, gekButtonUp).button == gbSouth
    require SDL3.setJoystickVirtualAxis(stick, 0, int16.low)
    SDL3.updateJoysticks()
    let axis = renderer.next(id, gekAxis)
    check axis.axis == gaLeftX
    check axis.value == -1
    require SDL3.setJoystickVirtualTouchpad(stick, 0, 1, true, 0.25, 0.75, 1)
    SDL3.updateJoysticks()
    let finger = renderer.next(id, gekTouchDown)
    check finger.finger == 1 and finger.x == 0.25 and finger.y == 0.75
    SDL3.closeJoystick(stick)
    require SDL3.detachVirtualJoystick(id)
    discard renderer.next(id, gekDisconnected)
    check pads.info(id).isNone
    check not pads.rumble(id, 1, 1, 10)
    check pads.axisValue(id, gaLeftX).isNone
    renderer.disableGamepads()
    check not pads.enabled()

  test "preconnected device, optional feedback, gyro and re-enabling":
    var renderer = initSdl3Renderer("gamepad", 64, 64)
    defer: renderer.close()
    const joystickSubsystem = SDL_InitFlags(0x200)
    require SDL3.initSubSystem(joystickSubsystem)
    defer: SDL3.quitSubSystem(joystickSubsystem)
    type Feedback = object
      motors: array[2, uint16]
      color: array[3, uint8]
      sensing: bool
    proc motor(data: pointer; a, b: uint16): bool {.cdecl.} =
      cast[ptr Feedback](data).motors = [a, b]
      true
    proc led(data: pointer; r, g, b: uint8): bool {.cdecl.} =
      cast[ptr Feedback](data).color = [r, g, b]
      true
    proc sensing(data: pointer; enabled: bool): bool {.cdecl.} =
      cast[ptr Feedback](data).sensing = enabled
      true
    var feedback: Feedback
    var gyro = SDL_VirtualJoystickSensorDesc(`type`: SDL_SENSOR_GYRO, rate: 60)
    var desc = SDL_VirtualJoystickDesc(version: sizeof(SDL_VirtualJoystickDesc).uint32,
      `type`: SDL_JOYSTICK_TYPE_GAMEPAD.ord.uint16, name: "CBSS motion pad",
      naxes: 6, nbuttons: 15, userdata: addr feedback,
      Rumble: cast[pointer](motor), RumbleTriggers: cast[pointer](motor),
      SetLED: cast[pointer](led), SetSensorsEnabled: cast[pointer](sensing),
      nsensors: 1, sensors: addr gyro)
    let id = SDL3.attachVirtualJoystick(addr desc)
    require id != 0
    defer: discard SDL3.detachVirtualJoystick(id)
    require renderer.enableGamepads()
    let pads = renderer.gamepads
    discard renderer.next(id, gekConnected)
    let info = pads.info(id).get
    check info.rumble and info.triggerRumble and info.rgbLed
    check info.sensors == {gsGyro}
    check pads.rumble(id, 100, 200, 500)
    check feedback.motors == [100'u16, 200]
    check pads.rumbleTriggers(id, 300, 400, 500)
    check feedback.motors == [300'u16, 400]
    check pads.setLed(id, 80, 90, 100)
    check feedback.color == [80'u8, 90, 100]
    check pads.setSensorEnabled(id, gsGyro, true)
    check feedback.sensing
    let stick = SDL3.openJoystick(id)
    require not stick.isNil
    defer: SDL3.closeJoystick(stick)
    var data = [0.5'f32, -1, 2]
    require SDL3.sendJoystickVirtualSensorData(stick, SDL_SENSOR_GYRO, 1234, addr data, 3)
    SDL3.updateJoysticks()
    let motion = renderer.next(id, gekSensor)
    check motion.data == data
    check motion.sensor == gsGyro
    check motion.sensorTimestamp == 1234
    renderer.disableGamepads()
    check pads.connectedIds().len == 0
    require renderer.enableGamepads()
    discard renderer.next(id, gekConnected)
    check renderer.gamepads.info(id).isSome

resetOutputFormatters()
