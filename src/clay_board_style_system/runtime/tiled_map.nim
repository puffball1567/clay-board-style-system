## Finite orthogonal maps exported by Tiled. Atlas names are opaque keys.
## Loading a map never opens an image or follows an external reference.
import std/[algorithm, json, math, options, tables]

import ../core/[geometry, raster_surface]
from ./motion_scene_timeline import maxMotionTrackKeyframes
import ./sprite_animation

const
  maxTiledJsonBytes* = 8 * 1024 * 1024
  maxTiledCells* = 1_048_576
  maxTiledLayers* = 256
  maxTiledTilesets* = 256
  gidMask = 0x0FFF_FFFF'u32

type
  TiledAtlas* = tuple[image: string, surface: RasterSurface]
  TiledFlip* = enum
    tfHorizontal, tfVertical, tfDiagonal

  TiledTile* = object
    gid*: uint32
    flips*: set[TiledFlip]
    surface*: RasterSurface
    sourceRegion*: RasterRegion
    nextFrameInMs*: Option[int64]

  TiledLayer* = object
    name*: string
    offset*: Vec2
    opacity*: float32
    visible*: bool

  Tileset = ref object
    surface: RasterSurface
    count, columns, margin, spacing: int
    animations: Table[int, SpriteClip]

  TiledMap* = ref object
    cols, rows, cellW, cellH: int
    firstGids: seq[uint32]
    tilesets: seq[Tileset]
    layers: seq[TiledLayer]
    cells: seq[seq[uint32]]

proc width*(m: TiledMap): int = m.cols
proc height*(m: TiledMap): int = m.rows
proc tileWidth*(m: TiledMap): int = m.cellW
proc tileHeight*(m: TiledMap): int = m.cellH
proc layerCount*(m: TiledMap): int = m.layers.len

proc invalid(message: string) {.noreturn.} =
  raise newException(ValueError, "Tiled map: " & message)

proc requireObject(node: JsonNode) =
  if node.isNil or node.kind != JObject: invalid("expected a JSON object")

proc arrayField(node: JsonNode; key: string): JsonNode =
  result = node{key}
  if result.isNil or result.kind != JArray: invalid("expected array " & key)

proc textField(node: JsonNode; key: string; fallback = ""): string =
  let field = node{key}
  if field.isNil: return fallback
  if field.kind != JString: invalid("expected string " & key)
  field.getStr()

proc integer(node: JsonNode; key: string; minimum, maximum: int;
    fallback = -1): int =
  let field = node{key}
  if field.isNil and fallback >= 0: return fallback
  if field.isNil or field.kind != JInt or field.num < minimum or field.num > maximum:
    invalid("missing or out-of-range integer " & key)
  int(field.num)

proc number(node: JsonNode; key: string; fallback: float32): float32 =
  let field = node{key}
  if field.isNil: return fallback
  if field.kind notin {JInt, JFloat}: invalid("expected number " & key)
  let value = field.getFloat()
  if value.classify in {fcNan, fcInf, fcNegInf} or abs(value) > high(int32).float64:
    invalid("out-of-range number " & key)
  float32(value)

proc boolean(node: JsonNode; key: string; fallback: bool): bool =
  let field = node{key}
  if field.isNil: return fallback
  if field.kind != JBool: invalid("expected boolean " & key)
  field.getBool()

proc source(m: TiledMap; atlas: Tileset; tile: int): RasterRegion =
  rasterRegion(atlas.margin + (tile mod atlas.columns) * (m.cellW + atlas.spacing),
    atlas.margin + (tile div atlas.columns) * (m.cellH + atlas.spacing),
    m.cellW, m.cellH)

proc readTileset(m: TiledMap; node: JsonNode; images: Table[string, RasterSurface]) =
  node.requireObject()
  if node.hasKey("source") or node.hasKey("tileoffset"):
    invalid("external tilesets and tile offsets are unsupported")
  let first = node.integer("firstgid", 1, int(gidMask))
  if m.firstGids.len > 0 and first < int(m.firstGids[^1]) + m.tilesets[^1].count:
    invalid("tileset GID ranges must be ordered and disjoint")
  let image = node.textField("image")
  let surface = images.getOrDefault(image)
  if surface.isNil: invalid("missing atlas for " & image)
  if node.integer("tilewidth", 1, maxTiledCells) != m.cellW or
      node.integer("tileheight", 1, maxTiledCells) != m.cellH:
    invalid("tileset dimensions must match the map grid")
  let columns = node.integer("columns", 1, maxTiledCells)
  let count = node.integer("tilecount", 1, min(maxTiledCells, int(gidMask) - first + 1))
  let margin = node.integer("margin", 0, maxTiledCells, 0)
  let spacing = node.integer("spacing", 0, maxTiledCells, 0)
  let rows = (count + columns - 1) div columns
  if columns.int64 * (m.cellW + spacing) - spacing + 2 * margin > surface.width or
      rows.int64 * (m.cellH + spacing) - spacing + 2 * margin > surface.height:
    invalid("tileset grid exceeds the supplied atlas")
  let atlas = Tileset(surface: surface, count: count, columns: columns,
    margin: margin, spacing: spacing)
  if node.hasKey("tiles"):
    for entry in node.arrayField("tiles"):
      entry.requireObject()
      let local = entry.integer("id", 0, count - 1)
      if entry.hasKey("image"): invalid("image collections are unsupported")
      if not entry.hasKey("animation"): continue
      if local in atlas.animations: invalid("duplicate tile animation")
      let animation = entry.arrayField("animation")
      if animation.len > maxMotionTrackKeyframes: invalid("too many tile animation frames")
      var frames = newSeqOfCap[SpriteFrame](animation.len)
      for frame in animation:
        frame.requireObject()
        let tile = frame.integer("tileid", 0, count - 1)
        frames.add SpriteFrame(sourceRegion: m.source(atlas, tile),
          durationMs: frame.integer("duration", 1, high(int32)))
      atlas.animations[local] = newSpriteClip(frames)
  m.firstGids.add uint32(first)
  m.tilesets.add atlas

