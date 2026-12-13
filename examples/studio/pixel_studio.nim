# SPDX-License-Identifier: Apache-2.0

import clay_board_style_system
import ./controls

const
  cell = 24
  columns = int(artboard.w) div cell
  rows = int(artboard.h) div cell
  palette = [0x24213D, 0x644AB6, 0x9283E4, 0x81DCD6, 0xF3EDDE,
             0xFFF6AE, 0xFFAA44, 0xF7665E, 0xF898AE, 0x60404C]
  cat = [
    "  00        00  ",
    " 0600      0060 ",
    " 06860000006860 ",
    " 06666666666660 ",
    "0666666446666660",
    "0660064444600660",
    "0660064444600660",
    "0688444004448860",
    " 06444044044460 ",
    "  007777777700  ",
    "  060665566060  ",
    " 06604455440660 ",
    " 06604444440660 ",
    " 06440444044660 ",
    "  000000000000  "]

type
  Picture = array[rows, array[columns, uint8]]
  PixelStudio* = object
    surface*: RasterSurface
    image: Picture
    history: seq[Picture]
    color*: int
    grid*: bool
    lastX, lastY: int
    drawing: bool

func kitten(): Picture =
  for y in 0 ..< rows:
    for x in 0 ..< columns:
      result[y][x] = if y < 12: 1 elif y < 17: 2 elif y == 17: 8 else: 9
  for (x, y) in [(3, 4), (22, 2), (24, 9), (4, 12)]:
    for i in -1 .. 1:
      result[y + i][x] = 5
      result[y][x + i] = 5
  for (x, y) in [(1, 8), (6, 1), (12, 3), (16, 1), (23, 6), (26, 3), (5, 7)]:
    result[y][x] = 4
  for y, line in cat:
    for x, ch in line:
      if ch != ' ': result[y + 3][x + 6] = uint8(ord(ch) - ord('0'))
  for x in 20 .. 24:
    result[16][x] = 0
    result[17][x] = 6
    result[18][x] = 0
  for y in 14 .. 16:
    result[y][24] = 0
    result[y][25] = 6
    result[y][26] = 0
  result[13][25] = 0
  result[17][25] = 6
  result[17][26] = 0
  result[18][25] = 0

proc paintCell(editor: var PixelStudio; x, y: int; index: uint8) =
  let value = palette[index]
  let channels = [uint8(value shr 16), uint8((value shr 8) and 255),
    uint8(value and 255), 255'u8]
  var tile: array[cell * cell * 4, uint8]
  for i in 0 ..< tile.len: tile[i] = channels[i mod 4]
  editor.image[y][x] = index
  editor.surface.updateRegion(rasterRegion(x * cell, y * cell, cell, cell), tile)

proc replace(editor: var PixelStudio; picture: Picture; initialize = false) =
  for y, line in picture:
    for x, index in line:
      if initialize or editor.image[y][x] != index: editor.paintCell(x, y, index)
  editor.surface.publish()

proc newPixelStudio*(): PixelStudio =
  result.surface = newRasterSurface(int(artboard.w), int(artboard.h))
  result.color = 3
  result.grid = true
  result.replace(kitten(), initialize = true)

proc remember(editor: var PixelStudio) =
  if editor.history.len == 32: editor.history.delete(0)
  editor.history.add editor.image

proc undo*(editor: var PixelStudio) =
  if editor.history.len > 0: editor.replace(editor.history.pop())

func paletteBox(index: int): Rect =
  Rect(x: panelX + float32(index mod 5 * 54), y: 252 + float32(index div 5 * 54),
    w: 48, h: 48)

func overPixelTool*(editor: PixelStudio; p: Vec2): bool =
  for i in 0 ..< palette.len:
    if paletteBox(i).contains(p): return true
  pair(1, 400).contains(p) or
    (editor.history.len > 0 and pair(0, 400).contains(p))

proc drag*(editor: var PixelStudio; p: Vec2) =
  if not artboard.contains(p):
    editor.lastX = -1
    return
  let x = int(p.x - artboard.x) div cell
  let y = int(p.y - artboard.y) div cell
  if editor.lastX < 0:
    editor.lastX = x
    editor.lastY = y
  let dx = x - editor.lastX
  let dy = y - editor.lastY
  let steps = max(1, max(abs(dx), abs(dy)))
  for i in 1 .. steps:
    let cx = editor.lastX + dx * i div steps
    let cy = editor.lastY + dy * i div steps
    if editor.image[cy][cx] != editor.color.uint8:
      if not editor.drawing:
        editor.remember()
        editor.drawing = true
      editor.paintCell(cx, cy, editor.color.uint8)
  editor.surface.publish()
  editor.lastX = x
  editor.lastY = y

proc press*(editor: var PixelStudio; p: Vec2) =
  if artboard.contains(p):
    editor.lastX = -1
    editor.drawing = false
    editor.drag(p)
    return
  for i in 0 ..< palette.len:
    if paletteBox(i).contains(p): editor.color = i
  if pair(0, 400).contains(p): editor.undo()
  if pair(1, 400).contains(p): editor.grid = not editor.grid
  if pair(0, 540).contains(p):
    editor.remember()
    editor.replace(default(Picture))
  if pair(1, 540).contains(p):
    editor.remember()
    editor.replace(kitten())

proc draw*(editor: PixelStudio; c: Canvas2D) =
  c.drawRasterSurface(editor.surface, artboard)
  if editor.grid:
    for i in 1 ..< columns:
      c.fillRect(rect(artboard.x + float32(i * cell), artboard.y, 1, artboard.h),
        rgba(0, 0, 0, 0.14))
    for i in 1 ..< rows:
      c.fillRect(rect(artboard.x, artboard.y + float32(i * cell), artboard.w, 1),
        rgba(0, 0, 0, 0.14))
  c.panel("02 / PIXEL STUDIO", "Lucky cat", "Pick a color and drag to paint.")
  c.caption("Palette", panelX, 221, 14, ink, 650)
  for i, color in palette:
    let box = paletteBox(i)
    c.fillRect(box, swatch(color), 9)
    if i == editor.color:
      c.strokeRect(box, swatch(ink), 3, 9)
      c.fillRect(rect(box.x + 17, box.y + 17, 14, 14), swatch(ink), 7)
      c.fillRect(rect(box.x + 20, box.y + 20, 8, 8), swatch(paper), 4)
  c.caption("Tools", panelX, 370, 14, ink, 650)
  c.button(pair(0, 400), "Undo", disabled = editor.history.len == 0)
  c.button(pair(1, 400), "Grid", editor.grid)
  c.caption("28 x 20 cells / " & $editor.history.len & " undo steps", panelX, 466, 14, muted)
  c.button(pair(0, 540), "Clear")
  c.button(pair(1, 540), "Restore cat")
