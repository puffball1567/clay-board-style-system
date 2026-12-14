import ../core/raster_surface
import ./[gpu_canvas, gpu_direct_surface, gpu_filter_chain, gpu_host]

type
  GpuDisplaySurfaceFallback* = enum
    gdsfRequireDirect,
    gdsfAllowReadback,
    gdsfRequireReadback,
    gdsfRequireHybrid

  GpuDisplaySurfacePath* = enum
    gdspDirect,
    gdspReadback,
    gdspHybrid

  GpuDisplaySurfaceConfig* = object
    width*, height*: uint32
    format*: GpuTextureFormat
    bufferCount*: int
    acceptComputeOutput*: bool
    fallback*: GpuDisplaySurfaceFallback
    alphaMode*: GpuAlphaMode
    label*: string
    maxRasterBytes*: int

  GpuDisplaySurfaceCapabilities* = object
    direct*: bool
    directLimitations*: set[GpuDirectSurfaceLimitation]
    readbackFallback*: bool
    computeOutputDirect*: bool
    format*: GpuTextureFormat
    directAlphaModes*: set[GpuAlphaMode]
    maxDirectBuffers*: int
    maxDirectWidth*, maxDirectHeight*: uint32

  GpuDisplaySurface* = ref object
    host: GpuHost
    namespace: GpuNamespaceId
    configValue: GpuDisplaySurfaceConfig
    pathValue: GpuDisplaySurfacePath
    directValue: GpuDirectSurface
    readbackValue: GpuCanvasSurface
    closedValue: bool

proc defaultGpuDisplaySurfaceConfig*(
    width, height: uint32;
    format = gtfRgba8
): GpuDisplaySurfaceConfig =
  GpuDisplaySurfaceConfig(
    width: width,
    height: height,
    format: format,
    bufferCount: DefaultGpuDirectSurfaceBuffers,
    fallback: gdsfAllowReadback,
    alphaMode: gcamStraight,
    label: "gpu-display-surface",
    maxRasterBytes: DefaultMaxRasterSurfaceBytes
  )

proc normalized(config: GpuDisplaySurfaceConfig): GpuDisplaySurfaceConfig =
  result = config
  if result.bufferCount == 0:
    result.bufferCount = DefaultGpuDirectSurfaceBuffers
  if result.label.len == 0:
    result.label = "gpu-display-surface"
  if result.maxRasterBytes == 0:
    result.maxRasterBytes = DefaultMaxRasterSurfaceBytes
  if result.width == 0 or result.height == 0:
    raise newException(ValueError, "GPU display surface dimensions must be positive")
  if result.bufferCount < MinGpuDirectSurfaceBuffers or
      result.bufferCount > MaxGpuDirectSurfaceBuffers:
    raise newException(ValueError, "GPU display surface buffer count is invalid")
  if result.label.len > maxGpuResourceLabelBytes:
    raise newException(ValueError, "GPU display surface label is too long")
  if result.maxRasterBytes <= 0:
    raise newException(ValueError, "GPU display surface raster byte limit must be positive")

proc directConfig(config: GpuDisplaySurfaceConfig): GpuDirectSurfaceConfig =
  GpuDirectSurfaceConfig(
    width: config.width,
    height: config.height,
    format: config.format,
    bufferCount: config.bufferCount,
    acceptComputeOutput: config.acceptComputeOutput,
    alphaMode: config.alphaMode,
    label: config.label
  )

proc gpuDisplaySurfaceCapabilities*(
    host: GpuHost;
    config: GpuDisplaySurfaceConfig
): GpuDisplaySurfaceCapabilities =
  if host.isNil or not host.isReady():
    return
  let resolved = config.normalized()
  let info = host.backendInfo()
  let rasterPixels = uint64(resolved.width) * uint64(resolved.height)
  let rasterSizeFits = rasterPixels <= high(uint64) div 4'u64
  let rasterBytes =
    if rasterSizeFits: rasterPixels * 4'u64
    else: high(uint64)
  result.directLimitations = host.gpuDirectSurfaceLimitations(
    resolved.directConfig()
  )
  result.direct = result.directLimitations == {}
  result.readbackFallback =
    rasterSizeFits and
    resolved.format in {gtfR8, gtfRgba8, gtfBgra8} and
    info.textureCopySupported and info.textureReadbackSupported and
    rasterBytes <= uint64(resolved.maxRasterBytes) and
    resolved.label.len + len("-readback-8") <= maxGpuResourceLabelBytes
  result.computeOutputDirect =
    result.direct and resolved.acceptComputeOutput and
    info.directComputeOutputPresentationSupported
  result.format = resolved.format
  result.directAlphaModes = info.directPresentationAlphaModes
  result.maxDirectBuffers = int(info.maxDirectPresentationBuffers)
  result.maxDirectWidth = info.maxDirectPresentationWidth
  result.maxDirectHeight = info.maxDirectPresentationHeight

