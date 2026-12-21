import std/[math, options]
import ../core/geometry
import ../input/events
import ./render_surface

type
  CanvasStrokePhase* = enum
    cspBegin, cspMove, cspEnd

  CanvasStrokeSample* = object
    phase*: CanvasStrokePhase
    position*: Vec2
    pressure*: float32
    timestamp*: uint64

  CanvasStrokeInterpolator* = object
    spacing: float32
    previous: Option[CanvasStrokeSample]
    device: PointerDeviceKind
    deviceId, touchDeviceId: uint64

const
  defaultCanvasStrokeSpacing* = 2'f32
  maxCanvasStrokeSamplesPerEvent* = 256

proc initCanvasStrokeInterpolator*(
    spacing = defaultCanvasStrokeSpacing
): CanvasStrokeInterpolator =
  if spacing <= 0 or spacing.classify in {fcNan, fcInf, fcNegInf}:
    raise newException(ValueError, "Stroke spacing must be finite and positive")
  CanvasStrokeInterpolator(spacing: spacing)

proc reset*(stroke: var CanvasStrokeInterpolator) =
  stroke.previous = none(CanvasStrokeSample)

iterator strokeSamples*(
    stroke: var CanvasStrokeInterpolator; input: RenderSurfaceInput
): CanvasStrokeSample =
  ## Feed Canvas onInput samples in order. Each segment includes its original
  ## endpoint and at most 255 intermediate samples. Reset on tool changes.
  let event = input.event
  let pointer = event.pointer.get(PointerData(device: pdkMouse))
  let sameDevice = (stroke.device, stroke.deviceId, stroke.touchDeviceId) ==
    (pointer.device, pointer.deviceId, event.touchDeviceId)
  let rawTouch = event.kind in {iekTouchStart, iekTouchMove, iekTouchEnd, iekTouchCancel}
  let compatible = rawTouch == (pointer.device == pdkTouch)
  if event.kind in {iekBlur, iekLostPointerCapture} or
      (sameDevice and (event.kind == iekPenProximityOut or
        (compatible and event.kind in {iekPointerCancel, iekTouchCancel}))) or
      (event.kind == iekPointerCancel and event.pointer.isNone):
    stroke.reset()
  elif compatible and input.localPosition.isSome and event.kind in {
      iekPointerDown, iekPointerMove, iekPointerUp, iekTouchStart, iekTouchMove, iekTouchEnd}:
    let position = input.localPosition.get
    if position.x.classify notin {fcNan, fcInf, fcNegInf} and
        position.y.classify notin {fcNan, fcInf, fcNegInf}:
      let phase = case event.kind
        of iekPointerDown, iekTouchStart: cspBegin
        of iekPointerUp, iekTouchEnd: cspEnd
        else: cspMove
      let pressure =
        if paPressure in pointer.axes and pointer.pressure.classify notin {fcNan, fcInf, fcNegInf}:
          clamp(pointer.pressure, 0'f32, 1'f32)
        else: 1'f32
      let sample = CanvasStrokeSample(phase: phase, position: position,
        pressure: pressure, timestamp: event.timestamp)
      if phase == cspBegin:
        if stroke.previous.isNone and event.button.get(0) in {0, 1}:
          stroke.device = pointer.device
          stroke.deviceId = pointer.deviceId
          stroke.touchDeviceId = event.touchDeviceId
          stroke.previous = some(sample)
          yield sample
      elif stroke.previous.isSome and sameDevice and
          (phase == cspMove or event.button.get(0) in {0, 1}):
        let previous = stroke.previous.get
        let dx = sample.position.x.float64 - previous.position.x.float64
        let dy = sample.position.y.float64 - previous.position.y.float64
        let spacing = if stroke.spacing > 0: stroke.spacing else: defaultCanvasStrokeSpacing
        let segments = max(1, int(min(ceil(hypot(dx, dy) / spacing.float64),
          maxCanvasStrokeSamplesPerEvent.float64)))
        let endpointTime = max(previous.timestamp, sample.timestamp)
        let elapsed = endpointTime - previous.timestamp
        stroke.previous = if phase == cspEnd: none(CanvasStrokeSample)
          else: some(CanvasStrokeSample(phase: phase, position: position,
            pressure: pressure, timestamp: endpointTime))
        for i in 1 ..< segments:
          let t = i.float64 / segments.float64
          let count = segments.uint64
          let step = i.uint64
          yield CanvasStrokeSample(phase: cspMove,
            position: vec2((previous.position.x.float64 + dx * t).float32,
              (previous.position.y.float64 + dy * t).float32),
            pressure: previous.pressure + (sample.pressure - previous.pressure) * t.float32,
            timestamp: previous.timestamp + elapsed div count * step + elapsed mod count * step div count)
        yield CanvasStrokeSample(phase: phase, position: position,
          pressure: pressure, timestamp: endpointTime)
