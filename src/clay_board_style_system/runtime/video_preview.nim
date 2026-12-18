## UI-thread destination for a camera, decoder or application-owned RGBA source.
## Mount the dedicated Canvas once. Same-size frames reuse its display list.
import ../core/[dirty_domain, raster_surface]
import ./[canvas, render_surface, ui_root]

type
  VideoPreview* = ref object
    content: Canvas2D
    current: RasterSurface
    timeNs: uint64
    serial: uint64

proc newVideoPreview*(): VideoPreview =
  VideoPreview(content: newCanvas2D())

proc canvas*(preview: VideoPreview): Canvas2D = preview.content
proc surface*(preview: VideoPreview): RasterSurface = preview.current
proc timestampNs*(preview: VideoPreview): uint64 = preview.timeNs
proc frameNumber*(preview: VideoPreview): uint64 = preview.serial

proc submitRgba*(preview: VideoPreview; width, height: int;
                 pixels: openArray[uint8]; timestampNs: uint64;
                 stride = 0) =
  ## Copy straight-alpha RGBA8 rows before the producer releases its buffer.
  ## A failed resize or invalid frame preserves the last published frame.
  let resize = preview.current.isNil or preview.current.width != width or
    preview.current.height != height
  let surface = if resize: newRasterSurface(width, height) else: preview.current
  surface.replacePixels(pixels, stride)
  surface.publish()
  if resize:
    preview.content.clear()
    preview.content.drawRasterSurfaceToContent(surface)
    preview.current = surface
  else:
    discard preview.content.noteRasterUpdate(surface)
  preview.timeNs = timestampNs
  inc preview.serial

proc present*(preview: VideoPreview; handle: CanvasHandle): bool {.discardable.} =
  ## Notify a mounted view after submitting or clearing a frame. Multiple
  ## views can share one preview. Skip unrelated or already current views.
  if not handle.valid or handle.canvas != preview.content: return false
  let root = handle.node.root
  if not root.surfaces.updateSurface(handle.surface, preview.content.revision):
    return false
  root.invalidate(handle.node.id, {ddPaint})
  true

proc clear*(preview: VideoPreview) =
  ## Drop the displayed image. A caller retaining the surface still owns it.
  preview.content.clear()
  preview.current = nil
  preview.timeNs = 0
  preview.serial = 0
