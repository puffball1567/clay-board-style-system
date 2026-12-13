# SPDX-License-Identifier: Apache-2.0

import std/math
import clay_board_style_system
import clay_board_style_system/paint/layer_color_filter
import ./controls

type ColorLab* = object
  preset*: int
  strength*, split*: float32
  original: RasterSurface

const
  presets = ["Sunset", "Lagoon", "Sepia", "Mono"]
  strengthBar = upperTrack
  splitBar = lowerTrack

# Bake an original travel print once. Only the comparison clip and layer
# coefficients change while dragging.
proc landscape(): RasterSurface =
  const
    w = int(artboard.w)
    h = int(artboard.h)
  var data = newSeq[uint8](w * h * 4)
  var seed = 17'u32
  proc noise(): float32 =
    seed = seed * 1664525'u32 + 1013904223'u32
    float32(seed shr 16) / 65535
  proc mix(a, b: int; t: float32): Color =
    let u = swatch(a)
    let v = swatch(b)
    rgba(u.r + t * (v.r - u.r), u.g + t * (v.g - u.g), u.b + t * (v.b - u.b))
  for row in 0 ..< h:
    let ripple = (noise() - 0.5) * 18
    let water = row >= 291
    let depth = max(0, row - 291).float32 / 189
    let y = if water: 291 - depth * 235 + ripple * (0.4 + depth) else: float32(row)
    for col in 0 ..< w:
      let x = col.float32 + (if water: ripple * (0.5 + depth) else: 0'f32)
      let sun = (x - 462)^2 + (y - 143)^2 < 78 * 78
      var pixel = mix(0x5486A8, 0xFFE4BB, clamp(y / 215, 0'f32, 1'f32))
      if sun: pixel = swatch(0xFFF3C6)
      let ridge = 216 + 19 * sin(x / 55) + 9 * sin(x / 24) + 3 * sin(x / 7)
      if y > ridge: pixel = swatch(0xB58D8D)
      let dx = x - 248
      let slope = max(0'f32, abs(dx) - 18)
      let peak = 100 + slope * 0.77 - slope * slope * 0.00106 +
        2 * cos(x / 10) + sin(x / 3)
      if y > peak:
        let snow = 151 + 9 * sin((x - 248) / (y - 86) * 12) +
          5 * sin(x / 2) + 11 * cos(x / 11)
        let light = dx > (y - 99) * 0.42 + 5 * sin(y / 9)
        pixel = swatch(if y < snow:
          (if light: 0xFFF8DB else: 0xD5D2DD)
        elif light: 0xAC7181 else: 0x605C88)
      for band in 0 .. 2:
        let b = band.float32
        let hill = 233 + b * 22 + 24 * sin(x / 102 + b * 2) +
          6 * cos(x / 28 + b * 3) + 2 * sin(x / 7) - abs(x - 334) * 0.073
        if y > hill: pixel = swatch([0x535B79, 0x344B68, 0x19394D][band])
      if water:
        let glitter = sun and noise() > 0.15
        let tint = mix(0x6EB4BE, 0x11314A, depth)
        let k = if glitter: 0.22'f32 else: 0.50'f32 + depth * 0.31
        pixel.r += (tint.r - pixel.r) * k + ripple / 470
        pixel.g += (tint.g - pixel.g) * k + ripple / 470
        pixel.b += (tint.b - pixel.b) * k + ripple / 470
        # A distant sail and the narrow wake behind it give the lake scale.
        let sx = col - 178
        let sy = row - 324
        if sy in 0 .. 39:
          if sx in 1 .. (sy div 2): pixel = swatch(0xFFF1CD)
          if sx in (-(sy div 3)) .. -2: pixel = swatch(0xE5B696)
        if sy in 41 .. 44 and abs(sx - 3) < 62 - sy: pixel = swatch(0x102534)
        if sy in [45, 48, 52] and abs(sx + ripple.int) < 65 - sy:
          pixel = swatch(0xD2B394)
      let grain = (noise() - 0.5) * 0.055
      let offset = (row * w + col) * 4
      for i, channel in [pixel.r, pixel.g, pixel.b]:
        data[offset + i] = uint8(clamp((channel + grain) * 255, 0'f32, 255'f32))
      data[offset + 3] = 255
  result = newRasterSurface(w, h)
  result.replaceOwnedPixels(data)
  result.publish()

proc reset*(lab: var ColorLab) =
  if lab.original.isNil: lab.original = landscape()
  lab.preset = 0
  lab.strength = 0.85
  lab.split = 0.35

proc grade(lab: ColorLab): LayerColorFilter =
  let s = lab.strength
  case lab.preset
  of 0: colorMatrixFilter([1 + 0.36'f32 * s, 0, 0, 0.045'f32 * s,
      0, 1 - 0.27'f32 * s, 0, 0, 0, 0, 1 - 0.29'f32 * s, 0.045'f32 * s])
  of 1: hueRotateColorFilter(-48 * s)
  of 2: sepiaColorFilter(s)
  else: grayscaleColorFilter(s)

proc drag*(lab: var ColorLab; start, p: Vec2) =
  if artboard.contains(start):
    lab.split = artboard.fraction(p.x)
  elif splitBar.onSlider(start):
    lab.split = splitBar.fraction(p.x)
  elif strengthBar.onSlider(start):
    lab.strength = strengthBar.fraction(p.x)

proc press*(lab: var ColorLab; p: Vec2) =
  for i in 0 ..< presets.len:
    if pair(i, 250).contains(p): lab.preset = i
  if pair(0, 540).contains(p): lab.split = 0
  if pair(1, 540).contains(p): lab.reset()
  lab.drag(p, p)

proc draw*(lab: ColorLab; c: Canvas2D) =
  let cut = round(lab.split * artboard.w)
  let x = artboard.x + cut
  if cut > 0:
    c.drawRasterSurface(lab.original, artboard)
  if cut < artboard.w:
    c.pushClip(rect(x, artboard.y, artboard.w - cut, artboard.h))
    c.beginLayer(artboard, colorFilter = lab.grade())
    c.drawRasterSurface(lab.original, artboard)
    c.endLayer()
    c.popClip()
  if cut > 0 and cut < artboard.w:
    c.fillRect(rect(x - 1, artboard.y, 2, artboard.h), swatch(0xFFFFFF))
    c.fillRect(rect(x - 17, 327, 34, 34), swatch(0xFFFFFF), 17)
    for direction in [-1'f32, 1'f32]:
      c.strokePath([vec2(x + 5 * direction, 339), vec2(x + 10 * direction, 344),
        vec2(x + 5 * direction, 349)], swatch(ink), 2)
  for i, label in ["Original", presets[lab.preset]]:
    if (if i == 0: cut else: artboard.w - cut) > 110:
      let left = if i == 0: 50'f32 else: 600'f32
      c.fillRect(rect(left, 122, 86, 30), rgba(0.06, 0.08, 0.11, 0.72), 15)
      c.caption(label, left + 16, 128, 13, 0xFFFFFF, 650)
  c.panel("01 / COLOR LAB", "Lake at dusk", "Drag the divider to compare.")
  c.caption("Color preset", panelX, 221, 14, ink, 650)
  for i, name in presets: c.button(pair(i, 250), name, i == lab.preset)
  c.slider(strengthBar, "Intensity", percent(lab.strength), lab.strength)
  c.slider(splitBar, "Original area", percent(lab.split), lab.split)
  c.button(pair(0, 540), "Full effect")
  c.button(pair(1, 540), "Reset")
