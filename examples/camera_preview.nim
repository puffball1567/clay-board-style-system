## Default to an animated in-memory test pattern. Pass --camera and choose
## a listed device to request access. Escape always closes the preview.
import std/[monotimes, os, strutils, times]
import clay_board_style_system
import clay_board_style_system/backends/sdl3/[camera_input, renderer]

proc pattern(preview: VideoPreview; pixels: var seq[uint8]; elapsedMs: int64) =
  const
    w = 320
    h = 180
    bars = [0xede8dc, 0xf5cb54, 0x6aded8, 0x45bd77, 0xdf86cb, 0xf86755, 0x456ab5]
  pixels.setLen(w * h * 4)
  let scan = int((elapsedMs div 8) mod w)
  for y in 0 ..< h:
    for x in 0 ..< w:
      let color =
        if abs(x - scan) < 2: 0xffffff
        elif y < 135: bars[x * bars.len div w]
        elif y < 150: bars[bars.high - x * bars.len div w]
        else: (x * 255 div (w - 1)) * 0x010101
      let i = (y * w + x) * 4
      pixels[i] = uint8(color shr 16)
      pixels[i + 1] = uint8((color shr 8) and 255)
      pixels[i + 2] = uint8(color and 255)
      pixels[i + 3] = 255
  preview.submitRgba(w, h, pixels, elapsedMs.uint64 * 1_000_000)

proc run() =
  let args = commandLineParams()
  let live = args == @["--camera"]
  let smoke = args == @["--smoke"]
  if args.len > 0 and not live and not smoke:
    quit("Use --camera to select a device or run without arguments for color bars.")
  var renderer = initSdl3Renderer(
    if live: "CBSS | Camera preview" else: "CBSS | Video test pattern",
    800, 450)
  defer: renderer.close()
  var camera: CameraInput
  defer: camera.close()
  if live:
    camera = newSdl3CameraInput()
    let devices = camera.devices()
    if devices.len == 0:
      echo "No camera detected."
      return
    for i, device in devices:
      echo i + 1, "  ", device.name, "  ", device.facing
    stdout.write("Choose a camera number to start, or press Enter to cancel > ")
    stdout.flushFile()
    var line: string
    if not stdin.readLine(line) or line.len == 0: return
    let index = parseInt(line)
    if index notin 1 .. devices.len: return
    camera.start(devices[index - 1].id, 640, 360)
    if camera.status == csPending: echo "Waiting for camera permission."
  let preview = newVideoPreview()
  var pixels: seq[uint8]
  let start = getMonoTime()
  var next = 0'i64
  var dirty = true
  while true:
    let elapsed = (getMonoTime() - start).inMilliseconds
    if elapsed >= next:
      if live:
        if camera.pollFrame(preview): dirty = true
        if camera.status in {csDisconnected, csDenied}:
          echo camera.status
          return
      else:
        preview.pattern(pixels, elapsed)
        dirty = true
      next = elapsed + (if live: 16 else: 33)
    if dirty:
      let window = renderer.windowSize()
      let scale = min(window.w / 16, window.h / 9)
      let bounds = rect((window.w - scale * 16) / 2, (window.h - scale * 9) / 2,
        scale * 16, scale * 9)
      renderer.render(preview.canvas.paintCommands(NodeId(1), bounds), rgb(0, 0, 0))
      dirty = false
      if smoke and preview.frameNumber >= 3: return
    var event: Sdl3Event
    let wait = max(0'i64, next - (getMonoTime() - start).inMilliseconds)
    if renderer.waitEventTimeout(event, wait.int):
      case event.kind
      of sekQuit: return
      of sekKeyDown:
        if event.key == "Escape": return
      of sekExpose, sekResize: dirty = true
      else: discard

when isMainModule: run()
