when not defined(cbssGpuBgfx):
  {.error: "the bgfx adapter requires -d:cbssGpuBgfx and the optional bgfxim package".}

import bgfx

import ../../core/geometry
import ../../paint/gpu_direct_compositor
import ../../runtime/gpu_direct_surface
import ../../runtime/gpu_host
import ./platform_data

type
  BgfxDirectPresentationProfile* = object
    textureSupported: bool
    renderTargetSupported: bool
    computeOutputSupported: bool
    formats: set[GpuTextureFormat]
    alphaModes: set[GpuAlphaMode]
    maxBuffers: uint8
    maxWidth, maxHeight: uint32

  BgfxBorrowedResizeProc* = proc(
    width, height, resetFlags: uint32
  ): GpuBackendStatus {.closure, raises: [].}

  BgfxHostOptions* = object
    rendererType*: bgfx_renderer_type_t
    vendorId*, deviceId*: uint16
    capabilities*: uint64
    debug*, profile*, fallback*, videoDecode*: bool
    platformData*: BgfxPlatformData
    colorFormat*: bgfx_texture_format_t
    depthStencilFormat*: bgfx_texture_format_t
    numBackBuffers*, maxFrameLatency*, debugTextScale*: uint8
    directPresentation*: BgfxDirectPresentationProfile
    flushWithoutPresent*: bool
      ## Submit offscreen frames without swapping. Requires a GpuHost
      ## configuration with presentation disabled.
    resizeBorrowed*: BgfxBorrowedResizeProc
      ## The runtime owner applies and reports a borrowed window resize.

  BgfxAdapterContext = ref object of GpuBackendContext
    options: BgfxHostOptions
    attached: bool
    owned: bool
    initialized: bool
    config: GpuHostConfig
    swapChain: bgfx_swap_chain_t
    completedFrame: uint32

  BgfxOpenGlRenderTargetSource = ref object of GpuBackendRenderTargetSource
    context: pointer
    texture: uint32

  BgfxDirectCompositeSubmission* = object
    ## Backend-authoring view valid only while BgfxDirectSubmitProc is running.
    ## Do not retain the texture handle beyond that callback.
    texture*: bgfx_texture_handle_t
    sourceKind*: GpuResourceKind
    destination*: Rect
    opacity*: float32
    alphaMode*: GpuAlphaMode
    revision*: uint64
    width*, height*: uint32
    format*: GpuTextureFormat
    context*: GpuDirectCompositeContext

  BgfxDirectSubmitProc* = proc(
    submission: BgfxDirectCompositeSubmission
  ): GpuDirectCompositeStatus {.closure.}

var activeBgfxContext: BgfxAdapterContext

proc validate(profile: BgfxDirectPresentationProfile) =
  let supported = profile.textureSupported or profile.renderTargetSupported
  if not supported:
    if profile.computeOutputSupported or profile.formats != {} or
        profile.alphaModes != {} or profile.maxBuffers != 0 or
        profile.maxWidth != 0 or profile.maxHeight != 0:
      raise newException(ValueError, "disabled bgfx direct presentation profile is inconsistent")
    return
  if profile.formats == {}:
    raise newException(ValueError, "bgfx direct presentation requires at least one texture format")
  if profile.alphaModes == {}:
    raise newException(ValueError, "bgfx direct presentation requires at least one alpha mode")
  if profile.maxBuffers < uint8(MinGpuDirectSurfaceBuffers) or
      profile.maxBuffers > uint8(MaxGpuDirectSurfaceBuffers):
    raise newException(ValueError, "bgfx direct presentation buffer count is outside CBSS limits")
  if profile.computeOutputSupported and not profile.textureSupported:
    raise newException(ValueError, "bgfx direct compute output requires texture presentation")

proc newQualifiedBgfxDirectPresentationProfile*(
    formats: set[GpuTextureFormat];
    maxBuffers = DefaultGpuDirectSurfaceBuffers;
    textureSupported = true;
    renderTargetSupported = true;
    computeOutputSupported = false;
    alphaModes: set[GpuAlphaMode] = {
      gcamStraight, gcamPremultiplied, gcamOpaque
    };
    maxWidth = 0'u32;
    maxHeight = 0'u32
): BgfxDirectPresentationProfile =
  ## Declares capabilities already qualified by the presentation owner against
  ## the real GPU renderer. Constructing this value does not perform that test.
  if maxBuffers < 0 or maxBuffers > int(high(uint8)):
    raise newException(ValueError, "bgfx direct presentation buffer count is invalid")
  result = BgfxDirectPresentationProfile(
    textureSupported: textureSupported,
    renderTargetSupported: renderTargetSupported,
    computeOutputSupported: computeOutputSupported,
    formats: formats,
    alphaModes: alphaModes,
    maxBuffers: uint8(maxBuffers),
    maxWidth: maxWidth,
    maxHeight: maxHeight
  )
  result.validate()

proc defaultBgfxHostOptions*(): BgfxHostOptions =
  BgfxHostOptions(
    rendererType: BGFX_RENDERER_TYPE_COUNT,
    vendorId: BGFX_PCI_ID_NONE,
    deviceId: 0,
    capabilities: high(uint64),
    colorFormat: BGFX_TEXTURE_FORMAT_COUNT,
    depthStencilFormat: BGFX_TEXTURE_FORMAT_COUNT
  )

proc context(value: GpuBackendContext): BgfxAdapterContext {.inline.} =
  BgfxAdapterContext(value)

proc fillBackendInfo(
    value: BgfxAdapterContext;
    info: var GpuBackendInfo
): GpuBackendStatus =
  let caps = BGFX.getCaps()
  if caps.isNil:
    return gbsUnavailable
  let name = BGFX.getRendererName(BGFX.getRendererType())
  info = GpuBackendInfo(
    rendererName: (if name.isNil: "bgfx" else: $name),
    computeSupported: (caps.supported and BGFX_CAPS_COMPUTE) != 0,
    instancingSupported: true, # Instancing is baseline in the pinned bgfx API.
    textureCopySupported: caps.limits.maxBlits != 0,
    textureReadbackSupported: true,
    bufferCopySupported: (caps.supported and BGFX_CAPS_COMPUTE) != 0,
    bufferReadbackSupported: (caps.supported and BGFX_CAPS_COMPUTE) != 0,
    directTexturePresentationSupported:
      value.options.directPresentation.textureSupported,
    directRenderTargetPresentationSupported:
      value.options.directPresentation.renderTargetSupported,
    directComputeOutputPresentationSupported:
      value.options.directPresentation.computeOutputSupported,
    directPresentationFormats: value.options.directPresentation.formats,
    directPresentationAlphaModes: value.options.directPresentation.alphaModes,
    maxDirectPresentationBuffers: value.options.directPresentation.maxBuffers,
    maxDirectPresentationWidth: value.options.directPresentation.maxWidth,
    maxDirectPresentationHeight: value.options.directPresentation.maxHeight,
    homogeneousDepth: caps.homogeneousDepth,
    originBottomLeft: caps.originBottomLeft,
    maxTextureSize: caps.limits.maxTextureSize
  )
  gbsOk

proc claimContext(value: BgfxAdapterContext; owned: bool): GpuBackendStatus =
  if not activeBgfxContext.isNil or value.attached:
    return gbsFailed
  value.attached = true
  value.owned = owned
  activeBgfxContext = value
  gbsOk

proc releaseContext(value: BgfxAdapterContext) =
  if activeBgfxContext == value:
    activeBgfxContext = nil
  value.attached = false
  value.owned = false
  value.initialized = false

