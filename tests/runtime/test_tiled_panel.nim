import std/[options, strutils, unittest]
import clay_board_style_system
import clay_board_style_system/runtime/[tiled_map, tiled_map_canvas, tiled_map_input]
import clay_board_style_system/testing/test_driver
import ../../examples/[garden_assets, tiled_panel]

suite "Tiled panel selection":
  test "pan, fractional zoom and clipping share drawing coordinates":
    let m = parseTiledMap(garden, [("garden.png", makeAtlas())])
    let view = tiledViewport(rect(8, 6, 40, 20), vec2(60, 48), 0.5)
    var selection = none(TiledCell)
    var click = RenderSurfaceInput(event: clickEvent(vec2(500, 500)),
      inside: true, localPosition: some(vec2(8, 6)))
    check m.selectTiledCell(0, view, selection, click)
    check selection.get == (1, 1)
    check m.visibleCellBounds(0, view, selection.get) == some(rect(8, 6, 18, 20))
    click.localPosition = some(vec2(47, 25))
    check m.selectTiledCell(0, view, selection, click)
    check selection.get == (2, 1)
    check m.visibleCellBounds(0, view, selection.get) == some(rect(26, 6, 22, 20))
    click.localPosition = some(vec2(48, 25))
    check not m.selectTiledCell(0, view, selection, click)
    click.inside = false
    click.localPosition = some(vec2(9, 7))
    check not m.selectTiledCell(0, view, selection, click)
    check selection.get == (2, 1)
    m.setLayerVisible(0, false)
    check m.visibleCellBounds(0, view, selection.get).isNone
    check not m.selectTiledCell(0, view, selection,
      RenderSurfaceInput(event: keyDownEvent("ArrowLeft")))

  test "arrows stay on visible cells and leave host shortcuts alone":
    let m = parseTiledMap(garden, [("garden.png", makeAtlas())])
    let view = tiledViewport(rect(0, 0, 96, 96), vec2(48, 48))
    var selection = none(TiledCell)
    template send(key: string): bool =
      m.selectTiledCell(0, view, selection, RenderSurfaceInput(event: keyDownEvent(key)))
    check send("ArrowLeft")
    check selection.get == (1, 1)
    check send("ArrowRight")
    check send("ArrowDown")
    check send("ArrowDown")
    check not send("Tab")
    check not send("Enter")
    check not m.selectTiledCell(0, view, selection,
      RenderSurfaceInput(event: keyDownEvent("ArrowLeft", ctrlKey = true)))
    check selection.get == (2, 2)
    check send("ArrowUp")
    check selection.get == (2, 1)

  test "pointer selection, Tab, button activation and return to the map":
    let panel = buildGardenPanel()
    let driver = initCbssTestDriver(panel.ui, size(panelWidth, panelHeight))
    let map = panel.scene.node.nodeId
    let bounds = driver.rectFor(map).get
    check bounds.w == 540 and bounds.h == 324
    check driver.click(vec2(bounds.x + 9, bounds.y + 12))
    check driver.focusedTarget == some(map)
    check "Column 1 " in panel.status.text
    check driver.press("ArrowRight")
    check "Column 2 " in panel.status.text
    check driver.press("Tab")
    check driver.focusedTarget == some(panel.toggle.container.nodeId)
    discard driver.press("ArrowRight")
    check "Column 2 " in panel.status.text
    check driver.press("Enter")
    check panel.toggle.state.label == "Show garden layer"
    check driver.click(panel.reset.container.nodeId)
    check panel.status.text == "No plot selected"
    check driver.press("Tab")
    check driver.focusedTarget == some(map)
    check driver.press("ArrowDown")
    check "Column 1 " in panel.status.text

  test "gamepad navigates plots, activates the layer button and returns to the map":
    let panel = buildGardenPanel()
    let driver = initCbssTestDriver(panel.ui, size(panelWidth, panelHeight))
    var nav: GamepadNavigation
    template pressPad(value: GamepadButton): bool =
      panel.ui.dispatchGamepad(driver.input, nav,
        GamepadEvent(kind: gekButtonDown, id: 1, button: value))
    check pressPad(gbDpadRight)
    check pressPad(gbDpadRight)
    check "Column 2 " in panel.status.text
    check pressPad(gbRightShoulder)
    check driver.focusedTarget == some(panel.toggle.container.nodeId)
    check pressPad(gbSouth)
    check panel.toggle.state.label == "Show garden layer"
    check pressPad(gbLeftShoulder)
    check driver.focusedTarget == some(panel.scene.node.nodeId)
    check pressPad(gbDpadDown)
    check "Row 2" in panel.status.text

resetOutputFormatters()
