## Canvas-local viewport, input conversion and drawing for orthogonal maps.
import std/[math, options]

import ../core/geometry
import ./[canvas, frame_scheduler, tiled_map]

const maxTiledVisibleCells* = 65_536

type
  TiledViewport* = object
    bounds: Rect
    origin: Vec2
    zoom: float32

  TiledDrawResult* = object
    drawnTiles*: int
    nextFrameInMs*: Option[int64]

  Grid = object
    left, top, stepX, stepY: float64
    x0, x1, y0, y1: int

proc tiledViewport*(bounds: Rect; origin = Vec2(); zoom = 1'f32): TiledViewport =
  ## Origin is measured in unscaled map pixels at the viewport's top left.
  for value in [bounds.x, bounds.y, bounds.w, bounds.h, origin.x, origin.y, zoom]:
    if value.classify in {fcNan, fcInf, fcNegInf}:
      raise newException(ValueError, "non-finite Tiled viewport")
  if bounds.isEmpty or zoom <= 0:
    raise newException(ValueError, "Tiled viewport dimensions and zoom must be positive")
  TiledViewport(bounds: bounds, origin: origin, zoom: zoom)

proc grid(m: TiledMap; layer: TiledLayer; view: TiledViewport): Grid =
  let bounds = view.bounds
  let scale = view.zoom.float64
  if scale <= 0: raise newException(ValueError, "uninitialized Tiled viewport")
  result.stepX = m.tileWidth.float64 * scale
  result.stepY = m.tileHeight.float64 * scale
  result.left = bounds.x.float64 + (layer.offset.x.float64 - view.origin.x) * scale
  result.top = bounds.y.float64 + (layer.offset.y.float64 - view.origin.y) * scale
  const maxCanvasValue = 3.4028234663852886e38
  if abs(bounds.x.float64) + bounds.w + result.stepX > maxCanvasValue or
      abs(bounds.y.float64) + bounds.h + result.stepY > maxCanvasValue:
    raise newException(ValueError, "Tiled viewport exceeds Canvas coordinates")
  # Clamp before narrowing to an integer, including when panned far off the map.
  let x = (bounds.x.float64 - result.left) / result.stepX
  let y = (bounds.y.float64 - result.top) / result.stepY
  result.x0 = int(clamp(floor(x), 0.0, m.width.float64))
  result.y0 = int(clamp(floor(y), 0.0, m.height.float64))
  result.x1 = int(clamp(ceil(x + bounds.w / result.stepX), 0.0, m.width.float64))
  result.y1 = int(clamp(ceil(y + bounds.h / result.stepY), 0.0, m.height.float64))

proc cellAt*(m: TiledMap; layer: int; view: TiledViewport;
    point: Vec2): Option[tuple[column, row: int]] =
  ## Convert a Canvas-local position to a grid cell, including empty cells.
  let g = m.grid(m.layerAt(layer), view)
  if not view.bounds.contains(point): return
  let x = (point.x.float64 - g.left) / g.stepX
  let y = (point.y.float64 - g.top) / g.stepY
  if x >= 0 and x < m.width.float64 and y >= 0 and y < m.height.float64:
    return some((column: int(x), row: int(y)))

proc drawTile(canvas: Canvas2D; tile: TiledTile; dest: Rect; opacity: float32) =
  if tile.flips == {}:
    canvas.drawRasterSurface(tile.surface, dest, opacity, tile.sourceRegion)
    return
  # Tiled swaps the axes first. Swap the local rectangle as well to keep
  # non-square tiles inside the same destination after the transform.
  let sx = if tfHorizontal in tile.flips: -1'f32 else: 1'f32
  let sy = if tfVertical in tile.flips: -1'f32 else: 1'f32
  var transform = Affine2D(m11: sx, m22: sy, tx: dest.x, ty: dest.y)
  if sx < 0: transform.tx += dest.w
  if sy < 0: transform.ty += dest.h
  var local = rect(0, 0, dest.w, dest.h)
  if tfDiagonal in tile.flips:
    swap(transform.m11, transform.m21)
    swap(transform.m22, transform.m12)
    swap(local.w, local.h)
  canvas.save()
  canvas.transform(transform)
  canvas.drawRasterSurface(tile.surface, local, opacity, tile.sourceRegion)
  canvas.restore()

proc drawTiledMap*(canvas: Canvas2D; m: TiledMap; view: TiledViewport;
    elapsedMs = 0'i64): TiledDrawResult {.discardable.} =
  ## Append commands only for the visible part of the grid. Check the full
  ## viewport budget before mutating the caller's display list.
  if m.isNil or canvas.isNil or view.zoom <= 0 or elapsedMs < 0:
    raise newException(ValueError, "invalid Tiled drawing arguments")
  var grids = newSeq[Grid](m.layerCount)
  var remaining = maxTiledVisibleCells
  for index in 0 ..< m.layerCount:
    let layer = m.layerAt(index)
    if not layer.visible or layer.opacity == 0: continue
    let g = m.grid(layer, view)
    remaining -= (g.x1 - g.x0) * (g.y1 - g.y0)
    if remaining < 0:
      raise newException(ValueError, "Tiled viewport exceeds visible cell budget")
    grids[index] = g

  for index, g in grids:
    if g.x0 >= g.x1 or g.y0 >= g.y1: continue
    let opacity = m.layerAt(index).opacity
    for row in g.y0 ..< g.y1:
      for column in g.x0 ..< g.x1:
        let cell = m.tileAt(index, column, row, elapsedMs)
        if cell.isNone: continue
        let tile = cell.get
        if result.drawnTiles == 0: canvas.pushClip(view.bounds)
        let dest = rect(float32(g.left + column.float64 * g.stepX),
          float32(g.top + row.float64 * g.stepY), g.stepX.float32, g.stepY.float32)
        canvas.drawTile(tile, dest, opacity)
        inc result.drawnTiles
        if tile.nextFrameInMs.isSome and (result.nextFrameInMs.isNone or
            tile.nextFrameInMs.get < result.nextFrameInMs.get):
          result.nextFrameInMs = tile.nextFrameInMs
  if result.drawnTiles > 0: canvas.popClip()

proc requestNextFrame*(draw: TiledDrawResult; scheduler: var FrameScheduler;
    nowSeconds: float64) =
  ## Static and fully clipped maps contribute no wake-up.
  if draw.nextFrameInMs.isSome:
    scheduler.requestDeadline(nowSeconds + draw.nextFrameInMs.get.float64 / 1000.0)
