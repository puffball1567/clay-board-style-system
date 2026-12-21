import std/os

version       = "0.10.0"
author        = "Clay Board Style System contributors"
description   = "A CSS-inspired primitive engine for native GUI toolkits"
license       = "Apache-2.0"
srcDir        = "src"
bin           = @["cbss_configure"]
installDirs   = @["include", "drivers", "native", "licenses", "docs", "schema"]
installExt    = @["nim", "c"]
skipDirs      = @["target"]

requires "nim >= 2.2.0"
requires "regex >= 0.26.3"

proc selectedMemoryModels(): seq[string] =
  let requested = getEnv("CBSS_MEMORY_MODEL")
  case requested
  of "":
    @["arc", "orc"]
  of "arc", "orc":
    @[requested]
  else:
    raise newException(
      ValueError,
      "CBSS_MEMORY_MODEL must be either 'arc' or 'orc'"
    )

before install:
  let packageRoot = thisDir()
  let stagedRoot = packageRoot & "/src"

  cpDir(packageRoot & "/licenses", stagedRoot & "/licenses")
  cpDir(packageRoot & "/docs", stagedRoot & "/docs")
  cpDir(packageRoot & "/include", stagedRoot & "/include")
  cpDir(packageRoot & "/drivers", stagedRoot & "/drivers")
  cpDir(packageRoot & "/schema", stagedRoot & "/schema")

  let bridgeSource = packageRoot & "/native/cosmic_text_bridge"
  let bridgeTarget = stagedRoot & "/native/cosmic_text_bridge"
  mkDir(bridgeTarget)
  cpFile(bridgeSource & "/Cargo.toml", bridgeTarget & "/Cargo.toml")
  cpFile(bridgeSource & "/Cargo.lock", bridgeTarget & "/Cargo.lock")
  cpDir(bridgeSource & "/src", bridgeTarget & "/src")

  let imageBridgeSource = packageRoot & "/native/image_bridge"
  let imageBridgeTarget = stagedRoot & "/native/image_bridge"
  mkDir(imageBridgeTarget)
  cpFile(imageBridgeSource & "/Cargo.toml", imageBridgeTarget & "/Cargo.toml")
  cpFile(imageBridgeSource & "/Cargo.lock", imageBridgeTarget & "/Cargo.lock")
  cpDir(imageBridgeSource & "/include", imageBridgeTarget & "/include")
  cpDir(imageBridgeSource & "/src", imageBridgeTarget & "/src")

task test, "Run the test suite":
  exec "nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_property_support_nimcache --out:/tmp/clay_board_style_system_property_support tools/check_property_support.nim"
  exec "nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_event_generator_nimcache --out:/tmp/clay_board_style_system_event_generator tools/generate_events.nim --check"
  exec "nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_driver_contract_generator_nimcache --out:/tmp/clay_board_style_system_driver_contract_generator tools/generate_driver_contract.nim --check"
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "nim c -r --mm:arc --nimcache:/tmp/clay_board_style_system_test_runner_nimcache --out:/tmp/clay_board_style_system_test_runner tools/run_tests.nim"

task checkGeneratedEvents, "Verify generated Nim and C event surfaces":
  exec "nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_event_generator_nimcache --out:/tmp/clay_board_style_system_event_generator tools/generate_events.nim --check"

task checkDriverContract, "Verify generated Craft Driver contract surfaces":
  exec "nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_driver_contract_generator_nimcache --out:/tmp/clay_board_style_system_driver_contract_generator tools/generate_driver_contract.nim --check"

task checkPropertySupport, "Verify CSS property support counts and registry coverage":
  exec "nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_property_support_nimcache --out:/tmp/clay_board_style_system_property_support tools/check_property_support.nim"

task checkExamplesFast, "Type-check every discovered example under the bundled profile":
  exec "nim c -r --mm:arc --nimcache:/tmp/clay_board_style_system_example_checker_nimcache --out:/tmp/clay_board_style_system_example_checker tools/check_examples.nim --memory:arc --profile:bundled"

task ciPreflight, "Run fast, deterministic checks before the full CI matrix":
  exec "nimble check"
  exec "nimble checkPropertySupport -y"
  exec "nimble checkGeneratedEvents -y"
  exec "nimble checkDriverContract -y"
  exec "nim check --hints:off --verbosity:0 --mm:arc --path:src src/clay_board_style_system.nim"
  exec "nim check --hints:off --verbosity:0 --mm:orc --path:src src/clay_board_style_system.nim"
  exec "nimble checkExamplesFast -y"

task checkBgfxAdapter, "Run the optional bgfxim GPU adapter contract":
  let bgfximPath = getEnv("CBSS_BGFXIM_PATH")
  let bgfxInclude = getEnv("CBSS_BGFX_INCLUDE")
  let bxInclude = getEnv("CBSS_BX_INCLUDE")
  if bgfximPath.len == 0 or not dirExists(bgfximPath) or
      bgfxInclude.len == 0 or not dirExists(bgfxInclude) or
      bxInclude.len == 0 or not dirExists(bxInclude):
    raise newException(
      ValueError,
      "CBSS_BGFXIM_PATH, CBSS_BGFX_INCLUDE, and CBSS_BX_INCLUDE must point to compatible source checkouts"
    )
  let taskRoot = getTempDir() & "/clay_board_style_system_bgfx_adapter"
  mkDir(taskRoot)
  let sdl3PlatformTest =
    when defined(linux):
      " -d:cbssTestSdl3PlatformData --passC:-Ivendor/sdl3/include/SDL3"
    else:
      ""
  for memoryModel in ["arc", "orc"]:
    let nimcache = taskRoot & "/" & memoryModel & "_nimcache"
    let artifact = taskRoot & "/adapter_" & memoryModel
    exec "nim c -r --mm:" & memoryModel & " -d:cbssGpuBgfx" & sdl3PlatformTest & " --path:src --path:\"" & bgfximPath & "\" --passC:-I\"" & bgfxInclude & "\" --passC:-I\"" & bxInclude & "\" --nimcache:\"" & nimcache & "\" --out:\"" & artifact & "\" tests/backends/test_bgfx_adapter_compile.nim"

task testShaderc, "Compile typed shader sources with the official bgfx shaderc":
  let shaderc = getEnv("CBSS_SHADERC")
  let shaderInclude = getEnv("CBSS_BGFX_SHADER_INCLUDE")
  if shaderc.len == 0 or not fileExists(shaderc) or
      shaderInclude.len == 0 or not dirExists(shaderInclude):
    raise newException(
      ValueError,
      "CBSS_SHADERC and CBSS_BGFX_SHADER_INCLUDE must point to the compiler and bgfx shader include directory"
    )
  let taskRoot = getTempDir() & "/clay_board_style_system_shaderc"
  mkDir(taskRoot)
  for memoryModel in ["arc", "orc"]:
    let nimcache = taskRoot & "/" & memoryModel & "_nimcache"
    let artifact = taskRoot & "/shaderc_" & memoryModel
    exec "nim c -r --mm:" & memoryModel & " --path:src --nimcache:\"" & nimcache & "\" --out:\"" & artifact & "\" tests/backends/test_shaderc_integration.nim"

