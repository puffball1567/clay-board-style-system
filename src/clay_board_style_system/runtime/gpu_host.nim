import std/[algorithm, atomics, hashes, math, tables]

const
  gpuHostApiVersion* = 21'u32
  maxGpuInstanceVec4Count* = 5'u8
  maxGpuInstancesPerDraw* = 65_536'u32
  maxGpuNamespaceNameBytes* = 128
  maxGpuResourceLabelBytes* = 128
  maxGpuViewCount* = 256'u16
  maxGpuUniformBindings* = 32
  maxGpuTextureBindings* = 16
  maxGpuStorageImageBindings* = 16
  maxGpuStorageBufferBindings* = 16
  maxGpuPendingReadbacksPerNamespace* = 8

type
  GpuHostError* = object of CatchableError

  GpuProviderKind* = enum
    gpkCustom,
    gpkBgfx

  GpuHostOwnership* = enum
    ghoOwned,
    ghoBorrowed

  GpuHostState* = enum
    ghsOpening,
    ghsReady,
    ghsDeviceLost,
    ghsClosed

  GpuBackendStatus* = enum
    gbsOk,
    gbsUnavailable,
    gbsUnsupported,
    gbsInvalidConfiguration,
    gbsDeviceLost,
    gbsFailed

  GpuResourceKind* = enum
    grkBuffer,
    grkTexture,
    grkRenderTarget,
    grkSampler,
    grkUniform,
    grkShader,
    grkPipeline

  GpuTextureFormat* = enum
    gtfR8,
    gtfRgba8,
    gtfBgra8,
    gtfR16F,
    gtfR32F,
    gtfRg16F,
    gtfRg32F,
    gtfRgba16F,
    gtfRgba32F

  GpuTextureUsage* = enum
    gtuSampled,
    gtuRenderTarget,
    gtuStorage,
    gtuBlitSource,
    gtuBlitDestination,
    gtuReadback

  GpuTextureAccess* = enum
    gtaStatic,
    gtaDynamic

  GpuAlphaMode* = enum
    gcamStraight,
    gcamPremultiplied,
    gcamOpaque

  GpuBufferRole* = enum
    gbrVertex,
    gbrIndex,
    gbrStorage

  GpuStorageBufferFormat* = enum
    gsbfInt32,
    gsbfUint32,
    gsbfFloat32,
    gsbfInt32x2,
    gsbfUint32x2,
    gsbfFloat32x2,
    gsbfInt32x4,
    gsbfUint32x4,
    gsbfFloat32x4

  GpuBufferAccess* = enum
    gbaStatic,
    gbaDynamic

  GpuIndexFormat* = enum
    gifUint16,
    gifUint32

  GpuVertexSemantic* = enum
    gvsPosition,
    gvsNormal,
    gvsTangent,
    gvsBitangent,
    gvsColor0,
    gvsColor1,
    gvsColor2,
    gvsColor3,
    gvsIndices,
    gvsWeight,
    gvsTexCoord0,
    gvsTexCoord1,
    gvsTexCoord2,
    gvsTexCoord3,
    gvsTexCoord4,
    gvsTexCoord5,
    gvsTexCoord6,
    gvsTexCoord7

  GpuVertexComponentType* = enum
    gvctUint8,
    gvctInt16,
    gvctHalf,
    gvctFloat

  GpuShaderStage* = enum
    gssVertex,
    gssFragment,
    gssCompute

  GpuUniformType* = enum
    gutVec4,
    gutMat3,
    gutMat4

  GpuSamplerAddressMode* = enum
    gsamRepeat,
    gsamMirror,
    gsamClamp,
    gsamBorder

  GpuSamplerFilter* = enum
    gsfLinear,
    gsfNearest,
    gsfAnisotropic

  GpuStorageAccess* = enum
    gsaRead,
    gsaWrite,
    gsaReadWrite

  GpuPipelineKind* = enum
    gplkGraphics,
    gplkCompute

  GpuPrimitiveTopology* = enum
    gptTriangleList,
    gptTriangleStrip,
    gptLineList,
    gptLineStrip,
    gptPointList

  GpuCullMode* = enum
    gcmNone,
    gcmFront,
    gcmBack

  GpuFrontFace* = enum
    gffClockwise,
    gffCounterClockwise

  GpuBlendFactor* = enum
    gbfZero,
    gbfOne,
    gbfSourceColor,
    gbfOneMinusSourceColor,
    gbfDestinationColor,
    gbfOneMinusDestinationColor,
    gbfSourceAlpha,
    gbfOneMinusSourceAlpha,
    gbfDestinationAlpha,
    gbfOneMinusDestinationAlpha

  GpuBlendOperation* = enum
    gboAdd,
    gboSubtract,
    gboReverseSubtract,
    gboMinimum,
    gboMaximum

  GpuColorChannel* = enum
    gccRed,
    gccGreen,
    gccBlue,
    gccAlpha

  GpuVertexAttribute* = object
    semantic*: GpuVertexSemantic
    components*: uint8
    componentType*: GpuVertexComponentType
    normalized*: bool
    asInteger*: bool

  GpuNamespaceId* = distinct uint64
    ## Opaque identifier unique across GPU hosts in this process.
  GpuResourceId* = distinct uint64
  GpuReadbackId* = distinct uint64
  GpuBackendResourceId* = distinct uint64

  GpuTextureDescriptor* = object
    width*, height*: uint32
    format*: GpuTextureFormat
    usage*: set[GpuTextureUsage]
    access*: GpuTextureAccess
    label*: string

  GpuTextureUpdateRegion* = object
    x*, y*: uint32
    width*, height*: uint32

  GpuBufferDescriptor* = object
    byteSize*: uint64
    role*: GpuBufferRole
    access*: GpuBufferAccess
    indexFormat*: GpuIndexFormat
    vertexLayout*: seq[GpuVertexAttribute]
    storageFormat*: GpuStorageBufferFormat
    storageAccess*: GpuStorageAccess
    label*: string

  GpuRenderTargetDescriptor* = object
    width*, height*: uint32
    format*: GpuTextureFormat
    usage*: set[GpuTextureUsage]
    label*: string

  GpuShaderDescriptor* = object
    stage*: GpuShaderStage
    label*: string

  GpuShaderStorageBufferLayout* = object
    stage*: uint8
    format*: GpuStorageBufferFormat
    access*: GpuStorageAccess

  GpuShaderStorageImageLayout* = object
    stage*: uint8
    format*: GpuTextureFormat
    access*: GpuStorageAccess

  GpuBindingNameId* = distinct uint64

  GpuShaderUniformLayout* = object
    nameId*: GpuBindingNameId
    uniformType*: GpuUniformType
    arrayLength*: uint16

  GpuShaderBindingLayout* = object
    ## `known` distinguishes a typed shader with no declared resources from
    ## raw bytecode whose resource contract cannot be inspected by CBSS.
    known*: bool
    uniforms*: seq[GpuShaderUniformLayout]
    storageBuffers*: seq[GpuShaderStorageBufferLayout]
    storageImages*: seq[GpuShaderStorageImageLayout]

  GpuUniformDescriptor* = object
    name*: string
    uniformType*: GpuUniformType
    arrayLength*: uint16
    label*: string

  GpuSamplerDescriptor* = object
    name*: string
    addressU*, addressV*, addressW*: GpuSamplerAddressMode
    minFilter*, magFilter*, mipFilter*: GpuSamplerFilter
    borderColorIndex*: uint8
    label*: string

  GpuBlendState* = object
    enabled*: bool
    sourceColor*, destinationColor*: GpuBlendFactor
    colorOperation*: GpuBlendOperation
    sourceAlpha*, destinationAlpha*: GpuBlendFactor
    alphaOperation*: GpuBlendOperation
    writeMask*: set[GpuColorChannel]

  GpuGraphicsPipelineDescriptor* = object
    instanceDataVec4Count*: uint8
    vertexShader*, fragmentShader*: GpuResourceHandle
    vertexLayout*: seq[GpuVertexAttribute]
    colorFormat*: GpuTextureFormat
    topology*: GpuPrimitiveTopology
    cullMode*: GpuCullMode
    frontFace*: GpuFrontFace
    blend*: GpuBlendState
    label*: string

  GpuComputePipelineDescriptor* = object
    computeShader*: GpuResourceHandle
    label*: string

  GpuViewport* = object
    x*, y*: uint32
    width*, height*: uint32

  GpuClearColor* = object
    red*, green*, blue*, alpha*: float32

  GpuGraphicsPassDescriptor* = object
    viewport*: GpuViewport
    scissorEnabled*: bool
    scissor*: GpuViewport
    clearColorEnabled*: bool
    clearColor*: GpuClearColor
    renderTarget*: GpuResourceHandle

  GpuUniformBinding* = object
    uniform*: GpuResourceHandle
    values*: seq[float32]

  GpuTextureBinding* = object
    stage*: uint8
    sampler*: GpuResourceHandle
    texture*: GpuResourceHandle

  GpuPresentationTextureBinding* = object
    ## A sampled texture retained by a presentation surface. The sampler stays
    ## in the compositor namespace; only the immutable source texture may come
    ## from another namespace on the same GpuHost generation.
    stage*: uint8
    sampler*: GpuResourceHandle
    texture*: GpuResourceHandle

  GpuStorageImageBinding* = object
    stage*: uint8
    texture*: GpuResourceHandle
    access*: GpuStorageAccess
    mip*: uint8

  GpuStorageBufferBinding* = object
    stage*: uint8
    buffer*: GpuResourceHandle
    access*: GpuStorageAccess

  GpuBindingSet* = object
    uniforms*: seq[GpuUniformBinding]
    textures*: seq[GpuTextureBinding]
    storageImages*: seq[GpuStorageImageBinding]
    storageBuffers*: seq[GpuStorageBufferBinding]

  GpuInstanceBinding* = object
    buffer*: GpuResourceHandle
    firstInstance*, instanceCount*: uint32

  GpuDrawCommand* = object
    instances*: GpuInstanceBinding
    pipeline*: GpuResourceHandle
    vertexBuffer*: GpuResourceHandle
    firstVertex*, vertexCount*: uint32
    indexBuffer*: GpuResourceHandle
    firstIndex*, indexCount*: uint32
    depth*: uint32
    bindings*: GpuBindingSet

  GpuComputeCommand* = object
    pipeline*: GpuResourceHandle
    groupsX*, groupsY*, groupsZ*: uint32
    bindings*: GpuBindingSet

  GpuTextureCopyRegion* = object
    sourceX*, sourceY*: uint32
    destinationX*, destinationY*: uint32
    width*, height*: uint32

  GpuBufferCopyRegion* = object
    sourceOffsetBytes*, destinationOffsetBytes*: uint64
    byteCount*: uint64

  GpuReadbackState* = enum
    grsInvalid,
    grsPending,
    grsReady

  GpuReadbackHandle* = object
    namespace*: GpuNamespaceId
    readback*: GpuReadbackId
    generation*: uint64

  GpuReadbackData* = object
    ## Texture rows are always stored from top to bottom, independently of the
    ## backend's framebuffer origin. `rowStride` remains explicit because a
    ## future backend may return padded rows.
    width*, height*: uint32
    format*: GpuTextureFormat
    rowStride*: uint32
    pixels*: seq[byte]

  GpuBufferReadbackData* = object
    offsetBytes*: uint64
    bytes*: seq[byte]

  GpuBackendUniformBinding* = object
    resource*: GpuBackendResourceId
    nameId*: GpuBindingNameId
    descriptor*: GpuUniformDescriptor
    values*: seq[float32]

  GpuBackendTextureBinding* = object
    stage*: uint8
    sampler*, texture*: GpuBackendResourceId
    samplerDescriptor*: GpuSamplerDescriptor

  GpuBackendStorageImageBinding* = object
    stage*: uint8
    texture*: GpuBackendResourceId
    format*: GpuTextureFormat
    access*: GpuStorageAccess
    mip*: uint8

  GpuBackendStorageBufferBinding* = object
    stage*: uint8
    buffer*: GpuBackendResourceId
    descriptor*: GpuBufferDescriptor
    access*: GpuStorageAccess

  GpuBackendInstanceBinding* = object
    buffer*: GpuBackendResourceId
    descriptor*: GpuBufferDescriptor
    firstInstance*, instanceCount*: uint32

  GpuBackendBindingSet* = object
    instances*: GpuBackendInstanceBinding
    uniforms*: seq[GpuBackendUniformBinding]
    textures*: seq[GpuBackendTextureBinding]
    storageImages*: seq[GpuBackendStorageImageBinding]
    storageBuffers*: seq[GpuBackendStorageBufferBinding]

  GpuHostConfig* = object
    width*, height*: uint32
    resetFlags*: uint32
    presentation*: bool
    viewIdBase*, viewIdCount*: uint16

  GpuBackendInfo* = object
    rendererName*: string
    computeSupported*: bool
    instancingSupported*: bool
    textureCopySupported*: bool
    textureReadbackSupported*: bool
    bufferCopySupported*: bool
    bufferReadbackSupported*: bool
    directTexturePresentationSupported*: bool
    directRenderTargetPresentationSupported*: bool
    directComputeOutputPresentationSupported*: bool
    directPresentationFormats*: set[GpuTextureFormat]
    directPresentationAlphaModes*: set[GpuAlphaMode]
    maxDirectPresentationBuffers*: uint8
    maxDirectPresentationWidth*, maxDirectPresentationHeight*: uint32
    homogeneousDepth*: bool
    originBottomLeft*: bool
    maxTextureSize*: uint32

  GpuPresentableResourceInfo* = object
    kind*: GpuResourceKind
    backendResource*: GpuBackendResourceId
    width*, height*: uint32
    format*: GpuTextureFormat
    usage*: set[GpuTextureUsage]
    ## True when the resource's first physical row represents its logical
    ## bottom edge. Standard compositors use this without exposing a backend
    ## handle or coordinate-system branch to application code.
    rowsBottomUp*: bool

  GpuResourceBudget* = object
    persistentBytes*: uint64
    transientBytesPerFrame*: uint64
    readbackBytesPerFrame*: uint64
    workUnitsPerFrame*: uint32
    maxResources*: uint32

  GpuResourceUsage* = object
    persistentBytes*: uint64
    transientBytes*: uint64
    readbackBytes*: uint64
    workUnits*: uint32
    resourceCount*: uint32

  GpuResourceHandle* = object
    namespace*: GpuNamespaceId
    resource*: GpuResourceId
    generation*: uint64
    kind*: GpuResourceKind

  GpuFrameToken* = object
    number*: uint64
    generation*: uint64
    submission: GpuFrameSubmission

  # A token can keep its issuing identity alive without retaining the host.
  GpuFrameOwner = ref object

  GpuFrameSubmissionState* = enum
    gfssPending,
    gfssAccepted,
    gfssRejected

  GpuFrameSubmission* = ref object
    owner: GpuFrameOwner
    number, generation: uint64
    stateValue: GpuFrameSubmissionState

  GpuNamespaceRestoreStatus* = enum
    gnrsSkipped,
    gnrsRestored,
    gnrsFailed

  GpuNamespaceRestoreResult* = object
    namespace*: GpuNamespaceId
    name*: string
    status*: GpuNamespaceRestoreStatus

  GpuRestoreReport* = object
    previousGeneration*, generation*: uint64
    namespaces*: seq[GpuNamespaceRestoreResult]

  GpuNamespaceRestoreProc* = proc(
    host: GpuHost;
    namespace: GpuNamespaceId;
    previousGeneration, generation: uint64
  ): GpuNamespaceRestoreStatus {.closure, raises: [].}

  GpuBackendContext* = ref object of RootObj
    ## One live host owns the context's open and close callbacks.
    attachedToHost: Atomic[bool]

  GpuBackendRenderTargetSource* = ref object of RootObj
    ## Backend-specific description of externally owned image storage.
    rowsTopDown*: bool
      ## Overrides the backend's native framebuffer row order when true.

  GpuBackendOpenProc* = proc(
    context: GpuBackendContext;
    config: GpuHostConfig;
    info: var GpuBackendInfo
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendFrameProc* = proc(
    context: GpuBackendContext;
    frameNumber: uint64
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendResizeProc* = proc(
    context: GpuBackendContext;
    width, height: uint32;
    resetFlags: uint32
  ): GpuBackendStatus {.nimcall, raises: [].}

  ## Successful restoration ends all pending writes from the previous device.
  GpuBackendRestoreProc* = proc(
    context: GpuBackendContext;
    info: var GpuBackendInfo
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendCloseProc* = proc(
    context: GpuBackendContext
  ) {.nimcall, raises: [].}

  GpuBackendCreateTextureProc* = proc(
    context: GpuBackendContext;
    descriptor: GpuTextureDescriptor;
    initialData: seq[byte];
    resource: var GpuBackendResourceId
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendUpdateTextureProc* = proc(
    context: GpuBackendContext;
    resource: GpuBackendResourceId;
    descriptor: GpuTextureDescriptor;
    region: GpuTextureUpdateRegion;
    rowStride: uint32;
    data: openArray[byte]
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendCreateBufferProc* = proc(
    context: GpuBackendContext;
    descriptor: GpuBufferDescriptor;
    initialData: seq[byte];
    resource: var GpuBackendResourceId
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendUpdateBufferProc* = proc(
    context: GpuBackendContext;
    resource: GpuBackendResourceId;
    descriptor: GpuBufferDescriptor;
    offsetBytes: uint64;
    data: openArray[byte]
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendCreateRenderTargetProc* = proc(
    context: GpuBackendContext;
    descriptor: GpuRenderTargetDescriptor;
    resource: var GpuBackendResourceId
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendImportRenderTargetProc* = proc(
    context: GpuBackendContext;
    descriptor: GpuRenderTargetDescriptor;
    source: GpuBackendRenderTargetSource;
    resource: var GpuBackendResourceId
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendCreateShaderProc* = proc(
    context: GpuBackendContext;
    descriptor: GpuShaderDescriptor;
    bytecode: seq[byte];
    resource: var GpuBackendResourceId
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendCreateUniformProc* = proc(
    context: GpuBackendContext;
    descriptor: GpuUniformDescriptor;
    resource: var GpuBackendResourceId
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendCreateSamplerProc* = proc(
    context: GpuBackendContext;
    descriptor: GpuSamplerDescriptor;
    resource: var GpuBackendResourceId
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendCreateGraphicsPipelineProc* = proc(
    context: GpuBackendContext;
    descriptor: GpuGraphicsPipelineDescriptor;
    vertexShader, fragmentShader: GpuBackendResourceId;
    resource: var GpuBackendResourceId
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendCreateComputePipelineProc* = proc(
    context: GpuBackendContext;
    descriptor: GpuComputePipelineDescriptor;
    computeShader: GpuBackendResourceId;
    resource: var GpuBackendResourceId
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendBeginGraphicsPassProc* = proc(
    context: GpuBackendContext;
    viewId: uint16;
    pass: GpuGraphicsPassDescriptor;
    renderTarget: GpuBackendResourceId
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendTouchGraphicsPassProc* = proc(
    context: GpuBackendContext;
    viewId: uint16
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendSubmitDrawProc* = proc(
    context: GpuBackendContext;
    viewId: uint16;
    pipeline, vertexBuffer, indexBuffer: GpuBackendResourceId;
    pipelineDescriptor: GpuGraphicsPipelineDescriptor;
    vertexDescriptor, indexDescriptor: GpuBufferDescriptor;
    bindings: GpuBackendBindingSet;
    command: GpuDrawCommand
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendDispatchProc* = proc(
    context: GpuBackendContext;
    viewId: uint16;
    pipeline: GpuBackendResourceId;
    bindings: GpuBackendBindingSet;
    command: GpuComputeCommand
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendCopyTextureProc* = proc(
    context: GpuBackendContext;
    viewId: uint16;
    source: GpuBackendResourceId;
    sourceKind: GpuResourceKind;
    destination: GpuBackendResourceId;
    region: GpuTextureCopyRegion
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendCopyBufferProc* = proc(
    context: GpuBackendContext;
    viewId: uint16;
    source, destination: GpuBackendResourceId;
    region: GpuBufferCopyRegion
  ): GpuBackendStatus {.nimcall, raises: [].}

  ## A successful request may retain its destination until polling reports
  ## ready, the backend reports device loss, or shutdown or restoration ends
  ## the old device's queued work.
  ## Failed requests must not retain destination.
  GpuBackendRequestReadbackProc* = proc(
    context: GpuBackendContext;
    texture: GpuBackendResourceId;
    descriptor: GpuTextureDescriptor;
    destination: pointer;
    destinationBytes: uint64;
    completionToken: var uint64
  ): GpuBackendStatus {.nimcall, raises: [].}

  ## Uses the same retained-destination lifetime as texture readback.
  GpuBackendRequestBufferReadbackProc* = proc(
    context: GpuBackendContext;
    buffer: GpuBackendResourceId;
    descriptor: GpuBufferDescriptor;
    offsetBytes: uint64;
    destination: pointer;
    destinationBytes: uint64;
    completionToken: var uint64
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendPollReadbackProc* = proc(
    context: GpuBackendContext;
    completionToken: uint64;
    ready: var bool
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendDestroyResourceProc* = proc(
    context: GpuBackendContext;
    resource: GpuBackendResourceId;
    kind: GpuResourceKind
  ) {.nimcall, raises: [].}

  GpuBackendResolvePresentationTextureProc* = proc(
    context: GpuBackendContext;
    resource: GpuBackendResourceId;
    kind: GpuResourceKind;
    texture: var GpuBackendResourceId
  ): GpuBackendStatus {.nimcall, raises: [].}

  GpuBackendVTable* = object
    apiVersion*: uint32
    provider*: GpuProviderKind
    context*: GpuBackendContext
    openOwned*: GpuBackendOpenProc
    attachBorrowed*: GpuBackendOpenProc
    beginFrame*: GpuBackendFrameProc
    endFrame*: GpuBackendFrameProc
    resize*: GpuBackendResizeProc
    restore*: GpuBackendRestoreProc
    createTexture*: GpuBackendCreateTextureProc
    updateTexture*: GpuBackendUpdateTextureProc
    createBuffer*: GpuBackendCreateBufferProc
    updateBuffer*: GpuBackendUpdateBufferProc
    createRenderTarget*: GpuBackendCreateRenderTargetProc
    importRenderTarget*: GpuBackendImportRenderTargetProc
    createShader*: GpuBackendCreateShaderProc
    createUniform*: GpuBackendCreateUniformProc
    createSampler*: GpuBackendCreateSamplerProc
    createGraphicsPipeline*: GpuBackendCreateGraphicsPipelineProc
    createComputePipeline*: GpuBackendCreateComputePipelineProc
    beginGraphicsPass*: GpuBackendBeginGraphicsPassProc
    touchGraphicsPass*: GpuBackendTouchGraphicsPassProc
    submitDraw*: GpuBackendSubmitDrawProc
    dispatch*: GpuBackendDispatchProc
    copyTexture*: GpuBackendCopyTextureProc
    copyBuffer*: GpuBackendCopyBufferProc
    requestReadback*: GpuBackendRequestReadbackProc
    requestBufferReadback*: GpuBackendRequestBufferReadbackProc
    pollReadback*: GpuBackendPollReadbackProc
    resolvePresentationTexture*: GpuBackendResolvePresentationTextureProc
    destroyResource*: GpuBackendDestroyResourceProc
    closeOwned*: GpuBackendCloseProc
    detachBorrowed*: GpuBackendCloseProc

  GpuResourceEntry = object
    kind: GpuResourceKind
    bytes: uint64
    generation: uint64
    backendResource: GpuBackendResourceId
    bufferDescriptor: GpuBufferDescriptor
    textureDescriptor: GpuTextureDescriptor
    renderTargetDescriptor: GpuRenderTargetDescriptor
    shaderDescriptor: GpuShaderDescriptor
    shaderBindingLayout: GpuShaderBindingLayout
    uniformDescriptor: GpuUniformDescriptor
    uniformNameId: GpuBindingNameId
    samplerDescriptor: GpuSamplerDescriptor
    graphicsPipelineDescriptor: GpuGraphicsPipelineDescriptor
    computePipelineDescriptor: GpuComputePipelineDescriptor
    pipelineKind: GpuPipelineKind
    rowsBottomUp: bool
    dependencies: seq[GpuResourceId]
    dependentCount: uint32
    presentationRetainCount: uint32

  GpuResolvedDrawCommand = object
    pipeline, vertexBuffer, indexBuffer: GpuBackendResourceId
    pipelineDescriptor: GpuGraphicsPipelineDescriptor
    vertexDescriptor, indexDescriptor: GpuBufferDescriptor
    bindings: GpuBackendBindingSet

  GpuResolvedComputeCommand = object
    pipeline: GpuBackendResourceId
    bindings: GpuBackendBindingSet

  # Backends retain data addresses until polling completes, so table and
  # namespace value copies must retain one stable allocation.
  GpuReadbackEntry = ref object
    generation: uint64
    resource: GpuResourceId
    kind: GpuResourceKind
    textureDescriptor: GpuTextureDescriptor
    bufferOffsetBytes: uint64
    completionToken: uint64
    data: seq[byte]
    rowsBottomUp: bool
    ready: bool

  GpuNamespaceEntry = object
    name: string
    budget: GpuResourceBudget
    restore: GpuNamespaceRestoreProc
    usage: GpuResourceUsage
    nextResourceId: uint64
    nextReadbackId: uint64
    resources: Table[GpuResourceId, GpuResourceEntry]
    readbacks: Table[GpuReadbackId, GpuReadbackEntry]

  GpuHost* = ref object
    backend: GpuBackendVTable
    ownershipValue: GpuHostOwnership
    stateValue: GpuHostState
    configValue: GpuHostConfig
    persistentByteLimit: uint64
    infoValue: GpuBackendInfo
    generationValue: uint64
    frameNumber: uint64
    frameOwner: GpuFrameOwner
    activeFrame: bool
    activeSubmission: GpuFrameSubmission
    nextViewOffset: uint16
    namespaces: Table[GpuNamespaceId, GpuNamespaceEntry]
    lostReadbacks: seq[GpuReadbackEntry]
    restorationActive: bool
    restoringNamespace: GpuNamespaceId

var lastGpuNamespaceId: Atomic[uint64]

proc `==`*(a, b: GpuNamespaceId): bool {.borrow.}
proc hash*(id: GpuNamespaceId): Hash {.borrow.}
proc `==`*(a, b: GpuResourceId): bool {.borrow.}
proc hash*(id: GpuResourceId): Hash {.borrow.}
proc `==`*(a, b: GpuReadbackId): bool {.borrow.}
proc hash*(id: GpuReadbackId): Hash {.borrow.}
proc `==`*(a, b: GpuBindingNameId): bool {.borrow.}
proc hash*(id: GpuBindingNameId): Hash {.borrow.}

proc namespaceIdValue*(id: GpuNamespaceId): uint64 {.inline.} = uint64(id)
proc resourceIdValue*(id: GpuResourceId): uint64 {.inline.} = uint64(id)
proc readbackIdValue*(id: GpuReadbackId): uint64 {.inline.} = uint64(id)
proc bindingNameIdValue*(id: GpuBindingNameId): uint64 {.inline.} = uint64(id)
proc backendResourceIdValue*(id: GpuBackendResourceId): uint64 {.inline.} =
  uint64(id)

proc gpuBindingNameId*(name: string): GpuBindingNameId =
  ## Stable FNV-1a identity is derived at the authoring/resource boundary so
  ## frame-time binding validation never depends on string comparison.
  var value = 14_695_981_039_346_656_037'u64
  for character in name:
    value = (value xor uint64(uint8(character))) * 1_099_511_628_211'u64
  GpuBindingNameId(value)

proc opaqueGpuBlendState*(): GpuBlendState =
  GpuBlendState(writeMask: {gccRed, gccGreen, gccBlue, gccAlpha})

proc alphaGpuBlendState*(): GpuBlendState =
  GpuBlendState(
    enabled: true,
    sourceColor: gbfSourceAlpha,
    destinationColor: gbfOneMinusSourceAlpha,
    colorOperation: gboAdd,
    sourceAlpha: gbfOne,
    destinationAlpha: gbfOneMinusSourceAlpha,
    alphaOperation: gboAdd,
    writeMask: {gccRed, gccGreen, gccBlue, gccAlpha}
  )

proc premultipliedAlphaGpuBlendState*(): GpuBlendState =
  GpuBlendState(
    enabled: true,
    sourceColor: gbfOne,
    destinationColor: gbfOneMinusSourceAlpha,
    colorOperation: gboAdd,
    sourceAlpha: gbfOne,
    destinationAlpha: gbfOneMinusSourceAlpha,
    alphaOperation: gboAdd,
    writeMask: {gccRed, gccGreen, gccBlue, gccAlpha}
  )

proc statusMessage(status: GpuBackendStatus): string =
  case status
  of gbsOk: "ok"
  of gbsUnavailable: "GPU backend is unavailable"
  of gbsUnsupported: "GPU operation is unsupported"
  of gbsInvalidConfiguration: "GPU configuration is invalid"
  of gbsDeviceLost: "GPU device is lost"
  of gbsFailed: "GPU backend operation failed"

proc validateBackendInfo(info: GpuBackendInfo) =
  let directSupported =
    info.directTexturePresentationSupported or
    info.directRenderTargetPresentationSupported
  if directSupported:
    if info.directPresentationFormats == {}:
      raise newException(
        GpuHostError,
        "GPU backend direct presentation requires at least one texture format"
      )
    if info.directPresentationAlphaModes == {}:
      raise newException(
        GpuHostError,
        "GPU backend direct presentation requires at least one alpha mode"
      )
    if info.maxDirectPresentationBuffers < 2:
      raise newException(
        GpuHostError,
        "GPU backend direct presentation requires at least two buffers"
      )
  elif info.directPresentationFormats != {} or
      info.directPresentationAlphaModes != {} or
      info.maxDirectPresentationBuffers != 0 or
      info.maxDirectPresentationWidth != 0 or
      info.maxDirectPresentationHeight != 0 or
      info.directComputeOutputPresentationSupported:
    raise newException(
      GpuHostError,
      "GPU backend direct presentation capabilities are inconsistent"
    )
  if info.directComputeOutputPresentationSupported and
      (not info.computeSupported or not info.directTexturePresentationSupported):
    raise newException(
      GpuHostError,
      "direct compute output presentation requires compute and texture presentation"
    )

proc requireHost(host: GpuHost) =
  if host.isNil:
    raise newException(GpuHostError, "GPU host cannot be nil")

proc raiseForStatus(status: GpuBackendStatus) =
  if status != gbsOk:
    raise newException(GpuHostError, status.statusMessage)

proc validateConfig(config: GpuHostConfig) =
  if config.presentation and (config.width == 0 or config.height == 0):
    raise newException(
      GpuHostError,
      "a presentation GPU host requires a non-zero viewport"
    )
  let viewCount =
    if config.viewIdCount == 0: maxGpuViewCount
    else: config.viewIdCount
  if uint32(config.viewIdBase) + uint32(viewCount) > uint32(maxGpuViewCount):
    raise newException(GpuHostError, "GPU view identifier range is invalid")

proc openGpuHost*(
    backend: GpuBackendVTable;
    ownership: GpuHostOwnership;
    config = GpuHostConfig();
    persistentByteLimit = 0'u64
): GpuHost =
  ## Limit the combined persistent resource bytes charged to all namespaces.
  ## Zero leaves the limit to the individual namespaces.
  var normalizedConfig = config
  if normalizedConfig.viewIdCount == 0:
    normalizedConfig.viewIdCount = maxGpuViewCount
  normalizedConfig.validateConfig()
  if backend.apiVersion != gpuHostApiVersion:
    raise newException(GpuHostError, "GPU backend API version is incompatible")
  if backend.context.isNil:
    raise newException(GpuHostError, "GPU backend context cannot be nil")

  let openProc =
    if ownership == ghoOwned: backend.openOwned
    else: backend.attachBorrowed
  if openProc.isNil:
    raise newException(GpuHostError, "GPU backend does not support this ownership mode")

  var unattached = false
  if not backend.context.attachedToHost.compareExchange(
      unattached, true, moAcquireRelease, moRelaxed):
    raise newException(GpuHostError, "GPU backend context already belongs to a host")
  defer:
    if result.isNil or result.stateValue != ghsReady:
      backend.context.attachedToHost.store(false, moRelease)

  result = GpuHost(
    backend: backend,
    ownershipValue: ownership,
    stateValue: ghsOpening,
    configValue: normalizedConfig,
    persistentByteLimit: persistentByteLimit,
    generationValue: 1'u64,
    frameOwner: GpuFrameOwner(),
    namespaces: initTable[GpuNamespaceId, GpuNamespaceEntry]()
  )

  var info: GpuBackendInfo
  let status = openProc(backend.context, normalizedConfig, info)
  if status != gbsOk:
    result.stateValue = ghsClosed
    case ownership
    of ghoOwned:
      if not backend.closeOwned.isNil:
        backend.closeOwned(backend.context)
    of ghoBorrowed:
      if not backend.detachBorrowed.isNil:
        backend.detachBorrowed(backend.context)
    raiseForStatus(status)
  try:
    info.validateBackendInfo()
  except GpuHostError:
    result.stateValue = ghsClosed
    case ownership
    of ghoOwned:
      if not backend.closeOwned.isNil:
        backend.closeOwned(backend.context)
    of ghoBorrowed:
      if not backend.detachBorrowed.isNil:
        backend.detachBorrowed(backend.context)
    raise
  result.infoValue = info
  result.stateValue = ghsReady

proc provider*(host: GpuHost): GpuProviderKind =
  host.requireHost()
  host.backend.provider

proc ownership*(host: GpuHost): GpuHostOwnership =
  host.requireHost()
  host.ownershipValue

proc state*(host: GpuHost): GpuHostState =
  host.requireHost()
  host.stateValue

proc config*(host: GpuHost): GpuHostConfig =
  host.requireHost()
  host.configValue

proc backendInfo*(host: GpuHost): GpuBackendInfo =
  host.requireHost()
  host.infoValue

proc generation*(host: GpuHost): uint64 =
  host.requireHost()
  host.generationValue

proc isReady*(host: GpuHost): bool =
  not host.isNil and host.stateValue == ghsReady

proc hasActiveGpuFrame*(host: GpuHost): bool =
  not host.isNil and host.stateValue == ghsReady and host.activeFrame

proc destroyNamespaceResources(host: GpuHost; id: GpuNamespaceId) =
  if id notin host.namespaces:
    return
  var resourceIds: seq[GpuResourceId]
  for resourceId in host.namespaces[id].resources.keys:
    resourceIds.add resourceId
  resourceIds.sort(proc(a, b: GpuResourceId): int =
    cmp(resourceIdValue(b), resourceIdValue(a)))
  if not host.backend.destroyResource.isNil:
    for resourceId in resourceIds:
      let entry = host.namespaces[id].resources[resourceId]
      if entry.backendResource.backendResourceIdValue != 0:
        host.backend.destroyResource(
          host.backend.context,
          entry.backendResource,
          entry.kind
        )

proc finishGpuFrameSubmission(host: GpuHost; state: GpuFrameSubmissionState) =
  if not host.activeSubmission.isNil:
    host.activeSubmission.stateValue = state
    host.activeSubmission = nil

proc close*(host: GpuHost) =
  if host.isNil or host.stateValue == ghsClosed:
    return
  if host.restorationActive:
    raise newException(GpuHostError, "GPU host cannot close during restoration")
  if host.stateValue == ghsReady:
    for id, namespace in host.namespaces.pairs:
      discard id
      for resourceId, resource in namespace.resources.pairs:
        discard resourceId
        if resource.presentationRetainCount != 0:
          raise newException(
            GpuHostError,
            "GPU host cannot close with presentation-retained resources"
          )
  if host.ownershipValue == ghoBorrowed:
    if host.activeFrame:
      raise newException(GpuHostError,
        "a borrowed GPU host cannot detach during an active frame")
    for id, entry in host.namespaces.pairs:
      discard id
      if entry.readbacks.len != 0:
        raise newException(
          GpuHostError,
          "a borrowed GPU host cannot detach with retained readbacks"
        )

  host.activeFrame = false
  host.finishGpuFrameSubmission(gfssRejected)
  var namespaceIds: seq[GpuNamespaceId]
  for id in host.namespaces.keys:
    namespaceIds.add id
  namespaceIds.sort(proc(a, b: GpuNamespaceId): int =
    cmp(namespaceIdValue(b), namespaceIdValue(a)))
  for id in namespaceIds:
    host.destroyNamespaceResources(id)
  case host.ownershipValue
  of ghoOwned:
    if not host.backend.closeOwned.isNil:
      host.backend.closeOwned(host.backend.context)
  of ghoBorrowed:
    if not host.backend.detachBorrowed.isNil:
      host.backend.detachBorrowed(host.backend.context)
  # Readback destinations must remain alive until the backend has drained its
  # queued work during shutdown or detach.
  host.namespaces.clear()
  host.lostReadbacks.setLen(0)
  host.stateValue = ghsClosed
  host.backend.context.attachedToHost.store(false, moRelease)

proc invalidateResources(host: GpuHost) =
  for id, entry in host.namespaces.mpairs:
    discard id
    entry.resources.clear()
    entry.readbacks.clear()
    entry.usage = GpuResourceUsage()

proc enterDeviceLost(host: GpuHost) =
  host.activeFrame = false
  host.finishGpuFrameSubmission(gfssRejected)
  host.stateValue = ghsDeviceLost
  inc host.generationValue
  if host.generationValue == 0:
    raise newException(GpuHostError, "GPU generation space exhausted")
  host.invalidateResources()

proc beginGpuFrame*(host: GpuHost): GpuFrameToken =
  host.requireHost()
  if host.stateValue != ghsReady:
    raise newException(GpuHostError, "GPU host is not ready")
  if host.restorationActive:
    raise newException(GpuHostError, "GPU frames cannot begin during restoration")
  if host.activeFrame:
    raise newException(GpuHostError, "a GPU frame is already active")

  inc host.frameNumber
  if host.frameNumber == 0:
    raise newException(GpuHostError, "GPU frame number space exhausted")
  if not host.backend.beginFrame.isNil:
    let status = host.backend.beginFrame(host.backend.context, host.frameNumber)
    if status == gbsDeviceLost:
      host.enterDeviceLost()
    raiseForStatus(status)

  for id, entry in host.namespaces.mpairs:
    discard id
    entry.usage.transientBytes = 0
    entry.usage.readbackBytes = 0
    entry.usage.workUnits = 0

  host.nextViewOffset = 0
  host.activeSubmission = GpuFrameSubmission(owner: host.frameOwner,
    number: host.frameNumber, generation: host.generationValue,
    stateValue: gfssPending)
  host.activeFrame = true
  GpuFrameToken(number: host.frameNumber, generation: host.generationValue,
    submission: host.activeSubmission)

proc gpuFrameSubmission*(host: GpuHost; token: GpuFrameToken): GpuFrameSubmission =
  ## Return the submission for an original token on its issuing host.
  let submission = token.submission
  if host.isReady() and not submission.isNil and
      submission.owner == host.frameOwner and
      token.number == submission.number and
      token.generation == submission.generation and
      submission.generation == host.generationValue:
    return submission

proc isGpuFrameKnown*(host: GpuHost; token: GpuFrameToken): bool =
  not host.gpuFrameSubmission(token).isNil

proc isGpuFrameActive*(host: GpuHost; token: GpuFrameToken): bool =
  host.hasActiveGpuFrame() and token.submission == host.activeSubmission and
    host.isGpuFrameKnown(token)

proc endGpuFrame*(host: GpuHost; token: GpuFrameToken) =
  host.requireHost()
  if not host.activeFrame:
    raise newException(GpuHostError, "no GPU frame is active")
  if not host.isGpuFrameActive(token):
    raise newException(GpuHostError, "GPU frame token is stale")

  let status =
    if host.backend.endFrame.isNil: gbsOk
    else: host.backend.endFrame(host.backend.context, host.frameNumber)
  host.activeFrame = false
  host.finishGpuFrameSubmission(
    if status == gbsOk: gfssAccepted else: gfssRejected)
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)

proc trackGpuFrameSubmission*(host: GpuHost): GpuFrameSubmission =
  ## Share the exact outcome among resources submitted in the active frame.
  if not host.hasActiveGpuFrame():
    raise newException(GpuHostError, "no GPU frame is active")
  host.activeSubmission

proc submissionState*(submission: GpuFrameSubmission): GpuFrameSubmissionState =
  if submission.isNil: gfssAccepted else: submission.stateValue

proc isGpuFrameComplete*(host: GpuHost; token: GpuFrameToken): bool =
  ## True after the backend accepts this frame, establishing ordered use on
  ## the same device without a CPU-visible fence.
  let submission = host.gpuFrameSubmission(token)
  not submission.isNil and submission.submissionState == gfssAccepted

proc resizeGpuHost*(host: GpuHost; width, height: uint32) =
  host.requireHost()
  if host.stateValue != ghsReady:
    raise newException(GpuHostError, "GPU host is not ready")
  if host.restorationActive:
    raise newException(GpuHostError, "GPU host cannot resize during restoration")
  if not host.configValue.presentation:
    raise newException(GpuHostError, "compute-only GPU hosts cannot be resized")
  if width == 0 or height == 0:
    raise newException(GpuHostError, "GPU viewport must be non-zero")
  if host.activeFrame:
    raise newException(GpuHostError, "GPU host cannot resize during a frame")
  if host.backend.resize.isNil:
    raise newException(GpuHostError, "GPU backend does not support resize")

  let status = host.backend.resize(
    host.backend.context,
    width,
    height,
    host.configValue.resetFlags
  )
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)
  host.configValue.width = width
  host.configValue.height = height

proc markGpuDeviceLost*(host: GpuHost; readbackWritesStopped: bool): bool =
  ## For a borrowed host, its owner can confirm that outstanding readback
  ## destinations are safe to release. Owned shutdown and restore drain them.
  host.requireHost()
  if host.restorationActive:
    raise newException(
      GpuHostError,
      "GPU device loss cannot be marked during restoration"
    )
  if host.stateValue != ghsReady:
    return false
  if not readbackWritesStopped:
    for namespace in host.namespaces.values:
      for readback in namespace.readbacks.values:
        if readback.ready:
          continue
        if host.ownershipValue == ghoBorrowed:
          raise newException(GpuHostError,
            "borrowed GPU host device loss requires stopped readback writes")
        host.lostReadbacks.add readback
  host.enterDeviceLost()
  true

proc markGpuDeviceLost*(host: GpuHost): bool =
  host.markGpuDeviceLost(readbackWritesStopped = false)

proc restoreGpuHostWithReport*(host: GpuHost): GpuRestoreReport =
  host.requireHost()
  if host.stateValue != ghsDeviceLost:
    raise newException(GpuHostError, "GPU host is not device-lost")
  if host.backend.restore.isNil:
    raise newException(GpuHostError, "GPU backend cannot restore the device")

  let previousGeneration = host.generationValue - 1'u64
  var restoredInfo = host.infoValue
  let status = host.backend.restore(host.backend.context, restoredInfo)
  raiseForStatus(status)
  # The backend has drained old writes even if we reject its new capabilities.
  host.lostReadbacks.setLen(0)
  restoredInfo.validateBackendInfo()
  host.infoValue = restoredInfo
  host.stateValue = ghsReady

  result = GpuRestoreReport(
    previousGeneration: previousGeneration,
    generation: host.generationValue
  )
  var namespaceIds: seq[GpuNamespaceId]
  for id in host.namespaces.keys:
    namespaceIds.add id
  namespaceIds.sort(proc(a, b: GpuNamespaceId): int =
    cmp(namespaceIdValue(a), namespaceIdValue(b)))

  host.restorationActive = true
  defer:
    host.restoringNamespace = GpuNamespaceId(0)
    host.restorationActive = false
  for id in namespaceIds:
    if host.stateValue != ghsReady:
      raise newException(GpuHostError, "GPU device was lost during restoration")
    if id notin host.namespaces:
      raise newException(GpuHostError, "GPU namespace changed during restoration")
    let name = host.namespaces[id].name
    let restore = host.namespaces[id].restore
    host.restoringNamespace = id
    let restoreStatus =
      if restore.isNil:
        gnrsSkipped
      else:
        restore(host, id, previousGeneration, host.generationValue)
    if host.stateValue != ghsReady:
      raise newException(GpuHostError, "GPU device was lost during restoration")
    if restoreStatus != gnrsRestored:
      host.destroyNamespaceResources(id)
      var entry = host.namespaces[id]
      entry.resources.clear()
      entry.readbacks.clear()
      entry.usage = GpuResourceUsage()
      host.namespaces[id] = entry
    result.namespaces.add GpuNamespaceRestoreResult(
      namespace: id,
      name: name,
      status: restoreStatus
    )
  host.restoringNamespace = GpuNamespaceId(0)

proc restoreGpuHost*(host: GpuHost) =
  discard host.restoreGpuHostWithReport()

proc allocateGpuNamespaceId(): GpuNamespaceId =
  var previous = lastGpuNamespaceId.load(moRelaxed)
  while previous < high(uint64):
    let next = previous + 1'u64
    if lastGpuNamespaceId.compareExchangeWeak(previous, next, moRelaxed, moRelaxed):
      return GpuNamespaceId(next)
  raise newException(GpuHostError, "GPU namespace identifier space exhausted")

proc createGpuNamespace*(
    host: GpuHost;
    name: string;
    budget: GpuResourceBudget
): GpuNamespaceId =
  host.requireHost()
  if host.stateValue == ghsClosed:
    raise newException(GpuHostError, "GPU host is closed")
  if host.stateValue != ghsReady:
    raise newException(GpuHostError, "GPU host is not ready")
  if host.restorationActive:
    raise newException(
      GpuHostError,
      "GPU namespaces cannot be created during restoration"
    )
  if name.len == 0 or name.len > maxGpuNamespaceNameBytes:
    raise newException(GpuHostError, "GPU namespace name length is invalid")
  for id, entry in host.namespaces.pairs:
    discard id
    if entry.name == name:
      raise newException(GpuHostError, "GPU namespace name is already registered")
  if budget.maxResources == 0:
    raise newException(GpuHostError, "GPU namespace must allow at least one resource")
  result = allocateGpuNamespaceId()
  host.namespaces[result] = GpuNamespaceEntry(
    name: name,
    budget: budget,
    nextResourceId: 1'u64,
    nextReadbackId: 1'u64,
    resources: initTable[GpuResourceId, GpuResourceEntry](),
    readbacks: initTable[GpuReadbackId, GpuReadbackEntry]()
  )

proc hasGpuNamespace*(host: GpuHost; id: GpuNamespaceId): bool =
  not host.isNil and id in host.namespaces

proc gpuNamespaceName*(host: GpuHost; id: GpuNamespaceId): string =
  host.requireHost()
  if id notin host.namespaces:
    return ""
  host.namespaces[id].name

proc gpuNamespaceUsage*(host: GpuHost; id: GpuNamespaceId): GpuResourceUsage =
  host.requireHost()
  if id notin host.namespaces:
    raise newException(GpuHostError, "unknown GPU namespace")
  host.namespaces[id].usage

proc setGpuNamespaceRestoreHandler*(
    host: GpuHost;
    id: GpuNamespaceId;
    restore: GpuNamespaceRestoreProc
) =
  host.requireHost()
  if host.stateValue == ghsClosed:
    raise newException(GpuHostError, "GPU host is closed")
  if host.restorationActive:
    raise newException(
      GpuHostError,
      "GPU restore handlers cannot change during restoration"
    )
  if id notin host.namespaces:
    raise newException(GpuHostError, "unknown GPU namespace")
  var entry = host.namespaces[id]
  entry.restore = restore
  host.namespaces[id] = entry

proc closeGpuNamespace*(host: GpuHost; id: GpuNamespaceId): bool =
  host.requireHost()
  if host.restorationActive:
    raise newException(
      GpuHostError,
      "GPU namespaces cannot close during restoration"
    )
  if id notin host.namespaces:
    return false
  if host.activeFrame:
    raise newException(
      GpuHostError,
      "GPU namespace cannot close during an active frame"
    )
  if host.namespaces[id].readbacks.len != 0:
    raise newException(
      GpuHostError,
      "GPU namespace cannot close with retained readbacks"
    )
  for resourceId, resource in host.namespaces[id].resources.pairs:
    discard resourceId
    if resource.presentationRetainCount != 0:
      raise newException(
        GpuHostError,
        "GPU namespace cannot close with presentation-retained resources"
      )
  host.destroyNamespaceResources(id)
  host.namespaces.del(id)
  true

proc fits(current, addition, limit: uint64): bool {.inline.} =
  current <= limit and addition <= limit - current

proc ensureResourceCapacity(
    entry: GpuNamespaceEntry;
    bytes: uint64
) =
  if entry.usage.resourceCount >= entry.budget.maxResources:
    raise newException(GpuHostError, "GPU namespace resource count exceeded")
  if not fits(entry.usage.persistentBytes, bytes, entry.budget.persistentBytes):
    raise newException(GpuHostError, "GPU namespace persistent budget exceeded")
  if entry.nextResourceId == 0:
    raise newException(GpuHostError, "GPU resource identifier space exhausted")

proc ensureResourceCapacity(
    host: GpuHost;
    namespace: GpuNamespaceId;
    bytes: uint64
) =
  host.namespaces[namespace].ensureResourceCapacity(bytes)
  if host.persistentByteLimit == 0 or bytes == 0:
    return
  var remaining = host.persistentByteLimit
  for entry in host.namespaces.values:
    remaining -= entry.usage.persistentBytes
  if bytes > remaining:
    raise newException(GpuHostError, "GPU host persistent budget exceeded")

proc requireNamespaceAccess(host: GpuHost; namespace: GpuNamespaceId) =
  if namespace notin host.namespaces:
    raise newException(GpuHostError, "unknown GPU namespace")
  if host.restorationActive and namespace != host.restoringNamespace:
    raise newException(
      GpuHostError,
      "GPU restoration cannot access another namespace"
    )

proc insertGpuResource(
    host: GpuHost;
    namespace: GpuNamespaceId;
    kind: GpuResourceKind;
    bytes: uint64;
    backendResource = GpuBackendResourceId(0);
    bufferDescriptor = GpuBufferDescriptor();
    textureDescriptor = GpuTextureDescriptor();
    renderTargetDescriptor = GpuRenderTargetDescriptor();
    shaderDescriptor = GpuShaderDescriptor();
    shaderBindingLayout = GpuShaderBindingLayout();
    uniformDescriptor = GpuUniformDescriptor();
    uniformNameId = GpuBindingNameId(0);
    samplerDescriptor = GpuSamplerDescriptor();
    graphicsPipelineDescriptor = GpuGraphicsPipelineDescriptor();
    computePipelineDescriptor = GpuComputePipelineDescriptor();
    pipelineKind = gplkGraphics;
    rowsBottomUp = false;
    dependencies: seq[GpuResourceId] = @[]
): GpuResourceHandle =
  host.requireNamespaceAccess(namespace)
  var entry = host.namespaces[namespace]
  entry.ensureResourceCapacity(bytes)
  let resource = GpuResourceId(entry.nextResourceId)
  inc entry.nextResourceId
  entry.resources[resource] = GpuResourceEntry(
    kind: kind,
    bytes: bytes,
    generation: host.generationValue,
    backendResource: backendResource,
    bufferDescriptor: bufferDescriptor,
    textureDescriptor: textureDescriptor,
    renderTargetDescriptor: renderTargetDescriptor,
    shaderDescriptor: shaderDescriptor,
    shaderBindingLayout: shaderBindingLayout,
    uniformDescriptor: uniformDescriptor,
    uniformNameId: uniformNameId,
    samplerDescriptor: samplerDescriptor,
    graphicsPipelineDescriptor: graphicsPipelineDescriptor,
    computePipelineDescriptor: computePipelineDescriptor,
    pipelineKind: pipelineKind,
    rowsBottomUp: rowsBottomUp,
    dependencies: dependencies
  )
  entry.usage.persistentBytes += bytes
  inc entry.usage.resourceCount
  host.namespaces[namespace] = entry
  GpuResourceHandle(
    namespace: namespace,
    resource: resource,
    generation: host.generationValue,
    kind: kind
  )

proc reserveGpuResource*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    kind: GpuResourceKind;
    bytes: uint64
): GpuResourceHandle =
  host.requireHost()
  if host.stateValue != ghsReady:
    raise newException(GpuHostError, "GPU host is not ready")
  if host.activeFrame:
    raise newException(
      GpuHostError,
      "retained GPU resources cannot be reserved during an active frame"
    )
  host.requireNamespaceAccess(namespace)
  host.ensureResourceCapacity(namespace, bytes)
  host.insertGpuResource(namespace, kind, bytes)

proc gpuTextureBytesPerPixel*(format: GpuTextureFormat): uint64 =
  case format
  of gtfR8: 1'u64
  of gtfRgba8, gtfBgra8: 4'u64
  of gtfR16F: 2'u64
  of gtfR32F, gtfRg16F: 4'u64
  of gtfRg32F, gtfRgba16F: 8'u64
  of gtfRgba32F: 16'u64

proc textureBytes(descriptor: GpuTextureDescriptor): uint64 =
  let bytesPerPixel = descriptor.format.gpuTextureBytesPerPixel()
  let width = uint64(descriptor.width)
  let height = uint64(descriptor.height)
  if width != 0 and height > high(uint64) div width:
    raise newException(GpuHostError, "GPU texture dimensions overflow")
  let pixels = width * height
  if pixels != 0 and bytesPerPixel > high(uint64) div pixels:
    raise newException(GpuHostError, "GPU texture byte size overflow")
  pixels * bytesPerPixel

proc renderTargetBytes(descriptor: GpuRenderTargetDescriptor): uint64 =
  GpuTextureDescriptor(
    width: descriptor.width,
    height: descriptor.height,
    format: descriptor.format
  ).textureBytes()

proc vertexComponentBytes(value: GpuVertexComponentType): uint64 =
  case value
  of gvctUint8: 1'u64
  of gvctInt16, gvctHalf: 2'u64
  of gvctFloat: 4'u64

proc gpuInstanceBufferDescriptor*(
    vec4Count: uint8; capacity: uint32;
    access = gbaDynamic; label = "instances"
): GpuBufferDescriptor =
  ## Packed float32 vec4 records for a pipeline's i_data0..i_data4 inputs.
  if vec4Count == 0 or vec4Count > maxGpuInstanceVec4Count or
      capacity == 0 or capacity > maxGpuInstancesPerDraw:
    raise newException(GpuHostError, "GPU instance buffer dimensions are outside the limits")
  result = GpuBufferDescriptor(byteSize: uint64(vec4Count) * 16 * uint64(capacity),
    role: gbrVertex, access: access, label: label)
  for index in 0 ..< int(vec4Count):
    result.vertexLayout.add GpuVertexAttribute(
      semantic: GpuVertexSemantic(ord(gvsTexCoord0) + index),
      components: 4, componentType: gvctFloat)

proc vertexStride*(descriptor: GpuBufferDescriptor): uint64 =
  if descriptor.role != gbrVertex:
    return 0
  for attribute in descriptor.vertexLayout:
    result += uint64(attribute.components) *
      attribute.componentType.vertexComponentBytes()

proc storageBufferElementBytes*(format: GpuStorageBufferFormat): uint64 =
  case format
  of gsbfInt32, gsbfUint32, gsbfFloat32: 4'u64
  of gsbfInt32x2, gsbfUint32x2, gsbfFloat32x2: 8'u64
  of gsbfInt32x4, gsbfUint32x4, gsbfFloat32x4: 16'u64

proc validateVertexLayout(layout: seq[GpuVertexAttribute]): uint64 =
  if layout.len == 0:
    raise newException(GpuHostError, "GPU vertex layout cannot be empty")
  var semantics: set[GpuVertexSemantic]
  for attribute in layout:
    if attribute.components < 1 or attribute.components > 4:
      raise newException(GpuHostError, "GPU vertex component count is invalid")
    if (attribute.normalized or attribute.asInteger) and
        attribute.componentType notin {gvctUint8, gvctInt16}:
      raise newException(
        GpuHostError,
        "GPU vertex fixed-point flags require an integer component type"
      )
    if attribute.semantic in semantics:
      raise newException(GpuHostError, "GPU vertex semantic is duplicated")
    semantics.incl attribute.semantic
    result += uint64(attribute.components) *
      attribute.componentType.vertexComponentBytes()
  if result == 0 or result > uint64(high(uint16)):
    raise newException(GpuHostError, "GPU vertex layout stride is invalid")

proc bufferElementBytes(descriptor: GpuBufferDescriptor): uint64 =
  case descriptor.role
  of gbrVertex:
    descriptor.vertexStride()
  of gbrIndex:
    if descriptor.indexFormat == gifUint16: 2'u64
    else: 4'u64
  of gbrStorage:
    descriptor.storageFormat.storageBufferElementBytes()

proc validateBufferDescriptor(
    descriptor: GpuBufferDescriptor;
    initialData: seq[byte]
) =
  if descriptor.byteSize == 0:
    raise newException(GpuHostError, "GPU buffer size must be non-zero")
  if descriptor.byteSize > uint64(high(uint32)):
    raise newException(GpuHostError, "GPU buffer exceeds backend-neutral limits")
  if descriptor.label.len > maxGpuResourceLabelBytes:
    raise newException(GpuHostError, "GPU resource label is too long")
  if uint64(initialData.len) > descriptor.byteSize:
    raise newException(GpuHostError, "GPU buffer initial data exceeds its capacity")
  if descriptor.access == gbaStatic and uint64(initialData.len) != descriptor.byteSize:
    raise newException(GpuHostError, "static GPU buffers require complete initial data")
  if initialData.len != 0 and uint64(initialData.len) != descriptor.byteSize:
    raise newException(GpuHostError, "GPU buffer initial data must fill its capacity")

  case descriptor.role
  of gbrVertex:
    let stride = descriptor.vertexLayout.validateVertexLayout()
    if descriptor.byteSize mod stride != 0:
      raise newException(GpuHostError, "GPU vertex buffer size does not match its layout")
  of gbrIndex:
    if descriptor.vertexLayout.len != 0:
      raise newException(GpuHostError, "index GPU buffers cannot declare a vertex layout")
    if descriptor.byteSize mod descriptor.bufferElementBytes() != 0:
      raise newException(GpuHostError, "GPU index buffer size is not aligned")
  of gbrStorage:
    if descriptor.vertexLayout.len != 0:
      raise newException(
        GpuHostError,
        "storage GPU buffers cannot declare a vertex layout"
      )
    if descriptor.byteSize mod descriptor.bufferElementBytes() != 0:
      raise newException(GpuHostError, "GPU storage buffer size is not aligned")

proc validateBufferUpdate(
    descriptor: GpuBufferDescriptor;
    offsetBytes: uint64;
    data: openArray[byte]
) =
  if descriptor.access != gbaDynamic:
    raise newException(GpuHostError, "static GPU buffers cannot be updated")
  if data.len == 0:
    raise newException(GpuHostError, "GPU buffer update cannot be empty")
  let elementBytes = descriptor.bufferElementBytes()
  if offsetBytes mod elementBytes != 0 or uint64(data.len) mod elementBytes != 0:
    raise newException(GpuHostError, "GPU buffer update is not element-aligned")
  if offsetBytes > descriptor.byteSize or
      uint64(data.len) > descriptor.byteSize - offsetBytes:
    raise newException(GpuHostError, "GPU buffer update exceeds its capacity")

proc createGpuTexture*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    descriptor: GpuTextureDescriptor;
    initialData: seq[byte] = @[]
): GpuResourceHandle =
  host.requireHost()
  if host.stateValue != ghsReady:
    raise newException(GpuHostError, "GPU host is not ready")
  if host.activeFrame:
    raise newException(
      GpuHostError,
      "GPU texture creation is not allowed during an active frame"
    )
  host.requireNamespaceAccess(namespace)
  if descriptor.width == 0 or descriptor.height == 0:
    raise newException(GpuHostError, "GPU texture dimensions must be non-zero")
  if host.infoValue.maxTextureSize != 0 and
      (descriptor.width > host.infoValue.maxTextureSize or
       descriptor.height > host.infoValue.maxTextureSize):
    raise newException(GpuHostError, "GPU texture exceeds backend limits")
  if descriptor.usage == {}:
    raise newException(GpuHostError, "GPU texture usage cannot be empty")
  if gtuReadback in descriptor.usage:
    if not host.infoValue.textureReadbackSupported:
      raise newException(GpuHostError, "GPU texture readback is not supported")
    if descriptor.usage != {gtuBlitDestination, gtuReadback}:
      raise newException(
        GpuHostError,
        "GPU readback textures only support blit-destination and readback usage"
      )
    if initialData.len != 0:
      raise newException(
        GpuHostError,
        "GPU readback textures cannot have initial data"
      )
    if descriptor.access != gtaStatic:
      raise newException(
        GpuHostError,
        "GPU readback textures cannot be CPU-updatable"
      )
  if descriptor.label.len > maxGpuResourceLabelBytes:
    raise newException(GpuHostError, "GPU resource label is too long")
  let bytes = descriptor.textureBytes()
  if initialData.len != 0 and uint64(initialData.len) != bytes:
    raise newException(GpuHostError, "GPU texture initial data size is invalid")
  host.ensureResourceCapacity(namespace, bytes)
  if host.backend.createTexture.isNil or host.backend.destroyResource.isNil or
      (descriptor.access == gtaDynamic and host.backend.updateTexture.isNil):
    raise newException(
      GpuHostError,
      "GPU backend does not support the requested texture lifecycle"
    )

  var backendResource: GpuBackendResourceId
  let status = host.backend.createTexture(
    host.backend.context,
    descriptor,
    initialData,
    backendResource
  )
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)
  if backendResource.backendResourceIdValue == 0:
    raise newException(GpuHostError, "GPU backend returned an invalid resource")
  host.insertGpuResource(
    namespace,
    grkTexture,
    bytes,
    backendResource,
    textureDescriptor = descriptor
  )

proc createGpuBuffer*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    descriptor: GpuBufferDescriptor;
    initialData: seq[byte] = @[]
): GpuResourceHandle =
  host.requireHost()
  if host.stateValue != ghsReady:
    raise newException(GpuHostError, "GPU host is not ready")
  if host.activeFrame:
    raise newException(
      GpuHostError,
      "GPU buffer creation is not allowed during an active frame"
    )
  host.requireNamespaceAccess(namespace)
  descriptor.validateBufferDescriptor(initialData)
  if descriptor.role == gbrStorage and not host.infoValue.computeSupported:
    raise newException(GpuHostError, "GPU storage buffers require compute support")
  host.ensureResourceCapacity(namespace, descriptor.byteSize)
  if host.backend.createBuffer.isNil or host.backend.destroyResource.isNil:
    raise newException(GpuHostError, "GPU backend does not support buffers")

  var backendResource: GpuBackendResourceId
  let status = host.backend.createBuffer(
    host.backend.context,
    descriptor,
    initialData,
    backendResource
  )
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)
  if backendResource.backendResourceIdValue == 0:
    raise newException(GpuHostError, "GPU backend returned an invalid resource")
  host.insertGpuResource(
    namespace,
    grkBuffer,
    descriptor.byteSize,
    backendResource,
    descriptor
  )

proc registerGpuRenderTarget(
    host: GpuHost;
    namespace: GpuNamespaceId;
    descriptor: GpuRenderTargetDescriptor;
    source: GpuBackendRenderTargetSource
): GpuResourceHandle =
  host.requireHost()
  if host.stateValue != ghsReady:
    raise newException(GpuHostError, "GPU host is not ready")
  if host.activeFrame:
    raise newException(
      GpuHostError,
      "GPU render target creation is not allowed during an active frame"
    )
  host.requireNamespaceAccess(namespace)
  if descriptor.width == 0 or descriptor.height == 0:
    raise newException(GpuHostError, "GPU render target dimensions must be non-zero")
  if host.infoValue.maxTextureSize != 0 and
      (descriptor.width > host.infoValue.maxTextureSize or
       descriptor.height > host.infoValue.maxTextureSize):
    raise newException(GpuHostError, "GPU render target exceeds backend limits")
  if gtuRenderTarget notin descriptor.usage:
    raise newException(GpuHostError, "GPU render target usage is required")
  if gtuReadback in descriptor.usage:
    raise newException(
      GpuHostError,
      "GPU render targets cannot be direct readback resources"
    )
  if descriptor.label.len > maxGpuResourceLabelBytes:
    raise newException(GpuHostError, "GPU resource label is too long")
  let bytes = descriptor.renderTargetBytes()
  host.ensureResourceCapacity(namespace, bytes)
  var backendResource: GpuBackendResourceId
  var status: GpuBackendStatus
  if source.isNil:
    if host.backend.createRenderTarget.isNil or host.backend.destroyResource.isNil:
      raise newException(GpuHostError, "GPU backend does not support render targets")
    status = host.backend.createRenderTarget(host.backend.context,
      descriptor, backendResource)
  else:
    if host.backend.importRenderTarget.isNil or host.backend.destroyResource.isNil:
      raise newException(GpuHostError, "GPU backend does not support imported render targets")
    status = host.backend.importRenderTarget(host.backend.context,
      descriptor, source, backendResource)
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)
  if backendResource.backendResourceIdValue == 0:
    raise newException(GpuHostError, "GPU backend returned an invalid resource")
  host.insertGpuResource(
    namespace,
    grkRenderTarget,
    bytes,
    backendResource,
    renderTargetDescriptor = descriptor,
    rowsBottomUp = host.infoValue.originBottomLeft and
      (source.isNil or not source.rowsTopDown)
  )

proc createGpuRenderTarget*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    descriptor: GpuRenderTargetDescriptor
): GpuResourceHandle =
  host.registerGpuRenderTarget(namespace, descriptor, nil)

proc importGpuRenderTarget*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    descriptor: GpuRenderTargetDescriptor;
    source: GpuBackendRenderTargetSource
): GpuResourceHandle =
  ## Register externally owned storage through the selected backend. Its
  ## owner must keep that storage alive through backend retirement.
  if source.isNil:
    raise newException(GpuHostError, "GPU render target import source is missing")
  host.registerGpuRenderTarget(namespace, descriptor, source)

proc createGpuShader*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    descriptor: GpuShaderDescriptor;
    bytecode: seq[byte];
    bindingLayout = GpuShaderBindingLayout()
): GpuResourceHandle =
  host.requireHost()
  if host.stateValue != ghsReady:
    raise newException(GpuHostError, "GPU host is not ready")
  if host.activeFrame:
    raise newException(
      GpuHostError,
      "GPU shader creation is not allowed during an active frame"
    )
  host.requireNamespaceAccess(namespace)
  if bytecode.len == 0:
    raise newException(GpuHostError, "GPU shader bytecode cannot be empty")
  if uint64(bytecode.len) > uint64(high(uint32)):
    raise newException(GpuHostError, "GPU shader bytecode is too large")
  if descriptor.label.len > maxGpuResourceLabelBytes:
    raise newException(GpuHostError, "GPU resource label is too long")
  if descriptor.stage == gssCompute and not host.infoValue.computeSupported:
    raise newException(GpuHostError, "GPU compute shaders are not supported")
  if not bindingLayout.known and
      (bindingLayout.uniforms.len != 0 or
      bindingLayout.storageBuffers.len != 0 or
      bindingLayout.storageImages.len != 0):
    raise newException(
      GpuHostError,
      "unknown GPU shader binding layouts cannot contain entries"
    )
  if bindingLayout.known:
    var occupiedStages: set[uint8]
    if bindingLayout.uniforms.len > maxGpuUniformBindings:
      raise newException(GpuHostError, "GPU shader uniform layout limit exceeded")
    for index, uniform in bindingLayout.uniforms:
      if uniform.arrayLength == 0:
        raise newException(
          GpuHostError,
          "GPU shader uniform layout array length must be non-zero"
        )
      for prior in 0 ..< index:
        if bindingLayout.uniforms[prior].nameId == uniform.nameId:
          raise newException(
            GpuHostError,
            "GPU shader uniform layout name is duplicated"
          )
    if descriptor.stage != gssCompute and
        (bindingLayout.storageBuffers.len != 0 or
        bindingLayout.storageImages.len != 0):
      raise newException(
        GpuHostError,
        "GPU storage binding layouts require a compute shader"
      )
    if bindingLayout.storageBuffers.len > maxGpuStorageBufferBindings or
        bindingLayout.storageImages.len > maxGpuStorageImageBindings:
      raise newException(GpuHostError, "GPU shader binding layout limit exceeded")
    for storage in bindingLayout.storageBuffers:
      if storage.stage >= uint8(maxGpuStorageBufferBindings) or
          storage.stage in occupiedStages:
        raise newException(
          GpuHostError,
          "GPU shader storage buffer layout stage is invalid or duplicated"
        )
      occupiedStages.incl storage.stage
    for image in bindingLayout.storageImages:
      if image.stage >= uint8(maxGpuStorageImageBindings) or
          image.stage in occupiedStages:
        raise newException(
          GpuHostError,
          "GPU shader storage image layout stage is invalid or duplicated"
        )
      occupiedStages.incl image.stage
  let bytes = uint64(bytecode.len)
  host.ensureResourceCapacity(namespace, bytes)
  if host.backend.createShader.isNil or host.backend.destroyResource.isNil:
    raise newException(GpuHostError, "GPU backend does not support shaders")

  var backendResource: GpuBackendResourceId
  let status = host.backend.createShader(
    host.backend.context,
    descriptor,
    bytecode,
    backendResource
  )
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)
  if backendResource.backendResourceIdValue == 0:
    raise newException(GpuHostError, "GPU backend returned an invalid resource")
  host.insertGpuResource(
    namespace,
    grkShader,
    bytes,
    backendResource,
    shaderDescriptor = descriptor,
    shaderBindingLayout = bindingLayout
  )

proc validateGpuBindingName(name: string) =
  if name.len == 0 or name.len > maxGpuResourceLabelBytes:
    raise newException(GpuHostError, "GPU binding name length is invalid")
  for index, character in name:
    let valid = character == '_' or
      character in {'a' .. 'z'} or
      character in {'A' .. 'Z'} or
      (index > 0 and character in {'0' .. '9'})
    if not valid:
      raise newException(GpuHostError, "GPU binding name is not a portable identifier")

proc uniformFloatCount(uniformType: GpuUniformType): uint64 =
  case uniformType
  of gutVec4: 4'u64
  of gutMat3: 9'u64
  of gutMat4: 16'u64

proc createGpuUniform*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    descriptor: GpuUniformDescriptor
): GpuResourceHandle =
  host.requireHost()
  if host.stateValue != ghsReady:
    raise newException(GpuHostError, "GPU host is not ready")
  if host.activeFrame:
    raise newException(
      GpuHostError,
      "GPU uniform creation is not allowed during an active frame"
    )
  host.requireNamespaceAccess(namespace)
  descriptor.name.validateGpuBindingName()
  if descriptor.label.len > maxGpuResourceLabelBytes:
    raise newException(GpuHostError, "GPU resource label is too long")
  if descriptor.arrayLength == 0:
    raise newException(GpuHostError, "GPU uniform array length must be non-zero")
  let bytes = descriptor.uniformType.uniformFloatCount() *
    uint64(descriptor.arrayLength) * uint64(sizeof(float32))
  host.ensureResourceCapacity(namespace, bytes)
  if host.backend.createUniform.isNil or host.backend.destroyResource.isNil:
    raise newException(GpuHostError, "GPU backend does not support uniforms")

  var backendResource: GpuBackendResourceId
  let status = host.backend.createUniform(
    host.backend.context,
    descriptor,
    backendResource
  )
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)
  if backendResource.backendResourceIdValue == 0:
    raise newException(GpuHostError, "GPU backend returned an invalid resource")
  host.insertGpuResource(
    namespace,
    grkUniform,
    bytes,
    backendResource,
    uniformDescriptor = descriptor,
    uniformNameId = descriptor.name.gpuBindingNameId()
  )

proc createGpuSampler*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    descriptor: GpuSamplerDescriptor
): GpuResourceHandle =
  host.requireHost()
  if host.stateValue != ghsReady:
    raise newException(GpuHostError, "GPU host is not ready")
  if host.activeFrame:
    raise newException(
      GpuHostError,
      "GPU sampler creation is not allowed during an active frame"
    )
  host.requireNamespaceAccess(namespace)
  descriptor.name.validateGpuBindingName()
  if descriptor.label.len > maxGpuResourceLabelBytes:
    raise newException(GpuHostError, "GPU resource label is too long")
  if descriptor.borderColorIndex > 15:
    raise newException(GpuHostError, "GPU sampler border color index is invalid")
  if descriptor.mipFilter == gsfAnisotropic:
    raise newException(
      GpuHostError,
      "GPU sampler mip filtering cannot be anisotropic"
    )
  host.namespaces[namespace].ensureResourceCapacity(0)
  if host.backend.createSampler.isNil or host.backend.destroyResource.isNil:
    raise newException(GpuHostError, "GPU backend does not support samplers")

  var backendResource: GpuBackendResourceId
  let status = host.backend.createSampler(
    host.backend.context,
    descriptor,
    backendResource
  )
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)
  if backendResource.backendResourceIdValue == 0:
    raise newException(GpuHostError, "GPU backend returned an invalid resource")
  host.insertGpuResource(
    namespace,
    grkSampler,
    0,
    backendResource,
    samplerDescriptor = descriptor
  )

proc isGpuResourceLive*(host: GpuHost; handle: GpuResourceHandle): bool

proc pipelineShader(
    host: GpuHost;
    namespace: GpuNamespaceId;
    handle: GpuResourceHandle;
    stage: GpuShaderStage
): GpuResourceEntry =
  if handle.namespace != namespace or not host.isGpuResourceLive(handle) or
      handle.kind != grkShader:
    raise newException(
      GpuHostError,
      "GPU pipeline shaders must be live resources in the same namespace"
    )
  result = host.namespaces[namespace].resources[handle.resource]
  if result.shaderDescriptor.stage != stage:
    raise newException(GpuHostError, "GPU pipeline shader stage is invalid")

proc validatePipelineCreation(
    host: GpuHost;
    namespace: GpuNamespaceId;
    label: string
) =
  host.requireHost()
  if host.stateValue != ghsReady:
    raise newException(GpuHostError, "GPU host is not ready")
  if host.activeFrame:
    raise newException(
      GpuHostError,
      "GPU pipeline creation is not allowed during an active frame"
    )
  host.requireNamespaceAccess(namespace)
  if label.len > maxGpuResourceLabelBytes:
    raise newException(GpuHostError, "GPU resource label is too long")
  host.namespaces[namespace].ensureResourceCapacity(0)

proc retainPipelineDependencies(
    host: GpuHost;
    namespace: GpuNamespaceId;
    dependencies: openArray[GpuResourceId]
) =
  var entry = host.namespaces[namespace]
  for resource in dependencies:
    inc entry.resources[resource].dependentCount
  host.namespaces[namespace] = entry

proc createGpuGraphicsPipeline*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    descriptor: GpuGraphicsPipelineDescriptor
): GpuResourceHandle =
  host.validatePipelineCreation(namespace, descriptor.label)
  if descriptor.blend.writeMask == {}:
    raise newException(GpuHostError, "GPU graphics pipeline writes no color channels")
  discard descriptor.vertexLayout.validateVertexLayout()
  if descriptor.instanceDataVec4Count > maxGpuInstanceVec4Count:
    raise newException(GpuHostError, "GPU instance record exceeds the portable vec4 limit")
  if descriptor.instanceDataVec4Count > 0 and not host.backendInfo.instancingSupported:
    raise newException(GpuHostError, "GPU backend does not support instancing")
  let vertex = host.pipelineShader(
    namespace,
    descriptor.vertexShader,
    gssVertex
  )
  let fragment = host.pipelineShader(
    namespace,
    descriptor.fragmentShader,
    gssFragment
  )
  if host.backend.createGraphicsPipeline.isNil or
      host.backend.destroyResource.isNil:
    raise newException(
      GpuHostError,
      "GPU backend does not support graphics pipelines"
    )

  var backendResource: GpuBackendResourceId
  let status = host.backend.createGraphicsPipeline(
    host.backend.context,
    descriptor,
    vertex.backendResource,
    fragment.backendResource,
    backendResource
  )
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)
  if backendResource.backendResourceIdValue == 0:
    raise newException(GpuHostError, "GPU backend returned an invalid resource")
  let dependencies = @[
    descriptor.vertexShader.resource,
    descriptor.fragmentShader.resource
  ]
  result = host.insertGpuResource(
    namespace,
    grkPipeline,
    0,
    backendResource,
    graphicsPipelineDescriptor = descriptor,
    pipelineKind = gplkGraphics,
    dependencies = dependencies
  )
  host.retainPipelineDependencies(namespace, dependencies)

proc createGpuComputePipeline*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    descriptor: GpuComputePipelineDescriptor
): GpuResourceHandle =
  host.validatePipelineCreation(namespace, descriptor.label)
  if not host.infoValue.computeSupported:
    raise newException(GpuHostError, "GPU compute pipelines are not supported")
  let compute = host.pipelineShader(
    namespace,
    descriptor.computeShader,
    gssCompute
  )
  if host.backend.createComputePipeline.isNil or
      host.backend.destroyResource.isNil:
    raise newException(
      GpuHostError,
      "GPU backend does not support compute pipelines"
    )

  var backendResource: GpuBackendResourceId
  let status = host.backend.createComputePipeline(
    host.backend.context,
    descriptor,
    compute.backendResource,
    backendResource
  )
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)
  if backendResource.backendResourceIdValue == 0:
    raise newException(GpuHostError, "GPU backend returned an invalid resource")
  let dependencies = @[descriptor.computeShader.resource]
  result = host.insertGpuResource(
    namespace,
    grkPipeline,
    0,
    backendResource,
    computePipelineDescriptor = descriptor,
    shaderBindingLayout = compute.shaderBindingLayout,
    pipelineKind = gplkCompute,
    dependencies = dependencies
  )
  host.retainPipelineDependencies(namespace, dependencies)

proc updateGpuBuffer*(
    host: GpuHost;
    handle: GpuResourceHandle;
    offsetBytes: uint64;
    data: openArray[byte]
) =
  host.requireHost()
  if host.stateValue != ghsReady:
    raise newException(GpuHostError, "GPU host is not ready")
  if host.activeFrame:
    raise newException(
      GpuHostError,
      "GPU buffer updates are not allowed during an active frame"
    )
  host.requireNamespaceAccess(handle.namespace)
  if not host.isGpuResourceLive(handle) or handle.kind != grkBuffer:
    raise newException(GpuHostError, "GPU buffer handle is stale or invalid")
  let resource = host.namespaces[handle.namespace].resources[handle.resource]
  resource.bufferDescriptor.validateBufferUpdate(offsetBytes, data)
  if host.backend.updateBuffer.isNil:
    raise newException(GpuHostError, "GPU backend does not support buffer updates")
  let status = host.backend.updateBuffer(
    host.backend.context,
    resource.backendResource,
    resource.bufferDescriptor,
    offsetBytes,
    data
  )
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)

