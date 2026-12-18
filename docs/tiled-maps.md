# Tiled maps on Canvas

![Two cottages and a wooden bridge over a river in the garden demo](tiled-garden.png)

After [setting up the bundled runtime](../README.md), run `nimble tiledGarden`.
Press **Z** to zoom in, then use the **arrow keys** to pan. **Space** toggles
the garden layer above the animated water. **Esc** closes the window.
With a [gamepad](gamepads.md), use the west face button to zoom, the d-pad
or left stick to pan, south to toggle the layer and east to exit.
The [demo](../examples/tiled_map_demo.nim) builds its atlas in memory and
embeds [garden.tmj](../examples/assets/garden.tmj) at compile time.

## Inspect a map in a form

Run `nimble tiledPanel` to open the [garden inspector](../examples/tiled_panel.nim).
Click a plot and move the selection with the arrow keys. Tab moves to the
layer and selection buttons. Enter activates the focused button. Shift+Tab
moves back to the map. The d-pad and left stick move the selection,
the shoulders move focus and the south button activates a focused control.
This view samples the terrain at time zero.

![The garden inspector with the map focused above two buttons](tiled-panel.png)

Import `clay_board_style_system/runtime/tiled_map_input` alongside the drawing
modules. Make the Canvas node focusable and pass its local input to
`selectTiledCell`. Keep the selection in the application so it can also drive
a label, property editor or overlay.

```nim
var selected = none(TiledCell)
scene.node.setFocusable()
scene.canvas.onInput = proc(canvas: Canvas2D; input: RenderSurfaceInput): bool =
  let previous = selected
  result = m.selectTiledCell(0, view, selected, input)
  if previous != selected:
    canvas.clear()
    canvas.drawTiledMap(m, view)
    let bounds = m.visibleCellBounds(0, view, selected.get)
    if bounds.isSome:
      canvas.strokeRect(bounds.get, rgb(1, 1, 1), 2)
```

Only clicks inside the visible grid and unmodified arrows are consumed.
Arrows start at the first visible cell when the old selection is offscreen
and stop at the viewport edges. The returned bounds use the same zoom,
layer offsets and clipping as drawing. Empty cells can be selected. Hidden
or fully transparent layers do not accept selection.

## Draw a map

Import the two opt-in modules. Parse the JSON once and bind each tileset's
`image` string to a published `RasterSurface`. The importer treats those
strings as exact keys and never opens a file or fetches an image.

```nim
import clay_board_style_system
import clay_board_style_system/runtime/[tiled_map, tiled_map_canvas]

proc loadMap(json: string; atlas: RasterSurface): TiledMap =
  parseTiledMap(json, [("garden.png", atlas)])

proc paintMap(canvas: Canvas2D; garden: TiledMap; scheduler: var FrameScheduler;
    elapsedMs: int64; nowSeconds: float64) =
  let view = tiledViewport(rect(12, 20, 360, 216), origin = vec2(48, 0), zoom = 2)
  let draw = canvas.drawTiledMap(garden, view, elapsedMs)
  draw.requestNextFrame(scheduler, nowSeconds)
```

The viewport bounds use Canvas-local coordinates. The origin is the map
position in unscaled pixels at the top left of the viewport. Drawing appends
clipped commands in layer order and leaves subsequent commands unclipped by
the map. Rebuild the map commands when the view, layer visibility or animation
frame changes. Direct drawing emits a raster command for each visible tile.

Pass nonnegative elapsed milliseconds from a monotonic clock. Tiles loop using
the exported frame durations. Late draws sample the current frame directly.
`requestNextFrame` combines the earliest visible frame change with any earlier
deadline in the scheduler. Pass the current monotonic time in seconds.

`garden.cellAt(layer, view, point)` converts a Canvas-local point to an optional
zero-based column and row, including empty cells. Use
`garden.tileAt(layer, column, row, elapsedMs)` to inspect the tile, its flips
and its current atlas region. Hidden layers remain queryable.
`garden.setLayerVisible(layer, visible)` returns whether the state changed.

## Cache layers