task testBgfxNoop, "Run CBSS resource calls against a real bgfx NOOP runtime":
  when defined(windows):
    echo "The temporary NOOP source build runs on Linux and macOS."
  else:
    let bgfximPath = getEnv("CBSS_BGFXIM_PATH")
    let bgfxPath = getEnv("CBSS_BGFX_PATH")
    let bxPath = getEnv("CBSS_BX_PATH")
    let bimgPath = getEnv("CBSS_BIMG_PATH")
    for path in [bgfximPath, bgfxPath, bxPath, bimgPath]:
      if path.len == 0 or not dirExists(path):
        raise newException(
          ValueError,
          "CBSS_BGFXIM_PATH, CBSS_BGFX_PATH, CBSS_BX_PATH, and CBSS_BIMG_PATH must point to compatible source checkouts"
        )
    exec "tests/backends/run_bgfx_host_noop.sh \"" & bgfximPath & "\" \"" & bgfxPath & "\" \"" & bxPath & "\" \"" & bimgPath & "\""

task testBgfxPixels, "Validate direct composition pixels on a real bgfx OpenGL renderer":
  when defined(linux):
    let bgfximPath = getEnv("CBSS_BGFXIM_PATH")
    let bgfxPath = getEnv("CBSS_BGFX_PATH")
    let bxPath = getEnv("CBSS_BX_PATH")
    let bimgPath = getEnv("CBSS_BIMG_PATH")
    let shaderc = getEnv("CBSS_SHADERC")
    let shaderInclude = getEnv("CBSS_BGFX_SHADER_INCLUDE")
    for path in [bgfximPath, bgfxPath, bxPath, bimgPath]:
      if path.len == 0 or not dirExists(path):
        raise newException(
          ValueError,
          "CBSS_BGFXIM_PATH, CBSS_BGFX_PATH, CBSS_BX_PATH, and CBSS_BIMG_PATH must point to compatible source checkouts"
        )
    if shaderc.len == 0 or not fileExists(shaderc) or
        shaderInclude.len == 0 or not dirExists(shaderInclude):
      raise newException(
        ValueError,
        "CBSS_SHADERC and CBSS_BGFX_SHADER_INCLUDE must point to the official compiler and bgfx shader include directory"
      )
    exec "tests/backends/run_bgfx_direct_pixels.sh \"" & bgfximPath & "\" \"" & bgfxPath & "\" \"" & bxPath & "\" \"" & bimgPath & "\""
  else:
    echo "The current real-GPU pixel fixture targets Linux SDL3 and OpenGL."

task runBgfxHostDemo, "Build and run the optional visible bgfx GPU-host demo":
  when defined(linux):
    let bgfximPath = getEnv("CBSS_BGFXIM_PATH")
    let bgfxPath = getEnv("CBSS_BGFX_PATH")
    let bxPath = getEnv("CBSS_BX_PATH")
    let bimgPath = getEnv("CBSS_BIMG_PATH")
    for path in [bgfximPath, bgfxPath, bxPath, bimgPath]:
      if path.len == 0 or not dirExists(path):
        raise newException(
          ValueError,
          "CBSS_BGFXIM_PATH, CBSS_BGFX_PATH, CBSS_BX_PATH, and CBSS_BIMG_PATH must point to compatible source checkouts"
        )
    exec "examples/run_bgfx_host_demo.sh \"" & bgfximPath & "\" \"" & bgfxPath & "\" \"" & bxPath & "\" \"" & bimgPath & "\""
  else:
    echo "The current visible bgfx host demo runner targets Linux SDL3."

proc runGpuShowcase(kind: string) =
  when defined(linux):
    let bgfximPath = getEnv("CBSS_BGFXIM_PATH")
    let bgfxPath = getEnv("CBSS_BGFX_PATH")
    let bxPath = getEnv("CBSS_BX_PATH")
    let bimgPath = getEnv("CBSS_BIMG_PATH")
    let shaderc = getEnv("CBSS_SHADERC")
    for path in [bgfximPath, bgfxPath, bxPath, bimgPath]:
      if path.len == 0 or not dirExists(path):
        raise newException(
          ValueError,
          "CBSS_BGFXIM_PATH, CBSS_BGFX_PATH, CBSS_BX_PATH, and CBSS_BIMG_PATH must point to compatible source checkouts"
        )
    if shaderc.len == 0 or not fileExists(shaderc):
      raise newException(
        ValueError,
        "CBSS_SHADERC must point to the official bgfx shaderc executable"
      )
    exec "examples/run_bgfx_host_demo.sh \"" & bgfximPath & "\" \"" & bgfxPath & "\" \"" & bxPath & "\" \"" & bimgPath & "\" " & kind
  else:
    echo "The GPU showcase runner targets Linux SDL3."

task runV07GpuShowcase, "Build and run the five-scene Version 0.7 GPU showcase":
  runGpuShowcase("showcase")

task v08GpuStudio, "Run CBSS Studio using bgfx for Color Lab on Linux EGL":
  runGpuShowcase("studio")

task checkExplicitEventOutcomes, "Reject implicit boolean outcomes in first-party event handlers":
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_public src/clay_board_style_system.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_paint examples/paint_demo.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_render examples/render_demo.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_component examples/component_demo.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_sdl3 -d:cbssSdl3LinkMode=bundled -d:cbssRuntimeRoot=vendor/sdl3 examples/sdl3_demo.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_navigation -d:cbssSdl3LinkMode=bundled -d:cbssRuntimeRoot=vendor/sdl3 examples/navigation_demo.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_v03_canvas -d:cbssSdl3LinkMode=bundled -d:cbssRuntimeRoot=vendor/sdl3 examples/v03_canvas_demo.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_loading_indicator -d:cbssSdl3LinkMode=bundled -d:cbssRuntimeRoot=vendor/sdl3 examples/loading_indicator_demo.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_door_button -d:cbssSdl3LinkMode=bundled -d:cbssRuntimeRoot=vendor/sdl3 examples/door_button_canvas_demo.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_declarative_motion -d:cbssSdl3LinkMode=bundled -d:cbssRuntimeRoot=vendor/sdl3 examples/declarative_motion_demo.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_orchestration -d:cbssSdl3LinkMode=bundled -d:cbssRuntimeRoot=vendor/sdl3 examples/orchestration_demo.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_first_form -d:cbssSdl3LinkMode=bundled -d:cbssRuntimeRoot=vendor/sdl3 examples/first_form.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_validation -d:cbssSdl3LinkMode=bundled -d:cbssRuntimeRoot=vendor/sdl3 examples/validation_demo.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_cue_motion_graphics -d:cbssSdl3LinkMode=bundled -d:cbssRuntimeRoot=vendor/sdl3 examples/cue_motion_graphics_demo.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_cue_geometry_motion -d:cbssSdl3LinkMode=bundled -d:cbssRuntimeRoot=vendor/sdl3 examples/cue_geometry_motion_demo.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_pop_infographic -d:cbssSdl3LinkMode=bundled -d:cbssRuntimeRoot=vendor/sdl3 examples/pop_infographic_demo.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_kawaii_companion -d:cbssSdl3LinkMode=bundled -d:cbssRuntimeRoot=vendor/sdl3 examples/kawaii_companion_demo.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_luxury_hotel -d:cbssSdl3LinkMode=bundled -d:cbssRuntimeRoot=vendor/sdl3 examples/luxury_hotel_demo.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_v07_design_showcase -d:cbssSdl3LinkMode=bundled -d:cbssRuntimeRoot=vendor/sdl3 examples/v07_design_showcase_demo.nim"
  exec "nim check --mm:arc -d:cbssStrictEventOutcomes --path:src --nimcache:/tmp/clay_board_style_system_strict_events_widget_lifecycle tests/memory/widget_lifecycle.nim"

task testOrc, "Run the test suite under ORC":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "nim c -r --mm:orc --nimcache:/tmp/clay_board_style_system_orc_test_runner_nimcache --out:/tmp/clay_board_style_system_orc_test_runner tools/run_tests.nim --memory:orc"

