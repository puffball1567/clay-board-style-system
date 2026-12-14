## Retained RasterSurface -> GPU filter chain -> negotiated UI display.
## Owns the upload texture and bounded reusable output/scratch targets.
import ../core/raster_surface
import ./[gpu_canvas, gpu_direct_surface, gpu_display_surface, gpu_filter_chain, gpu_host,
  gpu_raster_texture]

type
  GpuRasterFilterDisplay* = ref object
    host: GpuHost
    namespace: GpuNamespaceId
    chain: GpuFilterChain
    upload: GpuRasterTexture
    display: GpuDisplaySurface
    scratch: array[3, GpuResourceHandle]
    outputs: seq[GpuResourceHandle]
    nextOutput: int
    lastQueuedRevisionValue: uint64
    queuedSubmission: GpuFrameSubmission
    previousQueuedRevision: uint64
    reprocessRequested: bool
    completedEpochValue: uint64
    closedValue: bool

proc defaultGpuRasterFilterDisplayConfig*(
    width, height: uint32
): GpuDisplaySurfaceConfig =
  result = defaultGpuDisplaySurfaceConfig(width, height)
  result.alphaMode = gcamPremultiplied

proc releaseTargets(surface: GpuRasterFilterDisplay) =
  if surface.isNil or surface.host.isNil:
    return
  for handle in surface.outputs:
    if surface.host.isGpuResourceLive(handle):
      discard surface.host.releaseGpuResource(handle)
  for handle in surface.scratch:
    if surface.host.isGpuResourceLive(handle):
      discard surface.host.releaseGpuResource(handle)

proc newGpuRasterFilterDisplay*(
    host: GpuHost; namespace: GpuNamespaceId;
    source: RasterSurface; chain: GpuFilterChain;
    config: GpuDisplaySurfaceConfig
): GpuRasterFilterDisplay =
  if host.isNil or not host.isReady() or not host.hasGpuNamespace(namespace):
    raise newException(ValueError,
      "GPU raster filter display requires a ready host namespace")
  if source.isNil or source.width <= 0 or source.height <= 0 or
      uint64(source.width) > uint64(high(uint32)) or
      uint64(source.height) > uint64(high(uint32)):
    raise newException(ValueError,
      "GPU raster filter display source dimensions are invalid")
  if not chain.belongsTo(host, namespace):
    raise newException(ValueError,
      "GPU raster filter chain belongs to another host namespace")
  if config.width != uint32(source.width) or
      config.height != uint32(source.height) or
      config.format != gtfRgba8 or
      config.alphaMode != gcamPremultiplied:
    raise newException(ValueError,
      "GPU raster filter display requires matching premultiplied RGBA8 configuration")
  result = GpuRasterFilterDisplay(host: host, namespace: namespace, chain: chain)
  try:
    result.display = host.newGpuRenderTargetDisplaySurface(namespace, config)
    result.upload = host.newGpuRasterTexture(namespace, source)
    for index in 0 ..< result.scratch.len:
      result.scratch[index] = host.createGpuRenderTarget(namespace,
        GpuRenderTargetDescriptor(
          width: config.width, height: config.height,
          format: gtfRgba8,
          usage: {gtuRenderTarget, gtuSampled, gtuBlitSource},
          label: "gpu-raster-filter-scratch-" & $index))
    for index in 0 ..< result.display.config().bufferCount:
      result.outputs.add host.createGpuRenderTarget(namespace,
        GpuRenderTargetDescriptor(
          width: config.width, height: config.height,
          format: gtfRgba8,
          usage: {gtuRenderTarget, gtuSampled, gtuBlitSource},
          label: "gpu-raster-filter-output-" & $index))
  except CatchableError:
    result.releaseTargets()
    if not result.upload.isNil:
      discard result.upload.closeGpuRasterTexture()
    if not result.display.isNil:
      discard result.display.closeGpuDisplaySurface()
    raise

proc isClosed*(surface: GpuRasterFilterDisplay): bool =
  surface.isNil or surface.closedValue

proc isStale*(surface: GpuRasterFilterDisplay): bool =
  surface.isClosed or not surface.host.isReady() or
    surface.upload.isStale or surface.display.isClosed or
    not surface.chain.belongsTo(surface.host, surface.namespace)

proc displaySurface*(surface: GpuRasterFilterDisplay): GpuDisplaySurface =
  if surface.isStale:
    raise newException(GpuHostError, "GPU raster filter display is stale")
  surface.display

proc source*(surface: GpuRasterFilterDisplay): RasterSurface =
  if surface.isStale:
    raise newException(GpuHostError, "GPU raster filter display is stale")
  surface.upload.source()

proc replaceSource*(
    surface: GpuRasterFilterDisplay; source: RasterSurface
): bool {.discardable.} =
  ## Switch a same-size raster input, preserving the display and Style
  ## registrations. The next queued frame uploads the complete new image.
  if surface.isStale:
    raise newException(GpuHostError, "GPU raster filter display is stale")
  if surface.upload.replaceSource(source):
    surface.lastQueuedRevisionValue = 0
    surface.queuedSubmission = nil
    return true
  false

proc replaceFilterChain*(
    surface: GpuRasterFilterDisplay; chain: GpuFilterChain
): bool {.discardable.} =
  ## Reprocess the current raster with another same-host chain on the next
  ## queued frame, without replacing the upload texture or UI display.
  if surface.isStale:
    raise newException(GpuHostError, "GPU raster filter display is stale")
  if not chain.belongsTo(surface.host, surface.namespace):
    raise newException(ValueError,
      "GPU raster filter chain belongs to another host namespace")
  if chain == surface.chain:
    return false
  surface.chain = chain
  surface.lastQueuedRevisionValue = 0
  surface.queuedSubmission = nil
  true

