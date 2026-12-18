## Optional selection policy for a focusable map inside a form.
import std/options
import ../input/events
import ./[render_surface, tiled_map, tiled_map_layout]

proc selectTiledCell*(m: TiledMap; layer: int; view: TiledViewport;
    selection: var Option[TiledCell]; input: RenderSurfaceInput): bool =
  ## Return true for handled input, including an arrow at the viewport edge.
  ## The host owns focus traversal, shortcuts and activation.
  let event = input.event
  case event.kind
  of iekClick:
    if not input.inside or input.localPosition.isNone: return false
    let info = m.layerAt(layer)
    if not info.visible or info.opacity == 0: return false
    let cell = m.cellAt(layer, view, input.localPosition.get)
    if cell.isNone: return false
    selection = cell
  of iekKeyDown:
    if event.ctrlKey or event.altKey or event.metaKey or event.shiftKey:
      return false
    let key = event.key.get("")
    if key notin ["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"]:
      return false
    let g = m.visibleGrid(layer, view)
    if g.x0 >= g.x1 or g.y0 >= g.y1: return false
    var cell: TiledCell = (g.x0, g.y0)
    if selection.isSome and selection.get.column in g.x0 ..< g.x1 and
        selection.get.row in g.y0 ..< g.y1:
      cell = selection.get
      case key
      of "ArrowLeft": cell.column = max(g.x0, cell.column - 1)
      of "ArrowRight": cell.column = min(g.x1 - 1, cell.column + 1)
      of "ArrowUp": cell.row = max(g.y0, cell.row - 1)
      of "ArrowDown": cell.row = min(g.y1 - 1, cell.row + 1)
      else: discard
    selection = some(cell)
  else:
    return false
  true
