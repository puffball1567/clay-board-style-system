## Routing for forms and mixed UI/Canvas hosts. Keep one navigation state
## per window and reset it on window blur.
import std/options
import ../core/node
import ../input/[events, gamepad]
import ./[focus, render_surface, text_focus, ui_root]

proc dispatchGamepad*(ui: UiRoot; state: var InteractionState;
                      navigation: var GamepadNavigation;
                      event: GamepadEvent): bool =
  let action = navigation.navigationAction(event)
  discard ui.reconcileFocus(state)
  if state.focusedTarget.isSome and
      not ui.tree.isWithinFocusScope(state.focusedTarget.get):
    discard ui.setFocus(state, none(NodeId))
  if event.kind == gekButtonUp and event.button in {gbLeftShoulder, gbRightShoulder}:
    return false
  if action in {gpaPrevious, gpaNext}:
    return ui.moveTextControlFocus(state, if action == gpaNext: 1 else: -1)

  # Focus wins over a pointer drag. An active modal also owns input before
  # its first focusable control is selected.
  let target =
    if state.focusedTarget.isSome: state.focusedTarget
    elif ui.tree.focusScopeRoot.isSome: ui.tree.focusScopeRoot
    else: state.pointerCaptureTarget
  if target.isSome:
    let id = target.get
    if not ui.tree.isValid(id) or not ui.tree.isWithinFocusScope(id) or
        ui.tree.isInert(id):
      return false
    let surface = ui.tree.nodes[id.nodeIndex].renderSurfaceId
    if surface.isSome and ui.surfaces.dispatchSurfaceGamepad(
        RenderSurfaceId(surface.get), event):
      return true
    if action == gpaNone: return false
    let key = case action
      of gpaActivate: "Enter"
      of gpaCancel: "Escape"
      of gpaUp: "ArrowUp"
      of gpaDown: "ArrowDown"
      of gpaLeft: "ArrowLeft"
      of gpaRight: "ArrowRight"
      else: return false
    if ui.handleEvent(DispatchResult(target: target,
        event: keyDownEvent(key).markFocusOwned(state))):
      return true
  case action
  of gpaLeft, gpaUp: ui.moveTextControlFocus(state, -1)
  of gpaRight, gpaDown: ui.moveTextControlFocus(state, 1)
  else: false