task testLinuxAtspi, "Run the Linux AT-SPI D-Bus integration under ARC and ORC":
  when defined(linux):
    exec "env CBSS_MEMORY_MODEL=arc bash tests/integration/test_linux_atspi_session.sh"
    exec "env CBSS_MEMORY_MODEL=orc bash tests/integration/test_linux_atspi_session.sh"
  else:
    echo "The AT-SPI D-Bus transport is Linux-only."

task testLinuxAtspiValgrind, "Run the Linux AT-SPI lifecycle under Valgrind":
  when defined(linux):
    exec "env CBSS_MEMORY_MODEL=arc CBSS_ATSPI_VALGRIND=1 bash tests/integration/test_linux_atspi_session.sh"
  else:
    echo "The AT-SPI D-Bus transport is Linux-only."

task testMotionAsan, "Run retained runtime tests under AddressSanitizer":
  let sanitizerRoot = thisDir() & "/nimcache"
  let addressLayoutFlags =
    when defined(linux):
      # Keep the test runtime stable under Linux ASLR; release artifacts remain PIE.
      " --passC:-fno-pie --passL:-no-pie"
    else:
      ""
  for memoryModel in selectedMemoryModels():
    for test in [
      ("test_driver_lifecycle", "tests/memory/test_driver_lifecycle.nim"),
      ("declarative_transition", "tests/runtime/test_declarative_transition.nim"),
      ("declarative_keyframes", "tests/runtime/test_declarative_keyframes.nim"),
      ("motion_scene", "tests/runtime/test_motion_scene.nim"),
      ("motion_scene_timeline", "tests/runtime/test_motion_scene_timeline.nim"),
      ("sprite_animation", "tests/runtime/test_sprite_animation.nim"),
      ("tiled_map", "tests/runtime/test_tiled_map.nim"),
      ("physics", "tests/runtime/test_physics.nim"),
      ("command", "tests/runtime/test_command.nim"),
      ("cue", "tests/runtime/test_cue.nim"),
      ("cue_canvas", "tests/runtime/test_cue_canvas.nim"),
      ("cue_command", "tests/runtime/test_cue_command.nim"),
      ("cue_motion", "tests/runtime/test_cue_motion.nim"),
      ("cue_trigger", "tests/runtime/test_cue_trigger.nim"),
      ("cue_occurrences", "tests/runtime/test_cue_occurrences.nim"),
      ("frontend_trace", "tests/runtime/test_frontend_trace.nim"),
      ("validation", "tests/runtime/test_validation.nim"),
      ("validation_controls", "tests/runtime/test_validation_controls.nim"),
      ("form", "tests/runtime/test_form.nim"),
      ("text_input", "tests/runtime/test_text_input.nim"),
      ("custom_paint", "tests/runtime/test_custom_paint.nim"),
      ("gpu_host", "tests/runtime/test_gpu_host.nim"),
      ("raster_surface", "tests/core/test_raster_surface.nim"),
      ("layer_raster", "tests/paint/test_layer_raster.nim"),
      ("retained_damage", "tests/paint/test_retained_damage.nim"),
      ("retained_canvas", "tests/paint/test_retained_canvas_raster.nim")
    ]:
      let testName = test[0]
      let suffix = testName & "_" & memoryModel & "_asan"
      let nimcache = sanitizerRoot & "/clay_board_style_system_" & suffix & "_nimcache"
      let artifact = nimcache & "/clay_board_style_system_" & suffix
      let source = test[1]
      exec "nim c --forceBuild:on --cc:clang --mm:" & memoryModel & " -d:release -d:cbssFrontendTrace -d:useMalloc --debugger:native --path:src --passC:-fsanitize=address --passC:-fno-omit-frame-pointer --passL:-fsanitize=address" & addressLayoutFlags & " --nimcache:\"" & nimcache & "\" --out:\"" & artifact & "\" " & source
      when defined(windows):
        exec "\"" & artifact & ".exe\""
      elif defined(linux):
        exec "env ASAN_OPTIONS=detect_leaks=0:halt_on_error=1:abort_on_error=1 \"" & artifact & "\""
      else:
        exec "env ASAN_OPTIONS=halt_on_error=1:abort_on_error=1 \"" & artifact & "\""

task testUbsan, "Run numeric, layout, transform, and motion tests under UndefinedBehaviorSanitizer":
  let sanitizerRoot = thisDir() & "/nimcache"
  let clangExe = getEnv("CBSS_CLANG", "clang")
  for memoryModel in selectedMemoryModels():
    for test in [
      ("test_driver_lifecycle", "tests/memory/test_driver_lifecycle.nim"),
      ("color_conversion", "tests/core/test_color_conversion.nim"),
      ("flex", "tests/layout/test_flex.nim"),
      ("transform_geometry", "tests/layout/test_transform_geometry.nim"),
      ("gpu_host", "tests/runtime/test_gpu_host.nim"),
      ("custom_paint", "tests/runtime/test_custom_paint.nim"),
      ("raster_surface", "tests/core/test_raster_surface.nim"),
      ("layer_raster", "tests/paint/test_layer_raster.nim"),
      ("retained_damage", "tests/paint/test_retained_damage.nim"),
      ("retained_canvas", "tests/paint/test_retained_canvas_raster.nim"),
      ("declarative_transition", "tests/runtime/test_declarative_transition.nim"),
      ("declarative_keyframes", "tests/runtime/test_declarative_keyframes.nim"),
      ("motion_scene", "tests/runtime/test_motion_scene.nim"),
      ("motion_scene_timeline", "tests/runtime/test_motion_scene_timeline.nim"),
      ("sprite_animation", "tests/runtime/test_sprite_animation.nim"),
      ("tiled_map", "tests/runtime/test_tiled_map.nim"),
      ("physics", "tests/runtime/test_physics.nim"),
      ("validation", "tests/runtime/test_validation.nim")
    ]:
      let testName = test[0]
      let testPath = test[1]
      let suffix = testName & "_" & memoryModel & "_ubsan"
      let nimcache = sanitizerRoot & "/clay_board_style_system_" & suffix & "_nimcache"
      let artifact = nimcache & "/clay_board_style_system_" & suffix
      exec "nim c --forceBuild:on --cc:clang --clang.exe:" & clangExe & " --mm:" & memoryModel & " -d:release -d:useMalloc --debugger:native --path:src --passC:-fsanitize=undefined --passC:-fno-sanitize-recover=all --passC:-fno-omit-frame-pointer --passL:-fsanitize=undefined --nimcache:\"" & nimcache & "\" --out:\"" & artifact & "\" " & testPath
      when defined(windows):
        exec "\"" & artifact & ".exe\""
      else:
        exec "env UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \"" & artifact & "\""