proc newGpuDisplaySurface(
    host: GpuHost;
    namespace: GpuNamespaceId;
    config: GpuDisplaySurfaceConfig;
    requiresDirectRenderTarget: bool
): GpuDisplaySurface =
  if host.isNil:
    raise newException(ValueError, "GPU display surface host cannot be nil")
  if not host.isReady():
    raise newException(GpuHostError, "GPU display surface host is not ready")
  if not host.hasGpuNamespace(namespace):
    raise newException(GpuHostError, "GPU display surface namespace is unknown")
  let resolved = config.normalized()
  let capabilities = host.gpuDisplaySurfaceCapabilities(resolved)
  let directSupported = capabilities.direct and
    (not requiresDirectRenderTarget or
      host.backendInfo().directRenderTargetPresentationSupported)
  result = GpuDisplaySurface(
    host: host,
    namespace: namespace,
    configValue: resolved
  )
  if resolved.fallback == gdsfRequireHybrid:
    if not directSupported or not capabilities.readbackFallback:
      raise newException(GpuHostError,
        "GPU display hybrid path requires direct presentation and readback")
    result.pathValue = gdspHybrid
    result.directValue = host.newGpuDirectSurface(
      namespace, resolved.directConfig()
    )
    var fallbackConfig = defaultGpuCanvasConfig(
      resolved.width, resolved.height
    )
    fallbackConfig.format = resolved.format
    fallbackConfig.alphaMode = resolved.alphaMode
    fallbackConfig.readbackSlots = resolved.bufferCount
    fallbackConfig.label = resolved.label
    fallbackConfig.maxRasterBytes = resolved.maxRasterBytes
    result.readbackValue = host.newGpuCanvasSurface(namespace, fallbackConfig)
  elif directSupported and resolved.fallback != gdsfRequireReadback:
    result.pathValue = gdspDirect
    result.directValue = host.newGpuDirectSurface(
      namespace, resolved.directConfig()
    )
  elif resolved.fallback != gdsfRequireDirect and capabilities.readbackFallback:
    result.pathValue = gdspReadback
    var fallbackConfig = defaultGpuCanvasConfig(
      resolved.width, resolved.height
    )
    fallbackConfig.format = resolved.format
    fallbackConfig.alphaMode = resolved.alphaMode
    fallbackConfig.readbackSlots = resolved.bufferCount
    fallbackConfig.label = resolved.label
    fallbackConfig.maxRasterBytes = resolved.maxRasterBytes
    result.readbackValue = host.newGpuCanvasSurface(namespace, fallbackConfig)
  else:
    raise newException(
      GpuHostError,
      "GPU display surface has no compatible direct or readback path"
    )

proc newGpuDisplaySurface*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    config: GpuDisplaySurfaceConfig
): GpuDisplaySurface =
  host.newGpuDisplaySurface(namespace, config, requiresDirectRenderTarget = false)

proc newGpuRenderTargetDisplaySurface*(
    host: GpuHost;
    namespace: GpuNamespaceId;
    config: GpuDisplaySurfaceConfig
): GpuDisplaySurface =
  ## Negotiate presentation for a producer whose output is a RenderTarget.
  host.newGpuDisplaySurface(namespace, config, requiresDirectRenderTarget = true)

proc config*(surface: GpuDisplaySurface): GpuDisplaySurfaceConfig =
  if surface.isNil:
    raise newException(ValueError, "GPU display surface cannot be nil")
  surface.configValue

proc path*(surface: GpuDisplaySurface): GpuDisplaySurfacePath =
  if surface.isNil:
    raise newException(ValueError, "GPU display surface cannot be nil")
  surface.pathValue

