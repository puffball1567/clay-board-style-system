## A small animated garden. The application supplies the atlas in memory.
import std/[monotimes, options, os, strutils, times]
import clay_board_style_system
import ./garden_assets
import clay_board_style_system/backends/ppm/raster
import clay_board_style_system/backends/sdl3/renderer
import clay_board_style_system/runtime/[tiled_map, tiled_map_cache, tiled_map_canvas]
import clay_board_style_system/text/[cosmic_text_engine, font_registry]

const
  windowW = 720
  windowH = 432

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
