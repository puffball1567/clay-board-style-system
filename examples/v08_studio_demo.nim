# SPDX-License-Identifier: Apache-2.0

import std/[monotimes, options, os, times]
import clay_board_style_system
import clay_board_style_system/backends/ppm/raster
import clay_board_style_system/backends/sdl3/renderer
import ./studio/[controls, workspace]
when defined(cbssGpuBgfx):
  import ./studio/gpu_filter

proc run() =
  var studio = newStudio()
  let capture = getEnv("CBSS_STUDIO_CAPTURE")
  case getEnv("CBSS_STUDIO_SCENE")
  of "", "color": discard
  of "pixel": studio.select(pixels)
  of "motion": studio.select(motion)
  else: raise newException(ValueError, "CBSS_STUDIO_SCENE accepts color, pixel or motion")

  var fonts = initFontRegistry()
  fonts.addFallbackFamily("DejaVu Sans")
  fonts.addFallbackFamily("sans-serif")
  var cosmic = initCosmicTextEngine(fonts)
  defer: cosmic.close()
  var renderer = initSdl3Renderer("CBSS Studio", windowWidth, windowHeight, resizable = false)
  defer: renderer.close()
  when defined(cbssGpuBgfx):
    let gpu = renderer.installStudioFilter()
    defer: renderer.closeStudioFilter(gpu)

  let c = newCanvas2D()
  var previous = getMonoTime()
  var pointerPos = vec2(-1, -1)
  while true:
    let now = getMonoTime()
    let elapsed = min(0.05'f32, (now - previous).inMicroseconds.float32 / 1e6'f32)
    previous = now
    studio.draw(c, if capture.len > 0: 0'f32 else: elapsed)
    if capture.len > 0: renderer.requestFrameCapture()
    renderer.render(c.paintCommands(NodeId(1), rect(0, 0, windowWidth, windowHeight)),
      cosmic, fonts, swatch(paper))
    when defined(cbssGpuBgfx):
      if capture.len > 0 and studio.scene == colors and not gpu.applied:
        raise newException(IOError, "Color Lab did not run the bgfx pass")
    if capture.len > 0:
      let frame = renderer.capturedFrame().get()
      RasterImage(width: frame.width, height: frame.height, pixels: frame.pixels).writePpm(capture)
      return

    var changed = false
    while not changed:
      let wait = if studio.animating: max(0, 17 - (getMonoTime() - now).inMilliseconds.int) else: -1
      var event: Sdl3Event
      if not renderer.waitEventTimeout(event, wait):
        if studio.animating: break
        continue
      while true:
        case event.kind
        of sekQuit: return
        of sekKeyDown:
          if event.key == "Escape": return
          if not event.repeat:
            studio.key(event.key)
            changed = true
        of sekPointerDown:
          pointerPos = vec2(event.buttonX, event.buttonY)
          if event.button == 1:
            studio.press(pointerPos)
            changed = true
        of sekPointerMove:
          pointerPos = vec2(event.x, event.y)
          if studio.dragging:
            studio.drag(pointerPos)
            changed = true
        of sekPointerUp:
          pointerPos = vec2(event.buttonX, event.buttonY)
          if event.button == 1 and studio.dragging:
            studio.drag(pointerPos)
            studio.release()
            changed = true
        of sekPointerCancel, sekBlur: studio.release()
        of sekExpose, sekResize: changed = true
        else: discard
        renderer.setCursor(studio.studioCursor(pointerPos))
        if not renderer.pollEvent(event): break

when isMainModule:
  run()