proc requireGpuResourceWritable(host: GpuHost; handle: GpuResourceHandle)
proc validateGpuFrameWork*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    transientBytes = 0'u64;
    readbackBytes = 0'u64;
    workUnits = 0'u32
)
proc reserveGpuFrameWork*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    transientBytes = 0'u64;
    readbackBytes = 0'u64;
    workUnits = 0'u32
)

proc validateTextureUpdate(
    descriptor: GpuTextureDescriptor;
    region: GpuTextureUpdateRegion;
    rowStride: uint32;
    data: openArray[byte]
): uint32 =
  if descriptor.access != gtaDynamic:
    raise newException(GpuHostError, "static GPU textures cannot be updated")
  if gtuReadback in descriptor.usage:
    raise newException(GpuHostError, "GPU readback textures cannot be updated")
  if region.width == 0 or region.height == 0:
    raise newException(GpuHostError, "GPU texture update dimensions must be non-zero")
  if region.x > descriptor.width or
      region.width > descriptor.width - region.x or
      region.y > descriptor.height or
      region.height > descriptor.height - region.y:
    raise newException(GpuHostError, "GPU texture update region is out of bounds")
  let bytesPerPixel = descriptor.format.gpuTextureBytesPerPixel()
  if uint64(region.width) > high(uint64) div bytesPerPixel:
    raise newException(GpuHostError, "GPU texture update row size overflows")
  let tightStride = uint64(region.width) * bytesPerPixel
  let resolvedStride = if rowStride == 0: tightStride else: uint64(rowStride)
  if resolvedStride < tightStride:
    raise newException(GpuHostError, "GPU texture update row stride is too small")
  if resolvedStride > uint64(high(uint32)):
    raise newException(GpuHostError, "GPU texture update row stride is too large")
  let precedingRows = uint64(region.height - 1)
  if precedingRows != 0 and precedingRows > high(uint64) div resolvedStride:
    raise newException(GpuHostError, "GPU texture update byte size overflows")
  let precedingBytes = precedingRows * resolvedStride
  if precedingBytes > high(uint64) - tightStride:
    raise newException(GpuHostError, "GPU texture update byte size overflows")
  let requiredBytes = precedingBytes + tightStride
  if requiredBytes > uint64(high(int)) or uint64(data.len) != requiredBytes:
    raise newException(GpuHostError, "GPU texture update data size is invalid")
  uint32(resolvedStride)

