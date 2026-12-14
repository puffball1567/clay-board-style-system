# CPU Motion Scene

The opt-in `runtime/motion_scene` module keeps many visual objects in one
retained Canvas. The CPU reference path supports rounded rectangles, ellipses,
elliptical rings, sectors, annular sectors, stroked line segments, triangles,
simple convex and concave polygons, and RGBA8 images,
plus affine transforms, opacity, z-order, viewport clipping, stable IDs, and
inverse-transform hit testing.
It runs without a GPU or window.

```nim
import std/math
import clay_board_style_system
import clay_board_style_system/runtime/[motion_scene, motion_scene_ui]

let initial = motionSceneSnapshot(size(320, 200), [
  motionRect(MotionObjectId(1), rect(20, 20, 80, 40), rgb(1, 0.3, 0.1),
    radius = 8),
  motionEllipse(MotionObjectId(2), rect(60, 40, 80, 40), rgb(0.1, 0.4, 1),
    opacity = 0.8, zIndex = 1),
  motionLine(MotionObjectId(3), vec2(20, 100), vec2(220, 140), 6,
    rgb(0.1, 0.8, 0.4), cap = mlcRound, zIndex = 2),
  motionTriangle(MotionObjectId(4), vec2(240, 40), vec2(300, 80),
    vec2(250, 120), rgb(1, 0.8, 0.2), zIndex = 3),
  motionRing(MotionObjectId(5), rect(180, 80, 50, 50),
    rgb(0.4, 0.8, 1), innerRadius = 0.55, zIndex = 4),
  motionSector(MotionObjectId(6), rect(120, 80, 50, 50),
    rgb(1, 0.5, 0.2), 0, PI.float32 * 0.75'f32, zIndex = 5),
  motionAnnularSector(MotionObjectId(7), rect(60, 80, 50, 50),
    rgb(0.8, 0.3, 0.8), 0, PI.float32 * 1.25'f32,
    innerRadius = 0.6, zIndex = 6)
])
let scene = newMotionScene(initial)
let ui = initUiRoot()
let view = ui.motionScene(scene,
  uiStyle([decl("width", px(320)), decl("height", px(200))]))

# Replace an entire visual frame, then invalidate only this Canvas's paint.
discard scene.replaceSnapshot(motionSceneSnapshot(size(320, 200), [
  motionRect(MotionObjectId(1), rect(30, 20, 80, 40), rgb(1, 0.3, 0.1), radius = 8)
]))
discard view.publish()
let hit = scene.hitTest(vec2(40, 30))
```

A scene creates no UI nodes per object. `motion_scene_ui` mounts its Canvas as
one ordinary layout participant. A scene may have multiple attachments; call
`publish` on each attachment after a change. Publishing unchanged content or a
disposed attachment is a no-op. Publication dirties only the owning node's
paint and never requests continuous frames. The application owns the UiRoot
lifetime, just as for ordinary Canvas handles.

Snapshots copy value-type objects and keep their storage private. Query methods
return value copies. IDs must be unique, nonzero `uint64` values and remain
application-controlled across replacement, reordering, and removal. A snapshot
accepts at most 65,536 objects; oversized input, invalid colors, negative sizes,
non-finite values, and overflowing transformed geometry fail before publication.
Colors and opacity must be in `[0, 1]`. Radius is clamped to half the shortest
side for rectangles; ellipses use their full bounds. `motionRing` uses elliptical
bounds and an inner-to-outer radius ratio in `[0, 1)`; zero makes a filled
ellipse. The ring hole is transparent and does not receive hits. `motionLine`
takes two endpoints and a positive stroke width, with butt, square, and round
caps; its default is round. A zero-length round or square segment produces a
dot, while a zero-length butt segment is empty. `motionTriangle` takes three scene points
in either winding order. A zero-area triangle retains its ID without producing
pixels or hits. Hidden, empty, fully transparent, and singular-transform objects
retain their identity but produce no pixels or hits.

