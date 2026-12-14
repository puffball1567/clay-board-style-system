# GPU Surface Quality Matrix

Status: `Linux Mesa OpenGL pixel CI runs under ARC and ORC. AMD Renoir OpenGL
runs cover bgfx direct presentation, mixed SDL/bgfx layers, and SDL3 drawing.
Broader hardware qualification remains open.`

This matrix is the release-quality contract for `GpuDirectSurface` and
`GpuDisplaySurface`. A row is complete only when its normal, failure, and edge
behavior is deterministic under ARC and ORC. Backend-neutral rows run in the
ordinary test suite. Hardware rows run only in explicitly qualified real-GPU
jobs and must not be replaced by a mock-only success.

| Area | Normal cases | Failure cases | Edge cases | Coverage |
| --- | --- | --- | --- | --- |
| Configuration | defaults, 2 and 8 buffers, maximum texture size | zero dimensions, invalid buffer count, oversized label | exact label and texture limits | Automated |
| Capability negotiation | Texture, RenderTarget, compute output, supported formats and alpha modes; explicit qualified bgfx profile reaches retained direct submission | missing feature, unsupported format or alpha mode, inconsistent backend/profile/compositor declaration; typed limitation reasons drive fallback | independent Texture/RenderTarget support; buffer limits 2 and 8; exact, exceeded, and combined direct-display limits | Automated |
| Direct frame queueing | queue, complete, collect, acquire, release; cancel unpublished output before or after frame-boundary acceptance | duplicate resource, foreign namespace, wrong shape/format/usage/token; cancellation retains in-flight resources through their ordered frame boundary and never publishes them | queue saturation, cancelled-slot reuse, and preservation of the last visible pixels | Automated mock, Linux OpenGL pixel CI, and AMD Renoir under ARC/ORC |
| Direct frame tokens | accepted tokens can be queued after later frames complete | rejected, fabricated, modified, foreign-host, and previous-generation tokens cannot reserve a slot | a later accepted boundary does not make a rejected token publishable | Automated host failure injection under ARC/ORC |
| GPU namespace ownership | independent hosts resolve their own resources and readbacks | foreign handles cannot resolve resources, poll readbacks, take data, or close a local namespace | matching local resource IDs, readback IDs, and device generations remain isolated across hosts | Automated host tests under ARC/ORC |
| GPU backend ownership | a context can be reopened after its host closes | duplicate owned and borrowed opens leave the original host and its callbacks intact | the original host retains ownership through device loss and restoration; an initialization failure releases its claim | Automated host and real bgfx NOOP tests under ARC/ORC |
| Frame selection | ordered publication and latest-ready coalescing | incomplete frame cannot publish | thousands of monotonic revisions | Automated |
| Lifetime | presented resources stay retained | write, destroy, namespace close, host close while retained | multiple leases and retirement after last release | Automated |
| Borrowed host detach | the host detaches after the active frame ends and readbacks drain | closing with an active frame preserves its token and resources | ending that same frame allows close to release the resources and detach | Automated host tests under ARC/ORC |
| Shutdown | close an idle or completed surface | incomplete work and active leases block close; an active host frame or a presentation-retained Canvas target defers Canvas and hybrid close | both hybrid paths stay open when close is deferred; the Canvas readback ring keeps its resources and can be reused; completed direct frames can close without collection | Automated mock and Linux OpenGL pixel CI under ARC/ORC; hardware runs described below |
| Shared output shutdown | filter displays and direct Motion Scene renderers close after another display releases the shared target | a second presenter blocks close before any path or target is released; an active host frame also defers direct Motion Scene close | a retired output still held by the peer blocks close; mirrored pixels remain readable | Automated host tests and OpenGL pixel fixture on Mesa llvmpipe and AMD Renoir under ARC/ORC |
| Restored capabilities | refreshed backend metadata uses the startup validation before namespace restoration | an invalid direct buffer limit leaves the host device-lost and preserves the previous capabilities | a valid retry rebuilds resources in the current generation | Automated GPU host tests under ARC/ORC |
| Device loss | stale frames and resources invalidate, and old hybrid displays can close | stale generation cannot queue or acquire | an uncollected readback and an outstanding direct lease at marked loss; replacement pixels after runtime recreation | Automated mock, bgfx NOOP, Linux OpenGL pixel CI, and AMD Renoir under ARC/ORC |
| Application-reported device loss | pending texture and buffer readback handles invalidate immediately | a failed restore retains in-flight destination memory; a borrowed host requires completion or confirmation from its owner | owned shutdown and successful restore can finish outstanding writes before releasing destinations | Automated host lifecycle tests and Valgrind under ARC/ORC; OpenGL hybrid recovery |
| Direct compositor | all compositor statuses propagate; SDL normal, text and layered paths invoke the bridge; standard same-host draw accepts retained Texture and RenderTarget sources across producer/compositor namespaces; bgfx resolves both to sampled textures; nested rounded clips use the masked pipeline; typed compositor-owned offscreen RenderTargets receive direct passes | callback exception releases lease; unretained source, duplicate stage, detached host, wrong provider, mismatched resource tag, invalid attachment, malformed masks, incomplete masked materials, foreign/stale offscreen targets, dimension mismatch, and source/target feedback fail closed | no active frame returns retry; rectangular clipping crops viewport and UV; exactly eight rounded masks are accepted and the ninth fails closed; nil compositor or submit, mismatched backend API; per-frame bounded status counters | Automated |
| Native-window data | X11, Wayland, Win32 and Cocoa map to typed bgfx platform data | missing window or required display fails before bgfx initialization | display is optional only for Win32 and Cocoa; non-Wayland systems use the default bgfx handle type | Automated portable mapping on Linux, Windows and macOS; SDL3 acquisition compiled on configured Linux backend |
| Borrowed bgfx resize | the runtime owner resizes its swap chain and CBSS records the accepted viewport | absent or rejecting callback preserves the viewport | shutdown stays with the runtime owner after resize | Automated bgfxim adapter contract under ARC/ORC |
| Readback fallback | R8, RGBA8 and BGRA8 paths; only the newest eligible completed frame is normalized and staged | missing copy/readback support and unsupported float format fail closed; hybrid source usage, frame budget, and view capacity are checked before reserving a direct slot; a failed readback request retains the cancelled source through the frame boundary | byte and label limits, dimension overflow, cancelled slot reuse, destination retention until completion, same-frame retry after a full ring drains, and preservation of ready pixels and paint invalidation when a later poll fails | Automated host tests and OpenGL pixel fixture under ARC/ORC |
| Filtered GPU Canvas readback | sampled RGBA8 canvas target feeds an ordered chain and queues its premultiplied result for straight-alpha UI pixels | full readback ring and insufficient combined filter/copy/readback budget stop before drawing; destination requires copy usage | per-queued-source alpha mode overrides canvas alpha mode; OpenGL result preserves translucent filtered color | Automated host contract and OpenGL pixel fixture under ARC/ORC |
| Canvas readback buffer ownership | the latest tightly packed RGBA8 readback becomes the published raster buffer | invalid owned replacements preserve pending updates and caller storage | buffer identity survives ARC/ORC publication; patches queued after a full replacement still apply in order | Automated RasterSurface and GPU host tests |
| UI integration | standalone, underlay and overlay layout/paint; explicit readback or hybrid selection for SDL texture-backed layers even when direct presentation is available | foreign or invalid owner, closed surface; required readback or hybrid path fails if unsupported | safety styles override injected pointer/z-index values | Automated; hybrid Texture/RenderTarget direct and readback pixels in OpenGL CI |
| Invalidation | completed frame invalidates paint owner | incomplete/failed collect does not invalidate | no style/layout invalidation | Automated |
| Raster revision history | SDL3 and GPU textures upload recent changes together; retained paint replays affected destination tiles | expired history refreshes the full texture or raster placement | two publications before one paint or GPU frame preserve both changes; bounded history wraps safely | Automated raster, retained Canvas, SDL3, GPU host, and OpenGL pixel tests |
| Memory models | deterministic ownership and teardown | sanitizer/Valgrind failures are fatal | ARC and ORC | Automated CI |
| SDL3 renderer resets | redraw retained layers and rounded or transformed targets after a target reset | a device reset discards cached sampled textures, including raster readback uploads | identical pixels after either event with static rebuilding disabled; full raster re-upload only after device reset; no repeated image load events | Injected SDL render notifications in the software and Linux OpenGL pixel fixtures under ARC and ORC |
| Instanced draws | static/dynamic packed records, indexed meshes, record subranges, 65,536 instances in one draw; Motion Scene affine rounded-rectangle, ellipse, line, and triangle records, revision-aware differential uploads, material submission, UI Canvas publication, timeline scheduling, and alpha overlap match selected CPU reference pixels | unsupported hosts, invalid layouts/ranges, foreign or released buffers reject before submission; failed updates retry; material construction rolls back and stale batches reject; obsolete readbacks cancel; incomplete pixels do not dirty UI paint; a failed Canvas or direct replacement preserves the previous pending output | maximum count; dynamic updates and buffer growth; ordinary draws after instancing; clear-only pass removes the previous scene; a full direct ring presents pending pixels before retry; finished timelines return to idle after readback | Automated ARC/ORC host and adapter tests; OpenGL pixel fixture; OpenGL/Vulkan shader compilation |
| GPU RGB matrix | same-host Texture and RenderTarget sampling, premultiplied alpha, encoded-sRGB matrix rows, named color filters including sepia and hue rotation, and chained passes | mismatched shader artifacts, missing active frame, and source/target feedback reject before drawing | transparent pixels and row orientation through a RenderTarget chain | Automated host contract and OpenGL pixel fixture under ARC/ORC |
| GPU RGBA matrix | full bounded 4×5 color and alpha matrix evaluates straight channels and emits premultiplied RGBA8 in direct or chained passes | nonfinite or excessive coefficients, mismatched shader artifacts, wrong shapes, retained targets, missing frame, and feedback reject before drawing | alpha derived from straight transparent RGB, nonzero alpha offsets, premultiplied intermediate input, and RenderTarget row orientation | Automated host contract and OpenGL pixel fixture under ARC/ORC |
| GPU Gaussian blur | two separable passes with radius 0–16, sampled scratch, and premultiplied output; radius 2 preserves five-tap weights | invalid radius, mismatched shader artifacts, missing active frame, aliased or retained targets, and insufficient two-pass budget or views reject before drawing | transparent source colors do not bleed into output; center and neighboring pixel weights | Automated host contract and OpenGL pixel fixture under ARC/ORC |
| GPU morphology | two separable component-wise maximum or minimum passes with radius 0–8, sampled scratch, and premultiplied RGBA8 output | invalid radius, mismatched shader artifacts, missing active frame, aliased or retained targets, and insufficient two-pass budget or views reject before drawing | dilation expands opaque regions, erosion contracts them, zero radius preserves normalized color, and an erosion/dilation chain keeps the expected border | Automated host contract and OpenGL pixel fixture under ARC/ORC |
| GPU convolution | bounded row-major 3×3 weights, clamped-edge sampling, preserved or filtered alpha, and premultiplied RGBA8 output in direct or chained passes | invalid weights, mismatched shader artifacts, wrong shapes, missing active frame or material, and feedback reject before drawing | top-neighbor orientation, top-edge clamp, center-alpha preservation, filtered alpha, and premultiplied RenderTarget chaining | Automated host contract and OpenGL pixel fixture under ARC/ORC |
| GPU drop shadow | blurred source alpha at radius 0–16 is offset, tinted, and composited behind the original | invalid offsets, aliased resources, missing active frame, mismatched shader artifacts, and insufficient three-pass budget or views reject before drawing | transparent source color and shifted shadow pixels | Automated host contract and OpenGL pixel fixture under ARC/ORC |
| GPU alpha mask | sampled alpha or RGB luminance coverage produces premultiplied RGBA8; straight, premultiplied, and opaque mask alpha modes; direct and chained paths support inversion, normalized strength, optional positioned/scaled masks, and nearest or linear coverage sampling | mismatched shader artifacts, missing frame, wrong shapes without placement, zero-size placement, invalid strength or sampling, and target feedback reject before drawing | half, zero, and full alpha or luminance coverage, premultiplied and opaque luminance, inverted and softened coverage, clipping, nearest and bilinear scaling preserve transparent source holes; mask Texture and RenderTarget row orientation | Automated host contract and OpenGL pixel fixture under ARC/ORC |
| GPU displacement | same-host source and RG map sampling moves source coordinates by bounded pixel scales; independent nearest or linear source and map samplers; direct and chained passes preserve premultiplied output | invalid scale, wrong shader artifacts or resource shapes, missing frame or material, and target feedback reject before drawing | zero scale keeps translucent source pixels; horizontal and vertical shifts, edge clamping, and RenderTarget chain orientation preserve selected colors | Automated host contract and OpenGL pixel fixture under ARC/ORC |
| GPU surface blending | sampled foreground composes over backdrop with independent alpha modes, normalized foreground opacity, optional positioned/scaled foreground with nearest or linear sampling, twelve separable and four non-separable color blend modes, plus-lighter compositing, and premultiplied RGBA8 output | mismatched shader artifacts, missing frame, wrong shapes without placement, zero-size placement, invalid opacity or sampling, and target feedback reject before drawing | translucent overlap, half-opacity foreground, positioned and clipped foreground, bilinear premultiplied scaling, transparent foreground and backdrop, opaque midtones, saturated additive channels, zero/unit channels, nonzero dodge/burn channels, and gray saturation distinguish formulas | Automated host contract and OpenGL pixel fixture under ARC/ORC |
| GPU filter chain | bounded ordered matrix, opacity, blur, shadow, alpha-mask, and sixteen composition modes share three scratch targets and propagate premultiplied alpha; required work units report total draws | missing material, aliased or incompatible targets, mask or foreground, missing frame, retained write target, and insufficient aggregate work budget or view capacity reject before drawing | matrix then blur preserves transparent source coverage; matrix then mask preserves coverage and color; every blend mode matches direct composition | Automated host contract and OpenGL pixel fixture under ARC/ORC |
| Filtered GPU display | sampled GPU sources feed an ordered filter chain before direct, readback, or hybrid UI presentation with premultiplied RGBA8 output | mismatched output size, unsupported direct RenderTarget presentation, invalid alpha/format, foreign chain, missing active frame, full display ring, missing copy usage, and insufficient combined filter/copy/readback budget stop before drawing | a matching output can retry in the same frame after a size rejection; hybrid direct and readback frames reflect the same translucent filtered pixels | Automated host tests and OpenGL pixel fixture on Mesa llvmpipe and AMD Renoir under ARC/ORC |
| Retained GPU filter display | adapter owns three scratch targets and a bounded output ring while callers retain GPU sources, chain, and materials | invalid display config, stale resources, active-frame mismatch, and full presentation ring reject or retry without output reuse | repeated hybrid frames reuse released outputs; translucent filtered pixels reach direct presentation and straight-alpha UI readback | Automated host contract and OpenGL pixel fixture under ARC/ORC |
| Retained filter display negotiation | GPU-owned, raster, and filtered Motion Scene producers negotiate for RenderTarget output | required direct or hybrid paths reject texture-only direct support before allocating filter targets; missing readback rejects fallback | texture-only direct support uses readback when permitted; RenderTarget-only direct support can present the filtered output | Automated host capability matrix under ARC/ORC |
| Filtered Motion Scene | direct, readback, and hybrid paths present filtered shape pixels and clear an empty revision | a rejected host frame preserves the previous output; its readback drains without being published | a later accepted frame cannot publish the rejected revision; retry advances direct and fallback output | Automated host failure injection and OpenGL pixel fixture under ARC/ORC |
| GPU raster filter display | published raster revisions upload, filter, and queue a bounded direct or readback output; same-size source replacement forces one full upload; filter-chain replacement and external-input refresh reprocess without upload | wrong alpha/shape configuration, mismatched replacement size or chain namespace, unchanged revisions, retained-output pressure, and full readback slots avoid unsafe drawing; refresh requests survive backpressure; insufficient combined upload, filter, and readback budget fails before upload or draw and retries next frame | initial, dirty-region, replacement raster, changed-filter, and updated-mask pixels survive GPU filtering and CPU display readback; cropped masks and foregrounds stay inside their atlas tiles with linear sampling | Automated host contract and OpenGL pixel fixture under ARC/ORC |
| Caller-owned raster filter frames | direct, readback, and hybrid output wait for the source frame to be accepted | rejection preserves the displayed pixels; incomplete readback buffers remain retained until they can drain | later frames cannot publish rejected pixels; retry re-uploads the same dirty region or reprocesses unchanged input without an upload | Automated host failure injection under ARC/ORC |
| GPU filtered Style material | registered underlay/overlay emits direct or raster commands; readback/hybrid mask draws completed raster into the destination-in layer; each material name observes shared completion and invalidates only its consumers | duplicate names, filter stage, and direct-only masks reject registration; hybrid masks wait for readback pixels | command order preserves ordinary component text and semantics without another node | Automated host and UI contract under ARC/ORC |
| Real compositor | direct Texture and RenderTarget through the same-host offscreen compositor; ordinary graphics pass sampling a previous RenderTarget; rectangular UV crop, straight/premultiplied/opaque alpha, opacity, rounded mask pixels, latest-ready coalescing, top-left row orientation, logical target origins, two-times pixel scale, fractional-position texel alignment, ordered surface composition, a window pass and offscreen pixels after a native-window resize | unsupported adapter falls back or fails closed | transform and final-window pixel stacking | Linux Mesa OpenGL pixel CI under ARC and ORC; AMD Renoir runs on 2026-11-03 and 2026-12-02 |
| Motion Scene and independent compute | a premultiplied Motion Scene RenderTarget and a compute-written RGBA8 texture compose with SDL paint under one window owner | a compute view starts without the previous graphics view's clear or framebuffer | compute revisions leave the Motion Scene pixels intact; Motion Scene updates after the compute namespace closes; the SDL clip and overlay preserve paint order | Linux Mesa OpenGL pixel CI under ARC and ORC; AMD Renoir run on 2026-11-29 |
| Partial texture upload pixels | tight and padded updates preserve row colors and untouched columns | malformed spans are rejected in the adapter contract matrix | narrow updates on 4,096- and 16,384-pixel raster rows stage only the changed pixels; aligned and unaligned pitches, including 65534, 65535 and 65536; a single row with UINT32_MAX stride | Adapter contract and Linux Mesa OpenGL pixel CI under ARC and ORC |
| bgfx readback completion | the attached runtime's frame counter determines when a readback is ready | completion from a previous runtime cannot make a new readback ready | first frame after borrowed reattachment can wrap to zero | Automated bgfxim adapter contract under ARC and ORC |
| Bounded producer pressure | 64 update/composition cycles each with double and triple buffering; two independent producer namespaces; buffer reuse across eight frames between readbacks | a saturated queue rejects the extra resource without retaining it; an outstanding lease prevents close | latest-ready coalescing, cancellation and retirement, fixed resource/byte accounting, every pixel at batch boundaries, surviving producer after peer teardown, and distinct pixels after peer restart | Linux Mesa OpenGL pixel CI and AMD Renoir under ARC and ORC |
| Hardware stress | two producers cycle large sampled RenderTargets through double and triple buffering | namespace byte budget rejects an extra allocation; cancellation preserves the visible frame; closing one producer before output collection preserves the submitted pixels | 256 cycles per buffering mode; configurable target sizes; a replacement producer allocates its full budget and draws alongside its surviving peer | Opt-in OpenGL fixture under ARC and ORC; wider driver coverage and device-wide memory exhaustion remain open |
| Shared persistent GPU budget | independent producers can allocate up to a configured host-wide byte limit | combined usage stops new backend allocations even when the caller's namespace has room | exact limit, zero-byte resources, failed backend allocation, Canvas construction rollback, explicit release, namespace close, loss and restoration, and `uint64` overflow | Automated GPU host tests under ARC and ORC |