proc updateGpuTexture*(
    host: GpuHost;
    handle: GpuResourceHandle;
    region: GpuTextureUpdateRegion;
    data: openArray[byte];
    rowStride = 0'u32
) =
  host.requireHost()
  if host.stateValue != ghsReady:
    raise newException(GpuHostError, "GPU host is not ready")
  if not host.activeFrame:
    raise newException(
      GpuHostError,
      "GPU texture updates require an active frame"
    )
  host.requireNamespaceAccess(handle.namespace)
  if not host.isGpuResourceLive(handle) or handle.kind != grkTexture:
    raise newException(GpuHostError, "GPU texture handle is stale or invalid")
  let resource = host.namespaces[handle.namespace].resources[handle.resource]
  let resolvedStride = resource.textureDescriptor.validateTextureUpdate(
    region, rowStride, data
  )
  host.requireGpuResourceWritable(handle)
  if host.backend.updateTexture.isNil:
    raise newException(GpuHostError, "GPU backend does not support texture updates")
  host.validateGpuFrameWork(
    handle.namespace,
    uint64(data.len),
    0,
    1
  )
  let status = host.backend.updateTexture(
    host.backend.context,
    resource.backendResource,
    resource.textureDescriptor,
    region,
    resolvedStride,
    data
  )
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)
  host.reserveGpuFrameWork(
    handle.namespace,
    uint64(data.len),
    0,
    1
  )