proc directSurface*(surface: GpuDisplaySurface): GpuDirectSurface =
  if surface.isNil or surface.pathValue notin {gdspDirect, gdspHybrid}:
    return nil
  surface.directValue

proc readbackSurface*(surface: GpuDisplaySurface): GpuCanvasSurface =
  if surface.isNil or surface.pathValue notin {gdspReadback, gdspHybrid}:
    return nil
  surface.readbackValue

proc isClosed*(surface: GpuDisplaySurface): bool =
  surface.isNil or surface.closedValue

proc validateGpuDisplayFrameWork(
    surface: GpuDisplaySurface;
    filterWork = 0'u32
) =
  var workUnits = filterWork
  var views = int(filterWork)
  var readbackBytes = 0'u64
  if surface.pathValue in {gdspReadback, gdspHybrid}:
    if surface.host.pendingGpuReadbackCount(surface.namespace) >=
        maxGpuPendingReadbacksPerNamespace:
      raise newException(GpuHostError, "GPU pending readback count exceeded")
    readbackBytes = uint64(surface.configValue.width) *
      uint64(surface.configValue.height) *
      gpuTextureBytesPerPixel(surface.configValue.format)
    workUnits += 2
    inc views
  surface.host.validateGpuFrameWork(surface.namespace,
    readbackBytes = readbackBytes, workUnits = workUnits)
  surface.host.validateGpuViewCapacity(views)

proc queueGpuDisplayFrame*(
    surface: GpuDisplaySurface;
    resource: GpuResourceHandle;
    completion: GpuFrameToken
): bool {.discardable.} =
  if surface.isNil or surface.closedValue:
    return false
  case surface.pathValue
  of gdspDirect:
    surface.directValue.queueGpuDirectSurfaceFrame(resource, completion)
  of gdspReadback:
    if not surface.host.isGpuFrameActive(completion):
      raise newException(
        GpuHostError,
        "GPU readback fallback must be queued in its active source frame"
      )
    surface.readbackValue.queueGpuCanvasFrameFrom(resource)
  of gdspHybrid:
    if not surface.host.isGpuFrameActive(completion):
      raise newException(GpuHostError,
        "GPU hybrid readback must be queued in its active source frame")
    let direct = surface.directValue
    if not direct.isStale():
      if surface.readbackValue.pendingFrameCount() >=
          surface.configValue.bufferCount:
        return false
      # A full direct queue still performs its usual resource validation.
      if direct.retainedFrameCount() < surface.configValue.bufferCount:
        let sourceInfo = surface.host.gpuPresentableResourceInfo(resource)
        if gtuBlitSource notin sourceInfo.usage:
          raise newException(GpuHostError,
            "GPU copy source requires blit-source usage")
        surface.validateGpuDisplayFrameWork()
    if not direct.queueGpuDirectSurfaceFrame(resource, completion):
      return false
    try:
      if not surface.readbackValue.queueGpuCanvasFrameFrom(resource):
        discard direct.cancelGpuDirectSurfaceFrame(resource)
        return false
    except:
      discard direct.cancelGpuDirectSurfaceFrame(resource)
      raise
    true

proc submitGpuDisplayFilters(
    surface: GpuDisplaySurface;
    chain: GpuFilterChain;
    source, destination: GpuResourceHandle;
    scratch: array[3, GpuResourceHandle];
    completion: GpuFrameToken;
    sourceAlphaMode = gcamStraight
): bool =
  if surface.isNil or surface.closedValue:
    return false
  if surface.configValue.format != gtfRgba8 or
      surface.configValue.alphaMode != gcamPremultiplied:
    raise newException(ValueError,
      "GPU filtered display requires premultiplied RGBA8 configuration")
  if not chain.belongsTo(surface.host, surface.namespace):
    raise newException(ValueError,
      "GPU filtered display chain belongs to another host namespace")
  if not surface.host.isGpuFrameActive(completion):
    raise newException(GpuHostError,
      "GPU filtered display requires its active host frame")
  let outputInfo = surface.host.gpuPresentableResourceInfo(destination)
  let needsDirect = surface.pathValue in {gdspDirect, gdspHybrid}
  let needsReadback = surface.pathValue in {gdspReadback, gdspHybrid}
  if outputInfo.kind != grkRenderTarget or
      (needsReadback and gtuBlitSource notin outputInfo.usage):
    raise newException(ValueError,
      "GPU filtered display output must support the selected display path")
  if outputInfo.width != surface.configValue.width or
      outputInfo.height != surface.configValue.height:
    raise newException(GpuHostError,
      "GPU filtered display output dimensions must match the surface")
  if needsDirect and
      not surface.host.backendInfo().directRenderTargetPresentationSupported:
    raise newException(GpuHostError,
      "direct render-target presentation is unsupported")
  if needsDirect and surface.directValue.retainedFrameCount() >=
      surface.configValue.bufferCount:
    return false
  if needsReadback and surface.readbackValue.pendingFrameCount() >=
      surface.configValue.bufferCount:
    return false
  surface.validateGpuDisplayFrameWork(chain.requiredWorkUnits())
  discard chain.submit(source, destination, scratch, sourceAlphaMode)
  true