proc initializeOwned(
    value: BgfxAdapterContext;
    config: GpuHostConfig;
    info: var GpuBackendInfo
): GpuBackendStatus {.raises: [].} =
  var init: bgfx_init_t
  BGFX.initCtor(addr init)
  init.type = value.options.rendererType
  init.vendorId = value.options.vendorId
  init.deviceId = value.options.deviceId
  init.capabilities = value.options.capabilities
  init.debug = value.options.debug
  init.profile = value.options.profile
  init.fallback = value.options.fallback
  init.videoDecode = value.options.videoDecode
  init.platformData = value.options.platformData.platform
  # Preserve the API-version-specific defaults established by bgfx_init_ctor.
  # Platform data contributes native handles; host options own presentation
  # formats and scheduling parameters.
  value.swapChain = init.swapChain
  value.swapChain.nwh = value.options.platformData.swapChain.nwh
  value.swapChain.ndt = value.options.platformData.swapChain.ndt
  value.swapChain.width = config.width
  value.swapChain.height = config.height
  init.reset = config.resetFlags
  if value.options.colorFormat != BGFX_TEXTURE_FORMAT_COUNT:
    value.swapChain.formatColor = value.options.colorFormat
  if value.options.depthStencilFormat != BGFX_TEXTURE_FORMAT_COUNT:
    value.swapChain.formatDepthStencil = value.options.depthStencilFormat
  if value.options.numBackBuffers != 0:
    value.swapChain.numBackBuffers = value.options.numBackBuffers
  if value.options.maxFrameLatency != 0:
    value.swapChain.maxFrameLatency = value.options.maxFrameLatency
  init.swapChain = value.swapChain

  if not BGFX.init(addr init):
    return gbsUnavailable
  value.initialized = true
  value.completedFrame = 0
  if value.options.debugTextScale != 0:
    BGFX.setDebug(
      BGFX_DEBUG_NONE,
      invalidHandle(bgfx_frame_buffer_handle_t),
      value.options.debugTextScale
    )
  result = fillBackendInfo(value, info)
  if result != gbsOk:
    BGFX.shutdown()
    value.initialized = false

proc openOwned(
    rawContext: GpuBackendContext;
    config: GpuHostConfig;
    info: var GpuBackendInfo
): GpuBackendStatus {.raises: [].} =
  let value = rawContext.context
  if value.options.flushWithoutPresent and config.presentation:
    return gbsUnsupported
  if value.claimContext(true) != gbsOk:
    return gbsFailed
  value.config = config
  result = value.initializeOwned(config, info)
  if result != gbsOk:
    value.releaseContext()

proc attachBorrowed(
    rawContext: GpuBackendContext;
    config: GpuHostConfig;
    info: var GpuBackendInfo
): GpuBackendStatus {.raises: [].} =
  let value = rawContext.context
  if value.options.flushWithoutPresent and config.presentation:
    return gbsUnsupported
  if value.claimContext(false) != gbsOk:
    return gbsFailed
  result = fillBackendInfo(value, info)
  if result != gbsOk:
    value.releaseContext()

proc beginFrame(
    rawContext: GpuBackendContext;
    frameNumber: uint64
): GpuBackendStatus {.raises: [].} =
  discard frameNumber
  if not rawContext.context.attached:
    return gbsFailed
  gbsOk

proc endFrame(
    rawContext: GpuBackendContext;
    frameNumber: uint64
): GpuBackendStatus {.raises: [].} =
  discard frameNumber
  let value = rawContext.context
  if not value.attached:
    return gbsFailed
  let flags =
    if value.options.flushWithoutPresent: BGFX_FRAME_FLUSH
    else: BGFX_FRAME_NONE
  value.completedFrame = BGFX.frame(flags)
  gbsOk

proc resize(
    rawContext: GpuBackendContext;
    width, height: uint32;
    resetFlags: uint32
): GpuBackendStatus {.raises: [].} =
  let value = rawContext.context
  if not value.attached:
    return gbsFailed
  if not value.owned:
    if value.options.resizeBorrowed.isNil:
      return gbsUnsupported
    return value.options.resizeBorrowed(width, height, resetFlags)

  value.swapChain.width = width
  value.swapChain.height = height
  BGFX.reset(resetFlags, addr value.swapChain)
  value.config.width = width
  value.config.height = height
  value.config.resetFlags = resetFlags
  gbsOk

proc restore(
    rawContext: GpuBackendContext;
    info: var GpuBackendInfo
): GpuBackendStatus {.raises: [].} =
  let value = rawContext.context
  if not value.attached:
    return gbsFailed
  if not value.owned:
    return gbsUnsupported
  if value.initialized:
    BGFX.shutdown()
    value.initialized = false
  value.initializeOwned(value.config, info)

proc bgfxTextureFormat(value: GpuTextureFormat): bgfx_texture_format_t =
  case value
  of gtfR8: BGFX_TEXTURE_FORMAT_R8
  of gtfRgba8: BGFX_TEXTURE_FORMAT_RGBA8
  of gtfBgra8: BGFX_TEXTURE_FORMAT_BGRA8
  of gtfR16F: BGFX_TEXTURE_FORMAT_R16F
  of gtfR32F: BGFX_TEXTURE_FORMAT_R32F
  of gtfRg16F: BGFX_TEXTURE_FORMAT_RG16F
  of gtfRg32F: BGFX_TEXTURE_FORMAT_RG32F
  of gtfRgba16F: BGFX_TEXTURE_FORMAT_RGBA16F
  of gtfRgba32F: BGFX_TEXTURE_FORMAT_RGBA32F

proc bgfxTextureFlags(usage: set[GpuTextureUsage]): uint64 =
  result = BGFX_TEXTURE_NONE
  if gtuRenderTarget in usage:
    result = result or BGFX_TEXTURE_RT
  if gtuStorage in usage:
    result = result or BGFX_TEXTURE_COMPUTE_WRITE
  if gtuBlitDestination in usage:
    result = result or BGFX_TEXTURE_BLIT_DST
  if gtuReadback in usage:
    result = result or BGFX_TEXTURE_READ_BACK

const
  backendResourceTagShift = 32
  backendResourcePayloadMask = 0xffff_ffff'u64
  brtTexture = 1'u64
  brtStaticVertexBuffer = 2'u64
  brtStaticIndexBuffer = 3'u64
  brtDynamicVertexBuffer = 4'u64
  brtDynamicIndexBuffer = 5'u64
  brtFrameBuffer = 6'u64
  brtShader = 7'u64
  brtProgram = 8'u64
  brtUniform = 9'u64
  brtSampler = 10'u64

