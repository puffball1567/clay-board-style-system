# SPDX-License-Identifier: Apache-2.0
## Optional Linux EGL path. SDL owns the window and the final presentation.

import std/os
import bgfx
import clay_board_style_system/backends/bgfx/[adapter, sdl3_opengl_context,
  sdl3_opengl_layer_filter]
import clay_board_style_system/backends/sdl3/renderer
import clay_board_style_system/build/gpu_shader_compiler
import clay_board_style_system/paint/layer_color_filter
import clay_board_style_system/runtime/[gpu_color_matrix, gpu_host, gpu_shader_package]
import ./controls

type StudioFilter = ref object
  shared: Sdl3BgfxOpenGlContext
  host: GpuHost
  material: GpuColorMatrixMaterial
  applied*: bool

proc closeStudioFilter*(renderer: var Sdl3Renderer; gpu: StudioFilter) =
  renderer.setGpuLayerColorFilter(nil)
  defer: gpu.shared.close()
  if not gpu.host.isNil:
    gpu.shared.withSdl3BgfxOpenGlContext:
      gpu.material.release()
      gpu.host.close()

proc installStudioFilter*(renderer: var Sdl3Renderer): StudioFilter =
  let compiler = gpuShaderCompilerConfig(getEnv("CBSS_SHADERC"),
    [getEnv("CBSS_BGFX_SHADER_INCLUDE")])
  let target = gpuShaderCompileTarget(gsbtOpenGL, gscpLinux, "330")
  let vertex = gpuColorMatrixVertexSource().compileGpuShader(target, compiler).artifact
  let fragment = gpuColorMatrixFragmentSource().compileGpuShader(target, compiler).artifact
  let shared = newSdl3BgfxOpenGlContext(renderer.nativeSdl3Renderer())
  result = StudioFilter(shared: shared)
  try:
    shared.withSdl3BgfxOpenGlContext:
      if BGFX.renderFrame(0) != BGFX_RENDER_FRAME_NO_CONTEXT:
        raise newException(GpuHostError, "Studio requires its own bgfx runtime")
      var options = defaultBgfxHostOptions()
      options.rendererType = BGFX_RENDERER_TYPE_OPENGL
      options.platformData = shared.platformData()
      options.flushWithoutPresent = true
      let host = openGpuHost(newBgfxBackend(options), ghoOwned,
        GpuHostConfig(width: windowWidth, height: windowHeight,
          resetFlags: BGFX_RESET_FLIP_AFTER_RENDER))
      result.host = host
      let ns = host.createGpuNamespace("Color Lab", GpuResourceBudget(
        persistentBytes: 64 * 1024 * 1024, maxResources: 24, workUnitsPerFrame: 4))
      result.material = newGpuColorMatrixMaterial(host, ns, vertex, fragment)
      let apply = newSdl3BgfxOpenGlLayerColorFilter(shared, host, ns, result.material)
      let gpu = result
      # A GPU demo should report a failed pass instead of silently showing CPU pixels.
      renderer.setGpuLayerColorFilter(
        proc(native, destination: pointer; filter: LayerColorFilter): bool =
          if not apply(native, destination, filter):
            raise newException(GpuHostError, "Studio could not filter the shared SDL layer")
          gpu.applied = true
          true)
  except:
    renderer.closeStudioFilter(result)
    raise
