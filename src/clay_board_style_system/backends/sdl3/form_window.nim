## Blocking, single-window host for event-driven forms and retained Canvas.
## Import explicitly to keep SDL out of the backend-independent API.
import std/[monotimes, options, times]

import ../../core/[color, diagnostics, geometry, node, style_resolver]
import ../../generated/default_properties
import ../../hit/hit_test
import ../../input/events
import ../../layout/[layout, scroll_state]
import ../../runtime/[focus, gamepad_navigation, render_surface, text_focus, ui_root]
import ../../text/[cosmic_text_engine, font_registry, text_engine]
import ../../vendor/sdl3
import ./[renderer, text_event_guard, touch_editing, touch_pan_queue]

type
  FormInput = object
    interaction: InteractionState
    composition: Option[NodeId]
    focusChangedAt: uint64
    blurred: bool
    navigation: GamepadNavigation
    editing: TouchEditing

proc dispatch(
    state: var FormInput; ui: UiRoot; regions: openArray[HitRegion];
    event: Sdl3Event; viewport: Size
) =
  let target = state.interaction.focusedTarget
  if event.isQueuedTextControlEvent and
      (state.blurred or event.isStaleTextControlEvent(state.focusChangedAt)):
    return
  let textFocused = target.isSome and ui.isValidTextInputTarget(target.get)
  template emitFocused(input: InputEvent) =
    if target.isSome:
      discard ui.handleEvent(DispatchResult(
        target: target, event: input.markFocusOwned(state.interaction)
      ))

  case event.kind
  of sekBlur:
    state.blurred = true
    state.navigation.reset()
    state.editing.reset()
    discard ui.closeDefaultContextMenu()
    let canceled = state.interaction.cancelTouchContacts(
      ui.tree, regions, event.timestamp, addr ui.scroll)
    discard ui.handleEvents(state.interaction, canceled)
    let pens = state.interaction.cancelPenContacts(ui.tree, regions,
      event.timestamp, addr ui.scroll)
    discard ui.handleEvents(state.interaction, pens)
    emitFocused(InputEvent(kind: iekBlur))
  of sekFocus:
    ui.invalidateClipboardText()
    if state.blurred:
      state.blurred = false
      emitFocused(InputEvent(kind: iekFocus))
  of sekPointerMove, sekPointerDown, sekPointerUp, sekPointerCancel, sekWheel,
      sekTouchStart, sekTouchMove, sekTouchEnd, sekTouchCancel,
      sekPenProximityIn, sekPenProximityOut, sekPenButtonDown, sekPenButtonUp:
    if state.blurred and (event.kind in {sekTouchStart, sekTouchMove, sekTouchEnd, sekTouchCancel} or
        (event.pointer.isSome and event.pointer.get.device in {pdkPenUnknown, pdkPenDirect, pdkPenIndirect})):
      return
    let input =
      if event.kind == sekWheel:
        var wheel = wheelEvent(vec2(event.wheelMouseX, event.wheelMouseY), event.scrollDelta())
        wheel.timestamp = event.timestamp
        some(wheel)
      else:
        event.pointerInputEvent()
    if input.isNone:
      return
    let pointerInput = input.get
    if state.editing.dispatchTextMenu(ui, pointerInput) or
        state.editing.trackTextHold(state.interaction, ui, regions, viewport, pointerInput):
      return
    if event.kind in {sekTouchMove, sekTouchEnd, sekTouchCancel} and
        not state.interaction.hasTouchContact(pointerInput):
      return
    let startsPress = event.kind == sekPointerDown or
      (event.kind == sekTouchStart and state.interaction.canStartPrimaryTouch)
    var hitTarget = none(NodeId)
    if startsPress:
      let hit = hitTest(regions, pointerInput.position.get)
      if hit.isSome:
        hitTarget = some(hit.get.node)
      if ui.closeOpenPopups(hitTarget):
        let stopped = state.interaction.stopTouchInertia(ui.tree, ui.scroll, event.timestamp)
        discard ui.handleEvents(state.interaction, stopped)
        return
    var dispatches = state.interaction.processInput(
      ui.tree, regions, pointerInput, ui.scroll
    )
    ui.normalizeTextControlDispatches(regions, dispatches)
    discard ui.handleEvents(state.interaction, dispatches)
    if startsPress:
      let textHit = ui.textControlHitAtPoint(regions, pointerInput.position.get)
      ui.normalizeTextControlFocus(state.interaction,
        if textHit.isSome: some(textHit.get.node) else: hitTarget)
      if event.kind == sekTouchStart and textHit.isSome:
        state.editing.beginTextHold(ui, textHit.get.node, pointerInput)
  of sekGamepad:
    if not state.blurred:
      discard ui.dispatchGamepad(state.interaction, state.navigation, event.gamepad)
  of sekKeyDown:
    if event.key == "Escape" and ui.closeDefaultContextMenu():
      state.editing.reset()
    elif event.key == "Tab" and not event.ctrl and not event.alt and not event.meta:
      discard ui.closeDefaultContextMenu()
      discard ui.moveTextControlFocus(state.interaction, if event.shift: -1 else: 1)
    elif not textFocused or not event.isPrintableTextKey:
      # The text controls already implement clipboard and editing shortcuts.
      emitFocused(keyDownEvent(event.key, ctrlKey = event.ctrl, altKey = event.alt,
        shiftKey = event.shift, metaKey = event.meta))
  of sekKeyUp:
    emitFocused(keyUpEvent(event.key, ctrlKey = event.ctrl, altKey = event.alt,
      shiftKey = event.shift, metaKey = event.meta))
  of sekTextInput:
    if textFocused and (state.composition.isNone or state.composition == target):
      emitFocused(textInputEvent(event.text))
    state.composition = none(NodeId)
  of sekCompositionStart:
    if textFocused:
      state.composition = target
      emitFocused(compositionStartEvent(event.text))
  of sekCompositionUpdate, sekCompositionEnd:
    if textFocused and state.composition == target:
      if event.kind == sekCompositionUpdate:
        emitFocused(compositionUpdateEvent(event.text))
      else:
        emitFocused(compositionEndEvent(event.text))
        state.composition = none(NodeId)
  else:
    discard