proc tilesetIndex(m: TiledMap; gid: uint32): int =
  result = m.firstGids.upperBound(gid) - 1
  if result < 0 or int(gid - m.firstGids[result]) >= m.tilesets[result].count:
    invalid("unknown global tile ID " & $gid)

proc readLayer(m: TiledMap; node: JsonNode) =
  node.requireObject()
  if node.textField("type") != "tilelayer" or node.hasKey("chunks") or
      node.textField("compression") != "" or node.textField("encoding", "csv") != "csv":
    invalid("expected a finite tile layer with a JSON array")
  if node.integer("width", 1, maxTiledCells) != m.cols or
      node.integer("height", 1, maxTiledCells) != m.rows:
    invalid("layer dimensions must match the map")
  if node.number("x", 0) != 0 or node.number("y", 0) != 0 or
      node.number("parallaxx", 1) != 1 or node.number("parallaxy", 1) != 1 or
      node.hasKey("tintcolor") or node.textField("mode", "normal") != "normal":
    invalid("unsupported layer placement, tint or blend mode")
  let opacity = node.number("opacity", 1)
  if opacity < 0 or opacity > 1: invalid("layer opacity must be in 0..1")
  let visible = node.boolean("visible", true)
  let offset = vec2(node.number("offsetx", 0), node.number("offsety", 0))
  let name = node.textField("name")
  let data = node.arrayField("data")
  if data.len != m.cols * m.rows: invalid("incorrect tile layer length")
  var cells = newSeqOfCap[uint32](data.len)
  for item in data:
    if item.kind != JInt or item.num < 0 or item.num > high(uint32).int64:
      invalid("global tile IDs must be unsigned 32-bit integers")
    let raw = uint32(item.num)
    let gid = raw and gidMask
    if gid != 0: discard m.tilesetIndex(gid)
    cells.add raw
  m.layers.add TiledLayer(name: name, opacity: opacity, visible: visible, offset: offset)
  m.cells.add move(cells)

proc parseTiledMap*(source: string; atlases: openArray[TiledAtlas]): TiledMap =
  if source.len > maxTiledJsonBytes or atlases.len > maxTiledTilesets:
    invalid("input exceeds map limits")
  var images = initTable[string, RasterSurface]()
  for binding in atlases:
    if binding.image.len == 0 or binding.surface.isNil or binding.image in images:
      invalid("invalid or duplicate atlas binding")
    images[binding.image] = binding.surface
  let root = parseJson(source)
  root.requireObject()
  if root.textField("orientation") != "orthogonal" or root.boolean("infinite", false) or
      root.textField("renderorder", "right-down") != "right-down":
    invalid("expected a finite right-down orthogonal map")
  let layers = root.arrayField("layers")
  let sets = root.arrayField("tilesets")
  let cols = root.integer("width", 1, maxTiledCells)
  let rows = root.integer("height", 1, maxTiledCells)
  if sets.len > maxTiledTilesets or layers.len > maxTiledLayers or
      cols > maxTiledCells div rows div max(layers.len, 1):
    invalid("tile map exceeds the grid or layer budget")
  result = TiledMap(cols: cols, rows: rows,
    cellW: root.integer("tilewidth", 1, maxTiledCells),
    cellH: root.integer("tileheight", 1, maxTiledCells))
  for tileset in sets: result.readTileset(tileset, images)
  for layer in layers: result.readLayer(layer)

proc checkLayer(m: TiledMap; index: int) =
  if m.isNil or index < 0 or index >= m.layers.len: invalid("invalid layer index")

proc layerAt*(m: TiledMap; index: int): TiledLayer =
  m.checkLayer(index)
  m.layers[index]

proc setLayerVisible*(m: TiledMap; index: int; visible: bool): bool {.discardable.} =
  result = m.layerAt(index).visible != visible
  m.layers[index].visible = visible

proc tileAt*(m: TiledMap; layer, column, row: int;
    elapsedMs = 0'i64): Option[TiledTile] =
  ## Hidden layers remain queryable. Empty and out-of-grid cells return none.
  m.checkLayer(layer)
  if elapsedMs < 0: invalid("negative animation time")
  if column < 0 or column >= m.cols or row < 0 or row >= m.rows: return
  let raw = m.cells[layer][row * m.cols + column]
  # Strip all four flag bits, including the unused hexagonal rotation bit.
  let gid = raw and gidMask
  if gid == 0: return
  let index = m.tilesetIndex(gid)
  let local = int(gid - m.firstGids[index])
  let atlas = m.tilesets[index]
  var tile = TiledTile(gid: gid, surface: atlas.surface)
  if (raw and 0x8000_0000'u32) != 0: tile.flips.incl tfHorizontal
  if (raw and 0x4000_0000'u32) != 0: tile.flips.incl tfVertical
  if (raw and 0x2000_0000'u32) != 0: tile.flips.incl tfDiagonal
  let animation = atlas.animations.getOrDefault(local)
  if animation.isNil:
    tile.sourceRegion = m.source(atlas, local)
  else:
    let sample = animation.sampleLoop(elapsedMs)
    tile.sourceRegion = sample.sourceRegion
    tile.nextFrameInMs = some(sample.remainingMs)
  some(tile)
