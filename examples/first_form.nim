import std/options
import clay_board_style_system

proc drawBadge(canvas: Canvas2D; name: string) =
  canvas.clear()
  let ink = rgb(0.08, 0.13, 0.26)
  let mint = rgb(0.46, 0.96, 0.78)
  canvas.fillRect(rect(0, 0, 360, 128), ink, radius = 14)
  for i in 0 .. 2:
    canvas.fillRect(rect(290 + 14 * i.float32, 20, 10, 10), mint, radius = 5)
  canvas.drawText("CBSS   /   GUEST PASS", vec2(22, 18), mint,
    ComputedTextStyle(fontSize: some(14'f32), fontWeight: some(700'f32)))
  canvas.drawText(name, vec2(22, 56), rgb(1, 1, 1),
    ComputedTextStyle(fontSize: some(28'f32)), maxWidth = some(316'f32))

proc buildBadgeForm*(): UiRoot =
  let ui = initUiRoot()
  let form = ui.form(valid = true, style = uiStyle([
    boxSizing(bsBorderBox), width(424), height(398), padding(32), gap(18),
    flexDirection(fdColumn),
    decl("background-color", rgb(0.94, 0.96, 1))
  ]))
  ui.pushParent(form.container)
  let canvas = newCanvas2D()
  canvas.drawBadge("Guest")
  let badge = ui.canvas(canvas, uiStyle([width(360), height(128)]))
  let label = ui.label("Display name", style = uiStyle([height(22)]))
  let name = ui.textInput("",
    validationRules[string]().required("Enter your name.")
      .maxLength(10, "Use up to 10 characters."),
    reportOn = ValidationReport.onSubmit, placeholder = "e.g. Aoi",
    style = uiStyle([boxSizing(bsBorderBox), width(360), height(44), padding(10),
      borderRadius(6), borderWidth(2), decl("border-color", rgb(1, 1, 1)),
      decl("background-color", rgb(1, 1, 1)), decl("cursor", keyword("text"))]),
    textStyle = uiStyle([width(336), fontSize(16)]))
  name.caretNode.applyStyle(uiStyle([decl("background-color", rgb(0.19, 0.3, 0.85))]))
  label.setTarget(name.container)
  form.register("name", name)
  let apply = ui.button("Update badge", style = uiStyle([
    boxSizing(bsBorderBox), width(360), height(44), alignItems(aiCenter), justifyContent(jcCenter),
    borderRadius(6), decl("background-color", rgb(0.46, 0.96, 0.78)),
    decl("cursor", keyword("pointer"))
  ]))
  let status = ui.label("Use up to 10 characters.", style = uiStyle([height(22)]))
  ui.popParent()

  for control in [name.container, apply.container]:
    control.applyStateStyle({esFocus}, uiStyle([
      borderWidth(2), decl("border-color", rgb(0.19, 0.3, 0.85))
    ]))
  apply.onClick = proc(event: DispatchResult): EventOutcome =
    discard form.submit()
    handledEvent()
  form.onInvalid = proc(event: DispatchResult): EventOutcome =
    status.setText(name.validationMessage)
    handledEvent()
  form.onSubmit = proc(event: DispatchResult): EventOutcome =
    canvas.drawBadge(name.value)
    discard badge.requestFrame()
    status.setText("Badge updated for " & name.value)
    handledEvent()
  ui.requestFocus(some(name.container.id))
  return ui

when isMainModule:
  import clay_board_style_system/backends/sdl3/form_window
  buildBadgeForm().runFormWindow("CBSS Guest Pass", 424, 398, resizable = false)
