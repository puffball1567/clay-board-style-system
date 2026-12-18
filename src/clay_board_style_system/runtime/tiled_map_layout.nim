## Canvas-local viewport, input conversion and culling for orthogonal maps.
import std/[math, options]

import ../core/geometry
import ./tiled_map

const maxTiledVisibleCells* = 65_536

type
  TiledCell* = tuple[column, row: int]

  TiledViewport* = object
    bounds: Rect
    origin: Vec2
    zoom: float32

  TiledGrid* = object
    left*, top*, stepX*, stepY*: float64
    x0*, x1*, y0*, y1*: int

proc tiledViewport*(bounds: Rect; origin = Vec2(); zoom = 1'f32): TiledViewport =
  ## Origin is measured in unscaled map pixels at the viewport's top left.
  for value in [bounds.x, bounds.y, bounds.w, bounds.h, origin.x, origin.y, zoom]:
    if value.classify in {fcNan, fcInf, fcNegInf}:
      raise newException(ValueError, "non-finite Tiled viewport")
  if bounds.isEmpty or zoom <= 0:
    raise newException(ValueError, "Tiled viewport dimensions and zoom must be positive")
  TiledViewport(bounds: bounds, origin: origin, zoom: zoom)

proc grid(m: TiledMap; layer: TiledLayer; view: TiledViewport): TiledGrid =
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
    point: Vec2): Option[TiledCell] =
  ## Convert a Canvas-local position to a grid cell, including empty cells.
  let g = m.grid(m.layerAt(layer), view)
  if not view.bounds.contains(point): return
  let x = (point.x.float64 - g.left) / g.stepX
  let y = (point.y.float64 - g.top) / g.stepY
  if x >= 0 and x < m.width.float64 and y >= 0 and y < m.height.float64:
    return some((column: int(x), row: int(y)))

proc bounds*(view: TiledViewport): Rect = view.bounds

proc destination*(g: TiledGrid; column, row: int): Rect =
  rect(float32(g.left + column.float64 * g.stepX),
    float32(g.top + row.float64 * g.stepY), g.stepX.float32, g.stepY.float32)

proc visibleGrid*(m: TiledMap; layer: int; view: TiledViewport): TiledGrid =
  ## Single-layer lookup for navigation without allocating the full draw plan.
  let info = m.layerAt(layer)
  if info.visible and info.opacity > 0:
    result = m.grid(info, view)

proc visibleCellBounds*(m: TiledMap; layer: int; view: TiledViewport;
    cell: TiledCell): Option[Rect] =
  ## Return the visible portion in Canvas-local coordinates, including empty cells.
  let g = m.visibleGrid(layer, view)
  if cell.column in g.x0 ..< g.x1 and cell.row in g.y0 ..< g.y1:
    let bounds = view.bounds.intersection(g.destination(cell.column, cell.row))
    if not bounds.isEmpty: result = some(bounds)

proc visibleGrids*(m: TiledMap; view: TiledViewport): seq[TiledGrid] =
  if m.isNil or view.zoom <= 0:
    raise newException(ValueError, "invalid Tiled map or viewport")
  result = newSeq[TiledGrid](m.layerCount)
  var remaining = maxTiledVisibleCells
  for index in 0 ..< m.layerCount:
    let g = m.visibleGrid(index, view)
    remaining -= (g.x1 - g.x0) * (g.y1 - g.y0)
    if remaining < 0:
      raise newException(ValueError, "Tiled viewport exceeds visible cell budget")
    result[index] = g
