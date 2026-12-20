import std/[options, unicode]
import ../core/[color, declaration, geometry, node, rule, selector, style_value]
import ./ui_root

type TouchSelectionChrome* = object
  enabled*: bool
  dragAnchor*: Option[int]
  nodes: array[2, Option[NodeId]]
  centers: array[2, Option[Vec2]]
  styleIndex: Option[int]

proc touchSelectionBounds*(text: string; caret: int): tuple[first, last: int] =
  ## Select an ASCII word or one complete grapheme at the caret.
  if text.len == 0:
    return
  var index = 0
  let target = clamp(caret, 0, text.len - 1)
  while index < text.len:
    let next = index + max(1, text.graphemeLen(index))
    if next > target:
      result = (index, min(next, text.len))
      break
    index = next
  let asciiWord = {'a'..'z', 'A'..'Z', '0'..'9', '_'}
  if text[result.first] in asciiWord:
    while result.first > 0 and text[result.first - 1] in asciiWord:
      dec result.first
    while result.last < text.len and text[result.last] in asciiWord:
      result.last += max(1, text.graphemeLen(result.last))

proc beginHandleDrag*(
    chrome: var TouchSelectionChrome; point: Vec2; bounds: tuple[first, last: int]
): bool =
  var closest = 12'f32 * 12'f32
  var anchor = none(int)
  for index, center in chrome.centers:
    if center.isSome:
      let x = point.x - center.get.x
      let y = point.y - center.get.y
      let dist = x * x + y * y
      if dist <= closest:
        closest = dist
        anchor = some(if index == 0: bounds.last else: bounds.first)
  chrome.dragAnchor = anchor
  anchor.isSome

proc syncTouchSelection*(
    chrome: var TouchSelectionChrome; parent: NodeHandle; points: array[2, Option[Vec2]]
) =
  let root = parent.root
  let centers = if chrome.enabled: points else: [none(Vec2), none(Vec2)]
  if centers == chrome.centers:
    return
  chrome.centers = centers
  var rules: seq[StyleRule]
  for index, center in centers:
    if chrome.nodes[index].isNone and center.isSome:
      let node = root.box(parent = some(parent), groups = ["touch-selection-handle"])
      root.tree.setAccessibleHidden(node.id, true)
      chrome.nodes[index] = some(node.id)
    if chrome.nodes[index].isSome:
      let p = center.get(vec2(0, 0))
      rules.add rule(target(chrome.nodes[index].get), [
        decl("display", keyword(if center.isSome: "flex" else: "none")),
        decl("position", keyword("absolute")),
        decl("left", px(p.x - 5)),
        decl("top", px(p.y - 5)),
        decl("width", px(10)),
        decl("height", px(10)),
        decl("border-radius", px(5)),
        decl("background-color", colorValue(rgb(0.32, 0.68, 1))),
        decl("pointer-events", keyword("none"))
      ], priority = 910)
  let sheet = styleSheet(rules)
  if chrome.styleIndex.isSome and chrome.styleIndex.get < root.componentStyles.len:
    root.componentStyles[chrome.styleIndex.get] = sheet
  else:
    root.componentStyles.add sheet
    chrome.styleIndex = some(root.componentStyles.len - 1)
