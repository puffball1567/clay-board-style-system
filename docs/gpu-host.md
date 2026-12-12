# GPU Host

Status: `Version 0.7 foundation and portable GPU Canvas composition implemented`

`GpuHost` is the renderer-neutral lifecycle and ownership boundary for optional
GPU work. It does not make bgfx part of ordinary CBSS builds and does not expose
backend handles through Box, Style, Canvas, or the current C ABI.

## Ownership

Every host chooses one mode explicitly:

- `ghoOwned`: the selected adapter creates and destroys its GPU runtime;
- `ghoBorrowed`: the application creates a compatible runtime, CBSS attaches
  to it, and CBSS detaches without destroying it.

Only one live host can use a `GpuBackendContext`, even if callers copy its
backend vtable. A second open fails before invoking any backend callbacks.
The host keeps its claim through device loss and restoration. Once the host
closes, another host can open or attach the context.

The backend API version must match `gpuHostApiVersion`. A presentation host
requires a non-zero viewport, permits only one active frame token, and cannot
resize during an active frame. Device loss advances the host generation and
invalidates every retained resource handle from the previous generation.
Successful restoration refreshes backend capability information before the
host becomes ready again.

`clearGpuGraphicsPass` executes a clear-only pass inside an active frame. It
validates the render target, viewport, clear color, view range, and frame work
budget before asking the backend to touch the view. This also clears a Motion
Scene canvas when its latest snapshot has no drawable objects.

Adapters can implement the optional `importRenderTarget` entry in backend API
version 21. `importGpuRenderTarget` registers the attachment as an ordinary
generation-checked RenderTarget and charges its dimensions against the owning
namespace. The backend-specific source describes the existing storage. Its
external owner keeps that storage alive until the GPU attachment is released
and the backend retires its references.

Dynamic buffer and texture updates accept borrowed byte spans. CBSS validates
the span synchronously and the backend must consume or copy it before returning;
neither layer may retain the caller's memory. This permits a worker-produced
staging allocation to be sliced on the UI thread without another host-side
`seq[byte]` allocation before a vertex, index, storage-buffer, or texture upload.

The host is UI-thread-owned. Lifecycle, frame, namespace, and resource-accounting
operations run on the presentation thread. Worker threads should return
immutable command or data buffers to that thread instead of mutating a host.

Before closing a borrowed host, end its active frame and drain its readbacks.
A close attempt during the frame leaves it active and keeps its resources
available so the caller can end the frame and retry.

### Device Loss and Namespace Restoration

Device loss invalidates every retained handle immediately. Old handles never
become live again, even when the backend restores successfully. A resource
owner that can rebuild its state registers one restoration handler on its
namespace:

```nim
host.setGpuNamespaceRestoreHandler(resources,
  proc(
      restoringHost: GpuHost;
      namespace: GpuNamespaceId;
      previousGeneration, generation: uint64
  ): GpuNamespaceRestoreStatus {.raises: [].} =
    discard previousGeneration
    discard generation
    try:
      texture = restoringHost.createGpuTexture(namespace, textureDescription)
      gnrsRestored
    except CatchableError:
      gnrsFailed
)

let report = host.restoreGpuHostWithReport()
```

Handlers run in ascending namespace identifier order after backend restoration.
They may recreate retained resources in their own namespace; cross-namespace
resource mutation is rejected while restoration is active. Host closure,
namespace creation or closure, handler replacement, frame submission, and
resize are rejected while restoration is active. If a handler reports
`gnrsFailed` or `gnrsSkipped`, CBSS destroys resources created by that handler
and resets that namespace's accounting. Other namespaces continue restoring,
and the returned `GpuRestoreReport` records every result.

Backend restoration remains an explicit capability. The bgfx adapter restores
an owned runtime by shutting down the lost instance and recreating it from the
latest validated host configuration. It then refreshes capabilities before
namespace restoration begins. A borrowed bgfx runtime cannot be recreated by
CBSS: its owner must rebuild the runtime and attach a new host at the outer
window/runtime boundary. Namespace handlers provide the deterministic retained
resource rebuild contract after a successful owned-host restoration.

The host validates refreshed capabilities with the same checks used at startup.
If validation fails, it stays device-lost, keeps its last accepted capability
data, and reports the error before rebuilding any namespace. Recovery can be
retried when the backend can report a valid configuration.

## Resource Namespaces

Independent Nim rendering and compute libraries register a unique, bounded
namespace. Each namespace declares limits for:

- persistent GPU bytes;
- transient upload bytes per frame;
- readback bytes per frame;
- abstract work units per frame; and
- persistent resource count.

Persistent handles carry the namespace, resource kind, and device generation.
Stale or released handles are rejected. Transient, readback, and work usage is
reset only when the next valid frame starts; persistent accounting survives
frames and is cleared on device loss or namespace teardown.

Use `openGpuHost(backend, ownership, persistentByteLimit = 64'u64 * 1024 * 1024)`
to cap the combined persistent bytes charged to all namespaces on that host.
The host checks both budgets before a backend allocation or import. Releasing
a resource, closing its namespace, or invalidating its generation frees its
charge. A zero limit uses the individual namespace budgets alone. The limit
uses CBSS descriptor accounting, which includes imported targets and excludes
driver overhead, deferred backend retirement, and allocations made outside CBSS.

