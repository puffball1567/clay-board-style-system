# Camera and video input

The [preview demo](../examples/camera_preview.nim) generates moving color
bars by default. It opens a window without opening a physical device.
After setting up the SDL3 runtime, run `nimble cameraPreview` from the
repository. To request a camera, run `nimcache/camera_preview --camera`
from a terminal with the same runtime library path. Select a listed
number or press Enter to cancel. Escape closes the preview.

## Display frames in a form

```nim
import clay_board_style_system
import clay_board_style_system/runtime/video_preview

let ui = initUiRoot()
let preview = newVideoPreview()
let host = ui.canvas(preview.canvas, uiStyle([width(640), height(360)]))

# In the UI loop after the first layout and surface mount
proc receive(width, height, pitch: int; rgba: openArray[uint8]; timeNs: uint64) =
  preview.submitRgba(width, height, rgba, timeNs, pitch)
  preview.present(host)
```

The source supplies straight-alpha RGBA8 rows in sRGB. A zero pitch means
tightly packed rows. The preview copies them before returning. Padded rows
are supported. Frame submission does not retain the source pointer. Invalid
input raises `ValueError` and preserves the last displayed frame.

The dedicated Canvas fills its content rectangle. Give it the source aspect
ratio or place it in a letterboxed container. Normal Canvas clipping,
transforms, opacity and input apply. Use a sibling layer for controls or
overlays. `present` marks only this mounted Canvas for paint. A repeated
call without a new revision returns false.

`preview.surface` is nil until the first frame. Same-size frames publish a
new raster revision. A size change replaces the raster, so rebuild any
GPU texture binding that references the previous surface. The source
timestamp and frame count are available through `timestampNs` and
`frameNumber`. Call `preview.clear()` followed by `preview.present(host)`
to remove the last image. Existing references to older frames remain
owned by their holders.

## Connect a camera

Import `clay_board_style_system/backends/sdl3/camera_input` for SDL3 or
`clay_board_style_system/runtime/camera` for a custom `CameraProvider`.
Neither import starts capture. Use one session per active camera.

1. Create a session with `newSdl3CameraInput()`. Keep SDL running until
   `input.close()` returns. Use `defer` to close the session before closing
   the renderer.
2. Show `input.devices()` to the user. Query `input.formats(id)` for the
   selected device. Use IDs from the current enumeration.
3. After an explicit choice, call `input.start(id, 640, 360, 30, 1)`.
   The last two numbers specify a requested rational frame rate. SDL
   supplies RGBA32 frames. Read `activeFormat()` once permission is granted
   for the actual output format and frame rate.
4. Pump SDL events normally and call `input.pollFrame(preview)` on the UI
   thread at a bounded interval. On true, present the updated Canvas.
   On false, inspect `input.status`. A pending permission prompt or an
   interval with no frame leaves the preview unchanged.
5. Handle `csDenied` and `csDisconnected` explicitly. Both release the
   capture handle. Clear the preview if the image should no longer be
   shown. Device removal is checked at most twice per second while polling.
   A new capture requires another explicit start. Use `stop()` to release
   an active camera before switching devices.

Device errors raise `CameraError`. A provider must clean up on a failed
start and release resources in its stop and close callbacks. The host
controls user consent, recording, persistence and upload.

The native tests cover empty enumeration with the SDL dummy driver and
borrowed RGBA surfaces with padded rows. A deterministic provider exercises
permission changes and device loss. Real hardware and OS permission dialogs
require separate validation.