proc updateGpuTexture*(
    host: GpuHost;
    handle: GpuResourceHandle;
    data: openArray[byte];
    rowStride = 0'u32
) =
  host.requireHost()
  host.requireNamespaceAccess(handle.namespace)
  if not host.isGpuResourceLive(handle) or handle.kind != grkTexture:
    raise newException(GpuHostError, "GPU texture handle is stale or invalid")
  let descriptor = host.namespaces[handle.namespace].resources[
    handle.resource
  ].textureDescriptor
  host.updateGpuTexture(
    handle,
    GpuTextureUpdateRegion(
      width: descriptor.width,
      height: descriptor.height
    ),
    data,
    rowStride
  )

proc textureShape(
    entry: GpuResourceEntry
): tuple[width, height: uint32, format: GpuTextureFormat,
    usage: set[GpuTextureUsage]]

proc isGpuResourceLive*(host: GpuHost; handle: GpuResourceHandle): bool =
  if host.isNil or host.stateValue == ghsClosed or
      handle.generation != host.generationValue or
      handle.namespace notin host.namespaces:
    return false
  let namespace = host.namespaces[handle.namespace]
  if handle.resource notin namespace.resources:
    return false
  let resource = namespace.resources[handle.resource]
  resource.generation == handle.generation and resource.kind == handle.kind