The current implementation establishes safe identity, lifecycle, and
accounting. `createGpuTexture`, `createGpuBuffer`, `createGpuRenderTarget`,
`createGpuShader`, `createGpuUniform`, `createGpuSampler`,
`createGpuGraphicsPipeline`, and `createGpuComputePipeline` map backend-neutral
descriptors to real backend objects,
record them under generation-checked handles, and destroy them on explicit
release, namespace teardown, or host teardown. Device loss drops the stale
generation without issuing unsafe destruction calls to the lost device.
Pipeline dependencies are retained explicitly. `submitGpuDraw`,
`submitGpuDraws`, and `dispatchGpuCompute` provide ordered frame submission
without exposing backend handles or a second Present path.

```nim
let resources = host.createGpuNamespace(
  "chart",
  GpuResourceBudget(
    persistentBytes: 16 * 1024 * 1024,
    maxResources: 64
  )
)

let pixels = newSeq[byte](256 * 256 * 4)
let texture = host.createGpuTexture(
  resources,
  GpuTextureDescriptor(
    width: 256,
    height: 256,
    format: gtfRgba8,
    usage: {gtuSampled, gtuBlitDestination},
    access: gtaStatic,
    label: "chart-surface"
  ),
  pixels
)

defer:
  discard host.releaseGpuResource(texture)
```

Initial bytes are copied by the backend during `createGpuTexture`; callers do
not have to retain that sequence. Retained resource creation, release, and
namespace teardown are rejected while a frame is active so destruction cannot
race submitted work.

`validateGpuFrameWork` checks an aggregate transient-byte, readback-byte, and
work-unit request against the active frame without consuming the budget. A
multi-command operation can therefore fail before its first submission.
`reserveGpuFrameWork` performs the same validation and then accounts work that
is not already charged by a resource operation.

Texture mutability is explicit. A `gtaStatic` texture cannot be changed after
creation. A `gtaDynamic` texture can receive checked whole-image or rectangular
updates during an active frame without destroying its resource identity:

```nim
let cameraFrame = host.createGpuTexture(
  resources,
  GpuTextureDescriptor(
    width: 1920,
    height: 1080,
    format: gtfRgba8,
    usage: {gtuSampled, gtuStorage},
    access: gtaDynamic,
    label: "camera-frame"
  )
)

let frame = host.beginGpuFrame()
host.updateGpuTexture(
  cameraFrame,
  GpuTextureUpdateRegion(x: 320, y: 180, width: 640, height: 360),
  changedPixels,
  rowStride = changedRowStride
)
# Submit draws or compute work that consumes cameraFrame here.
host.endGpuFrame(frame)
```

A zero `rowStride` selects tightly packed rows. An explicit stride may include
row padding. The supplied byte span must contain exactly the bytes read through
the final updated pixel: `(height - 1) * rowStride + width * bytesPerPixel`.
CBSS validates the format-derived minimum stride, arithmetic,
region bounds, handle generation, backend ownership, and active-presentation
leases before calling the adapter. The adapter copies update bytes during the
call; it never retains the caller's mutable sequence. Updates are rejected while
a frame is inactive, consume the namespace's transient-byte and work-unit
budgets, and are ordered before later draw or compute submissions in that frame.
Readback-only textures remain non-updatable.

The bgfx adapter copies only the updated pixels into its transfer memory. For
padded multi-row sources, it packs the rows directly into that memory without
allocating a second Nim image buffer. Tightly packed and single-row updates use
one contiguous copy. This also handles strides that exceed bgfx's 16-bit pitch
range or do not align to whole pixels. Host transient-byte accounting charges
the supplied source span, including any padding. Invalid spans fail before
allocation or submission, and allocation failures are retryable.

`GpuRasterTexture` mirrors a retained `RasterSurface` into one dynamic RGBA8
GPU texture. It is the standard bridge for CPU image processing, camera frames,
drawing buffers, and other producers that publish pixels before GPU sampling or
compute work:

```nim
let pixels = newRasterSurface(1920, 1080)
let uploaded = host.newGpuRasterTexture(resources, pixels)

# On the UI thread, copy a queued worker result into RasterSurface ownership.
pixels.updateRegion(changedRegion, changedRgba, changedStride)
discard pixels.publish()

let frame = host.beginGpuFrame()
let upload = uploaded.syncGpuRasterTexture()
# uploaded.texture is now available to sampled-texture or storage bindings.
host.endGpuFrame(frame)
```

Synchronization is revision-based. `RasterSurface` retains the change rectangles
for the last eight publications. A pending synchronization merges those changes
since the last uploaded revision when they fit the configured region limit.
An expired history, an excessive region count, or a source replacement selects
a full upload. `GpuRasterTextureSyncResult` reports the chosen path,
revision, region count, and bytes charged to the upload budget. The mirrored
texture keeps its resource identity across source publications until explicit
close or device loss.

The partial path passes borrowed row spans directly to the synchronous backend
copy callback. The adapter copies the updated pixels before returning and the
borrowed span expires at that boundary. Texture updates remain frame-budgeted
and bounds-checked. Generation loss invalidates the update handle.
`RasterSurface` mutation, publication, and GPU
synchronization are UI-thread-owned operations. Worker threads must transfer
immutable or moved buffers through a bounded queue before the UI owner applies
them.

Textures support R8, RGBA8, BGRA8, R16F, R32F, RG16F, RG32F, RGBA16F, and
RGBA32F storage. Byte accounting follows the selected format and rejects
overflow before backend allocation. Adapter capability validation remains
authoritative: a renderer that cannot use a requested format and usage pair
fails closed instead of silently substituting another format. The portable
`GpuCanvasSurface` CPU readback bridge intentionally accepts only R8, RGBA8,
and BGRA8; floating-point textures stay in GPU compute/render workflows until
an application performs an explicit conversion.

Buffers use explicit roles and layouts instead of backend types:

```nim
let vertices = host.createGpuBuffer(
  resources,
  GpuBufferDescriptor(
    byteSize: 3 * 12,
    role: gbrVertex,
    access: gbaDynamic,
    vertexLayout: @[
      GpuVertexAttribute(
        semantic: gvsPosition,
        components: 2,
        componentType: gvctFloat
      ),
      GpuVertexAttribute(
        semantic: gvsColor0,
        components: 4,
        componentType: gvctUint8,
        normalized: true
      )
    ],
    label: "chart-vertices"
  )
)

host.updateGpuBuffer(vertices, offsetBytes = 12, data = nextTwoVertices)
```

Static buffers require complete initial bytes and cannot be updated. Dynamic
buffers may be created empty or with complete initial bytes. Updates must fit
the declared capacity and align to a whole vertex stride or index element.
Creation, update, release, and namespace teardown currently occur between
frames; frame submission never observes a partially changed retained buffer.

Compute storage buffers add an explicit scalar/vector element format and shader
access contract:

```nim
let particles = host.createGpuBuffer(
  resources,
  GpuBufferDescriptor(
    byteSize: 4096 * 16,
    role: gbrStorage,
    access: gbaDynamic,
    storageFormat: gsbfFloat32x4,
    storageAccess: gsaReadWrite,
    label: "particle-state"
  )
)
```

Storage size and CPU uploads align to complete typed elements. Storage buffers
require compute support. `storageAccess` describes shader access; it does not
forbid host uploads. Every dynamic storage buffer may receive bounded partial
updates between frames, including read-write simulation fields. The selected
backend orders that upload with later work on the same host queue. Static
buffers and updates during an active frame remain invalid, so a dispatch never
observes a partially submitted host update.

Portable storage elements are homogeneous scalars or two-/four-component
vectors. A logical record containing many or mixed fields should use a small
set of packed homogeneous buffers. For example, a simulation cell can store
four groups of `float4` in one buffer and integer identity data in a separate
`uint` buffer; the shader derives `cellIndex * 4 + fieldGroup` explicitly.
This structure-of-packed-arrays contract avoids backend-specific struct layout
and padding while keeping a whole cell resident across ordered compute passes.

GPU-generated storage can move between retained buffers without a CPU round
trip. Source and destination buffers must be distinct, use the same storage
format, and expose compatible shader access. Offsets and byte counts must align
to complete storage elements:

```nim
let frame = host.beginGpuFrame()
host.copyGpuBuffer(
  resources,
  simulationOutput,
  nextSimulationInput,
  GpuBufferCopyRegion(
    sourceOffsetBytes: 0,
    destinationOffsetBytes: 1024,
    byteCount: 4096
  )
)
host.endGpuFrame(frame)
```

The overload without a region copies the complete source capacity. A retained
zero-filled source buffer can therefore clear another compatible storage range
through the same ordered copy contract without adding an application-specific
compute kernel. Copies consume one reserved view and one work unit only after
all host validation and the backend call succeed.

An offscreen render target owns one color attachment and its framebuffer:

```nim
let panelLayer = host.createGpuRenderTarget(
  resources,
  GpuRenderTargetDescriptor(
    width: 640,
    height: 360,
    format: gtfRgba8,
    usage: {gtuRenderTarget, gtuSampled, gtuBlitSource},
    label: "panel-layer"
  )
)
```

The attachment is private to the target and is destroyed with it. Applications
must not create a second retained Texture handle for the same attachment. This
first contract intentionally omits depth, multiple render targets, external
attachments, direct readback, and resizing in place. Those capabilities need
explicit dependency and synchronization rules; resizing currently means
creating a replacement target between frames and releasing the old target.

Shaders are retained precompiled resources:

```nim
let fragmentShader = host.createGpuShader(
  resources,
  GpuShaderDescriptor(
    stage: gssFragment,
    label: "chart-fragment"
  ),
  selectedBgfxShaderBytecode
)
```

The bytecode must already target the renderer selected by the active adapter.
CBSS copies it during creation, accounts its retained binary size, and does not
compile or execute source-language strings at runtime. Compute shaders are
rejected when the active backend does not advertise compute support. Shader
creation and destruction occur between frames. Pipeline resources retain typed
shader dependencies so a live program cannot outlast its stages.

Graphics and compute programs use backend-neutral descriptors:

```nim
let graphics = host.createGpuGraphicsPipeline(
  resources,
  GpuGraphicsPipelineDescriptor(
    vertexShader: vertexShader,
    fragmentShader: fragmentShader,
    vertexLayout: positionColorLayout(),
    colorFormat: gtfRgba8,
    topology: gptTriangleList,
    cullMode: gcmBack,
    frontFace: gffCounterClockwise,
    blend: alphaGpuBlendState(),
    label: "chart-pipeline"
  )
)
```

Both shaders must be live, correctly staged resources from the pipeline's
namespace and device generation. A shader cannot be explicitly released while
a live pipeline depends on it. Releasing the pipeline removes those dependency
references; namespace and host teardown destroy newer pipelines before their
older shader stages. The initial graphics contract records topology, culling,
front-face, vertex layout, output color format, blending, and color-write state.
bgfx applies state that is dynamic in its API during the later submission step;
adapters with immutable pipeline state may consume it during creation.

### Typed shader authoring

Applications do not need to expose bgfx's shader dialect throughout their Nim
code. `GpuShaderBuilder` records a bounded, typed expression graph and emits
deterministic bgfx shader source plus varying definitions for the build tool:

```nim
let builder = newGpuShaderBuilder(gssFragment, "accent-fragment")
let uv = builder.varyingInput(gsisTexCoord0, gsvtVec2)
let factor = builder.swizzle(uv, "x")
let base = builder.vector([0.10'f32, 0.20'f32, 0.30'f32, 1.0'f32])
let accent = builder.uniform("u_accent", gsvtVec4)
let color = mix(base, accent, factor)
builder.setColorOutput(color)

let source = builder.emitGpuShaderSource()
let artifact = gpuShaderArtifact(source, compiledBytesFromBuild)
let shader = host.createGpuShader(resources, artifact)
```

The graph validates expression ownership, stage inputs and outputs, value
shapes, identifiers, finite constants, graph limits, and linked vertex/fragment
varyings before backend work. It intentionally supports a defined portable
GPU subset rather than pretending arbitrary Nim procedures can execute on a
GPU. Raw precompiled shaders remain an escape hatch while the mapped operation
set expands.

The C ABI exposes the same builder through opaque handles and fixed-width local
expression IDs. It returns source text to a language-specific build wrapper;
managed-language object layouts and callbacks do not cross the boundary. There
is no `.cbshader` source language and no runtime shader compiler dependency.

Compute authoring uses the same graph and ownership rules:

```nim
let builder = newGpuShaderBuilder(gssCompute, "particle-step")
builder.setComputeWorkGroupSize(64, 1, 1)
let particles = builder.storageBuffer(
  "b_particles", 0, gsbfFloat32x4, gsaReadWrite
)
let index = builder.swizzle(builder.globalInvocationId(), "x")
let value = builder.loadStorage(particles, index)
builder.storeStorage(particles, index, value)
let source = builder.emitGpuShaderSource()
```

The builder validates work-group bounds, binding-stage uniqueness, access
direction, unsigned indices, exact element types, control-flow scope, and
builder-local handles before source generation. Compute graphs support scalar
comparisons, boolean composition, typed conditional selection, integer modulo,
structured `if`/`else` blocks, guarded early return, typed mutable locals, and
literal-bounded signed or unsigned `for` ranges with `break` and `continue`.
Initialized fixed-size local arrays support typed numeric-scalar dynamic
load/store operations for bounded neighbourhood candidate sets without exposing
backend source.
This is sufficient to express bounded dispatches and neighbourhood kernels in
Nim without emitting unchecked out-of-range loads. Expressions and locals
created inside a control-flow scope cannot escape that scope.

The C ABI publishes equivalent fixed-width storage, function, and expression
IDs under `shader.authoring` capability version 9. It includes typed pure
compute helper functions, typed 2D storage-image
declarations, `imageLoad`/`imageStore`, numeric scalar/vector conversion, and
unsigned integer not, and, or, xor, left-shift, and right-shift operations.
Helpers use generated backend names, validate parameter and return types, and
reject resource access, recursion, forward calls, and unbounded control flow.
Storage buffers and images cannot claim the same compute binding stage. The
portable image subset is `R8`, `RGBA8`, `R16F`, `R32F`, `RG16F`, `RGBA16F`,
and `RGBA32F`; general GPU Host texture support remains broader.

The resulting retained Shader and Pipeline handles are not UI-specific. A
library may submit them directly for graphics or compute work, or render into a
`GpuCanvasSurface` and mount that surface as a component underlay/overlay with
`gpuVisualLayer`. In both cases CBSS keeps one resource, frame, budget, and
presentation contract. Declarative `mask` and `filter` Style stages remain
later Version 0.7 work.

## Bounded Submission

Submission requires an active GPU frame. A graphics pass declares its render
target, viewport, optional scissor, and optional normalized clear color. Draw
commands refer only to retained CBSS handles:

```nim
let frame = host.beginGpuFrame()
host.submitGpuDraw(
  resources,
  GpuGraphicsPassDescriptor(
    viewport: GpuViewport(width: 640, height: 360),
    renderTarget: panelLayer
  ),
  GpuDrawCommand(
    pipeline: graphics,
    vertexBuffer: vertices,
    vertexCount: 3
  )
)
host.endGpuFrame(frame)
```

The host validates generation, namespace, resource kind, graphics-versus-
compute pipeline kind, vertex layout, vertex and index ranges, target format,
viewport and scissor bounds, compute group dimensions, and per-frame work
budget before calling the adapter. Multiple draw commands submitted through
`submitGpuDraws` share one ordered pass identifier. The adapter configures the
target, viewport, scissor, and clear state once for that pass, then receives
only the validated draw commands; adding draws does not repeat pass setup.

A sampled `GpuTextureBinding` may name a Texture or a RenderTarget in the same
namespace. For a RenderTarget, the host resolves its sampled color attachment
through the backend before graphics or compute submission. The target must
declare sampled usage, and a graphics pass cannot sample its own render target.
The host checks the whole draw batch for this feedback hazard before resolving
any target or beginning a pass. Backends without attachment resolution reject
the binding before submission.

The standard direct Surface compositor derives its texture coordinates and
rounded masks from the physical pixel-rounded viewport. Its sampler must clamp
both texture axes so edge pixels at fractional logical positions do not wrap
into unrelated texels.

`GpuHostConfig.viewIdBase` and `viewIdCount` reserve the backend view range used
by CBSS. A zero count means the complete 256-view range. Borrowed runtimes can
assign a smaller non-overlapping range so application-owned bgfx work and CBSS
cannot silently reuse one another's view identifiers. The range resets each
frame and exhaustion fails before submission.

Uniform, sampled-texture, storage-image, and storage-buffer bindings are part
of each command:

```nim
let tint = host.createGpuUniform(
  resources,
  GpuUniformDescriptor(
    name: "u_tint",
    uniformType: gutVec4,
    arrayLength: 1
  )
)
let imageSampler = host.createGpuSampler(
  resources,
  GpuSamplerDescriptor(
    name: "s_image",
    addressU: gsamClamp,
    addressV: gsamClamp,
    minFilter: gsfLinear,
    magFilter: gsfLinear,
    mipFilter: gsfLinear
  )
)

host.submitGpuDraw(
  resources,
  pass,
  GpuDrawCommand(
    pipeline: graphics,
    vertexBuffer: vertices,
    vertexCount: 3,
    bindings: GpuBindingSet(
      uniforms: @[
        GpuUniformBinding(
          uniform: tint,
          values: @[0.9'f32, 0.4'f32, 0.7'f32, 1'f32]
        )
      ],
      textures: @[
        GpuTextureBinding(stage: 0, sampler: imageSampler, texture: image)
      ]
    )
  )
)
```

Uniform names are portable ASCII identifiers and values must exactly match the
declared Vec4, Mat3, or Mat4 array shape. Samplers retain backend-neutral wrap,
filter, and border-color state. Sampled textures require `gtuSampled`; compute
storage images require `gtuStorage`. A compute command binds typed storage
buffers explicitly:

```nim
host.dispatchGpuCompute(
  resources,
  GpuComputeCommand(
    pipeline: computePipeline,
    groupsX: 64,
    groupsY: 1,
    groupsZ: 1,
    bindings: GpuBindingSet(
      storageBuffers: @[
        GpuStorageBufferBinding(
          stage: 0,
          buffer: particles,
          access: gsaReadWrite
        )
      ]
    )
  )
)
```

Ordered multi-pass compute graphs use `dispatchGpuComputes`. CBSS resolves
every pipeline and binding, validates every typed shader layout, and checks the
complete view-ID and work-unit budget before the first backend dispatch:

```nim
host.dispatchGpuComputes(
  resources,
  [absorptionPass, capillaryScalePass, capillaryApplyPass]
)
```

This prevents a malformed later command or an insufficient host budget from
partially submitting a physical or image-processing step. Backend failures and
device loss can still interrupt an accepted batch, so applications must retain
their ordinary generation and stale-result checks.

Shaders created from a typed `GpuShaderArtifact` carry a known Uniform and
storage binding layout into their Compute Pipeline. Dispatch validates Uniform
name identity, type, and array length, plus the exact storage count, stage,
buffer/image format, and access direction before reserving frame work or calling
the backend. Runtime lookup uses precomputed numeric identities rather than
per-frame string comparison. Raw precompiled bytecode has an explicitly unknown
layout and retains the low-level permissive path; a typed shader with no
declarations instead rejects every accidental binding.

Storage buffers are compute-only, must use a declared access mode compatible
with their descriptor, and cannot alias the same retained buffer in multiple
stages of one command. Binding stage collisions, duplicate
uniforms, stale or foreign handles, non-finite values, unsupported mip levels,
and fixed per-command binding limits fail before pass setup or dispatch.

### Instanced drawing

`GpuHost` API version 19 adds bounded instance records to ordinary draws.
Check `host.backendInfo.instancingSupported` before creating an instanced
pipeline; custom backends default to unsupported. The pinned bgfx API supports
instancing as a baseline operation.

Set `GpuGraphicsPipelineDescriptor.instanceDataVec4Count` to 1–5. Each instance
is that many tightly packed float32 vec4 values (16–80 bytes). Zero retains the
ordinary non-instanced pipeline contract. Instance records are independent of
the mesh's vertex layout.

```nim
let descriptor = gpuInstanceBufferDescriptor(2, 1000, gbaDynamic)
let instances = host.createGpuBuffer(resources, descriptor, packedInstanceBytes)
# Before beginGpuFrame, update complete records; offsets are byte offsets.
host.updateGpuBuffer(instances, 32, replacementRecordBytes)
# During an active frame, use a pipeline with instanceDataVec4Count = 2.
host.submitGpuDraw(resources, pass, GpuDrawCommand(
  pipeline: pipeline,
  vertexBuffer: quad,
  vertexCount: 4,
  instances: GpuInstanceBinding(
    buffer: instances, firstInstance: 0, instanceCount: 1000
  )
))
```

The descriptor helper creates ordinary static or dynamic vertex-buffer storage
with a packed vec4 layout. Static storage requires complete initial data;
dynamic storage may be allocated first, but initialize every record a draw will
read. `firstInstance` and `instanceCount` count records, not bytes. Draws accept
1–65,536 instances, including subranges of a larger buffer. Indexed meshes work
with the same instance binding. One instanced draw consumes one submission work
unit, and the persistent buffer remains charged to its namespace's byte budget.

The host validates device support, pipeline record width, buffer ownership,
live generation, packed layout, and the complete range before beginning any
pass. A malformed command rejects an entire `submitGpuDraws` batch before
backend submission. Instance buffers follow the existing frame/update,
namespace, device-loss, and explicit resource-release rules. The adapter binds
static and dynamic records through their corresponding bgfx APIs and discards
instance state after each draw.

Typed vertex shaders read `gsisInstance0` through `gsisInstance4` as `gsvtVec4`
inputs. These emit `i_data0` through `i_data4`; pass needed values to fragment
shaders through ordinary varyings. Instance slots cannot be used as fragment
inputs or varying outputs. Match the pipeline record width to the shader's
highest instance input plus one.

This supplies the GPU batching primitive for Motion Scene. Automatic scene
snapshot uploads, timeline-driven updates, and scene renderer selection are
separate integration work.

## Buffer Readback

Shader-written storage can return a complete buffer or one element-aligned
range asynchronously:

```nim
let frame = host.beginGpuFrame()
let pending = host.requestGpuBufferReadback(
  resources,
  simulationOutput,
  offsetBytes = 256,
  byteCount = 1024
)
host.endGpuFrame(frame)

var result: GpuBufferReadbackData
if host.tryTakeGpuBufferReadback(pending, result):
  discard result.bytes
```

`requestGpuBufferReadback(resources, simulationOutput)` reads the complete
buffer. Readback requires storage declared shader-writable because this path is
for GPU-produced results rather than a replacement for retained CPU data. CBSS
owns the destination memory until `tryTakeGpuBufferReadback` transfers it once
or `discardReadyGpuReadback` releases the completed request.
The source resource and namespace remain retained while work is pending.
Readback bytes, work units, pending-request count, device generation, and
borrowed-host teardown use the same bounded lifecycle as texture readback.
Texture and buffer results are distinct types, and taking a ready request with
the wrong result type fails without discarding that request.

This is the portable compute-result boundary used by drawing, image-processing,
and simulation packages. Large persistent fields remain on the GPU across
passes; only the final bounded result or requested diagnostic range crosses to
CPU memory.

## Texture Transfer And Readback

GPU output can cross the portable CPU composition boundary without exposing a
backend handle. A render target or texture with `gtuBlitSource` is copied into
a distinct readback texture, then read asynchronously:

```nim
let readbackTexture = host.createGpuTexture(
  resources,
  GpuTextureDescriptor(
    width: 640,
    height: 360,
    format: gtfRgba8,
    usage: {gtuBlitDestination, gtuReadback},
    label: "panel-readback"
  )
)

let frame = host.beginGpuFrame()
host.copyGpuTexture(resources, panelLayer, readbackTexture)
let pending = host.requestGpuReadback(resources, readbackTexture)
host.endGpuFrame(frame)

var pixels: GpuReadbackData
if host.tryTakeGpuReadback(pending, pixels):
  discard pixels # Publish through RasterSurface on the UI thread.
```

`copyGpuTexture` also accepts a checked source/destination region. Source and
destination formats must match, coordinates use the portable 16-bit baseline,
and copies consume one reserved view and one work unit only after the adapter
accepts the command.

Readback is never a synchronous pointer-event operation. The backend writes
into stable, reference-owned host storage retained until
`tryTakeGpuReadback` or `discardReadyGpuReadback` succeeds. Namespace accounting
updates, later frames, and other readback requests do not copy or relocate that
destination. Polling returns `pending`, `ready`, or `invalid`. Taking a ready
result transfers its pixel sequence to the caller exactly once.
`GpuReadbackData` always stores its
first row at the top of the texture. The host normalizes bottom-origin backend
output before returning it, so CPU consumers and `RasterSurface` do not need
renderer-specific row-flip logic. Row order is tracked per resource and
propagated through texture copies; a CPU-uploaded texture is therefore not
flipped merely because its renderer uses a bottom-origin framebuffer. A
whole-resource copy may transfer row orientation with its pixels. A partial
copy between resources with different row orientations is rejected because a
single destination texture cannot safely describe mixed row order. A
readback texture cannot be
released, its namespace cannot close, and a borrowed host cannot detach while
a request still owns that texture. An owned host releases destinations only
after its backend close callback has drained or cancelled queued work. A
backend that reports device loss must stop all outstanding destination writes
before returning that status; device loss then invalidates all requests.
When the application calls `markGpuDeviceLost()` on an owned host, the handles
become invalid immediately. Outstanding destinations remain allocated until
the backend closes or reports a successful restore. A backend failure keeps
them available for a later attempt or shutdown. Once the backend has stopped
the writes, CBSS releases these buffers even if capability validation keeps
the host offline. For a borrowed host,
collect completed transfers before marking loss, or pass
`readbackWritesStopped = true` once the external device owner has stopped all
outstanding destination writes.

`discardReadyGpuReadback` releases a completed texture or buffer readback
without processing its data. It returns `false` for a pending or invalid
handle, and a pending destination remains available for the backend to write.

Readback textures intentionally accept exactly
`{gtuBlitDestination, gtuReadback}` and no initial data. They are CPU transfer
destinations, not sampled or storage textures. Per-frame readback-byte and work
budgets, plus a fixed per-namespace pending-request limit, bound retained CPU
memory and queued work. `GpuReadbackData.format` remains explicit. The
high-level GPU Canvas bridge normalizes R8, RGBA8, and BGRA8 output into the
straight-alpha RGBA8 contract owned by `RasterSurface`.

## GPU Canvas Composition

`GpuCanvasSurface` packages a render target and a bounded ring of asynchronous
readback textures behind one ordinary `RasterSurface`. It is the portable,
deterministic composition path for adapters that advertise both texture copy
and readback:

```nim
var gpuCanvasConfig = defaultGpuCanvasConfig(640, 360)
gpuCanvasConfig.alphaMode = gcamPremultiplied
let gpuCanvas = newGpuCanvasSurface(host, resources, gpuCanvasConfig)
let canvasView = ui.gpuCanvas(gpuCanvas, panelStyle)

# Submit graphics or compute work to gpuCanvas.renderTarget() first.
let frame = host.beginGpuFrame()
host.submitGpuDraw(resources, pass, commands)
discard canvasView.queueGpuFrame()
host.endGpuFrame(frame)

# Poll from the ordinary UI frame loop; this never waits for the GPU.
discard canvasView.collectGpuFrame()
```

