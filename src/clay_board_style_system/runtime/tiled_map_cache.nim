## Optional retained tile layers. Use a separate cache for each simultaneous view.
import std/[math, options, tables]

import ../core/[geometry, raster_surface]
import ./[canvas, tiled_map, tiled_map_canvas, tiled_map_layout]

const defaultTiledCacheBytes* = 64 * 1024 * 1024

type
  CachedCell = object
    column, row: int
    flips: set[TiledFlip]
    source: RasterRegion

  AtlasUse = object
    surface: RasterSurface
    revision: uint64
    fixed, animated: seq[CachedCell]

  LayerCache = ref object
    grid: TiledGrid
    atlases: Table[uint64, AtlasUse]
    pixels: RasterSurface
    count: int

  TiledCacheStats* = object
    cachedLayers*, updatedTiles*, pixelBytes*: int
    usedDirectDrawing*: bool

  TiledMapCache* = ref object
    map: TiledMap
    layers: seq[LayerCache]
    maxBytes: int
    last: TiledCacheStats

proc newTiledMapCache*(m: TiledMap; maxBytes = defaultTiledCacheBytes): TiledMapCache =
  ## The budget covers retained RGBA pixels across all layers.
  if m.isNil or maxBytes <= 0 or maxBytes > DefaultMaxRasterSurfaceBytes:
    raise newException(ValueError, "invalid Tiled map or cache budget")
  TiledMapCache(map: m, layers: newSeq[LayerCache](m.layerCount), maxBytes: maxBytes)

proc stats*(cache: TiledMapCache): TiledCacheStats = cache.last

proc empty(g: TiledGrid): bool =
  g.x0 >= g.x1 or g.y0 >= g.y1

proc fits(grids: openArray[TiledGrid]; view: TiledViewport; budget: int): bool =
  # Keep cell boundaries exact. Fractional placements use normal Canvas sampling.
  let b = view.bounds
  const exactLimit = 8_388_608.0
  for v in [b.x, b.y, b.w, b.h]:
    if abs(v) > exactLimit or floor(v) != v: return false
  var remaining = budget
  for g in grids:
    if g.empty: continue
    let x = g.left + g.x0.float64 * g.stepX
    let y = g.top + g.y0.float64 * g.stepY
    for v in [x, y, g.stepX, g.stepY]:
      if abs(v) > exactLimit or floor(v) != v: return false
    let w = (g.x1 - g.x0).int64 * int64(g.stepX)
    let h = (g.y1 - g.y0).int64 * int64(g.stepY)
    if w > remaining.int64 div RasterBytesPerPixel div h: return false
    remaining -= int(w * h * RasterBytesPerPixel)
  true

proc matches(layer: LayerCache; g: TiledGrid): bool =
  if layer.isNil: return false
  let old = layer.grid
  # Panning within the same tile range only changes the final crop.
  old.x0 == g.x0 and old.x1 == g.x1 and old.y0 == g.y0 and old.y1 == g.y1 and
    old.stepX == g.stepX and old.stepY == g.stepY

proc buildLayer(m: TiledMap; index: int; g: TiledGrid): LayerCache =
  result = LayerCache(grid: g)
  for row in g.y0 ..< g.y1:
    for column in g.x0 ..< g.x1:
      let value = m.tileAt(index, column, row)
      if value.isNone: continue
      let tile = value.get
      let cell = CachedCell(column: column, row: row, flips: tile.flips,
        source: tile.sourceRegion)
      let id = tile.surface.id
      if id notin result.atlases:
        result.atlases[id] = AtlasUse(surface: tile.surface)
      if tile.nextFrameInMs.isSome:
        result.atlases[id].animated.add cell
      else:
        result.atlases[id].fixed.add cell
      inc result.count
  if result.count > 0:
    result.pixels = newRasterSurface((g.x1 - g.x0) * int(g.stepX),
      (g.y1 - g.y0) * int(g.stepY))

proc intersects(region: RasterRegion; changes: openArray[RasterRegion]): bool =
  for other in changes:
    if region.x < other.x + other.width and other.x < region.x + region.width and
        region.y < other.y + other.height and other.y < region.y + region.height:
      return true