`motionSector` fills a wedge of elliptical bounds. Its start and sweep angles
are radians; positive sweep runs clockwise in Canvas coordinates. The sweep
must be in `(0, 2π]`, and a full turn makes a filled ellipse. The start angle
is normalized when the snapshot is constructed. Picking follows the same
ellipse and angular limits.

`motionAnnularSector` applies the same angular limits with an inner-to-outer
radius ratio in `[0, 1)`. A zero ratio fills the center; a full turn forms a
ring. Its hole remains transparent and does not receive hits.

`motionPolygon(id, vertices, color)` accepts 3 to 64 finite vertices in either
winding order. The contour must be simple and ordered; consecutive collinear,
duplicate, and self-intersecting edges are rejected. The points are copied so
later edits to the source array do not change a snapshot. A polygon retains one
scene ID and one hit target, while the GPU triangulates both convex and concave
contours into instances. Published triangle indices are returned as a copy.
The total GPU instance limit remains 65,536 per snapshot.

Create an image once with `newMotionImageAsset(width, height, rgbaPixels)` and
place it with `motionImage(id, bounds, asset)`. Pixel input is copied; the asset
can be shared by many snapshots and objects. `imagePixels()` returns a copy.
Images use nearest-neighbor scaling, object opacity, transforms, and scene paint
order. Pass `tint = rgba(r, g, b, a)` to multiply each source color channel and
alpha; white is the default. Picking uses the rectangular bounds, including
transparent pixels.

`motionSprite(id, bounds, atlas, rasterRegion(x, y, width, height))` paints a
rectangular subregion of the same image asset. Source coordinates are integer
pixels and must remain within the atlas. Sprites accept the same `tint` option.
CPU Canvas, SDL, and GPU rendering use the same source region; GPU sprites
sharing an atlas reuse one texture. Updating an unrelated source region does
not dirty a retained CPU destination.

Paint order is ascending z-index, with authoring order breaking ties. Picking
walks the same order backwards, respects rounded corners, ellipse boundaries,
line caps, triangle edges, and the scene viewport. Returned coordinates are
relative to the object's local bounds origin; triangle coordinates are the
normalized weights along its first-to-second and first-to-third edges.
`hitTestable = false` keeps an object visible while allowing hits to pass through.
Pass Canvas-local positions from RenderSurface input to `hitTest`; the scene does
not synthesize ordinary UI events or accessibility nodes for its objects.

`replaceSnapshot` applies synchronously and preserves the application's requested
frame order for deterministic rendering and export. Equal snapshot values keep
the Canvas revision unchanged. The display list belongs to the scene: the
`canvas` accessor is for mounting or paint conversion, not direct command edits.

For previews whose calculations may complete out of order, use update tokens:

```nim
let older = scene.beginUpdate()
let newer = scene.beginUpdate()
# Results are delivered back to the UI thread by the application's transport.
assert older.complete(initial) == msuStale
discard newer.cancel()
assert newer.complete(initial) == msuStale
```

Only the newest pending token can complete. Cancellation leaves the last
committed frame visible. A successful completion returns `msuApplied` or
`msuUnchanged` and consumes its token; a stale or cancelled token returns
`msuStale`. Direct replacement cancels a pending token too. Invalid active
completion leaves the request pending so the application can retry or cancel.

All scene mutation, token operations, mounting, and publication belong to the
UI thread. Snapshots are immutable values, but this module does not implement
cross-thread transfer or a worker queue; applications must use an appropriate
ownership-transfer mechanism when producing results elsewhere. Tokens retain
the scene until released and do not retain UI nodes.

## GPU shape batches

Import `runtime/motion_scene_gpu` explicitly to pack drawable rounded rectangles,
ellipses, rings, sectors, annular sectors, lines, triangles, simple polygons,
and images of a snapshot
into five-vec4 GPU instance
records:

```nim
import clay_board_style_system/runtime/motion_scene_gpu

let batch = newGpuMotionRectBatch()
discard batch.sync(host, resources, scene) # Before beginGpuFrame.
let material = host.newGpuMotionRectMaterial(
  resources, vertexArtifact, fragmentArtifact)
let frame = host.beginGpuFrame()
discard material.submit(batch, pass)
host.endGpuFrame(frame)
# After the final frame, while the host remains open:
batch.release()
material.release()
```

