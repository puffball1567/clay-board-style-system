import std/[algorithm, os, osproc, sequtils, strutils, tempfiles]

const excludedTests = [
  "tests/audio/test_audio.nim",
  "tests/backends/test_bgfx_adapter_compile.nim",
  "tests/backends/test_bgfx_direct_pixels.nim",
  "tests/backends/test_bgfx_host_noop.nim",
  "tests/backends/test_bgfx_sdl_gl_sharing.nim",
  "tests/backends/test_shaderc_integration.nim",
  "tests/integration/atspi_linux_fixture.nim",
  "tests/integration/test_sdl3_large_paste.nim",
  "tests/integration/test_sdl3_wayland_smoke.nim",
  # The native runners import these helpers with their matching engine flags.
  "tests/physics/debug2d.nim",
  "tests/physics/debug3d.nim",
  "tests/physics/test_box2d.nim",
  "tests/physics/test_jolt.nim",
  "tests/perf/color_conversion_benchmark.nim",
  "tests/perf/dirty_subtree_benchmark.nim",
  "tests/perf/frontend_runtime_benchmark.nim",
  "tests/perf/navigation_screen_host_benchmark.nim",
  "tests/perf/pipeline_benchmark.nim",
  "tests/text/test_cosmic_text_engine.nim"
]

const portableExcludedTests = [
  "tests/backends/test_atspi_linux_dbus.nim",
  "tests/backends/test_sdl3_gamepad.nim",
  "tests/backends/test_sdl3_image_loader.nim",
  "tests/backends/test_sdl3_image_rendering.nim",
  "tests/backends/test_sdl3_camera.nim",
  "tests/backends/test_sdl3_pen_input.nim",
  "tests/backends/test_sdl3_stream_wake.nim",
  "tests/backends/test_sdl3_text_event_guard.nim",
  "tests/backends/test_sdl3_wheel_coalescing.nim",
  "tests/integration/test_demo_layout.nim",
  "tests/integration/test_luxury_hotel_responsive.nim",
  "tests/integration/test_sdl3_form_window.nim",
  "tests/integration/test_sdl3_navigation.nim",
  "tests/integration/test_sdl3_transform_render.nim",
  "tests/testing/test_sdl3_wayland_driver.nim"
]

proc isTestTarget*(relative: string; portable: bool): bool =
  relative.endsWith(".nim") and relative notin excludedTests and
    (not portable or relative notin portableExcludedTests)

proc normalizedRelative(path, root: string): string =
  path.relativePath(root).replace('\\', '/')

proc artifactName(path: string): string =
  result = path.changeFileExt("")
  for index in 0 ..< result.len:
    if not result[index].isAlphaNumeric():
      result[index] = '_'

proc selectTestShard*[T](values: openArray[T]; shardIndex, shardCount: int): seq[T] =
  if shardCount <= 0:
    raise newException(ValueError, "test shard count must be positive")
  if shardIndex < 0 or shardIndex >= shardCount:
    raise newException(ValueError, "test shard index is outside the shard count")
  for index, value in values:
    if index mod shardCount == shardIndex:
      result.add(value)

proc main() =
  var portable = false
  var memoryModel = "arc"
  var shardIndex = 0
  var shardCount = 1
  for argument in commandLineParams():
    case argument
    of "--portable":
      portable = true
    of "--memory:arc":
      memoryModel = "arc"
    of "--memory:orc":
      memoryModel = "orc"
    else:
      try:
        if argument.startsWith("--shard-index:"):
          shardIndex = argument["--shard-index:".len .. ^1].parseInt()
        elif argument.startsWith("--shard-count:"):
          shardCount = argument["--shard-count:".len .. ^1].parseInt()
        else:
          raise newException(ValueError, "unknown argument")
      except ValueError:
        stderr.writeLine(
          "Usage: run_tests [--portable] [--memory:arc|--memory:orc] " &
          "[--shard-index:N --shard-count:N]"
        )
        quit(QuitFailure)

  if shardCount <= 0 or shardIndex < 0 or shardIndex >= shardCount:
    stderr.writeLine("Invalid test shard: index must be in 0 ..< count.")
    quit(QuitFailure)

  let repoRoot = currentSourcePath().parentDir().parentDir()
  let testsRoot = repoRoot / "tests"
  let runRoot = createTempDir("cbss-tests-", "")
  var tests: seq[string]

  defer:
    try:
      removeDir(runRoot)
    except OSError:
      discard

  for path in walkDirRec(testsRoot):
    let relative = path.normalizedRelative(repoRoot)
    if isTestTarget(relative, portable): tests.add(relative)
  tests.sort()
  tests = tests.selectTestShard(shardIndex, shardCount)

  if tests.len == 0:
    stderr.writeLine("No CBSS tests were discovered for this shard.")
    quit(QuitFailure)

  for relative in tests:
    let name = relative.artifactName()
    var arguments = @[
      "nim", "c", "-r",
      "--hints:off",
      "--verbosity:0",
      "--mm:" & memoryModel,
      "--path:" & (repoRoot / "src"),
    ]
    if relative.startsWith("tests/perf/"):
      arguments.add("-d:release")
    if relative == "tests/data/test_stream_mailbox_threaded.nim":
      arguments.add("--threads:on")
    if not portable:
      arguments.add("-d:cbssSdl3LinkMode=bundled")
      arguments.add("-d:cbssRuntimeRoot=" & (repoRoot / "vendor/sdl3"))
    arguments.add("--nimcache:" & (runRoot / ("cache_" & name)))
    arguments.add("--out:" & (runRoot / name))
    arguments.add(repoRoot / relative)
    var command = arguments.mapIt(it.quoteShell()).join(" ")
    when defined(linux):
      if not portable:
        let bridgeLibraryPath = [
          repoRoot / "native" / "cosmic_text_bridge" / "target" / "release",
          repoRoot / "native" / "image_bridge" / "target" / "release"
        ].join(":")
        command = "env LD_LIBRARY_PATH=" & bridgeLibraryPath.quoteShell & " " & command

    stdout.writeLine("\n==> " & relative)
    let execution = execCmdEx(command, options = {poUsePath, poStdErrToStdOut})
    stdout.write(execution.output)
    if execution.exitCode != 0:
      stderr.writeLine("FAILED: " & relative)
      quit(execution.exitCode)

  let profile = (if portable: "portable" else: "full") & ", " & memoryModel
  stdout.writeLine(
    "\nPassed " & $tests.len & " discovered test files (" & profile &
    " profile, shard " & $(shardIndex + 1) & "/" & $shardCount & ")."
  )

when isMainModule:
  main()