proc queueFilteredGpuDisplayFrame*(
    surface: GpuDisplaySurface;
    chain: GpuFilterChain;
    source, destination: GpuResourceHandle;
    scratch: array[3, GpuResourceHandle];
    completion: GpuFrameToken;
    sourceAlphaMode = gcamStraight
): bool {.discardable.} =
  ## Filter a GPU-owned image in the caller's frame and queue its result.
  surface.submitGpuDisplayFilters(chain, source, destination, scratch,
    completion, sourceAlphaMode) and
    surface.queueGpuDisplayFrame(destination, completion)

proc renderFilteredGpuDisplayFrame*(
    surface: GpuDisplaySurface;
    chain: GpuFilterChain;
    source, destination: GpuResourceHandle;
    scratch: array[3, GpuResourceHandle];
    drawSource: proc();
    sourceAlphaMode: GpuAlphaMode
): bool =
  ## Own the frame boundary from drawing the source through publication.
  if surface.isClosed:
    return false
  let host = surface.host
  let canvas = surface.readbackValue
  var readbackFrame = 0'u64
  try:
    let frame = host.beginGpuFrame()
    try:
      drawSource()
      if not surface.submitGpuDisplayFilters(chain, source, destination,
          scratch, frame, sourceAlphaMode):
        return false
      if not canvas.isNil:
        if not canvas.queueGpuCanvasFrameFrom(destination):
          return false
        readbackFrame = canvas.queuedFrameNumber()
    finally:
      if host.isGpuFrameActive(frame):
        host.endGpuFrame(frame)
    let direct = surface.directValue
    result = direct.isNil or
      direct.queueGpuDirectSurfaceFrame(destination, frame)
  finally:
    if not result and readbackFrame != 0 and host.isReady():
      # The backend can still be writing to the readback buffer. Drain it
      # through the normal Canvas collector without publishing its pixels.
      discard canvas.cancelGpuCanvasFrame(readbackFrame)

proc collectGpuDisplayFrame*(surface: GpuDisplaySurface): bool {.discardable.} =
  if surface.isNil or surface.closedValue:
    return false
  case surface.pathValue
  of gdspDirect:
    surface.directValue.collectGpuDirectSurfaceFrame()
  of gdspReadback:
    surface.readbackValue.collectGpuCanvasFrame()
  of gdspHybrid:
    let rasterChanged = surface.readbackValue.collectGpuCanvasFrame()
    let directChanged = surface.directValue.collectGpuDirectSurfaceFrame()
    directChanged or rasterChanged

proc closeGpuDisplaySurface*(surface: GpuDisplaySurface): bool {.discardable.} =
  ## Defer hybrid shutdown until both paths can close together.
  if surface.isNil or surface.closedValue:
    return false
  result =
    case surface.pathValue
    of gdspDirect:
      surface.directValue.closeGpuDirectSurface()
    of gdspReadback:
      surface.readbackValue.closeGpuCanvasSurface()
    of gdspHybrid:
      if surface.host.hasActiveGpuFrame() or
          not surface.readbackValue.canCloseGpuCanvasSurface():
        false
      elif not surface.directValue.closeGpuDirectSurface():
        false
      else:
        surface.readbackValue.closeGpuCanvasSurface()
  if result:
    surface.closedValue = true
