import std/options
import ../../core/[geometry, node]
import ../../hit/hit_test
import ../../input/[events, touch_gestures]
import ../../runtime/[text_focus, ui_root]

type
  TextHold = object
    target: NodeId
    sample: InputEvent
    deadline: uint64

  MenuPress = object
    sample: InputEvent
    item: Option[int]
    target: Option[NodeId]

  TouchEditing* = object
    hold: Option[TextHold]
    menuPress: Option[MenuPress]

proc sameFinger(a, b: InputEvent): bool =
  a.touchDeviceId == b.touchDeviceId and a.pointer.isSome and b.pointer.isSome and
    a.pointer.get.deviceId == b.pointer.get.deviceId

proc reset*(editing: var TouchEditing) =
  editing = TouchEditing()

proc nextTextHold*(editing: TouchEditing): Option[uint64] =
  if editing.hold.isSome:
    result = some(editing.hold.get.deadline)

proc beginTextHold*(
    editing: var TouchEditing; ui: UiRoot; target: NodeId; sample: InputEvent
) =
  if ui.isValidTextInputTarget(target) and
      ui.tree.semanticInfo(target).role != arPasswordText and
      sample.position.isSome and sample.pointer.isSome and
      sample.timestamp <= uint64.high - defaultLongPressDelayNs:
    editing.hold = some(TextHold(target: target, sample: sample,
      deadline: sample.timestamp + defaultLongPressDelayNs))

proc pumpTextHold*(
    editing: var TouchEditing; interaction: var InteractionState;
    ui: UiRoot; regions: openArray[HitRegion]; viewport: Size; nowNs: uint64
): bool =
  if editing.hold.isNone:
    return
  let hold = editing.hold.get
  if not ui.isValidTextInputTarget(hold.target) or
      not ui.tree.isWithinFocusScope(hold.target) or ui.tree.isInert(hold.target) or
      interaction.focusedTarget != some(hold.target) or
      not interaction.hasTouchContact(hold.sample):
    editing.hold = none(TextHold)
    return
  if nowNs < hold.deadline:
    return
  editing.hold = none(TextHold)

  let canceled = interaction.cancelTouchContacts(ui.tree, regions, nowNs, addr ui.scroll)
  discard ui.handleEvents(interaction, canceled)
  discard ui.reconcilePointerCapture(interaction)
  if not ui.isValidTextInputTarget(hold.target) or
      not ui.tree.isWithinFocusScope(hold.target) or ui.tree.isInert(hold.target):
    return true
  let point = hold.sample.position.get
  var menuEvent = contextMenuEvent(point, 3)
  menuEvent.pointer = hold.sample.pointer
  menuEvent.timestamp = nowNs
  let hit = ui.textControlHitAtPoint(regions, point)
  let local = if hit.isSome and hit.get.node == hold.target: some(hit.get.local)
    else: none(Vec2)
  let outcome = ui.dispatchEvent(DispatchResult(target: some(hold.target), local: local, event: menuEvent))
  if not outcome.handled and not outcome.preventDefault and
      ui.isValidTextInputTarget(hold.target) and ui.tree.isWithinFocusScope(hold.target) and
      not ui.tree.isInert(hold.target):
    if ui.defaultContextMenuNode.isNone and ui.tree.root.isSome:
      discard ui.mountDefaultContextMenu(NodeHandle(root: ui, id: ui.tree.root.get))
    let menu = ui.defaultContextMenuRect()
    var top = point.y + 8
    for region in regions:
      if region.node == hold.target and region.kind == hrContent:
        let below = region.rect.y + region.rect.h + 4
        let above = region.rect.y - menu.h - 4
        top = if below + menu.h > viewport.h and above >= 0: above else: below
        break
    let position = vec2(clamp(point.x, 0'f32, max(0'f32, viewport.w - menu.w)),
      clamp(top, 0'f32, max(0'f32, viewport.h - menu.h)))
    discard ui.showDefaultContextMenu(some(hold.target), position)
  true

proc trackTextHold*(
    editing: var TouchEditing; interaction: var InteractionState;
    ui: UiRoot; regions: openArray[HitRegion]; viewport: Size; input: InputEvent
): bool =
  if editing.hold.isNone:
    return
  let hold = editing.hold.get
  case input.kind
  of iekPointerDown, iekTouchStart, iekWheel:
    editing.hold = none(TextHold)
  of iekTouchCancel, iekTouchEnd, iekTouchMove:
    if not input.sameFinger(hold.sample):
      return
    let start = hold.sample.position.get
    let position = input.position.get(start)
    if input.kind == iekTouchCancel or
        abs(start.x - position.x) + abs(start.y - position.y) >= dragStartThreshold:
      editing.hold = none(TextHold)
    elif input.kind == iekTouchEnd:
      result = editing.pumpTextHold(interaction, ui, regions, viewport, input.timestamp)
      editing.hold = none(TextHold)
  else:
    discard

proc dispatchTextMenu*(editing: var TouchEditing; ui: UiRoot; input: InputEvent): bool =
  if not ui.defaultContextMenuOpen or input.position.isNone:
    editing.menuPress = none(MenuPress)
    return
  let point = input.position.get
  case input.kind
  of iekTouchStart:
    if ui.containsDefaultContextMenuPoint(point):
      if editing.menuPress.isNone:
        editing.menuPress = some(MenuPress(sample: input, item: ui.defaultContextMenuItemAt(point),
          target: ui.defaultContextMenuTarget))
      return true
    discard ui.closeDefaultContextMenu()
  of iekTouchMove, iekTouchEnd, iekTouchCancel:
    if editing.menuPress.isSome and input.sameFinger(editing.menuPress.get.sample):
      let press = editing.menuPress.get
      if input.kind == iekTouchEnd and press.item.isSome and
          press.target == ui.defaultContextMenuTarget and ui.defaultContextMenuItemAt(point) == press.item:
        discard ui.activateDefaultContextMenuAt(point)
      if input.kind != iekTouchMove:
        editing.menuPress = none(MenuPress)
      return true
  of iekPointerDown:
    if ui.containsDefaultContextMenuPoint(point):
      discard ui.activateDefaultContextMenuAt(point)
      return true
    discard ui.closeDefaultContextMenu()
  else:
    discard
