import std/[options, os, unittest]
import clay_board_style_system/backends/sdl3/camera_input
import clay_board_style_system/core/raster_surface
import clay_board_style_system/vendor/sdl3

# Never use a physical camera in automated tests.
putEnv("SDL_CAMERA_DRIVER", "dummy")

suite "SDL3 camera input":
  test "dummy discovery, open failure and idempotent shutdown":
    let input = newSdl3CameraInput()
    defer: input.close()
    require $SDL3.getCurrentCameraDriver() == "dummy"
    check input.status == csIdle
    check not input.pollFrame(newVideoPreview())
    check input.devices().len == 0
    check input.activeFormat.isNone
    expect CameraError: input.start(1)
    check input.status == csIdle
    input.close()
    check input.status == csClosed
    expect CameraError: input.start(1)

  test "borrowed SDL rows survive source destruction and skip row padding":
    let preview = newVideoPreview()
    var data = [1'u8, 2, 3, 255, 0, 0, 0, 0, 4, 5, 6, 255, 0, 0, 0, 0]
    let surface = cast[ptr SDL_Surface](SDL3.createSurfaceFrom(
      1, 2, SDL_PIXELFORMAT_RGBA32, addr data[0], 8))
    require not surface.isNil
    preview.submitSdl3Frame(surface, 42)
    SDL3.destroySurface(surface)
    data[0] = 9
    check preview.timestampNs == 42
    check preview.surface.pixels == @[1'u8, 2, 3, 255, 4, 5, 6, 255]
    let rgb = cast[ptr SDL_Surface](SDL3.createSurface(1, 1, SDL_PIXELFORMAT_RGB24))
    require not rgb.isNil
    defer: SDL3.destroySurface(rgb)
    expect CameraError: preview.submitSdl3Frame(rgb, 43)
    check preview.frameNumber == 1

SDL3.quit()
resetOutputFormatters()
