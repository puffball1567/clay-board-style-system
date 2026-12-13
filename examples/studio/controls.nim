# SPDX-License-Identifier: Apache-2.0

import std/options
import clay_board_style_system

const
  windowWidth* = 1040
  windowHeight* = 664
  artboard* = Rect(x: 32, y: 104, w: 672, h: 480)
  panelX* = 744'f32
  panelWidth* = 264'f32
  ink* = 0x1B2127
  muted* = 0x62696F
  paper* = 0xF6F5F1
  rule* = 0xD9DAD5
  studioAccent* = 0xEB5027

func swatch*(value: int): Color =
  Color(r: float32(value shr 16) / 255, g: float32((value shr 8) and 255) / 255,
    b: float32(value and 255) / 255, a: 1)

proc caption*(c: Canvas2D; text: string; x, y, size: float32;
    color = ink; weight = 500'f32) =
  c.drawText(text, vec2(x, y), swatch(color), ComputedTextStyle(
    fontFamily: some("DejaVu Sans"), fontSize: some(size),
    fontWeight: some(weight), lineHeight: some(size + 5)))

proc panel*(c: Canvas2D; number, title, subtitle: string) =
  c.caption(number, panelX, 106, 12, studioAccent, 760)
  c.caption(title, panelX - 1, 130, 32, ink, 780)
  c.caption(subtitle, panelX, 177, 14, muted)
  c.fillRect(rect(panelX, 211, panelWidth, 1), swatch(rule))

func pair*(index: int; y: float32): Rect =
  Rect(x: panelX + float32(index mod 2) * 136, y: y + float32(index div 2) * 52,
    w: 128, h: 44)

proc button*(c: Canvas2D; box: Rect; label: string; selected = false;
    disabled = false) =
  c.fillRect(box, swatch(if selected: ink else: 0xFFFFFF), 9)
  if not selected:
    c.strokeRect(box, swatch(rule), 1, 9)
  c.caption(label, box.x + 15, box.y + 12, 14,
    if disabled: 0xA2A5A5 elif selected: 0xFFFFFF else: ink, 650)

func track*(y: float32): Rect =
  Rect(x: panelX, y: y, w: panelWidth, h: 30)

const
  upperTrack* = track(388)
  lowerTrack* = track(468)

func onSlider*(box: Rect; p: Vec2): bool =
  # The knob extends nine pixels past the track at either endpoint.
  p.x >= box.x - 9 and p.x < box.x + box.w + 9 and
    p.y >= box.y and p.y < box.y + box.h

func fraction*(box: Rect; x: float32): float32 =
  clamp((x - box.x) / box.w, 0'f32, 1'f32)

proc slider*(c: Canvas2D; box: Rect; label, value: string; amount: float32) =
  let y = box.y + box.h / 2
  let x = box.x + amount * box.w
  c.caption(label, box.x, box.y - 24, 14, ink, 650)
  c.caption(value, box.x + box.w - 46, box.y - 24, 14, muted, 600)
  c.fillRect(rect(box.x, y - 2, box.w, 4), swatch(rule), 2)
  c.fillRect(rect(box.x, y - 2, x - box.x, 4), swatch(studioAccent), 2)
  c.fillRect(rect(x - 9, y - 9, 18, 18), swatch(ink), 9)
  c.fillRect(rect(x - 3, y - 3, 6, 6), swatch(paper), 3)

proc percent*(amount: float32): string =
  $(int(amount * 100 + 0.5)) & "%"