task testLsan, "Run retained lifecycle tests under LeakSanitizer on Linux":
  when defined(linux):
    let sanitizerRoot = thisDir() & "/nimcache"
    let clangExe = getEnv("CBSS_CLANG", "clang")
    for memoryModel in selectedMemoryModels():
      for test in [
        ("widget_lifecycle", "tests/memory/widget_lifecycle.nim"),
        ("event_lifecycle", "tests/memory/event_lifecycle.nim"),
        ("test_driver_lifecycle", "tests/memory/test_driver_lifecycle.nim"),
        ("declarative_transition", "tests/runtime/test_declarative_transition.nim"),
        ("declarative_keyframes", "tests/runtime/test_declarative_keyframes.nim"),
        ("motion_scene", "tests/runtime/test_motion_scene.nim"),
        ("motion_scene_timeline", "tests/runtime/test_motion_scene_timeline.nim"),
        ("sprite_animation", "tests/runtime/test_sprite_animation.nim"),
        ("tiled_map", "tests/runtime/test_tiled_map.nim"),
        ("physics", "tests/runtime/test_physics.nim"),
        ("command", "tests/runtime/test_command.nim"),
        ("cue", "tests/runtime/test_cue.nim"),
        ("cue_canvas", "tests/runtime/test_cue_canvas.nim"),
        ("cue_command", "tests/runtime/test_cue_command.nim"),
        ("cue_motion", "tests/runtime/test_cue_motion.nim"),
        ("cue_trigger", "tests/runtime/test_cue_trigger.nim"),
        ("cue_occurrences", "tests/runtime/test_cue_occurrences.nim"),
        ("frontend_trace", "tests/runtime/test_frontend_trace.nim"),
        ("validation", "tests/runtime/test_validation.nim"),
        ("validation_controls", "tests/runtime/test_validation_controls.nim"),
        ("form", "tests/runtime/test_form.nim"),
        ("text_input", "tests/runtime/test_text_input.nim"),
        ("custom_paint", "tests/runtime/test_custom_paint.nim"),
        ("gpu_host", "tests/runtime/test_gpu_host.nim"),
        ("raster_surface", "tests/core/test_raster_surface.nim"),
        ("layer_raster", "tests/paint/test_layer_raster.nim"),
        ("retained_damage", "tests/paint/test_retained_damage.nim"),
        ("retained_canvas", "tests/paint/test_retained_canvas_raster.nim")
      ]:
        let testName = test[0]
        let testPath = test[1]
        let suffix = testName & "_" & memoryModel & "_lsan"
        let nimcache = sanitizerRoot & "/clay_board_style_system_" & suffix & "_nimcache"
        let artifact = nimcache & "/clay_board_style_system_" & suffix
        # Some LLVM releases crash in standalone LSan while scanning nontrivial
        # Nim ownership graphs. ASan's integrated detector is LSan, but keeps
        # both ARC and ORC lifecycle execution stable with equivalent reports.
        exec "nim c --forceBuild:on --cc:clang --clang.exe:" & clangExe & " --mm:" & memoryModel & " -d:release -d:cbssFrontendTrace -d:useMalloc --debugger:native --path:src --passC:-fsanitize=address --passC:-fno-omit-frame-pointer --passC:-fno-pie --passL:-fsanitize=address --passL:-no-pie --nimcache:\"" & nimcache & "\" --out:\"" & artifact & "\" " & testPath
        exec "env ASAN_OPTIONS=detect_leaks=1:halt_on_error=1:abort_on_error=1 \"" & artifact & "\""
  else:
    echo "LeakSanitizer is verified only in the Linux CI lane."

task testTsan, "Run worker-to-UI ownership races under ThreadSanitizer":
  when defined(linux) or defined(macosx):
    let sanitizerRoot = thisDir() & "/nimcache"
    let clangExe = getEnv("CBSS_CLANG", "clang")
    let suppressions = thisDir() & "/tests/sanitizers/tsan.supp"
    let addressLayoutFlags =
      when defined(linux):
        # Prevent PIE randomization from colliding with TSan shadow memory.
        " --passC:-fno-pie --passL:-no-pie"
      else:
        ""
    let runnerPrefix =
      when defined(linux):
        # Older LLVM TSan runtimes also require ASLR to be disabled while the
        # test process reserves its shadow address range.
        "setarch \"$(uname -m)\" -R "
      else:
        ""
    for memoryModel in selectedMemoryModels():
      let suffix = "stream_mailbox_threaded_" & memoryModel & "_tsan"
      let nimcache = sanitizerRoot & "/clay_board_style_system_" & suffix & "_nimcache"
      let artifact = nimcache & "/clay_board_style_system_" & suffix
      let source = "tests/data/test_stream_mailbox_threaded.nim"
      exec "nim c --forceBuild:on --cc:clang --clang.exe:" & clangExe & " --threads:on --mm:" & memoryModel & " -d:release -d:useMalloc --debugger:native --path:src --passC:-fsanitize=thread --passC:-fno-omit-frame-pointer --passL:-fsanitize=thread" & addressLayoutFlags & " --nimcache:\"" & nimcache & "\" --out:\"" & artifact & "\" " & source
      exec runnerPrefix & "env TSAN_OPTIONS=halt_on_error=1:second_deadlock_stack=1:suppressions=\"" & suppressions & "\" \"" & artifact & "\""
  else:
    echo "ThreadSanitizer is not supported by LLVM Clang on this platform."

task checkExamples, "Type-check every example in each supported link configuration":
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "nim c -r --mm:arc --nimcache:/tmp/clay_board_style_system_example_checker_nimcache --out:/tmp/clay_board_style_system_example_checker tools/check_examples.nim --memory:arc --profile:bundled --profile:system --profile:custom"

task checkExamplesOrc, "Type-check public examples under ORC":
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "nim check --mm:orc --path:src --nimcache:/tmp/clay_board_style_system_orc_check_public src/clay_board_style_system.nim"
  exec "nim c -r --mm:orc --nimcache:/tmp/clay_board_style_system_orc_example_checker_nimcache --out:/tmp/clay_board_style_system_orc_example_checker tools/check_examples.nim --memory:orc --profile:bundled"

task buildCAbiShared, "Build the shared CBSS C ABI library":
  exec "nim c --threads:on --app:lib --mm:arc -d:release --path:src --nimcache:/tmp/clay_board_style_system_c_api_shared_nimcache --out:/tmp/libcbss.so src/cbss_c_api.nim"

task buildCAbiStatic, "Build the static CBSS C ABI library":
  exec "nim c --threads:on --app:staticlib --mm:arc -d:release --path:src --nimcache:/tmp/clay_board_style_system_c_api_static_nimcache --out:/tmp/libcbss.a src/cbss_c_api.nim"

