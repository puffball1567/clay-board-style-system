## Pan, scale and rotate a drawing with touch or the keyboard.
import std/options
import clay_board_style_system

const
  windowWidth = 480
  drawingHeight = 360
  windowHeight = 442
  backdrop = rgb(0.06, 0.1, 0.15)

proc buildTouchCanvas*(): tuple[ui: UiRoot, view: CanvasHandle] =
  let ui = initUiRoot()
  let page = ui.box(uiStyle([width(windowWidth), height(windowHeight),
    flexDirection(fdColumn), decl("background-color", backdrop)]))
  ui.pushParent(page)
  let view = ui.canvas(newCanvas2D(), uiStyle([width(windowWidth), height(drawingHeight)]))
  view.node.setFocusable()
  ui.text("Arrows move  ·  Z/X zoom  ·  Q/E rotate",
    uiStyle([height(30), paddingLeft(14), fontSize(15), decl("color", rgb(0.96, 0.9, 0.8))]))
  let reset = ui.button("Reset view", uiStyle([height(52)]))
  ui.popParent()

  let paper = rgb(0.96, 0.9, 0.8)
  let blue = rgb(0.17, 0.39, 0.57)
  let accent = rgb(0.97, 0.53, 0.28)
  var transform = identityAffine2D()
  var beforeGesture = transform
  var totalScale = 1'f32
  var beforeScale = totalScale

  proc redraw(canvas: Canvas2D) =
    canvas.clear()
    canvas.fillRect(rect(0, 0, windowWidth, drawingHeight), backdrop)
    canvas.save()
    canvas.transform(transform)
    canvas.fillRect(rect(146, 95, 188, 170), paper)
    canvas.fillRect(rect(163, 112, 154, 104), blue)
    canvas.fillRect(rect(180, 166, 27, 50), accent)
    canvas.fillRect(rect(224, 144, 27, 72), accent)
    canvas.fillRect(rect(268, 123, 27, 93), accent)
    canvas.fillRect(rect(163, 234, 96, 5), blue)
    canvas.fillRect(rect(163, 245, 66, 5), blue)
    canvas.restore()

  proc changeView(canvas: Canvas2D; center, delta: Vec2; zoom, angle: float32;
      base: Affine2D; baseScale: float32) =
    let scale = clamp(baseScale * zoom, 0.25'f32, 4'f32)
    let factor = scale / baseScale
    transform = translationAffine2D(center.x + delta.x, center.y + delta.y) *
      rotationAffine2D(angle) * scaleAffine2D(factor, factor) *
      translationAffine2D(-center.x, -center.y) * base
    totalScale = scale
    redraw(canvas)

  # The mounted view and UiRoot own the Canvas throughout this form's lifetime.
  let drawing {.cursor.} = view.canvas
  drawing.onTouchGesture = proc(canvas: Canvas2D; gesture: TouchGesture) =
    if gesture.kind notin {tgPan, tgTransform} or gesture.phase == tgpCancel:
      return
    if gesture.phase == tgpBegin:
      beforeGesture = transform
      beforeScale = totalScale
    let origin = vec2(gesture.center.x - gesture.translation.x,
      gesture.center.y - gesture.translation.y)
    changeView(canvas, origin, gesture.translation, gesture.scale.float32,
      gesture.rotation.float32, beforeGesture, beforeScale)

  drawing.onInput = proc(canvas: Canvas2D; input: RenderSurfaceInput): bool =
    let event = input.event
    if event.kind != iekKeyDown or event.ctrlKey or event.altKey or event.metaKey:
      return false
    var delta = vec2(0, 0)
    var zoom = 1'f32
    var angle = 0'f32
    case event.key.get("")
    of "ArrowLeft": delta.x = -16
    of "ArrowRight": delta.x = 16
    of "ArrowUp": delta.y = -16
    of "ArrowDown": delta.y = 16
    of "z", "Z": zoom = 1.15
    of "x", "X": zoom = 1 / 1.15
    of "q", "Q": angle = -0.15
    of "e", "E": angle = 0.15
    else: return false
    let center = vec2(windowWidth / 2, drawingHeight / 2)
    changeView(canvas, center, delta, zoom, angle, transform, totalScale)
    true

  reset.onClick = proc(event: DispatchResult): EventOutcome =
    transform = identityAffine2D()
    beforeGesture = transform
    totalScale = 1
    beforeScale = totalScale
    redraw(drawing)
    handledEvent()

  redraw(drawing)
  ui.requestFocus(some(view.node.nodeId))
  (ui, view)

when isMainModule:
  import clay_board_style_system/backends/sdl3/form_window
  buildTouchCanvas().ui.runFormWindow("CBSS Touch Canvas",
    windowWidth, windowHeight, resizable = false, clearColor = backdrop)
