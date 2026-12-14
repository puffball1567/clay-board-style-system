# Tiled maps on Canvas

![Two cottages and a wooden bridge over a river in the garden demo](tiled-garden.png)

After [setting up the bundled runtime](../README.md), run `nimble tiledGarden`.
Press **Z** to zoom in, then use the **arrow keys** to pan. **Space** toggles
the garden layer above the animated water. **Esc** closes the window.
The [demo](../examples/tiled_map_demo.nim) builds its atlas in memory and
embeds [garden.tmj](../examples/assets/garden.tmj) at compile time.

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

Each visible, nonempty layer emits one raster command. The cache samples
animated tiles at the supplied time and checks published atlas revisions.
When a frame changes, it replaces the affected cells in the retained surface.
Atlas edits refresh cells that use the changed source regions. If the atlas
has discarded the relevant revision history, all its cells are refreshed.
Draw again after publishing an atlas edit, even on a static map.

Use a retained renderer such as SDL3's `renderLayered` to limit repainting to
damaged regions. At its initial zoom the garden demo emits two Canvas commands
for 176 tiles. Each water frame updates 24 tiles. The other layer keeps its
texture. Use `cache.stats` to inspect `cachedLayers`, `updatedTiles`,
`pixelBytes` and `usedDirectDrawing` after each draw.

The cache samples at pixel centers with nearest-neighbor scaling. Use direct
drawing for backend-specific filtering. Changing the visible cell range or
tile size rebuilds that layer. Panning within the same range changes the crop.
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
