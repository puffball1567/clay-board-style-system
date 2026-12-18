## Camera session shared by native and application-defined video sources.
## Providers own their capture resources. The host runs all calls on the UI thread.
import std/options
import ../core/raster_surface
import ./video_preview

export video_preview

type
  CameraId* = uint32
  CameraFacing* = enum
    cfUnknown, cfFront, cfBack
  CameraFormat* = object
    width*, height*: int
    fpsNumerator*, fpsDenominator*: int
    pixelFormat*: string
  CameraDevice* = object
    id*: CameraId
    name*: string
    facing*: CameraFacing
  CameraStatus* = enum
    csIdle, csPending, csReady, csDenied, csDisconnected, csClosed
  CameraError* = object of CatchableError
  CameraProvider* = object
    devices*: proc(): seq[CameraDevice]
    formats*: proc(id: CameraId): seq[CameraFormat]
    start*: proc(id: CameraId; width, height, fpsNumerator, fpsDenominator: int)
    status*: proc(): CameraStatus
    activeFormat*: proc(): CameraFormat
    poll*: proc(preview: VideoPreview): bool
    stop*: proc()
    close*: proc()
  CameraInput* = ref object
    provider: CameraProvider
    state: CameraStatus

proc newCameraInput*(provider: CameraProvider): CameraInput =
  if provider.devices.isNil or provider.formats.isNil or provider.start.isNil or
      provider.status.isNil or provider.activeFormat.isNil or provider.poll.isNil or
      provider.stop.isNil or provider.close.isNil:
    raise newException(ValueError, "Incomplete camera provider")
  CameraInput(provider: provider)

proc status*(input: CameraInput): CameraStatus =
  if input.isNil: csClosed else: input.state

proc requireOpen(input: CameraInput) =
  if input.status == csClosed:
    raise newException(CameraError, "Camera input is closed")

proc devices*(input: CameraInput): seq[CameraDevice] =
  input.requireOpen()
  input.provider.devices()

proc formats*(input: CameraInput; id: CameraId): seq[CameraFormat] =
  input.requireOpen()
  input.provider.formats(id)

proc stop*(input: CameraInput) =
  if input.status == csClosed: return
  let active = input.state in {csPending, csReady}
  input.state = csIdle
  if active: input.provider.stop()

proc close*(input: CameraInput) =
  if input.status == csClosed: return
  try:
    input.stop()
  finally:
    input.state = csClosed
    let provider = move(input.provider)
    provider.close()

proc refreshStatus*(input: CameraInput): CameraStatus =
  if input.status notin {csPending, csReady}: return input.status
  let next = input.provider.status()
  case next
  of csReady, csPending:
    input.state = next
  of csDenied, csDisconnected:
    input.state = next
    input.provider.stop()
  else:
    raise newException(CameraError, "Invalid status from active camera provider")
  input.state

proc start*(input: CameraInput; id: CameraId;
            width = 640; height = 480; fpsNumerator = 30; fpsDenominator = 1) =
  input.requireOpen()
  if input.state in {csPending, csReady}:
    raise newException(CameraError, "Stop the active camera before switching devices")
  if id == 0 or width <= 0 or height <= 0 or
      width > DefaultMaxRasterSurfaceBytes div 4 div height or
      fpsNumerator notin 1 .. int32.high.int or fpsDenominator notin 1 .. int32.high.int:
    raise newException(ValueError, "Invalid camera ID, frame size or frame rate")
  input.provider.start(id, width, height, fpsNumerator, fpsDenominator)
  input.state = csPending
  try:
    discard input.refreshStatus()
  except CatchableError:
    input.stop()
    raise

proc activeFormat*(input: CameraInput): Option[CameraFormat] =
  if input.status == csReady: result = some(input.provider.activeFormat())

proc pollFrame*(input: CameraInput; preview: VideoPreview): bool =
  ## False means no new frame. Inspect status for permission or device loss.
  if preview.isNil: raise newException(ValueError, "Video preview is required")
  input.refreshStatus() == csReady and input.provider.poll(preview)
