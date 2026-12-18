## Mapped controls, independent of the window backend. Device IDs last for
## one connection. Player numbers can change without changing the device ID.
import std/[options, tables]

type
  GamepadId* = uint32
  GamepadButton* = enum
    gbSouth, gbEast, gbWest, gbNorth, gbBack, gbGuide, gbStart,
    gbLeftStick, gbRightStick, gbLeftShoulder, gbRightShoulder,
    gbDpadUp, gbDpadDown, gbDpadLeft, gbDpadRight, gbMisc1,
    gbRightPaddle1, gbLeftPaddle1, gbRightPaddle2, gbLeftPaddle2,
    gbTouchpad, gbMisc2, gbMisc3, gbMisc4, gbMisc5, gbMisc6
  GamepadAxis* = enum
    gaLeftX, gaLeftY, gaRightX, gaRightY, gaLeftTrigger, gaRightTrigger
  GamepadSensor* = enum
    gsAccelerometer, gsGyro
  GamepadInfo* = object
    id*: GamepadId
    name*: string
    player*: Option[int]
    buttons*: set[GamepadButton]
    axes*: set[GamepadAxis]
    sensors*: set[GamepadSensor]
    touchpads*: int
    rumble*, triggerRumble*, rgbLed*: bool
  GamepadEventKind* = enum
    gekConnected, gekDisconnected, gekRemapped, gekButtonDown, gekButtonUp,
    gekAxis, gekTouchDown, gekTouchMove, gekTouchUp, gekSensor
  GamepadEvent* = object
    id*: GamepadId
    player*: Option[int]
    timestamp*: uint64
    case kind*: GamepadEventKind
    of gekButtonDown, gekButtonUp:
      button*: GamepadButton
    of gekAxis:
      axis*: GamepadAxis
      value*: float32
    of gekTouchDown, gekTouchMove, gekTouchUp:
      touchpad*, finger*: int
      x*, y*, pressure*: float32
    of gekSensor:
      sensor*: GamepadSensor
      data*: array[3, float32]
      sensorTimestamp*: uint64
    else:
      discard

  GamepadAction* = enum
    gpaNone, gpaUp, gpaDown, gpaLeft, gpaRight, gpaActivate, gpaCancel,
    gpaPrevious, gpaNext
  StickDirections = array[gaLeftX .. gaLeftY, int]
  GamepadNavigation* = object
    directions: Table[GamepadId, StickDirections]

proc normalizedGamepadAxis*(axis: GamepadAxis; value: int16): float32 =
  if value >= 0: value.float32 / 32767
  elif axis in {gaLeftTrigger, gaRightTrigger}: 0'f32
  else: value.float32 / 32768

proc reset*(navigation: var GamepadNavigation) =
  navigation.directions.clear()

proc navigationAction*(navigation: var GamepadNavigation;
                       event: GamepadEvent): GamepadAction =
  ## Emit one action per deflection. Re-arm near center to ignore stick noise.
  case event.kind
  of gekConnected, gekRemapped, gekDisconnected:
    navigation.directions.del(event.id)
  of gekButtonDown:
    return case event.button
      of gbSouth: gpaActivate
      of gbEast, gbBack: gpaCancel
      of gbDpadUp: gpaUp
      of gbDpadDown: gpaDown
      of gbDpadLeft: gpaLeft
      of gbDpadRight: gpaRight
      of gbLeftShoulder: gpaPrevious
      of gbRightShoulder: gpaNext
      else: gpaNone
  of gekAxis:
    if event.axis notin {gaLeftX, gaLeftY}: return
    let previous = navigation.directions.getOrDefault(event.id)[event.axis]
    let direction =
      if event.value >= 0.6: 1
      elif event.value <= -0.6: -1
      elif abs(event.value) <= 0.35: 0
      else: previous
    if direction == previous: return
    navigation.directions.mgetOrPut(event.id, default(StickDirections))[event.axis] = direction
    if direction == 0: return
    if event.axis == gaLeftX:
      return if direction > 0: gpaRight else: gpaLeft
    return if direction > 0: gpaDown else: gpaUp
  else:
    discard
