# Changelog

All notable user-facing changes will be documented in this file.

The project follows Semantic Versioning after the initial developer-preview
release. Before 1.0, minor releases may contain public API changes.

## [Unreleased]

## [0.10.0] - 2026-12-21

### Added

- SDL3 forms receive native touch events. The first contact can operate
  ordinary controls while additional fingers send separate samples to their
  original targets, including Canvas surfaces. Window blur cancels all
  active contacts.
- Canvas can recognize taps, double taps and long presses. The SDL3 form
  host wakes for a pending long press without polling or animating the view.
- A touch drag over scrollable content cancels the pending button press when
  it passes the drag threshold. Taps still click, and controls that already
  captured the touch keep receiving it.
- SDL3 forms continue scrolling after a fast touch drag. Motion slows to a
  stop, respects the scroll boundary, and stops early on renewed input
  or window blur.
- Canvas reports directional swipes after the end of a fast one-finger pan.
- SDL3 forms can receive pen strokes and raw finger input at the same time.
  Set `palmRejection = prWhilePenDown` to suppress finger contacts while a pen
  tip is down. Canvas continues to receive individual pen pressure samples.
- Hold a finger on a text input or textarea to select text and open its edit
  menu. Drag either handle to adjust the selection. The menu uses the existing
  clipboard actions, and the SDL3 renderer exposes screen keyboard availability
  and visibility.
- Canvas applications can interpolate stroke samples between pointer events.
  The opt-in helper preserves event endpoints and interpolates position,
  pressure, and time in Canvas-local coordinates.
- The Linux AT-SPI transport exposes text, caret and selection queries for
  text inputs and textareas. Assistive clients can edit writable fields
  through the existing control and clipboard operations.

### Changed

- SDL3 forms combine adjacent same-direction touch moves after a scroll
  container takes ownership. Reversals, contact transitions and raw Canvas
  samples still receive separate dispatches.

## [0.9.0] - 2026-12-18

### Added

- [Gamepad input](docs/gamepads.md) for SDL3 forms and Canvas. Navigate
  controls, receive mapped input on a focused surface or try a controller
  in the garden demo. Feedback and motion sensors are optional.
- [Optional physics adapters](docs/physics.md) for Box2D and Jolt, with a
  fixed-step clock, scheduler deadlines, pose snapshots, contact events
  and a Canvas demo. The GUI build keeps its existing dependencies.