proc packBackendResource(tag: uint64; handleIndex: uint16): GpuBackendResourceId =
  GpuBackendResourceId(
    (tag shl backendResourceTagShift) or (uint64(handleIndex) + 1'u64)
  )

proc unpackBackendResource(
    resource: GpuBackendResourceId
): tuple[tag: uint64, handleIndex: uint16, valid: bool] =
  let raw = resource.backendResourceIdValue()
  let payload = raw and backendResourcePayloadMask
  let tag = raw shr backendResourceTagShift
  if payload == 0 or payload > uint64(high(uint16)) + 1'u64 or tag == 0:
    return (tag, 0'u16, false)
  (tag, uint16(payload - 1'u64), true)

proc bgfxBufferHandle(
    resource: tuple[tag: uint64, handleIndex: uint16, valid: bool]
): bgfx_buffer_handle_t =
  result.idx = resource.handleIndex
  result.type = uint16(
    case resource.tag
    of brtStaticIndexBuffer: BGFX_BUFFER_HANDLE_TYPE_INDEX_BUFFER
    of brtDynamicIndexBuffer: BGFX_BUFFER_HANDLE_TYPE_DYNAMIC_INDEX_BUFFER
    of brtStaticVertexBuffer: BGFX_BUFFER_HANDLE_TYPE_VERTEX_BUFFER
    of brtDynamicVertexBuffer: BGFX_BUFFER_HANDLE_TYPE_DYNAMIC_VERTEX_BUFFER
    else: BGFX_BUFFER_HANDLE_TYPE_COUNT
  )

proc resolvePresentationTexture(
    rawContext: GpuBackendContext;
    resource: GpuBackendResourceId;
    kind: GpuResourceKind;
    textureResource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  if not rawContext.context.attached:
    return gbsInvalidConfiguration
  let decoded = resource.unpackBackendResource()
  if not decoded.valid:
    return gbsInvalidConfiguration
  case kind
  of grkTexture:
    if decoded.tag != brtTexture:
      return gbsInvalidConfiguration
    textureResource = resource
  of grkRenderTarget:
    if decoded.tag != brtFrameBuffer:
      return gbsInvalidConfiguration
    let texture = BGFX.getTexture(
      bgfx_frame_buffer_handle_t(idx: decoded.handleIndex),
      0
    )
    if not BGFX_HANDLE_IS_VALID(texture):
      return gbsFailed
    textureResource = packBackendResource(brtTexture, texture.idx)
  else:
    return gbsUnsupported
  gbsOk

proc newBgfxDirectCompositeAdapter*(
    backend: GpuBackendVTable;
    submit: BgfxDirectSubmitProc
): GpuDirectCompositeProc =
  ## Resolves CBSS's opaque bgfx resource ID only for one synchronous submit.
  ## This adapter does not advertise direct-presentation capabilities by itself;
  ## the presentation owner must first qualify the actual same-device path.
  if backend.apiVersion != gpuHostApiVersion or backend.provider != gpkBgfx or
      backend.context.isNil or not (backend.context of BgfxAdapterContext):
    raise newException(ValueError, "invalid bgfx backend for direct composition")
  if submit.isNil:
    raise newException(ValueError, "bgfx direct-composite submit callback is required")

  let value = backend.context.context()
  result = proc(request: GpuDirectCompositeRequest): GpuDirectCompositeStatus =
    if not value.attached:
      return gdcsFailed
    if request.frame.provider != gpkBgfx:
      return gdcsUnsupported

    let decoded = request.frame.backendResource.unpackBackendResource()
    if not decoded.valid:
      return gdcsFailed

    var resolvedTexture: GpuBackendResourceId
    let resolveStatus = resolvePresentationTexture(
      backend.context,
      request.frame.backendResource,
      request.frame.resource.kind,
      resolvedTexture
    )
    case resolveStatus
    of gbsOk: discard
    of gbsUnsupported: return gdcsUnsupported
    else: return gdcsFailed
    let resolved = resolvedTexture.unpackBackendResource()
    if not resolved.valid or resolved.tag != brtTexture:
      return gdcsFailed
    submit(BgfxDirectCompositeSubmission(
      texture: bgfx_texture_handle_t(idx: resolved.handleIndex),
      sourceKind: request.frame.resource.kind,
      destination: request.destination,
      opacity: request.opacity,
      alphaMode: request.frame.alphaMode,
      revision: request.frame.revision,
      width: request.frame.width,
      height: request.frame.height,
      format: request.frame.format,
      context: request.context
    ))

proc newBgfxDirectCompositor*(
    backend: GpuBackendVTable;
    capabilities: GpuDirectCompositeCapabilities;
    submit: BgfxDirectSubmitProc
): GpuDirectCompositor =
  ## Couples typed capability preflight with scoped bgfx handle resolution.
  if backend.apiVersion != gpuHostApiVersion or backend.provider != gpkBgfx or
      backend.context.isNil or not (backend.context of BgfxAdapterContext):
    raise newException(ValueError, "invalid bgfx backend for direct composition")
  var resolved = capabilities
  if gpkBgfx notin resolved.sourceProviders:
    raise newException(
      ValueError, "bgfx direct compositor must accept bgfx source resources"
    )
  resolved.sourceProviders = {gpkBgfx}

  let profile = backend.context.context().options.directPresentation
  let supportedKinds =
    (if profile.textureSupported: {grkTexture} else: {}) +
    (if profile.renderTargetSupported: {grkRenderTarget} else: {})
  if resolved.sourceKinds != supportedKinds:
    raise newException(
      ValueError,
      "bgfx direct compositor source kinds must match its qualified profile"
    )
  if resolved.sourceFormats != profile.formats:
    raise newException(
      ValueError,
      "bgfx direct compositor formats must match its qualified profile"
    )
  if resolved.alphaModes != profile.alphaModes:
    raise newException(
      ValueError,
      "bgfx direct compositor alpha modes must match its qualified profile"
    )
  if resolved.maxSourceWidth != profile.maxWidth or
      resolved.maxSourceHeight != profile.maxHeight:
    raise newException(
      ValueError,
      "bgfx direct compositor dimensions must match its qualified profile"
    )
  newGpuDirectCompositor(
    resolved,
    newBgfxDirectCompositeAdapter(backend, submit)
  )

proc bgfxVertexSemantic(value: GpuVertexSemantic): bgfx_attrib_t =
  case value
  of gvsPosition: BGFX_ATTRIB_POSITION
  of gvsNormal: BGFX_ATTRIB_NORMAL
  of gvsTangent: BGFX_ATTRIB_TANGENT
  of gvsBitangent: BGFX_ATTRIB_BITANGENT
  of gvsColor0: BGFX_ATTRIB_COLOR0
  of gvsColor1: BGFX_ATTRIB_COLOR1
  of gvsColor2: BGFX_ATTRIB_COLOR2
  of gvsColor3: BGFX_ATTRIB_COLOR3
  of gvsIndices: BGFX_ATTRIB_INDICES
  of gvsWeight: BGFX_ATTRIB_WEIGHT
  of gvsTexCoord0: BGFX_ATTRIB_TEXCOORD0
  of gvsTexCoord1: BGFX_ATTRIB_TEXCOORD1
  of gvsTexCoord2: BGFX_ATTRIB_TEXCOORD2
  of gvsTexCoord3: BGFX_ATTRIB_TEXCOORD3
  of gvsTexCoord4: BGFX_ATTRIB_TEXCOORD4
  of gvsTexCoord5: BGFX_ATTRIB_TEXCOORD5
  of gvsTexCoord6: BGFX_ATTRIB_TEXCOORD6
  of gvsTexCoord7: BGFX_ATTRIB_TEXCOORD7

proc bgfxVertexComponentType(
    value: GpuVertexComponentType
): bgfx_attrib_type_t =
  case value
  of gvctUint8: BGFX_ATTRIB_TYPE_UINT8
  of gvctInt16: BGFX_ATTRIB_TYPE_INT16
  of gvctHalf: BGFX_ATTRIB_TYPE_HALF
  of gvctFloat: BGFX_ATTRIB_TYPE_FLOAT

proc buildBgfxVertexLayout(
    descriptor: GpuBufferDescriptor;
    layout: var bgfx_vertex_layout_t
) =
  discard BGFX.vertexLayoutBegin(addr layout, BGFX.getRendererType())
  for attribute in descriptor.vertexLayout:
    discard BGFX.vertexLayoutAdd(
      addr layout,
      attribute.semantic.bgfxVertexSemantic(),
      attribute.components,
      attribute.componentType.bgfxVertexComponentType(),
      attribute.normalized,
      attribute.asInteger
    )
  BGFX.vertexLayoutEnd(addr layout)

proc bgfxIndexFlags(descriptor: GpuBufferDescriptor): uint16 =
  if descriptor.indexFormat == gifUint32: BGFX_BUFFER_INDEX32
  else: BGFX_BUFFER_NONE

proc bgfxStorageBufferFlags(descriptor: GpuBufferDescriptor): uint16 =
  result = BGFX_BUFFER_INDEX32
  case descriptor.storageAccess
  of gsaRead: result = result or BGFX_BUFFER_COMPUTE_READ
  of gsaWrite: result = result or BGFX_BUFFER_COMPUTE_WRITE
  of gsaReadWrite: result = result or BGFX_BUFFER_COMPUTE_READ_WRITE

proc createTexture(
    rawContext: GpuBackendContext;
    descriptor: GpuTextureDescriptor;
    initialData: seq[byte];
    resource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  let value = rawContext.context
  if not value.attached:
    return gbsFailed
  if descriptor.width > uint32(high(uint16)) or
      descriptor.height > uint32(high(uint16)) or
      uint64(initialData.len) > uint64(high(uint32)):
    return gbsInvalidConfiguration
  if gtuReadback in descriptor.usage and
      (gtuRenderTarget in descriptor.usage or
       gtuStorage in descriptor.usage):
    return gbsInvalidConfiguration

  let format = descriptor.format.bgfxTextureFormat()
  let flags = descriptor.usage.bgfxTextureFlags()
  if not BGFX.isTextureValid(1, false, 1, format, flags):
    return gbsUnsupported

  var memory: ptr bgfx_memory_t
  if initialData.len > 0 and descriptor.access == gtaStatic:
    memory = BGFX.copy(unsafeAddr initialData[0], uint32(initialData.len))
    if memory.isNil:
      return gbsFailed

  let handle = BGFX.createTexture2D(
    uint16(descriptor.width),
    uint16(descriptor.height),
    false,
    1,
    format,
    flags,
    memory,
    0
  )
  if not BGFX_HANDLE_IS_VALID(handle):
    return gbsFailed
  if initialData.len > 0 and descriptor.access == gtaDynamic:
    let updateMemory = BGFX.copy(
      unsafeAddr initialData[0], uint32(initialData.len)
    )
    if updateMemory.isNil:
      BGFX.destroyTexture(handle)
      return gbsFailed
    BGFX.updateTexture2D(
      handle,
      0,
      0,
      0,
      0,
      uint16(descriptor.width),
      uint16(descriptor.height),
      updateMemory,
      high(uint16)
    )
  if descriptor.label.len > 0:
    BGFX.setTextureName(
      handle,
      descriptor.label.cstring,
      int32(descriptor.label.len)
    )
  resource = packBackendResource(brtTexture, handle.idx)
  gbsOk

proc updateTexture(
    rawContext: GpuBackendContext;
    resource: GpuBackendResourceId;
    descriptor: GpuTextureDescriptor;
    region: GpuTextureUpdateRegion;
    rowStride: uint32;
    data: openArray[byte]
): GpuBackendStatus {.raises: [].} =
  let value = rawContext.context
  let decoded = resource.unpackBackendResource()
  if not value.attached or not decoded.valid or decoded.tag != brtTexture or
      descriptor.access != gtaDynamic or data.len == 0 or
      region.width == 0 or region.height == 0 or
      region.x > uint32(high(uint16)) or region.y > uint32(high(uint16)) or
      region.width > uint32(high(uint16)) or
      region.height > uint32(high(uint16)) or
      region.x > descriptor.width or region.y > descriptor.height or
      region.width > descriptor.width - region.x or
      region.height > descriptor.height - region.y:
    return gbsInvalidConfiguration

  let bytesPerPixel = descriptor.format.gpuTextureBytesPerPixel()
  let tightStride = uint64(region.width) * bytesPerPixel
  let sourceBytes = uint64(region.height - 1) * uint64(rowStride) + tightStride
  if uint64(rowStride) < tightStride or uint64(data.len) != sourceBytes:
    return gbsInvalidConfiguration

  # bgfx's pitch sentinel and pixel-based row lengths cannot encode every byte stride.
  let packRows = region.height > 1 and
    (rowStride >= uint32(high(uint16)) and uint64(rowStride) != tightStride or
      uint64(rowStride) mod bytesPerPixel != 0)
  let uploadBytes = if packRows:
      tightStride * uint64(region.height)
    else:
      sourceBytes
  if uploadBytes > uint64(high(uint32)):
    return gbsInvalidConfiguration
  var pitch: uint16
  if packRows or uint64(rowStride) == tightStride or
      rowStride >= uint32(high(uint16)):
    pitch = high(uint16)
  else:
    pitch = uint16(rowStride)

  let memory = if packRows:
      BGFX.alloc(uint32(uploadBytes))
    else:
      BGFX.copy(unsafeAddr data[0], uint32(uploadBytes))
  if memory.isNil:
    return gbsFailed
  if packRows:
    let destination = cast[ptr UncheckedArray[byte]](memory.data)
    for row in 0 ..< int(region.height):
      let sourceOffset = int(uint64(row) * uint64(rowStride))
      let destinationOffset = int(uint64(row) * tightStride)
      copyMem(addr destination[destinationOffset],
        unsafeAddr data[sourceOffset], int(tightStride))
  BGFX.updateTexture2D(
    bgfx_texture_handle_t(idx: decoded.handleIndex),
    0,
    0,
    uint16(region.x),
    uint16(region.y),
    uint16(region.width),
    uint16(region.height),
    memory,
    pitch
  )
  gbsOk

proc createBuffer(
    rawContext: GpuBackendContext;
    descriptor: GpuBufferDescriptor;
    initialData: seq[byte];
    resource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  let value = rawContext.context
  if not value.attached:
    return gbsFailed
  if descriptor.byteSize == 0 or descriptor.byteSize > uint64(high(uint32)) or
      uint64(initialData.len) > uint64(high(uint32)):
    return gbsInvalidConfiguration

  var layout: bgfx_vertex_layout_t
  case descriptor.role
  of gbrVertex:
    descriptor.buildBgfxVertexLayout(layout)
    if layout.stride == 0 or descriptor.byteSize mod uint64(layout.stride) != 0:
      return gbsInvalidConfiguration
  of gbrIndex:
    let elementBytes = if descriptor.indexFormat == gifUint16: 2'u64 else: 4'u64
    if descriptor.byteSize mod elementBytes != 0:
      return gbsInvalidConfiguration
  of gbrStorage:
    if descriptor.vertexLayout.len != 0 or descriptor.byteSize mod 4'u64 != 0:
      return gbsInvalidConfiguration

  var memory: ptr bgfx_memory_t
  if initialData.len > 0:
    memory = BGFX.copy(unsafeAddr initialData[0], uint32(initialData.len))
    if memory.isNil:
      return gbsFailed

  case descriptor.role
  of gbrVertex:
    if descriptor.access == gbaStatic:
      let handle = BGFX.createVertexBuffer(memory, addr layout, BGFX_BUFFER_NONE)
      if not BGFX_HANDLE_IS_VALID(handle):
        return gbsFailed
      if descriptor.label.len > 0:
        BGFX.setVertexBufferName(
          handle,
          descriptor.label.cstring,
          int32(descriptor.label.len)
        )
      resource = packBackendResource(brtStaticVertexBuffer, handle.idx)
    elif initialData.len > 0:
      let handle = BGFX.createDynamicVertexBufferMem(
        memory,
        addr layout,
        BGFX_BUFFER_NONE
      )
      if not BGFX_HANDLE_IS_VALID(handle):
        return gbsFailed
      resource = packBackendResource(brtDynamicVertexBuffer, handle.idx)
    else:
      let handle = BGFX.createDynamicVertexBuffer(
        uint32(descriptor.byteSize div uint64(layout.stride)),
        addr layout,
        BGFX_BUFFER_NONE
      )
      if not BGFX_HANDLE_IS_VALID(handle):
        return gbsFailed
      resource = packBackendResource(brtDynamicVertexBuffer, handle.idx)
  of gbrIndex:
    let flags = descriptor.bgfxIndexFlags()
    let elementBytes = if descriptor.indexFormat == gifUint16: 2'u64 else: 4'u64
    if descriptor.access == gbaStatic:
      let handle = BGFX.createIndexBuffer(memory, flags)
      if not BGFX_HANDLE_IS_VALID(handle):
        return gbsFailed
      if descriptor.label.len > 0:
        BGFX.setIndexBufferName(
          handle,
          descriptor.label.cstring,
          int32(descriptor.label.len)
        )
      resource = packBackendResource(brtStaticIndexBuffer, handle.idx)
    elif initialData.len > 0:
      let handle = BGFX.createDynamicIndexBufferMem(memory, flags)
      if not BGFX_HANDLE_IS_VALID(handle):
        return gbsFailed
      resource = packBackendResource(brtDynamicIndexBuffer, handle.idx)
    else:
      let handle = BGFX.createDynamicIndexBuffer(
        uint32(descriptor.byteSize div elementBytes),
        flags
      )
      if not BGFX_HANDLE_IS_VALID(handle):
        return gbsFailed
      resource = packBackendResource(brtDynamicIndexBuffer, handle.idx)
  of gbrStorage:
    let flags = descriptor.bgfxStorageBufferFlags()
    if descriptor.access == gbaStatic:
      let handle = BGFX.createIndexBuffer(memory, flags)
      if not BGFX_HANDLE_IS_VALID(handle):
        return gbsFailed
      if descriptor.label.len > 0:
        BGFX.setIndexBufferName(
          handle,
          descriptor.label.cstring,
          int32(descriptor.label.len)
        )
      resource = packBackendResource(brtStaticIndexBuffer, handle.idx)
    elif initialData.len > 0:
      let handle = BGFX.createDynamicIndexBufferMem(memory, flags)
      if not BGFX_HANDLE_IS_VALID(handle):
        return gbsFailed
      resource = packBackendResource(brtDynamicIndexBuffer, handle.idx)
    else:
      let handle = BGFX.createDynamicIndexBuffer(
        uint32(descriptor.byteSize div 4'u64),
        flags
      )
      if not BGFX_HANDLE_IS_VALID(handle):
        return gbsFailed
      resource = packBackendResource(brtDynamicIndexBuffer, handle.idx)
  gbsOk

proc updateBuffer(
    rawContext: GpuBackendContext;
    resource: GpuBackendResourceId;
    descriptor: GpuBufferDescriptor;
    offsetBytes: uint64;
    data: openArray[byte]
): GpuBackendStatus {.raises: [].} =
  let value = rawContext.context
  let decoded = resource.unpackBackendResource()
  if not value.attached or not decoded.valid or data.len == 0 or
      uint64(data.len) > uint64(high(uint32)):
    return gbsInvalidConfiguration
  if decoded.tag != brtDynamicVertexBuffer and
      decoded.tag != brtDynamicIndexBuffer:
    return gbsInvalidConfiguration
  var startElement: uint32
  case decoded.tag
  of brtDynamicVertexBuffer:
    let stride = descriptor.vertexStride()
    if stride == 0 or offsetBytes mod stride != 0:
      return gbsInvalidConfiguration
    startElement = uint32(offsetBytes div stride)
  of brtDynamicIndexBuffer:
    let elementBytes =
      if descriptor.role == gbrStorage: 4'u64
      elif descriptor.indexFormat == gifUint16: 2'u64
      else: 4'u64
    if offsetBytes mod elementBytes != 0:
      return gbsInvalidConfiguration
    startElement = uint32(offsetBytes div elementBytes)
  else:
    discard
  let memory = BGFX.copy(unsafeAddr data[0], uint32(data.len))
  if memory.isNil:
    return gbsFailed
  case decoded.tag
  of brtDynamicVertexBuffer:
    BGFX.updateDynamicVertexBuffer(
      bgfx_dynamic_vertex_buffer_handle_t(idx: decoded.handleIndex),
      startElement,
      memory
    )
  of brtDynamicIndexBuffer:
    BGFX.updateDynamicIndexBuffer(
      bgfx_dynamic_index_buffer_handle_t(idx: decoded.handleIndex),
      startElement,
      memory
    )
  else:
    discard
  gbsOk

proc createRenderTarget(
    rawContext: GpuBackendContext;
    descriptor: GpuRenderTargetDescriptor;
    resource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  let value = rawContext.context
  if not value.attached:
    return gbsFailed
  if descriptor.width == 0 or descriptor.height == 0 or
      descriptor.width > uint32(high(uint16)) or
      descriptor.height > uint32(high(uint16)) or
      gtuRenderTarget notin descriptor.usage or
      gtuReadback in descriptor.usage:
    return gbsInvalidConfiguration

  let handle = BGFX.createFrameBuffer(
    uint16(descriptor.width),
    uint16(descriptor.height),
    descriptor.format.bgfxTextureFormat(),
    descriptor.usage.bgfxTextureFlags()
  )
  if not BGFX_HANDLE_IS_VALID(handle):
    return gbsFailed
  if descriptor.label.len > 0:
    BGFX.setFrameBufferName(
      handle,
      descriptor.label.cstring,
      int32(descriptor.label.len)
    )
  resource = packBackendResource(brtFrameBuffer, handle.idx)
  gbsOk

proc importRenderTarget(
    rawContext: GpuBackendContext;
    descriptor: GpuRenderTargetDescriptor;
    source: GpuBackendRenderTargetSource;
    resource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  let value = rawContext.context
  if not value.attached or not value.owned or not value.options.flushWithoutPresent or
      BGFX.getRendererType() != BGFX_RENDERER_TYPE_OPENGL or
      not (source of BgfxOpenGlRenderTargetSource):
    return gbsUnsupported
  let image = BgfxOpenGlRenderTargetSource(source)
  if image.context.isNil or image.context != value.options.platformData.platform.context or
      image.texture == 0 or descriptor.format != gtfRgba8 or
      descriptor.usage notin [{gtuRenderTarget}, {gtuRenderTarget, gtuSampled}] or
      descriptor.width == 0 or descriptor.height == 0 or
      descriptor.width > uint32(high(uint16)) or descriptor.height > uint32(high(uint16)):
    return gbsInvalidConfiguration

  var texture = BGFX.createTexture2d(
    descriptor.width.uint16, descriptor.height.uint16, false, 1,
    BGFX_TEXTURE_FORMAT_RGBA8, BGFX_TEXTURE_RT, nil, image.texture.uint64
  )
  if not BGFX_HANDLE_IS_VALID(texture):
    return gbsFailed
  # The framebuffer owns the bgfx attachment. The OpenGL import leaves the
  # external texture name owned by the provider of the storage.
  let framebuffer = BGFX.createFrameBufferFromHandles(1, addr texture, true)
  if not BGFX_HANDLE_IS_VALID(framebuffer):
    BGFX.destroyTexture(texture)
    return gbsFailed
  if descriptor.label.len > 0:
    BGFX.setFrameBufferName(framebuffer, descriptor.label.cstring,
      int32(descriptor.label.len))
  resource = packBackendResource(brtFrameBuffer, framebuffer.idx)
  gbsOk

proc importBgfxOpenGlRenderTarget*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    descriptor: GpuRenderTargetDescriptor;
    currentContext: pointer;
    nativeTexture: uint32;
    rowsTopDown = false
): GpuResourceHandle =
  ## Backend integration entry point. The owner supplies a live RGBA8
  ## GL_TEXTURE_2D in the current context of the offscreen bgfx host.
  host.importGpuRenderTarget(namespace, descriptor, BgfxOpenGlRenderTargetSource(
    context: currentContext, texture: nativeTexture, rowsTopDown: rowsTopDown))

proc createShader(
    rawContext: GpuBackendContext;
    descriptor: GpuShaderDescriptor;
    bytecode: seq[byte];
    resource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  let value = rawContext.context
  if not value.attached or bytecode.len == 0 or
      uint64(bytecode.len) > uint64(high(uint32)):
    return gbsInvalidConfiguration
  if descriptor.stage == gssCompute:
    let caps = BGFX.getCaps()
    if caps.isNil or (caps.supported and BGFX_CAPS_COMPUTE) == 0:
      return gbsUnsupported

  let memory = BGFX.copy(unsafeAddr bytecode[0], uint32(bytecode.len))
  if memory.isNil:
    return gbsFailed
  let handle = BGFX.createShader(memory)
  if not BGFX_HANDLE_IS_VALID(handle):
    return gbsFailed
  if descriptor.label.len > 0:
    BGFX.setShaderName(
      handle,
      descriptor.label.cstring,
      int32(descriptor.label.len)
    )
  resource = packBackendResource(brtShader, handle.idx)
  gbsOk

proc bgfxUniformType(value: GpuUniformType): bgfx_uniform_type_t =
  case value
  of gutVec4: BGFX_UNIFORM_TYPE_VEC4
  of gutMat3: BGFX_UNIFORM_TYPE_MAT3
  of gutMat4: BGFX_UNIFORM_TYPE_MAT4

proc createUniform(
    rawContext: GpuBackendContext;
    descriptor: GpuUniformDescriptor;
    resource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  if not rawContext.context.attached or descriptor.name.len == 0 or
      descriptor.arrayLength == 0:
    return gbsInvalidConfiguration
  let handle = BGFX.createUniform(
    descriptor.name.cstring,
    descriptor.uniformType.bgfxUniformType(),
    descriptor.arrayLength
  )
  if not BGFX_HANDLE_IS_VALID(handle):
    return gbsFailed
  resource = packBackendResource(brtUniform, handle.idx)
  gbsOk

proc createSampler(
    rawContext: GpuBackendContext;
    descriptor: GpuSamplerDescriptor;
    resource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  if not rawContext.context.attached or descriptor.name.len == 0:
    return gbsInvalidConfiguration
  let handle = BGFX.createUniform(
    descriptor.name.cstring,
    BGFX_UNIFORM_TYPE_SAMPLER,
    1
  )
  if not BGFX_HANDLE_IS_VALID(handle):
    return gbsFailed
  resource = packBackendResource(brtSampler, handle.idx)
  gbsOk

proc createGraphicsPipeline(
    rawContext: GpuBackendContext;
    descriptor: GpuGraphicsPipelineDescriptor;
    vertexShader, fragmentShader: GpuBackendResourceId;
    resource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  discard descriptor
  let value = rawContext.context
  let vertex = vertexShader.unpackBackendResource()
  let fragment = fragmentShader.unpackBackendResource()
  if not value.attached or not vertex.valid or not fragment.valid or
      vertex.tag != brtShader or fragment.tag != brtShader:
    return gbsInvalidConfiguration
  let handle = BGFX.createProgram(
    bgfx_shader_handle_t(idx: vertex.handleIndex),
    bgfx_shader_handle_t(idx: fragment.handleIndex),
    false
  )
  if not BGFX_HANDLE_IS_VALID(handle):
    return gbsFailed
  resource = packBackendResource(brtProgram, handle.idx)
  gbsOk

proc createComputePipeline(
    rawContext: GpuBackendContext;
    descriptor: GpuComputePipelineDescriptor;
    computeShader: GpuBackendResourceId;
    resource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  discard descriptor
  let value = rawContext.context
  let compute = computeShader.unpackBackendResource()
  if not value.attached or not compute.valid or compute.tag != brtShader:
    return gbsInvalidConfiguration
  let caps = BGFX.getCaps()
  if caps.isNil or (caps.supported and BGFX_CAPS_COMPUTE) == 0:
    return gbsUnsupported
  let handle = BGFX.createComputeProgram(
    bgfx_shader_handle_t(idx: compute.handleIndex),
    false
  )
  if not BGFX_HANDLE_IS_VALID(handle):
    return gbsFailed
  resource = packBackendResource(brtProgram, handle.idx)
  gbsOk

proc bgfxBlendFactor(value: GpuBlendFactor): uint64 =
  case value
  of gbfZero: BGFX_STATE_BLEND_ZERO
  of gbfOne: BGFX_STATE_BLEND_ONE
  of gbfSourceColor: BGFX_STATE_BLEND_SRC_COLOR
  of gbfOneMinusSourceColor: BGFX_STATE_BLEND_INV_SRC_COLOR
  of gbfDestinationColor: BGFX_STATE_BLEND_DST_COLOR
  of gbfOneMinusDestinationColor: BGFX_STATE_BLEND_INV_DST_COLOR
  of gbfSourceAlpha: BGFX_STATE_BLEND_SRC_ALPHA
  of gbfOneMinusSourceAlpha: BGFX_STATE_BLEND_INV_SRC_ALPHA
  of gbfDestinationAlpha: BGFX_STATE_BLEND_DST_ALPHA
  of gbfOneMinusDestinationAlpha: BGFX_STATE_BLEND_INV_DST_ALPHA

proc bgfxBlendOperation(value: GpuBlendOperation): uint64 =
  case value
  of gboAdd: BGFX_STATE_BLEND_EQUATION_ADD
  of gboSubtract: BGFX_STATE_BLEND_EQUATION_SUB
  of gboReverseSubtract: BGFX_STATE_BLEND_EQUATION_REVSUB
  of gboMinimum: BGFX_STATE_BLEND_EQUATION_MIN
  of gboMaximum: BGFX_STATE_BLEND_EQUATION_MAX

proc bgfxDrawState(descriptor: GpuGraphicsPipelineDescriptor): uint64 =
  if gccRed in descriptor.blend.writeMask:
    result = result or BGFX_STATE_WRITE_R
  if gccGreen in descriptor.blend.writeMask:
    result = result or BGFX_STATE_WRITE_G
  if gccBlue in descriptor.blend.writeMask:
    result = result or BGFX_STATE_WRITE_B
  if gccAlpha in descriptor.blend.writeMask:
    result = result or BGFX_STATE_WRITE_A

  case descriptor.topology
  of gptTriangleList: discard
  of gptTriangleStrip: result = result or BGFX_STATE_PT_TRISTRIP
  of gptLineList: result = result or BGFX_STATE_PT_LINES
  of gptLineStrip: result = result or BGFX_STATE_PT_LINESTRIP
  of gptPointList: result = result or BGFX_STATE_PT_POINTS

  if descriptor.frontFace == gffCounterClockwise:
    result = result or BGFX_STATE_FRONT_CCW
  case descriptor.cullMode
  of gcmNone: discard
  of gcmFront:
    if descriptor.frontFace == gffCounterClockwise:
      result = result or BGFX_STATE_CULL_CCW
    else:
      result = result or BGFX_STATE_CULL_CW
  of gcmBack:
    if descriptor.frontFace == gffCounterClockwise:
      result = result or BGFX_STATE_CULL_CW
    else:
      result = result or BGFX_STATE_CULL_CCW

  if descriptor.blend.enabled:
    result = result or BGFX_STATE_BLEND_FUNC_SEPARATE(
      descriptor.blend.sourceColor.bgfxBlendFactor(),
      descriptor.blend.destinationColor.bgfxBlendFactor(),
      descriptor.blend.sourceAlpha.bgfxBlendFactor(),
      descriptor.blend.destinationAlpha.bgfxBlendFactor()
    )
    result = result or BGFX_STATE_BLEND_EQUATION_SEPARATE(
      descriptor.blend.colorOperation.bgfxBlendOperation(),
      descriptor.blend.alphaOperation.bgfxBlendOperation()
    )

proc packedClearColor(color: GpuClearColor): uint32 =
  let red = uint32(color.red * 255'f32 + 0.5'f32)
  let green = uint32(color.green * 255'f32 + 0.5'f32)
  let blue = uint32(color.blue * 255'f32 + 0.5'f32)
  let alpha = uint32(color.alpha * 255'f32 + 0.5'f32)
  (red shl 24) or (green shl 16) or (blue shl 8) or alpha

proc bgfxSamplerFlags(descriptor: GpuSamplerDescriptor): uint32 =
  template addAddress(mode: GpuSamplerAddressMode; mirror, clamp, border: uint32) =
    case mode
    of gsamRepeat: discard
    of gsamMirror: result = result or mirror
    of gsamClamp: result = result or clamp
    of gsamBorder: result = result or border

  addAddress(
    descriptor.addressU,
    BGFX_SAMPLER_U_MIRROR,
    BGFX_SAMPLER_U_CLAMP,
    BGFX_SAMPLER_U_BORDER
  )
  addAddress(
    descriptor.addressV,
    BGFX_SAMPLER_V_MIRROR,
    BGFX_SAMPLER_V_CLAMP,
    BGFX_SAMPLER_V_BORDER
  )
  addAddress(
    descriptor.addressW,
    BGFX_SAMPLER_W_MIRROR,
    BGFX_SAMPLER_W_CLAMP,
    BGFX_SAMPLER_W_BORDER
  )
  case descriptor.minFilter
  of gsfLinear: discard
  of gsfNearest: result = result or BGFX_SAMPLER_MIN_POINT
  of gsfAnisotropic: result = result or BGFX_SAMPLER_MIN_ANISOTROPIC
  case descriptor.magFilter
  of gsfLinear: discard
  of gsfNearest: result = result or BGFX_SAMPLER_MAG_POINT
  of gsfAnisotropic: result = result or BGFX_SAMPLER_MAG_ANISOTROPIC
  case descriptor.mipFilter
  of gsfLinear: discard
  of gsfNearest: result = result or BGFX_SAMPLER_MIP_POINT
  of gsfAnisotropic: discard
  result = result or BGFX_SAMPLER_BORDER_COLOR(descriptor.borderColorIndex)

proc bgfxStorageAccess(value: GpuStorageAccess): bgfx_access_t =
  case value
  of gsaRead: BGFX_ACCESS_READ
  of gsaWrite: BGFX_ACCESS_WRITE
  of gsaReadWrite: BGFX_ACCESS_READWRITE

proc applyBindings(bindings: GpuBackendBindingSet): GpuBackendStatus =
  for binding in bindings.uniforms:
    let uniform = binding.resource.unpackBackendResource()
    if not uniform.valid or uniform.tag != brtUniform or binding.values.len == 0:
      return gbsInvalidConfiguration
    BGFX.setUniform(
      bgfx_uniform_handle_t(idx: uniform.handleIndex),
      unsafeAddr binding.values[0],
      binding.descriptor.arrayLength
    )
  for binding in bindings.textures:
    let sampler = binding.sampler.unpackBackendResource()
    let texture = binding.texture.unpackBackendResource()
    if not sampler.valid or sampler.tag != brtSampler or
        not texture.valid or texture.tag != brtTexture:
      return gbsInvalidConfiguration
    BGFX.setTexture(
      binding.stage,
      bgfx_uniform_handle_t(idx: sampler.handleIndex),
      bgfx_texture_handle_t(idx: texture.handleIndex),
      binding.samplerDescriptor.bgfxSamplerFlags()
    )
  for binding in bindings.storageImages:
    let texture = binding.texture.unpackBackendResource()
    if not texture.valid or texture.tag != brtTexture:
      return gbsInvalidConfiguration
    BGFX.setImage(
      binding.stage,
      bgfx_texture_handle_t(idx: texture.handleIndex),
      binding.mip,
      binding.access.bgfxStorageAccess(),
      binding.format.bgfxTextureFormat()
    )
  for binding in bindings.storageBuffers:
    let buffer = binding.buffer.unpackBackendResource()
    if not buffer.valid or binding.descriptor.role != gbrStorage:
      return gbsInvalidConfiguration
    case buffer.tag
    of brtStaticIndexBuffer:
      BGFX.setComputeIndexBuffer(
        binding.stage,
        bgfx_index_buffer_handle_t(idx: buffer.handleIndex),
        binding.access.bgfxStorageAccess()
      )
    of brtDynamicIndexBuffer:
      BGFX.setComputeDynamicIndexBuffer(
        binding.stage,
        bgfx_dynamic_index_buffer_handle_t(idx: buffer.handleIndex),
        binding.access.bgfxStorageAccess()
      )
    else:
      return gbsInvalidConfiguration
  gbsOk

proc beginGraphicsPass(
    rawContext: GpuBackendContext;
    viewId: uint16;
    pass: GpuGraphicsPassDescriptor;
    renderTarget: GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  if not rawContext.context.attached:
    return gbsInvalidConfiguration
  let target = renderTarget.unpackBackendResource()
  if renderTarget.backendResourceIdValue() == 0:
    BGFX.setViewFrameBuffer(
      viewId,
      bgfx_frame_buffer_handle_t(idx: BGFX_INVALID_HANDLE)
    )
  elif not target.valid or target.tag != brtFrameBuffer:
    return gbsInvalidConfiguration
  else:
    BGFX.setViewFrameBuffer(
      viewId,
      bgfx_frame_buffer_handle_t(idx: target.handleIndex)
    )
  BGFX.setViewRect(
    viewId,
    int16(pass.viewport.x),
    int16(pass.viewport.y),
    uint16(pass.viewport.width),
    uint16(pass.viewport.height)
  )
  # Batches can mix pipelines with transparency. Preserve their paint order.
  BGFX.setViewMode(viewId, BGFX_VIEW_MODE_SEQUENTIAL)
  if pass.scissorEnabled:
    BGFX.setViewScissor(
      viewId,
      uint16(pass.scissor.x),
      uint16(pass.scissor.y),
      uint16(pass.scissor.width),
      uint16(pass.scissor.height)
    )
  else:
    BGFX.setViewScissor(viewId, 0, 0, 0, 0)
  if pass.clearColorEnabled:
    BGFX.setViewClear(
      viewId,
      BGFX_CLEAR_COLOR,
      pass.clearColor.packedClearColor(),
      1'f32,
      0
    )
  else:
    BGFX.setViewClear(viewId, BGFX_CLEAR_NONE, 0, 1'f32, 0)
  gbsOk

proc touchGraphicsPass(
    rawContext: GpuBackendContext;
    viewId: uint16
): GpuBackendStatus {.raises: [].} =
  if not rawContext.context.attached:
    return gbsInvalidConfiguration
  BGFX.touch(viewId)
  gbsOk

proc submitDraw(
    rawContext: GpuBackendContext;
    viewId: uint16;
    pipeline, vertexBuffer, indexBuffer: GpuBackendResourceId;
    pipelineDescriptor: GpuGraphicsPipelineDescriptor;
    vertexDescriptor, indexDescriptor: GpuBufferDescriptor;
    bindings: GpuBackendBindingSet;
    command: GpuDrawCommand
): GpuBackendStatus {.raises: [].} =
  discard vertexDescriptor
  discard indexDescriptor
  let value = rawContext.context
  let program = pipeline.unpackBackendResource()
  let vertex = vertexBuffer.unpackBackendResource()
  let index = indexBuffer.unpackBackendResource()
  if not value.attached or not program.valid or program.tag != brtProgram or
      not vertex.valid or
      (vertex.tag != brtStaticVertexBuffer and
       vertex.tag != brtDynamicVertexBuffer):
    return gbsInvalidConfiguration
  if indexBuffer.backendResourceIdValue() != 0 and
      (not index.valid or
       (index.tag != brtStaticIndexBuffer and
        index.tag != brtDynamicIndexBuffer)):
    return gbsInvalidConfiguration
  let instances = bindings.instances.buffer.unpackBackendResource()
  if bindings.instances.instanceCount > 0 and
      (not instances.valid or instances.tag notin {brtStaticVertexBuffer, brtDynamicVertexBuffer}):
    return gbsInvalidConfiguration
  let bindingStatus = bindings.applyBindings()
  if bindingStatus != gbsOk:
    return bindingStatus
  case vertex.tag
  of brtStaticVertexBuffer:
    BGFX.setVertexBuffer(
      0,
      bgfx_vertex_buffer_handle_t(idx: vertex.handleIndex),
      command.firstVertex,
      command.vertexCount
    )
  of brtDynamicVertexBuffer:
    BGFX.setDynamicVertexBuffer(
      0,
      bgfx_dynamic_vertex_buffer_handle_t(idx: vertex.handleIndex),
      command.firstVertex,
      command.vertexCount
    )
  else:
    return gbsInvalidConfiguration

  if indexBuffer.backendResourceIdValue() != 0:
    case index.tag
    of brtStaticIndexBuffer:
      BGFX.setIndexBuffer(
        bgfx_index_buffer_handle_t(idx: index.handleIndex),
        command.firstIndex,
        command.indexCount
      )
    of brtDynamicIndexBuffer:
      BGFX.setDynamicIndexBuffer(
        bgfx_dynamic_index_buffer_handle_t(idx: index.handleIndex),
        command.firstIndex,
        command.indexCount
      )
    else:
      return gbsInvalidConfiguration

  if bindings.instances.instanceCount > 0:
    case instances.tag
    of brtStaticVertexBuffer:
      BGFX.set_instance_data_from_vertex_buffer(
        bgfx_vertex_buffer_handle_t(idx: instances.handleIndex),
        bindings.instances.firstInstance, bindings.instances.instanceCount)
    of brtDynamicVertexBuffer:
      BGFX.set_instance_data_from_dynamic_vertex_buffer(
        bgfx_dynamic_vertex_buffer_handle_t(idx: instances.handleIndex),
        bindings.instances.firstInstance, bindings.instances.instanceCount)
    else:
      return gbsInvalidConfiguration

  BGFX.setState(pipelineDescriptor.bgfxDrawState(), 0)
  BGFX.submit(
    viewId,
    bgfx_program_handle_t(idx: program.handleIndex),
    command.depth,
    BGFX_DISCARD_ALL
  )
  result = gbsOk

proc dispatch(
    rawContext: GpuBackendContext;
    viewId: uint16;
    pipeline: GpuBackendResourceId;
    bindings: GpuBackendBindingSet;
    command: GpuComputeCommand
): GpuBackendStatus {.raises: [].} =
  let value = rawContext.context
  let program = pipeline.unpackBackendResource()
  if not value.attached or not program.valid or program.tag != brtProgram:
    return gbsInvalidConfiguration
  let caps = BGFX.getCaps()
  if caps.isNil or (caps.supported and BGFX_CAPS_COMPUTE) == 0:
    return gbsUnsupported
  let bindingStatus = bindings.applyBindings()
  if bindingStatus != gbsOk:
    return bindingStatus
  # bgfx keeps view state across frames and can clear a previous framebuffer
  # before a compute dispatch. This view has no graphics state.
  BGFX.resetView(viewId)
  BGFX.dispatch(
    viewId,
    bgfx_program_handle_t(idx: program.handleIndex),
    command.groupsX,
    command.groupsY,
    command.groupsZ,
    BGFX_DISCARD_ALL
  )
  gbsOk

proc copyTexture(
    rawContext: GpuBackendContext;
    viewId: uint16;
    source: GpuBackendResourceId;
    sourceKind: GpuResourceKind;
    destination: GpuBackendResourceId;
    region: GpuTextureCopyRegion
): GpuBackendStatus {.raises: [].} =
  let value = rawContext.context
  let sourceResource = source.unpackBackendResource()
  let destinationResource = destination.unpackBackendResource()
  if not value.attached or not sourceResource.valid or
      not destinationResource.valid or destinationResource.tag != brtTexture:
    return gbsInvalidConfiguration
  let caps = BGFX.getCaps()
  if caps.isNil or caps.limits.maxBlits == 0:
    return gbsUnsupported

  var sourceTexture: bgfx_texture_handle_t
  case sourceKind
  of grkTexture:
    if sourceResource.tag != brtTexture:
      return gbsInvalidConfiguration
    sourceTexture = bgfx_texture_handle_t(idx: sourceResource.handleIndex)
  of grkRenderTarget:
    if sourceResource.tag != brtFrameBuffer:
      return gbsInvalidConfiguration
    sourceTexture = BGFX.getTexture(
      bgfx_frame_buffer_handle_t(idx: sourceResource.handleIndex),
      0
    )
    if not BGFX_HANDLE_IS_VALID(sourceTexture):
      return gbsFailed
  else:
    return gbsInvalidConfiguration

  var sourceRegion, destinationRegion: bgfx_texture_region_t
  BGFX.textureRegionInit(
    addr sourceRegion,
    sourceTexture,
    uint16(region.sourceX),
    uint16(region.sourceY),
    uint16(region.width),
    uint16(region.height)
  )
  BGFX.textureRegionInit(
    addr destinationRegion,
    bgfx_texture_handle_t(idx: destinationResource.handleIndex),
    uint16(region.destinationX),
    uint16(region.destinationY),
    uint16(region.width),
    uint16(region.height)
  )
  BGFX.blit(viewId, addr destinationRegion, addr sourceRegion)
  gbsOk

proc copyBuffer(
    rawContext: GpuBackendContext;
    viewId: uint16;
    source, destination: GpuBackendResourceId;
    region: GpuBufferCopyRegion
): GpuBackendStatus {.raises: [].} =
  let value = rawContext.context
  let sourceResource = source.unpackBackendResource()
  let destinationResource = destination.unpackBackendResource()
  if not value.attached or not sourceResource.valid or
      not destinationResource.valid or
      (sourceResource.tag != brtStaticIndexBuffer and
       sourceResource.tag != brtDynamicIndexBuffer) or
      destinationResource.tag != brtDynamicIndexBuffer or
      region.sourceOffsetBytes > uint64(high(uint32)) or
      region.destinationOffsetBytes > uint64(high(uint32)) or
      region.byteCount == 0 or region.byteCount > uint64(high(uint32)):
    return gbsInvalidConfiguration

  var sourceRegion, destinationRegion: bgfx_buffer_region_t
  BGFX.bufferRegionInitBuffer(
    addr sourceRegion,
    sourceResource.bgfxBufferHandle(),
    uint32(region.sourceOffsetBytes),
    uint32(region.byteCount)
  )
  BGFX.bufferRegionInitBuffer(
    addr destinationRegion,
    destinationResource.bgfxBufferHandle(),
    uint32(region.destinationOffsetBytes),
    0
  )
  BGFX.blitBuffer(viewId, addr destinationRegion, addr sourceRegion)
  gbsOk

proc requestReadback(
    rawContext: GpuBackendContext;
    texture: GpuBackendResourceId;
    descriptor: GpuTextureDescriptor;
    destination: pointer;
    destinationBytes: uint64;
    completionToken: var uint64
): GpuBackendStatus {.raises: [].} =
  let value = rawContext.context
  let resource = texture.unpackBackendResource()
  let bytesPerPixel =
    case descriptor.format
    of gtfR8: 1'u64
    of gtfRgba8, gtfBgra8: 4'u64
    of gtfR16F: 2'u64
    of gtfR32F, gtfRg16F: 4'u64
    of gtfRg32F, gtfRgba16F: 8'u64
    of gtfRgba32F: 16'u64
  let expectedBytes = uint64(descriptor.width) * uint64(descriptor.height) *
    bytesPerPixel
  if not value.attached or not resource.valid or resource.tag != brtTexture or
      destination.isNil or destinationBytes == 0 or
      descriptor.width == 0 or descriptor.height == 0 or
      destinationBytes != expectedBytes:
    return gbsInvalidConfiguration
  var sourceRegion: bgfx_texture_region_t
  BGFX.textureRegionInit(
    addr sourceRegion,
    bgfx_texture_handle_t(idx: resource.handleIndex),
    0,
    0,
    uint16(descriptor.width),
    uint16(descriptor.height)
  )
  completionToken = uint64(BGFX.readTexture(addr sourceRegion, destination))
  gbsOk

proc requestBufferReadback(
    rawContext: GpuBackendContext;
    buffer: GpuBackendResourceId;
    descriptor: GpuBufferDescriptor;
    offsetBytes: uint64;
    destination: pointer;
    destinationBytes: uint64;
    completionToken: var uint64
): GpuBackendStatus {.raises: [].} =
  let value = rawContext.context
  let resource = buffer.unpackBackendResource()
  if not value.attached or not resource.valid or
      (resource.tag != brtStaticIndexBuffer and
       resource.tag != brtDynamicIndexBuffer) or
      descriptor.role != gbrStorage or
      descriptor.storageAccess notin {gsaWrite, gsaReadWrite} or
      destination.isNil or destinationBytes == 0 or
      offsetBytes > uint64(high(uint32)) or
      destinationBytes > uint64(high(uint32)):
    return gbsInvalidConfiguration
  var sourceRegion: bgfx_buffer_region_t
  BGFX.bufferRegionInitBuffer(
    addr sourceRegion,
    resource.bgfxBufferHandle(),
    uint32(offsetBytes),
    uint32(destinationBytes)
  )
  completionToken = uint64(BGFX.readBuffer(addr sourceRegion, destination))
  gbsOk

proc pollReadback(
    rawContext: GpuBackendContext;
    completionToken: uint64;
    ready: var bool
): GpuBackendStatus {.raises: [].} =
  let value = rawContext.context
  if not value.attached or completionToken > uint64(high(uint32)):
    return gbsInvalidConfiguration
  ready = cast[int32](value.completedFrame - uint32(completionToken)) >= 0
  gbsOk

proc destroyResource(
    rawContext: GpuBackendContext;
    resource: GpuBackendResourceId;
    kind: GpuResourceKind
) {.raises: [].} =
  let value = rawContext.context
  let decoded = resource.unpackBackendResource()
  if not value.attached or not decoded.valid:
    return
  discard kind
  case decoded.tag
  of brtTexture:
    BGFX.destroyTexture(bgfx_texture_handle_t(idx: decoded.handleIndex))
  of brtStaticVertexBuffer:
    BGFX.destroyVertexBuffer(
      bgfx_vertex_buffer_handle_t(idx: decoded.handleIndex)
    )
  of brtStaticIndexBuffer:
    BGFX.destroyIndexBuffer(bgfx_index_buffer_handle_t(idx: decoded.handleIndex))
  of brtDynamicVertexBuffer:
    BGFX.destroyDynamicVertexBuffer(
      bgfx_dynamic_vertex_buffer_handle_t(idx: decoded.handleIndex)
    )
  of brtDynamicIndexBuffer:
    BGFX.destroyDynamicIndexBuffer(
      bgfx_dynamic_index_buffer_handle_t(idx: decoded.handleIndex)
    )
  of brtFrameBuffer:
    BGFX.destroyFrameBuffer(
      bgfx_frame_buffer_handle_t(idx: decoded.handleIndex)
    )
  of brtShader:
    BGFX.destroyShader(bgfx_shader_handle_t(idx: decoded.handleIndex))
  of brtProgram:
    BGFX.destroyProgram(bgfx_program_handle_t(idx: decoded.handleIndex))
  of brtUniform, brtSampler:
    BGFX.destroyUniform(bgfx_uniform_handle_t(idx: decoded.handleIndex))
  else:
    discard

proc closeOwned(rawContext: GpuBackendContext) {.raises: [].} =
  let value = rawContext.context
  if value.attached and value.owned and value.initialized:
    BGFX.shutdown()
  value.releaseContext()

proc detachBorrowed(rawContext: GpuBackendContext) {.raises: [].} =
  rawContext.context.releaseContext()

proc newBgfxBackend*(
    options = defaultBgfxHostOptions()
): GpuBackendVTable =
  options.directPresentation.validate()
  let value = BgfxAdapterContext(options: options)
  GpuBackendVTable(
    apiVersion: gpuHostApiVersion,
    provider: gpkBgfx,
    context: value,
    openOwned: openOwned,
    attachBorrowed: attachBorrowed,
    beginFrame: beginFrame,
    endFrame: endFrame,
    resize: resize,
    restore: restore,
    createTexture: createTexture,
    updateTexture: updateTexture,
    createBuffer: createBuffer,
    updateBuffer: updateBuffer,
    createRenderTarget: createRenderTarget,
    importRenderTarget: importRenderTarget,
    createShader: createShader,
    createUniform: createUniform,
    createSampler: createSampler,
    createGraphicsPipeline: createGraphicsPipeline,
    createComputePipeline: createComputePipeline,
    beginGraphicsPass: beginGraphicsPass,
    touchGraphicsPass: touchGraphicsPass,
    submitDraw: submitDraw,
    dispatch: dispatch,
    copyTexture: copyTexture,
    copyBuffer: copyBuffer,
    requestReadback: requestReadback,
    requestBufferReadback: requestBufferReadback,
    pollReadback: pollReadback,
    resolvePresentationTexture: resolvePresentationTexture,
    destroyResource: destroyResource,
    closeOwned: closeOwned,
    detachBorrowed: detachBorrowed
  )
