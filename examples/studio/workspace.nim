# SPDX-License-Identifier: Apache-2.0

import std/[options, strutils]
import clay_board_style_system
import ./[controls, color_lab, pixel_studio, motion_lab]

type
  Scene* = enum
    colors, pixels, motion
  Studio* = object
    scene*: Scene
    lab*: ColorLab
    editor*: PixelStudio
    kinetic*: MotionLab
    start: Option[Vec2]

const
  names = ["Color Lab", "Pixel Studio", "Motion Lab"]
  tips = ["Drag to compare", "Z Undo stroke", "Space Play / pause"]
  features = [(when defined(cbssGpuBgfx): "SDL3 + bgfx  /  GPU color matrix"
              else: "Canvas layers  /  Color matrix"), "RasterSurface  /  Partial updates",
              "RasterSurface  /  Owned frames"]

proc newStudio*(): Studio =
  result.lab.reset()
  result.editor = newPixelStudio()
  result.kinetic = newMotionLab()

func tab(i: int): Rect =
  Rect(x: 300 + i.float32 * 148, y: 20, w: 142, h: 40)

proc release*(studio: var Studio) =
  studio.start = none(Vec2)

func dragging*(studio: Studio): bool =
  studio.start.isSome

func studioCursor*(studio: Studio; position: Vec2): CursorKind =
  # Keep the tool cursor until the drag ends, even over another control.
  let p = studio.start.get(position)
  if artboard.contains(p):
    return if studio.scene == pixels: ckCrosshair else: ckEwResize
  for scene in Scene:
    if tab(scene.ord).contains(p): return ckPointer
  if pair(0, 540).contains(p) or pair(1, 540).contains(p): return ckPointer
  if studio.scene == pixels:
    if studio.editor.overPixelTool(p): return ckPointer
  else:
    if upperTrack.onSlider(p) or lowerTrack.onSlider(p): return ckEwResize
    for i in 0 .. 3:
      if pair(i, 250).contains(p): return ckPointer
  ckDefault

proc select*(studio: var Studio; scene: Scene) =
  studio.release()
  studio.scene = scene

proc press*(studio: var Studio; p: Vec2) =
  for scene in Scene:
    if tab(scene.ord).contains(p):
      studio.select(scene)
      return
  studio.release()
  if studio.studioCursor(p) in {ckCrosshair, ckEwResize}:
    studio.start = some(p)
  case studio.scene
  of colors: studio.lab.press(p)
  of pixels: studio.editor.press(p)
  of motion: studio.kinetic.press(p)

proc drag*(studio: var Studio; p: Vec2) =
  if studio.start.isNone: return
  let start = studio.start.get
  case studio.scene
  of colors: studio.lab.drag(start, p)
  of pixels:
    if artboard.contains(start): studio.editor.drag(p)
  of motion: studio.kinetic.drag(start, p)

proc key*(studio: var Studio; key: string) =
  case key.toLowerAscii
  of "1", "2", "3": studio.select(Scene(ord(key[0]) - ord('1')))
  of "arrowleft": studio.select(Scene((studio.scene.ord + 2) mod 3))
  of "arrowright": studio.select(Scene((studio.scene.ord + 1) mod 3))
  of " ":
    if studio.scene == motion: studio.kinetic.playing = not studio.kinetic.playing
  of "z":
    if studio.scene == pixels:
      studio.release()
      studio.editor.undo()
  else: discard

func animating*(studio: Studio): bool =
  studio.scene == motion and studio.kinetic.playing

proc draw*(studio: var Studio; c: Canvas2D; seconds: float32) =
  c.clear()
  c.fillRect(rect(0, 79, windowWidth, 1), swatch(rule))
  for i in 0 .. 2:
    c.fillRect(rect(32 + i.float32 * 9, 24 + (i mod 2).float32 * 6, 8, 26),
      swatch(studioAccent), 4)
  c.caption("CBSS Studio", 70, 22, 23, ink, 780)
  for i, name in names:
    let box = tab(i)
    let active = i == studio.scene.ord
    if active: c.fillRect(box, swatch(ink), 20)
    c.caption($(i + 1), box.x + 17, 31, 13, if active: 0xFF996E else: muted, 720)
    c.caption(name, box.x + 37, 30, 14, if active: 0xFFFFFF else: ink, 640)
  c.caption("V0.8  /  DEMOS", 882, 31, 13, muted, 700)
  case studio.scene
  of colors: studio.lab.draw(c)
  of pixels: studio.editor.draw(c)
  of motion:
    studio.kinetic.advance(seconds)
    studio.kinetic.draw(c)
  c.fillRect(rect(32, 610, 976, 1), swatch(rule))
  c.caption(features[studio.scene.ord], 32, 627, 14, muted, 600)
  c.caption(tips[studio.scene.ord], 526, 627, 14, muted)
  c.caption("1 / 2 / 3 Switch", panelX, 627, 14, muted)
  c.caption("Esc Quit", 932, 627, 14, muted)