Set `gpuCanvasConfig.sampledTarget = true` to make an RGBA8 GPU Canvas target
sampleable by an ordered GPU filter chain.
`queueFilteredGpuCanvasFrame(chain, destination, scratch)` applies the chain
to `gpuCanvas.renderTarget()` and queues its RGBA8 output for asynchronous UI
readback. The caller owns the chain, its materials, a sampled and copyable
RGBA8 destination RenderTarget, and three sampled RGBA8 scratch targets.
`GpuCanvasHandle`, `GpuVisualLayerHandle`, and `GpuPaintMaterialHandle` expose
the same operation as `queueFilteredGpuFrame`.
The call checks the combined filter, copy, and readback budgets before any
filter pass. It returns `false` without drawing when the readback ring is full.
Filtered output is premultiplied and converted to straight RGBA for the
`RasterSurface`, independently of the canvas target's alpha mode.
`queueGpuCanvasFrameFrom(source, sourceAlphaMode)` likewise declares the alpha
mode of an externally produced source for each queued readback.
The Canvas hands its completed, tightly packed straight RGBA8 buffer to the
`RasterSurface` for the next publication. Other supported layouts or alpha
modes provide a packed replacement from the conversion path. Publishing adopts
that buffer as committed pixels, so readers see the entire frame at once.

GPU pixels can also be attached to an existing semantic component as a
visual-only layer:

```nim
let runButton = ui.button("Run", style = buttonStyle)
let accent = ui.gpuVisualLayer(
  runButton.container,
  gpuCanvas,
  placement = gvlUnderlay,
  style = uiStyle([decl("opacity", number(0.9))])
)
```

`gpuVisualLayer` fills the owner bounds and supports `gvlUnderlay` and
`gvlOverlay`. CBSS enforces absolute placement, full-size geometry,
`pointer-events: none`, and accessibility hiding after applying the caller's
visual Style. The ordinary component therefore remains the only click, focus,
keyboard, disabled-state, and accessibility target. The owner may use
`overflow: hidden` when its border shape must clip the GPU pixels.

`GpuCanvasHandle` is a non-owning UI attachment. The application retains the
`GpuCanvasSurface`, closes it after pending transfers drain, and owns the GPU
host lifetime. `closeGpuCanvasSurface()` returns `false` and leaves the canvas
open during an active host frame, while readbacks remain pending, or while
its target is retained for presentation. Retry when the frame has ended, the
readbacks have drained, and the presenting surface has released the target.
A completed frame performs the existing Canvas revision and
paint-only subtree invalidation. Layout, clipping, transforms, opacity,
stacking, hit testing, focus, keyboard behavior, accessibility semantics, and
events remain owned by the surrounding CBSS component. GPU content does not
introduce a second UI tree or a coordinate-placement API.

The readback ring defaults to three slots. `queueGpuCanvasFrame()` returns
`false` when every slot is in flight instead of blocking the UI thread. Ready
requests are collected in submission order. The canvas releases completed
readbacks from cancelled, rejected, and superseded frames without processing
their pixels. Only the newest frame eligible for display is staged. For that
frame, the host normalizes row orientation, R8 expands to opaque grayscale,
BGRA8 is swizzled, and source alpha is normalized to the canonical
straight-alpha surface.

Before copying a frame, the canvas checks combined copy and readback work,
readback bytes, and the remaining GPU view capacity. A budget failure
raises `GpuHostError` without copying or queuing a readback; the caller can
retry in a later frame.

An obsolete queued readback can be withdrawn with
`gpuCanvas.cancelGpuCanvasFrame(gpuCanvas.queuedFrameNumber())` before it is
collected. The frame number identifies one pending request; cancellation does
not free its destination buffer while the backend may still write to it. A
cancelled request continues to occupy a ring slot until collection observes
completion, then counts as completed without replacing the visible pixels.
Other ready frames in the same collection may still publish. A frame already
collected or cancelled returns `false`.

Closing a canvas with current pending work returns `false`; callers collect the
work and retry. Device loss invalidates the GPU generation, permits stale
canvas teardown without touching invalid resources, and requires recreation
after host restoration. The bridge owns no implicit finalizer and therefore
keeps GPU lifetime explicit under both ARC and ORC.

This path copies completed GPU pixels through CPU memory. It remains the
portability and testing baseline. `GpuDisplaySurface` now negotiates a direct
same-device path and this readback path behind the same upper Canvas, layout,
and component contract. See [GPU Display Surfaces](gpu-direct-surfaces.md).

## Optional bgfx Adapter