For pixel art or mostly static maps, create one cache per simultaneous view.
Keep it across frames and pass it to the same drawing and scheduling API.

```nim
import clay_board_style_system
import clay_board_style_system/runtime/[tiled_map, tiled_map_cache, tiled_map_canvas]

proc makeCache(garden: TiledMap): TiledMapCache =
  newTiledMapCache(garden, maxBytes = 32 * 1024 * 1024)

proc paintCached(canvas: Canvas2D; cache: TiledMapCache; view: TiledViewport;
    scheduler: var FrameScheduler; elapsedMs: int64; nowSeconds: float64) =
  let draw = canvas.drawTiledMap(cache, view, elapsedMs)
  draw.requestNextFrame(scheduler, nowSeconds)
```

Each visible, nonempty layer uses one raster surface. The cache samples
animated tiles at the supplied time and checks published atlas revisions.
When a frame changes, it replaces the affected cells in the retained surface.
Atlas edits refresh cells that use the changed source regions. If the atlas
has discarded the relevant revision history, all its cells are refreshed.
Draw again after publishing an atlas edit, even on a static map.

Use a retained renderer such as SDL3's `renderLayered` to limit repainting to
damaged regions. At its initial zoom the garden demo emits two Canvas commands
for 176 tiles. Each water frame updates 24 tiles. The other layer keeps its
texture.

### Scrolling across tile boundaries

At a fixed tile size, overlapping cells keep their slots in a circular buffer.
For example, moving a fully populated 8 × 5 view right by one tile samples
five new cells and retains 35. Entering empty cells clear any old pixels in
their slots. A wrapped layer uses up to four cropped raster commands, all
referencing the same surface. Moving the map still repaints its destination.
Unchanged controls after the map can retain their pixels.

Panning within the same cell range only changes the crop. If the number
of visible cells changes, the cache can retain one spare row and one spare
column per layer within the shared budget. When a new buffer is required,
it copies unchanged cells from the overlap. Changing tile size or jumping
to a disjoint area builds a fresh layer.

Inspect `cache.stats` after each draw. `updatedTiles` counts cells sampled
from the atlas, `copiedTiles` counts cells transferred between buffers and
`clearedTiles` counts recycled slots cleared to transparent. `cachedLayers`,
`pixelBytes` and `usedDirectDrawing` report the storage and drawing path.

The cache samples at pixel centers with nearest-neighbor scaling. Use direct
drawing for backend-specific filtering.
Hidden layers release their cache entries. Previously emitted commands still
reference live surfaces, so use a separate cache for each independent view.

The default budget is 64 MiB of retained RGBA pixels, configurable up to
256 MiB. Planning counts whole visible cells, including empty cells and
partially clipped edges. The budget excludes temporary buffers, cell metadata
and renderer textures. Fractional pixel boundaries or an oversized allocation
switch the whole draw to direct rendering. The grid limits below still apply.

## Export settings and limits

- Export a finite, orthogonal [Tiled JSON map](https://doc.mapeditor.org/en/stable/reference/json-map-format/)
  with right-down rendering. Use full-map tile layers with uncompressed JSON
  arrays of [global tile IDs](https://doc.mapeditor.org/en/stable/reference/global-tile-ids/).
  Zero is empty. Horizontal, vertical and diagonal flips can be combined.
- Embed tileset definitions and supply a single atlas per tileset. Tile sizes
  must match the map grid. Margins, spacing and multiple tilesets are supported.
- Layers support pixel offsets, visibility and opacity. The importer rejects
  external tilesets, infinite maps, object, image and group layers, parallax,
  tint and non-normal blend modes. Applications handle custom properties,
  backgrounds and game logic separately.
- The importer accepts up to 8 MiB of JSON, 256 layers, 256 tilesets and
  1,048,576 cells across layers. Each animation supports up to 1,024 frames
  and a total duration of 2,147,483,647 ms.
- A single draw can visit up to 65,536 grid cells across visible, nontransparent
  layers, including empty cells. An oversized view raises `ValueError` before
  appending commands. Zoom in or reduce the viewport size to lower this count.
