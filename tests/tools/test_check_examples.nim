import std/[os, unittest]

import ../../tools/check_examples

suite "example contract discovery":
  test "profiles reject unknown names":
    expect ValueError:
      discard parseExampleProfile("portable")

  test "profiles parse every supported link mode":
    check parseExampleProfile("bundled") == epBundled
    check parseExampleProfile("system") == epSystem
    check parseExampleProfile("custom") == epCustom

  test "discovery includes ordinary examples and excludes externally configured ones":
    let repoRoot = currentSourcePath().parentDir().parentDir().parentDir()
    let examples = discoverExamples(repoRoot)
    check "examples/paint_demo.nim" in examples
    check "examples/sdl3_demo.nim" in examples
    check "examples/bgfx_host_demo.nim" notin examples
    check "examples/physics_boxes.nim" notin examples
    check "examples/v07_gpu_showcase_demo.nim" notin examples
    check "examples/v07_design_showcase_demo.nim" in examples
    check "examples/v08_studio_demo.nim" in examples
    check "examples/tiled_map_demo.nim" in examples
    check "examples/studio/gpu_filter.nim" notin examples
