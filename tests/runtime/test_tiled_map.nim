import std/[json, options, strutils, unittest]
import clay_board_style_system
import clay_board_style_system/backends/ppm/raster
import clay_board_style_system/runtime/[tiled_map, tiled_map_canvas]

proc atlas(w, h: int; red: openArray[int]): RasterSurface =
  result = newRasterSurface(w, h)
  var pixels: seq[uint8]
  for value in red:
    pixels.add [value.uint8, 0, 0, 255]
  result.updateRegion(rasterRegion(0, 0, w, h), pixels)
  discard result.publish()

proc document(): JsonNode =
  %*{"orientation": "orthogonal", "width": 3, "height": 1,
    "tilewidth": 1, "tileheight": 1,
    "tilesets": [{"firstgid": 1, "image": "a.png", "tilewidth": 1,
      "tileheight": 1, "columns": 2, "tilecount": 2}],
    "layers": [{"name": "ground", "type": "tilelayer", "width": 3,
      "height": 1, "data": [1, 0, 2]}]}

proc load(doc: JsonNode): TiledMap =
  parseTiledMap($doc, [("a.png", atlas(2, 1, [40, 200]))])

proc pixels(canvas: Canvas2D; w, h: int): seq[int] =
  let image = render(canvas.paintCommands(NodeId(0),
    rect(0, 0, w.float32, h.float32)), w, h, rgb(0, 0, 0))
  for i in 0 ..< w * h: result.add int(image.pixels[3 * i])