The records follow the CPU's z-index and authoring order, omit hidden and
degenerate objects, combine the authored bounds with each affine transform,
encode each shape in the existing instance record, and preserve color alpha
times object opacity. Compile
`gpuMotionRectVertexSource()` and `gpuMotionRectFragmentSource()` into the
`vertexArtifact` and `fragmentArtifact` for the selected backend. The material
owns those shaders, its instanced pipeline, and a four-corner unit quad. The
shape and image fragment shaders declare the same vertex outputs so bgfx can
link either pipeline. Recompile a previously saved shape fragment artifact
after upgrading to the matching declarations.

The application supplies a graphics `pass` with viewport and scissor set to the
snapshot's viewport and owns its frame and render target. `submit` returns
`false` for an empty batch and submits no pass, so clearing an empty scene is
the application's responsibility. The same shader pair is compiled for OpenGL
and Vulkan, and the OpenGL pixel fixture compares its output with CPU Motion
Scene rendering.

For image objects, also compile `gpuMotionImageFragmentSource()` and create a
`GpuMotionImageMaterial` with the same vertex artifact. Call
`submitMotionScene(shapeMaterial, imageMaterial, batch, pass)` inside the frame.
The batch uploads one immutable texture per distinct image asset and reuses it
across scene revisions. Consecutive objects sharing an image use one draw; all
shape and image draws share one graphics pass in paint order. A snapshot may
contain up to 64 distinct drawable image assets. The Canvas, direct, and
filtered display Motion Scene renderers accept the image fragment artifact as
an optional final constructor argument; it is required when the scene contains
images. Release the image material after the batch.

The material writes premultiplied RGBA into its target, including when
translucent shapes overlap. Use a transparent clear for a scene layer and
declare that target as premultiplied when presenting it directly. The GPU Canvas
attachment converts its premultiplied readback to straight RGBA for ordinary
Canvas paint.

`GpuMotionRectBatch.sync` follows the scene revision, skips unchanged frames,
updates only contiguous changed instance records, and recreates the buffer when
the drawable count exceeds its capacity. It keeps the prior CPU record cache if
an update fails, so the next sync retries the affected records. Sync and release
belong outside an active GPU frame. Release the batch before changing its host
or namespace; the application still owns shader compilation, material lifetime,
and frame submission. A material can also submit a static `GpuInstanceBinding`.
GPU execution for paths, text, and other scene primitives remains a
follow-up.

For an ordinary UI Canvas attachment, `motion_scene_gpu_canvas` owns the
material, batch, and GPU readback surface together. The UI wrapper queues a
frame only when the scene revision changes:

```nim
import clay_board_style_system/runtime/[gpu_canvas, motion_scene_gpu_canvas,
  motion_scene_gpu_canvas_ui]

let renderer = host.newGpuMotionSceneCanvas(resources, scene,
  defaultGpuMotionSceneCanvasConfig(320, 200),
  vertexArtifact, fragmentArtifact)
let gpuView = ui.gpuMotionScene(renderer)
discard gpuView.publish()          # Queue the current scene revision.
# In the UI loop, collect completed readbacks and publish changed revisions.
discard gpuView.collectGpuFrame()
# After draining pending readbacks, release the renderer before closing host.
discard renderer.close()
```

The scene viewport must match the canvas dimensions. This path renders
premultiplied RGBA8 internally and converts completed readback to straight
RGBA8 pixels for the ordinary Canvas. `publish` submits one instanced
shape draw, or a clear-only pass when no shapes remain. With a free slot, the
previous readback stays publishable until the replacement is queued and its
host frame is accepted. If the ring is full, the renderer cancels its obsolete
publication and `collectGpuFrame` retries the newest revision once a slot
becomes available. Collection invalidates only the attached Canvas paint.
The application drives the frame loop. Compile the built-in shader artifacts
for the selected backend before constructing the renderer. The CPU Motion
Scene attachment remains available for hosts without compatible GPU support.

On a host that supports direct render-target presentation, the Motion Scene can
also stay on the GPU through UI composition:

