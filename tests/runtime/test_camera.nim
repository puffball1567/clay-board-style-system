import std/[options, unittest]
import clay_board_style_system
import clay_board_style_system/runtime/camera
import clay_board_style_system/testing/test_driver

type FakeCamera = ref object
  permission: CameraStatus
  frames, starts, stops, closes: int
  failStatus: bool
  format: CameraFormat

proc session(fake: FakeCamera): CameraInput =
  proc start(id: CameraId; w, h, n, d: int) =
    doAssert id == 7
    inc fake.starts
    fake.format = CameraFormat(width: w, height: h, fpsNumerator: n,
      fpsDenominator: d, pixelFormat: "RGBA8")
  proc status(): CameraStatus =
    if fake.failStatus: raise newException(CameraError, "test status failure")
    fake.permission
  proc poll(preview: VideoPreview): bool =
    if fake.frames == 0: return false
    dec fake.frames
    let pixels = [12'u8, 34, 56, 255]
    preview.submitRgba(1, 1, pixels, 12)
    true
  newCameraInput(CameraProvider(
    devices: proc(): seq[CameraDevice] = @[CameraDevice(id: 7, name: "test")],
    formats: proc(id: CameraId): seq[CameraFormat] = @[fake.format],
    start: start, status: status, activeFormat: proc(): CameraFormat = fake.format,
    poll: poll, stop: (proc() = inc fake.stops),
    close: (proc() = inc fake.closes)))

suite "camera and video previews":
  test "permission gates frames, disconnection releases once and never auto-restarts":
    let fake = FakeCamera(permission: csPending, frames: 1)
    let input = fake.session()
    defer: input.close()
    let preview = newVideoPreview()
    check input.devices()[0].id == 7
    check fake.starts == 0
    for invalid in [0, -1, int.high]:
      expect ValueError: input.start(7, width = invalid)
    expect ValueError: input.start(7, fpsDenominator = 0)
    check fake.starts == 0
    input.start(7, 1, 1, 30000, 1001)
    check input.activeFormat.isNone
    check not input.pollFrame(preview)
    check fake.frames == 1
    expect CameraError: input.start(7)
    fake.permission = csReady
    check input.pollFrame(preview)
    check input.activeFormat.get.fpsDenominator == 1001
    check not input.pollFrame(preview)
    check preview.frameNumber == 1
    fake.permission = csDisconnected
    check not input.pollFrame(preview)
    check input.status == csDisconnected
    fake.permission = csReady
    check not input.pollFrame(preview)
    check fake.starts == 1 and fake.stops == 1
    fake.permission = csDenied
    input.start(7)
    check input.status == csDenied
    check fake.stops == 2
    input.close()
    input.close()
    check fake.stops == 2 and fake.closes == 1
    expect CameraError: discard input.devices()

  test "status failure after start releases the opened source":
    let fake = FakeCamera(failStatus: true)
    let input = fake.session()
    defer: input.close()
    expect CameraError: input.start(7)
    check fake.starts == 1 and fake.stops == 1
    check input.status == csIdle
    fake.failStatus = false
    fake.permission = csReady
    input.start(7)
    input.close()
    check fake.stops == 2 and fake.closes == 1

  test "same-size frames reuse storage identity, resize is atomic and clear removes video":
    let ui = initUiRoot()
    let preview = newVideoPreview()
    let scene = ui.canvas(preview.canvas, uiStyle([width(80), height(60)]))
    let other = ui.canvas(newCanvas2D(), uiStyle([width(20), height(20)]))
    let driver = initCbssTestDriver(ui, size(160, 120))
    preview.submitRgba(1, 1, [12'u8, 34, 56, 255], 1)
    check not preview.present(other)
    check preview.present(scene)
    check not preview.present(scene)
    let damage = ui.consumeInvalidation()
    check damage.domains == {ddPaint}
    check damage.roots == @[scene.node.nodeId]
    let original = preview.surface
    let revision = preview.canvas.revision
    preview.submitRgba(1, 1, [1'u8, 2, 3, 255], 2)
    check preview.canvas.revision > revision
    check preview.surface == original
    check original.pixels[0] == 1
    expect ValueError: preview.submitRgba(2, 1, [0'u8], 3)
    check preview.timestampNs == 2 and preview.frameNumber == 2
    check preview.surface == original
    preview.submitRgba(2, 1, [1'u8, 2, 3, 255, 4, 5, 6, 255], 4)
    check preview.surface != original
    driver.refresh()
    var draws = 0
    for item in driver.paintCommands:
      if item.kind == pcDrawRasterSurface:
        inc draws
        check item.owner == some(scene.node.nodeId)
        check item.rasterSurface == preview.surface
        check item.rasterRect.w == 80 and item.rasterRect.h == 60
    check draws == 1
    preview.clear()
    check preview.surface.isNil
    check preview.present(scene)
    driver.refresh()
    for item in driver.paintCommands: check item.kind != pcDrawRasterSurface

resetOutputFormatters()
