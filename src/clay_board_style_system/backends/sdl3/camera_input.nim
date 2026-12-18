## Explicit, nonblocking SDL3 camera access. Close before the SDL renderer.
import ../../core/raster_surface
import ../../runtime/camera
import ../../vendor/sdl3
import ./config

export camera

when sdl3CompileFlags.len > 0:
  {.passC: sdl3CompileFlags.}
{.passL: sdl3LinkFlags.}

const initCamera = SDL_InitFlags(0x00010000)

type NativeCamera = ref object
  device: pointer
  selected: CameraId
  nextDeviceCheck: uint64

proc cameraError(action: string): ref CameraError =
  newException(CameraError, action & ": " & $SDL3.getError())

proc devices(): seq[CameraDevice] =
  var count: cint
  let ids = cast[ptr UncheckedArray[SDL_CameraID]](SDL3.getCameras(addr count))
  if ids.isNil: raise cameraError("Cannot enumerate cameras")
  defer: SDL3.free(ids)
  for i in 0 ..< count:
    let id = ids[i]
    let name = SDL3.getCameraName(id)
    if name.isNil: continue
    let facing = case SDL3.getCameraPosition(id)
      of SDL_CameraPosition.SDL_CAMERA_POSITION_FRONT_FACING: cfFront
      of SDL_CameraPosition.SDL_CAMERA_POSITION_BACK_FACING: cfBack
      else: cfUnknown
    result.add CameraDevice(id: id, name: $name, facing: facing)

proc describe(spec: SDL_CameraSpec): CameraFormat =
  CameraFormat(width: spec.width.int, height: spec.height.int,
    fpsNumerator: spec.framerate_numerator.int,
    fpsDenominator: spec.framerate_denominator.int,
    pixelFormat: $SDL3.getPixelFormatName(spec.format))

proc formats(id: CameraId): seq[CameraFormat] =
  var count: cint
  let specs = cast[ptr UncheckedArray[ptr SDL_CameraSpec]](
    SDL3.getCameraSupportedFormats(id, addr count))
  if specs.isNil: raise cameraError("Cannot enumerate camera formats")
  defer: SDL3.free(specs)
  for i in 0 ..< count:
    result.add describe(specs[i][])

proc readStatus(input: NativeCamera): CameraStatus =
  ## SDL can supply blank frames after unplug. Check the live device list
  ## periodically without consuming events belonging to the window host.
  let now = SDL3.getTicksNS()
  if now >= input.nextDeviceCheck:
    var found = false
    for device in devices():
      if device.id == input.selected: found = true
    if not found: return csDisconnected
    input.nextDeviceCheck = now + 500_000_000'u64
  case SDL3.getCameraPermissionState(input.device)
  of SDL_CameraPermissionState.SDL_CAMERA_PERMISSION_STATE_APPROVED:
    csReady
  of SDL_CameraPermissionState.SDL_CAMERA_PERMISSION_STATE_DENIED:
    csDenied
  else:
    csPending

proc start(input: NativeCamera; id: CameraId;
           width, height, fpsNumerator, fpsDenominator: int) =
  var spec = SDL_CameraSpec(format: SDL_PIXELFORMAT_RGBA32,
    colorspace: SDL_COLORSPACE_SRGB, width: width.cint, height: height.cint,
    framerate_numerator: fpsNumerator.cint, framerate_denominator: fpsDenominator.cint)
  input.device = SDL3.openCamera(id, addr spec)
  if input.device.isNil: raise cameraError("Cannot open camera")
  input.selected = id
  input.nextDeviceCheck = 0

proc readFormat(input: NativeCamera): CameraFormat =
  var spec: SDL_CameraSpec
  if not SDL3.getCameraFormat(input.device, addr spec):
    raise cameraError("Cannot read camera format")
  describe(spec)

proc submitSdl3Frame*(preview: VideoPreview; frame: ptr SDL_Surface; timestamp: uint64) =
  ## The caller retains ownership of the borrowed SDL RGBA32 surface.
  if frame.isNil or preview.isNil:
    raise newException(CameraError, "Missing SDL camera frame or destination")
  if not SDL3.lockSurface(frame): raise cameraError("Cannot lock SDL camera frame")
  defer: SDL3.unlockSurface(frame)
  let w = frame.w.int
  let h = frame.h.int
  let pitch = frame.pitch.int
  if frame.format != SDL_PIXELFORMAT_RGBA32 or frame.pixels.isNil or
      w <= 0 or h <= 0 or w > DefaultMaxRasterSurfaceBytes div 4 div h or
      pitch < w * 4 or pitch > int.high div h:
    raise newException(CameraError, "Invalid SDL camera frame")
  let pixels = cast[ptr UncheckedArray[uint8]](frame.pixels)
  preview.submitRgba(w, h, pixels.toOpenArray(0, (h - 1) * pitch + w * 4 - 1),
    timestamp, pitch)

proc poll(input: NativeCamera; preview: VideoPreview): bool =
  discard SDL3.clearError()
  var timestamp: uint64
  let frame = cast[ptr SDL_Surface](SDL3.acquireCameraFrame(input.device, addr timestamp))
  if frame.isNil:
    if SDL3.getError()[0] != '\0': raise cameraError("Cannot acquire camera frame")
    return false
  defer: SDL3.releaseCameraFrame(input.device, frame)
  preview.submitSdl3Frame(frame, timestamp)
  true

proc newSdl3CameraInput*(): CameraInput =
  ## Initialize device discovery only. No camera opens until start().
  if not SDL3.initSubSystem(initCamera):
    raise cameraError("Cannot initialize camera discovery")
  let native = NativeCamera()
  newCameraInput(CameraProvider(
    devices: devices,
    formats: formats,
    start: proc(id: CameraId; width, height, fpsNumerator, fpsDenominator: int) =
      native.start(id, width, height, fpsNumerator, fpsDenominator),
    status: proc(): CameraStatus = native.readStatus(),
    activeFormat: proc(): CameraFormat = native.readFormat(),
    poll: proc(preview: VideoPreview): bool = native.poll(preview),
    stop: proc() =
      SDL3.closeCamera(native.device)
      native.device = nil,
    close: proc() = SDL3.quitSubSystem(initCamera)
  ))