```nim
import clay_board_style_system/runtime/[gpu_direct_surface,
  motion_scene_gpu_direct, motion_scene_gpu_direct_ui]

let renderer = host.newGpuMotionSceneDirect(resources, scene,
  defaultGpuMotionSceneDirectConfig(320, 200),
  vertexArtifact, fragmentArtifact)
let gpuView = ui.gpuMotionSceneDirect(renderer)
discard gpuView.publish()
discard gpuView.collectGpuFrame() # Invalidates paint when the frame completes.
discard renderer.close()
```

This path requires premultiplied RGBA8 and direct render-target presentation. It
owns one target per presentation buffer and never redraws a target while the
surface retains it. A full ring applies backpressure; `collectGpuFrame` retries
the latest scene revision when a target becomes free. A pending frame stays
available while the replacement draws and until its host frame is accepted.
Close returns `false` during an active host frame, while a presentation lease
remains open, or while another display retains a shared output. The renderer
stays available until close can be retried. Normal direct presentation keeps
pixels on the GPU.

For a filtered scene, `motion_scene_gpu_filter_display` connects the same
instanced shape batch to a `GpuFilterChain` and the negotiated direct, readback,
or hybrid UI display path:

```nim
import clay_board_style_system/runtime/[motion_scene_gpu_filter_display,
  motion_scene_gpu_filter_display_ui]

# effects is a GpuFilterChain with caller-owned filter materials.
let renderer = host.newGpuMotionSceneFilterDisplay(resources, scene, effects,
  defaultGpuMotionSceneFilterDisplayConfig(320, 200),
  vertexArtifact, fragmentArtifact)
let gpuView = ui.gpuMotionSceneFilterDisplay(renderer)
discard gpuView.publish()
discard gpuView.collectGpuFrame()
discard renderer.close()
```

The renderer owns one reusable scene target, the shape material and batch, and
the filter display's scratch and output targets. It borrows the filter chain and
its materials. The scene viewport must match the display dimensions. The
filter runs on premultiplied RGBA before presentation or readback. A full
display ring defers a revision before drawing; `collectGpuFrame` retries it.
The previous output stays available if the host rejects the replacement frame.
Any readback from the rejected frame drains without changing the displayed
pixels.
Call `requestRefresh` when a filter input changes without a scene revision, or
`replaceFilterChain` to reprocess the current scene with another chain. Drain
pending frames and release UI presentation leases before closing the renderer.

## Typed timelines

Import `runtime/motion_scene_timeline` to animate a whole batch through the
existing `AnimationClock`, numeric keyframe interpolation, and `FrameScheduler`.
Each timeline has one clock track, irrespective of its object count. The
application supplies the same monotonic timestamps it uses for UI motion; the
module starts no timer, thread, or separate frame loop.

```nim
import clay_board_style_system/runtime/[motion_scene_timeline,
  motion_scene_timeline_ui]

let timeline = newMotionTimeline(scene, [
  motionTrack(MotionObjectId(1), mspX, [
    FloatKeyframe(offset: 0, value: 30),
    FloatKeyframe(offset: 1, value: 180)
  ]),
  motionTrack(MotionObjectId(1), mspColorG, [
    FloatKeyframe(offset: 0, value: 0.3),
    FloatKeyframe(offset: 1, value: 1)
  ])
], durationSeconds = 2, nowSeconds = 10, timing = easeInOutTiming())

var scheduler = initFrameScheduler()
# In a UI loop, clear consumed deadlines once, then advance all producers.
discard timeline.advance(view, scheduler, nowSeconds = 11)
# Headless callers use timeline.advance(scheduler, nowSeconds) instead.
```

With a GPU Canvas, GPU direct, or GPU filtered-display attachment, import
`runtime/motion_scene_timeline_gpu_ui` and pass its `gpuView`. In each UI-loop
wake-up, clear the consumed deadline, then sample and collect using the same
monotonic time:

```nim
import clay_board_style_system/runtime/motion_scene_timeline_gpu_ui

scheduler.clearDeadline()
discard timeline.advance(gpuView, scheduler, nowSeconds)
discard gpuView.collectGpuFrame(scheduler, nowSeconds)
```