suite "Tiled orthogonal maps":
  test "sparse GID ranges keep the bound atlas, margin and spacing":
    let doc = document()
    doc["tilesets"].add %*{"firstgid": 10, "image": "b.png",
      "tilewidth": 1, "tileheight": 1, "columns": 2, "tilecount": 4,
      "margin": 1, "spacing": 1}
    doc["layers"][0]["data"] = %*[2, 0, 13]
    let a = atlas(2, 1, [20, 40])
    let b = newRasterSurface(5, 5)
    b.updateRegion(rasterRegion(3, 3, 1, 1), [230'u8, 0, 0, 255])
    discard b.publish()
    let m = parseTiledMap($doc, [("b.png", b), ("a.png", a)])
    check m.width == 3 and m.height == 1 and m.layerCount == 1
    check m.layerAt(0).name == "ground"
    check m.tileAt(0, 1, 0).isNone and m.tileAt(0, -1, 0).isNone
    check m.tileAt(0, 2, 0).get.sourceRegion == rasterRegion(3, 3, 1, 1)
    check m.tileAt(0, 2, 0).get.surface == b
    let canvas = newCanvas2D()
    let draw = canvas.drawTiledMap(m, tiledViewport(rect(0, 0, 3, 1)))
    check draw.drawnTiles == 2 and draw.nextFrameInMs.isNone
    check canvas.pixels(3, 1) == @[40, 0, 230]

  test "diagonal swaps axes before horizontal and vertical flips":
    let doc = document()
    doc["tilewidth"] = %2
    doc["tileheight"] = %2
    let tiles = doc["tilesets"][0]
    tiles["tilewidth"] = %2
    tiles["tileheight"] = %2
    tiles["columns"] = %1
    tiles["tilecount"] = %1
    let image = atlas(2, 2, [10, 20, 30, 40])
    const expected = [
      @[10, 20, 30, 40], @[10, 30, 20, 40],
      @[30, 40, 10, 20], @[20, 40, 10, 30],
      @[20, 10, 40, 30], @[30, 10, 40, 20],
      @[40, 30, 20, 10], @[40, 20, 30, 10]]
    for i in 0 .. 7:
      let raw = (i.int64 shl 29) or 0x1000_0001'i64
      doc["layers"][0]["data"] = %*[raw, 0, 0]
      let m = parseTiledMap($doc, [("a.png", image)])
      check m.tileAt(0, 0, 0).get.gid == 1
      let canvas = newCanvas2D()
      canvas.drawTiledMap(m, tiledViewport(rect(0, 0, 2, 2)))
      check canvas.pixels(2, 2) == expected[i]

  test "non-square diagonal tiles stay within the original destination":
    let doc = document()
    doc["tilewidth"] = %2
    doc["tilesets"][0]["tilewidth"] = %2
    doc["tilesets"][0]["columns"] = %1
    doc["tilesets"][0]["tilecount"] = %1
    doc["layers"][0]["data"] = %*[536870913, 0, 0]
    let canvas = newCanvas2D()
    canvas.drawTiledMap(load(doc), tiledViewport(rect(1, 0, 4, 2), zoom = 2))
    canvas.fillRect(rect(5, 0, 1, 1), rgb(1, 0, 0))
    check canvas.pixels(6, 2) == @[0, 40, 40, 40, 40, 255, 0, 200, 200, 200, 200, 0]

  test "clipped drawing and pointer conversion share zoom, scroll and layer offsets":
    let doc = document()
    doc["layers"][0]["offsetx"] = %0.5
    let m = load(doc)
    let canvas = newCanvas2D()
    let view = tiledViewport(rect(1, 1, 4, 2), origin = vec2(1, 0), zoom = 2)
    check canvas.drawTiledMap(m, view).drawnTiles == 2
    check canvas.pixels(6, 3) == @[0, 0, 0, 0, 0, 0,
      0, 40, 0, 0, 200, 0, 0, 40, 0, 0, 200, 0]
    check m.cellAt(0, view, vec2(1, 1)).get == (0, 0)
    check m.cellAt(0, view, vec2(2, 1)).get == (1, 0)
    check m.cellAt(0, view, vec2(4, 1)).get == (2, 0)
    check m.cellAt(0, view, vec2(5, 1)).isNone
    check m.cellAt(0, view, vec2(1, 3)).isNone
    let outside = tiledViewport(rect(0, 0, 10, 10), vec2(-1e20'f32, 0))
    let revision = canvas.revision
    check canvas.drawTiledMap(m, outside).drawnTiles == 0
    check canvas.revision == revision

  test "layer order, visibility and opacity affect paint independently of cell lookup":
    let doc = document()
    doc["layers"][0]["encoding"] = %"csv"
    doc["layers"][0]["compression"] = %""
    doc["layers"].add %*{"type": "tilelayer", "width": 3, "height": 1,
      "visible": false, "opacity": 0.5, "data": [2, 2, 0]}
    let m = load(doc)
    let canvas = newCanvas2D()
    let view = tiledViewport(rect(0, 0, 3, 1))
    check m.tileAt(1, 0, 0).get.gid == 2
    canvas.drawTiledMap(m, view)
    check canvas.pixels(3, 1) == @[40, 0, 200]
    check m.setLayerVisible(1, true)
    check not m.setLayerVisible(1, true)
    canvas.clear()
    canvas.drawTiledMap(m, view)
    check canvas.pixels(3, 1) == @[120, 100, 200]
    expect ValueError: discard m.layerAt(2)

  test "offset layers select the earliest visible animation and skip transparent layers":
    let doc = document()
    doc["tilesets"][0]["tiles"] = %*[
      {"id": 0, "animation": [{"tileid": 0, "duration": 100}, {"tileid": 1, "duration": 50}]},
      {"id": 1, "animation": [{"tileid": 1, "duration": 25}, {"tileid": 0, "duration": 50}]}]
    let layer = doc["layers"][0].copy()
    layer["offsetx"] = %(-2)
    doc["layers"].add layer
    let view = tiledViewport(rect(0, 0, 1, 1))
    let canvas = newCanvas2D()
    let draw = canvas.drawTiledMap(load(doc), view)
    check draw.drawnTiles == 2 and draw.nextFrameInMs.get == 25
    layer["opacity"] = %0
    let transparent = canvas.drawTiledMap(load(doc), view)
    check transparent.drawnTiles == 1 and transparent.nextFrameInMs.get == 100

  test "only visible animations request a deadline and late draws skip cycles":
    let doc = document()
    doc["tilesets"][0]["tiles"] = %*[{"id": 0, "animation": [
      {"tileid": 0, "duration": 80}, {"tileid": 1, "duration": 120}]}]
    let m = load(doc)
    let canvas = newCanvas2D()
    let view = tiledViewport(rect(0, 0, 1, 1))
    var scheduler = initFrameScheduler()
    let draw = canvas.drawTiledMap(m, view, 79)
    check draw.nextFrameInMs.get == 1
    draw.requestNextFrame(scheduler, 0.079)
    check scheduler.nextDeadline.get == 0.08
    let late = canvas.drawTiledMap(m, view, 200_000_080)
    check late.nextFrameInMs.get == 120
    check canvas.pixels(1, 1) == @[200]
    late.requestNextFrame(scheduler, 1)
    check scheduler.nextDeadline.get == 0.08
    check m.tileAt(0, 0, 0, 200).get.sourceRegion.x == 0
    scheduler.clearDeadline()
    let far = tiledViewport(rect(0, 0, 1, 1), origin = vec2(2, 0))
    canvas.drawTiledMap(m, far).requestNextFrame(scheduler, 2)
    m.setLayerVisible(0, false)
    canvas.drawTiledMap(m, view).requestNextFrame(scheduler, 2)
    check scheduler.nextDeadline.isNone

  test "bad GIDs, malformed arrays and unsupported inputs are rejected":
    for ids in [%*[-1, 0, 2], %*[4294967296'i64, 0, 0], %*[1.5, 0, 0],
                %*[3, 1, 0], %*[1, 0], %"base64"]:
      let doc = document()
      doc["layers"][0]["data"] = ids
      expect ValueError: discard load(doc)
    for override in [%*{"infinite": true}, %*{"orientation": "hexagonal"},
                     %*{"width": 0}, %*{"height": 1048576}, %*{"layers": [false]}]:
      let doc = document()
      for key, value in override: doc[key] = value
      expect ValueError: discard load(doc)
    for override in [%*{"type": "objectgroup"}, %*{"compression": "gzip"},
        %*{"encoding": "base64"}, %*{"visible": 1}, %*{"opacity": 2},
        %*{"mode": "multiply"}, %*{"offsety": "bad"}]:
      let doc = document()
      for key, value in override: doc["layers"][0][key] = value
      expect ValueError: discard load(doc)
    expect ValueError: discard parseTiledMap("{", [])
    expect ValueError: discard parseTiledMap($document(), [])
    expect ValueError: discard parseTiledMap(repeat(" ", maxTiledJsonBytes + 1), [])

  test "validate atlas, tileset ranges and every animation frame before drawing":
    for override in [%*{"source": "external.tsj"}, %*{"columns": 3},
        %*{"tilewidth": 2}, %*{"spacing": 1}, %*{"margin": 1},
        %*{"tiles": [{"id": 0, "animation": []}]},
        %*{"tiles": [{"id": 0, "animation": [{"tileid": 2, "duration": 1}]}]},
        %*{"tiles": [{"id": 0, "animation": [{"tileid": 1, "duration": 0}]}]}]:
      let doc = document()
      for key, value in override: doc["tilesets"][0][key] = value
      expect ValueError: discard load(doc)
    let doc = document()
    doc["tilesets"].add doc["tilesets"][0].copy()
    expect ValueError: discard load(doc)

  test "viewport limits reject oversized draws before appending commands":
    let doc = document()
    let n = maxTiledVisibleCells + 1
    doc["width"] = %n
    doc["layers"][0]["width"] = %n
    doc["layers"][0]["data"] = %newSeq[int](n)
    let m = load(doc)
    let canvas = newCanvas2D()
    let before = canvas.revision
    expect ValueError: discard tiledViewport(rect(0, 0, 4, 4), zoom = 0)
    expect ValueError: discard tiledViewport(rect(0, 0, 4, 4), zoom = NaN)
    expect ValueError: canvas.drawTiledMap(m, tiledViewport(rect(0, 0, n.float32, 1)))
    check canvas.revision == before and canvas.commands.len == 0
    check canvas.drawTiledMap(m, tiledViewport(rect(0, 0, 4, 1))).drawnTiles == 0

resetOutputFormatters()
