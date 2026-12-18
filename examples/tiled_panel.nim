## A static garden inspector. The map and form share a single focus order.
import std/options
import clay_board_style_system
import clay_board_style_system/runtime/[tiled_map, tiled_map_canvas, tiled_map_input]
import ./garden_assets

const
  panelWidth* = 588
  panelHeight* = 534
  mapWidth = 540
  mapHeight = 324

type GardenPanel* = object
  ui*: UiRoot
  scene*: CanvasHandle
  toggle*, reset*: ButtonHandle
  status*: LabelHandle

proc buildGardenPanel*(): GardenPanel =
  let ui = initUiRoot()
  let m = parseTiledMap(garden, [("garden.png", makeAtlas())])
  let view = tiledViewport(rect(0, 0, mapWidth, mapHeight), zoom = 0.75)
  let ink = rgb(0.07, 0.21, 0.19)
  let paper = rgb(0.97, 0.97, 0.92)
  let accent = rgb(0.96, 0.68, 0.18)
  let panel = ui.box(uiStyle([width(panelWidth), height(panelHeight),
    padding(24), gap(12), boxSizing(bsBorderBox), flexDirection(fdColumn),
    decl("background-color", paper), decl("color", ink)]))
  ui.pushParent(panel)
  ui.text("Garden inspector", uiStyle([height(32), fontSize(25)]))
  let scene {.cursor.} = ui.canvas(newCanvas2D(), uiStyle([width(mapWidth), height(mapHeight),
    decl("cursor", keyword("crosshair"))]), id = "map")
  scene.node.setFocusable()
  let status = ui.label("", style = uiStyle([height(20)]),
    textStyle = uiStyle([fontSize(15)]))
  let toolbar = ui.box(uiStyle([flexDirection(fdRow), height(42), gap(12)]))
  ui.pushParent(toolbar)
  let controlStyle = uiStyle([boxSizing(bsBorderBox), width(264), height(42),
    alignItems(aiCenter), justifyContent(jcCenter), borderRadius(8),
    borderWidth(2), decl("border-color", ink), decl("background-color", ink),
    decl("cursor", keyword("pointer"))])
  let text = uiStyle([fontSize(15), decl("color", paper)])
  let toggle = ui.button("Hide garden layer", controlStyle, text)
  let reset = ui.button("Clear selection", controlStyle, text)
  for button in [toggle, reset]:
    button.container.applyFocusStyle(uiStyle([decl("border-color", accent)]))
  ui.popParent()
  ui.text("Click a plot or use arrow keys. Tab moves between controls.",
    uiStyle([height(20), fontSize(14)]))
  ui.popParent()

  var selected = none(TiledCell)
  var focused = false
  proc redraw(canvas: Canvas2D) =
    canvas.clear()
    canvas.drawTiledMap(m, view)
    if selected.isSome:
      let cell = selected.get
      let bounds = m.visibleCellBounds(0, view, cell).get
      canvas.strokeRect(bounds, ink, 5)
      canvas.strokeRect(bounds, rgb(1, 1, 1), 2)
      let gid = m.tileAt(0, cell.column, cell.row).get.gid
      let terrain = case gid
        of 2, 3: "River"
        of 5: "Path"
        else: "Grass"
      status.setText(terrain & "     /     Column " & $(cell.column + 1) &
        "     Row " & $(cell.row + 1))
    else:
      status.setText("No plot selected")
    if focused: canvas.strokeRect(view.bounds, accent, 4)
  # Initial focus can arrive before the first surface mount.
  proc updateFocus(event: DispatchResult): EventOutcome =
    focused = event.event.kind == iekFocus
    redraw(scene.canvas)
    ignoredEvent()
  scene.node.onFocus = updateFocus
  scene.node.onBlur = updateFocus
  scene.canvas.onInput = proc(canvas: Canvas2D; input: RenderSurfaceInput): bool =
    let previous = selected
    result = m.selectTiledCell(0, view, selected, input)
    if previous != selected: redraw(canvas)
  toggle.onClick = proc(event: DispatchResult): EventOutcome =
    let visible = not m.layerAt(1).visible
    m.setLayerVisible(1, visible)
    toggle.setLabel(if visible: "Hide garden layer" else: "Show garden layer")
    redraw(scene.canvas)
    handledEvent()
  reset.onClick = proc(event: DispatchResult): EventOutcome =
    selected = none(TiledCell)
    redraw(scene.canvas)
    handledEvent()
  redraw(scene.canvas)
  ui.requestFocus(some(scene.node.nodeId))
  GardenPanel(ui: ui, scene: scene, status: status, toggle: toggle, reset: reset)

when isMainModule:
  import clay_board_style_system/backends/sdl3/form_window
  buildGardenPanel().ui.runFormWindow("Garden inspector", panelWidth, panelHeight,
    resizable = false, gamepads = true)