proc gpuUniformMatches*(
    host: GpuHost;
    handle: GpuResourceHandle;
    name: string;
    uniformType: GpuUniformType;
    arrayLength = 1'u16
): bool =
  if not host.isGpuResourceLive(handle) or handle.kind != grkUniform:
    return false
  let descriptor = host.namespaces[handle.namespace].resources[
    handle.resource
  ].uniformDescriptor
  descriptor.name == name and descriptor.uniformType == uniformType and
    descriptor.arrayLength == arrayLength

proc gpuSamplerMatches*(
    host: GpuHost;
    handle: GpuResourceHandle;
    name: string;
    requireClamp = false
): bool =
  if not host.isGpuResourceLive(handle) or handle.kind != grkSampler:
    return false
  let descriptor = host.namespaces[handle.namespace].resources[
    handle.resource
  ].samplerDescriptor
  descriptor.name == name and
    (not requireClamp or
      (descriptor.addressU == gsamClamp and descriptor.addressV == gsamClamp))

proc gpuPresentableResourceInfo*(
    host: GpuHost;
    handle: GpuResourceHandle
): GpuPresentableResourceInfo =
  host.requireHost()
  if not host.isGpuResourceLive(handle) or
      handle.kind notin {grkTexture, grkRenderTarget}:
    raise newException(GpuHostError, "GPU presentation resource is stale or invalid")
  let entry = host.namespaces[handle.namespace].resources[handle.resource]
  let shape = entry.textureShape()
  GpuPresentableResourceInfo(
    kind: handle.kind,
    backendResource: entry.backendResource,
    width: shape.width,
    height: shape.height,
    format: shape.format,
    usage: shape.usage,
    rowsBottomUp: entry.rowsBottomUp
  )

proc retainGpuResourceForPresentation*(
    host: GpuHost;
    handle: GpuResourceHandle
) =
  host.requireHost()
  if not host.isGpuResourceLive(handle) or
      handle.kind notin {grkTexture, grkRenderTarget}:
    raise newException(GpuHostError, "GPU presentation resource is stale or invalid")
  var namespace = host.namespaces[handle.namespace]
  if namespace.resources[handle.resource].presentationRetainCount == high(uint32):
    raise newException(GpuHostError, "GPU presentation retain count exhausted")
  inc namespace.resources[handle.resource].presentationRetainCount
  host.namespaces[handle.namespace] = namespace

proc releaseGpuResourceFromPresentation*(
    host: GpuHost;
    handle: GpuResourceHandle
): bool =
  host.requireHost()
  if not host.isGpuResourceLive(handle):
    return false
  var namespace = host.namespaces[handle.namespace]
  if namespace.resources[handle.resource].presentationRetainCount == 0:
    return false
  dec namespace.resources[handle.resource].presentationRetainCount
  host.namespaces[handle.namespace] = namespace
  true

proc gpuResourcePresentationRetainCount*(
    host: GpuHost;
    handle: GpuResourceHandle
): uint32 {.inline.} =
  ## Count presentation retains for a live resource.
  if not host.isGpuResourceLive(handle):
    return 0
  host.namespaces[handle.namespace].resources[handle.resource]
    .presentationRetainCount

proc isGpuResourcePresentationRetained*(
    host: GpuHost;
    handle: GpuResourceHandle
): bool =
  host.gpuResourcePresentationRetainCount(handle) != 0

proc requireGpuResourceWritable(host: GpuHost; handle: GpuResourceHandle) =
  if host.isGpuResourcePresentationRetained(handle):
    raise newException(
      GpuHostError,
      "GPU resource cannot be modified while retained for presentation"
    )

proc releaseGpuResource*(host: GpuHost; handle: GpuResourceHandle): bool =
  host.requireHost()
  if host.restorationActive:
    host.requireNamespaceAccess(handle.namespace)
  if not host.isGpuResourceLive(handle):
    return false
  if host.activeFrame:
    raise newException(
      GpuHostError,
      "GPU resource cannot be released during an active frame"
    )
  var namespace = host.namespaces[handle.namespace]
  let resource = namespace.resources[handle.resource]
  if resource.dependentCount != 0 or resource.presentationRetainCount != 0:
    raise newException(
      GpuHostError,
      "GPU resource cannot be released while it is retained"
    )
  if resource.backendResource.backendResourceIdValue != 0 and
      not host.backend.destroyResource.isNil:
    host.backend.destroyResource(
      host.backend.context,
      resource.backendResource,
      resource.kind
    )
  namespace.usage.persistentBytes -= resource.bytes
  dec namespace.usage.resourceCount
  for dependency in resource.dependencies:
    if dependency in namespace.resources and
        namespace.resources[dependency].dependentCount != 0:
      dec namespace.resources[dependency].dependentCount
  namespace.resources.del(handle.resource)
  host.namespaces[handle.namespace] = namespace
  true