- [Pose interpolation](docs/physics.md#interpolate-poses-for-display) blends
  the last two 2D or 3D snapshots between physics ticks. The Box2D demo uses
  the interpolated transform for drawing and live bodies for picking.
- The physics adapters support additional shapes, mass and surface properties,
  velocity, continuous forces, impulses, torque and closest-hit ray queries.
  Click a column in the demo to launch its top box.
- Box2D and Jolt now support [collision layers and area queries](docs/physics.md#collision-layers-and-area-queries).
  Filter rays and overlaps independently of physical contacts. Press B in
  the demo to bounce only the boxes near the floor.
- Box2D and Jolt support [distance joints and springs](docs/physics.md#distance-joints-and-springs).
  Attach bodies at their centres or at world-space points and change the
  frequency and damping during simulation.
- [Media and game Cue triggers](docs/cue-occurrences.md) for timeline
  markers, meter thresholds, physics contacts and sprite-frame entries.
- Motion Scene sprites now support per-frame durations, finite and continuous
  playback, pause and resume, and optional frame-entry events. The opt-in
  player schedules wake-ups at frame boundaries.
- [Camera and video preview](docs/camera-preview.md) on Canvas with
  explicit SDL3 camera selection, permission state and timestamped frames.
- Canvas can display finite orthogonal Tiled JSON maps using application-owned
  atlases. The new garden demo shows animated water, layer toggling, zoom and
  scrolling. Only visible animated tiles request frame deadlines.
- [Optional audio mixer and capture](docs/audio.md) with scheduled sound
  effects, streamed music, spatial positions, offline mixing and a bounded
  microphone buffer.
- An optional Tiled layer cache keeps one raster per visible, nonempty layer.
  Frame changes and published atlas edits update the affected cells. The
  garden demo uses the cache with SDL3 retained rendering.
- [Physics debug drawing](docs/physics.md#debug-drawing) overlays bounded
  Box2D and Jolt wireframes on Canvas. Press D in `nimble physicsBoxes` to
  show collision outlines, contacts and normals. Jolt capture requires
  the optional debug renderer build.
- [Tiled map selection](docs/tiled-maps.md#inspect-a-map-in-a-form) supports
  clicks, arrow keys and a clipped selection overlay. Run `nimble tiledPanel`
  to try the map and standard buttons in one form.

### Changed

- Scrolling a cached Tiled map now reuses overlapping rows and columns.
  The retained renderer keeps unchanged controls after the map clean when
  scrolling changes the number of draw commands.
- CPU raster sampling and SDL3 texture uploads borrow the published pixel
  buffer, avoiding whole-image copies for individual samples and partial uploads.

### Fixed

- The prepared joltnim 0.2.0 binding releases the body and world references
  held by a destroyed constraint. Rerun `tools/physics/prepare_joltnim.sh`
  on the original binding before building the new joint code.

## [0.8.0] - 2026-12-14

### Changed

- SDL3 skips shared OpenGL context handoffs and bgfx frame submissions for
  direct draws fully outside the output-pixel clip.

- bgfx partial texture updates copy only the changed pixels into transfer
  memory, including narrow rectangles backed by wide raster rows.

- GPU Canvas hands completed, tightly packed RGBA8 buffers directly to
  RasterSurface publication, reducing CPU image copies during readback.

- GPU Canvas skips CPU pixel processing for completed readbacks that will
  never be displayed. Texture and buffer callers can also discard completed
  readbacks explicitly.

- Updated the bundled Linux x86_64 SDL3 libraries and vendored headers to
  stable SDL 3.4.18, and aligned the Nim bindings with its pen-event ABI and
  exported API.

### Fixed

- Application-reported GPU device loss invalidates readback handles while
  keeping in-flight destination memory alive through backend shutdown or
  restoration.

- Keep font families, OpenType features and variation settings alive while
  cosmic-text measures, rasterizes and positions text. Empty registries now
  return half-em font units without asking cosmic-text to shape a missing font.

- GPU namespaces use distinct IDs across hosts, preventing foreign resource and
  readback handles from matching local objects.

- GPU recovery validates refreshed presentation capabilities before reopening
  the host or rebuilding namespaces.

- A GPU frame rejected by the host cannot be queued for direct display after
  a later frame succeeds. Frame tokens are valid only on their issuing host
  and device generation.

- A second open of the same GPU backend context leaves the first host running,
  including while it is recovering from device loss.

- GPU displays preserve the last accepted output when a caller-owned frame is
  rejected. Filtered raster displays retry its upload and filter work.

- Raster textures and retained layers catch up on all recent publications,
  preserving changes made between frames and reducing full texture uploads.

- Retained GPU filter displays use readback on backends that can present
  textures directly but cannot present their RenderTarget outputs directly.

- Borrowed GPU hosts keep active frames and their resources available until
  callers finish the frame and retry closing the host.

- Filtered Motion Scene displays preserve the previous output when the GPU
  host rejects the replacement frame, including the hybrid readback fallback.

- Direct Motion Scene rendering keeps the previous frame available when its
  replacement draw or host frame is rejected.

- Motion Scene GPU Canvas preserves its pending frame if queuing a replacement
  in an available readback slot fails.

- A transient GPU readback poll error leaves completed pixels queued for retry.
  A hybrid display advances its direct revision once collection can proceed.

- Reattaching a bgfx adapter starts with fresh readback completion tracking,
  including when the new runtime's frame counter wraps to zero.

- Hybrid display checks the readback budget and blit-source usage before
  taking a direct presentation slot.

- A full hybrid display readback ring leaves the rejected source available
  for retry in the same host frame once a readback slot is collected.

- Filtered GPU displays reject mismatched output dimensions and unsupported
  direct RenderTarget presentation before submitting filter draws.

- GPU filter displays and direct Motion Scene renderers preserve their output
  rings while another surface presents a shared frame. Direct Motion Scene
  renderers also defer closing during an active host frame.

- GPU Canvas and hybrid display shutdown preserve the readback ring while
  another surface retains the Canvas target for presentation.

- Borrowed bgfx hosts delegate window resizing to the runtime owner and update
  the viewport only after the owner accepts the resize.

- Hybrid GPU displays can close after device loss with uncollected frames
  from the previous host generation.

- Hybrid GPU displays defer closing during an active host frame so both
  display paths remain usable until the caller can retry.

- Direct bgfx drawing into SDL3 layers uses SDL3's output-pixel clip, preserving
  the clip edge and texture sampling at fractional coordinates and scales.

- SDL3 rebuilds retained layers and rounded render targets after a target reset.
  A device reset also recreates cached textures for text, images, Canvas, and
  shadows before displaying them again.

- SDL3 borders and outlines use output-pixel coverage at fractional scales.
  Translucent borders blend once per pixel, including around subpixel holes.

- SDL3 Canvas path fills and strokes sample antialias coverage at the output
  resolution. Rounded clips keep the same pixels in full and partial repaints.

- SDL3 solid fills under rounded clips stay uniform at fractional display
  scales. Rounded backgrounds use output-pixel coverage for their edges
  and preserve retained repaint boundaries.

- SDL3 software rendering preserves text, gradient, and shadow samples
  under rounded clips at fractional display scales. The text width and
  retained repaint scissors stay active.

- Repeated SDL3 gradients keep their tile placement and opacity under
  rounded clips at fractional display scales. Retained partial repaints
  preserve surrounding pixels.

- SDL3 accelerated rendering keeps the original texture samples for text,
  non-repeating gradients, and shadows under rounded clips. Text also
  retains its maximum-width scissor during the rounded draw.

- SDL3 accelerated layers preserve their original affine sampling under
  rounded clips at fractional display scales. Copy composition keeps
  pixels outside the layer intact.

- Rounded clips preserve filtered sampling, tint, and transparency for
  scaled RasterSurface draws and GPU readback fallbacks. Published raster
  updates continue to support partial uploads.

- SDL software layer compositing reads and writes the same output pixels
  under display scaling. Translucent layers preserve the background and the
  boundaries of retained partial repaints.

- Rounded file images retain the parent layer's coordinates and preserve
  image alpha when building the cache. Their cached clips follow integer
  and fractional display scaling.

- Retained SDL layers render at the window's output pixel size. Direct GPU
  composition follows both axes of the output size through resize and
  fractional display scaling.

- Retained SDL layers now retry direct GPU composition on the next frame
  after a transient compositor failure. Only the affected repaint regions
  stay dirty, and retries stop once direct composition succeeds.

- Retained SDL layers now repaint when a GPU surface's readback fallback
  publishes new pixels, when a direct frame becomes stale after device loss,
  or when the renderer's direct compositor changes.

- GPU Canvas readback now checks copy and readback budgets together before
  copying a frame, avoiding an unused copy when readback work or view capacity
  is exhausted.

- GPU raster filter displays now check readback capacity and its frame budget
  before uploading or drawing, so saturated readback slots and insufficient
  copy/readback work leave the published revision ready for retry.

- GPU raster filter displays now check upload and filter work together before
  starting a frame, so a full frame budget leaves the raster revision ready
  for retry without an unnecessary texture upload.

- GPU filter chains, Gaussian blurs, and drop shadows now reject insufficient
  frame work or view capacity before starting a multi-pass draw. Blur also
  rejects presentation-retained write targets before its first pass.

- SDL3 wheel coalescing now keeps samples at different cursor positions as
  separate dispatches, so a move between nested scroll regions cannot send
  earlier wheel deltas to the later target.

- The SDL3 demo now preserves intermediate pen-axis and active mouse movement
  samples during drags and pointer capture. It coalesces only idle mouse hover
  motion, keeping stroke input and drag auto-scroll sample accurate.

### Added

- [CBSS Studio](docs/v08-studio.md) includes Color Lab, Pixel Studio and
  Motion Lab in one interactive SDL3 window. Run `nimble v08Studio` to try
  them, or use `nimble v08GpuStudio` for the optional bgfx color filter.

- Added the `ew-resize` cursor (`ckEwResize`) for horizontal adjustments in
  SDL3, including the comparison divider and sliders in CBSS Studio.

- GPU hosts accept an optional shared persistent byte limit across all resource
  namespaces and check it before sending an allocation to the backend.

- Added an opt-in SDL3 `runFormWindow` helper and a `nimble firstForm` example
  for keyboard and pointer input, IME composition, form validation and retained
  Canvas updates. The validation demo uses the same event loop.

- Added a retained GPU-input filter display that manages scratch and output
  buffers across repeated direct, readback, and hybrid UI frames.

- Added filtered GPU-owned UI display across direct, readback, and hybrid
  paths, with combined budget checks and display backpressure before drawing.

- Added filtered GPU Canvas readback: RGBA8 canvas targets can feed a GPU
  filter chain before UI publication, with alpha handling per queued frame.

- Added bounded 3×3 GPU image convolution with optional alpha filtering,
  available as a direct pass or an ordered filter-chain stage.

- Added a GPU-only 4×5 RGBA channel matrix that can transform alpha from color,
  with direct and filter-chain passes.

- Added bounded GPU dilation and erosion for premultiplied surfaces, including
  direct passes and ordered filter chains.

- Added same-host GPU displacement mapping with bounded pixel scales and
  nearest or linear sampling, available directly and in filter chains.

- Added GPU luminance masks with explicit mask alpha handling for direct passes
  and filter chains.

- Added source-pixel crops for GPU alpha masks and foreground composition,
  including filter chains and atlas-safe linear sampling.

- Added opt-in linear sampling for placed GPU alpha masks and foregrounds,
  including direct passes and filter chains. Nearest sampling remains the
  default.

- Added GPU plus-lighter composition for direct sampled surfaces and filter
  chains, with saturated premultiplied color and alpha for cross-fades.

- Added pixel-space placement and scaling for GPU alpha masks, including
  clipping, inversion, and filter-chain use with differently sized masks.

- Added pixel-space foreground placement and scaling to GPU surface composition
  and composite filter stages, including clipping beyond the destination.

- Added inverted GPU alpha masks and normalized mask strength for direct
  sampled-surface passes and ordered filter chains.

- Added per-composition foreground opacity for direct GPU surface blending and
  filter-chain composite stages, with the same setting across all blend modes.

- Added GPU hue, saturation, color, and luminosity blending for sampled
  surfaces, completing the sixteen W3C color blend functions in this pass.

- Completed the twelve separable GPU surface blend modes with color dodge,
  color burn, hard light, and soft light for direct and filter-chain composition.

- Added GPU overlay, darken, lighten, difference, and exclusion blend modes
  for sampled surfaces, including translucent source-over composition.

- Added GPU multiply and screen blend modes for direct sampled-surface
  composition and ordered filter chains, including translucent inputs.

- Added a same-host GPU source-over pass and filter-chain stage for combining
  two sampled surfaces with independent alpha modes and premultiplied output.

- Added explicit GPU raster filter refresh requests for changing external
  inputs such as masks, without re-uploading unchanged raster content.

- Added a GPU alpha-mask pass and filter-chain stage for sampled surfaces,
  preserving premultiplied color and transparent coverage.

- Added GPU raster filter-chain replacement, so unchanged raster content can
  receive updated effects without another upload or UI registration.

- Added sepia and hue rotation color filters for CPU layers and GPU matrix
  passes, with preserved alpha and no-op identity handling.

- Added bounded brightness, contrast, saturation, grayscale, and inversion
  color filters that share one immutable matrix across CPU layers and GPU
  filter chains.

- Added GPU opacity filtering for sampled surfaces and ordered filter chains,
  scaling alpha and premultiplied color together without an extra shader
  material.

- Added same-size `RasterSurface` source replacement for GPU raster textures
  and filtered displays, preserving registered UI visuals while forcing a
  complete upload of the new image.

- GPU Gaussian blur and drop shadows support radii from 0 to 16 pixels in
  direct passes and ordered filter chains. The default radius is two pixels.

- Added filtered raster alpha masks for Style through GPU readback and hybrid
  display paths, using the completed raster inside Style's mask layer.

- Added Style-owned GPU-filtered raster underlay and overlay materials. They
  select direct or readback display paths and invalidate only their consumers.

- Added a retained RasterSurface-to-GPU-filter display adapter with dirty-region
  uploads, bounded output buffering, and the existing direct/readback UI path.

- Added ordered GPU filter chains for sampled Texture and RenderTarget surfaces.
  Matrix, blur, and drop-shadow stages reuse three scratch targets and produce
  premultiplied output for GPU display surfaces.

- Added a same-host GPU drop shadow for sampled Texture and RenderTarget
  surfaces, with pixel offsets, tinted blurred alpha, and premultiplied
  composition behind the original image.

- Added a same-host GPU Gaussian blur for sampled Texture and RenderTarget
  surfaces. It uses two bounded passes, clamps edge samples, and produces
  premultiplied RGBA8 output for direct display or readback.

- Added a same-host GPU RGB matrix postprocess for sampled Texture and
  RenderTarget sources. It uses the Canvas layer color-matrix coefficients,
  preserves alpha, and produces premultiplied output for GPU display surfaces.

- Motion Scene now renders filled triangles through CPU Canvas and GPU instances,
  with affine transforms, hit testing, and stable handling of degenerate shapes.

- GPU display surfaces can opt into a hybrid direct and readback mode. SDL3
  texture-backed layers use the completed raster copy when direct composition
  into their offscreen target is unavailable.

- Motion Scene now supports stroked line segments with butt, square, and round
  caps in CPU rendering, hit testing, and instanced GPU rendering.

- C ABI `0x0001002A` adds direct sibling insertion and one-position child
  moves for pointer drops and keyboard reordering. Both preserve node handles,
  report no-op moves, and reject cross-parent or stale nodes without mutation.

- C ABI `0x00010029` adds atomic direct-child reordering. Foreign-language
  drivers can commit list moves without replacing nodes, and invalid child
  lists leave the retained tree unchanged.

## [0.7.2] - 2026-10-12

### Fixed

- Aligned direct GPU Surface texture sampling and rounded masks with the
  pixel-rounded compositor viewport at fractional logical positions and
  non-unit pixel scales. The standard compositor now requires clamped sampler
  edges so fractional coverage cannot repeat or mirror unrelated texels.

- Fixed a clipboard callback ownership cycle in the headless test driver that
  retained its UI and test state under ARC, including in Cue Canvas and motion
  validation. Clipboard callbacks now share independent storage, remain valid
  after the driver is released, and preserve mutable `driver.clipboard` access.
  Repeated lifecycle checks now run under ARC and ORC sanitizers and strict
  Valgrind leak checking.

### Added

- Ordinary GPU graphics and compute submissions can sample a same-namespace
  RenderTarget from an earlier pass through a typed texture binding. The host
  resolves its color attachment before submission, rejects unsampled targets
  and same-pass feedback, and checks an entire draw batch before backend work.

- Added bounded GPU instancing with static and dynamic record buffers, indexed
  meshes, validated subranges, and up to 65,536 instances per draw. Typed shader
  inputs expose up to five packed vec4 values per instance; bgfx maps both buffer types directly.
  GpuHost backend API version is now 19. The OpenGL fixture compares affine
  rounded rectangles, opacity, and overlapping instances with CPU reference
  pixels, while shader compilation covers OpenGL and Vulkan.

- Added opt-in CPU Motion Scene snapshots and typed numeric timelines. Stable-ID rounded
  rectangles share one Canvas with affine transforms, opacity, z-order,
  viewport clipping, and matching hit testing. Immutable batch replacement and
  cancellable latest-request tokens support deterministic export and previews;
  Timelines reuse AnimationClock and FrameScheduler for easing, delay, repeats,
  pause/resume, and reduced motion. UI publication invalidates only paint and
  returns to idle when motion finishes.

- Added immutable RGB matrix filters to Nim Canvas layers and paint commands.
  PPM and SDL3 apply the same straight-sRGB transform before layer opacity,
  preserve alpha and coverage, and invalidate retained pixels when coefficients
  change. SDL3 filtering uses bounded CPU readback and upload.

- Added typed Custom Paint RGB filter providers for ordinary Style declarations.
  Filter owners isolate their visual subtree, retain local overlay ordering,
  compose masks before filtering, and apply owner opacity once. Descendant
  subtree repaint requests rebuild the complete enclosing filter group.

- Added copied RGB matrix layers and matrix inspection to C ABI `0x00010027`.
  Canvas and Custom Paint command sinks validate all coefficients before
  retaining commands. Existing layer signatures and paint records stay stable;
  paint, Canvas, and Custom Paint capability versions advance to 4.

- Added foreign Style RGB filter providers in C ABI `0x00010028`. Filter-only
  callbacks read typed parameters and return copied matrices through the scoped
  sink. Failed callbacks fall back to ordinary content; replacement, unregister,
  reset, and destruction share the existing exactly-once release contract.
  The Custom Paint provider capability advances to 5.

- Added bounded nested rounded clips to final-window direct GPU Surface
  composition. The SDL3 bridge now forwards up to eight logical clip masks,
  the standard GPU host compositor applies them through a separate
  one-physical-pixel-antialiased shader pipeline, and overflow or malformed
  contexts fail closed without affecting the unmasked path.

- Added typed same-host offscreen targets to direct GPU Surface composition.
  GPU-native renderers can provide a retained CBSS `RenderTarget` without
  exposing backend handles; the standard compositor validates namespace,
  generation, dimensions, feedback hazards, and target format before drawing.
  SDL texture-backed layers remain fail-closed because they are not bgfx
  render targets and cannot be redirected to the final window safely.

### Fixed

- Avoided the reserved HLSL identifier `point` in the rounded-mask compositor
  shader so official shaderc can compile its Vulkan variant.

- Fixed SDL3 software composition darkening translucent nested layers by
  applying alpha more than once. A bounded CPU fallback now composites
  premultiplied layer pixels with the requested blend mode and clip.

## [0.7.1] - 2026-09-20

### Fixed

- Fixed asynchronous texture and storage-buffer readback destinations being
  released when namespace accounting copied and replaced its table entry.
  Pending destinations now have stable reference-owned storage across budget
  updates, later frames, multiple requests, polling, and owned-host shutdown.
  ARC and ORC sanitizer coverage now performs delayed backend writes for both
  readback kinds instead of relying only on immediate mock writes.

- Restored bgfx's default capability mask for owned hosts. Default options now
  preserve all capabilities selected by bgfx, while applications can still set
  an explicit mask to restrict them.

## [0.7.0] - 2026-09-19

### Added

- Added typed pure helper functions to Compute shader authoring. Generated
  backend names, typed parameters and returns, lexical ownership, sealed calls,
  and bounded function counts let drawing and simulation packages reuse
  physical formulas without duplicating graph nodes or exposing shader source.
  Resource access, recursion, forward calls, and unbounded control flow remain
  rejected. The append-only C API advances the ABI to `0x00010026` and
  `shader.authoring` capability version 9.

- Added a drawing-engine compatibility qualification for typed Compute shader
  authoring. One public-API-only fixture now combines exact packed physical
  record layouts, an eight-entry local candidate array, bounded neighbourhood
  passes, flow limiting, pigment and binder transfer, and packed metadata. ARC,
  ORC, and official bgfx `shaderc` CI compile the same fixture so these
  primitives remain usable together rather than only as isolated operations.

- Added initialized fixed-size local arrays to typed Compute shader authoring.
  Arrays support typed numeric-scalar dynamic load/store operations, expression
  snapshots, lexical scope checks, literal index validation, and bounded array,
  length, and total-element budgets without exposing arbitrary shader text. The
  matching append-only C API advances the ABI to `0x00010025` and
  `shader.authoring` capability version 8.

- Added typed mutable Compute locals and literal-bounded signed and unsigned
  `for` ranges with lexical scope validation, `break`, and `continue`. Loops
  are rejected before source generation when their step is zero or their
  iteration count exceeds 1,024. The matching append-only C API advances the
  ABI to `0x00010024` and `shader.authoring` capability version 7.

- Added fixed-stride packed GPU records for mixed float and unsigned physical
  fields. Typed shaders address portable `uint32` storage words, preserve
  floating bits exactly, validate explicit offsets, overlap, stride, access,
  ownership, and host-size limits, and derive matching GPU buffer descriptors.
  The additive `cbss_shader_builder_bitcast` C API advances the ABI to
  `0x00010023` and `shader.authoring` capability version 6.

- Added typed unsigned-integer bitwise shader operations for packed compute
  metadata: not, and, or, xor, left shift, and right shift. The matching C ABI
  advances to `0x00010022` and `shader.authoring` capability version 5.

- Added typed Compute storage-image authoring for portable `R8`, `RGBA8`,
  `R16F`, `R32F`, `RG16F`, `RGBA16F`, and `RGBA32F` images. Builders now
  validate image access, `ivec2` coordinates, buffer/image binding collisions,
  and numeric scalar/vector conversions before emitting bgfx `IMAGE2D_*`,
  `imageLoad`, and `imageStore` operations. The matching C ABI advances to
  `0x00010021` and `shader.authoring` capability version 4.

- Extended typed Compute shader authoring with scalar comparisons, boolean
  composition, typed conditional selection, integer modulo, nested
  `if`/`else`, guarded early return, and lexical scope validation. The same
  additive operations are available through the C ABI, which advances to
  `0x00010020`; `shader.authoring` capability version 3 lets foreign drivers
  negotiate the control-flow surface explicitly.

- Added Version 0.7 design and GPU showcase applications. The native design
  showcase switches among five original visual systems, including a retained
  infinite-heart ribbon, while preserving explicit frame scheduling. The
  optional bgfx showcase runs five full-screen fragment workloads for fluid,
  particles, mechanical surfaces, image processing, and a pointer-reactive UI
  material. Its original shaders are compiled by the official build-only
  `shaderc`, use one CBSS-owned GPU host and presentation path, and do not enter
  standard package builds.

- Added retained dashed path strokes across the Nim Canvas, Custom Paint, the
  deterministic PPM backend, SDL3, test snapshots, and the C ABI. Dash lists
  accept offsets and CSS-compatible odd-length repetition, reject invalid
  foreign input, and are expanded into the canonical stroke outline once at
  command authoring time. Bounded pattern and fragment counts prevent
  adversarial or accidentally tiny dashes from creating unbounded work; an
  over-complex typed pattern falls back to a solid stroke. C ABI
  `0x0001001F` advances `paint.commands`, `canvas.retained`, and
  `custom-paint.provider` to version 3.

- Added retained circular and elliptical `Path2D` arcs plus one canonical CPU
  stroke-outline path for butt, round, and square caps and miter, round, and
  bevel joins. Stroke geometry is generated once when a paint or Canvas
  command is retained, then shared by SDL3 and the deterministic PPM backend;
  ordinary redraws no longer flatten and rebuild the same outline per frame.
  Filled outline composition also keeps stroke width correct under non-uniform
  affine transforms.

- Added retained filled `Path2D` drawing with nonzero and evenodd fill rules
  across `Canvas2D`, Custom Paint providers, SDL3, the deterministic PPM
  backend, test snapshots, and the C ABI. The scanline rasterizer preserves
  subpixel coverage and nested clips without testing every edge for every
  pixel. C ABI `0x0001001E` appends `CBSS_PAINT_FILL_PATH`; capability versions
  for `paint.commands`, `canvas.retained`, and `custom-paint.provider` advance
  to version 2 so foreign Drivers can negotiate the addition explicitly.

- Added the opaque, versioned Custom Paint provider boundary for foreign
  Craft Drivers. C ABI `0x0001001D` advertises `custom-paint.provider`
  capability 22 version 1, copies typed material declarations, and supplies a
  callback-scoped local-coordinate command sink for transforms, clips, layers,
  rectangles, gradients, paths, text, images, and RasterSurface composition.
  The boundary caps command and parameter work, rejects expired sinks and stale
  registrations, preserves ordinary node semantics, and releases provider user
  data exactly once on replacement, unregister, reset, or destruction. Static
  C ABI context construction now also creates capturing closures only after
  Nim runtime initialization, so a minimal static consumer can safely call
  `cbss_context_create` as its first engine operation.

- Added bounded typed GPU shader authoring for Nim and the C ABI. The builder
  represents portable scalar/vector expression graphs, including signed and
  unsigned compute values, storage-buffer load/store operations, invocation
  builtins, and bounded work-group sizes. It validates stages,
  interfaces, identifiers, types, ownership, finite values, and resource
  limits, then emits deterministic bgfx shader source and varying definitions.
  Build tools compile that output; ordinary runtime artifacts do not contain a
  shader compiler. Compiled `GpuShaderArtifact` values feed the existing
  retained Shader/Pipeline path used by both direct GPU submission and
  component-owned `gpuVisualLayer` composition. This advanced the C ABI to
  `0x0001001C` and advertises `shader.authoring` capability 21 version 2.

- Added the first Version 0.7 GPU-host foundation. The backend-neutral
  `GpuHost` distinguishes owned and borrowed runtimes, enforces versioned
  backend attachment, ordered frame tokens, resize and device-loss state, and
  generation-checked persistent resource namespaces with bounded persistent,
  transient, readback, work, and resource-count budgets. The optional
  `-d:cbssGpuBgfx` adapter uses the independently distributed `bgfxim` binding
  for bgfx initialization, attachment, frame presentation, resize, and
  deterministic owned/borrowed teardown. Standard builds do not import or
  require bgfx. Contract CI runs against the pinned `bgfxim` declarations on
  Linux, Windows, and macOS, including shader/program creation, graphics
  submission, compute dispatch, and destruction. Linux and macOS additionally
  initialize the real bgfx NOOP renderer and execute buffer, texture, partial
  update, blit, readback, framebuffer, uniform, encoder, view, frame, and
  destruction paths under both ARC and ORC. A visible Linux SDL3/OpenGL demo
  exercises native-window attachment, dynamic vertex uploads, indexed graphics
  submission, presentation, and resize. The adapter now preserves bgfx's valid
  constructor defaults unless an option explicitly overrides them, preventing
  invalid color/depth/back-buffer settings from reaching real renderers. The
  backend-mapped resource APIs create validated R8/RGBA8/BGRA8 textures,
  static or dynamic vertex/index buffers, owned single-color offscreen render
  targets, retained precompiled vertex/fragment/compute shaders, and typed
  graphics/compute pipelines. Pipeline creation validates shader stage,
  namespace, generation, color-write state, compute capability, and backend
  support before allocation. Live pipelines retain their shader dependencies,
  preventing early shader destruction while namespace teardown still destroys
  programs before their stages. Buffers use backend-neutral vertex layouts,
  16/32-bit indices, and aligned bounded updates. Dynamic vertex, index, and
  storage-buffer updates accept borrowed byte spans, so callers can upload a
  validated slice without allocating another `seq[byte]`; adapters must consume
  or copy the span before returning. These resources enforce namespace
  byte/count budgets before allocation, copy optional
  initial pixels, and deterministically destroy mapped resources on release,
  namespace teardown, or host teardown. Device loss invalidates mapped handles
  without attempting to destroy stale backend objects. Shader bytecode is
  copied into the selected adapter, budgeted by its retained binary size, and
  never interpreted as a runtime source string. ARC/ORC tests cover
  normal, dependency, limit, failure, active-frame, teardown-order, and device-loss paths
  against both deterministic C fixtures and the real bgfx NOOP runtime.
  Typed graphics passes and compute dispatches submit retained resources
  without exposing bgfx handles. The host validates render-target, viewport,
  scissor, clear color, pipeline kind, vertex layout, buffer ranges, compute
  groups, namespace generation, work budget, and a configurable per-frame
  view-ID range before adapter work. Batched draws share one ordered view and
  configure their target, viewport, scissor, and clear state once per pass;
  frame completion remains the sole Present boundary.
  Typed Uniform and Sampler resources now bind finite Vec4/Mat3/Mat4 arrays,
  sampled textures, and compute storage images without exposing backend
  handles. Portable identifier, exact value-shape, usage, namespace,
  generation, stage-collision, mip, and per-command count checks complete
  before pass setup or dispatch. The bgfx adapter maps wrap/filter state,
  uniform updates, texture sampling, and image read/write access, with ARC/ORC
  mock, C-fixture, and real-NOOP resource coverage.
  Floating-point R16F/R32F, RG16F/RG32F, and RGBA16F/RGBA32F textures now use
  exact retained-byte accounting and backend capability checks. Typed compute
  storage buffers support signed, unsigned, and float 32-bit scalar, vec2, and
  vec4 elements with explicit read/write access, aligned CPU updates, bounded
  stage validation, and static/dynamic bgfx bindings. GPU-writable storage
  buffers reject CPU updates rather than permitting backend-dependent races.
  Typed texture transfer now copies complete or bounded regions from textures
  and render targets into dedicated readback textures. Asynchronous readback
  retains host-owned destination memory until one-time collection, enforces
  readback/work/pending-request limits, prevents premature resource or
  namespace release, and invalidates safely on device loss. The bgfx adapter
  maps this contract to `bgfx_blit` and `bgfx_read_texture`; deterministic C
  fixtures cover completion and byte transfer under ARC/ORC, while adapters
  that do not advertise both capabilities fail closed.
  `GpuCanvasSurface` now turns that transfer boundary into an ordinary retained
  `RasterSurface`. It owns a bounded multi-frame readback ring, applies
  non-blocking backpressure, collects frames in submission order, coalesces
  simultaneously completed frames to the newest image, and normalizes
  R8/RGBA8/BGRA8 plus straight, premultiplied, or opaque alpha. Existing Box
  layout, Canvas clipping, transforms, stacking, invalidation, focus,
  accessibility, and events remain the only UI contract; the GPU path does not
  create a second widget tree. ARC/ORC tests cover lifecycle, budgets, rollback,
  conversion, backpressure, publication, and device loss.
  `ui.gpuCanvas(...)` adds a non-owning UI attachment that publishes completed
  GPU frames with paint-only subtree invalidation.

- Added retained RGBA8 RasterSurface support for drawing engines, progressive
  decoders, and generated imagery. Bounds-checked stride-aware updates are
  copied into bounded pending storage and published atomically as merged dirty
  regions. Raster surfaces compose through normal Canvas/Box clipping,
  opacity, transforms, and stacking; the SDL3 backend performs partial texture
  uploads for consecutive revisions with a safe full-upload fallback, while
  the deterministic backend provides reference output. The append-only C ABI
  `0x0001001A` exposes ownership, update, publication, dirty-region, and Canvas
  drawing contracts.

- Added the standard `crosshair` cursor value for drawing and precision-input
  surfaces, including authoring, computed-style, and SDL3 cursor mapping.

### Fixed

- The repository test runner now suppresses compiler progress hints while
  preserving diagnostics and test output, keeping cross-platform CI logs
  focused on the failing file and assertion.

- CI now runs a shared local/remote preflight before expensive platform and
  sanitizer jobs. The preflight validates generated contracts, ARC/ORC public
  imports, and every automatically discovered ordinary example; the pinned
  official bgfx shader compiler is cached by its source revisions.

- Windows portable CI now partitions the discovered test list across two
  deterministic release-blocking shards instead of approaching the job limit
  with one serial compiler process. Native Rust bridge outputs are cached by
  platform and lockfile, initial cache misses retain explicit timeout
  headroom, and GitHub-owned checkout/cache actions are pinned to current
  immutable revisions.

- GPU draw validation now builds managed binding and descriptor results in
  exception-safe local storage before transferring ownership to the submitted
  command. Invalid binding and index paths no longer leak temporary sequences
  under ARC; the GPU-host Valgrind gate reports zero definite or indirect leaks
  under both ARC and ORC.

## [0.6.0] - 2026-08-28

### Added

- Added an opt-in Linux AT-SPI transport behind `-d:cbssLinuxAtspi`. It
  publishes the retained semantic tree over the accessibility D-Bus with
  stable object paths, official roles and states, component geometry, focus,
  and UI-owned actions. Real-session `gdbus` integration now covers ARC and
  ORC, invalid snapshot rejection, deterministic teardown, and Valgrind.

- `word-spacing` now executes consistently in the deterministic and Cosmic
  Text engines. It affects shaping, measurement, wrapping, rasterization,
  caret and hit geometry, and retained TextInput/TextArea styles; ordinary and
  non-breaking spaces receive the authored extra advance without changing
  source text.

- `place-content` now executes as a Flex layout shorthand. One keyword applies
  to both content axes, while two keywords independently set cross-axis
  `align-content` and main-axis `justify-content`; invalid compound values are
  rejected without partially changing either axis.

- `image-rendering` now selects SDL3 texture sampling at draw time: `auto` and
  `smooth` use linear filtering, `crisp-edges` uses nearest-neighbor filtering,
  and `pixelated` uses SDL's pixel-art scaling. Rounded-image cache entries are
  partitioned by sampling mode so differently styled uses cannot alias.

- `accent-color` now inherits through the computed-style tree and colors the
  generated active parts of Checkbox, Radio, Switch, and Slider controls.
  Explicit `auto` preserves each component's fallback Style, and typed
  generated-part metadata prevents the color from leaking into ordinary
  application boxes or text.

- `caret-color` now reaches generated TextInput and TextArea insertion carets.
  Generated parts are identified by a typed node marker rather than public IDs
  or Style group names, `auto` preserves the component fallback color, and the
  computed value now follows inherited-property semantics.

- Background geometry now reaches the shared paint runtime for the
  linear-gradient image path. `background-position`, axis-specific position,
  `background-size`, `background-repeat`, `background-clip`, and
  `background-origin` resolve against border, padding, and content boxes in
  both SDL3 and the deterministic PPM backend. Repetition remains one bounded
  paint command and uses tiled SDL rendering, with a visible-pixel-bounded
  allocation-failure fallback for subpixel tiles. The supported value subset
  and remaining multi-layer, two-value, and `space`/`round` work are recorded
  in the property matrix.

- `text-align` now controls executable per-line text geometry instead of only
  resolving into computed style. `start`/`left`, `center`, and `end`/`right`
  share placement across Cosmic Text rasterization, the deterministic text
  engine, caret layout, hit testing, SDL3 debug text, shaping caches, explicit
  lines, soft-wrapped lines, and first-line `text-indent`. Alignment requires a
  finite line width; unconstrained intrinsic measurement remains unshifted.
  Logical `start`/`end` currently follow the documented horizontal-LTR contract,
  while `text-align-last` remains computed-only pending per-visual-line control.

- `text-indent` now executes as first-line text geometry instead of stopping at
  computed style. Positive and negative lengths participate in shaping,
  wrapping, measurement, caret placement, hit testing, UTF-8-safe ellipsis,
  Cosmic Text bitmap caching and raster offsets, SDL3 debug rendering, and
  transform-layer bounds. Authored newlines and wrapped continuation lines
  return to the normal inline start; percentage indentation remains future
  work.

- The CSS runtime support audit now recognizes five previously conservative
  entries as executable behavior: `aspect-ratio`, `order`, `letter-spacing`,
  `font-size-adjust`, and textarea `resize`. Each promotion is backed by an
  existing layout, text-engine, or widget consumer and focused behavior tests.
  The follow-up `word-spacing` implementation closes the Cosmic Text gap that
  the initial audit identified.

- `text-overflow: ellipsis` now executes for no-wrap text through the shared
  layout and paint contract. The active text engine measures each explicit
  line, truncates only at UTF-8 rune boundaries, and stores the resulting
  paint string without mutating Node text. SDL3, headless, C ABI, and future
  GPU renderers therefore consume the same overflow result; Cosmic Text and
  deterministic reference-engine behavior are covered separately.

- Text measurement, caret geometry, hit testing, and layout now share one
  UTF-8-safe wrapping result. Normal wrapping preserves words, while
  `overflow-wrap: anywhere`, legacy `word-wrap`, and `word-break: break-all`
  can wrap long runs at rune boundaries. `white-space: nowrap`/`pre` and
  `text-wrap: nowrap` disable soft wrapping without suppressing authored line
  breaks. Cosmic Text and the deterministic reference engine use the same
  wrapping contract, and measurement does not allocate unused caret samples.

- `text-transform` now executes through the shared text pipeline. `uppercase`,
  `lowercase`, and `capitalize` use Unicode simple case mapping for layout and
  paint, while source/display byte-boundary mapping keeps caret placement, hit
  testing, selection, and editable control values coherent when UTF-8 widths
  differ. Source Node text and submitted values remain unchanged.

- Flex items whose final main or cross size changes now re-arrange their
  retained descendants against that final size. Grow, shrink, `flex-basis`,
  and stretch therefore update percentage sizing, nested alignment, text
  measurement, absolute descendants, and overflow metrics instead of changing
  only the item's outer box. Re-arrangement is limited to changed item
  subtrees and reuses its temporary storage.

- Added executable first-baseline alignment for horizontal Flex rows.
  `align-items: baseline` and `align-self: baseline` now align mixed font
  sizes, images, and nested row components using line ascent/descent metrics.
  Baselines are aggregated independently per wrapped line and compose with
  `row-reverse`; column-axis baseline currently falls back to cross-start
  until vertical writing-mode baseline sets are implemented. Cosmic Text
  exposes font baseline metrics through a new additive C ABI function without
  changing the existing font-unit metrics result.

- Completed the physical main-axis direction surface for Flex layout.
  `row-reverse` and `column-reverse` now work through `flex-direction`,
  `flex-flow`, and typed authoring, including wrapping, gaps, margins,
  justification, intrinsic sizing, and composition with `wrap-reverse`.
  Reversal changes visual coordinates only; order-modified paint/hit order,
  source-based focus traversal, and accessibility semantics are not reversed.

- Connected multi-line Flex layout to the runtime. `flex-wrap` and `flex-flow`
  now form independent row or column lines, `wrap-reverse` mirrors the cross
  axis, `align-content` distributes lines, and row/column gaps participate in
  both layout and overflow geometry. Grow and shrink redistribution freeze at
  item min/max constraints on each line; `space-around`, `space-evenly`, and
  `stretch` content distribution are available through typed authoring.

- Connected `box-sizing` to the layout runtime. `content-box` remains the CSS
  default, while `border-box` now keeps quantitative width, height, min/max,
  and flex-basis values as outer dimensions. Padding, visible borders, percentage
  child sizing, intrinsic sizing, aspect ratios, scrolling gutters, clipping,
  and absolute positioning share the resulting content-box geometry.

- Added logical accessibility range semantics for virtualized collections.
  Materialized item roots expose one-based `positionInSet` and total `setSize`
  values through the neutral accessibility tree, AT-SPI snapshots and diffs,
  and append-only C ABI accessors without retaining one node per logical item.

- Added stable-key focus retention for virtualized items. `VirtualFocusMemory`
  restores a focusable descendant after its logical item is rematerialized,
  prefers explicit node `code` over structural paths, preserves focus-visible
  state, rejects ambiguous code matches, and cancels restoration after any
  intervening user or application focus operation.

- Added stable-key virtual node materialization on top of the bounded range
  planner. `VirtualNodePool` retains Node IDs and mounted component lifecycle
  for keys that remain visible, mounts and disposes only entering/leaving keys,
  restores child order during reverse scrolling or data reordering, rejects
  shared hosts and duplicate keys, and rolls back partial mount failures.
  A release benchmark keeps 30 materialized nodes and a 36-slot node arena for
  both 100,000 and 10,000,000 logical items.

- Added the first production data-virtualization primitive: a typed virtual
  range planner with sparse measured-extent correction, asymmetric overscan,
  bounded materialization, clamped scroll offsets, and anchor correction. It
  plans 100,000 and 10,000,000 logical rows without retaining or scanning one
  entry per row. Stable-key node reuse, focus retention, and accessibility
  range integration are layered over that bounded plan.

- Named the independently released
  [`bgfxim`](https://github.com/puffball1567/bgfxim) package as the low-level
  Nim C99 binding for the planned optional bgfx GPU adapter. The binding is
  available separately; CBSS ownership integration and real-GPU qualification
  remain Version 0.7 work.

- Added a test-only cross-Driver reference application. C++14 and Rust now run
  the same Craft Style, layout, event ordering, invalidation, FormData submit,
  Store transaction, Navigation, Command/Cue cancellation, late-completion
  containment, diagnostic, and teardown scenario and must produce the same
  versioned trace and checked-in expected result. The same applications now
  also produce byte-identical deterministic PPM reference images covering
  layout, border, shadow, rounded background, and `oklab` linear-gradient
  paint. The reference raster entry point is compiled only for this test and
  is absent from normal C ABI artifacts.

- Added RAII/owned Blob and immutable FormData APIs to the C++14 and Rust Craft
  Drivers. Ordered repeated text and Blob values, bounded reads, payload-aware
  handlers/subscriptions, callback-lifetime-safe snapshots, and
  validation-first submit now share the canonical C ABI semantics. Driver
  Validation Forms can register serializable controls, collect their current
  values in field order, skip disabled fields, and emit the collected snapshot
  without rebuilding or walking the UI tree. FormData remains transport-neutral
  and does not pull multipart or network behavior into CBSS.

- Added typed validation cores to the C++14 and Rust Craft Drivers with the
  same 40 synchronous operations, first-failure ordering, optional/required
  precedence, current peer references, custom rules, and retained reporting
  policies as the canonical Nim API.
- Added retained `ValidationControl<T>` attachment and heterogeneous
  `ValidationForm` coordination to both reference Drivers. Additive input/blur
  observation now synchronizes invalid state and messages, skips disabled
  controls, preserves application handlers, and focuses the first invalid
  registered control without replaying the form tree. Weak peer-dependency
  edges revalidate only declared cross-field dependants.
- Extended C ABI `0x00010019` with bounded compiled validation-pattern and
  canonical string-format checks. Foreign Drivers share Nim's linear-time
  regex and email/URL/UUID/IP/date/time semantics instead of depending on
  host-specific regex or parser behavior.
- Added typed asynchronous Commands to the C++14 and Rust Craft Drivers with
  latest-only, ordered, and concurrent policies, bounded worker-to-UI
  completion queues, stable tickets, cancellation, settlement observers,
  wake coalescing, backpressure, and deterministic late-result rejection.
- Added typed Cue graphs to the C++14 and Rust Craft Drivers with iterative
  serial progression, delayed parallel branches, all/any/race joins,
  restart/ignore/queue/parallel start policies, independent monotonic clocks,
  cancellation and late-result containment, and component-owned teardown.
- Added typed screen-transition hooks to the C++14 and Rust Craft Drivers.
  Retained outgoing and incoming roots, deterministic phase/progress context,
  monotonic next-frame deadlines, immediate legacy sync, navigation reentry,
  cancellation, and teardown now match the canonical Nim screen host without
  requiring a continuous frame loop.

- Added the bounded Craft Pack Version 1 manifest and JSON Schema for declaring
  distributable Craft Components, public Style Slots, Craft Styles, assets,
  feature profiles, platforms, and ABI/capability compatibility requirements.
- Added atomic Craft Pack and Craft Style replacement through Nim, C, C++, and
  Rust APIs, with stable typed diagnostics, copied input boundaries, explicit
  source limits, and active-resource queries.
- Added Craft Driver capabilities for Craft Style and Craft Pack loading. Both
  ARC and ORC now exercise the new APIs through shared and static C ABI builds.
- Added C ABI subtree lifecycle capability and atomic subtree removal. Removal
  invalidates generation-checked Node IDs after synchronously releasing owned
  focus, pointer, event, Style, motion, scroll, Craft Slot, and Render Surface
  state.
- Added high-level C++ and Rust subtree removal with generation-safe stale
  handles, deterministic Driver callback release, and subscription tokens that
  reflect lifecycle-driven detachment.
- Added atomic high-level `CraftComponent` construction to the C++14 and Rust
  reference Drivers, including automatic root Style Slots, scoped public child
  Slots, failed-construction rollback, and explicit subtree unmount.
- Added retained Text, Image, group, attribute, and node-state mutation APIs to
  both reference Drivers. Cross-language fixtures verify that updates preserve
  Node identity and event handlers instead of rebuilding the component tree.
- Added typed retained `Store<State, Action>` and selected subscriptions to the
  C++14 and Rust reference Drivers. Both surfaces provide queued reentrant
  dispatch, nested transactions, silent updates with explicit selector refresh,
  custom selector equality, deterministic subscription disposal, and recovery
  after listener or transaction failures without replaying the UI tree or
  copying the complete Store state on each commit.
- Added component-owned selected watches and weak `UiHandle` retained-mutation
  handles to both reference Drivers. Watches can apply the current selected
  value immediately, update existing Text/Image/group/attribute/state targets
  without rebuilding a component, and detach on explicit close, component drop,
  or successful unmount.
- Added typed navigation to the C++14 and Rust reference Drivers with
  application-defined destinations, stable entry identities, stack revisions,
  push/replace/back/forward history, forward-branch truncation, dirty-domain
  metadata, pluggable drivers, deterministic listener snapshots, failure
  recovery, and lifecycle-bound RAII/`Drop` subscriptions.
- Added retained `NavigationScreenHost` and semantic typed `Link` authoring to
  both reference Drivers. History entries preserve focus independently,
  inactive screens remain mounted but inert and `display: none`, and Link
  activation consistently supports click, Enter, disabled state, public click
  handlers, prevent-default, and accessible link semantics.
- Extended C ABI `0x00010018` with inherited inert-state mutation/query and a
  subtree-scoped first-focusable query so foreign Drivers do not approximate
  hidden-screen interaction or duplicate focus-order rules.
- Exposed a replaceable C ABI default-action slot so foreign widgets preserve
  public bubbling and prevent-default ordering instead of folding intrinsic
  behavior into application handlers.

### Changed

- Paint, hit testing, and node presentation now borrow the retained layout-box
  index instead of copying one entry per retained node on every update. A fixed
  seven-node dirty subtree remains constant-time through 10,000 unrelated nodes.

### Security

- Reject duplicate JSON keys, unsafe or non-normalized asset paths, duplicate
  identities and paths, malformed digest metadata, unknown fields, excessive
  nesting, oversized collections, and incompatible runtime requirements before
  mutating an active Craft Pack.
- Keep asset I/O outside manifest registration. Pack loading does not access the
  filesystem or network, follow symlinks, load native code, or claim digest
  verification without a host-authorized resolver.

## [0.5.0] - 2026-08-18

### Added

- Added the first opt-in Version 0.5 frontend-runtime unit: retained typed
  `State[T]`, deterministic nested `batch` publication, component-owned
  `watch`, and target-scoped dirty-domain invalidation without component replay.
- Added transactional `StateRuntime` commits, queued reentrant dispatch,
  `createStore`, typed `StoreSelector` projections, and component-owned
  selected subscriptions that notify only when their selected value changes.
- Added component-owned source Effects with immediate retained-value runs,
  ordered reentrant updates, cleanup-before-rerun, failed-mount rollback, and
  idempotent manual or unmount disposal.
- Added typed asynchronous Commands with latest-only, ordered, and concurrent
  policies; stable run tickets; cancellation; bounded worker-to-UI completion
  delivery; exact bounded pumping; late-result rejection; and component-owned
  lifecycle cleanup.
- Added an indexed concurrent-Command performance gate; 10,000 reverse-order
  completions remain constant-cost per result instead of linearly searching
  the active run set.
- Added the typed Cue graph core with automatic serial progression, parallel
  `all` / `any` / `race` joins, relative deadlines, restart / ignore / queue /
  parallel start policies, explicit failure and cancellation, component-owned
  sessions, and independent pausable/rate-adjustable monotonic clocks.
- Added virtual-clock and lifecycle coverage plus a parallel-Cue performance
  gate; 10,000 branch completions remain constant-cost instead of rescanning
  the complete stage for every result.
- Added component-owned typed Cue source adapters for `Signal[T]`, retained
  `State[T]`, Store commits, and selected Store values. Payload-aware graph
  factories preserve source types, repeated-start policy, automatic
  unsubscribe, active-session cancellation, and late-emission rejection.
- Added ticket-scoped Command settlement subscriptions and `cueCommand`.
  Cue graphs can now await typed asynchronous Commands without replacing
  application `onSuccess` / `onFailure` callbacks or copying result payloads;
  failure, cancellation, graph cancellation, and late completion remain
  deterministic.
- Added `cueTransition` and `cueAnimation` motion actions. They subscribe before
  starting motion, wait for the matching lifecycle end, preserve public event
  handlers, and detach deterministically on completion, cancellation, startup
  failure, or node disposal.
- Added `cueCanvas`, an additive frame adapter that lets retained Canvas work
  participate in serial and parallel Cue graphs without replacing the public
  `onFrame` callback. Frame subscriptions are scoped by RenderSurface, support
  shared display lists, and detach on completion, cancellation, failure, or
  surface disposal.
- Added an opt-in bounded frontend trace that records Cue sessions, stages and
  actions together with Signal / State / Store / Selector triggers, Command
  run identifiers, motion lifecycle, and requested dirty domains. Ordinary
  release builds compile the trace types and storage out; diagnostic release
  builds can restore them with `-d:cbssFrontendTrace`.
- Added a standalone Cue orchestration demo and matching headless contract
  test for typed Signal entry, serial stages, stage-relative delayed parallel
  branches, an all-join barrier, retained visual updates, and bounded tracing.
- Added typography and geometry motion-graphics demos built entirely from the
  public Style, keyframe, and Cue APIs. They demonstrate real-time serial and
  parallel visual orchestration without pre-rendered media or demo-specific
  runtime behavior.
- Added pop-infographic, kawaii-companion, and luxury-hotel application demos
  that exercise the same public Box, Text, Image, Canvas, Style, layout, and
  retained-rendering APIs across distinct visual systems. The hotel demo also
  includes deterministic desktop, compact, and mobile responsive-layout gates.
- Added typed synchronous form validation with 40 composable rules, reactive
  validation for six form-control families, cross-field dependency tracking,
  form submission gating, invalid events and accessibility state, plus the
  corresponding C ABI invalid-state flag. Prepared patterns use a linear-time
  pure Nim regex engine without adding a native PCRE runtime dependency.

### Fixed

- Invalidating a dynamically replaced node style now schedules style
  reconciliation, allowing completed Cue motion to start its following stage
  without an unrelated redraw.
- The cosmic-text bridge now source-over composites overlapping glyph pixels
  instead of allowing later antialiased pixels to erase earlier glyph edges.

## [0.4.2] - 2026-08-13

### Added

- Added C ABI `0x00010012` with copied named-keyframe builders,
  context-scoped registration and removal, time-aware style reconciliation,
  paint-only transition/keyframe advancement, active-track and dirty-domain
  state, next deadlines, reduced-motion control, and explicit lifecycle event
  payloads.
- Added shared/static ARC and ORC C consumers for deterministic keyframe and
  transition sampling, lifecycle/cancellation behavior, ownership, reduced
  motion, deadlines, invalid offsets and values, and monotonic-time rejection.

### Fixed

- Kept borrowed C motion-event names alive for the complete callback scope;
  Valgrind now reports zero invalid accesses and zero leaks for shared and
  static motion consumers.
- Made C context reset and destruction dispatch active animation/transition
  cancellation before handlers and runtime state are released.

### Documentation

- Defined the opt-in first-party frontend runtime architecture for retained
  local state, typed Stores and Actions, selected subscriptions, owned effects,
  asynchronous Commands, and typed Cue graphs with serial progression,
  parallel fan-out, joins, relative timing, lifecycle ownership, and triggers
  from UI events, Signals, Commands, clocks, media markers, and independent
  libraries. The authoring model keeps Web-familiar names without adopting
  Hook ordering, dependency arrays, Redux-specific APIs, or virtual-DOM replay.
- Recorded the adopted frontend authoring contract for retained local fields,
  typed Stores and Actions, focused `select` / owned `watch`, source-driven
  effects, typed Commands, standard event properties, and fluent serial or
  parallel Cue graphs.
- Defined Version 0.5 frontend-runtime work and Version 0.6 production-
  foundation work as separate scopes developed in parallel, with shared
  integration scenarios and independently reviewable feature branches.
- Combined CPU Canvas, Pixie, color, SDL3 GPU Canvas, optional `wgpu-native`,
  WGSL Custom Style, Motion Scene, shared-device ownership, persistent
  resources, capability profiles, and real-GPU gates into the Version 0.7
  visual-expression milestone.
- Added a Version 0.9 touch and expressive-input scope covering multi-contact
  tracking, gesture recognition and arbitration, kinetic scrolling, pen/touch
  coexistence, virtual-keyboard behavior, and native device verification.
- Clarified that Cue supplies clocks, pause/resume, graph, and cancellation
  primitives while application policies such as game pause and autosave remain
  outside CBSS.
- Adopted a responsibility-based boundary: CBSS connects external inputs,
  timelines, libraries, streams, and visual assets to retained UI, while
  application-specific meaning and gameplay policy remain outside it. Sprite
  animation and tile maps are classified as visual-asset presentation rather
  than gameplay mechanics.
- Applied the same boundary to 3D: CBSS may compose compatible textures,
  render targets, and GPU passes inside UI, while complete 3D scene and engine
  responsibilities remain in independent libraries.

## [0.4.1] - 2026-08-12

### Added

- Added a polished declarative-motion SDL3 demo with automatic eased travel,
  2D flip motion, simultaneous color/text/opacity keyframes, and a reversible
  hover transition. Its host loop samples active tracks through paint and hit
  updates without resolving styles or running layout on every animation frame.
- Added GIF and MP4 recordings of the declarative-motion demo.

### Documentation

- Defined the planned Version 0.5+ C ABI for foreign-language keyframe
  registration, transition reconciliation, active motion, frame deadlines,
  reduced motion, ownership, and conformance testing.

## [0.4.0] - 2026-08-11

### Added

- Added LLVM UBSan gates for numeric, layout, transform, transition, and
  keyframe paths on Linux and macOS; a standalone LSan lifecycle gate on Linux;
  and TSan worker-to-UI ownership gates on Linux and macOS. Every sanitizer task
  covers both ARC and ORC and remains test-only. Windows retains portable and
  ASan coverage rather than requiring an unverified UBSan runtime.
- Added C ABI `0x00010011` and declaration-driven animation/transition
  lifecycle events. `animationstart`, `animationiteration`, `animationend`,
  `animationcancel`, `transitionrun`, `transitionstart`, `transitionend`, and
  `transitioncancel` use normal CBSS dispatch with motion name, elapsed time,
  and iteration payloads where applicable. Subtree disposal emits cancellation
  before handlers are detached.
- Expanded the motion AddressSanitizer gate to ARC and ORC on Linux, Windows,
  and macOS. Linux additionally retains Valgrind lifecycle and leak gates;
  unsupported LeakSanitizer options are not passed to macOS or Windows.
- Added declarative transition and keyframe interpolation for typed 2D
  `transform`, `translate`, `scale`, and `rotate` values. Motion reuses the
  existing affine paint/hit contract, does not relayout each frame, and marks
  hit data dirty only while geometry changes.
- Added multiple declaration-bound animations per node with typed list
  authoring and CSS-like cycling across name, duration, delay, timing,
  iteration count, direction, fill, play state, and composition. Missing
  definitions retain their list positions, tracks pause and complete
  independently, and declaration order determines paint precedence.
- Added an AddressSanitizer motion gate for declarative transitions and
  keyframes under both ARC and ORC. Valgrind remains the separate Linux leak
  gate.
- Added typed and lower-level list authoring for transition property, duration,
  delay, timing, and behavior values, with CSS-like index cycling, preserved
  unknown-property positions, nested-function comma parsing, and last-match
  parameter selection.
- Added the first declaration-bound named-keyframe runtime for `opacity`,
  `color`, and `background-color`, including typed registration, duration,
  signed delay, timing, finite/infinite iterations, direction, fill, pause and
  resume, retained forwards presentation, reduced motion, definition revision,
  subtree cancellation, and deterministic paint-only test-driver advancement.
- Added the first declarative style-transition runtime for `opacity`, `color`,
  and `background-color`, including timing functions, signed delay, reversal,
  Oklab color interpolation, reduced motion, subtree cancellation, active-only
  frame scheduling, and deterministic headless-driver time advancement without
  per-frame style resolution or layout.
- Expanded enum-backed property authoring across existing closed text, image,
  background, blending, input, scrolling, transform, transition, and animation
  value sets. These helpers retain the validated keyword runtime path while
  adding LSP completion and compile-time rejection of unrelated values.
- Added C ABI `0x00010010` and Nim host-authorized Blob providers with lazy
  bounded reads, serialized access per Blob, success-only context ownership,
  exactly-once release, and ARC/ORC plus pthread/Valgrind coverage.
- Added C ABI `0x0001000F` bounded Blob streams with UI-owned consumers,
  atomically retained cross-thread producers, item/byte backpressure,
  coalesced wake callbacks, ordered pump/drain, explicit Blob ownership,
  progress and terminal events, foreign-thread attach/detach, and shared/static
  ARC/ORC pthread consumer coverage.

## [0.3.2] - 2026-08-04

### Changed

- Defined the public extension ecosystem as Nim-first: independent component,
  chart, theme, widget, and design-system packages expose ordinary Nim APIs,
  while foreign implementations remain encapsulated behind Nim adapters.
- Expanded the Version 0.4 roadmap with transparent conditional component
  flow. Ordinary `ui.mount(component)` placement will retain an internal flow
  position, consume no layout space while empty, and materialize into normal
  Box/Flex flow without exposing slots, selectors, or coordinates to
  application code.

## [0.3.1] - 2026-08-04

### Added

- Added a semantic, style-injectable `Switch` reference control with pointer,
  Space/Enter, disabled, fieldset, input/change, accessibility, AT-SPI,
  headless-driver, and ARC lifecycle coverage. Its transform-positioned thumb
  and checked-track overlay use an idle-aware, reversible 180ms `ease`
  transition with reduced-motion support.
- Added interactive dark and light Switch examples to the full SDL3 demo with
  headless layout and activation regression tests.
- Added a standalone Canvas loading-indicator demo that continuously animates
  only its retained drawing surface while the surrounding UI remains static.
- Extended the append-only C ABI accessibility role vocabulary with Switch in
  ABI version `0x00010006`.

### Changed

- Reworked the README around the user-facing value, current typed component
  API, demo media, measured performance, installation paths, release scope,
  and documentation map.

## [0.3.0] - 2026-08-03

### Added

- Added typed `CBSSComponent` authoring with ordinary Nim `render(self)`
  procedures, checked scoped `ui` composition, automatic Style DI,
  component-owned event slots, ARC retention, lifecycle hooks, and
  transactional mount rollback.
- Added typed CSS Color 4-inspired authored values and strict serialized
  parsing for hexadecimal, named, RGB/HSL, HWB, Lab/LCH, Oklab/Oklch, and
  predefined `color()` spaces with byte-offset diagnostics.
- Added typed mouse, touch, and pen metadata across SDL3 input, normal event
  dispatch, Canvas/RenderSurface-local callbacks, and C ABI version
  `0x00010005`, including source timestamps and capability-masked pressure,
  tilt, rotation, distance,
  slider, eraser, button, proximity, and stable-in-process device data.
- Added typed and serialized `color-mix()` values with CSS percentage
  normalization, delayed `currentColor` resolution, strict diagnostics, and
  direct integration with solid color, border, and shadow declarations.
- Implemented CSS missing-component carry-forward for sRGB, linear-sRGB, and
  Oklab interpolation, including analogous component sets and alpha handling.
- Added explicit sRGB, linear-sRGB, and Oklab linear-gradient interpolation
  through a shared SDL3/PPM sampler with premultiplied alpha and cache-safe
  interpolation-space identity.
- Moved raster gradient hot loops to prepared, resolution-bounded lookup
  tables, avoiding repeated color-space conversion and gamut mapping for every
  output pixel.
- Added C ABI 1.1 opaque authored-color handles for typed spaces,
  `currentColor`, CSS color parsing, `color-mix()`, explicit resolution, and
  copied style application while retaining the existing `CbssColor` layout.
- Added mixed resolved/authored linear-gradient stops, including wide-gamut
  colors, `currentColor`, and color mixes resolved at style-computation time.
  The C ABI exposes the same behavior through copied opaque color-value stops.
- Added pinned Chrome 150 browser comparison fixtures for CSS Color 4 inputs,
  color mixes, alpha composition, wide-gamut conversion, and actual CSS
  swatches, with strict RGBA8 checks and an explicit Rec.2020 divergence record.
- Added the versioned RenderSurface lifecycle with retained placement,
  local-coordinate input, explicit frame requests, visibility and device
  lifecycle callbacks, and deterministic cleanup.
- Added the first retained `Canvas2D` host integrated with normal `UiRoot`
  construction and the canonical paint stream. Canvas content is constrained
  to the Box content area and supports rectangles, gradients, strokes, text,
  images, and nested clips without rebuilding the UI tree.
- Added a deterministic animation clock with CSS timing functions, direction,
  fill, iteration, reduced-motion handling, dirty-domain scheduling, and typed
  float and color keyframes.
- Added a shared presentation-coordinate contract for scroll translation,
  overflow clipping, inherited opacity, paint, hit testing, and surface
  placement, with cross-subsystem regression coverage.
- Exposed the RenderSurface lifecycle through the C ABI with Box attachment,
  local input, DPI-aware resize, requested frames, visibility, device recovery,
  and deterministic unmount coverage in shared and static C consumers.
- Added an interactive Version 0.3 SDL3 demo for retained Canvas animation,
  local pointer input, Oklab gradients, and authored wide-gamut colors.
- Added retained open and closed Canvas paths with adaptive quadratic/cubic
  curves, configurable cap/join styles, shared SDL3/headless rendering,
  clipping, opacity, and Canvas-local coordinates.
- Added one affine coordinate contract for resolved Box transforms and
  retained Canvas transforms across paint, exact hit testing, transformed
  clips, RenderSurface input, SDL3 composition, and headless rendering.
- Added bounded Canvas offscreen layers with explicit opacity, source-over,
  copy, and additive composition across SDL3 and the alpha-aware PPM reference
  backend, including append-only C ABI paint kinds and performance gates.
- Added a retained C ABI Canvas adapter for registered RenderSurfaces. Foreign
  libraries can submit local transforms, clips, layers, rectangles, gradients,
  paths, text, and images, then publish one paint-only display-list update
  without recomputing style or layout.
- Added required Linux x86_64, Windows x86_64, and macOS arm64 portable CI
  lanes covering ARC tests, public modules, non-window examples, C ABI builds,
  and both native Rust bridges.
- Extended the release-mode ARC lifecycle Valgrind gate to cover typed
  component retention, events, mount, subtree disposal, and unmount hooks.

### Fixed

- Corrected `step-start` to jump at the zero endpoint and rejected non-finite
  Canvas target frame rates before they can enter the scheduler.
- Prevented transformed PPM rectangles from alpha-compositing shared triangle
  edges twice.

## [0.2.0] - 2026-08-01

### Added

- Added typed native navigation with stable history entries, `push`,
  `replace`, `back`, and `forward`, additive listeners, dirty-domain metadata,
  dependency injection, and application-owned navigator drivers.
- Added the semantic `Link` primitive with pointer, keyboard, focus-visible,
  disabled, accessibility, external-URL, and typed deep-link behavior.
- Added retained navigation screen hosting with per-entry focus restoration,
  inactive-screen inertness, replaceable and disposable screen subtrees, and
  optional frame-scheduled transition hooks.
- Added the Version 0.2 navigation demo, headless navigation coverage, release
  benchmarks, and real-window Wayland navigation tests.
- Added a dedicated ARC widget-lifecycle Valgrind gate covering every
  reference control and widget independently from the shared and static C ABI
  memory checks.

### Changed

- Made component handles non-owning ARC views and generation-checked node IDs,
  preventing stale handles from mutating reused tree slots and removing event
  closure ownership cycles.
- Extended inactive-state handling across layout, paint, hit testing, direct
  events, focus traversal, and accessibility output.
- Added `link` to the accessibility role vocabulary and propagated
  generation-checked node handles through the existing C ABI.
- Updated the SDL3 test integration driver to retain a deterministic local
  clipboard snapshot when an unfocused synthetic Wayland window cannot read
  back its compositor selection.

### Fixed

- Fixed initial input routing under SDL3, Wayland, and libdecor by repainting
  after window expose events and restoring the application cursor when the
  pointer returns from client-side decorations.
- Fixed focus changes that previously cleared state across unrelated nodes and
  hardened focus, accessibility, and event paths against stale node handles.
- Preserved retained scroll bounds and minimum sizes while avoiding unrelated
  layout work during scroll-only updates.

## [0.1.8] - 2026-07-31

### Added

- Made ARC ownership cleanup a Version 0.2 release gate, including removal of
  owning `UiRoot` back-references from component handles and event closures.
- Planned a dedicated ARC Widget lifecycle executable and Valgrind CI path
  covering reference controls, registered handlers, popup lifecycles, focus,
  clipboard callbacks, text composition, rebuilds, and deterministic cleanup.
- Defined leak, invalid-access, double-free, and use-after-free failures
  separately from the existing shared and static C ABI Valgrind checks.

## [0.1.7] - 2026-07-30

### Added

- Defined local CSS Color 4 parity as the color-system target so supported
  color values can be shared between a web design and CBSS on the same OS,
  display, and output color space.
- Added the planned optional Pixie CPU raster and effects path for cached
  paths, masks, gradients, shadows, blur, SVG, image processing, and generated
  game-interface assets.
- Documented embedded, standard, and full visual deployment profiles together
  with effect cache policy, resource budgets, and required amd64/arm64
  measurements.
- Preserved the stable C ABI boundary by keeping Pixie internal and planning
  versioned or opaque extended-color inputs alongside the existing RGBA value.

### Changed

- Required release pull requests from `devel` to `main` to use merge commits
  rather than squash or rebase merges.

## [0.1.6] - 2026-07-30

### Fixed

- Restored Japanese IME preedit rendering after pasting text without changing
  the active input mode.
- Reset stale composition deduplication state consistently in text inputs and
  textareas when committed text or clipboard content is inserted.

## [0.1.5] - 2026-07-30

### Added

- Published the native web-platform capability roadmap, defining the intended
  CBSS, Nim, independent-package, and deliberate non-browser boundaries across
  HTML-like structure, CSS-like presentation, and JavaScript-like behavior.
- Expanded the Canvas roadmap with a renderer-neutral `ExternalSurface`
  contract, capability diagnostics, lifecycle ownership, and host-driven UI
  composition requirements.

### Changed

- Replaced renderer-specific integration examples with a generic external
  surface contract so future integrations are not coupled to one engine or
  rendering library.

## [0.1.4] - 2026-07-29

### Added

- Published the Native Canvas, visualization, game UI, SDL3 GPU capability,
  external-renderer integration, and design-source/NIF-BIF roadmap.

## [0.1.2] - 2026-07-29

### Changed

- Refined the public project description to "A CSS-inspired primitive engine
  for native GUI toolkits."
- Clarified that Clay Board Style System is independent from Clay, the C UI
  layout library.

## [0.1.1] - 2026-07-29

### Changed

- Unified the public package name, Nim import path, source tree, documentation,
  demo title, and sample asset names under `clay_board_style_system`.

## [0.1.0] - 2026-07-28

### Added

- Initial Linux x86_64 developer preview.
- Bundled static-SDL3, system dynamic-link, and custom-prefix setup profiles.
- Versioned CBSS C ABI with shared/static builds, typed compound styles,
  event callbacks, focus traversal, retained scrolling, accessibility output,
  and an interactive C consumer test.
- Automatic ARC test discovery and release-oriented example checks.
- Apache License 2.0 project licensing and third-party dependency notices.
