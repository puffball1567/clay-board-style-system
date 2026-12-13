# SPDX-License-Identifier: Apache-2.0
import std/unittest
import clay_board_style_system
import ../../examples/studio/workspace

suite "CBSS Studio":
  test "cursors follow the current tool even when the pointer stays still":
    var app = newStudio()
    let point = vec2(300, 260)
    check app.studioCursor(point) == ckEwResize
    check app.studioCursor(vec2(340, 32)) == ckPointer
    check app.studioCursor(vec2(735, 402)) == ckEwResize
    check app.studioCursor(vec2(825, 270)) == ckPointer
    check app.studioCursor(vec2(804, 550)) == ckPointer
    check app.studioCursor(vec2(805, 187)) == ckDefault
    app.key("2")
    check app.studioCursor(point) == ckCrosshair
    check app.studioCursor(vec2(754, 260)) == ckPointer
    check app.studioCursor(vec2(795, 260)) == ckDefault
    check app.studioCursor(vec2(805, 420)) == ckDefault
    app.press(point)
    check app.studioCursor(vec2(805, 420)) == ckCrosshair
    app.release()
    check app.studioCursor(vec2(805, 420)) == ckPointer
    app.key("3")
    check app.studioCursor(point) == ckEwResize
    app.press(vec2(1009, 482))
    check app.dragging
    check app.studioCursor(vec2(805, 550)) == ckEwResize
    app.release()
    check app.studioCursor(vec2(805, 550)) == ckPointer

  test "comparison and sliders clamp while dragging beyond the panel":
    var app = newStudio()
    app.press(vec2(100, 320))
    app.drag(vec2(1200, 320))
    check app.lab.split == 1
    app.drag(vec2(0, 320))
    check app.lab.split == 0
    app.release()
    app.drag(vec2(250, 320))
    check app.lab.split == 0
    app.press(vec2(800, 400))
    app.drag(vec2(500, 400))
    check app.lab.strength == 0
    app.press(vec2(911, 315))
    check app.lab.preset == 3
    app.press(vec2(935, 557))
    check app.lab.preset == 0
    check app.lab.strength > 0 and app.lab.split > 0

  test "a whole stroke is one undo and skipped motion events leave no gaps":
    var app = newStudio()
    app.press(vec2(505, 40))
    check app.scene == pixels
    let image = app.editor.surface
    let initial = image.pixels
    app.press(vec2(40, 110))
    check image.dirtyRegions == @[rasterRegion(0, 0, 24, 24)]
    app.drag(vec2(703, 110))
    app.release()
    for x in 0 ..< 28:
      check image.pixels[x * 24 * 4] == 0x81
    app.key("z")
    check image.pixels == initial
    app.press(vec2(810, 565))
    check image.pixels != initial
    app.press(vec2(920, 565))
    check image.pixels == initial

  test "tab changes cancel drags and retain each tool's state":
    var app = newStudio()
    app.key("2")
    app.press(vec2(756, 262))
    app.drag(vec2(420, 130))
    check app.editor.color == 0
    let before = app.editor.surface.revision
    app.key("ArrowRight")
    app.key("ArrowLeft")
    app.drag(vec2(48, 125))
    check app.editor.surface.revision == before
    check app.editor.color == 0
    app.key("1")
    app.key("ArrowLeft")
    check app.scene == motion
    app.key("ArrowRight")
    check app.scene == colors

  test "motion stops publishing while paused and redraws after editing":
    var app = newStudio()
    let c = newCanvas2D()
    app.key("3")
    check app.animating
    app.draw(c, 0)
    let image = app.kinetic.surface
    let initial = image.pixels
    app.draw(c, 0.04)
    check image.pixels != initial
    app.key(" ")
    check not app.animating
    let paused = image.revision
    app.draw(c, 1)
    check image.revision == paused
    app.press(vec2(935, 560))
    app.draw(c, 1)
    check image.pixels == initial
    app.press(vec2(200, 260))
    app.drag(vec2(800, 260))
    check app.kinetic.twist == 1
    app.draw(c, 1)
    check image.pixels != initial
    app.key("2")
    app.draw(c, 1)
    check image.revision == paused + 2

  test "paused patterns redraw at both twist limits":
    var app = newStudio()
    app.key("3")
    app.key(" ")
    let canvas = newCanvas2D()
    for pattern in 0 .. 3:
      app.press(vec2(800 + float32(pattern mod 2 * 136), 270 + float32(pattern div 2 * 52)))
      check app.kinetic.pattern == pattern
      app.press(vec2(150, 300))
      for x in [0'f32, 900'f32]:
        let before = app.kinetic.surface.revision
        app.drag(vec2(x, 300))
        app.draw(canvas, 0)
        check app.kinetic.surface.revision == before + 1

resetOutputFormatters()
