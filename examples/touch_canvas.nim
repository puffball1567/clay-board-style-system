## Pan, scale and rotate a drawing above an ordinary form button.
import clay_board_style_system
import clay_board_style_system/backends/sdl3/form_window

proc run() =
  const
    windowWidth = 480
    drawingHeight = 360
    windowHeight = 420
  let ui = initUiRoot()
  let page = ui.box(uiStyle([width(windowWidth), height(windowHeight),
    flexDirection(fdColumn), decl("background-color", rgb(0.06, 0.1, 0.15))]))
  ui.pushParent(page)
  let view = ui.canvas(newCanvas2D(), uiStyle([width(windowWidth), height(drawingHeight)]))
  let reset = ui.button("Reset view", uiStyle([height(52)]))
  ui.popParent()

  let backdrop = rgb(0.06, 0.1, 0.15)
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

  # The mounted view and UiRoot own the Canvas throughout this form's lifetime.
  let drawing {.cursor.} = view.canvas
  drawing.onTouchGesture = proc(canvas: Canvas2D; gesture: TouchGesture) =
    if gesture.phase == tgpCancel:
      return
    if gesture.phase == tgpBegin:
      beforeGesture = transform
      beforeScale = totalScale
    let scale = clamp(beforeScale * gesture.scale.float32, 0.25'f32, 4'f32)
    let factor = scale / beforeScale
    let origin = vec2(gesture.center.x - gesture.translation.x,
      gesture.center.y - gesture.translation.y)
    transform = translationAffine2D(gesture.center.x, gesture.center.y) *
      rotationAffine2D(gesture.rotation.float32) * scaleAffine2D(factor, factor) *
      translationAffine2D(-origin.x, -origin.y) * beforeGesture
    totalScale = scale
    redraw(canvas)

  reset.onClick = proc(event: DispatchResult): EventOutcome =
    transform = identityAffine2D()
    beforeGesture = transform
    totalScale = 1
    beforeScale = totalScale
    redraw(drawing)
    handledEvent()

  redraw(drawing)
  ui.runFormWindow("CBSS Touch Canvas", windowWidth, windowHeight,
    resizable = false, clearColor = backdrop)

when isMainModule:
  run()
