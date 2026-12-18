## A pixel-aligned tile window. Map coordinates keep the same physical slot
## while scrolling, including when the visible range wraps on both axes.
import std/math
import ../core/[geometry, raster_surface]
import ./[canvas, tiled_map_layout]

type
  TiledLayerBuffer* = ref object
    surface*: RasterSurface
    anchorX, anchorY, columns, rows, cellW, cellH: int
    occupied: seq[bool]

proc newTiledLayerBuffer*(g: TiledGrid): TiledLayerBuffer =
  let cols = g.x1 - g.x0
  let rows = g.y1 - g.y0
  let w = int(g.stepX)
  let h = int(g.stepY)
  TiledLayerBuffer(surface: newRasterSurface(cols * w, rows * h),
    anchorX: g.x0, anchorY: g.y0, columns: cols, rows: rows, cellW: w, cellH: h,
    occupied: newSeq[bool](cols * rows))

proc canKeep*(buffer: TiledLayerBuffer; g: TiledGrid; spare: var int): bool =
  if buffer.isNil: return false
  let cols = g.x1 - g.x0
  let rows = g.y1 - g.y0
  # A partly visible edge may come and go on alternate frames. Keep at most
  # one extra row and column, within the budget left after all visible grids.
  if cols notin buffer.columns - 1 .. buffer.columns or
      rows notin buffer.rows - 1 .. buffer.rows: return false
  let extra = (buffer.columns * buffer.rows - cols * rows) *
    buffer.cellW * buffer.cellH * RasterBytesPerPixel
  if extra > spare: return false
  spare -= extra
  true

proc slot(buffer: TiledLayerBuffer; column, row: int): RasterRegion =
  rasterRegion(floorMod(column - buffer.anchorX, buffer.columns) * buffer.cellW,
    floorMod(row - buffer.anchorY, buffer.rows) * buffer.cellH,
    buffer.cellW, buffer.cellH)

proc index(buffer: TiledLayerBuffer; r: RasterRegion): int =
  (r.y div buffer.cellH) * buffer.columns + r.x div buffer.cellW

proc writeSlot*(buffer: TiledLayerBuffer; column, row: int): RasterRegion =
  result = buffer.slot(column, row)
  buffer.occupied[buffer.index(result)] = true

proc clearSlot*(buffer: TiledLayerBuffer; column, row: int;
    transparent: var seq[uint8]): bool =
  let region = buffer.slot(column, row)
  let i = buffer.index(region)
  if not buffer.occupied[i]: return false
  if transparent.len == 0:
    transparent.setLen(buffer.cellW * buffer.cellH * RasterBytesPerPixel)
  buffer.surface.updateRegion(region, transparent)
  buffer.occupied[i] = false
  true

proc copySlot*(buffer, previous: TiledLayerBuffer; column, row: int) =
  let src = previous.slot(column, row)
  let stride = previous.surface.width * RasterBytesPerPixel
  let start = src.y * stride + src.x * RasterBytesPerPixel
  let bytes {.cursor.} = previous.surface.pixels
  buffer.surface.updateRegion(buffer.writeSlot(column, row),
    bytes.toOpenArray(start, bytes.high), stride)

iterator spans(start, length, capacity: int): tuple[offset, source, size: int] =
  let first = min(length, capacity - start)
  yield (0, start, first)
  if first < length: yield (first, 0, length - first)

proc drawLayer*(buffer: TiledLayerBuffer; canvas: Canvas2D; g: TiledGrid;
    bounds: Rect; opacity: float32) =
  # A wrapped rectangle is at most four contiguous source rectangles.
  let first = g.destination(g.x0, g.y0)
  let start = buffer.slot(g.x0, g.y0)
  let width = (g.x1 - g.x0) * buffer.cellW
  let height = (g.y1 - g.y0) * buffer.cellH
  for y in spans(start.y, height, buffer.surface.height):
    for x in spans(start.x, width, buffer.surface.width):
      let area = rect(first.x + x.offset.float32, first.y + y.offset.float32,
        x.size.float32, y.size.float32)
      let dest = area.intersection(bounds)
      if dest.isEmpty: continue
      let crop = rasterRegion(x.source + int(dest.x - area.x),
        y.source + int(dest.y - area.y), int(dest.w), int(dest.h))
      canvas.drawRasterSurface(buffer.surface, dest, opacity, crop)