The GPU overloads keep the timeline's next sample deadline in the shared
`FrameScheduler`. Canvas requests a bounded poll while readback is pending;
direct and filtered presentation poll while a frame is pending or the newest
revision is blocked by a retained output. Sampling can queue a GPU frame
without dirtying UI paint. Only a completed frame marks `ddPaint` and
invalidates its attachment node. Once the timeline finishes and its final
frame is collected, it requests no further wake-up. The application still
owns its UI loop and GPU host.

Tracks address existing stable IDs. Supported properties are `mspX`, `mspY`, `mspWidth`,
`mspHeight`, `mspOpacity`, `mspRadius`, `mspTranslateX`, `mspTranslateY`,
`mspColorR`, `mspColorG`, `mspColorB`, `mspColorA`, `mspStartAngle`,
`mspSweepAngle`, `mspRotation`, `mspScaleX`, and `mspScaleY`. Color tracks
animate figure colors and image or sprite tints using the same scene clock;
color alpha also multiplies object opacity.
Angle tracks target only sectors and annular sectors. Angles are interpolated
in radians; start angles are normalized by each sampled snapshot, while authored
sweep values must stay in `(0, 2π]`.
Translation tracks change the affine transform's translation components while
preserving its linear components. Rotation and scale tracks apply local offsets
around the sampled bounds center after translation, relative to the captured
base affine transform. Zero rotation and unit scales preserve the base;
negative scales mirror an object, and zero scale makes it non-drawable. Track
authoring order does not affect the composed transform. Unanimated properties
come from the snapshot captured at construction. Keyframes are copied; offsets
must be ordered in `[0, 1]`, values must fit finite float32, dimensions must be
nonnegative, and
opacity and color channels must stay in `[0, 1]`. Scene validation and radius
clamping still apply at every sampled frame. Duplicate object/property pairs
and unknown IDs fail before any scene changes. A timeline accepts at most
65,536 tracks, 1,024 stops per track, and 262,144 stops in total.

Sprite frames use `motionSpriteTrack` on an existing image object. Pass the
tracks through `newMotionTimeline(..., spriteTracks = [track])`; numeric and
sprite tracks may share one timeline:

```nim
let frames = motionSpriteTrack(MotionObjectId(8), [
  MotionSpriteKeyframe(offset: 0,
    sourceRegion: rasterRegion(0, 0, 16, 16)),
  MotionSpriteKeyframe(offset: 0.5,
    sourceRegion: rasterRegion(16, 0, 16, 16))
])
let spriteTimeline = newMotionTimeline(scene, [],
  durationSeconds = 1, nowSeconds = 0, spriteTracks = [frames])
```

The first offset must be zero; later offsets increase strictly within `[0, 1]`.
Each region must fit the target object's image atlas. Frames switch at their
offset and hold until the next one. The same delay, easing, direction, repeat,
fill, pause, and reduced-motion rules apply. Keyframes are copied, and an
unchanged frame does not dirty paint or upload a new GPU texture.

Use `motionVisibilityTrack` to switch an object's `visible` state at authored
offsets. Visibility frames start at offset zero and hold their value until the
next frame; they do not interpolate. Pass them through
`newMotionTimeline(..., visibilityTracks = [track])`, alongside numeric or
sprite tracks if needed. Hidden objects retain their IDs but do not paint,
receive hits, or contribute GPU instances. Unchanged visibility samples do
not publish a new scene revision.

Timing options use the ordinary motion types: `timing`, `delaySeconds`,
`direction`, and `fillMode`. `iterations` is a positive integer capped at
1,000,000. The default is one forward iteration with forwards fill. With no
forwards fill, completion restores the captured base snapshot. Finite timestamps
are required; backwards timestamps clamp to the last supplied time. Unchanged
samples do not dirty paint. Active motion contributes its next deadline without
overwriting another producer's earlier deadline; delayed motion sleeps until its
start. Finished, paused, and cancelled timelines contribute no new deadlines.