task testCAbi, "Build and exercise the shared and static C ABI from C":
  exec "nim c --threads:on --app:lib --mm:arc -d:release -d:cbssReferenceTestSupport --path:src --nimcache:/tmp/clay_board_style_system_c_api_shared_nimcache --out:/tmp/libcbss.so src/cbss_c_api.nim"
  exec "cc -std=c11 -Wall -Wextra -Werror -Iinclude -fsyntax-only tests/c_api/header_consumer.c"
  exec "c++ -std=c++14 -Wall -Wextra -Werror -Iinclude -Idrivers/cpp/include -fsyntax-only tests/c_api/header_consumer.cpp"
  exec "cc -std=c11 -Wall -Wextra -Werror -DCBSS_REFERENCE_TEST_SUPPORT -Iinclude tests/c_api/c_consumer.c -L/tmp -Wl,-rpath,/tmp -lcbss -lm -o /tmp/clay_board_style_system_c_consumer_shared"
  exec "/tmp/clay_board_style_system_c_consumer_shared"
  exec "c++ -std=c++14 -Wall -Wextra -Werror -Iinclude -Idrivers/cpp/include tests/drivers/cpp_reference.cpp -L/tmp -Wl,-rpath,/tmp -lcbss -lm -o /tmp/clay_board_style_system_cpp_driver_shared"
  exec "/tmp/clay_board_style_system_cpp_driver_shared"
  exec "cc -std=c11 -Wall -Wextra -Werror -Iinclude tests/c_api/motion_consumer.c -L/tmp -Wl,-rpath,/tmp -lcbss -lm -o /tmp/clay_board_style_system_c_motion_consumer_shared"
  exec "/tmp/clay_board_style_system_c_motion_consumer_shared"
  exec "cc -std=c11 -Wall -Wextra -Werror -Iinclude tests/c_api/stream_consumer.c -L/tmp -Wl,-rpath,/tmp -lcbss -lm -lpthread -ldl -o /tmp/clay_board_style_system_c_stream_consumer_shared"
  exec "/tmp/clay_board_style_system_c_stream_consumer_shared"
  exec "nim c --threads:on --app:staticlib --mm:arc -d:release -d:cbssReferenceTestSupport --path:src --nimcache:/tmp/clay_board_style_system_c_api_static_nimcache --out:/tmp/libcbss.a src/cbss_c_api.nim"
  exec "cc -std=c11 -Wall -Wextra -Werror -DCBSS_REFERENCE_TEST_SUPPORT -Iinclude tests/c_api/c_consumer.c /tmp/libcbss.a -lm -lpthread -ldl -o /tmp/clay_board_style_system_c_consumer_static"
  exec "/tmp/clay_board_style_system_c_consumer_static"
  exec "c++ -std=c++14 -Wall -Wextra -Werror -Iinclude -Idrivers/cpp/include tests/drivers/cpp_reference.cpp /tmp/libcbss.a -lm -lpthread -ldl -o /tmp/clay_board_style_system_cpp_driver_static"
  exec "/tmp/clay_board_style_system_cpp_driver_static"
  exec "cc -std=c11 -Wall -Wextra -Werror -Iinclude tests/c_api/motion_consumer.c /tmp/libcbss.a -lm -lpthread -ldl -o /tmp/clay_board_style_system_c_motion_consumer_static"
  exec "/tmp/clay_board_style_system_c_motion_consumer_static"
  exec "cc -std=c11 -Wall -Wextra -Werror -Iinclude tests/c_api/stream_consumer.c /tmp/libcbss.a -lm -lpthread -ldl -o /tmp/clay_board_style_system_c_stream_consumer_static"
  exec "/tmp/clay_board_style_system_c_stream_consumer_static"

task testCppDriver, "Build and exercise the C++ Craft Driver":
  exec "nim c --threads:on --app:lib --mm:arc -d:release --path:src --nimcache:/tmp/clay_board_style_system_cpp_driver_shared_nimcache --out:/tmp/libcbss.so src/cbss_c_api.nim"
  exec "c++ -std=c++14 -Wall -Wextra -Werror -Iinclude -Idrivers/cpp/include tests/drivers/cpp_reference.cpp -L/tmp -Wl,-rpath,/tmp -lcbss -lm -o /tmp/clay_board_style_system_cpp_driver_shared"
  exec "/tmp/clay_board_style_system_cpp_driver_shared"
  exec "nim c --threads:on --app:staticlib --mm:arc -d:release --path:src --nimcache:/tmp/clay_board_style_system_cpp_driver_static_nimcache --out:/tmp/libcbss.a src/cbss_c_api.nim"
  exec "c++ -std=c++14 -Wall -Wextra -Werror -Iinclude -Idrivers/cpp/include tests/drivers/cpp_reference.cpp /tmp/libcbss.a -lm -lpthread -ldl -o /tmp/clay_board_style_system_cpp_driver_static"
  exec "/tmp/clay_board_style_system_cpp_driver_static"

task testRustDriver, "Build and exercise the Rust Craft Driver":
  exec "nim c --threads:on --app:lib --mm:arc -d:release --path:src --nimcache:/tmp/clay_board_style_system_rust_driver_shared_nimcache --out:/tmp/libcbss.so src/cbss_c_api.nim"
  exec "env CBSS_LIB_DIR=/tmp LD_LIBRARY_PATH=/tmp CARGO_TARGET_DIR=/tmp/clay_board_style_system_rust_driver_shared_target cargo test --locked --release --manifest-path drivers/rust/Cargo.toml"
  exec "nim c --threads:on --app:staticlib --mm:arc -d:release --path:src --nimcache:/tmp/clay_board_style_system_rust_driver_static_nimcache --out:/tmp/libcbss.a src/cbss_c_api.nim"
  exec "env CBSS_LIB_DIR=/tmp CBSS_STATIC=1 CARGO_TARGET_DIR=/tmp/clay_board_style_system_rust_driver_static_target cargo test --locked --release --manifest-path drivers/rust/Cargo.toml"

task testDriverConformance, "Compare the C++ and Rust reference applications":
  exec "nim c --threads:on --app:lib --mm:arc -d:release -d:cbssReferenceTestSupport --path:src --nimcache:/tmp/clay_board_style_system_driver_conformance_nimcache --out:/tmp/libcbss.so src/cbss_c_api.nim"
  exec "c++ -std=c++14 -Wall -Wextra -Werror -pedantic -Iinclude -Idrivers/cpp/include tests/drivers/cpp_reference_application.cpp -L/tmp -Wl,-rpath,/tmp -lcbss -lm -o /tmp/cbss_cpp_reference_application"
  exec "/tmp/cbss_cpp_reference_application /tmp/cbss_cpp_reference_application.trace /tmp/cbss_cpp_reference_application.ppm"
  exec "env CBSS_LIB_DIR=/tmp LD_LIBRARY_PATH=/tmp CARGO_TARGET_DIR=/tmp/cbss_rust_reference_application_target cargo run --locked --quiet --release --manifest-path tests/drivers/rust_reference_application/Cargo.toml -- /tmp/cbss_rust_reference_application.trace /tmp/cbss_rust_reference_application.ppm"
  exec "cmp tests/fixtures/drivers/reference_application.expected /tmp/cbss_cpp_reference_application.trace"
  exec "cmp /tmp/cbss_cpp_reference_application.trace /tmp/cbss_rust_reference_application.trace"
  exec "cmp tests/fixtures/drivers/reference_application.ppm /tmp/cbss_cpp_reference_application.ppm"
  exec "cmp /tmp/cbss_cpp_reference_application.ppm /tmp/cbss_rust_reference_application.ppm"

task testRustDriverOrc, "Exercise the Rust Craft Driver under ORC":
  exec "mkdir -p /tmp/clay_board_style_system_rust_driver_orc_shared"
  exec "nim c --threads:on --app:lib --mm:orc -d:release --path:src --nimcache:/tmp/clay_board_style_system_rust_driver_orc_shared_nimcache --out:/tmp/clay_board_style_system_rust_driver_orc_shared/libcbss.so src/cbss_c_api.nim"
  exec "env CBSS_LIB_DIR=/tmp/clay_board_style_system_rust_driver_orc_shared LD_LIBRARY_PATH=/tmp/clay_board_style_system_rust_driver_orc_shared CARGO_TARGET_DIR=/tmp/clay_board_style_system_rust_driver_orc_shared_target cargo test --locked --release --manifest-path drivers/rust/Cargo.toml"
  exec "mkdir -p /tmp/clay_board_style_system_rust_driver_orc_static"
  exec "nim c --threads:on --app:staticlib --mm:orc -d:release --path:src --nimcache:/tmp/clay_board_style_system_rust_driver_orc_static_nimcache --out:/tmp/clay_board_style_system_rust_driver_orc_static/libcbss.a src/cbss_c_api.nim"
  exec "env CBSS_LIB_DIR=/tmp/clay_board_style_system_rust_driver_orc_static CBSS_STATIC=1 CARGO_TARGET_DIR=/tmp/clay_board_style_system_rust_driver_orc_static_target cargo test --locked --release --manifest-path drivers/rust/Cargo.toml"