The bgfx adapter is compiled only with `-d:cbssGpuBgfx` and imports the separate
[`bgfxim`](https://github.com/puffball1567/bgfxim) package. The application must
also provide a compatible bgfx/bx/bimg native runtime and target-specific
renderer libraries.

```nim
import clay_board_style_system

let backend = newBgfxBackend()
let host = openGpuHost(
  backend,
  ghoOwned,
  GpuHostConfig(
    width: 1280,
    height: 720,
    presentation: true
  )
)

defer:
  host.close()
```

For a native window, fill `BgfxHostOptions.platformData` before opening the
host. The portable, platform-tagged `BgfxNativeWindowHandles` conversion
validates X11, Wayland, Win32, and Cocoa handle requirements without exposing
platform header types. The SDL3 backend additionally provides
`bgfxPlatformDataFromSdl3Window()`; it selects the active SDL video driver and
reads the matching native properties instead of relying on probe order.
Exactly one component owns presentation for that window. The SDL high-level
renderer and bgfx must not independently present to the same window.

An application that lends its bgfx runtime can set
`BgfxHostOptions.resizeBorrowed` to handle calls to `resizeGpuHost`. The
callback receives the requested width, height, and host reset flags. It uses
the application's current swap-chain descriptor and returns `gbsOk` once the
resize is accepted. CBSS then records the new viewport. Without a callback,
resizing a borrowed bgfx host reports an unsupported operation.

```nim
import clay_board_style_system/backends/bgfx/adapter
import clay_board_style_system/backends/bgfx/sdl3_platform_data

var options = defaultBgfxHostOptions()
options.platformData = bgfxPlatformDataFromSdl3Window(sdlWindow)
let host = openGpuHost(newBgfxBackend(options), ghoOwned, config)
```

`defaultBgfxHostOptions()` leaves the bgfx capability mask unrestricted, which
matches `bgfx_init_ctor` semantics. Set `options.capabilities` explicitly only
when the application intends to disable selected optional capabilities.

The SDL3 helper is available on platforms configured by the CBSS SDL backend;
the current production configuration is Linux x86_64. The portable tagged-handle
conversion is exercised by the bgfxim contract on Linux, Windows, and macOS so
future SDL backend ports retain one platform-data contract.

The current adapter covers initialization or borrowed attachment, capability
reporting, frame completion, resize, mapped static/dynamic Texture, Buffer, RenderTarget,
Shader, Uniform, Sampler, Graphics/Compute Pipeline creation, bounded
graphics/compute submission with sampled textures, storage images, and storage
buffers, checked partial Texture updates, typed texture and storage-buffer
copies, asynchronous texture and storage-buffer readback, and deterministic teardown
under both ARC and ORC. Its
maintained NOOP integration also executes real bgfx static and dynamic buffers,
aligned partial buffer and Texture updates, texture blit/readback, framebuffer,
uniform,
encoder, view, frame, and destruction calls inside a CBSS-owned host. The
portable API-159 adapter contract additionally executes storage-buffer copy and
readback calls against the pinned headers and verifies their exact ranges. It
checks that readbacks stay pending until the attached runtime advances its
frame counter, including across a wrap to zero after reattachment. It
also verifies mapped formats, vertex layouts, index width,
initial data, labels, updates, offscreen target flags, shader bytecode copies,
program creation, dependency-safe destruction, graphics submission, compute
dispatch, and ordered teardown through deterministic C fixtures.
The Linux `bgfx_host_demo` additionally opens an SDL3 native window, initializes
the OpenGL renderer, uploads a changing dynamic vertex buffer, submits indexed
graphics, presents through `GpuHost`, and follows window resize. Run it with
compatible source checkouts:

```sh
CBSS_BGFXIM_PATH=../nim-bindings/bgfxim \
CBSS_BGFX_PATH=/path/to/bgfx \
CBSS_BX_PATH=/path/to/bx \
CBSS_BIMG_PATH=/path/to/bimg \
nimble runBgfxHostDemo
```

The backend-neutral direct Texture/RenderTarget contract, bounded frame
retention, capability negotiation, asynchronous readback fallback, and standard
same-host presentation draw are implemented. The bgfx adapter keeps direct
presentation disabled by default.
An already-qualified presentation owner can declare its exact Texture,
RenderTarget, compute-output, format, alpha-mode, buffer, and dimension
capabilities through
`newQualifiedBgfxDirectPresentationProfile()`. It can use the standard
`newGpuHostDirectCompositor()` path or connect a callback-scoped typed texture
adapter with `newBgfxDirectCompositeAdapter()`. This opt-in does
not replace visible real-renderer qualification and does not claim that the SDL
high-level renderer can import arbitrary bgfx resources. Each callback receives
the active target kind, bounds, clip and mask requirements, and pixel scale, so
unsupported SDL offscreen targets fail closed rather than being redirected to
the window. Typed compositor capabilities perform that check before acquiring a
published frame, then validate the acquired frame's provider, resource kind,
format, alpha mode, and dimensions before resolving its scoped bgfx handle.
The bgfx helper requires exact source-kind, format, alpha-mode, and dimension
coverage of the qualified host profile, so direct-path negotiation cannot
over-advertise the installed compositor. Surface construction checks those
same axes before retaining resources and may select the asynchronous readback
fallback when direct presentation is incompatible. The standard compositor
submits a retained source Texture or RenderTarget color attachment from its
producer namespace through a compositor-owned sampler and pipeline in the
active host frame. It provides portable shader source, opacity/alpha uniforms,
rectangular viewport/UV clipping, and a separate bounded antialiased pipeline
for nested rounded clips without a CPU readback. A GPU-native renderer may also
provide a live compositor-owned CBSS `RenderTarget` for direct offscreen
composition. On Linux EGL/OpenGL, the opt-in SDL layer compositor imports
compatible SDL textures as typed targets in a shared context. Other SDL
targets can use the readback fallback. The owned bgfx adapter recreates its
runtime after a reported device loss before namespace restoration and
failed-owner rollback. A borrowed runtime is recreated by its owner.

Direct Surface negotiation exposes typed limitation reasons for unavailable
hosts, unsupported presentation paths, formats, alpha modes, buffer counts,
width and height limits, general texture limits, and compute output. These are
fixed enum values rather than backend diagnostic strings and are also returned
by `gpuDisplaySurfaceCapabilities()` when readback fallback remains viable.

The NOOP fixture validates that native resource calls coexist with host
ownership and budget accounting. Because the NOOP renderer does not advertise
portable blit or readback capabilities, public transfer calls fail closed
there. Deterministic C fixtures advertise those capabilities and cover the
complete typed copy/readback path under ARC and ORC. Linux Mesa OpenGL CI
and recorded AMD Renoir runs cover visible rendering. Recovery after an
actual driver loss, sustained GPU-memory pressure, and additional drivers
remain open in the [GPU surface test matrix](gpu-surface-test-matrix.md).
