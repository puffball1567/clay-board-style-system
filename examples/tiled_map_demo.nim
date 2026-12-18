## A small animated garden. The application supplies the atlas in memory.
import std/[monotimes, options, os, strutils, times]
import clay_board_style_system
import clay_board_style_system/backends/ppm/raster
import clay_board_style_system/backends/sdl3/renderer
import clay_board_style_system/runtime/[tiled_map, tiled_map_cache, tiled_map_canvas]
import clay_board_style_system/text/[cosmic_text_engine, font_registry]

const
  windowW = 720
  windowH = 432
  tileSize = 48
  garden = staticRead("assets/garden.tmj")
  palette = [0x000000, 0x91cf79, 0x6fb86d, 0x3299ac, 0x83d8cf,
    0xbce18b, 0xf3cc88, 0xe39b5e, 0x16434b, 0x217258, 0x47a55f,
    0x854838, 0xff695b, 0xffefc2, 0x607580, 0x9eb4ad]
  patterns = [
    ["11111111","11111111","11111111","11111111","11111111","11111111","11111111","11111111"],
    ["33333333","33333333","34433333","33333333","33333333","33333443","33333333","33333333"],
    ["33333333","33333333","33343333","33333333","33333333","33334433","33333333","33333333"],
    ["11111111","11115111","11111111","11212111","11121111","11111151","11111111","11111111"],
    ["66666666","66666666","66667666","66666666","66666666","66766666","66666666","66666666"],
    ["00088000","008AA800","008A9800","08AA9980","008A9800","08A99980","08888880","000BB000"],
    ["00000000","000C0000","00CDC000","000C0000","09090000","00990900","00099000","00000000"],
    ["BBBBBBBB","77777777","B76B76B7","B77B77B7","B77B77B7","B77B77B7","77777777","BBBBBBBB"],
    ["000000B0","000BB0B0","00BCCBB0","0BCCCCB0","BCCCCCCB","0BDDDDB0","0B4DBBB0","0BBDB8B0"],
    ["00000000","00000000","000EE000","00EFF800","0EFFE800","08EEE800","00888000","00000000"]]

proc makeAtlas(): RasterSurface =
  # Expand the patterns once so that the initial view uses native pixels.
  result = newRasterSurface(patterns.len * tileSize, tileSize)
  for i, tile in patterns:
    var pixels = newSeqOfCap[uint8](tileSize * tileSize * 4)
    for y in 0 ..< tileSize:
      for code in tile[y * tile.len div tileSize]:
        let color = palette[parseHexInt($code)]
        for x in 0 ..< tileSize div tile.len:
          pixels.add [uint8(color shr 16), uint8((color shr 8) and 255),
            uint8(color and 255), if code == '0': 0'u8 else: 255'u8]
    result.updateRegion(rasterRegion(i * tileSize, 0, tileSize, tileSize), pixels)
  discard result.publish()

proc run() =
  let m = parseTiledMap(garden, [("garden.png", makeAtlas())])
  let cache = newTiledMapCache(m)
  let canvas = newCanvas2D()
  let fonts = initFontRegistry()
  let cosmic = CosmicTextEngine()
  let bounds = rect(0, 0, windowW, windowH)
  var renderer = initSdl3Renderer("CBSS Garden | Space: layer   Z: zoom   Arrows: pan",
    windowW, windowH, resizable = false)
  defer: renderer.close()
  let start = getMonoTime()
  let capture = getEnv("CBSS_TILED_CAPTURE")
  if capture.len == 0: discard renderer.enableGamepads()
  var navigation: GamepadNavigation
  var blurred = false
  var origin = vec2(0, 0)
  var zoom = 1'f32
  while true:
    let now = (getMonoTime() - start).inMilliseconds
    let view = tiledViewport(bounds, origin, zoom)
    canvas.clear()
    let draw = canvas.drawTiledMap(cache, view, now)
    if capture.len > 0: renderer.requestFrameCapture()
    renderer.renderLayered(canvas.paintCommands(NodeId(1), bounds), cosmic, fonts)
    if capture.len > 0:
      let image = renderer.capturedFrame().get()
      RasterImage(width: image.width, height: image.height,
        pixels: image.pixels).writePpm(capture)
      return

    var scheduler = initFrameScheduler()
    draw.requestNextFrame(scheduler, now.float64 / 1000)
    while true:
      let timeout = scheduler.waitTimeoutMs((getMonoTime() - start).inMilliseconds.float64 / 1000)
      var event: Sdl3Event
      if timeout == 0 or not renderer.waitEventTimeout(event, timeout): break
      case event.kind
      of sekQuit: return
      of sekExpose, sekResize: break
      of sekBlur:
        blurred = true
        navigation.reset()
      of sekFocus:
        blurred = false
      of sekKeyDown, sekGamepad:
        if blurred: continue
        var command: string
        if event.kind == sekKeyDown:
          command = event.key.toLowerAscii()
        elif event.gamepad.kind == gekButtonDown and event.gamepad.button == gbWest:
          command = "z"
        else:
          command = case navigation.navigationAction(event.gamepad)
            of gpaActivate: " "
            of gpaCancel: "escape"
            of gpaUp: "arrowup"
            of gpaDown: "arrowdown"
            of gpaLeft: "arrowleft"
            of gpaRight: "arrowright"
            else: continue
        case command
        of "escape": return
        of " ": m.setLayerVisible(1, not m.layerAt(1).visible)
        of "z": zoom = if zoom == 1: 2 else: 1
        of "arrowleft": origin.x -= tileSize / 2
        of "arrowright": origin.x += tileSize / 2
        of "arrowup": origin.y -= tileSize / 2
        of "arrowdown": origin.y += tileSize / 2
        else: continue
        origin.x = clamp(origin.x, 0, (m.width * m.tileWidth).float32 - windowW / zoom)
        origin.y = clamp(origin.y, 0, (m.height * m.tileHeight).float32 - windowH / zoom)
        break
      else: discard

when isMainModule: run()
