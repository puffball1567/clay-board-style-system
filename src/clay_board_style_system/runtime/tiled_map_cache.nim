## Optional retained tile layers. Use a separate cache for each simultaneous view.
import std/[math, options, sequtils, tables]

import ../core/raster_surface
import ./[canvas, tiled_layer_buffer, tiled_map, tiled_map_canvas, tiled_map_layout]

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
    buffer: TiledLayerBuffer
    count: int

  TiledCacheStats* = object
    cachedLayers*, updatedTiles*, pixelBytes*: int
    copiedTiles*, clearedTiles*: int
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

proc fits(grids: openArray[TiledGrid]; view: TiledViewport; remaining: var int): bool =
  # Keep cell boundaries exact. Fractional placements use normal Canvas sampling.
  let b = view.bounds
  const exactLimit = 8_388_608.0
  for v in [b.x, b.y, b.w, b.h]:
    if abs(v) > exactLimit or floor(v) != v: return false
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

proc overlaps(old, g: TiledGrid): bool =
  old.stepX == g.stepX and old.stepY == g.stepY and
    old.x0 < g.x1 and g.x0 < old.x1 and old.y0 < g.y1 and g.y0 < old.y1

proc includes(g: TiledGrid; cell: CachedCell): bool =
  cell.column in g.x0 ..< g.x1 and cell.row in g.y0 ..< g.y1

proc retainVisible(layer: LayerCache; g: TiledGrid) =
  var unused: seq[uint64]
  layer.count = 0
  for id, atlas in layer.atlases.mpairs:
    atlas.fixed.keepItIf(g.includes(it))
    atlas.animated.keepItIf(g.includes(it))
    layer.count += atlas.fixed.len + atlas.animated.len
    if atlas.fixed.len + atlas.animated.len == 0: unused.add id
  for id in unused: layer.atlases.del(id)

iterator entering(old, g: TiledGrid): tuple[column, row: int] =
  # The top/bottom strips include the corners. Interior rows only need the
  # columns to the left and right of the retained range.
  for row in g.y0 ..< g.y1:
    if row < old.y0 or row >= old.y1:
      for column in g.x0 ..< g.x1: yield (column, row)
    else:
      for column in g.x0 ..< old.x0: yield (column, row)
      for column in old.x1 ..< g.x1: yield (column, row)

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
  let dest = layer.buffer.writeSlot(cell.column, cell.row)
  let src = cell.source
  if cell.flips == {} and w == src.width and h == src.height:
    let start = (src.y * atlas.width + src.x) * RasterBytesPerPixel
    layer.buffer.surface.updateRegion(dest, atlas.pixels.toOpenArray(start, atlas.pixels.high),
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
  layer.buffer.surface.updateRegion(dest, scratch)

proc schedule(draw: var TiledDrawResult; tile: TiledTile) =
  if draw.nextFrameInMs.isNone or tile.nextFrameInMs.get < draw.nextFrameInMs.get:
    draw.nextFrameInMs = tile.nextFrameInMs

proc refresh(layer: LayerCache; m: TiledMap; index: int; elapsedMs: int64;
    previous: TiledLayerBuffer; draw: var TiledDrawResult; stats: var TiledCacheStats) =
  var changes: seq[RasterRegion]
  var scratch: seq[uint8]
  for atlas in layer.atlases.mvalues:
    let surface = atlas.surface
    let full = not surface.collectDirtyRegionsSince(atlas.revision, changes)
    if full or changes.len > 0 or not previous.isNil:
      for cell in atlas.fixed:
        if full or cell.source.intersects(changes):
          layer.patch(surface, cell, scratch)
          inc stats.updatedTiles
        elif not previous.isNil:
          layer.buffer.copySlot(previous, cell.column, cell.row)
          inc stats.copiedTiles
    for cell in atlas.animated.mitems:
      let tile = m.tileAt(index, cell.column, cell.row, elapsedMs).get
      if full or tile.sourceRegion != cell.source or cell.source.intersects(changes):
        cell.source = tile.sourceRegion
        layer.patch(surface, cell, scratch)
        inc stats.updatedTiles
      elif not previous.isNil:
        layer.buffer.copySlot(previous, cell.column, cell.row)
        inc stats.copiedTiles
      draw.schedule(tile)
    atlas.revision = surface.revision

proc addVisible(layer: LayerCache; m: TiledMap; index: int; old: TiledGrid;
    elapsedMs: int64; draw: var TiledDrawResult; stats: var TiledCacheStats) =
  var scratch, transparent: seq[uint8]
  for column, row in entering(old, layer.grid):
    let value = m.tileAt(index, column, row, elapsedMs)
    if value.isNone:
      if not layer.buffer.isNil and layer.buffer.clearSlot(column, row, transparent):
        inc stats.clearedTiles
      continue
    let tile = value.get
    let cell = CachedCell(column: column, row: row, flips: tile.flips,
      source: tile.sourceRegion)
    let id = tile.surface.id
    if id notin layer.atlases:
      layer.atlases[id] = AtlasUse(surface: tile.surface, revision: tile.surface.revision)
    if tile.nextFrameInMs.isSome:
      layer.atlases[id].animated.add cell
      draw.schedule(tile)
    else:
      layer.atlases[id].fixed.add cell
    if layer.buffer.isNil: layer.buffer = newTiledLayerBuffer(layer.grid)
    layer.patch(tile.surface, cell, scratch)
    inc stats.updatedTiles
    inc layer.count

proc drawTiledMap*(canvas: Canvas2D; cache: TiledMapCache; view: TiledViewport;
    elapsedMs = 0'i64): TiledDrawResult {.discardable.} =
  ## Keep overlapping cells in place and update only entering or changed tiles.
  if cache.isNil or canvas.isNil or elapsedMs < 0:
    raise newException(ValueError, "invalid cached Tiled drawing arguments")
  let m = cache.map
  let grids = m.visibleGrids(view)
  cache.last = TiledCacheStats()
  var spare = cache.maxBytes
  if not grids.fits(view, spare):
    for layer in cache.layers.mitems: layer = nil
    cache.last.usedDirectDrawing = true
    return canvas.drawTiledMap(m, view, elapsedMs)

  for index, g in grids:
    let layer = cache.layers[index]
    if g.empty or (not layer.isNil and not layer.grid.overlaps(g)):
      cache.layers[index] = nil
  for index, g in grids:
    if g.empty: continue
    if cache.layers[index].isNil: cache.layers[index] = LayerCache()
    let layer = cache.layers[index]
    let old = layer.grid
    let moved = old.x0 != g.x0 or old.y0 != g.y0 or old.x1 != g.x1 or old.y1 != g.y1
    layer.grid = g
    if moved: layer.retainVisible(g)
    var previous: TiledLayerBuffer
    if not layer.buffer.isNil and not layer.buffer.canKeep(g, spare):
      previous = layer.buffer
      layer.buffer = if layer.count > 0: newTiledLayerBuffer(g) else: nil
    layer.refresh(m, index, elapsedMs, previous, result, cache.last)
    if moved: layer.addVisible(m, index, old, elapsedMs, result, cache.last)
    if layer.count == 0:
      layer.buffer = nil
      continue
    discard layer.buffer.surface.publish()
    inc cache.last.cachedLayers
    cache.last.pixelBytes += layer.buffer.surface.pixels.len
    result.drawnTiles += layer.count
    layer.buffer.drawLayer(canvas, g, view.bounds, m.layerAt(index).opacity)