proc patch(layer: LayerCache; atlas: RasterSurface; cell: CachedCell;
    scratch: var seq[uint8]) =
  let g = layer.grid
  let w = int(g.stepX)
  let h = int(g.stepY)
  let dest = rasterRegion((cell.column - g.x0) * w, (cell.row - g.y0) * h, w, h)
  let src = cell.source
  if cell.flips == {} and w == src.width and h == src.height:
    let start = (src.y * atlas.width + src.x) * RasterBytesPerPixel
    layer.pixels.updateRegion(dest, atlas.pixels.toOpenArray(start, atlas.pixels.high),
      atlas.width * RasterBytesPerPixel)
    return

  # Sample pixel centers using the inverse of the Canvas flip transform.
  scratch.setLen(w * h * RasterBytesPerPixel)
  for y in 0 ..< h:
    let dy = if tfVertical in cell.flips: h - 1 - y else: y
    for x in 0 ..< w:
      let dx = if tfHorizontal in cell.flips: w - 1 - x else: x
      var u = (dx.float32 + 0.5'f32) / w.float32
      var v = (dy.float32 + 0.5'f32) / h.float32
      if tfDiagonal in cell.flips: swap(u, v)
      let sx = src.x + min(src.width - 1, int(u * src.width.float32))
      let sy = src.y + min(src.height - 1, int(v * src.height.float32))
      let offset = (sy * atlas.width + sx) * RasterBytesPerPixel
      copyMem(addr scratch[(y * w + x) * RasterBytesPerPixel],
        unsafeAddr atlas.pixels[offset], RasterBytesPerPixel)
  layer.pixels.updateRegion(dest, scratch)

proc refresh(layer: LayerCache; m: TiledMap; index: int; elapsedMs: int64;
    draw: var TiledDrawResult): int =
  var changes: seq[RasterRegion]
  var scratch: seq[uint8]
  for atlas in layer.atlases.mvalues:
    let surface = atlas.surface
    let full = not surface.collectDirtyRegionsSince(atlas.revision, changes)
    if full or changes.len > 0:
      for cell in atlas.fixed:
        if full or cell.source.intersects(changes):
          layer.patch(surface, cell, scratch)
          inc result
    for cell in atlas.animated.mitems:
      let tile = m.tileAt(index, cell.column, cell.row, elapsedMs).get
      if full or tile.sourceRegion != cell.source or cell.source.intersects(changes):
        cell.source = tile.sourceRegion
        layer.patch(surface, cell, scratch)
        inc result
      if draw.nextFrameInMs.isNone or tile.nextFrameInMs.get < draw.nextFrameInMs.get:
        draw.nextFrameInMs = tile.nextFrameInMs
    atlas.revision = surface.revision
  if result > 0: discard layer.pixels.publish()

proc drawTiledMap*(canvas: Canvas2D; cache: TiledMapCache; view: TiledViewport;
    elapsedMs = 0'i64): TiledDrawResult {.discardable.} =
  ## Keep one command per nonempty layer. Only changed cells publish new pixels.
  if cache.isNil or canvas.isNil or elapsedMs < 0:
    raise newException(ValueError, "invalid cached Tiled drawing arguments")
  let m = cache.map
  let grids = m.visibleGrids(view)
  cache.last = TiledCacheStats()
  if not grids.fits(view, cache.maxBytes):
    for layer in cache.layers.mitems: layer = nil
    cache.last.usedDirectDrawing = true
    return canvas.drawTiledMap(m, view, elapsedMs)

  for index, g in grids:
    if g.empty or not cache.layers[index].matches(g):
      cache.layers[index] = nil
  for index, g in grids:
    if g.empty: continue
    if cache.layers[index].isNil:
      cache.layers[index] = m.buildLayer(index, g)
    let layer = cache.layers[index]
    if layer.count == 0: continue
    cache.last.updatedTiles += layer.refresh(m, index, elapsedMs, result)
    inc cache.last.cachedLayers
    cache.last.pixelBytes += layer.pixels.pixels.len
    result.drawnTiles += layer.count
    let first = g.destination(g.x0, g.y0)
    let area = rect(first.x, first.y, layer.pixels.width.float32, layer.pixels.height.float32)
    let dest = area.intersection(view.bounds)
    let crop = rasterRegion(int(dest.x - area.x), int(dest.y - area.y),
      int(dest.w), int(dest.h))
    canvas.drawRasterSurface(layer.pixels, dest, m.layerAt(index).opacity, crop)