The primary executable matrix lives in
`tests/runtime/test_gpu_host.nim`. The same test unit is included in ARC, ORC,
ASan, UBSan, LSan, and Valgrind jobs where the toolchain supports them. The
optional bgfx jobs additionally compile the adapter and run its NOOP resource
integration. The test observes Texture and RenderTarget attachment resolution,
callback metadata, rejection paths, and ARC/ORC teardown. NOOP validates backend
calls and ownership, but it does not count as visible pixel conformance.

`nimble testBgfxPixels` is the real-renderer lane. It builds the pinned
bgfx sources, compiles the standard compositor shaders with official `shaderc`,
draws into compositor-owned offscreen targets, reads RGBA pixels back
asynchronously, and checks Texture/RenderTarget sources, UV cropping,
rectangular clipping, all three alpha modes, opacity, rounded masks,
fractional-position texel alignment,
latest-ready surface coalescing, row orientation for both CPU-uploaded
textures and RenderTarget output, logical target origins, two-times pixel
scale, deterministic draw ordering, a direct window pass, and retained-source
composition after a native-window resize. Padded partial uploads additionally
check transferred row colors and untouched pixels through asynchronous readback.
The GPU Canvas fixture checks that attempting close while a direct display
retains the sampled Canvas target leaves its readback ring allocated and usable.
GPU Canvas cancellation checks that an in-flight readback drains without
publishing its pixels, blocks early close, and leaves its slot reusable for a
later frame. A cancelled newer frame cannot replace an older completed frame.
The hybrid display fixture queues both a sampled Texture and a rendered
RenderTarget for direct presentation and asynchronous readback, then compares
the completed raster pixels and retained direct resource for each frame.
Two independent producer namespaces additionally cycle double and triple buffers
through 64 updates each. Eight frames are submitted between pixel readbacks so
buffer reuse does not depend on a CPU wait every frame. The fixture verifies
queue saturation, latest-ready selection, leased-frame retirement, fixed
resource accounting, and surviving-source pixels after the other owner closes.
At each batch boundary, the two producers cancel unpublished direct frames on
opposite sides of the ordered GPU frame boundary. The fixture checks when the
slots are released and samples the last published pixels after cancellation.
The fixture fills each producer's byte budget, checks that another allocation
is rejected, and closes one producer after submitting the last composite and
before polling its pixels. The surviving producer then draws another frame.
A replacement producer allocates the same number of resources in a new
namespace. The fixture verifies both producers' pixels in a shared composite.
The hybrid fixture also retries close after an active frame, publishes another
frame through both paths, and checks close again with a presentation lease.
The same fixture covers direct, filtered, and readback Motion Scene output,
including timeline rotation, image reflection, and visibility changes.
The Linux bgfx CI job runs this direct presentation fixture under both ARC
and ORC with Xvfb, Mesa software OpenGL, the bundled SDL3 runtime, and compiled
shaders. The texture sharing fixture below covers mixed SDL/GPU layers.

