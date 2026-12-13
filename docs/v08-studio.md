# CBSS Studio

Try three interactive examples in one 1040 × 664 SDL3 window. The [launcher](../examples/v08_studio_demo.nim)
uses the CBSS Canvas and SDL3 renderer. All artwork is generated in Nim at
runtime. The screenshots below are previews, so the demos need no image files.

On Linux x86-64, follow the [repository setup](../README.md) and run these
commands from the project root with Nim, Nimble and Rust installed.

```sh
nimble setupBundled
nimble v08Studio
```

Choose a tab with the pointer, **1**, **2**, **3** or the arrow keys. Changes
survive tab switches and last until you close the window with **Esc**.

## 1. Color Lab

![A sailboat on a mountain lake with the sunset filter applied to the right of a draggable divider](studio/color.webp)

Select a preset, then drag across the lake to compare it with the original.
**Intensity** blends the effect in. **Full effect** expands the processed area
without changing the strength. **Reset** returns to the initial sunset view.

[Color Lab](../examples/studio/color_lab.nim) publishes the landscape once.
A clipped Canvas layer applies an RGB color matrix to the right side of the
image. The standard task runs the matrix on the CPU.

## 2. Pixel Studio

![A pixel cat against a starry sky, a palette and undo tools](studio/pixel.webp)

Choose one of ten colors and drag across the grid. **Z** or **Undo** reverses a
whole stroke. Toggle **Grid** for a clean preview, **Clear** to start over, or
**Restore cat** to bring the original back. The last 32 edits are kept in memory.

[Pixel Studio](../examples/studio/pixel_studio.nim) interpolates between pointer
samples and publishes only changed 24 × 24 regions of a retained raster surface.
The grid is a separate overlay.

## 3. Motion Lab

![A woven ring of luminous cyan and violet curves with speed and twist controls](studio/motion.webp)

Pick a pattern and drag horizontally over the artwork to twist the curves.
Press **Space** to pause, adjust the twist while paused, then press **Rewind**
to inspect the starting frame of the selected pattern.

[Motion Lab](../examples/studio/motion_lab.nim) computes the curves on the CPU
and transfers each complete RGBA buffer to `RasterSurface.replaceOwnedPixels`.
Switching tabs or pausing stops the animation loop.

## Optional bgfx color filter

On Linux X11 with EGL and OpenGL 4.3, use the same compatible bgfxim, bgfx,
bx, bimg and official shaderc checkouts as the [GPU showcase](v07-showcases.md#gpu-showcase).
Set `CBSS_BGFXIM_PATH`, `CBSS_BGFX_PATH`, `CBSS_BX_PATH`, `CBSS_BIMG_PATH`
and `CBSS_SHADERC` in the environment and run the following command.

```sh
nimble v08GpuStudio
```

The [optional adapter](../examples/studio/gpu_filter.nim) compiles the matrix
shaders at startup. It shares the SDL layer with bgfx through an EGL context.
SDL owns the window and final presentation. Only Color Lab uses the bgfx pass.
The GPU task reports a failed pass so you can distinguish it from the default
CPU implementation.

## First-frame captures

`CBSS_STUDIO_SCENE` selects `color`, `pixel` or `motion`. Set
`CBSS_STUDIO_CAPTURE` to write the first frame as a binary PPM and exit.
The standard task also works with SDL's dummy video driver for headless checks.

```sh
SDL_VIDEODRIVER=dummy SDL_RENDER_DRIVER=software \
  CBSS_STUDIO_SCENE=motion CBSS_STUDIO_CAPTURE=motion.ppm nimble v08Studio
```
