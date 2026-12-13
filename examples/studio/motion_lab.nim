# SPDX-License-Identifier: Apache-2.0

import std/math
import clay_board_style_system
import ./controls

const
  patterns = ["Bloom", "Orbit", "Ripple", "Star"]
  speedBar = track(388)
  twistBar = track(468)
  w = int(artboard.w)
  h = int(artboard.h)
  tau = 2 * PI.float32

type MotionLab* = object
  playing*: bool
  pattern*: int
  phase*, speed*, twist*: float32
  surface*: RasterSurface
  pending: bool

proc newMotionLab*(): MotionLab =
  MotionLab(playing: true, speed: 0.4, twist: 0.56, pending: true,
    surface: newRasterSurface(w, h))

proc advance*(lab: var MotionLab; seconds: float32) =
  if lab.playing:
    lab.phase = (lab.phase + seconds * (0.15'f32 + 1.5'f32 * lab.speed)) mod tau
    lab.pending = true

proc drag*(lab: var MotionLab; start, p: Vec2) =
  if speedBar.contains(start):
    lab.speed = speedBar.fraction(p.x)
  elif twistBar.contains(start) or artboard.contains(start):
    lab.twist = (if artboard.contains(start): artboard else: twistBar).fraction(p.x)
    lab.pending = true

proc press*(lab: var MotionLab; p: Vec2) =
  for i in 0 ..< patterns.len:
    if pair(i, 250).contains(p):
      lab.pattern = i
      lab.pending = true
  if pair(0, 540).contains(p): lab.playing = not lab.playing
  if pair(1, 540).contains(p):
    lab.phase = 0
    lab.pending = true
  lab.drag(p, p)

proc publishPattern(lab: var MotionLab) =
  # Adjacent curves deposit light in the same pixels. Hand the finished
  # RGBA frame to RasterSurface without another full image copy.
  var pixels = newSeqUninit[uint8](w * h * 4)
  for i in countup(0, pixels.high, 4):
    pixels[i] = 10
    pixels[i + 1] = 13
    pixels[i + 2] = 33
    pixels[i + 3] = 255
  let petals = [5, 2, 3, 8][lab.pattern]
  let phase = lab.phase
  for ring in 0 ..< 52:
    let u = ring.float32 / 51
    let rotation = u * (0.12'f32 + lab.twist * 1.9'f32) + phase
    let hue = u * 4 - phase
    let light = [0.59'f32 + 0.41'f32 * cos(hue + 2),
      0.56'f32 + 0.44'f32 * cos(hue), 0.83'f32 + 0.17'f32 * cos(hue - 2)]
    var prev: Vec2
    for k in 0 .. 360:
      let a = k.float32 * tau / 360
      let radius = 118 + 43 * u + 46 * cos(a * petals.float32 + phase * 2) +
        12 * sin(a * 3 + u * 8 - phase)
      let pos = vec2(336 + radius * cos(a + rotation) * 1.24'f32,
        240 + radius * sin(a + rotation))
      if k > 0:
        let steps = max(1, ceil(max(abs(pos.x - prev.x), abs(pos.y - prev.y))).int)
        for j in 0 ..< steps:
          let t = j.float32 / steps.float32
          let x = prev.x + t * (pos.x - prev.x)
          let y = prev.y + t * (pos.y - prev.y)
          let ix = x.int
          let iy = y.int
          for dy in 0 .. 1:
            for dx in 0 .. 1:
              let energy = 174 * (1 - abs(x - float32(ix + dx))) *
                (1 - abs(y - float32(iy + dy)))
              let offset = ((iy + dy) * w + ix + dx) * 4
              for channel in 0 .. 2:
                pixels[offset + channel] = uint8(min(255,
                  int(pixels[offset + channel]) + int(light[channel] * energy)))
      prev = pos
  lab.surface.replaceOwnedPixels(pixels)
  lab.surface.publish()
  lab.pending = false

proc draw*(lab: var MotionLab; c: Canvas2D) =
  if lab.pending: lab.publishPattern()
  c.drawRasterSurface(lab.surface, artboard)
  c.panel("03 / MOTION LAB", "Light trails", "Drag left or right to twist.")
  c.caption("Pattern", panelX, 221, 14, ink, 650)
  for i, label in patterns: c.button(pair(i, 250), label, i == lab.pattern)
  c.slider(speedBar, "Speed", percent(lab.speed), lab.speed)
  c.slider(twistBar, "Twist", percent(lab.twist), lab.twist)
  c.button(pair(0, 540), if lab.playing: "Pause" else: "Play", true)
  c.button(pair(1, 540), "Rewind")