proc lastQueuedRevision*(surface: GpuRasterFilterDisplay): uint64 =
  if surface.isNil: 0'u64
  elif surface.queuedSubmission.submissionState == gfssRejected:
    surface.previousQueuedRevision
  else: surface.lastQueuedRevisionValue

proc settleQueuedSubmission(surface: GpuRasterFilterDisplay) =
  case surface.queuedSubmission.submissionState
  of gfssPending:
    return
  of gfssRejected:
    surface.lastQueuedRevisionValue = surface.previousQueuedRevision
    surface.reprocessRequested = true
  of gfssAccepted:
    discard
  surface.queuedSubmission = nil

proc requestReprocess*(surface: GpuRasterFilterDisplay): bool {.discardable.} =
  ## Reapply the current chain when an external GPU input changes without a
  ## new raster revision. Keep the request until a frame is actually queued.
  if surface.isStale:
    raise newException(GpuHostError, "GPU raster filter display is stale")
  surface.settleQueuedSubmission()
  if surface.reprocessRequested:
    return false
  surface.reprocessRequested = true
  true

proc completedEpoch*(surface: GpuRasterFilterDisplay): uint64 =
  ## Advances when this adapter collects a completed display frame.
  if surface.isNil: 0'u64 else: surface.completedEpochValue

proc collectGpuRasterFrame*(
    surface: GpuRasterFilterDisplay
): bool {.discardable.} =
  ## Collect once for all UI consumers, publishing fallback pixels as needed.
  if surface.isStale:
    return false
  let display = surface.display
  if not display.collectGpuDisplayFrame():
    return false
  if display.path in {gdspReadback, gdspHybrid}:
    discard display.readbackSurface().rasterSurface().publish()
  inc surface.completedEpochValue
  true

proc queueUpdatedGpuRasterFrame*(
    surface: GpuRasterFilterDisplay; frame: GpuFrameToken
): bool {.discardable.} =
  ## Called in the source host frame after publishing RasterSurface changes.
  ## Returns false for unchanged pixels or bounded display backpressure.
  if surface.isStale:
    raise newException(GpuHostError, "GPU raster filter display is stale")
  if not surface.host.isGpuFrameActive(frame):
    raise newException(GpuHostError,
      "GPU raster filter display requires its active host frame")
  surface.settleQueuedSubmission()
  let revision = surface.upload.source().revision
  if revision == surface.lastQueuedRevisionValue and
      not surface.reprocessRequested:
    return false
  let displayPath = surface.display.path()
  if displayPath in {gdspDirect, gdspHybrid} and
      surface.display.directSurface().retainedFrameCount() >=
        surface.display.config().bufferCount:
    return false
  var selected = -1
  for offset in 0 ..< surface.outputs.len:
    let index = (surface.nextOutput + offset) mod surface.outputs.len
    if not surface.host.isGpuResourcePresentationRetained(surface.outputs[index]):
      selected = index
      break
  if selected < 0:
    return false
  let output = surface.outputs[selected]
  var readbackBytes = 0'u64
  var readbackWork = 0'u32
  var readbackViews = 0
  if displayPath in {gdspReadback, gdspHybrid}:
    if surface.display.readbackSurface().pendingFrameCount() >=
        surface.display.config().bufferCount:
      return false
    if surface.host.pendingGpuReadbackCount(surface.namespace) >=
        maxGpuPendingReadbacksPerNamespace:
      raise newException(GpuHostError, "GPU pending readback count exceeded")
    let config = surface.display.config()
    readbackBytes = uint64(config.width) * uint64(config.height) *
      gpuTextureBytesPerPixel(config.format)
    readbackWork = 2
    readbackViews = 1
  let uploadPlan = surface.upload.pendingGpuRasterTextureSync()
  let filterWork = surface.chain.requiredWorkUnits()
  surface.host.validateGpuFrameWork(surface.namespace,
    transientBytes = uploadPlan.uploadedBytes,
    readbackBytes = readbackBytes,
    workUnits = uint32(uploadPlan.regionCount) + filterWork + readbackWork)
  surface.host.validateGpuViewCapacity(int(filterWork) + readbackViews)
  discard surface.upload.syncGpuRasterTexture()
  discard surface.chain.submit(surface.upload.texture(), output,
    surface.scratch, gcamStraight)
  if not surface.display.queueGpuDisplayFrame(output, frame):
    return false
  if surface.queuedSubmission.isNil:
    surface.previousQueuedRevision = surface.lastQueuedRevisionValue
    surface.queuedSubmission = surface.host.trackGpuFrameSubmission()
  surface.lastQueuedRevisionValue = revision
  surface.reprocessRequested = false
  surface.nextOutput = (selected + 1) mod surface.outputs.len
  true

proc closeGpuRasterFilterDisplay*(
    surface: GpuRasterFilterDisplay
): bool {.discardable.} =
  ## Shared outputs must be released by other presenters before closing.
  if surface.isClosed:
    return false
  if surface.host.hasActiveGpuFrame():
    raise newException(GpuHostError,
      "GPU raster filter display cannot close during a frame")
  let direct = surface.display.directSurface()
  for output in surface.outputs:
    if surface.host.isGpuResourcePresentationRetainedOutside(output, direct):
      return false
  if not surface.display.isClosed and
      not surface.display.closeGpuDisplaySurface():
    return false
  surface.releaseTargets()
  discard surface.upload.closeGpuRasterTexture()
  surface.closedValue = true
  true