proc runFormWindow*(
    ui: UiRoot; title: string; width, height: int;
    resizable = true; clearColor = rgb(1, 1, 1);
    afterEvent: proc(event: Sdl3Event) = nil;
    captureFirstFrame: proc(layout: LayoutResult; frame: Sdl3CapturedFrame): bool = nil;
    gamepads = false; palmRejection = prDisabled
) =
  ## Owns SDL and the text engine until the window closes. Use on the main
  ## thread with no other SDL host active. The loop sleeps between event batches.
  ## The host restores the previous text engine and clipboard callbacks and
  ## unmounts the root's render surfaces on exit. Use a dedicated UiRoot.
  ## Return true from captureFirstFrame to exit after the first frame.
  var fonts = ui.fonts
  fonts.addFallbackFamily("Noto Sans")
  fonts.addFallbackFamily("Noto Sans CJK JP")
  var cosmic = initCosmicTextEngine(fonts)
  defer: cosmic.close()
  var renderer = initSdl3Renderer(title, width, height, resizable)
  defer: renderer.close()
  if gamepads and not renderer.enableGamepads():
    raise newException(IOError, "SDL3 gamepad initialization failed")

  let previousEngine = ui.textEngine
  let previousFonts = ui.fonts
  let previousReader = ui.clipboardTextProvider
  let previousWriter = ui.clipboardTextWriter
  defer:
    ui.configureTextLayout(previousEngine, previousFonts)
    ui.configureClipboardTextProvider(previousReader)
    ui.configureClipboardTextWriter(previousWriter)
  ui.configureTextLayout(cosmic.textEngine(), fonts)
  ui.configureClipboardTextProvider(proc(): string = clipboardText(1_048_576))
  ui.configureClipboardTextWriter(proc(text: string) = discard setClipboardText(text))

  var state = FormInput(interaction: initInteractionState(
    touchInertia = true, palmRejection = palmRejection))
  defer:
    discard ui.closeDefaultContextMenu()
    if not state.blurred:
      discard ui.setFocus(state.interaction, none(NodeId))
    ui.surfaces.unmountAllSurfaces()
  discard ui.reconcileFocus(state.interaction)
  var capture = not captureFirstFrame.isNil
  var regions: seq[HitRegion]
  while true:
    let ticks = SDL3.getTicksNS()
    let viewport = renderer.windowSize()
    discard state.editing.pumpTextHold(state.interaction, ui, regions, viewport, ticks)
    if ui.defaultContextMenuTarget.isSome and
        not ui.tree.isWithinFocusScope(ui.defaultContextMenuTarget.get):
      discard ui.closeDefaultContextMenu()
    ui.pumpSurfaceInputDeadlines(ticks)
    let scrolled = state.interaction.advanceTouchInertia(ui.tree, ui.scroll, ticks)
    discard ui.handleEvents(state.interaction, scrolled)
    discard ui.takeFrameRequest()
    discard ui.consumeInvalidation()
    var diagnostics: Diagnostics
    let styles = resolveTreeStyles(ui.tree, ui.styleSheets(), defaultProperties(),
      diagnostics, viewportSize = some(viewport),
      fontMetricsResolver = ui.textEngine.fontMetricsResolver(fonts))
    if diagnostics.hasErrors:
      raise newException(ValueError, "Form style resolution failed: " & $diagnostics.items)
    let layout = computeLayout(ui.tree, styles, viewport, ui.textEngine, fonts)
    ui.scroll.syncScrollState(ui.tree, styles, layout)
    ui.syncRenderSurfaces(styles, layout, renderer.pixelScale())
    let now = getMonoTime()
    discard ui.runRenderSurfaceFrames(now.ticks.float64 / 1e9)
    regions = buildHitRegions(ui.tree, layout, styles, ui.scroll)
    if capture:
      renderer.requestFrameCapture()
    renderer.render(ui.buildPaintCommands(styles, layout), cosmic, fonts, clearColor)

    var area = none(Rect)
    let target = state.interaction.focusedTarget
    if not state.blurred and target.isSome and ui.isValidTextInputTarget(target.get):
      for region in regions:
        if region.node == target.get:
          area = some(region.rect)
          break
    discard renderer.setTextInputArea(area)
    if capture:
      capture = false
      let frame = renderer.capturedFrame()
      if frame.isNone:
        raise newException(IOError, "SDL3 first frame capture failed")
      if captureFirstFrame(layout, frame.get):
        return

    var event: Sdl3Event
    var timeout = -1
    if ui.surfaces.needsSurfaceFrame() or ui.hasPendingInvalidation():
      timeout = max(0, 17 - int((getMonoTime() - now).inMilliseconds))
    var inputDeadline = ui.surfaces.nextSurfaceInputDeadline()
    for deadline in [state.interaction.nextTouchInertiaDeadline(), state.editing.nextTextHold()]:
      if deadline.isSome and (inputDeadline.isNone or deadline.get < inputDeadline.get):
        inputDeadline = deadline
    if inputDeadline.isSome:
      let current = SDL3.getTicksNS()
      let remaining = if inputDeadline.get > current: inputDeadline.get - current else: 0'u64
      let waitMs = remaining div 1_000_000 + uint64(remaining mod 1_000_000 != 0)
      let inputTimeout = min(waitMs, int32.high.uint64).int
      timeout = if timeout < 0: inputTimeout else: min(timeout, inputTimeout)
    if timeout >= 0:
      if not renderer.waitEventTimeout(event, timeout):
        continue
    elif not renderer.waitEvent(event):
      continue
    while true:
      if event.kind == sekQuit:
        let canceled = state.interaction.cancelTouchContacts(
          ui.tree, regions, event.timestamp, addr ui.scroll)
        discard ui.handleEvents(state.interaction, canceled)
        let pens = state.interaction.cancelPenContacts(ui.tree, regions,
          event.timestamp, addr ui.scroll)
        discard ui.handleEvents(state.interaction, pens)
        return
      if event.kind == sekPointerMove:
        renderer.setCursor(cursorAt(regions, vec2(event.x, event.y)))
      var nextEvent: Sdl3Event
      let hasNext = afterEvent.isNil and
        renderer.coalesceOwnedTouchPan(state.interaction, event, nextEvent)
      let serial = state.interaction.focusSerial
      state.dispatch(ui, regions, event, viewport)
      if not afterEvent.isNil:
        afterEvent(event)
      discard ui.reconcilePointerCapture(state.interaction)
      discard ui.reconcileFocus(state.interaction)
      if serial != state.interaction.focusSerial or event.kind == sekBlur:
        # Retain newer commits already queued for the newly focused control.
        state.focusChangedAt = max(state.focusChangedAt, event.timestamp)
        state.composition = none(NodeId)
        discard renderer.clearTextComposition()
      if hasNext:
        event = nextEvent
      elif not renderer.pollEvent(event):
        break