proc validateGpuFrameWork*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    transientBytes: uint64;
    readbackBytes: uint64;
    workUnits: uint32
) =
  host.requireHost()
  if not host.activeFrame:
    raise newException(GpuHostError, "GPU frame work requires an active frame")
  if namespace notin host.namespaces:
    raise newException(GpuHostError, "unknown GPU namespace")

  let entry = host.namespaces[namespace]
  if not fits(
      entry.usage.transientBytes,
      transientBytes,
      entry.budget.transientBytesPerFrame
  ):
    raise newException(GpuHostError, "GPU namespace transient budget exceeded")
  if not fits(
      entry.usage.readbackBytes,
      readbackBytes,
      entry.budget.readbackBytesPerFrame
  ):
    raise newException(GpuHostError, "GPU namespace readback budget exceeded")
  if uint64(entry.usage.workUnits) + uint64(workUnits) >
      uint64(entry.budget.workUnitsPerFrame):
    raise newException(GpuHostError, "GPU namespace frame work budget exceeded")

proc reserveGpuFrameWork*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    transientBytes: uint64;
    readbackBytes: uint64;
    workUnits: uint32
) =
  host.validateGpuFrameWork(
    namespace,
    transientBytes,
    readbackBytes,
    workUnits
  )

  var entry = host.namespaces[namespace]
  entry.usage.transientBytes += transientBytes
  entry.usage.readbackBytes += readbackBytes
  entry.usage.workUnits += workUnits
  host.namespaces[namespace] = entry

proc isEmptyGpuHandle*(handle: GpuResourceHandle): bool {.inline.} =
  handle.resource.resourceIdValue() == 0

proc requireGpuResource(
    host: GpuHost;
    namespace: GpuNamespaceId;
    handle: GpuResourceHandle;
    kind: GpuResourceKind;
    message: string
): GpuResourceEntry =
  if handle.namespace != namespace or handle.kind != kind or
      not host.isGpuResourceLive(handle):
    raise newException(GpuHostError, message)
  host.namespaces[namespace].resources[handle.resource]

proc validateViewport(viewport: GpuViewport; limitWidth, limitHeight: uint32) =
  if viewport.width == 0 or viewport.height == 0:
    raise newException(GpuHostError, "GPU viewport dimensions must be non-zero")
  if viewport.x > uint32(high(int16)) or viewport.y > uint32(high(int16)) or
      viewport.width > uint32(high(uint16)) or
      viewport.height > uint32(high(uint16)):
    raise newException(GpuHostError, "GPU viewport exceeds backend-neutral limits")
  if viewport.x > limitWidth or viewport.width > limitWidth - viewport.x or
      viewport.y > limitHeight or viewport.height > limitHeight - viewport.y:
    raise newException(GpuHostError, "GPU viewport exceeds its render target")

proc validateClearColor(color: GpuClearColor) =
  for component in [color.red, color.green, color.blue, color.alpha]:
    if not (component >= 0'f32 and component <= 1'f32):
      raise newException(GpuHostError, "GPU clear color must be finite and normalized")

proc nextGpuViewId(host: GpuHost): uint16 =
  if host.nextViewOffset >= host.configValue.viewIdCount:
    raise newException(GpuHostError, "GPU frame view identifier range exhausted")
  result = host.configValue.viewIdBase + host.nextViewOffset
  inc host.nextViewOffset

proc ensureGpuViewAvailable(host: GpuHost) =
  if host.nextViewOffset >= host.configValue.viewIdCount:
    raise newException(GpuHostError, "GPU frame view identifier range exhausted")

proc ensureGpuViewsAvailable(host: GpuHost; count: int) =
  if count < 0 or uint64(count) >
      uint64(host.configValue.viewIdCount - host.nextViewOffset):
    raise newException(GpuHostError, "GPU frame view identifier range exhausted")

proc validateGpuViewCapacity*(host: GpuHost; count: int) =
  ## Check a multi-pass submission without consuming frame view identifiers.
  host.requireHost()
  if host.stateValue != ghsReady or not host.activeFrame:
    raise newException(GpuHostError,
      "GPU view capacity requires an active ready frame")
  host.ensureGpuViewsAvailable(count)

proc validateGraphicsPass(
    host: GpuHost;
    namespace: GpuNamespaceId;
    pass: GpuGraphicsPassDescriptor
): GpuBackendResourceId =
  var limitWidth, limitHeight: uint32
  if pass.renderTarget.isEmptyGpuHandle():
    if not host.configValue.presentation:
      raise newException(
        GpuHostError,
        "a compute-only GPU host has no presentation render target"
      )
    limitWidth = host.configValue.width
    limitHeight = host.configValue.height
  else:
    host.requireGpuResourceWritable(pass.renderTarget)
    let target = host.requireGpuResource(
      namespace,
      pass.renderTarget,
      grkRenderTarget,
      "GPU draw render target is stale invalid or belongs to another namespace"
    )
    limitWidth = target.renderTargetDescriptor.width
    limitHeight = target.renderTargetDescriptor.height
    if target.backendResource.backendResourceIdValue() == 0:
      raise newException(GpuHostError, "GPU render target is not backend-mapped")
    result = target.backendResource

  pass.viewport.validateViewport(limitWidth, limitHeight)
  if pass.scissorEnabled:
    pass.scissor.validateViewport(limitWidth, limitHeight)
  if pass.clearColorEnabled:
    pass.clearColor.validateClearColor()

proc validateGpuBindings(
    host: GpuHost;
    namespace: GpuNamespaceId;
    bindings: GpuBindingSet;
    allowStorageResources: bool
): GpuBackendBindingSet =
  if bindings.uniforms.len > maxGpuUniformBindings:
    raise newException(GpuHostError, "GPU uniform binding count exceeded")
  if bindings.textures.len > maxGpuTextureBindings:
    raise newException(GpuHostError, "GPU texture binding count exceeded")
  if bindings.storageImages.len > maxGpuStorageImageBindings:
    raise newException(GpuHostError, "GPU storage image binding count exceeded")
  if bindings.storageBuffers.len > maxGpuStorageBufferBindings:
    raise newException(GpuHostError, "GPU storage buffer binding count exceeded")
  if not allowStorageResources and
      (bindings.storageImages.len != 0 or bindings.storageBuffers.len != 0):
    raise newException(
      GpuHostError,
      "GPU storage bindings require a compute dispatch"
    )

  var resolved: GpuBackendBindingSet
  var uniformIds: seq[GpuResourceId]
  resolved.uniforms = newSeqOfCap[GpuBackendUniformBinding](bindings.uniforms.len)
  for binding in bindings.uniforms:
    let entry = host.requireGpuResource(
      namespace,
      binding.uniform,
      grkUniform,
      "GPU uniform binding is stale invalid or belongs to another namespace"
    )
    if binding.uniform.resource in uniformIds:
      raise newException(GpuHostError, "GPU uniform is bound more than once")
    uniformIds.add binding.uniform.resource
    if entry.backendResource.backendResourceIdValue() == 0:
      raise newException(GpuHostError, "GPU uniform is not backend-mapped")
    let expectedValues = entry.uniformDescriptor.uniformType.uniformFloatCount() *
      uint64(entry.uniformDescriptor.arrayLength)
    if uint64(binding.values.len) != expectedValues:
      raise newException(GpuHostError, "GPU uniform value count is invalid")
    for value in binding.values:
      if value.classify notin {fcNormal, fcSubnormal, fcZero, fcNegZero}:
        raise newException(GpuHostError, "GPU uniform values must be finite")
    resolved.uniforms.add GpuBackendUniformBinding(
      resource: entry.backendResource,
      nameId: entry.uniformNameId,
      descriptor: entry.uniformDescriptor,
      values: binding.values
    )

  var occupiedStages: set[uint8]
  resolved.textures = newSeqOfCap[GpuBackendTextureBinding](bindings.textures.len)
  for binding in bindings.textures:
    if binding.stage >= uint8(maxGpuTextureBindings) or
        binding.stage in occupiedStages:
      raise newException(GpuHostError, "GPU texture binding stage is invalid or duplicated")
    occupiedStages.incl binding.stage
    let sampler = host.requireGpuResource(
      namespace,
      binding.sampler,
      grkSampler,
      "GPU sampler binding is stale invalid or belongs to another namespace"
    )
    if binding.texture.namespace != namespace or
        binding.texture.kind notin {grkTexture, grkRenderTarget} or
        not host.isGpuResourceLive(binding.texture):
      raise newException(
        GpuHostError,
        "GPU texture binding is stale invalid or belongs to another namespace"
      )
    let texture = host.namespaces[namespace].resources[
      binding.texture.resource
    ]
    if sampler.backendResource.backendResourceIdValue() == 0 or
        texture.backendResource.backendResourceIdValue() == 0:
      raise newException(GpuHostError, "GPU texture binding is not backend-mapped")
    if gtuSampled notin texture.textureShape().usage:
      raise newException(GpuHostError, "GPU texture binding requires sampled usage")
    var textureResource = texture.backendResource
    if binding.texture.kind == grkRenderTarget:
      if host.backend.resolvePresentationTexture.isNil:
        raise newException(
          GpuHostError, "GPU backend cannot resolve a sampled RenderTarget texture"
        )
      let status = host.backend.resolvePresentationTexture(
        host.backend.context,
        texture.backendResource,
        grkRenderTarget,
        textureResource
      )
      if status == gbsDeviceLost:
        host.enterDeviceLost()
      raiseForStatus(status)
      if textureResource.backendResourceIdValue() == 0:
        raise newException(
          GpuHostError, "GPU backend returned an invalid sampled RenderTarget texture"
        )
    resolved.textures.add GpuBackendTextureBinding(
      stage: binding.stage,
      sampler: sampler.backendResource,
      texture: textureResource,
      samplerDescriptor: sampler.samplerDescriptor
    )

  resolved.storageImages = newSeqOfCap[GpuBackendStorageImageBinding](
    bindings.storageImages.len
  )
  for binding in bindings.storageImages:
    if binding.stage >= uint8(maxGpuStorageImageBindings) or
        binding.stage in occupiedStages:
      raise newException(
        GpuHostError,
        "GPU storage image binding stage is invalid or duplicated"
      )
    occupiedStages.incl binding.stage
    if binding.mip != 0:
      raise newException(
        GpuHostError,
        "GPU storage image mip levels are not yet supported"
      )
    let texture = host.requireGpuResource(
      namespace,
      binding.texture,
      grkTexture,
      "GPU storage image is stale invalid or belongs to another namespace"
    )
    if texture.backendResource.backendResourceIdValue() == 0:
      raise newException(GpuHostError, "GPU storage image is not backend-mapped")
    if gtuStorage notin texture.textureDescriptor.usage:
      raise newException(GpuHostError, "GPU storage image requires storage usage")
    if binding.access in {gsaWrite, gsaReadWrite}:
      host.requireGpuResourceWritable(binding.texture)
    resolved.storageImages.add GpuBackendStorageImageBinding(
      stage: binding.stage,
      texture: texture.backendResource,
      format: texture.textureDescriptor.format,
      access: binding.access,
      mip: binding.mip
    )

  resolved.storageBuffers = newSeqOfCap[GpuBackendStorageBufferBinding](
    bindings.storageBuffers.len
  )
  var storageBufferIds: seq[GpuResourceId]
  for binding in bindings.storageBuffers:
    if binding.stage >= uint8(maxGpuStorageBufferBindings) or
        binding.stage in occupiedStages:
      raise newException(
        GpuHostError,
        "GPU storage buffer binding stage is invalid or duplicated"
      )
    occupiedStages.incl binding.stage
    let buffer = host.requireGpuResource(
      namespace,
      binding.buffer,
      grkBuffer,
      "GPU storage buffer is stale invalid or belongs to another namespace"
    )
    if buffer.bufferDescriptor.role != gbrStorage:
      raise newException(GpuHostError, "GPU storage binding requires a storage buffer")
    if buffer.backendResource.backendResourceIdValue() == 0:
      raise newException(GpuHostError, "GPU storage buffer is not backend-mapped")
    if binding.buffer.resource in storageBufferIds:
      raise newException(GpuHostError, "GPU storage buffer is bound more than once")
    storageBufferIds.add binding.buffer.resource
    let declaredAccess = buffer.bufferDescriptor.storageAccess
    if binding.access != declaredAccess and declaredAccess != gsaReadWrite:
      raise newException(
        GpuHostError,
        "GPU storage buffer binding exceeds its declared access"
      )
    resolved.storageBuffers.add GpuBackendStorageBufferBinding(
      stage: binding.stage,
      buffer: buffer.backendResource,
      descriptor: buffer.bufferDescriptor,
      access: binding.access
    )
  result = move(resolved)

proc validateGpuBindingsAgainstLayout(
    layout: GpuShaderBindingLayout;
    bindings: GpuBackendBindingSet
) =
  if not layout.known:
    return
  if bindings.uniforms.len != layout.uniforms.len:
    raise newException(
      GpuHostError,
      "GPU uniform bindings do not match the typed shader layout"
    )
  if bindings.storageBuffers.len != layout.storageBuffers.len:
    raise newException(
      GpuHostError,
      "GPU storage buffer bindings do not match the typed shader layout"
    )
  if bindings.storageImages.len != layout.storageImages.len:
    raise newException(
      GpuHostError,
      "GPU storage image bindings do not match the typed shader layout"
    )

  const uniformLookupSize = maxGpuUniformBindings * 2
  var uniformByName: array[uniformLookupSize, uint8]
  for index, actual in bindings.uniforms:
    var slot = int(actual.nameId.bindingNameIdValue() mod uint64(uniformLookupSize))
    while uniformByName[slot] != 0:
      let occupied = bindings.uniforms[int(uniformByName[slot]) - 1]
      if occupied.nameId == actual.nameId:
        raise newException(GpuHostError, "GPU uniform binding name is duplicated")
      slot = (slot + 1) mod uniformLookupSize
    uniformByName[slot] = uint8(index + 1)

  for expected in layout.uniforms:
    var slot = int(expected.nameId.bindingNameIdValue() mod uint64(uniformLookupSize))
    var encodedIndex = uniformByName[slot]
    while encodedIndex != 0 and
        bindings.uniforms[int(encodedIndex) - 1].nameId != expected.nameId:
      slot = (slot + 1) mod uniformLookupSize
      encodedIndex = uniformByName[slot]
    if encodedIndex == 0:
      raise newException(
        GpuHostError,
        "GPU uniform name does not match the typed shader layout"
      )
    let actual = bindings.uniforms[int(encodedIndex) - 1]
    if actual.descriptor.uniformType != expected.uniformType:
      raise newException(
        GpuHostError,
        "GPU uniform type does not match the typed shader layout"
      )
    if actual.descriptor.arrayLength != expected.arrayLength:
      raise newException(
        GpuHostError,
        "GPU uniform array length does not match the typed shader layout"
      )

  var bufferByStage: array[maxGpuStorageBufferBindings, uint8]
  for index, actual in bindings.storageBuffers:
    bufferByStage[actual.stage] = uint8(index + 1)
  for expected in layout.storageBuffers:
    let encodedIndex = bufferByStage[expected.stage]
    if encodedIndex == 0:
      raise newException(
        GpuHostError,
        "GPU storage buffer stage does not match the typed shader layout"
      )
    let actual = bindings.storageBuffers[int(encodedIndex) - 1]
    if actual.descriptor.storageFormat != expected.format:
      raise newException(
        GpuHostError,
        "GPU storage buffer format does not match the typed shader layout"
      )
    if actual.access != expected.access:
      raise newException(
        GpuHostError,
        "GPU storage buffer access does not match the typed shader layout"
      )

  var imageByStage: array[maxGpuStorageImageBindings, uint8]
  for index, actual in bindings.storageImages:
    imageByStage[actual.stage] = uint8(index + 1)
  for expected in layout.storageImages:
    let encodedIndex = imageByStage[expected.stage]
    if encodedIndex == 0:
      raise newException(
        GpuHostError,
        "GPU storage image stage does not match the typed shader layout"
      )
    let actual = bindings.storageImages[int(encodedIndex) - 1]
    if actual.format != expected.format:
      raise newException(
        GpuHostError,
        "GPU storage image format does not match the typed shader layout"
      )
    if actual.access != expected.access:
      raise newException(
        GpuHostError,
        "GPU storage image access does not match the typed shader layout"
      )