task testCAbiOrc, "Exercise cross-thread C ABI streams under ORC":
  exec "nim c --threads:on --app:lib --mm:orc -d:release --path:src --nimcache:/tmp/clay_board_style_system_c_api_orc_shared_nimcache --out:/tmp/libcbss_orc.so src/cbss_c_api.nim"
  exec "cc -std=c11 -Wall -Wextra -Werror -Iinclude tests/c_api/c_consumer.c -L/tmp -Wl,-rpath,/tmp -l:libcbss_orc.so -lm -o /tmp/clay_board_style_system_c_consumer_orc_shared"
  exec "/tmp/clay_board_style_system_c_consumer_orc_shared"
  exec "c++ -std=c++14 -Wall -Wextra -Werror -Iinclude -Idrivers/cpp/include tests/drivers/cpp_reference.cpp -L/tmp -Wl,-rpath,/tmp -l:libcbss_orc.so -lm -o /tmp/clay_board_style_system_cpp_driver_orc_shared"
  exec "/tmp/clay_board_style_system_cpp_driver_orc_shared"
  exec "cc -std=c11 -Wall -Wextra -Werror -Iinclude tests/c_api/motion_consumer.c -L/tmp -Wl,-rpath,/tmp -l:libcbss_orc.so -lm -o /tmp/clay_board_style_system_c_motion_consumer_orc_shared"
  exec "/tmp/clay_board_style_system_c_motion_consumer_orc_shared"
  exec "cc -std=c11 -Wall -Wextra -Werror -Iinclude tests/c_api/stream_consumer.c -L/tmp -Wl,-rpath,/tmp -l:libcbss_orc.so -lm -lpthread -ldl -o /tmp/clay_board_style_system_c_stream_consumer_orc_shared"
  exec "/tmp/clay_board_style_system_c_stream_consumer_orc_shared"
  exec "nim c --threads:on --app:staticlib --mm:orc -d:release --path:src --nimcache:/tmp/clay_board_style_system_c_api_orc_static_nimcache --out:/tmp/libcbss_orc.a src/cbss_c_api.nim"
  exec "cc -std=c11 -Wall -Wextra -Werror -Iinclude tests/c_api/c_consumer.c /tmp/libcbss_orc.a -lm -lpthread -ldl -o /tmp/clay_board_style_system_c_consumer_orc_static"
  exec "/tmp/clay_board_style_system_c_consumer_orc_static"
  exec "c++ -std=c++14 -Wall -Wextra -Werror -Iinclude -Idrivers/cpp/include tests/drivers/cpp_reference.cpp /tmp/libcbss_orc.a -lm -lpthread -ldl -o /tmp/clay_board_style_system_cpp_driver_orc_static"
  exec "/tmp/clay_board_style_system_cpp_driver_orc_static"
  exec "cc -std=c11 -Wall -Wextra -Werror -Iinclude tests/c_api/motion_consumer.c /tmp/libcbss_orc.a -lm -lpthread -ldl -o /tmp/clay_board_style_system_c_motion_consumer_orc_static"
  exec "/tmp/clay_board_style_system_c_motion_consumer_orc_static"
  exec "cc -std=c11 -Wall -Wextra -Werror -Iinclude tests/c_api/stream_consumer.c /tmp/libcbss_orc.a -lm -lpthread -ldl -o /tmp/clay_board_style_system_c_stream_consumer_orc_static"
  exec "/tmp/clay_board_style_system_c_stream_consumer_orc_static"

task testCAbiValgrind, "Run shared and static C ABI consumers under Valgrind":
  exec "nim c --threads:on --app:lib --mm:arc -d:release -d:useMalloc --path:src --nimcache:/tmp/clay_board_style_system_c_api_valgrind_shared_nimcache --out:/tmp/libcbss.so src/cbss_c_api.nim"
  exec "c++ -std=c++14 -Wall -Wextra -Werror -Iinclude -Idrivers/cpp/include tests/drivers/cpp_reference.cpp -L/tmp -Wl,-rpath,/tmp -lcbss -lm -o /tmp/clay_board_style_system_cpp_driver_shared"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_cpp_driver_shared"
  exec "cc -std=c11 -Wall -Wextra -Werror -Iinclude tests/c_api/c_consumer.c -L/tmp -Wl,-rpath,/tmp -lcbss -lm -o /tmp/clay_board_style_system_c_consumer_shared"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_c_consumer_shared"
  exec "cc -std=c11 -Wall -Wextra -Werror -Iinclude tests/c_api/motion_consumer.c -L/tmp -Wl,-rpath,/tmp -lcbss -lm -o /tmp/clay_board_style_system_c_motion_consumer_shared"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_c_motion_consumer_shared"
  exec "cc -std=c11 -Wall -Wextra -Werror -Iinclude tests/c_api/stream_consumer.c -L/tmp -Wl,-rpath,/tmp -lcbss -lm -lpthread -ldl -o /tmp/clay_board_style_system_c_stream_consumer_shared"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_c_stream_consumer_shared"
  exec "nim c --threads:on --app:staticlib --mm:arc -d:release -d:useMalloc --path:src --nimcache:/tmp/clay_board_style_system_c_api_valgrind_static_nimcache --out:/tmp/libcbss.a src/cbss_c_api.nim"
  exec "c++ -std=c++14 -Wall -Wextra -Werror -Iinclude -Idrivers/cpp/include tests/drivers/cpp_reference.cpp /tmp/libcbss.a -lm -lpthread -ldl -o /tmp/clay_board_style_system_cpp_driver_static"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_cpp_driver_static"
  exec "cc -std=c11 -Wall -Wextra -Werror -Iinclude tests/c_api/c_consumer.c /tmp/libcbss.a -lm -lpthread -ldl -o /tmp/clay_board_style_system_c_consumer_static"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_c_consumer_static"
  exec "cc -std=c11 -Wall -Wextra -Werror -Iinclude tests/c_api/motion_consumer.c /tmp/libcbss.a -lm -lpthread -ldl -o /tmp/clay_board_style_system_c_motion_consumer_static"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_c_motion_consumer_static"
  exec "cc -std=c11 -Wall -Wextra -Werror -Iinclude tests/c_api/stream_consumer.c /tmp/libcbss.a -lm -lpthread -ldl -o /tmp/clay_board_style_system_c_stream_consumer_static"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_c_stream_consumer_static"

task testWidgetLifecycleValgrind, "Run ARC widget lifecycle checks under Valgrind":
  exec "nim c --mm:arc -d:release -d:useMalloc --path:src --nimcache:/tmp/clay_board_style_system_widget_lifecycle_nimcache --out:/tmp/clay_board_style_system_widget_lifecycle tests/memory/widget_lifecycle.nim"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_widget_lifecycle"

task testEventLifecycleValgrind, "Run ARC event lifecycle checks under Valgrind":
  exec "nim c --mm:arc -d:release -d:useMalloc --path:src --nimcache:/tmp/clay_board_style_system_event_lifecycle_nimcache --out:/tmp/clay_board_style_system_event_lifecycle tests/memory/event_lifecycle.nim"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_event_lifecycle"

task testRasterSurfaceValgrind, "Run ARC and ORC RasterSurface ownership checks under Valgrind":
  for memoryModel in ["arc", "orc"]:
    for test in [
      ("raster_surface", "tests/core/test_raster_surface.nim"),
      ("retained_damage", "tests/paint/test_retained_damage.nim"),
      ("retained_canvas", "tests/paint/test_retained_canvas_raster.nim")
    ]:
      let artifact = "/tmp/clay_board_style_system_" & test[0] & "_" & memoryModel & "_valgrind"
      let nimcache = artifact & "_nimcache"
      exec "nim c --mm:" & memoryModel & " -d:release -d:useMalloc --path:src --nimcache:\"" & nimcache & "\" --out:\"" & artifact & "\" " & test[1]
      exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 \"" & artifact & "\""

