## Draw orthogonal maps directly on a Canvas.
import std/options

import ../core/geometry
import ./[canvas, frame_scheduler, tiled_map, tiled_map_layout]

export tiled_map_layout except TiledGrid, visibleGrid, visibleGrids, destination

type
  TiledDrawResult* = object
    drawnTiles*: int
    nextFrameInMs*: Option[int64]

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
  if canvas.isNil or elapsedMs < 0:
    raise newException(ValueError, "invalid Tiled drawing arguments")
  let grids = m.visibleGrids(view)
  for index, g in grids:
    if g.x0 >= g.x1 or g.y0 >= g.y1: continue
    let opacity = m.layerAt(index).opacity
    for row in g.y0 ..< g.y1:
      for column in g.x0 ..< g.x1:
        let cell = m.tileAt(index, column, row, elapsedMs)
        if cell.isNone: continue
        let tile = cell.get
        if result.drawnTiles == 0: canvas.pushClip(view.bounds)
        canvas.drawTile(tile, g.destination(column, row), opacity)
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