proc validateDrawCommand(
    host: GpuHost;
    namespace: GpuNamespaceId;
    pass: GpuGraphicsPassDescriptor;
    command: GpuDrawCommand
): GpuResolvedDrawCommand =
  let pipeline = host.requireGpuResource(
    namespace,
    command.pipeline,
    grkPipeline,
    "GPU draw pipeline is stale invalid or belongs to another namespace"
  )
  if pipeline.pipelineKind != gplkGraphics or
      pipeline.backendResource.backendResourceIdValue() == 0:
    raise newException(GpuHostError, "GPU draw requires a graphics pipeline")
  let vertex = host.requireGpuResource(
    namespace,
    command.vertexBuffer,
    grkBuffer,
    "GPU vertex buffer is stale invalid or belongs to another namespace"
  )
  if vertex.bufferDescriptor.role != gbrVertex:
    raise newException(GpuHostError, "GPU draw requires a vertex buffer")
  if vertex.backendResource.backendResourceIdValue() == 0:
    raise newException(GpuHostError, "GPU vertex buffer is not backend-mapped")
  if vertex.bufferDescriptor.vertexLayout !=
      pipeline.graphicsPipelineDescriptor.vertexLayout:
    raise newException(GpuHostError, "GPU vertex layout does not match the pipeline")
  if command.vertexCount == 0:
    raise newException(GpuHostError, "GPU draw vertex count must be non-zero")
  let availableVertices =
    vertex.bufferDescriptor.byteSize div vertex.bufferDescriptor.vertexStride()
  if uint64(command.firstVertex) > availableVertices or
      uint64(command.vertexCount) > availableVertices - uint64(command.firstVertex):
    raise newException(GpuHostError, "GPU draw vertex range exceeds its buffer")

  if pass.renderTarget.isEmptyGpuHandle():
    discard
  else:
    let target = host.namespaces[namespace].resources[pass.renderTarget.resource]
    if target.renderTargetDescriptor.format !=
        pipeline.graphicsPipelineDescriptor.colorFormat:
      raise newException(
        GpuHostError,
        "GPU graphics pipeline color format does not match the render target"
      )

  var indexBackend: GpuBackendResourceId
  var indexDescriptor: GpuBufferDescriptor
  if command.indexBuffer.isEmptyGpuHandle():
    if command.firstIndex != 0 or command.indexCount != 0:
      raise newException(GpuHostError, "GPU draw index range has no index buffer")
  else:
    let index = host.requireGpuResource(
      namespace,
      command.indexBuffer,
      grkBuffer,
      "GPU index buffer is stale invalid or belongs to another namespace"
    )
    if index.bufferDescriptor.role != gbrIndex:
      raise newException(GpuHostError, "GPU draw requires an index buffer")
    if index.backendResource.backendResourceIdValue() == 0:
      raise newException(GpuHostError, "GPU index buffer is not backend-mapped")
    if command.indexCount == 0:
      raise newException(GpuHostError, "indexed GPU draw count must be non-zero")
    let availableIndices = index.bufferDescriptor.byteSize div
      index.bufferDescriptor.bufferElementBytes()
    if uint64(command.firstIndex) > availableIndices or
        uint64(command.indexCount) > availableIndices - uint64(command.firstIndex):
      raise newException(GpuHostError, "GPU draw index range exceeds its buffer")
    indexBackend = index.backendResource
    indexDescriptor = index.bufferDescriptor

  if not pass.renderTarget.isEmptyGpuHandle():
    for binding in command.bindings.textures:
      if binding.texture == pass.renderTarget:
        raise newException(
          GpuHostError, "GPU draw cannot sample its active render target"
        )
  var resolvedBindings = host.validateGpuBindings(
    namespace,
    command.bindings,
    allowStorageResources = false
  )
  let instanceCount = pipeline.graphicsPipelineDescriptor.instanceDataVec4Count
  if instanceCount == 0:
    if not command.instances.buffer.isEmptyGpuHandle() or
        command.instances.firstInstance != 0 or command.instances.instanceCount != 0:
      raise newException(GpuHostError, "GPU pipeline does not accept instance data")
  else:
    if not host.backendInfo.instancingSupported:
      raise newException(GpuHostError, "GPU backend does not support instancing")
    if command.instances.instanceCount == 0 or
        command.instances.instanceCount > maxGpuInstancesPerDraw:
      raise newException(GpuHostError, "GPU instance count is outside the limits")
    let instances = host.requireGpuResource(namespace, command.instances.buffer, grkBuffer,
      "GPU instance buffer is stale invalid or belongs to another namespace")
    let descriptor = instances.bufferDescriptor
    if descriptor.role != gbrVertex or
        descriptor.vertexLayout.len != int(instanceCount) or
        instances.backendResource.backendResourceIdValue() == 0:
      raise newException(GpuHostError, "GPU instance buffer does not match the pipeline")
    for attribute in descriptor.vertexLayout:
      if attribute.components != 4 or attribute.componentType != gvctFloat or
          attribute.normalized or attribute.asInteger:
        raise newException(GpuHostError, "GPU instance data must contain packed float32 vec4 values")
    let capacity = descriptor.byteSize div (uint64(instanceCount) * 16)
    if uint64(command.instances.firstInstance) > capacity or
        uint64(command.instances.instanceCount) > capacity - uint64(command.instances.firstInstance):
      raise newException(GpuHostError, "GPU instance range exceeds its buffer")
    resolvedBindings.instances = GpuBackendInstanceBinding(
      buffer: instances.backendResource, descriptor: descriptor,
      firstInstance: command.instances.firstInstance,
      instanceCount: command.instances.instanceCount)
  result = GpuResolvedDrawCommand(
    pipeline: pipeline.backendResource,
    vertexBuffer: vertex.backendResource,
    indexBuffer: indexBackend,
    pipelineDescriptor: pipeline.graphicsPipelineDescriptor,
    vertexDescriptor: vertex.bufferDescriptor,
    indexDescriptor: move(indexDescriptor),
    bindings: move(resolvedBindings)
  )

proc appendPresentationTextureBinding(
    host: GpuHost;
    namespace: GpuNamespaceId;
    binding: GpuPresentationTextureBinding;
    bindings: var GpuBackendBindingSet
) =
  if bindings.textures.len >= maxGpuTextureBindings:
    raise newException(GpuHostError, "GPU texture binding count exceeded")
  if binding.stage >= uint8(maxGpuTextureBindings):
    raise newException(GpuHostError, "GPU presentation texture stage is invalid")
  for existing in bindings.textures:
    if existing.stage == binding.stage:
      raise newException(
        GpuHostError, "GPU presentation texture stage is already occupied"
      )

  let sampler = host.requireGpuResource(
    namespace,
    binding.sampler,
    grkSampler,
    "GPU presentation sampler is stale invalid or belongs to another namespace"
  )
  if not host.isGpuResourceLive(binding.texture) or
      binding.texture.kind notin {grkTexture, grkRenderTarget}:
    raise newException(
      GpuHostError, "GPU presentation texture is stale or invalid"
    )
  if not host.isGpuResourcePresentationRetained(binding.texture):
    raise newException(
      GpuHostError, "GPU presentation texture must be retained by a surface"
    )
  let source = host.namespaces[binding.texture.namespace].resources[
    binding.texture.resource
  ]
  if sampler.backendResource.backendResourceIdValue() == 0 or
      source.backendResource.backendResourceIdValue() == 0:
    raise newException(
      GpuHostError, "GPU presentation texture binding is not backend-mapped"
    )
  let sourceShape = source.textureShape()
  if gtuSampled notin sourceShape.usage:
    raise newException(
      GpuHostError, "GPU presentation texture requires sampled usage"
    )
  var textureResource = source.backendResource
  if binding.texture.kind == grkRenderTarget:
    if host.backend.resolvePresentationTexture.isNil:
      raise newException(
        GpuHostError,
        "GPU backend cannot resolve a presentation RenderTarget texture"
      )
    let status = host.backend.resolvePresentationTexture(
      host.backend.context,
      source.backendResource,
      binding.texture.kind,
      textureResource
    )
    if status == gbsDeviceLost:
      host.enterDeviceLost()
    raiseForStatus(status)
    if textureResource.backendResourceIdValue() == 0:
      raise newException(
        GpuHostError, "GPU backend returned an invalid presentation texture"
      )
  bindings.textures.add GpuBackendTextureBinding(
    stage: binding.stage,
    sampler: sampler.backendResource,
    texture: textureResource,
    samplerDescriptor: sampler.samplerDescriptor
  )

proc clearGpuGraphicsPass*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    pass: GpuGraphicsPassDescriptor
) =
  ## Execute a clear-only pass in an active frame, including when a scene has
  ## no drawable objects. The backend must explicitly touch the view.
  host.requireHost()
  if host.stateValue != ghsReady or not host.activeFrame:
    raise newException(GpuHostError, "GPU clear pass requires an active frame")
  if namespace notin host.namespaces:
    raise newException(GpuHostError, "unknown GPU namespace")
  if not pass.clearColorEnabled:
    raise newException(GpuHostError, "GPU clear pass requires a clear color")
  if host.backend.beginGraphicsPass.isNil or
      host.backend.touchGraphicsPass.isNil:
    raise newException(GpuHostError, "GPU backend does not support clear-only passes")
  let target = host.validateGraphicsPass(namespace, pass)
  host.ensureGpuViewAvailable()
  host.validateGpuFrameWork(namespace, workUnits = 1)
  let viewId = host.configValue.viewIdBase + host.nextViewOffset
  let passStatus = host.backend.beginGraphicsPass(
    host.backend.context, viewId, pass, target)
  if passStatus == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(passStatus)
  inc host.nextViewOffset
  host.reserveGpuFrameWork(namespace, workUnits = 1)
  let touchStatus = host.backend.touchGraphicsPass(
    host.backend.context, viewId)
  if touchStatus == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(touchStatus)

proc submitGpuDraws*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    pass: GpuGraphicsPassDescriptor;
    commands: openArray[GpuDrawCommand]
) =
  host.requireHost()
  if host.stateValue != ghsReady or not host.activeFrame:
    raise newException(GpuHostError, "GPU draw submission requires an active frame")
  if namespace notin host.namespaces:
    raise newException(GpuHostError, "unknown GPU namespace")
  if commands.len == 0:
    raise newException(GpuHostError, "GPU draw pass cannot be empty")
  if uint64(commands.len) > uint64(high(uint32)):
    raise newException(GpuHostError, "GPU draw pass has too many commands")
  if host.backend.beginGraphicsPass.isNil or host.backend.submitDraw.isNil:
    raise newException(GpuHostError, "GPU backend does not support draw submission")

  let target = host.validateGraphicsPass(namespace, pass)
  # Reject feedback across the entire batch before resolving any source
  # RenderTarget through the backend callback.
  if not pass.renderTarget.isEmptyGpuHandle():
    for command in commands:
      for binding in command.bindings.textures:
        if binding.texture == pass.renderTarget:
          raise newException(
            GpuHostError, "GPU draw cannot sample its active render target"
          )
  var resolvedCommands = newSeqOfCap[GpuResolvedDrawCommand](commands.len)
  for command in commands:
    resolvedCommands.add host.validateDrawCommand(namespace, pass, command)
  host.ensureGpuViewAvailable()
  host.validateGpuFrameWork(namespace, workUnits = uint32(commands.len))
  let viewId = host.configValue.viewIdBase + host.nextViewOffset
  let passStatus = host.backend.beginGraphicsPass(
    host.backend.context,
    viewId,
    pass,
    target
  )
  if passStatus == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(passStatus)
  inc host.nextViewOffset
  host.reserveGpuFrameWork(namespace, workUnits = uint32(commands.len))

  for index, command in commands:
    let resolved = resolvedCommands[index]
    let status = host.backend.submitDraw(
      host.backend.context,
      viewId,
      resolved.pipeline,
      resolved.vertexBuffer,
      resolved.indexBuffer,
      resolved.pipelineDescriptor,
      resolved.vertexDescriptor,
      resolved.indexDescriptor,
      resolved.bindings,
      command
    )
    if status == gbsDeviceLost:
      host.enterDeviceLost()
    raiseForStatus(status)

proc submitGpuDraw*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    pass: GpuGraphicsPassDescriptor;
    command: GpuDrawCommand
) =
  host.submitGpuDraws(namespace, pass, [command])

proc submitGpuPresentationDraw*(
    host: GpuHost;
    compositorNamespace: GpuNamespaceId;
    pass: GpuGraphicsPassDescriptor;
    command: GpuDrawCommand;
    source: GpuPresentationTextureBinding
) =
  ## Submits one compositor draw while allowing only its presentation-retained
  ## sampled source Texture to cross a namespace boundary. All pipelines,
  ## buffers, uniforms, samplers, and optional target resources remain owned by
  ## compositorNamespace and use the ordinary validation path.
  host.requireHost()
  if host.stateValue != ghsReady or not host.activeFrame:
    raise newException(
      GpuHostError, "GPU presentation draw requires an active frame"
    )
  if compositorNamespace notin host.namespaces:
    raise newException(GpuHostError, "unknown GPU compositor namespace")
  if host.backend.beginGraphicsPass.isNil or host.backend.submitDraw.isNil:
    raise newException(
      GpuHostError, "GPU backend does not support presentation draws"
    )

  let target = host.validateGraphicsPass(compositorNamespace, pass)
  var resolved = host.validateDrawCommand(
    compositorNamespace, pass, command
  )
  host.appendPresentationTextureBinding(
    compositorNamespace, source, resolved.bindings
  )
  host.ensureGpuViewAvailable()
  host.validateGpuFrameWork(compositorNamespace, workUnits = 1)
  let viewId = host.configValue.viewIdBase + host.nextViewOffset
  let passStatus = host.backend.beginGraphicsPass(
    host.backend.context,
    viewId,
    pass,
    target
  )
  if passStatus == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(passStatus)
  inc host.nextViewOffset
  host.reserveGpuFrameWork(compositorNamespace, workUnits = 1)

  let status = host.backend.submitDraw(
    host.backend.context,
    viewId,
    resolved.pipeline,
    resolved.vertexBuffer,
    resolved.indexBuffer,
    resolved.pipelineDescriptor,
    resolved.vertexDescriptor,
    resolved.indexDescriptor,
    resolved.bindings,
    command
  )
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)

proc validateComputeCommand(
    host: GpuHost;
    namespace: GpuNamespaceId;
    command: GpuComputeCommand
): GpuResolvedComputeCommand =
  if command.groupsX == 0 or command.groupsY == 0 or command.groupsZ == 0 or
      command.groupsX > uint32(high(uint16)) or
      command.groupsY > uint32(high(uint16)) or
      command.groupsZ > uint32(high(uint16)):
    raise newException(GpuHostError, "GPU compute work group dimensions are invalid")
  let pipeline = host.requireGpuResource(
    namespace,
    command.pipeline,
    grkPipeline,
    "GPU compute pipeline is stale invalid or belongs to another namespace"
  )
  if pipeline.pipelineKind != gplkCompute or
      pipeline.backendResource.backendResourceIdValue() == 0:
    raise newException(GpuHostError, "GPU compute dispatch requires a compute pipeline")
  let bindings = host.validateGpuBindings(
    namespace,
    command.bindings,
    allowStorageResources = true
  )
  pipeline.shaderBindingLayout.validateGpuBindingsAgainstLayout(bindings)
  GpuResolvedComputeCommand(
    pipeline: pipeline.backendResource,
    bindings: bindings
  )

proc requireComputeSubmission(host: GpuHost; namespace: GpuNamespaceId) =
  host.requireHost()
  if host.stateValue != ghsReady or not host.activeFrame:
    raise newException(GpuHostError, "GPU compute dispatch requires an active frame")
  if namespace notin host.namespaces:
    raise newException(GpuHostError, "unknown GPU namespace")
  if not host.infoValue.computeSupported:
    raise newException(GpuHostError, "GPU compute dispatch is not supported")
  if host.backend.dispatch.isNil:
    raise newException(GpuHostError, "GPU backend does not support compute dispatch")

proc dispatchGpuCompute*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    command: GpuComputeCommand
) =
  host.requireComputeSubmission(namespace)
  let resolved = host.validateComputeCommand(namespace, command)

  host.ensureGpuViewAvailable()
  host.reserveGpuFrameWork(namespace, workUnits = 1)
  let status = host.backend.dispatch(
    host.backend.context,
    host.nextGpuViewId(),
    resolved.pipeline,
    resolved.bindings,
    command
  )
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)

proc dispatchGpuComputes*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    commands: openArray[GpuComputeCommand]
) =
  ## Validates the complete ordered compute sequence before its first backend
  ## dispatch. A backend or device failure may still interrupt submission, but
  ## malformed later commands and insufficient host budgets cannot create a
  ## partially submitted sequence.
  host.requireComputeSubmission(namespace)
  if commands.len == 0:
    raise newException(GpuHostError, "GPU compute batch cannot be empty")
  if uint64(commands.len) > uint64(high(uint32)):
    raise newException(GpuHostError, "GPU compute batch has too many commands")

  var resolvedCommands = newSeqOfCap[GpuResolvedComputeCommand](commands.len)
  for command in commands:
    resolvedCommands.add host.validateComputeCommand(namespace, command)
  host.ensureGpuViewsAvailable(commands.len)
  host.validateGpuFrameWork(namespace, workUnits = uint32(commands.len))
  host.reserveGpuFrameWork(namespace, workUnits = uint32(commands.len))

  for index, command in commands:
    let resolved = resolvedCommands[index]
    let status = host.backend.dispatch(
      host.backend.context,
      host.nextGpuViewId(),
      resolved.pipeline,
      resolved.bindings,
      command
    )
    if status == gbsDeviceLost:
      host.enterDeviceLost()
    raiseForStatus(status)

proc textureShape(
    entry: GpuResourceEntry
): tuple[width, height: uint32, format: GpuTextureFormat, usage: set[GpuTextureUsage]] =
  case entry.kind
  of grkTexture:
    (
      entry.textureDescriptor.width,
      entry.textureDescriptor.height,
      entry.textureDescriptor.format,
      entry.textureDescriptor.usage
    )
  of grkRenderTarget:
    (
      entry.renderTargetDescriptor.width,
      entry.renderTargetDescriptor.height,
      entry.renderTargetDescriptor.format,
      entry.renderTargetDescriptor.usage
    )
  else:
    (0'u32, 0'u32, gtfR8, {})

proc requireCopyResource(
    host: GpuHost;
    namespace: GpuNamespaceId;
    handle: GpuResourceHandle;
    source: bool
): GpuResourceEntry =
  if handle.namespace != namespace or
      handle.kind notin {grkTexture, grkRenderTarget} or
      not host.isGpuResourceLive(handle):
    raise newException(
      GpuHostError,
      if source:
        "GPU copy source is stale invalid or belongs to another namespace"
      else:
        "GPU copy destination is stale invalid or belongs to another namespace"
    )
  result = host.namespaces[namespace].resources[handle.resource]
  if result.backendResource.backendResourceIdValue() == 0:
    raise newException(GpuHostError, "GPU copy resource is not backend-mapped")

proc validateCopyBounds(
    region: GpuTextureCopyRegion;
    sourceWidth, sourceHeight, destinationWidth, destinationHeight: uint32
) =
  if region.width == 0 or region.height == 0:
    raise newException(GpuHostError, "GPU copy dimensions must be non-zero")
  if region.width > uint32(high(uint16)) or region.height > uint32(high(uint16)) or
      region.sourceX > uint32(high(uint16)) or
      region.sourceY > uint32(high(uint16)) or
      region.destinationX > uint32(high(uint16)) or
      region.destinationY > uint32(high(uint16)):
    raise newException(GpuHostError, "GPU copy region exceeds backend-neutral limits")
  if region.sourceX > sourceWidth or region.width > sourceWidth - region.sourceX or
      region.sourceY > sourceHeight or region.height > sourceHeight - region.sourceY:
    raise newException(GpuHostError, "GPU copy source region is out of bounds")
  if region.destinationX > destinationWidth or
      region.width > destinationWidth - region.destinationX or
      region.destinationY > destinationHeight or
      region.height > destinationHeight - region.destinationY:
    raise newException(GpuHostError, "GPU copy destination region is out of bounds")