task testGpuHostValgrind, "Run ARC and ORC GPU host lifecycle checks under Valgrind":
  for memoryModel in ["arc", "orc"]:
    let artifact = "/tmp/clay_board_style_system_gpu_host_" & memoryModel & "_valgrind"
    let nimcache = artifact & "_nimcache"
    exec "nim c --mm:" & memoryModel & " -d:release -d:useMalloc --path:src --nimcache:\"" & nimcache & "\" --out:\"" & artifact & "\" tests/runtime/test_gpu_host.nim"
    exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 \"" & artifact & "\""

task testValidationValgrind, "Run ARC and ORC validation and password-input checks under Valgrind":
  for memoryModel in ["arc", "orc"]:
    for test in [
      ("validation", "tests/runtime/test_validation.nim"),
      ("validation_controls", "tests/runtime/test_validation_controls.nim"),
      ("form", "tests/runtime/test_form.nim"),
      ("text_input", "tests/runtime/test_text_input.nim")
    ]:
      let name = test[0]
      let source = test[1]
      let suffix = name & "_" & memoryModel & "_valgrind"
      let artifact = "/tmp/clay_board_style_system_" & suffix
      let nimcache = "/tmp/clay_board_style_system_" & suffix & "_nimcache"
      exec "nim c --mm:" & memoryModel & " -d:release -d:useMalloc --path:src --nimcache:" & nimcache & " --out:" & artifact & " " & source
      exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 " & artifact

task testStreamMailboxValgrind, "Run the threaded ARC stream mailbox under Valgrind":
  exec "nim c --threads:on --mm:arc -d:release -d:useMalloc --path:src --nimcache:/tmp/clay_board_style_system_stream_mailbox_nimcache --out:/tmp/clay_board_style_system_stream_mailbox tests/data/test_stream_mailbox_threaded.nim"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_stream_mailbox"

task testCueValgrind, "Run Cue and test-driver lifecycle checks under Valgrind":
  for memoryModel in ["arc", "orc"]:
    let artifact = "/tmp/clay_board_style_system_test_driver_" & memoryModel & "_valgrind"
    exec "nim c --mm:" & memoryModel & " -d:release -d:useMalloc --path:src --nimcache:" & artifact & "_nimcache --out:" & artifact & " tests/memory/test_driver_lifecycle.nim"
    # This scoped fixture has no unittest globals; every leak kind must fail CI.
    exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=all --error-exitcode=99 " & artifact
  exec "nim c --mm:arc -d:release -d:cbssFrontendTrace -d:useMalloc --path:src --nimcache:/tmp/clay_board_style_system_frontend_trace_valgrind_nimcache --out:/tmp/clay_board_style_system_frontend_trace_valgrind tests/runtime/test_frontend_trace.nim"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_frontend_trace_valgrind"
  exec "nim c --mm:arc -d:release -d:useMalloc --path:src --nimcache:/tmp/clay_board_style_system_command_valgrind_nimcache --out:/tmp/clay_board_style_system_command_valgrind tests/runtime/test_command.nim"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_command_valgrind"
  exec "nim c --mm:arc -d:release -d:useMalloc --path:src --nimcache:/tmp/clay_board_style_system_cue_valgrind_nimcache --out:/tmp/clay_board_style_system_cue_valgrind tests/runtime/test_cue.nim"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_cue_valgrind"
  exec "nim c --mm:arc -d:release -d:useMalloc --path:src --nimcache:/tmp/clay_board_style_system_cue_trigger_valgrind_nimcache --out:/tmp/clay_board_style_system_cue_trigger_valgrind tests/runtime/test_cue_trigger.nim"
  exec "nim c --mm:arc -d:release -d:useMalloc --path:src --nimcache:/tmp/clay_board_style_system_cue_occurrences_valgrind_nimcache --out:/tmp/clay_board_style_system_cue_occurrences_valgrind tests/runtime/test_cue_occurrences.nim"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_cue_trigger_valgrind"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_cue_occurrences_valgrind"
  exec "nim c --mm:arc -d:release -d:useMalloc --path:src --nimcache:/tmp/clay_board_style_system_cue_command_valgrind_nimcache --out:/tmp/clay_board_style_system_cue_command_valgrind tests/runtime/test_cue_command.nim"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_cue_command_valgrind"
  exec "nim c --mm:arc -d:release -d:useMalloc --path:src --nimcache:/tmp/clay_board_style_system_cue_canvas_valgrind_nimcache --out:/tmp/clay_board_style_system_cue_canvas_valgrind tests/runtime/test_cue_canvas.nim"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_cue_canvas_valgrind"
  exec "nim c --mm:arc -d:release -d:useMalloc --path:src --nimcache:/tmp/clay_board_style_system_cue_motion_valgrind_nimcache --out:/tmp/clay_board_style_system_cue_motion_valgrind tests/runtime/test_cue_motion.nim"
  exec "valgrind --vgdb=no --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=definite,indirect --error-exitcode=99 /tmp/clay_board_style_system_cue_motion_valgrind"

task setupBundled, "Use the repository development runtime for static SDL3 linking":
  exec "nim c -r --mm:arc --nimcache:/tmp/clay_board_style_system_setup_nimcache --out:/tmp/cbss_configure src/cbss_configure.nim bundled vendor/sdl3 ."

task setupSystem, "Dynamically link SDL3 and the image bridge from the system":
  exec "nim c -r --mm:arc --nimcache:/tmp/clay_board_style_system_setup_nimcache --out:/tmp/cbss_configure src/cbss_configure.nim system ."

task bench, "Run compiled pipeline benchmarks (not part of the product build)":
  exec "nim c -r -d:release --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_color_bench_nimcache --out:/tmp/clay_board_style_system_color_conversion_benchmark tests/perf/color_conversion_benchmark.nim"
  exec "nim c -r -d:release --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_bench_nimcache --out:/tmp/clay_board_style_system_pipeline_benchmark tests/perf/pipeline_benchmark.nim"
  exec "nim c -r -d:release --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_dirty_bench_nimcache --out:/tmp/clay_board_style_system_dirty_subtree_benchmark tests/perf/dirty_subtree_benchmark.nim"
  exec "nim c -r -d:release --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_frontend_bench_nimcache --out:/tmp/clay_board_style_system_frontend_runtime_benchmark tests/perf/frontend_runtime_benchmark.nim"
  exec "nim c -r -d:release -d:cbssFrontendTrace --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_frontend_trace_bench_nimcache --out:/tmp/clay_board_style_system_frontend_trace_benchmark tests/perf/frontend_trace_benchmark.nim"
  exec "nim c -r -d:release --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_navigation_bench_nimcache --out:/tmp/clay_board_style_system_navigation_screen_host_benchmark tests/perf/navigation_screen_host_benchmark.nim"
  exec "nim c -r -d:release --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_render_surface_bench_nimcache --out:/tmp/clay_board_style_system_render_surface_benchmark tests/perf/render_surface_benchmark.nim"
  exec "nim c -r -d:release --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_validation_bench_nimcache --out:/tmp/clay_board_style_system_validation_benchmark tests/perf/validation_benchmark.nim"
  exec "nim c -r -d:release --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_virtualization_bench_nimcache --out:/tmp/clay_board_style_system_virtualization_benchmark tests/perf/virtualization_benchmark.nim"
  exec "nim c -r -d:release --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_virtual_node_pool_bench_nimcache --out:/tmp/clay_board_style_system_virtual_node_pool_benchmark tests/perf/virtual_node_pool_benchmark.nim"