`pause(nowSeconds)` samples the pause point before freezing. `resume(nowSeconds)`
excludes the paused interval. `cancel()` freezes the last committed frame;
`cancel(restoreBase = true)` restores the captured base only while the timeline
still owns the scene. After directly pausing or restoring, publish attachments
(or call the UI `advance` overload) to expose any changed revision. Setting
`reducedMotion = true`, or calling `setReducedMotion(true)`, makes nonessential
motion finish on its next eligible sample; `essentialMotion = true` keeps it
running. This follows the existing AnimationClock policy, including delays.

A timeline owns publication only while the scene still has its expected
snapshot. An external replacement cancels it at the next advance or resume, so
an old timeline cannot overwrite newer content. Use one active timeline per
scene. Timeline writes also cancel pending preview tokens. Invalid sampled
geometry cancels the timeline, raises `ValueError`, and preserves the last
committed frame. The UI overload checks the scene/view pairing and cancels when
the attachment is disposed. All timeline operations belong to the UI thread.

General paths and text as scene objects, nested effect groups,
arbitrary matrix tracks, seeking an existing timeline, and C ABI
authoring remain follow-ups. `examples/motion_scene_demo.nim` renders a
deterministically sampled timeline to PPM for headless inspection.

## Duration-based sprite playback

Import `runtime/sprite_animation` when an atlas specifies a hold time for
each frame. This example animates a three-color indicator on a single Canvas.

```nim
import std/options
import clay_board_style_system
import clay_board_style_system/runtime/[motion_scene, motion_scene_ui,
  sprite_animation, sprite_animation_ui]

let atlas = newMotionImageAsset(3, 1, [
  255'u8, 80, 40, 255, 255, 185, 20, 255, 20, 205, 130, 255])
let id = MotionObjectId(1)
let scene = newMotionScene(motionSceneSnapshot(size(32, 32), [
  motionSprite(id, rect(0, 0, 32, 32), atlas, rasterRegion(0, 0, 1, 1))]))
let clip = newSpriteClip([
  SpriteFrame(sourceRegion: rasterRegion(0, 0, 1, 1), durationMs: 100),
  SpriteFrame(sourceRegion: rasterRegion(1, 0, 1, 1), durationMs: 250),
  SpriteFrame(sourceRegion: rasterRegion(2, 0, 1, 1), durationMs: 50)])
let ui = initUiRoot()
let view = ui.motionScene(scene)
let player = newSpritePlayer(scene, id, clip, nowMs = 0, iterations = 0)
var scheduler = initFrameScheduler()
player.advance(view, scheduler, nowMs = 0)
doAssert scheduler.nextDeadline.get == 0.1
scheduler.clearDeadline()
let entry = player.advance(view, scheduler, nowMs = 100)
doAssert entry.get.index == 1
doAssert scheduler.nextDeadline.get == 0.35
```

Use monotonic integer milliseconds for the player and the same time origin
in seconds for `FrameScheduler`. Clear consumed deadlines once per UI wake-up
before advancing all producers. The default plays once and holds the last
frame. A positive `iterations` counts total plays and zero loops indefinitely.
Clips copy 1–1,024 frames with positive durations totaling at most
2,147,483,647 ms. The player validates all regions against the atlas up front.

`advance` returns an optional event on first entry and when the zero-based
frame index or iteration changes. Late calls sample the current frame directly.
Repeated regions still report entries but leave paint clean. Use
`player.pause(scheduler, nowMs)` to sample and freeze, then
`player.resume(nowMs)` and advance again to schedule the next change.
Call `view.publish()` after a headless advance or pause changes a mounted scene.
The view overload of `advance` publishes automatically and cancels playback
when the mount is disposed. A removed target, a replacement atlas or an
external source-region edit also cancels the player.

For a batch of sprites animated together with other properties, import
`runtime/motion_scene_timeline` and use `motionSpriteTrack(id, clip)` with
`durationSeconds = clip.durationMs.float64 / 1000`. This follows the timeline's
timing, direction and reduced-motion settings. Use one playback owner per
target. The timeline owns the entire snapshot while it runs.
