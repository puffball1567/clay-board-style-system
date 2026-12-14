## Revision-driven Motion Scene rendering into a GPU Canvas readback surface.
## Call from the UI thread; the scene and host retain their ordinary ownership.
import ../core/[geometry, raster_surface]
import ./[gpu_canvas, gpu_host, gpu_shader_builder, motion_scene,
  motion_scene_gpu]

type GpuMotionSceneCanvas* = ref object
  host: GpuHost
  namespace: GpuNamespaceId
  sceneValue: MotionScene
  canvasValue: GpuCanvasSurface
  material: GpuMotionRectMaterial
  imageMaterial: GpuMotionImageMaterial
  batch: GpuMotionRectBatch
  queuedRevision: uint64
  queuedFrameNumber: uint64
  closedValue: bool

proc defaultGpuMotionSceneCanvasConfig*(width, height: uint32): GpuCanvasConfig =
  result = defaultGpuCanvasConfig(width, height)
  result.alphaMode = gcamPremultiplied

proc isClosed*(renderer: GpuMotionSceneCanvas): bool =
  renderer.isNil or renderer.closedValue or renderer.canvasValue.isClosed

proc canvas*(renderer: GpuMotionSceneCanvas): GpuCanvasSurface =
  if renderer.isClosed:
    raise newException(ValueError, "Motion Scene GPU canvas is closed")
  renderer.canvasValue

proc scene*(renderer: GpuMotionSceneCanvas): MotionScene =
  if renderer.isNil: nil else: renderer.sceneValue

proc newGpuMotionSceneCanvas*(
    host: GpuHost; namespace: GpuNamespaceId; scene: MotionScene;
    config: GpuCanvasConfig;
    vertexArtifact, fragmentArtifact: GpuShaderArtifact;
    imageFragmentArtifact = GpuShaderArtifact()
): GpuMotionSceneCanvas =
  if scene.isNil:
    raise newException(ValueError, "Motion Scene GPU canvas requires a scene")
  let viewport = scene.snapshot.viewportSize()
  if viewport.w != float32(config.width) or
      viewport.h != float32(config.height):
    raise newException(ValueError, "Motion Scene and GPU canvas dimensions differ")
  if config.format != gtfRgba8 or config.alphaMode != gcamPremultiplied:
    raise newException(ValueError,
      "Motion Scene GPU canvas requires premultiplied RGBA8 input")
  if scene.snapshot.hasImageObjects() and imageFragmentArtifact.sourceHash == 0:
    raise newException(ValueError,
      "Motion Scene GPU images require an image shader artifact")
  result = GpuMotionSceneCanvas(host: host, namespace: namespace,
    sceneValue: scene, batch: newGpuMotionRectBatch())
  result.canvasValue = host.newGpuCanvasSurface(namespace, config)
  try:
    result.material = host.newGpuMotionRectMaterial(namespace,
      vertexArtifact, fragmentArtifact)
    if imageFragmentArtifact.sourceHash != 0:
      result.imageMaterial = host.newGpuMotionImageMaterial(namespace,
        vertexArtifact, imageFragmentArtifact)
  except CatchableError:
    if not result.imageMaterial.isNil:
      result.imageMaterial.release()
    if not result.material.isNil:
      result.material.release()
    discard result.canvasValue.closeGpuCanvasSurface()
    raise

proc queueFrame*(renderer: GpuMotionSceneCanvas): bool {.discardable.} =
  ## Submit only changed revisions. A full readback ring applies backpressure;
  ## call again after collection to render the latest scene revision.
  if renderer.isClosed or renderer.material.isClosed:
    raise newException(ValueError, "Motion Scene GPU canvas is closed")
  let revision = renderer.sceneValue.revision
  if renderer.queuedFrameNumber != 0 and renderer.queuedRevision == revision:
    return false
  let canvas = renderer.canvasValue
  let config = canvas.config()
  let viewport = renderer.sceneValue.snapshot.viewportSize()
  if viewport.w != float32(config.width) or
      viewport.h != float32(config.height):
    raise newException(ValueError, "Motion Scene and GPU canvas dimensions differ")
  if renderer.sceneValue.snapshot.hasImageObjects() and
      renderer.imageMaterial.isClosed:
    raise newException(ValueError, "Motion Scene GPU images require an image shader artifact")
  if canvas.pendingFrameCount() >= config.readbackSlots:
    if renderer.queuedFrameNumber != 0:
      discard canvas.cancelGpuCanvasFrame(renderer.queuedFrameNumber)
    return false
  discard renderer.batch.sync(renderer.host, renderer.namespace,
    renderer.sceneValue)
  let pass = GpuGraphicsPassDescriptor(
    viewport: GpuViewport(width: config.width, height: config.height),
    renderTarget: canvas.renderTarget(),
    clearColorEnabled: true,
    clearColor: GpuClearColor(alpha: 0))
  let frame = renderer.host.beginGpuFrame()
  var queued = false
  try:
    if renderer.batch.instanceBinding().instanceCount == 0:
      renderer.host.clearGpuGraphicsPass(renderer.namespace, pass)
    else:
      discard submitMotionScene(renderer.material, renderer.imageMaterial,
        renderer.batch, pass)
    queued = canvas.queueGpuCanvasFrame()
  finally:
    if renderer.host.isGpuFrameActive(frame):
      try:
        renderer.host.endGpuFrame(frame)
      except GpuHostError:
        if queued and renderer.host.isReady():
          # Let the transfer drain without publishing the rejected frame.
          discard canvas.cancelGpuCanvasFrame(canvas.queuedFrameNumber())
        raise
  if queued:
    # The previous readback stays publishable until the replacement is queued.
    if renderer.queuedFrameNumber != 0:
      discard canvas.cancelGpuCanvasFrame(renderer.queuedFrameNumber)
    renderer.queuedRevision = revision
    renderer.queuedFrameNumber = canvas.queuedFrameNumber()
  queued

proc collectFrame*(renderer: GpuMotionSceneCanvas): bool {.discardable.} =
  if renderer.isClosed:
    return false
  if not renderer.canvasValue.collectGpuCanvasFrame():
    return false
  discard renderer.canvasValue.rasterSurface().publish()
  true

proc close*(renderer: GpuMotionSceneCanvas): bool {.discardable.} =
  ## A pending readback must be collected or drained before closing.
  if renderer.isNil or renderer.closedValue:
    return false
  if not renderer.canvasValue.isClosed and
      not renderer.canvasValue.closeGpuCanvasSurface():
    return false
  renderer.batch.release()
  renderer.material.release()
  renderer.imageMaterial.release()
  renderer.closedValue = true
  true