proc copyGpuTexture*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    source, destination: GpuResourceHandle;
    region: GpuTextureCopyRegion
) =
  host.requireHost()
  if host.stateValue != ghsReady or not host.activeFrame:
    raise newException(GpuHostError, "GPU texture copy requires an active frame")
  if namespace notin host.namespaces:
    raise newException(GpuHostError, "unknown GPU namespace")
  if host.backend.copyTexture.isNil:
    raise newException(GpuHostError, "GPU backend does not support texture copies")
  if not host.infoValue.textureCopySupported:
    raise newException(GpuHostError, "GPU texture copies are not supported")
  if source.resource == destination.resource and source.kind == destination.kind:
    raise newException(GpuHostError, "GPU texture copy resources must be distinct")

  let sourceEntry = host.requireCopyResource(namespace, source, source = true)
  let destinationEntry = host.requireCopyResource(
    namespace, destination, source = false
  )
  host.requireGpuResourceWritable(destination)
  if destinationEntry.kind != grkTexture:
    raise newException(GpuHostError, "GPU copy destination must be a texture")
  let sourceShape = sourceEntry.textureShape()
  let destinationShape = destinationEntry.textureShape()
  if gtuBlitSource notin sourceShape.usage:
    raise newException(GpuHostError, "GPU copy source requires blit-source usage")
  if gtuBlitDestination notin destinationShape.usage:
    raise newException(
      GpuHostError, "GPU copy destination requires blit-destination usage"
    )
  if sourceShape.format != destinationShape.format:
    raise newException(GpuHostError, "GPU copy formats must match")
  region.validateCopyBounds(
    sourceShape.width,
    sourceShape.height,
    destinationShape.width,
    destinationShape.height
  )
  let copiesWholeResources =
    region.sourceX == 0 and region.sourceY == 0 and
    region.destinationX == 0 and region.destinationY == 0 and
    region.width == sourceShape.width and region.height == sourceShape.height and
    region.width == destinationShape.width and
    region.height == destinationShape.height
  if sourceEntry.rowsBottomUp != destinationEntry.rowsBottomUp and
      not copiesWholeResources:
    raise newException(
      GpuHostError,
      "GPU partial texture copies require matching row orientation"
    )

  host.ensureGpuViewAvailable()
  host.validateGpuFrameWork(namespace, workUnits = 1)
  let viewId = host.configValue.viewIdBase + host.nextViewOffset
  let status = host.backend.copyTexture(
    host.backend.context,
    viewId,
    sourceEntry.backendResource,
    sourceEntry.kind,
    destinationEntry.backendResource,
    region
  )
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)
  if copiesWholeResources:
    var namespaceEntry = host.namespaces[namespace]
    namespaceEntry.resources[destination.resource].rowsBottomUp =
      sourceEntry.rowsBottomUp
    host.namespaces[namespace] = namespaceEntry
  inc host.nextViewOffset
  host.reserveGpuFrameWork(namespace, workUnits = 1)

proc copyGpuTexture*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    source, destination: GpuResourceHandle
) =
  let sourceEntry = host.requireCopyResource(namespace, source, source = true)
  let shape = sourceEntry.textureShape()
  host.copyGpuTexture(
    namespace,
    source,
    destination,
    GpuTextureCopyRegion(width: shape.width, height: shape.height)
  )

proc requireBufferTransferResource(
    host: GpuHost;
    namespace: GpuNamespaceId;
    handle: GpuResourceHandle;
    source: bool
): GpuResourceEntry =
  if handle.namespace != namespace or handle.kind != grkBuffer or
      not host.isGpuResourceLive(handle):
    raise newException(
      GpuHostError,
      if source:
        "GPU buffer transfer source is stale invalid or belongs to another namespace"
      else:
        "GPU buffer transfer destination is stale invalid or belongs to another namespace"
    )
  result = host.namespaces[namespace].resources[handle.resource]
  if result.backendResource.backendResourceIdValue() == 0:
    raise newException(GpuHostError, "GPU buffer transfer resource is not backend-mapped")
  if result.bufferDescriptor.role != gbrStorage:
    raise newException(GpuHostError, "GPU buffer transfer requires storage buffers")

proc validateBufferCopyRegion(
    region: GpuBufferCopyRegion;
    source, destination: GpuBufferDescriptor
) =
  if region.byteCount == 0:
    raise newException(GpuHostError, "GPU buffer copy byte count must be non-zero")
  if source.storageFormat != destination.storageFormat:
    raise newException(GpuHostError, "GPU buffer copy formats must match")
  let elementBytes = source.bufferElementBytes()
  if region.sourceOffsetBytes mod elementBytes != 0 or
      region.destinationOffsetBytes mod elementBytes != 0 or
      region.byteCount mod elementBytes != 0:
    raise newException(GpuHostError, "GPU buffer copy region is not element-aligned")
  if region.sourceOffsetBytes > source.byteSize or
      region.byteCount > source.byteSize - region.sourceOffsetBytes:
    raise newException(GpuHostError, "GPU buffer copy source region is out of bounds")
  if region.destinationOffsetBytes > destination.byteSize or
      region.byteCount > destination.byteSize - region.destinationOffsetBytes:
    raise newException(GpuHostError, "GPU buffer copy destination region is out of bounds")

proc copyGpuBuffer*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    source, destination: GpuResourceHandle;
    region: GpuBufferCopyRegion
) =
  host.requireHost()
  if host.stateValue != ghsReady or not host.activeFrame:
    raise newException(GpuHostError, "GPU buffer copy requires an active frame")
  if namespace notin host.namespaces:
    raise newException(GpuHostError, "unknown GPU namespace")
  if host.backend.copyBuffer.isNil:
    raise newException(GpuHostError, "GPU backend does not support buffer copies")
  if not host.infoValue.bufferCopySupported:
    raise newException(GpuHostError, "GPU buffer copies are not supported")
  if source.resource == destination.resource:
    raise newException(GpuHostError, "GPU buffer copy resources must be distinct")

  let sourceEntry = host.requireBufferTransferResource(
    namespace, source, source = true
  )
  let destinationEntry = host.requireBufferTransferResource(
    namespace, destination, source = false
  )
  if sourceEntry.bufferDescriptor.storageAccess notin {gsaRead, gsaReadWrite}:
    raise newException(GpuHostError, "GPU buffer copy source is not shader-readable")
  if destinationEntry.bufferDescriptor.storageAccess notin {gsaWrite, gsaReadWrite}:
    raise newException(GpuHostError, "GPU buffer copy destination is not shader-writable")
  region.validateBufferCopyRegion(
    sourceEntry.bufferDescriptor,
    destinationEntry.bufferDescriptor
  )

  host.ensureGpuViewAvailable()
  host.validateGpuFrameWork(namespace, workUnits = 1)
  let viewId = host.configValue.viewIdBase + host.nextViewOffset
  let status = host.backend.copyBuffer(
    host.backend.context,
    viewId,
    sourceEntry.backendResource,
    destinationEntry.backendResource,
    region
  )
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)
  inc host.nextViewOffset
  host.reserveGpuFrameWork(namespace, workUnits = 1)

proc copyGpuBuffer*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    source, destination: GpuResourceHandle
) =
  let sourceEntry = host.requireBufferTransferResource(
    namespace, source, source = true
  )
  host.copyGpuBuffer(
    namespace,
    source,
    destination,
    GpuBufferCopyRegion(byteCount: sourceEntry.bufferDescriptor.byteSize)
  )

proc isGpuReadbackLive(host: GpuHost; handle: GpuReadbackHandle): bool =
  not host.isNil and host.stateValue != ghsClosed and
    handle.generation == host.generationValue and
    handle.namespace in host.namespaces and
    handle.readback in host.namespaces[handle.namespace].readbacks and
    host.namespaces[handle.namespace].readbacks[handle.readback].generation ==
      handle.generation

proc requestGpuReadback*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    texture: GpuResourceHandle
): GpuReadbackHandle =
  host.requireHost()
  if host.stateValue != ghsReady or not host.activeFrame:
    raise newException(GpuHostError, "GPU readback requires an active frame")
  if namespace notin host.namespaces:
    raise newException(GpuHostError, "unknown GPU namespace")
  if host.backend.requestReadback.isNil or host.backend.pollReadback.isNil:
    raise newException(GpuHostError, "GPU backend does not support readback")
  if not host.infoValue.textureReadbackSupported:
    raise newException(GpuHostError, "GPU texture readback is not supported")
  let entry = host.requireGpuResource(
    namespace,
    texture,
    grkTexture,
    "GPU readback texture is stale invalid or belongs to another namespace"
  )
  if entry.backendResource.backendResourceIdValue() == 0:
    raise newException(GpuHostError, "GPU readback texture is not backend-mapped")
  if entry.textureDescriptor.usage != {gtuBlitDestination, gtuReadback}:
    raise newException(GpuHostError, "GPU readback requires a readback texture")
  if host.namespaces[namespace].readbacks.len >= maxGpuPendingReadbacksPerNamespace:
    raise newException(GpuHostError, "GPU pending readback count exceeded")
  let bytes = entry.textureDescriptor.textureBytes()
  if bytes > uint64(high(int)):
    raise newException(GpuHostError, "GPU readback exceeds addressable memory")
  host.validateGpuFrameWork(namespace, readbackBytes = bytes, workUnits = 1)

  if host.namespaces[namespace].nextReadbackId == 0:
    raise newException(GpuHostError, "GPU readback identifier space exhausted")

  let readback = GpuReadbackEntry(
    generation: host.generationValue,
    resource: texture.resource,
    kind: grkTexture,
    textureDescriptor: entry.textureDescriptor,
    rowsBottomUp: entry.rowsBottomUp,
    data: newSeq[byte](int(bytes))
  )
  let status = host.backend.requestReadback(
    host.backend.context,
    entry.backendResource,
    entry.textureDescriptor,
    addr readback.data[0],
    bytes,
    readback.completionToken
  )
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)

  var namespaceEntry = host.namespaces[namespace]
  let id = GpuReadbackId(namespaceEntry.nextReadbackId)
  inc namespaceEntry.nextReadbackId
  namespaceEntry.readbacks[id] = readback
  inc namespaceEntry.resources[texture.resource].dependentCount
  host.namespaces[namespace] = namespaceEntry
  host.reserveGpuFrameWork(namespace, readbackBytes = bytes, workUnits = 1)
  GpuReadbackHandle(
    namespace: namespace,
    readback: id,
    generation: host.generationValue
  )

proc requestGpuBufferReadback*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    buffer: GpuResourceHandle;
    offsetBytes, byteCount: uint64
): GpuReadbackHandle =
  host.requireHost()
  if host.stateValue != ghsReady or not host.activeFrame:
    raise newException(GpuHostError, "GPU buffer readback requires an active frame")
  if namespace notin host.namespaces:
    raise newException(GpuHostError, "unknown GPU namespace")
  if host.backend.requestBufferReadback.isNil or host.backend.pollReadback.isNil:
    raise newException(GpuHostError, "GPU backend does not support buffer readback")
  if not host.infoValue.bufferReadbackSupported:
    raise newException(GpuHostError, "GPU buffer readback is not supported")
  let entry = host.requireBufferTransferResource(namespace, buffer, source = true)
  if entry.bufferDescriptor.storageAccess notin {gsaWrite, gsaReadWrite}:
    raise newException(GpuHostError, "GPU buffer readback requires shader-writable storage")
  if byteCount == 0:
    raise newException(GpuHostError, "GPU buffer readback byte count must be non-zero")
  let elementBytes = entry.bufferDescriptor.bufferElementBytes()
  if offsetBytes mod elementBytes != 0 or byteCount mod elementBytes != 0:
    raise newException(GpuHostError, "GPU buffer readback region is not element-aligned")
  if offsetBytes > entry.bufferDescriptor.byteSize or
      byteCount > entry.bufferDescriptor.byteSize - offsetBytes:
    raise newException(GpuHostError, "GPU buffer readback region is out of bounds")
  if host.namespaces[namespace].readbacks.len >= maxGpuPendingReadbacksPerNamespace:
    raise newException(GpuHostError, "GPU pending readback count exceeded")
  if byteCount > uint64(high(int)):
    raise newException(GpuHostError, "GPU buffer readback exceeds addressable memory")
  host.validateGpuFrameWork(namespace, readbackBytes = byteCount, workUnits = 1)
  if host.namespaces[namespace].nextReadbackId == 0:
    raise newException(GpuHostError, "GPU readback identifier space exhausted")

  let readback = GpuReadbackEntry(
    generation: host.generationValue,
    resource: buffer.resource,
    kind: grkBuffer,
    bufferOffsetBytes: offsetBytes,
    data: newSeq[byte](int(byteCount))
  )
  let status = host.backend.requestBufferReadback(
    host.backend.context,
    entry.backendResource,
    entry.bufferDescriptor,
    offsetBytes,
    addr readback.data[0],
    byteCount,
    readback.completionToken
  )
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)

  var namespaceEntry = host.namespaces[namespace]
  let id = GpuReadbackId(namespaceEntry.nextReadbackId)
  inc namespaceEntry.nextReadbackId
  namespaceEntry.readbacks[id] = readback
  inc namespaceEntry.resources[buffer.resource].dependentCount
  host.namespaces[namespace] = namespaceEntry
  host.reserveGpuFrameWork(namespace, readbackBytes = byteCount, workUnits = 1)
  GpuReadbackHandle(
    namespace: namespace,
    readback: id,
    generation: host.generationValue
  )

proc requestGpuBufferReadback*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    buffer: GpuResourceHandle
): GpuReadbackHandle =
  let entry = host.requireBufferTransferResource(namespace, buffer, source = true)
  host.requestGpuBufferReadback(
    namespace,
    buffer,
    offsetBytes = 0,
    byteCount = entry.bufferDescriptor.byteSize
  )

proc refreshGpuReadback(host: GpuHost; handle: GpuReadbackHandle) =
  if not host.isGpuReadbackLive(handle):
    return
  let readback = host.namespaces[handle.namespace].readbacks[handle.readback]
  if readback.ready:
    return
  var ready = false
  let status = host.backend.pollReadback(
    host.backend.context,
    readback.completionToken,
    ready
  )
  if status == gbsDeviceLost:
    host.enterDeviceLost()
  raiseForStatus(status)
  if ready:
    readback.ready = true

proc gpuReadbackState*(host: GpuHost; handle: GpuReadbackHandle): GpuReadbackState =
  if not host.isGpuReadbackLive(handle):
    return grsInvalid
  host.refreshGpuReadback(handle)
  if not host.isGpuReadbackLive(handle):
    return grsInvalid
  if host.namespaces[handle.namespace].readbacks[handle.readback].ready:
    grsReady
  else:
    grsPending

proc removeReadyReadback(entry: var GpuNamespaceEntry; readback: GpuReadbackId) =
  let resource = entry.readbacks[readback].resource
  if resource in entry.resources and entry.resources[resource].dependentCount != 0:
    dec entry.resources[resource].dependentCount
  entry.readbacks.del(readback)

proc discardReadyGpuReadback*(host: GpuHost; handle: GpuReadbackHandle): bool =
  ## Release a completed texture or buffer readback without collecting its data.
  if host.gpuReadbackState(handle) != grsReady:
    return false
  host.namespaces[handle.namespace].removeReadyReadback(handle.readback)
  true

proc normalizeReadbackRows(readback: GpuReadbackEntry; rowStride: uint32) =
  if not readback.rowsBottomUp or readback.textureDescriptor.height <= 1:
    return
  let stride = int(rowStride)
  let height = int(readback.textureDescriptor.height)
  var temporary = newSeq[byte](stride)
  for top in 0 ..< height div 2:
    let bottom = height - top - 1
    let topOffset = top * stride
    let bottomOffset = bottom * stride
    copyMem(addr temporary[0], addr readback.data[topOffset], stride)
    copyMem(addr readback.data[topOffset], addr readback.data[bottomOffset], stride)
    copyMem(addr readback.data[bottomOffset], addr temporary[0], stride)
  readback.rowsBottomUp = false

proc tryTakeGpuReadback*(
    host: GpuHost;
    handle: GpuReadbackHandle;
    data: var GpuReadbackData
): bool =
  if host.gpuReadbackState(handle) != grsReady:
    return false
  let readback = host.namespaces[handle.namespace].readbacks[handle.readback]
  if readback.kind != grkTexture:
    raise newException(GpuHostError, "GPU readback does not contain texture data")
  let rowStride = uint32(
    readback.textureDescriptor.textureBytes() div
      uint64(readback.textureDescriptor.height)
  )
  readback.normalizeReadbackRows(rowStride)
  data = GpuReadbackData(
    width: readback.textureDescriptor.width,
    height: readback.textureDescriptor.height,
    format: readback.textureDescriptor.format,
    rowStride: rowStride,
    pixels: move(readback.data)
  )
  host.namespaces[handle.namespace].removeReadyReadback(handle.readback)
  true

proc tryTakeGpuBufferReadback*(
    host: GpuHost;
    handle: GpuReadbackHandle;
    data: var GpuBufferReadbackData
): bool =
  if host.gpuReadbackState(handle) != grsReady:
    return false
  let readback = host.namespaces[handle.namespace].readbacks[handle.readback]
  if readback.kind != grkBuffer:
    raise newException(GpuHostError, "GPU readback does not contain buffer data")
  data = GpuBufferReadbackData(
    offsetBytes: readback.bufferOffsetBytes,
    bytes: move(readback.data)
  )
  host.namespaces[handle.namespace].removeReadyReadback(handle.readback)
  true

proc pendingGpuReadbackCount*(host: GpuHost; namespace: GpuNamespaceId): int =
  host.requireHost()
  if namespace notin host.namespaces:
    return 0
  host.namespaces[namespace].readbacks.len