task demo, "Run the paint command demo":
  exec "nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_nimcache --out:/tmp/clay_board_style_system_paint_demo examples/paint_demo.nim"

task renderDemo, "Render the demo to a PPM image":
  exec "nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_nimcache --out:/tmp/clay_board_style_system_render_demo examples/render_demo.nim"

task componentDemo, "Run the typed component authoring demo":
  exec "nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_component_demo_nimcache --out:/tmp/clay_board_style_system_component_demo examples/component_demo.nim"

task firstForm, "Run the SDL3 name badge form and Canvas quickstart":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:nimcache/first_form --out:nimcache/first_form_demo examples/first_form.nim"

task buildSdl3Demo, "Build the SDL3 demo":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "nim c --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_sdl3_nimcache --out:/tmp/clay_board_style_system_sdl3_demo examples/sdl3_demo.nim"

task sdl3Demo, "Run the SDL3 demo":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_sdl3_nimcache --out:/tmp/clay_board_style_system_sdl3_demo examples/sdl3_demo.nim"

task navigationDemo, "Run the Version 0.2 native navigation demo":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_navigation_demo_nimcache --out:/tmp/clay_board_style_system_navigation_demo examples/navigation_demo.nim"

task v03CanvasDemo, "Run the Version 0.3 Canvas and color demo":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_v03_canvas_demo_nimcache --out:/tmp/clay_board_style_system_v03_canvas_demo examples/v03_canvas_demo.nim"

task rasterSurfaceDemo, "Run the retained partial-update RasterSurface demo":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_raster_surface_demo_nimcache --out:/tmp/clay_board_style_system_raster_surface_demo examples/raster_surface_demo.nim"

task loadingIndicatorDemo, "Run the Canvas loading indicator demo":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_loading_indicator_demo_nimcache --out:/tmp/clay_board_style_system_loading_indicator_demo examples/loading_indicator_demo.nim"

task doorButtonCanvasDemo, "Run the font-relative Canvas door button demo":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_door_button_canvas_demo_nimcache --out:/tmp/clay_board_style_system_door_button_canvas_demo examples/door_button_canvas_demo.nim"

task declarativeMotionDemo, "Run the declarative transition and keyframe demo":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_declarative_motion_demo_nimcache --out:/tmp/clay_board_style_system_declarative_motion_demo examples/declarative_motion_demo.nim"

task orchestrationDemo, "Run the Version 0.5 Cue orchestration demo":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_orchestration_demo_nimcache --out:/tmp/clay_board_style_system_orchestration_demo examples/orchestration_demo.nim"

task validationDemo, "Run the Version 0.5 reactive form validation demo":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_validation_demo_nimcache --out:/tmp/clay_board_style_system_validation_demo examples/validation_demo.nim"

task cueMotionGraphicsDemo, "Run the Cue typography motion-graphics demo":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_cue_motion_graphics_demo_nimcache --out:/tmp/clay_board_style_system_cue_motion_graphics_demo examples/cue_motion_graphics_demo.nim"

task cueGeometryMotionDemo, "Run the Cue geometry motion-graphics demo":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_cue_geometry_motion_demo_nimcache --out:/tmp/clay_board_style_system_cue_geometry_motion_demo examples/cue_geometry_motion_demo.nim"

task popInfographicDemo, "Run the pop infographic application demo":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_pop_infographic_demo_nimcache --out:/tmp/clay_board_style_system_pop_infographic_demo examples/pop_infographic_demo.nim"

task kawaiiCompanionDemo, "Run the kawaii daily companion application demo":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_kawaii_companion_demo_nimcache --out:/tmp/clay_board_style_system_kawaii_companion_demo examples/kawaii_companion_demo.nim"

task luxuryHotelDemo, "Run the luxury hotel concierge application demo":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_luxury_hotel_demo_nimcache --out:/tmp/clay_board_style_system_luxury_hotel_demo examples/luxury_hotel_demo.nim"

task physicsBoxes, "Drop Box2D bodies onto a Canvas (requires box2d 0.1.1)":
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "nim c -r -d:release --mm:arc --path:src -d:cbssSdl3LinkMode=bundled -d:cbssRuntimeRoot=vendor/sdl3 --nimcache:nimcache/physics_boxes --out:nimcache/physics_boxes_demo examples/physics_boxes.nim"

task cameraPreview, "Show an animated test pattern without opening a camera":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r -d:release --mm:arc --path:src --nimcache:nimcache/camera_preview_cache --out:nimcache/camera_preview examples/camera_preview.nim"

task tiledGarden, "Explore a Tiled map with animated water and two layers":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r -d:release --mm:arc --path:src --nimcache:nimcache/tiled_garden --out:nimcache/tiled_map_demo examples/tiled_map_demo.nim"

task tiledPanel, "Inspect a Tiled map alongside form controls":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r -d:release --mm:arc --path:src --nimcache:nimcache/tiled_panel --out:nimcache/tiled_panel_demo examples/tiled_panel.nim"

task touchCanvas, "Pan, zoom and rotate a Canvas with touch or keyboard input":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r -d:release --mm:arc --path:src --nimcache:nimcache/touch_canvas --out:nimcache/touch_canvas_demo examples/touch_canvas.nim"

task v08Studio, "Explore color filters, pixel editing and animated curves":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r -d:release --mm:arc --path:src --nimcache:nimcache/v08_studio --out:nimcache/v08_studio_demo examples/v08_studio_demo.nim"

task v07DesignShowcase, "Run the five-scene Version 0.7 design showcase":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r -d:release --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_v07_design_showcase_nimcache --out:/tmp/clay_board_style_system_v07_design_showcase examples/v07_design_showcase_demo.nim"

task buildCosmicTextBridge, "Build the Rust cosmic-text C ABI bridge":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"

task testCosmicTextBridge, "Run the cosmic-text bridge integration test":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "env LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_cosmic_text_nimcache --out:/tmp/clay_board_style_system_cosmic_text_test tests/text/test_cosmic_text_engine.nim"

task buildImageBridge, "Build the image-decoding C ABI bridge":
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"

task testImageBridge, "Run the image-decoding C ABI bridge tests":
  exec "cargo test --locked --release --manifest-path native/image_bridge/Cargo.toml"

task testSdl3Wayland, "Run the optional SDL3 Wayland real-window smoke test":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env CBSS_RUN_WAYLAND_E2E=1 LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_sdl3_wayland_nimcache --out:/tmp/clay_board_style_system_sdl3_wayland_smoke tests/integration/test_sdl3_wayland_smoke.nim"

task testSdl3LargePasteWayland, "Run the optional SDL3 Wayland large-paste regression test":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env CBSS_RUN_WAYLAND_E2E=1 LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_sdl3_large_paste_nimcache --out:/tmp/clay_board_style_system_sdl3_large_paste tests/integration/test_sdl3_large_paste.nim"

task testSdl3NavigationWayland, "Run the optional SDL3 Wayland navigation scenario":
  exec "cargo build --locked --release --manifest-path native/cosmic_text_bridge/Cargo.toml"
  exec "cargo build --locked --release --manifest-path native/image_bridge/Cargo.toml"
  exec "env CBSS_RUN_WAYLAND_E2E=1 LD_LIBRARY_PATH=native/cosmic_text_bridge/target/release:native/image_bridge/target/release nim c -r --mm:arc --path:src --nimcache:/tmp/clay_board_style_system_sdl3_navigation_nimcache --out:/tmp/clay_board_style_system_sdl3_navigation tests/integration/test_sdl3_navigation.nim"