On 2026-11-03 the then-current direct presentation fixture passed on AMD
Renoir OpenGL under ARC and ORC with bundled SDL3 3.4.18. The fixture at
that revision included the 64-cycle producer test and readback cancellation.
[Hardware verification record](https://github.com/puffball1567/clay-board-style-system/commit/7526f40)

On 2026-12-02 the direct fixture passed on AMD Renoir RadeonSI OpenGL under
ARC and ORC with two- and three-buffer cancellation, slot reuse, namespace
teardown, and hybrid close recovery.

The same GPU passed owned bgfx recreation after a test-triggered loss
notification under ARC and ORC. The fixture settles the GPU readback before
marking loss, then closes the old display with the result still uncollected.
A replacement hybrid display publishes new pixels on the recreated host.
Recovery after a driver-reported loss with GPU work still in flight remains
open.

On 2026-12-03 AMD Renoir RadeonSI OpenGL passed the sampled Canvas target
shutdown and readback ring reuse fixture under ARC and ORC. The same
fixture passed on Mesa llvmpipe with Xvfb under both memory models.

Set `CBSS_GPU_PIXEL_STRESS=1` when running `nimble testBgfxPixels` to add the
large-RenderTarget pressure checks. Both producers clear and reuse 2048 × 2048
RGBA8 RenderTargets by default for 256 cycles per buffering mode, with a spare
target per producer for testing queue rejection. Set
`CBSS_GPU_PIXEL_STRESS_TARGET_SIDE` to choose a different square target size
within the renderer's reported texture limit. At 2048, the combined producer
allocations are 96 MiB for double buffering and 128 MiB for triple buffering.
At 2560, they are 150 MiB and 200 MiB. These figures count the fixture's RGBA8
targets. The fixture collects a 4 × 2 composite every eight cycles. The default
run uses the smaller texture workload. The 2048 × 2048 pressure and teardown
checks passed on AMD Renoir RadeonSI OpenGL under ARC and ORC on 2026-12-03.

On 2026-12-10 the expanded pressure fixture passed all 256 cycles per buffering
mode, followed by producer restart, on AMD RadeonSI OpenGL at 2560 × 2560 and
Mesa llvmpipe at 1024 × 1024 under ARC and ORC.

On 2026-12-13 the integrated SDL3 and bgfx changes passed the 1024 × 1024
pressure and restart fixture under ARC and ORC on Xvfb with Mesa llvmpipe.
The same runs covered mixed SDL/bgfx layers and recovery after a marked
device loss. Recovery from driver-reported loss still needs hardware testing.

The pixel fixtures run on Linux X11/OpenGL. The portable adapter jobs cover
native-window mappings and backend contracts across Linux, Windows, and macOS.
Vulkan shader compilation is also checked. Pixel qualification on additional
window systems and graphics APIs is still open.

Local runs default to system SDL3 through `pkg-config`. Set
`CBSS_GPU_PIXEL_SDL_MODE=bundled` to use the repository runtime instead.
Both modes run ARC and ORC; missing prerequisites and pixel mismatches fail
the job rather than silently skipping conformance.

The same task runs a separate Linux OpenGL texture sharing fixture. SDL creates
an EGL context and a render-target texture. The optional
`sdl3_opengl_target` adapter imports that SDL layer as a namespace-owned
`GpuHost` RenderTarget on the current shared context. The fixture alternates
SDL and GPU host writes, then composites the shared texture
into another SDL layer before checking pixels. It verifies that surrounding
SDL pixels survive bgfx writes and that SDL can still draw into its texture
after bgfx releases the attachment and shuts down. Only the pixel assertions
read back to the CPU. The fixture submits through `GpuHost` using the
bgfx `flushWithoutPresent` option, and SDL owns window presentation.

The fixture also installs the opt-in OpenGL compositor on the standard SDL3
renderer and renders ordinary CBSS layer and clip commands. It checks source
row order, pixels inside and outside the clip, SDL paint on both sides of the
GPU command, final-window readback fallback, and resource accounting across
two frames of SDL layer reuse. This uses two EGL contexts in the same share
group, with a GPU fence at each handoff. Linux Mesa CI covers this path under
ARC and ORC.
The mixed-layer fixture also compares direct bgfx pixels with SDL paint under
a fractional rectangular clip. It checks both an isolated layer and the
retained target at unit and unequal fractional output scales.
Fully clipped and empty-clip draws leave the target pixels unchanged and
submit no GPU frames. A fractional draw inside the physical clip still
reaches the compositor. The regression passed in Linux Mesa CI under ARC
and ORC. [PR #349](https://github.com/puffball1567/clay-board-style-system/pull/349)

On 2026-11-29, the texture sharing and mixed-layer fixture passed on AMD
Renoir with Mesa's RadeonSI EGL/OpenGL driver under ARC and ORC. The run also
covered fractional clips, mixed Style filters, and Motion Scene composition
with independent compute. [PR #348](https://github.com/puffball1567/clay-board-style-system/pull/348)

SDL software-renderer tests verify that publishing into the same fallback
raster updates its retained destination tile and that installing or clearing
the compositor refreshes the retained layer. The mock host test checks
damage when a direct frame becomes stale before the compositor acquires it.
The SDL test also holds the same published GPU frame through two transient
compositor retries. It checks fallback pixels, the one-tile repaint, and
recovery to direct pixels when using the retained static layer.
SDL software-renderer tests simulate density changes with a fixed logical
size and compare retained and immediate output pixels. GPU host tests check
unequal fractional scale ratios, clipped viewport and UV alignment, and
rejection of stale physical dimensions.
Software composition tests also compare immediate rendering with a retained
repaint of one tile across a translucent layer spanning two tiles. They
verify distinct background colors and rounded clips under unequal fractional
and doubled output scales.
Rounded file-image tests compare cold and cached pixels inside a transformed
layer. They cover half-alpha images, sibling paint, and cache allocation at
integer and fractional output densities.
Rounded raster tests compare interior rows with rectangular clips for a
cropped and tinted RasterSurface and a GPU fallback. They check independent
axis scales, fractional output positions and sizes, and a retained one-tile
repaint after a partial raster upload.
The Mesa OpenGL and SDL software affine fixtures compare rounded clips
against rectangular references at unit, fractional, and doubled output
scales. They check the layer interior, clipped corners, and the surrounding
background for source-over, copy, additive, and destination-in composition.
The SDL software and Mesa OpenGL fixtures also check rounded clips on text,
non-repeating gradients, and shadows against rectangular references. They
verify fractional texture placement, text width clipping, and a one-tile
gradient repaint.
SDL software and Mesa OpenGL tests cover rounded repeated gradients with
each repeat axis, fractional tile placement, and an unchanged neighboring
tile after partial repaint.
The same backends compare translucent solid fills and single-stop gradients
under rounded clips at unit, fractional, and doubled scales. They verify
uniform interior alpha and a one-tile repaint against full redraw.
Canvas path tests check even-odd holes and translucent stroke outlines
against four-sample output-pixel coverage and a rounded clip. They verify
antialiased edges and full versus one-tile repaint at the same scales.

On 2026-11-28 these five focused SDL3 OpenGL tests passed on the AMD Renoir
integrated GPU with Mesa's RadeonSI driver, under ARC and ORC. Each test
checks SDL3 output pixels.
[PR #345](https://github.com/puffball1567/clay-board-style-system/pull/345)
and [CI results](https://github.com/puffball1567/clay-board-style-system/actions/runs/46110559324)
record the results.

An additional SDL software and Mesa OpenGL test compares translucent square
and rounded borders with per-pixel coverage at the same scales. It checks
rounded ancestor clips, a hole smaller than one pixel, a stroke that fills the
whole shape, and one-tile repaint parity.

The sharing fixture also composites a Motion Scene render target and an
independent compute shader's storage texture into the same SDL layer. The two
producers have separate namespaces on one GPU host. The fixture checks
premultiplied alpha, clip and overlay pixels, compute updates without changing
the scene, and a scene update after the compute namespace closes. The first
dispatch reuses the previous Motion Scene view ID and verifies that the
compute pass leaves the retained framebuffer intact. The direct pixel fixture
also checks that shape and image pipelines draw in submission order within a
Motion Scene pass.

The fixture also applies the Style RGB matrix to an ordinary SDL UI layer
containing SDL and GPU paint. It compares the entire window capture with the
CPU filter to within one 8-bit channel value and checks row order, clip,
transparency, and group opacity. A constrained namespace rejects the second
texture import. The fixture verifies CPU fallback and checks that the first
import was released, including across another frame of layer reuse.

The same fixture compares separable Style blur with the SDL CPU implementation
at radii 2 and 16 to within two 8-bit levels per channel. It covers asymmetric
content, transparency, clipping, and GPU paint inside the layer. It verifies fallback when both imports fit
but the scratch target cannot be allocated. Portable tests cover rounded Style
owners and retained replay across the blur's neighboring pixels.

A packaged authored filter samples the same SDL layer with asymmetric content.
The fixture checks typed uniform overrides and defaults, row order,
premultiplied alpha, CPU fallback for missing materials and invalid parameters,
and bounded wrapper retirement. SDL integration tests check that switching
the shader hook on or off repaints a retained layer.

An additional filter samples a texture upload and a native OpenGL RenderTarget
on two distinct slots. The fixture checks their row order, interpolation,
and premultiplied masking. It also checks missing, duplicate, wrong-slot, and
foreign-namespace bindings, and verifies that a failed allocation releases
partially created bindings and retained inputs.

The GPU pixel fixture checks start, midpoint, and end colors of a Style float
animation using the same resolved layout. It verifies that the renderer builds
the source texture once and reuses it for the next two frames. The fixture also
publishes new pixels to the same raster surface and checks that the filter uses
the updated pixels. SDL software rendering covers source paint and layer
bounds changes on the retained rendering path. Portable tests cover per-node
isolation, reduced motion, replacement, disposal, and the return to an idle
scheduler.

The OpenGL fixture shifts shader output outside the owner using a declared
outset and checks that the parent clip still cuts off the effect. Portable
tests check the original source clip and CPU fallback pixels, rejected outset
values, and damage bounds under a transform and ancestor clip.

## Real-GPU Release Gate

The same-host draw path is implemented. The remaining production
qualification focuses on more physical GPU drivers for direct presentation
and mixed SDL/bgfx layers, device-loss recovery, and sustained presentation
as a device approaches its total GPU-memory limit.
Qualified Linux GPU runs need to demonstrate all of the following:

- one SDL window, one GPU device/queue, and one presentation owner;
- direct Texture and RenderTarget output without CPU readback;
- deterministic pixels for rectangular and rounded clip, opacity, transform, stacking, alpha mode,
  resize, and DPI changes;
- bounded double/triple buffering under producer pressure;
- safe device loss, cancellation, namespace teardown, and shutdown ordering;
- multiple independent display surfaces without cross-surface corruption; and
- an explicit fallback or diagnostic for every unsupported capability.

Hardware-specific failures must be reported separately from contract-test,
compiler, linker, and sanitizer-runtime failures.
