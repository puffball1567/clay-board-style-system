import std/[math, options, sequtils, strutils, unittest]

import clay_board_style_system/core/[color, computed_style, custom_paint, declaration,
    diagnostics, geometry, node, raster_surface, style_resolver, style_value]
import clay_board_style_system/backends/ppm/raster
import clay_board_style_system/generated/default_properties
import clay_board_style_system/hit/hit_test
import clay_board_style_system/layout/layout
import clay_board_style_system/paint/[paint, paint_command, retained_damage]
import clay_board_style_system/paint/layer_color_filter
import clay_board_style_system/paint/gpu_direct_compositor
import clay_board_style_system/paint/gpu_host_compositor
import clay_board_style_system/runtime/animation_clock
import clay_board_style_system/runtime/button
import clay_board_style_system/runtime/gpu_canvas
import clay_board_style_system/runtime/gpu_alpha_mask
import clay_board_style_system/runtime/gpu_channel_matrix
import clay_board_style_system/runtime/gpu_composite
import clay_board_style_system/runtime/gpu_convolution
import clay_board_style_system/runtime/gpu_color_matrix
import clay_board_style_system/runtime/gpu_gaussian_blur
import clay_board_style_system/runtime/gpu_displacement
import clay_board_style_system/runtime/gpu_morphology
import clay_board_style_system/runtime/gpu_drop_shadow
import clay_board_style_system/runtime/gpu_filter_chain
import clay_board_style_system/runtime/gpu_filter_display
import clay_board_style_system/runtime/gpu_raster_filter_display
import clay_board_style_system/runtime/gpu_raster_filter_display_ui
import clay_board_style_system/runtime/gpu_canvas_ui
import clay_board_style_system/runtime/gpu_direct_surface
import clay_board_style_system/runtime/gpu_display_surface
import clay_board_style_system/runtime/gpu_display_surface_ui
import clay_board_style_system/runtime/gpu_host
import clay_board_style_system/runtime/gpu_shader_builder
import clay_board_style_system/runtime/frame_scheduler
import clay_board_style_system/runtime/[motion_scene, motion_scene_gpu]
import clay_board_style_system/runtime/[motion_scene_gpu_canvas,
  motion_scene_gpu_canvas_ui, motion_scene_gpu_direct,
  motion_scene_gpu_direct_ui, motion_scene_gpu_filter_display,
  motion_scene_gpu_filter_display_ui, motion_scene_timeline,
  motion_scene_timeline_gpu_ui]
import clay_board_style_system/runtime/gpu_raster_texture
import clay_board_style_system/runtime/[invalidation, ui_root]

proc boxFor(layout: LayoutResult; node: NodeId): LayoutBox =
  for item in layout.boxes:
    if item.node == node:
      return item
  raise newException(ValueError, "layout box was not found")

type MockPendingReadbackWrite = object
  token: uint64
  destination: pointer
  destinationBytes: uint64
  firstByte: int

type MockGpuContext = ref object of GpuBackendContext
  instancingSupported: bool
  openStatus: GpuBackendStatus
  beginStatus: GpuBackendStatus
  endStatus: GpuBackendStatus
  resizeStatus: GpuBackendStatus
  restoreStatus: GpuBackendStatus
  createTextureStatus: GpuBackendStatus
  updateTextureStatus: GpuBackendStatus
  createBufferStatus: GpuBackendStatus
  updateBufferStatus: GpuBackendStatus
  createRenderTargetStatus: GpuBackendStatus
  createShaderStatus: GpuBackendStatus
  createUniformStatus: GpuBackendStatus
  createSamplerStatus: GpuBackendStatus
  createGraphicsPipelineStatus: GpuBackendStatus
  createComputePipelineStatus: GpuBackendStatus
  beginGraphicsPassStatus: GpuBackendStatus
  touchGraphicsPassStatus: GpuBackendStatus
  submitDrawStatus: GpuBackendStatus
  dispatchStatus: GpuBackendStatus
  copyTextureStatus: GpuBackendStatus
  copyBufferStatus: GpuBackendStatus
  requestReadbackStatus: GpuBackendStatus
  requestBufferReadbackStatus: GpuBackendStatus
  pollReadbackStatus: GpuBackendStatus
  failReadbackPoll: int
  resolvePresentationTextureStatus: GpuBackendStatus
  ownedOpens: int
  borrowedAttaches: int
  begins: int
  ends: int
  resizes: int
  restores: int
  ownedCloses: int
  borrowedDetaches: int
  textureCreates: int
  textureUpdates: int
  bufferCreates: int
  bufferUpdates: int
  renderTargetCreates: int
  shaderCreates: int
  uniformCreates: int
  samplerCreates: int
  graphicsPipelineCreates: int
  computePipelineCreates: int
  graphicsPassBegins: int
  graphicsPassTouches: int
  drawSubmits: int
  computeDispatches: int
  textureCopies: int
  bufferCopies: int
  readbackRequests: int
  bufferReadbackRequests: int
  readbackPolls: int
  presentationTextureResolves: int
  resourceDestroys: int
  nextBackendResource: uint64
  lastTexture: GpuTextureDescriptor
  lastTextureDataBytes: int
  lastTextureUpdateRegion: GpuTextureUpdateRegion
  lastTextureUpdateRowStride: uint32
  lastTextureUpdateBytes: int
  lastTextureUpdateData: seq[byte]
  lastBuffer: GpuBufferDescriptor
  lastBufferDataBytes: int
  lastBufferUpdateOffset: uint64
  lastBufferUpdateBytes: int
  lastBufferUpdateData: seq[byte]
  lastRenderTarget: GpuRenderTargetDescriptor
  lastShader: GpuShaderDescriptor
  lastUniform: GpuUniformDescriptor
  lastSampler: GpuSamplerDescriptor
  lastShaderBytecodeBytes: int
  lastGraphicsPipeline: GpuGraphicsPipelineDescriptor
  lastComputePipeline: GpuComputePipelineDescriptor
  lastPipelineShaders: seq[uint64]
  lastViewId: uint16
  lastGraphicsPass: GpuGraphicsPassDescriptor
  lastDrawCommand: GpuDrawCommand
  drawCommands: seq[GpuDrawCommand]
  lastComputeCommand: GpuComputeCommand
  lastBindings: GpuBackendBindingSet
  lastCopyRegion: GpuTextureCopyRegion
  lastBufferCopyRegion: GpuBufferCopyRegion
  lastCopySourceKind: GpuResourceKind
  lastReadbackBytes: uint64
  lastBufferReadbackOffset: uint64
  readbackReady: bool
  nextCompletionToken: uint64
  readbackSeed: int
  deferReadbackWrites: bool
  flushDeferredReadbacksOnClose: bool
  flushDeferredReadbacksOnRestore: bool
  pendingReadbackWrites: seq[MockPendingReadbackWrite]
  copySupported: bool
  readbackSupported: bool
  bufferCopySupported: bool
  bufferReadbackSupported: bool
  directTextureSupported: bool
  directRenderTargetSupported: bool
  directComputeOutputSupported: bool
  directFormats: set[GpuTextureFormat]
  directAlphaModes: set[GpuAlphaMode]
  maxDirectBuffers: uint8
  maxDirectWidth, maxDirectHeight: uint32
  originBottomLeft: bool
  lastSubmissionResources: seq[uint64]
  destroyedResources: seq[uint64]
  width, height: uint32

proc mock(context: GpuBackendContext): MockGpuContext {.inline.} =
  MockGpuContext(context)

proc writePendingReadback(pending: MockPendingReadbackWrite) =
  let bytes = cast[ptr UncheckedArray[byte]](pending.destination)
  for index in 0 ..< int(pending.destinationBytes):
    bytes[index] = byte((pending.firstByte + index) mod 251)

proc retainOrWriteReadback(
    state: MockGpuContext;
    destination: pointer;
    destinationBytes, token: uint64;
    firstByte: int
) =
  let pending = MockPendingReadbackWrite(
    token: token,
    destination: destination,
    destinationBytes: destinationBytes,
    firstByte: firstByte
  )
  if state.deferReadbackWrites:
    state.pendingReadbackWrites.add pending
  else:
    pending.writePendingReadback()

proc completePendingReadback(state: MockGpuContext; token: uint64) =
  for index, pending in state.pendingReadbackWrites:
    if pending.token == token:
      pending.writePendingReadback()
      state.pendingReadbackWrites.delete(index)
      return

proc discardPendingReadbacks(state: MockGpuContext; writeBeforeDiscard: bool) =
  if writeBeforeDiscard:
    for pending in state.pendingReadbackWrites:
      pending.writePendingReadback()
  state.pendingReadbackWrites.setLen(0)

proc openOwned(
    context: GpuBackendContext;
    config: GpuHostConfig;
    info: var GpuBackendInfo
): GpuBackendStatus {.raises: [].} =
  let state = context.mock
  inc state.ownedOpens
  state.width = config.width
  state.height = config.height
  info = GpuBackendInfo(
    rendererName: "mock-owned",
    computeSupported: true,
    instancingSupported: state.instancingSupported,
    textureCopySupported: state.copySupported,
    textureReadbackSupported: state.readbackSupported,
    bufferCopySupported: state.bufferCopySupported,
    bufferReadbackSupported: state.bufferReadbackSupported,
    directTexturePresentationSupported: state.directTextureSupported,
    directRenderTargetPresentationSupported: state.directRenderTargetSupported,
    directComputeOutputPresentationSupported: state.directComputeOutputSupported,
    directPresentationFormats: state.directFormats,
    directPresentationAlphaModes: state.directAlphaModes,
    maxDirectPresentationBuffers: state.maxDirectBuffers,
    maxDirectPresentationWidth: state.maxDirectWidth,
    maxDirectPresentationHeight: state.maxDirectHeight,
    originBottomLeft: state.originBottomLeft,
    maxTextureSize: 8192
  )
  state.openStatus

proc attachBorrowed(
    context: GpuBackendContext;
    config: GpuHostConfig;
    info: var GpuBackendInfo
): GpuBackendStatus {.raises: [].} =
  let state = context.mock
  inc state.borrowedAttaches
  state.width = config.width
  state.height = config.height
  info = GpuBackendInfo(
    rendererName: "mock-borrowed",
    textureCopySupported: state.copySupported,
    textureReadbackSupported: state.readbackSupported,
    bufferCopySupported: state.bufferCopySupported,
    bufferReadbackSupported: state.bufferReadbackSupported,
    directTexturePresentationSupported: state.directTextureSupported,
    directRenderTargetPresentationSupported: state.directRenderTargetSupported,
    directComputeOutputPresentationSupported: state.directComputeOutputSupported,
    directPresentationFormats: state.directFormats,
    directPresentationAlphaModes: state.directAlphaModes,
    maxDirectPresentationBuffers: state.maxDirectBuffers,
    maxDirectPresentationWidth: state.maxDirectWidth,
    maxDirectPresentationHeight: state.maxDirectHeight,
    originBottomLeft: state.originBottomLeft
  )
  state.openStatus

proc beginFrame(
    context: GpuBackendContext;
    frameNumber: uint64
): GpuBackendStatus {.raises: [].} =
  discard frameNumber
  let state = context.mock
  inc state.begins
  state.beginStatus

proc endFrame(
    context: GpuBackendContext;
    frameNumber: uint64
): GpuBackendStatus {.raises: [].} =
  discard frameNumber
  let state = context.mock
  inc state.ends
  state.endStatus

proc resize(
    context: GpuBackendContext;
    width, height: uint32;
    resetFlags: uint32
): GpuBackendStatus {.raises: [].} =
  discard resetFlags
  let state = context.mock
  inc state.resizes
  state.width = width
  state.height = height
  state.resizeStatus

proc restore(
    context: GpuBackendContext;
    info: var GpuBackendInfo
): GpuBackendStatus {.raises: [].} =
  let state = context.mock
  inc state.restores
  info.directComputeOutputPresentationSupported = false
  info.maxDirectPresentationBuffers = state.maxDirectBuffers
  info.rendererName = "mock-restored"
  info.computeSupported = false
  if state.restoreStatus == gbsOk and state.flushDeferredReadbacksOnRestore:
    state.discardPendingReadbacks(writeBeforeDiscard = true)
  state.restoreStatus

proc closeOwned(context: GpuBackendContext) {.raises: [].} =
  let state = context.mock
  state.discardPendingReadbacks(state.flushDeferredReadbacksOnClose)
  inc state.ownedCloses

proc detachBorrowed(context: GpuBackendContext) {.raises: [].} =
  let state = context.mock
  state.discardPendingReadbacks(state.flushDeferredReadbacksOnClose)
  inc state.borrowedDetaches

proc createTexture(
    context: GpuBackendContext;
    descriptor: GpuTextureDescriptor;
    initialData: seq[byte];
    resource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  let state = context.mock
  inc state.textureCreates
  state.lastTexture = descriptor
  state.lastTextureDataBytes = initialData.len
  if state.createTextureStatus == gbsOk:
    resource = GpuBackendResourceId(state.nextBackendResource)
    inc state.nextBackendResource
  state.createTextureStatus

proc updateTexture(
    context: GpuBackendContext;
    resource: GpuBackendResourceId;
    descriptor: GpuTextureDescriptor;
    region: GpuTextureUpdateRegion;
    rowStride: uint32;
    data: openArray[byte]
): GpuBackendStatus {.raises: [].} =
  discard resource
  let state = context.mock
  inc state.textureUpdates
  state.lastTexture = descriptor
  state.lastTextureUpdateRegion = region
  state.lastTextureUpdateRowStride = rowStride
  state.lastTextureUpdateBytes = data.len
  state.lastTextureUpdateData = @data
  state.updateTextureStatus

proc createBuffer(
    context: GpuBackendContext;
    descriptor: GpuBufferDescriptor;
    initialData: seq[byte];
    resource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  let state = context.mock
  inc state.bufferCreates
  state.lastBuffer = descriptor
  state.lastBufferDataBytes = initialData.len
  if state.createBufferStatus == gbsOk:
    resource = GpuBackendResourceId(state.nextBackendResource)
    inc state.nextBackendResource
  state.createBufferStatus

proc updateBuffer(
    context: GpuBackendContext;
    resource: GpuBackendResourceId;
    descriptor: GpuBufferDescriptor;
    offsetBytes: uint64;
    data: openArray[byte]
): GpuBackendStatus {.raises: [].} =
  discard resource
  let state = context.mock
  inc state.bufferUpdates
  state.lastBuffer = descriptor
  state.lastBufferUpdateOffset = offsetBytes
  state.lastBufferUpdateBytes = data.len
  state.lastBufferUpdateData = @data
  state.updateBufferStatus

proc createRenderTarget(
    context: GpuBackendContext;
    descriptor: GpuRenderTargetDescriptor;
    resource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  let state = context.mock
  inc state.renderTargetCreates
  state.lastRenderTarget = descriptor
  if state.createRenderTargetStatus == gbsOk:
    resource = GpuBackendResourceId(state.nextBackendResource)
    inc state.nextBackendResource
  state.createRenderTargetStatus

proc createShader(
    context: GpuBackendContext;
    descriptor: GpuShaderDescriptor;
    bytecode: seq[byte];
    resource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  let state = context.mock
  inc state.shaderCreates
  state.lastShader = descriptor
  state.lastShaderBytecodeBytes = bytecode.len
  if state.createShaderStatus == gbsOk:
    resource = GpuBackendResourceId(state.nextBackendResource)
    inc state.nextBackendResource
  state.createShaderStatus

proc createUniform(
    context: GpuBackendContext;
    descriptor: GpuUniformDescriptor;
    resource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  let state = context.mock
  inc state.uniformCreates
  state.lastUniform = descriptor
  if state.createUniformStatus == gbsOk:
    resource = GpuBackendResourceId(state.nextBackendResource)
    inc state.nextBackendResource
  state.createUniformStatus

proc createSampler(
    context: GpuBackendContext;
    descriptor: GpuSamplerDescriptor;
    resource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  let state = context.mock
  inc state.samplerCreates
  state.lastSampler = descriptor
  if state.createSamplerStatus == gbsOk:
    resource = GpuBackendResourceId(state.nextBackendResource)
    inc state.nextBackendResource
  state.createSamplerStatus

proc createGraphicsPipeline(
    context: GpuBackendContext;
    descriptor: GpuGraphicsPipelineDescriptor;
    vertexShader, fragmentShader: GpuBackendResourceId;
    resource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  let state = context.mock
  inc state.graphicsPipelineCreates
  state.lastGraphicsPipeline = descriptor
  state.lastPipelineShaders = @[
    vertexShader.backendResourceIdValue(),
    fragmentShader.backendResourceIdValue()
  ]
  if state.createGraphicsPipelineStatus == gbsOk:
    resource = GpuBackendResourceId(state.nextBackendResource)
    inc state.nextBackendResource
  state.createGraphicsPipelineStatus

proc createComputePipeline(
    context: GpuBackendContext;
    descriptor: GpuComputePipelineDescriptor;
    computeShader: GpuBackendResourceId;
    resource: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  let state = context.mock
  inc state.computePipelineCreates
  state.lastComputePipeline = descriptor
  state.lastPipelineShaders = @[computeShader.backendResourceIdValue()]
  if state.createComputePipelineStatus == gbsOk:
    resource = GpuBackendResourceId(state.nextBackendResource)
    inc state.nextBackendResource
  state.createComputePipelineStatus

proc beginGraphicsPass(
    context: GpuBackendContext;
    viewId: uint16;
    pass: GpuGraphicsPassDescriptor;
    renderTarget: GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  let state = context.mock
  inc state.graphicsPassBegins
  state.lastViewId = viewId
  state.lastGraphicsPass = pass
  state.lastSubmissionResources = @[renderTarget.backendResourceIdValue()]
  state.beginGraphicsPassStatus

proc touchGraphicsPass(
    context: GpuBackendContext;
    viewId: uint16
): GpuBackendStatus {.raises: [].} =
  let state = context.mock
  inc state.graphicsPassTouches
  state.lastViewId = viewId
  state.touchGraphicsPassStatus

proc submitDraw(
    context: GpuBackendContext;
    viewId: uint16;
    pipeline, vertexBuffer, indexBuffer: GpuBackendResourceId;
    pipelineDescriptor: GpuGraphicsPipelineDescriptor;
    vertexDescriptor, indexDescriptor: GpuBufferDescriptor;
    bindings: GpuBackendBindingSet;
    command: GpuDrawCommand
): GpuBackendStatus {.raises: [].} =
  discard pipelineDescriptor
  discard vertexDescriptor
  discard indexDescriptor
  let state = context.mock
  inc state.drawSubmits
  state.lastViewId = viewId
  state.lastDrawCommand = command
  state.drawCommands.add command
  state.lastBindings = bindings
  state.lastSubmissionResources = @[
    pipeline.backendResourceIdValue(),
    vertexBuffer.backendResourceIdValue(),
    indexBuffer.backendResourceIdValue()
  ]
  state.submitDrawStatus

proc dispatch(
    context: GpuBackendContext;
    viewId: uint16;
    pipeline: GpuBackendResourceId;
    bindings: GpuBackendBindingSet;
    command: GpuComputeCommand
): GpuBackendStatus {.raises: [].} =
  let state = context.mock
  inc state.computeDispatches
  state.lastViewId = viewId
  state.lastComputeCommand = command
  state.lastBindings = bindings
  state.lastSubmissionResources = @[pipeline.backendResourceIdValue()]
  state.dispatchStatus

proc copyTexture(
    context: GpuBackendContext;
    viewId: uint16;
    source: GpuBackendResourceId;
    sourceKind: GpuResourceKind;
    destination: GpuBackendResourceId;
    region: GpuTextureCopyRegion
): GpuBackendStatus {.raises: [].} =
  let state = context.mock
  inc state.textureCopies
  state.lastViewId = viewId
  state.lastCopySourceKind = sourceKind
  state.lastCopyRegion = region
  state.lastSubmissionResources = @[
    source.backendResourceIdValue(),
    destination.backendResourceIdValue()
  ]
  state.copyTextureStatus

proc requestReadback(
    context: GpuBackendContext;
    texture: GpuBackendResourceId;
    descriptor: GpuTextureDescriptor;
    destination: pointer;
    destinationBytes: uint64;
    completionToken: var uint64
): GpuBackendStatus {.raises: [].} =
  discard descriptor
  let state = context.mock
  inc state.readbackRequests
  state.lastSubmissionResources = @[texture.backendResourceIdValue()]
  state.lastReadbackBytes = destinationBytes
  if state.requestReadbackStatus == gbsOk:
    completionToken = state.nextCompletionToken
    inc state.nextCompletionToken
    state.retainOrWriteReadback(
      destination,
      destinationBytes,
      completionToken,
      state.readbackSeed
    )
    inc state.readbackSeed
  state.requestReadbackStatus

proc copyBuffer(
    context: GpuBackendContext;
    viewId: uint16;
    source, destination: GpuBackendResourceId;
    region: GpuBufferCopyRegion
): GpuBackendStatus {.raises: [].} =
  let state = context.mock
  inc state.bufferCopies
  state.lastViewId = viewId
  state.lastBufferCopyRegion = region
  state.lastSubmissionResources = @[
    source.backendResourceIdValue(),
    destination.backendResourceIdValue()
  ]
  state.copyBufferStatus

proc requestBufferReadback(
    context: GpuBackendContext;
    buffer: GpuBackendResourceId;
    descriptor: GpuBufferDescriptor;
    offsetBytes: uint64;
    destination: pointer;
    destinationBytes: uint64;
    completionToken: var uint64
): GpuBackendStatus {.raises: [].} =
  discard descriptor
  let state = context.mock
  inc state.bufferReadbackRequests
  state.lastSubmissionResources = @[buffer.backendResourceIdValue()]
  state.lastBufferReadbackOffset = offsetBytes
  state.lastReadbackBytes = destinationBytes
  if state.requestBufferReadbackStatus == gbsOk:
    completionToken = state.nextCompletionToken
    inc state.nextCompletionToken
    state.retainOrWriteReadback(
      destination,
      destinationBytes,
      completionToken,
      int(offsetBytes) + state.readbackSeed
    )
    inc state.readbackSeed
  state.requestBufferReadbackStatus

proc pollReadback(
    context: GpuBackendContext;
    completionToken: uint64;
    ready: var bool
): GpuBackendStatus {.raises: [].} =
  discard completionToken
  let state = context.mock
  inc state.readbackPolls
  if state.readbackPolls == state.failReadbackPoll:
    return gbsFailed
  ready = state.readbackReady
  if state.pollReadbackStatus == gbsDeviceLost:
    state.discardPendingReadbacks(writeBeforeDiscard = false)
  elif state.pollReadbackStatus == gbsOk and ready and
      state.deferReadbackWrites:
    state.completePendingReadback(completionToken)
  state.pollReadbackStatus

proc resolvePresentationTexture(
    context: GpuBackendContext;
    resource: GpuBackendResourceId;
    kind: GpuResourceKind;
    texture: var GpuBackendResourceId
): GpuBackendStatus {.raises: [].} =
  let state = context.mock
  inc state.presentationTextureResolves
  if state.resolvePresentationTextureStatus == gbsOk:
    texture =
      if kind == grkRenderTarget:
        GpuBackendResourceId(resource.backendResourceIdValue() + 10_000'u64)
      else:
        resource
  state.resolvePresentationTextureStatus

proc destroyResource(
    context: GpuBackendContext;
    resource: GpuBackendResourceId;
    kind: GpuResourceKind
) {.raises: [].} =
  discard kind
  let state = context.mock
  inc state.resourceDestroys
  state.destroyedResources.add resource.backendResourceIdValue()

proc backend(state: MockGpuContext): GpuBackendVTable =
  GpuBackendVTable(
    apiVersion: gpuHostApiVersion,
    provider: gpkCustom,
    context: state,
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

proc newContext(): MockGpuContext =
  MockGpuContext(
    instancingSupported: true,    openStatus: gbsOk,
    beginStatus: gbsOk,
    endStatus: gbsOk,
    resizeStatus: gbsOk,
    restoreStatus: gbsOk,
    createTextureStatus: gbsOk,
    updateTextureStatus: gbsOk,
    createBufferStatus: gbsOk,
    updateBufferStatus: gbsOk,
    createRenderTargetStatus: gbsOk,
    createShaderStatus: gbsOk,
    createUniformStatus: gbsOk,
    createSamplerStatus: gbsOk,
    createGraphicsPipelineStatus: gbsOk,
    createComputePipelineStatus: gbsOk,
    beginGraphicsPassStatus: gbsOk,
    touchGraphicsPassStatus: gbsOk,
    submitDrawStatus: gbsOk,
    dispatchStatus: gbsOk,
    copyTextureStatus: gbsOk,
    copyBufferStatus: gbsOk,
    requestReadbackStatus: gbsOk,
    requestBufferReadbackStatus: gbsOk,
    pollReadbackStatus: gbsOk,
    resolvePresentationTextureStatus: gbsOk,
    nextCompletionToken: 1,
    copySupported: true,
    readbackSupported: true,
    bufferCopySupported: true,
    bufferReadbackSupported: true,
    nextBackendResource: 1
  )

proc presentationConfig(): GpuHostConfig =
  GpuHostConfig(width: 1280, height: 720, resetFlags: 7, presentation: true)

proc enableDirectPresentation(
    context: MockGpuContext;
    formats: set[GpuTextureFormat] = {gtfRgba8};
    maxBuffers = 3'u8;
    textures = true;
    renderTargets = true;
    computeOutput = true;
    alphaModes: set[GpuAlphaMode] = {
      gcamStraight, gcamPremultiplied, gcamOpaque
    };
    maxWidth = 0'u32;
    maxHeight = 0'u32
) =
  context.directTextureSupported = textures
  context.directRenderTargetSupported = renderTargets
  context.directComputeOutputSupported = computeOutput
  context.directFormats = formats
  context.directAlphaModes = alphaModes
  context.maxDirectBuffers = maxBuffers
  context.maxDirectWidth = maxWidth
  context.maxDirectHeight = maxHeight

proc standardBudget(): GpuResourceBudget =
  GpuResourceBudget(
    persistentBytes: 1024,
    transientBytesPerFrame: 256,
    readbackBytesPerFrame: 128,
    workUnitsPerFrame: 10,
    maxResources: 2
  )

proc textureDescriptor(
    width = 8'u32;
    height = 8'u32;
    format = gtfRgba8;
    usage = {gtuSampled};
    access = gtaStatic;
    label = "texture"
): GpuTextureDescriptor =
  GpuTextureDescriptor(
    width: width,
    height: height,
    format: format,
    usage: usage,
    access: access,
    label: label
  )

proc positionColorLayout(): seq[GpuVertexAttribute] =
  @[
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
  ]

proc vertexBufferDescriptor(
    byteSize = 24'u64;
    access = gbaStatic;
    label = "vertices"
): GpuBufferDescriptor =
  GpuBufferDescriptor(
    byteSize: byteSize,
    role: gbrVertex,
    access: access,
    vertexLayout: positionColorLayout(),
    label: label
  )

proc indexBufferDescriptor(
    byteSize = 12'u64;
    access = gbaStatic;
    indexFormat = gifUint16;
    label = "indices"
): GpuBufferDescriptor =
  GpuBufferDescriptor(
    byteSize: byteSize,
    role: gbrIndex,
    access: access,
    indexFormat: indexFormat,
    label: label
  )

proc storageBufferDescriptor(
    byteSize = 64'u64;
    access = gbaDynamic;
    storageFormat = gsbfFloat32x4;
    storageAccess = gsaReadWrite;
    label = "storage"
): GpuBufferDescriptor =
  GpuBufferDescriptor(
    byteSize: byteSize,
    role: gbrStorage,
    access: access,
    storageFormat: storageFormat,
    storageAccess: storageAccess,
    label: label
  )

proc renderTargetDescriptor(
    width = 8'u32;
    height = 8'u32;
    format = gtfRgba8;
    usage = {gtuRenderTarget, gtuSampled};
    label = "render-target"
): GpuRenderTargetDescriptor =
  GpuRenderTargetDescriptor(
    width: width,
    height: height,
    format: format,
    usage: usage,
    label: label
  )

proc shaderDescriptor(
    stage = gssVertex;
    label = "shader"
): GpuShaderDescriptor =
  GpuShaderDescriptor(stage: stage, label: label)

proc graphicsPipelineDescriptor(
    vertexShader, fragmentShader: GpuResourceHandle;
    label = "graphics-pipeline"
): GpuGraphicsPipelineDescriptor =
  GpuGraphicsPipelineDescriptor(
    vertexShader: vertexShader,
    fragmentShader: fragmentShader,
    vertexLayout: positionColorLayout(),
    colorFormat: gtfRgba8,
    topology: gptTriangleList,
    cullMode: gcmBack,
    frontFace: gffCounterClockwise,
    blend: alphaGpuBlendState(),
    label: label
  )

proc computePipelineDescriptor(
    computeShader: GpuResourceHandle;
    label = "compute-pipeline"
): GpuComputePipelineDescriptor =
  GpuComputePipelineDescriptor(
    computeShader: computeShader,
    label: label
  )

proc graphicsPass(
    width = 640'u32;
    height = 480'u32;
    renderTarget = GpuResourceHandle()
): GpuGraphicsPassDescriptor =
  GpuGraphicsPassDescriptor(
    viewport: GpuViewport(width: width, height: height),
    renderTarget: renderTarget
  )

proc createDrawingResources(
    host: GpuHost;
    namespace: GpuNamespaceId;
    instanceVec4Count = 0'u8
): tuple[
    pipeline, vertexBuffer, indexBuffer: GpuResourceHandle
  ] =
  let vertexShader = host.createGpuShader(
    namespace,
    shaderDescriptor(gssVertex, "draw-vertex"),
    @[1'u8]
  )
  let fragmentShader = host.createGpuShader(
    namespace,
    shaderDescriptor(gssFragment, "draw-fragment"),
    @[2'u8]
  )
  var pipeline = graphicsPipelineDescriptor(vertexShader, fragmentShader)
  pipeline.instanceDataVec4Count = instanceVec4Count
  result.pipeline = host.createGpuGraphicsPipeline(namespace, pipeline)
  result.vertexBuffer = host.createGpuBuffer(
    namespace,
    vertexBufferDescriptor(),
    newSeq[byte](24)
  )
  result.indexBuffer = host.createGpuBuffer(
    namespace,
    indexBufferDescriptor(),
    newSeq[byte](12)
  )

proc uniformDescriptor(
    name = "u_cbssValue";
    uniformType = gutVec4;
    arrayLength = 1'u16;
    label = "uniform"
): GpuUniformDescriptor =
  GpuUniformDescriptor(
    name: name,
    uniformType: uniformType,
    arrayLength: arrayLength,
    label: label
  )

proc samplerDescriptor(
    name = "s_cbssTexture";
    label = "sampler"
): GpuSamplerDescriptor =
  GpuSamplerDescriptor(
    name: name,
    addressU: gsamClamp,
    addressV: gsamClamp,
    addressW: gsamClamp,
    minFilter: gsfLinear,
    magFilter: gsfLinear,
    mipFilter: gsfLinear,
    label: label
  )

# Keep each suite in a separate function. A single module initializer makes
# optimized sanitizer builds expensive and turns callback captures into globals.
template gpuSuite(name: string; body: untyped) =
  block:
    proc runSuite() {.noinline.} =
      suite name:
        body
    runSuite()

gpuSuite "GPU host lifecycle":
  test "owned host opens once and closes the owned backend idempotently":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    check host.provider == gpkCustom
    check host.ownership == ghoOwned
    check host.state == ghsReady
    check host.generation == 1
    check host.backendInfo.rendererName == "mock-owned"
    check host.backendInfo.computeSupported
    check context.ownedOpens == 1

    host.close()
    host.close()
    check host.state == ghsClosed
    check context.ownedCloses == 1
    check context.borrowedDetaches == 0

  test "borrowed host detaches without destroying the backend":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoBorrowed, presentationConfig())
    check host.backendInfo.rendererName == "mock-borrowed"
    check context.borrowedAttaches == 1
    host.close()
    check context.borrowedDetaches == 1
    check context.ownedCloses == 0

  test "a backend context belongs to one host through device loss and close":
    for ownership in [ghoOwned, ghoBorrowed]:
      let context = newContext()
      let backend = context.backend
      let host = openGpuHost(backend, ownership)
      for contender in [ghoOwned, ghoBorrowed]:
        expect GpuHostError:
          discard openGpuHost(backend, contender)
      check context.ownedOpens == ord(ownership == ghoOwned)
      check context.borrowedAttaches == ord(ownership == ghoBorrowed)
      check context.ownedCloses == 0
      check context.borrowedDetaches == 0
      let frame = host.beginGpuFrame()
      host.endGpuFrame(frame)

      require host.markGpuDeviceLost()
      expect GpuHostError:
        discard openGpuHost(backend, ownership)
      host.restoreGpuHost()
      check host.isReady()
      host.close()

      let reopened = openGpuHost(backend, ownership)
      host.close()
      expect GpuHostError:
        discard openGpuHost(backend, ownership)
      check reopened.isReady()
      reopened.close()

  test "invalid presentation configuration and unsupported ownership fail closed":
    let context = newContext()
    expect GpuHostError:
      discard openGpuHost(
        context.backend,
        ghoOwned,
        GpuHostConfig(presentation: true)
      )

    var value = context.backend
    value.attachBorrowed = nil
    expect GpuHostError:
      discard openGpuHost(value, ghoBorrowed)

    value = context.backend
    value.apiVersion = gpuHostApiVersion + 1
    expect GpuHostError:
      discard openGpuHost(value, ghoOwned)

  test "backend initialization failure is reported":
    let context = newContext()
    context.openStatus = gbsUnavailable
    expect GpuHostError:
      discard openGpuHost(context.backend, ghoOwned)
    check context.ownedOpens == 1
    check context.ownedCloses == 1
    context.openStatus = gbsOk
    let retry = openGpuHost(context.backend, ghoOwned)
    check retry.isReady()
    retry.close()

  test "inconsistent direct presentation capabilities close the opened backend":
    let owned = newContext()
    owned.directFormats = {gtfRgba8}
    owned.maxDirectBuffers = 2
    expect GpuHostError:
      discard openGpuHost(owned.backend, ghoOwned)
    check owned.ownedOpens == 1
    check owned.ownedCloses == 1

    let borrowed = newContext()
    borrowed.directTextureSupported = true
    borrowed.directFormats = {gtfRgba8}
    borrowed.maxDirectBuffers = 1
    expect GpuHostError:
      discard openGpuHost(borrowed.backend, ghoBorrowed)
    check borrowed.borrowedAttaches == 1
    check borrowed.borrowedDetaches == 1

    for malformed in 0 .. 2:
      let context = newContext()
      context.enableDirectPresentation(maxBuffers = 2)
      case malformed
      of 0:
        context.directAlphaModes = {}
      of 1:
        context.directTextureSupported = false
        context.directRenderTargetSupported = false
        context.directComputeOutputSupported = false
      else:
        context.directTextureSupported = false
        context.directRenderTargetSupported = false
        context.directComputeOutputSupported = false
        context.directFormats = {}
        context.directAlphaModes = {}
        context.maxDirectBuffers = 0
        context.maxDirectWidth = 64
      expect GpuHostError:
        discard openGpuHost(context.backend, ghoOwned)
      check context.ownedCloses == 1

  test "failed restoration preserves device-lost state and backend information":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("not-restored", standardBudget())
    var handlerCalls = 0
    host.setGpuNamespaceRestoreHandler(namespace,
      proc(
          restoringHost: GpuHost;
          restoringNamespace: GpuNamespaceId;
          previousGeneration, generation: uint64
      ): GpuNamespaceRestoreStatus {.raises: [].} =
        discard restoringHost
        discard restoringNamespace
        discard previousGeneration
        discard generation
        inc handlerCalls
        gnrsRestored
    )
    let originalInfo = host.backendInfo
    check host.markGpuDeviceLost()
    context.restoreStatus = gbsFailed
    expect GpuHostError:
      host.restoreGpuHost()
    check host.state == ghsDeviceLost
    check host.backendInfo == originalInfo
    check handlerCalls == 0
    host.close()

  test "restoration validates refreshed capabilities before rebuilding resources":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 3)
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("restored-capabilities", standardBudget())
    let stale = host.reserveGpuResource(namespace, grkTexture, 16)
    var handlerCalls = 0
    var replacement: GpuResourceHandle
    host.setGpuNamespaceRestoreHandler(namespace,
      proc(restoringHost: GpuHost; restoringNamespace: GpuNamespaceId;
          previousGeneration, generation: uint64): GpuNamespaceRestoreStatus {.raises: [].} =
        inc handlerCalls
        try:
          replacement = restoringHost.reserveGpuResource(restoringNamespace,
            grkTexture, 16)
          gnrsRestored
        except CatchableError:
          gnrsFailed
    )
    let originalInfo = host.backendInfo
    require host.markGpuDeviceLost()
    let lostGeneration = host.generation
    context.maxDirectBuffers = 1
    expect GpuHostError:
      host.restoreGpuHost()
    check host.state == ghsDeviceLost
    check host.generation == lostGeneration
    check host.backendInfo == originalInfo
    check host.gpuNamespaceUsage(namespace).resourceCount == 0
    check handlerCalls == 0

    context.maxDirectBuffers = 2
    let report = host.restoreGpuHostWithReport()
    check report.generation == lostGeneration
    check report.namespaces[0].status == gnrsRestored
    check host.state == ghsReady
    check host.backendInfo.maxDirectPresentationBuffers == 2
    check handlerCalls == 1
    check not host.isGpuResourceLive(stale)
    check host.isGpuResourceLive(replacement)
    host.close()

  test "namespace restoration runs in deterministic order and replaces stale resources":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let first = host.createGpuNamespace("first", standardBudget())
    let second = host.createGpuNamespace("second", standardBudget())
    let stale = host.reserveGpuResource(first, grkTexture, 128)
    var restoreOrder: seq[uint64]
    var firstReplacement, secondReplacement: GpuResourceHandle
    var observedPrevious, observedCurrent: uint64
    var crossNamespaceRejected = false

    host.setGpuNamespaceRestoreHandler(first,
      proc(
          restoringHost: GpuHost;
          namespace: GpuNamespaceId;
          previousGeneration, generation: uint64
      ): GpuNamespaceRestoreStatus {.raises: [].} =
        restoreOrder.add namespace.namespaceIdValue()
        observedPrevious = previousGeneration
        observedCurrent = generation
        try:
          firstReplacement = restoringHost.reserveGpuResource(
            namespace,
            grkTexture,
            128
          )
          gnrsRestored
        except CatchableError:
          gnrsFailed
    )
    host.setGpuNamespaceRestoreHandler(second,
      proc(
          restoringHost: GpuHost;
          namespace: GpuNamespaceId;
          previousGeneration, generation: uint64
      ): GpuNamespaceRestoreStatus {.raises: [].} =
        discard previousGeneration
        discard generation
        restoreOrder.add namespace.namespaceIdValue()
        try:
          discard restoringHost.reserveGpuResource(first, grkBuffer, 1)
        except CatchableError:
          crossNamespaceRejected = true
        try:
          secondReplacement = restoringHost.reserveGpuResource(
            namespace,
            grkBuffer,
            64
          )
          gnrsRestored
        except CatchableError:
          gnrsFailed
    )

    check host.markGpuDeviceLost()
    let report = host.restoreGpuHostWithReport()

    check report.previousGeneration == 1
    check report.generation == 2
    check observedPrevious == report.previousGeneration
    check observedCurrent == report.generation
    check restoreOrder == @[
      first.namespaceIdValue(),
      second.namespaceIdValue()
    ]
    check report.namespaces.len == 2
    check report.namespaces[0].namespace == first
    check report.namespaces[0].status == gnrsRestored
    check report.namespaces[1].namespace == second
    check report.namespaces[1].status == gnrsRestored
    check not host.isGpuResourceLive(stale)
    check host.isGpuResourceLive(firstReplacement)
    check host.isGpuResourceLive(secondReplacement)
    check crossNamespaceRejected
    check host.gpuNamespaceUsage(first).persistentBytes == 128
    check host.gpuNamespaceUsage(second).persistentBytes == 64
    host.close()

  test "failed namespace restoration rolls back only its partial resources":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let skipped = host.createGpuNamespace("skipped", standardBudget())
    let failed = host.createGpuNamespace("failed", standardBudget())
    let successful = host.createGpuNamespace("successful", standardBudget())
    var failedPartial, successfulReplacement: GpuResourceHandle

    host.setGpuNamespaceRestoreHandler(failed,
      proc(
          restoringHost: GpuHost;
          namespace: GpuNamespaceId;
          previousGeneration, generation: uint64
      ): GpuNamespaceRestoreStatus {.raises: [].} =
        discard previousGeneration
        discard generation
        try:
          failedPartial = restoringHost.createGpuTexture(
            namespace,
            textureDescriptor(width = 4, height = 4, label = "partial")
          )
        except CatchableError:
          return gnrsFailed
        gnrsFailed
    )
    host.setGpuNamespaceRestoreHandler(successful,
      proc(
          restoringHost: GpuHost;
          namespace: GpuNamespaceId;
          previousGeneration, generation: uint64
      ): GpuNamespaceRestoreStatus {.raises: [].} =
        discard previousGeneration
        discard generation
        try:
          successfulReplacement = restoringHost.createGpuTexture(
            namespace,
            textureDescriptor(width = 4, height = 4, label = "restored")
          )
          gnrsRestored
        except CatchableError:
          gnrsFailed
    )

    check host.markGpuDeviceLost()
    let report = host.restoreGpuHostWithReport()

    check report.namespaces.len == 3
    check report.namespaces[0].namespace == skipped
    check report.namespaces[0].status == gnrsSkipped
    check report.namespaces[1].namespace == failed
    check report.namespaces[1].status == gnrsFailed
    check report.namespaces[2].namespace == successful
    check report.namespaces[2].status == gnrsRestored
    check not host.isGpuResourceLive(failedPartial)
    check host.gpuNamespaceUsage(failed).resourceCount == 0
    check host.gpuNamespaceUsage(failed).persistentBytes == 0
    check host.isGpuResourceLive(successfulReplacement)
    check context.textureCreates == 2
    check context.resourceDestroys == 1
    host.close()

  test "restoration callbacks cannot mutate host structure or start work":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("guarded", standardBudget())
    var rejectedOperations = 0

    host.setGpuNamespaceRestoreHandler(namespace,
      proc(
          restoringHost: GpuHost;
          restoringNamespace: GpuNamespaceId;
          previousGeneration, generation: uint64
      ): GpuNamespaceRestoreStatus {.raises: [].} =
        discard previousGeneration
        discard generation
        try:
          discard restoringHost.createGpuNamespace("nested", standardBudget())
        except CatchableError:
          inc rejectedOperations
        try:
          discard restoringHost.closeGpuNamespace(restoringNamespace)
        except CatchableError:
          inc rejectedOperations
        try:
          restoringHost.setGpuNamespaceRestoreHandler(restoringNamespace, nil)
        except CatchableError:
          inc rejectedOperations
        try:
          discard restoringHost.beginGpuFrame()
        except CatchableError:
          inc rejectedOperations
        try:
          restoringHost.resizeGpuHost(640, 480)
        except CatchableError:
          inc rejectedOperations
        try:
          discard restoringHost.markGpuDeviceLost()
        except CatchableError:
          inc rejectedOperations
        try:
          restoringHost.close()
        except CatchableError:
          inc rejectedOperations
        gnrsRestored
    )

    check host.markGpuDeviceLost()
    let report = host.restoreGpuHostWithReport()
    check report.namespaces.len == 1
    check report.namespaces[0].status == gnrsRestored
    check rejectedOperations == 7
    check host.state == ghsReady
    check context.resizes == 0
    check context.begins == 0
    host.close()

  test "device loss during a restoration callback can be retried cleanly":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("retry", standardBudget())
    var replacement: GpuResourceHandle

    host.setGpuNamespaceRestoreHandler(namespace,
      proc(
          restoringHost: GpuHost;
          restoringNamespace: GpuNamespaceId;
          previousGeneration, generation: uint64
      ): GpuNamespaceRestoreStatus {.raises: [].} =
        discard previousGeneration
        discard generation
        try:
          replacement = restoringHost.createGpuTexture(
            restoringNamespace,
            textureDescriptor(width = 4, height = 4, label = "retry")
          )
          gnrsRestored
        except CatchableError:
          gnrsFailed
    )

    check host.markGpuDeviceLost()
    context.createTextureStatus = gbsDeviceLost
    expect GpuHostError:
      discard host.restoreGpuHostWithReport()
    check host.state == ghsDeviceLost
    check host.generation == 3
    check not host.isGpuResourceLive(replacement)

    context.createTextureStatus = gbsOk
    let report = host.restoreGpuHostWithReport()
    check report.previousGeneration == 2
    check report.generation == 3
    check report.namespaces.len == 1
    check report.namespaces[0].status == gnrsRestored
    check host.isGpuResourceLive(replacement)
    host.close()

  test "borrowed detach leaves an active frame and its resources usable":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoBorrowed)
    let namespace = host.createGpuNamespace("borrowed-frame", standardBudget())
    let texture = host.createGpuTexture(namespace, textureDescriptor())
    let frame = host.beginGpuFrame()

    expect GpuHostError:
      host.close()
    check context.borrowedDetaches == 0
    check context.resourceDestroys == 0
    require host.isGpuFrameActive(frame)
    check host.isGpuResourceLive(texture)

    host.endGpuFrame(frame)
    check host.isGpuFrameComplete(frame)
    host.close()
    check context.borrowedDetaches == 1
    check context.ownedCloses == 0
    check context.resourceDestroys == 1

  test "frames are ordered and nested or stale tokens are rejected":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let first = host.beginGpuFrame()
    check first.number == 1
    expect GpuHostError:
      discard host.beginGpuFrame()
    expect GpuHostError:
      host.endGpuFrame(GpuFrameToken(number: first.number + 1, generation: 1))
    host.endGpuFrame(first)
    expect GpuHostError:
      host.endGpuFrame(first)
    check context.begins == 1
    check context.ends == 1
    host.close()

  test "frame tokens retain their issuing host and generation":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let otherContext = newContext()
    let other = openGpuHost(otherContext.backend, ghoOwned)
    let local = host.beginGpuFrame()
    let foreign = other.beginGpuFrame()
    check local.number == foreign.number
    check local.generation == foreign.generation
    check not host.isGpuFrameKnown(foreign)
    check not host.isGpuFrameActive(foreign)
    expect GpuHostError:
      host.endGpuFrame(foreign)
    check context.ends == 0
    let fabricated = GpuFrameToken(number: local.number,
      generation: local.generation)
    check not host.isGpuFrameKnown(fabricated)
    expect GpuHostError:
      host.endGpuFrame(fabricated)
    host.endGpuFrame(local)
    other.endGpuFrame(foreign)
    check host.isGpuFrameComplete(local)
    check not host.isGpuFrameComplete(foreign)

    require host.markGpuDeviceLost()
    host.restoreGpuHost()
    let restored = host.beginGpuFrame()
    host.endGpuFrame(restored)
    var edited = local
    edited.generation = restored.generation
    check not host.isGpuFrameKnown(edited)
    check not host.isGpuFrameComplete(edited)
    edited = restored
    edited.number = local.number
    check not host.isGpuFrameKnown(edited)
    check host.isGpuFrameComplete(restored)
    other.close()
    host.close()

  test "backend frame device loss changes state and generation":
    let context = newContext()
    context.endStatus = gbsDeviceLost
    let host = openGpuHost(context.backend, ghoOwned)
    let token = host.beginGpuFrame()
    expect GpuHostError:
      host.endGpuFrame(token)
    check host.state == ghsDeviceLost
    check host.generation == 2
    expect GpuHostError:
      discard host.beginGpuFrame()
    host.close()

  test "begin-frame device loss invalidates every retained resource":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("scene", standardBudget())
    let resource = host.reserveGpuResource(namespace, grkBuffer, 128)
    context.beginStatus = gbsDeviceLost
    expect GpuHostError:
      discard host.beginGpuFrame()
    check host.state == ghsDeviceLost
    check not host.isGpuResourceLive(resource)
    check host.gpuNamespaceUsage(namespace).resourceCount == 0
    host.close()

  test "resize updates retained viewport only after backend success":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    host.resizeGpuHost(1920, 1080)
    check host.config.width == 1920
    check host.config.height == 1080
    check context.width == 1920
    check context.height == 1080

    context.resizeStatus = gbsFailed
    expect GpuHostError:
      host.resizeGpuHost(800, 600)
    check host.config.width == 1920
    check host.config.height == 1080
    host.close()

  test "compute-only hosts reject presentation resize":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    expect GpuHostError:
      host.resizeGpuHost(640, 480)
    host.close()

gpuSuite "GPU resource namespaces":
  test "independent hosts keep resource and readback handles isolated":
    let contexts = [newContext(), newContext()]
    let hosts = [openGpuHost(contexts[0].backend, ghoOwned),
      openGpuHost(contexts[1].backend, ghoOwned)]
    var namespaces: array[2, GpuNamespaceId]
    var textures, buffers: array[2, GpuResourceHandle]
    var textureReadbacks, bufferReadbacks: array[2, GpuReadbackHandle]
    for index, host in hosts:
      let namespace = host.createGpuNamespace("isolated", standardBudget())
      namespaces[index] = namespace
      textures[index] = host.createGpuTexture(namespace,
        textureDescriptor(1, 1, usage = {gtuBlitDestination, gtuReadback}))
      buffers[index] = host.createGpuBuffer(namespace,
        storageBufferDescriptor(storageFormat = gsbfFloat32,
          storageAccess = gsaReadWrite))
      contexts[index].readbackSeed = 10 + index * 30
      contexts[index].readbackReady = true
      let frame = host.beginGpuFrame()
      textureReadbacks[index] = host.requestGpuReadback(namespace, textures[index])
      bufferReadbacks[index] = host.requestGpuBufferReadback(namespace,
        buffers[index], offsetBytes = 0, byteCount = 4)
      host.endGpuFrame(frame)

    check namespaces[0] != namespaces[1]
    check textures[0].resource == textures[1].resource
    check textureReadbacks[0].readback == textureReadbacks[1].readback
    check bufferReadbacks[0].readback == bufferReadbacks[1].readback
    check hosts[0].generation == hosts[1].generation
    for index, host in hosts:
      let other = 1 - index
      check not host.hasGpuNamespace(namespaces[other])
      check not host.isGpuResourceLive(textures[other])
      expect GpuHostError:
        discard host.gpuPresentableResourceInfo(textures[other])
      check host.gpuReadbackState(textureReadbacks[other]) == grsInvalid
      var textureData: GpuReadbackData
      var bufferData: GpuBufferReadbackData
      check not host.tryTakeGpuReadback(textureReadbacks[other], textureData)
      check not host.tryTakeGpuBufferReadback(bufferReadbacks[other], bufferData)
      check contexts[index].readbackPolls == 0
      check host.pendingGpuReadbackCount(namespaces[index]) == 2

      check host.tryTakeGpuReadback(textureReadbacks[index], textureData)
      check host.tryTakeGpuBufferReadback(bufferReadbacks[index], bufferData)
      let seed = byte(10 + index * 30)
      check textureData.pixels == @[seed, seed + 1, seed + 2, seed + 3]
      check bufferData.bytes == @[seed + 1, seed + 2, seed + 3, seed + 4]
      check not host.releaseGpuResource(textures[other])
      check not host.closeGpuNamespace(namespaces[other])
      check host.releaseGpuResource(textures[index])
      check host.releaseGpuResource(buffers[index])
      check host.closeGpuNamespace(namespaces[index])
      host.close()

  test "persistent resources retain typed generation-checked handles":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("chart", standardBudget())
    let texture = host.reserveGpuResource(namespace, grkTexture, 700)
    let pipeline = host.reserveGpuResource(namespace, grkPipeline, 0)

    check host.hasGpuNamespace(namespace)
    check host.gpuNamespaceName(namespace) == "chart"
    check host.isGpuResourceLive(texture)
    check host.isGpuResourceLive(pipeline)
    check host.gpuNamespaceUsage(namespace).persistentBytes == 700
    check host.gpuNamespaceUsage(namespace).resourceCount == 2
    check host.releaseGpuResource(texture)
    check not host.releaseGpuResource(texture)
    check host.gpuNamespaceUsage(namespace).persistentBytes == 0
    check host.gpuNamespaceUsage(namespace).resourceCount == 1
    host.close()

gpuSuite "GPU texture resources":
  test "texture creation maps backend ownership and exact byte accounting":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("textures", standardBudget())
    let pixels = newSeq[byte](8 * 8 * 4)
    let descriptor = textureDescriptor(
      usage = {gtuSampled, gtuBlitSource},
      label = "surface-color"
    )

    let texture = host.createGpuTexture(namespace, descriptor, pixels)
    check texture.kind == grkTexture
    check host.isGpuResourceLive(texture)
    check context.textureCreates == 1
    check context.lastTexture == descriptor
    check context.lastTextureDataBytes == pixels.len
    check host.gpuNamespaceUsage(namespace).persistentBytes == 256
    check host.gpuNamespaceUsage(namespace).resourceCount == 1

    check host.releaseGpuResource(texture)
    check context.resourceDestroys == 1
    check context.destroyedResources == @[1'u64]
    check host.gpuNamespaceUsage(namespace).persistentBytes == 0
    check host.gpuNamespaceUsage(namespace).resourceCount == 0
    host.close()
    check context.resourceDestroys == 1

  test "texture formats use their declared storage size":
    for format in GpuTextureFormat:
      let bytesPerPixel =
        case format
        of gtfR8: 1'u64
        of gtfR16F: 2'u64
        of gtfRgba8, gtfBgra8, gtfR32F, gtfRg16F: 4'u64
        of gtfRg32F, gtfRgba16F: 8'u64
        of gtfRgba32F: 16'u64
      let expectedBytes = 64'u64 * bytesPerPixel
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("format", standardBudget())
      discard host.createGpuTexture(
        namespace,
        textureDescriptor(format = format)
      )
      check host.gpuNamespaceUsage(namespace).persistentBytes == expectedBytes
      host.close()
      check context.resourceDestroys == 1

  test "invalid descriptors fail before calling the backend":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("validation", standardBudget())

    for descriptor in [
      textureDescriptor(width = 0),
      textureDescriptor(height = 0),
      textureDescriptor(usage = {}),
      textureDescriptor(width = 8193),
      textureDescriptor(label = repeat('x', maxGpuResourceLabelBytes + 1))
    ]:
      expect GpuHostError:
        discard host.createGpuTexture(namespace, descriptor)

    expect GpuHostError:
      discard host.createGpuTexture(
        namespace,
        textureDescriptor(width = 2, height = 2),
        newSeq[byte](15)
      )
    expect GpuHostError:
      discard host.createGpuTexture(
        namespace,
        textureDescriptor(
          usage = {gtuBlitDestination, gtuReadback},
          access = gtaDynamic
        )
      )
    check context.textureCreates == 0
    check host.gpuNamespaceUsage(namespace) == GpuResourceUsage()
    host.close()

  test "budget failure does not allocate a backend texture":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "small",
      GpuResourceBudget(persistentBytes: 255, maxResources: 1)
    )
    expect GpuHostError:
      discard host.createGpuTexture(namespace, textureDescriptor())
    check context.textureCreates == 0
    check context.resourceDestroys == 0
    host.close()

  test "backend failure leaves namespace accounting unchanged":
    let context = newContext()
    context.createTextureStatus = gbsFailed
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("failed", standardBudget())
    expect GpuHostError:
      discard host.createGpuTexture(namespace, textureDescriptor())
    check context.textureCreates == 1
    check context.resourceDestroys == 0
    check host.gpuNamespaceUsage(namespace) == GpuResourceUsage()
    host.close()

  test "backends must expose both texture lifecycle callbacks":
    let context = newContext()
    var value = context.backend
    value.destroyResource = nil
    let host = openGpuHost(value, ghoOwned)
    let namespace = host.createGpuNamespace("unsupported", standardBudget())
    expect GpuHostError:
      discard host.createGpuTexture(namespace, textureDescriptor())
    check context.textureCreates == 0
    host.close()

  test "active frames reject retained resource mutation":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("frame-locked", standardBudget())
    let texture = host.createGpuTexture(namespace, textureDescriptor())
    let frame = host.beginGpuFrame()
    expect GpuHostError:
      discard host.reserveGpuResource(namespace, grkBuffer, 0)
    expect GpuHostError:
      discard host.createGpuTexture(namespace, textureDescriptor())
    expect GpuHostError:
      discard host.releaseGpuResource(texture)
    expect GpuHostError:
      discard host.closeGpuNamespace(namespace)
    check host.isGpuResourceLive(texture)
    host.endGpuFrame(frame)
    check host.releaseGpuResource(texture)
    host.close()

  test "namespace and host closure destroy mapped resources newest first":
    block closeNamespace:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("temporary", standardBudget())
      discard host.createGpuTexture(namespace, textureDescriptor(format = gtfR8))
      discard host.createGpuTexture(namespace, textureDescriptor(format = gtfR8))
      check host.closeGpuNamespace(namespace)
      check context.destroyedResources == @[2'u64, 1'u64]
      host.close()

    block closeHost:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("owned", standardBudget())
      discard host.createGpuTexture(namespace, textureDescriptor(format = gtfR8))
      discard host.createGpuTexture(namespace, textureDescriptor(format = gtfR8))
      host.close()
      check context.destroyedResources == @[2'u64, 1'u64]
      check context.ownedCloses == 1

  test "device loss invalidates mapped resources without destroying stale handles":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("lost", standardBudget())
    let texture = host.createGpuTexture(namespace, textureDescriptor())
    check host.markGpuDeviceLost()
    check not host.isGpuResourceLive(texture)
    check host.gpuNamespaceUsage(namespace) == GpuResourceUsage()
    check context.resourceDestroys == 0
    host.close()
    check context.resourceDestroys == 0

  test "dynamic textures accept exact full and padded partial updates":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("texture-updates", standardBudget())
    let texture = host.createGpuTexture(
      namespace,
      textureDescriptor(access = gtaDynamic),
      newSeq[byte](8 * 8 * 4)
    )

    var full = newSeq[byte](8 * 8 * 4)
    full[0] = 17
    full[^1] = 29
    var frame = host.beginGpuFrame()
    host.updateGpuTexture(texture, full)
    check context.textureUpdates == 1
    check host.gpuNamespaceUsage(namespace).transientBytes == uint64(full.len)
    check host.gpuNamespaceUsage(namespace).workUnits == 1
    check context.lastTextureUpdateRegion == GpuTextureUpdateRegion(
      width: 8,
      height: 8
    )
    check context.lastTextureUpdateRowStride == 32
    check context.lastTextureUpdateData == full
    host.endGpuFrame(frame)

    let region = GpuTextureUpdateRegion(x: 3, y: 2, width: 2, height: 3)
    var partial = newSeq[byte](12 * 2 + 8)
    partial[0] = 41
    partial[^1] = 53
    frame = host.beginGpuFrame()
    host.updateGpuTexture(texture, region, partial, rowStride = 12)
    check context.textureUpdates == 2
    check context.lastTextureUpdateRegion == region
    check context.lastTextureUpdateRowStride == 12
    check context.lastTextureUpdateBytes == partial.len
    check context.lastTextureUpdateData == partial
    check host.gpuNamespaceUsage(namespace).transientBytes == uint64(partial.len)
    host.endGpuFrame(frame)
    host.close()

  test "texture update byte geometry covers every supported format":
    for format in GpuTextureFormat:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("update-" & $format, standardBudget())
      let texture = host.createGpuTexture(
        namespace,
        textureDescriptor(width = 2, height = 3, format = format,
          access = gtaDynamic)
      )
      let rowBytes = int(format.gpuTextureBytesPerPixel()) * 2
      let frame = host.beginGpuFrame()
      host.updateGpuTexture(texture, newSeq[byte](rowBytes * 3))
      check context.textureUpdates == 1
      check context.lastTextureUpdateRowStride == uint32(rowBytes)
      host.endGpuFrame(frame)
      host.close()

  test "texture updates reject invalid access regions strides and byte counts":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("invalid-updates", standardBudget())
    let staticTexture = host.createGpuTexture(
      namespace, textureDescriptor(width = 4, height = 4)
    )
    let dynamicTexture = host.createGpuTexture(
      namespace,
      textureDescriptor(width = 4, height = 4, access = gtaDynamic)
    )

    let frame = host.beginGpuFrame()
    expect GpuHostError:
      host.updateGpuTexture(staticTexture, newSeq[byte](64))
    for region in [
      GpuTextureUpdateRegion(width: 0, height: 1),
      GpuTextureUpdateRegion(width: 1, height: 0),
      GpuTextureUpdateRegion(x: 4, width: 1, height: 1),
      GpuTextureUpdateRegion(y: 4, width: 1, height: 1),
      GpuTextureUpdateRegion(x: 3, width: 2, height: 1),
      GpuTextureUpdateRegion(y: 3, width: 1, height: 2)
    ]:
      expect GpuHostError:
        host.updateGpuTexture(dynamicTexture, region, newSeq[byte](8))
    expect GpuHostError:
      host.updateGpuTexture(
        dynamicTexture,
        GpuTextureUpdateRegion(width: 2, height: 2),
        newSeq[byte](16),
        rowStride = 7
      )
    for wrongSize in [0, 15, 17, 19, 21]:
      expect GpuHostError:
        host.updateGpuTexture(
          dynamicTexture,
          GpuTextureUpdateRegion(width: 2, height: 2),
          newSeq[byte](wrongSize),
          rowStride = 12
        )
    host.updateGpuTexture(
      dynamicTexture,
      GpuTextureUpdateRegion(width: 2, height: 2),
      newSeq[byte](20),
      rowStride = 12
    )
    check context.textureUpdates == 1
    host.endGpuFrame(frame)
    host.close()

  test "texture updates reject wrong stale outside-frame and presentation-owned handles":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("guarded-updates", standardBudget())
    let texture = host.createGpuTexture(
      namespace,
      textureDescriptor(width = 2, height = 2, access = gtaDynamic)
    )
    let buffer = host.createGpuBuffer(
      namespace,
      indexBufferDescriptor(byteSize = 4, access = gbaDynamic)
    )

    expect GpuHostError:
      host.updateGpuTexture(texture, newSeq[byte](16))
    host.retainGpuResourceForPresentation(texture)
    var frame = host.beginGpuFrame()
    expect GpuHostError:
      host.updateGpuTexture(buffer, newSeq[byte](16))
    expect GpuHostError:
      host.updateGpuTexture(texture, newSeq[byte](16))
    host.endGpuFrame(frame)
    check host.releaseGpuResourceFromPresentation(texture)

    check host.releaseGpuResource(texture)
    frame = host.beginGpuFrame()
    expect GpuHostError:
      host.updateGpuTexture(texture, newSeq[byte](16))
    host.endGpuFrame(frame)
    check context.textureUpdates == 0
    host.close()

  test "texture update callback failures and device loss fail closed":
    block missingCallback:
      let context = newContext()
      var value = context.backend
      value.updateTexture = nil
      let host = openGpuHost(value, ghoOwned)
      let namespace = host.createGpuNamespace("missing-update", standardBudget())
      expect GpuHostError:
        discard host.createGpuTexture(
          namespace,
          textureDescriptor(width = 2, height = 2, access = gtaDynamic)
        )
      check context.textureCreates == 0
      check context.textureUpdates == 0
      host.close()

    block backendFailure:
      let context = newContext()
      context.updateTextureStatus = gbsFailed
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("failed-update", standardBudget())
      let texture = host.createGpuTexture(
        namespace,
        textureDescriptor(width = 2, height = 2, access = gtaDynamic)
      )
      let frame = host.beginGpuFrame()
      expect GpuHostError:
        host.updateGpuTexture(texture, newSeq[byte](16))
      check context.textureUpdates == 1
      check host.isGpuResourceLive(texture)
      check host.gpuNamespaceUsage(namespace).transientBytes == 0
      host.endGpuFrame(frame)
      host.close()

    block deviceLoss:
      let context = newContext()
      context.updateTextureStatus = gbsDeviceLost
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("lost-update", standardBudget())
      let texture = host.createGpuTexture(
        namespace,
        textureDescriptor(width = 2, height = 2, access = gtaDynamic)
      )
      discard host.beginGpuFrame()
      expect GpuHostError:
        host.updateGpuTexture(texture, newSeq[byte](16))
      check context.textureUpdates == 1
      check host.state == ghsDeviceLost
      check not host.isGpuResourceLive(texture)
      check context.resourceDestroys == 0
      host.close()

  test "texture update budgets fail before backend work and remain atomic":
    for limitedBudget in [
      GpuResourceBudget(
        persistentBytes: 64,
        transientBytesPerFrame: 15,
        workUnitsPerFrame: 1,
        maxResources: 1
      ),
      GpuResourceBudget(
        persistentBytes: 64,
        transientBytesPerFrame: 16,
        workUnitsPerFrame: 0,
        maxResources: 1
      )
    ]:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("bounded-update", limitedBudget)
      let texture = host.createGpuTexture(
        namespace,
        textureDescriptor(width = 2, height = 2, access = gtaDynamic)
      )
      let frame = host.beginGpuFrame()
      expect GpuHostError:
        host.updateGpuTexture(texture, newSeq[byte](16))
      check context.textureUpdates == 0
      check host.gpuNamespaceUsage(namespace).transientBytes == 0
      check host.gpuNamespaceUsage(namespace).workUnits == 0
      host.endGpuFrame(frame)
      host.close()

gpuSuite "GPU raster texture synchronization":
  test "creation uploads the current raster revision as a dynamic texture":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("raster-upload", standardBudget())
    let raster = newRasterSurface(4, 3, [10'u8, 20, 30, 255])
    let upload = host.newGpuRasterTexture(namespace, raster)

    check upload.source == raster
    check upload.uploadedRevision == raster.revision
    check upload.config.usage == {gtuSampled}
    check context.textureCreates == 1
    check context.lastTexture.access == gtaDynamic
    check context.lastTexture.format == gtfRgba8
    check context.lastTextureDataBytes == 4 * 3 * RasterBytesPerPixel
    check host.isGpuResourceLive(upload.texture)

    check upload.closeGpuRasterTexture()
    check upload.isClosed
    check context.resourceDestroys == 1
    host.close()

  test "consecutive raster revisions upload only their published dirty regions":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("raster-partial", standardBudget())
    let raster = newRasterSurface(4, 4)
    let upload = host.newGpuRasterTexture(namespace, raster)

    raster.updateRegion(
      rasterRegion(1, 1, 2, 2),
      @[
        1'u8, 2, 3, 255, 4, 5, 6, 255,
        7, 8, 9, 255, 10, 11, 12, 255
      ]
    )
    check raster.publish()
    let frame = host.beginGpuFrame()
    let planned = upload.pendingGpuRasterTextureSync()
    check planned.kind == grtskPartial
    check planned.revision == 2
    check planned.regionCount == 1
    check planned.uploadedBytes == 24
    check upload.uploadedRevision == 1
    check context.textureUpdates == 0
    let synced = upload.syncGpuRasterTexture()
    check synced == planned
    check synced.kind == grtskPartial
    check synced.revision == 2
    check synced.regionCount == 1
    check synced.uploadedBytes == 24
    check context.textureUpdates == 1
    check context.lastTextureUpdateRegion == GpuTextureUpdateRegion(
      x: 1, y: 1, width: 2, height: 2
    )
    check context.lastTextureUpdateRowStride == 16
    check context.lastTextureUpdateBytes == 24
    check upload.uploadedRevision == 2
    check upload.syncGpuRasterTexture().kind == grtskUnchanged
    check context.textureUpdates == 1
    host.endGpuFrame(frame)

    check upload.closeGpuRasterTexture()
    host.close()

  test "same-size source replacement forces one complete upload":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("raster-source-swap", standardBudget())
    let first = newRasterSurface(4, 4, [255'u8, 0, 0, 255])
    let upload = host.newGpuRasterTexture(namespace, first)
    let replacement = newRasterSurface(4, 4, [0'u8, 0, 255, 255])
    replacement.updateRegion(rasterRegion(1, 1, 1, 1),
      @[0'u8, 255, 0, 255])
    check replacement.publish()
    expect ValueError:
      discard upload.replaceSource(nil)
    expect ValueError:
      discard upload.replaceSource(newRasterSurface(5, 4))
    check upload.source == first
    check not upload.replaceSource(first)
    check upload.replaceSource(replacement)
    check upload.source == replacement
    check upload.uploadedRevision == 0
    let frame = host.beginGpuFrame()
    let synced = upload.syncGpuRasterTexture()
    check synced.kind == grtskFull
    check synced.revision == replacement.revision
    check synced.uploadedBytes == uint64(4 * 4 * RasterBytesPerPixel)
    check context.textureUpdates == 1
    check upload.syncGpuRasterTexture().kind == grtskUnchanged
    host.endGpuFrame(frame)
    check upload.closeGpuRasterTexture()
    host.close()

  test "raster uploads catch up through history and fall back after its limits":
    block missedRevisions:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("raster-skipped", standardBudget())
      let raster = newRasterSurface(4, 4)
      let upload = host.newGpuRasterTexture(namespace, raster)
      raster.updateRegion(
        rasterRegion(0, 0, 1, 1), @[1'u8, 2, 3, 255]
      )
      check raster.publish()
      raster.updateRegion(
        rasterRegion(3, 3, 1, 1), @[4'u8, 5, 6, 255]
      )
      check raster.publish()

      let frame = host.beginGpuFrame()
      let recent = upload.syncGpuRasterTexture()
      check recent.kind == grtskPartial
      check recent.regionCount == 2
      check recent.uploadedBytes == 8
      check context.textureUpdates == 2
      check context.lastTextureUpdateRegion == GpuTextureUpdateRegion(
        x: 3, y: 3, width: 1, height: 1
      )
      host.endGpuFrame(frame)
      for _ in 0 .. MaxRasterDirtyRevisions:
        raster.updateRegion(rasterRegion(0, 0, 1, 1), [9'u8, 8, 7, 255])
        check raster.publish()
      let refresh = host.beginGpuFrame()
      let expired = upload.syncGpuRasterTexture()
      check expired.kind == grtskFull
      check expired.regionCount == 1
      check expired.uploadedBytes == 64
      check context.textureUpdates == 3
      check context.lastTextureUpdateRegion == GpuTextureUpdateRegion(
        width: 4, height: 4
      )
      host.endGpuFrame(refresh)
      check upload.closeGpuRasterTexture()
      host.close()

    block partialLimit:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("raster-limit", standardBudget())
      let raster = newRasterSurface(4, 4)
      var config = defaultGpuRasterTextureConfig()
      config.maxPartialRegions = 1
      let upload = host.newGpuRasterTexture(namespace, raster, config)
      raster.updateRegion(
        rasterRegion(0, 0, 1, 1), @[1'u8, 2, 3, 255]
      )
      check raster.publish()
      raster.updateRegion(
        rasterRegion(3, 3, 1, 1), @[4'u8, 5, 6, 255]
      )
      check raster.publish()

      let frame = host.beginGpuFrame()
      let synced = upload.syncGpuRasterTexture()
      check synced.kind == grtskFull
      check synced.uploadedBytes == 64
      check context.textureUpdates == 1
      host.endGpuFrame(frame)
      check upload.closeGpuRasterTexture()
      host.close()

  test "separated consecutive regions remain bounded partial uploads":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("raster-regions", standardBudget())
    let raster = newRasterSurface(4, 4)
    let upload = host.newGpuRasterTexture(namespace, raster)
    raster.updateRegion(
      rasterRegion(0, 0, 1, 1), @[1'u8, 2, 3, 255]
    )
    raster.updateRegion(
      rasterRegion(3, 3, 1, 1), @[4'u8, 5, 6, 255]
    )
    check raster.publish()

    let frame = host.beginGpuFrame()
    let synced = upload.syncGpuRasterTexture()
    check synced.kind == grtskPartial
    check synced.regionCount == 2
    check synced.uploadedBytes == 8
    check context.textureUpdates == 2
    check host.gpuNamespaceUsage(namespace).transientBytes == 8
    check host.gpuNamespaceUsage(namespace).workUnits == 2
    host.endGpuFrame(frame)
    check upload.closeGpuRasterTexture()
    host.close()

  test "partial synchronization validates its aggregate budget before upload":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "raster-aggregate-budget",
      GpuResourceBudget(
        persistentBytes: 64,
        transientBytesPerFrame: 7,
        workUnitsPerFrame: 2,
        maxResources: 1
      )
    )
    let raster = newRasterSurface(4, 4)
    let upload = host.newGpuRasterTexture(namespace, raster)
    raster.updateRegion(
      rasterRegion(0, 0, 1, 1), @[1'u8, 2, 3, 255]
    )
    raster.updateRegion(
      rasterRegion(3, 3, 1, 1), @[4'u8, 5, 6, 255]
    )
    check raster.publish()

    let frame = host.beginGpuFrame()
    expect GpuHostError:
      discard upload.syncGpuRasterTexture()
    check context.textureUpdates == 0
    check upload.uploadedRevision == 1
    check host.gpuNamespaceUsage(namespace).transientBytes == 0
    check host.gpuNamespaceUsage(namespace).workUnits == 0
    host.endGpuFrame(frame)
    check upload.closeGpuRasterTexture()
    host.close()

  test "failed synchronization keeps the last complete source revision":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("raster-retry", standardBudget())
    let raster = newRasterSurface(2, 2)
    let upload = host.newGpuRasterTexture(namespace, raster)
    raster.updateRegion(
      rasterRegion(0, 0, 1, 1), @[1'u8, 2, 3, 255]
    )
    check raster.publish()

    expect GpuHostError:
      discard upload.syncGpuRasterTexture()
    check upload.uploadedRevision == 1
    check context.textureUpdates == 0

    context.updateTextureStatus = gbsFailed
    var frame = host.beginGpuFrame()
    expect GpuHostError:
      discard upload.syncGpuRasterTexture()
    check upload.uploadedRevision == 1
    check context.textureUpdates == 1
    check host.gpuNamespaceUsage(namespace).transientBytes == 0
    check host.gpuNamespaceUsage(namespace).workUnits == 0
    host.endGpuFrame(frame)

    context.updateTextureStatus = gbsOk
    frame = host.beginGpuFrame()
    check upload.syncGpuRasterTexture().kind == grtskPartial
    check upload.uploadedRevision == 2
    expect GpuHostError:
      discard upload.closeGpuRasterTexture()
    check not upload.isClosed
    host.endGpuFrame(frame)
    check upload.closeGpuRasterTexture()
    host.close()

  test "invalid configuration and stale resources fail closed":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("raster-guards", standardBudget())
    let raster = newRasterSurface(2, 2)

    expect ValueError:
      discard host.newGpuRasterTexture(
        namespace,
        raster,
        GpuRasterTextureConfig(
          usage: {gtuSampled},
          maxPartialRegions: MaxRasterDirtyRegions + 1
        )
      )
    expect ValueError:
      discard host.newGpuRasterTexture(
        namespace,
        raster,
        GpuRasterTextureConfig(usage: {gtuReadback})
      )
    expect ValueError:
      discard host.newGpuRasterTexture(namespace, RasterSurface(nil))
    check context.textureCreates == 0

    let upload = host.newGpuRasterTexture(namespace, raster)
    check host.markGpuDeviceLost()
    check upload.isStale
    expect GpuHostError:
      discard upload.syncGpuRasterTexture()
    check upload.closeGpuRasterTexture()
    check context.resourceDestroys == 0
    host.close()

gpuSuite "GPU buffer resources":
  test "static vertex buffers map layout data accounting and destruction":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("vertex-buffers", standardBudget())
    let descriptor = vertexBufferDescriptor()
    let vertices = newSeq[byte](int(descriptor.byteSize))

    let buffer = host.createGpuBuffer(namespace, descriptor, vertices)
    check buffer.kind == grkBuffer
    check host.isGpuResourceLive(buffer)
    check descriptor.vertexStride() == 12
    check context.bufferCreates == 1
    check context.lastBuffer == descriptor
    check context.lastBufferDataBytes == vertices.len
    check host.gpuNamespaceUsage(namespace).persistentBytes == descriptor.byteSize

    check host.releaseGpuResource(buffer)
    check context.destroyedResources == @[1'u64]
    host.close()

  test "dynamic index buffers accept aligned bounded updates":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("dynamic-indices", standardBudget())
    let descriptor = indexBufferDescriptor(
      byteSize = 16,
      access = gbaDynamic,
      indexFormat = gifUint32
    )
    let buffer = host.createGpuBuffer(namespace, descriptor)

    let staging = @[90'u8, 91, 1, 2, 3, 4, 5, 6, 7, 8, 92, 93]
    host.updateGpuBuffer(buffer, 4, staging.toOpenArray(2, 9))
    check context.bufferUpdates == 1
    check context.lastBufferUpdateOffset == 4
    check context.lastBufferUpdateBytes == 8
    check context.lastBufferUpdateData == @[1'u8, 2, 3, 4, 5, 6, 7, 8]
    check host.gpuNamespaceUsage(namespace).persistentBytes == 16
    host.close()
    check context.resourceDestroys == 1

  test "dynamic vertex updates use whole layout strides":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("dynamic-vertices", standardBudget())
    let descriptor = vertexBufferDescriptor(byteSize = 36, access = gbaDynamic)
    let buffer = host.createGpuBuffer(
      namespace,
      descriptor,
      newSeq[byte](36)
    )
    host.updateGpuBuffer(buffer, 12, newSeq[byte](24))
    check context.lastBufferUpdateOffset == 12
    check context.lastBufferUpdateBytes == 24
    expect GpuHostError:
      host.updateGpuBuffer(buffer, 4, newSeq[byte](12))
    expect GpuHostError:
      host.updateGpuBuffer(buffer, 12, newSeq[byte](8))
    check context.bufferUpdates == 1
    host.close()

  test "storage buffers retain typed element and shader access metadata":
    for format in GpuStorageBufferFormat:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("storage-" & $format, standardBudget())
      let elementBytes = format.storageBufferElementBytes()
      let descriptor = storageBufferDescriptor(
        byteSize = elementBytes * 4,
        storageFormat = format
      )
      let buffer = host.createGpuBuffer(namespace, descriptor)
      check buffer.kind == grkBuffer
      check context.lastBuffer == descriptor
      check host.gpuNamespaceUsage(namespace).persistentBytes == elementBytes * 4
      host.close()
      check context.resourceDestroys == 1

  test "dynamic storage buffers accept aligned uploads for every shader access":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("storage-updates", standardBudget())
    let staging = @[99'u8, 98, 97, 96,
      0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11,
      12, 13, 14, 15, 95, 94, 93, 92]
    for access in GpuStorageAccess:
      let buffer = host.createGpuBuffer(
        namespace,
        storageBufferDescriptor(
          byteSize = 32,
          storageFormat = gsbfFloat32x2,
          storageAccess = access,
          label = "storage-update-" & $access
        )
      )
      host.updateGpuBuffer(buffer, 8, staging.toOpenArray(4, 19))
      check context.lastBufferUpdateOffset == 8
      check context.lastBufferUpdateData == @[
        0'u8, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15
      ]
      check host.releaseGpuResource(buffer)
    check context.bufferUpdates == 3
    host.close()

  test "storage uploads remain outside frames and preserve element bounds":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("storage-upload-safety", standardBudget())
    let buffer = host.createGpuBuffer(
      namespace,
      storageBufferDescriptor(
        byteSize = 64,
        storageFormat = gsbfFloat32x4,
        storageAccess = gsaReadWrite
      )
    )

    expect GpuHostError:
      host.updateGpuBuffer(buffer, 4, newSeq[byte](16))
    expect GpuHostError:
      host.updateGpuBuffer(buffer, 48, newSeq[byte](32))

    let frame = host.beginGpuFrame()
    expect GpuHostError:
      host.updateGpuBuffer(buffer, 0, newSeq[byte](16))
    host.endGpuFrame(frame)

    host.updateGpuBuffer(buffer, 16, newSeq[byte](32))
    check context.bufferUpdates == 1
    check context.lastBufferUpdateOffset == 16
    check context.lastBufferUpdateBytes == 32
    host.close()

  test "storage descriptors reject layout misalignment and unsupported compute":
    block invalidDescriptors:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("invalid-storage", standardBudget())
      var withLayout = storageBufferDescriptor()
      withLayout.vertexLayout = positionColorLayout()
      for descriptor in [
        storageBufferDescriptor(byteSize = 12, storageFormat = gsbfFloat32x4),
        withLayout
      ]:
        expect GpuHostError:
          discard host.createGpuBuffer(namespace, descriptor)
      check context.bufferCreates == 0
      host.close()

    block unsupportedCompute:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoBorrowed)
      let namespace = host.createGpuNamespace("no-compute-storage", standardBudget())
      expect GpuHostError:
        discard host.createGpuBuffer(namespace, storageBufferDescriptor())
      check context.bufferCreates == 0
      host.close()

  test "buffer descriptors reject malformed layouts and storage":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("invalid-buffers", standardBudget())

    var missingLayout = vertexBufferDescriptor()
    missingLayout.vertexLayout = @[]
    var duplicateSemantic = vertexBufferDescriptor()
    duplicateSemantic.vertexLayout.add duplicateSemantic.vertexLayout[0]
    var invalidComponents = vertexBufferDescriptor()
    invalidComponents.vertexLayout[0].components = 0
    var invalidNormalizedFloat = vertexBufferDescriptor()
    invalidNormalizedFloat.vertexLayout[0].normalized = true
    var invalidIntegerHalf = vertexBufferDescriptor()
    invalidIntegerHalf.vertexLayout[0].componentType = gvctHalf
    invalidIntegerHalf.vertexLayout[0].asInteger = true
    var indexWithLayout = indexBufferDescriptor()
    indexWithLayout.vertexLayout = positionColorLayout()

    for descriptor in [
      vertexBufferDescriptor(byteSize = 0),
      vertexBufferDescriptor(byteSize = 25),
      vertexBufferDescriptor(label = repeat('x', maxGpuResourceLabelBytes + 1)),
      missingLayout,
      duplicateSemantic,
      invalidComponents,
      invalidNormalizedFloat,
      invalidIntegerHalf,
      indexBufferDescriptor(byteSize = 3),
      indexWithLayout
    ]:
      expect GpuHostError:
        discard host.createGpuBuffer(namespace, descriptor, newSeq[byte](int(descriptor.byteSize)))

    expect GpuHostError:
      discard host.createGpuBuffer(
        namespace,
        vertexBufferDescriptor(),
        newSeq[byte](12)
      )
    expect GpuHostError:
      discard host.createGpuBuffer(namespace, vertexBufferDescriptor())
    check context.bufferCreates == 0
    host.close()

  test "buffer updates reject static stale empty unaligned and overflowing writes":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("update-validation", standardBudget())
    let staticBuffer = host.createGpuBuffer(
      namespace,
      indexBufferDescriptor(),
      newSeq[byte](12)
    )
    let dynamicBuffer = host.createGpuBuffer(
      namespace,
      indexBufferDescriptor(byteSize = 16, access = gbaDynamic)
    )

    expect GpuHostError:
      host.updateGpuBuffer(staticBuffer, 0, @[0'u8, 0'u8])
    expect GpuHostError:
      host.updateGpuBuffer(dynamicBuffer, 0, @[])
    expect GpuHostError:
      host.updateGpuBuffer(dynamicBuffer, 1, @[0'u8, 0'u8])
    expect GpuHostError:
      host.updateGpuBuffer(dynamicBuffer, 14, newSeq[byte](4))
    check context.bufferUpdates == 0

    check host.releaseGpuResource(dynamicBuffer)
    expect GpuHostError:
      host.updateGpuBuffer(dynamicBuffer, 0, @[0'u8, 0'u8])
    host.close()

  test "buffer backend failures and device loss preserve host invariants":
    block createFailure:
      let context = newContext()
      context.createBufferStatus = gbsFailed
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("create-failure", standardBudget())
      expect GpuHostError:
        discard host.createGpuBuffer(
          namespace,
          indexBufferDescriptor(),
          newSeq[byte](12)
        )
      check host.gpuNamespaceUsage(namespace) == GpuResourceUsage()
      check context.resourceDestroys == 0
      host.close()

  test "buffer budget and callback failures occur before backend allocation":
    block budgetFailure:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "buffer-budget",
        GpuResourceBudget(persistentBytes: 11, maxResources: 1)
      )
      expect GpuHostError:
        discard host.createGpuBuffer(
          namespace,
          indexBufferDescriptor(),
          newSeq[byte](12)
        )
      check context.bufferCreates == 0
      host.close()

    for missingCallback in 0 .. 2:
      let context = newContext()
      var value = context.backend
      case missingCallback
      of 0: value.createBuffer = nil
      of 1: value.updateBuffer = nil
      else: value.destroyResource = nil
      let host = openGpuHost(value, ghoOwned)
      let namespace = host.createGpuNamespace(
        "missing-" & $missingCallback,
        standardBudget()
      )
      if missingCallback == 1:
        let buffer = host.createGpuBuffer(
          namespace,
          indexBufferDescriptor(byteSize = 16, access = gbaDynamic)
        )
        expect GpuHostError:
          host.updateGpuBuffer(buffer, 0, @[0'u8, 0'u8])
        check context.bufferUpdates == 0
      else:
        expect GpuHostError:
          discard host.createGpuBuffer(
            namespace,
            indexBufferDescriptor(),
            newSeq[byte](12)
          )
        check context.bufferCreates == 0
      host.close()

  test "buffer update device loss invalidates mapped handles safely":
    let context = newContext()
    context.updateBufferStatus = gbsDeviceLost
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("update-loss", standardBudget())
    let buffer = host.createGpuBuffer(
      namespace,
      indexBufferDescriptor(byteSize = 16, access = gbaDynamic)
    )
    expect GpuHostError:
      host.updateGpuBuffer(buffer, 0, @[0'u8, 0'u8])
    check host.state == ghsDeviceLost
    check not host.isGpuResourceLive(buffer)
    check context.resourceDestroys == 0
    host.close()

  test "active frames reject buffer creation update and release":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("buffer-frame-lock", standardBudget())
    let buffer = host.createGpuBuffer(
      namespace,
      indexBufferDescriptor(byteSize = 16, access = gbaDynamic)
    )
    let frame = host.beginGpuFrame()
    expect GpuHostError:
      discard host.createGpuBuffer(
        namespace,
        indexBufferDescriptor(),
        newSeq[byte](12)
      )
    expect GpuHostError:
      host.updateGpuBuffer(buffer, 0, @[0'u8, 0'u8])
    expect GpuHostError:
      discard host.releaseGpuResource(buffer)
    host.endGpuFrame(frame)
    host.updateGpuBuffer(buffer, 0, @[0'u8, 0'u8])
    host.close()

gpuSuite "GPU render target mapping":
  test "offscreen color targets are accounted and destroyed":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("render-target", standardBudget())
    let descriptor = renderTargetDescriptor(
      width = 8,
      height = 4,
      format = gtfBgra8,
      usage = {gtuRenderTarget, gtuSampled, gtuBlitSource},
      label = "panel-layer"
    )
    let target = host.createGpuRenderTarget(namespace, descriptor)

    check target.kind == grkRenderTarget
    check host.isGpuResourceLive(target)
    check context.renderTargetCreates == 1
    check context.lastRenderTarget == descriptor
    check host.gpuNamespaceUsage(namespace).persistentBytes == 8'u64 * 4 * 4
    check host.gpuNamespaceUsage(namespace).resourceCount == 1

    check host.releaseGpuResource(target)
    check context.resourceDestroys == 1
    check context.destroyedResources == @[1'u64]
    check host.gpuNamespaceUsage(namespace) == GpuResourceUsage()
    host.close()

  test "render target validation happens before backend allocation":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("invalid-targets", standardBudget())

    for descriptor in [
      renderTargetDescriptor(width = 0),
      renderTargetDescriptor(height = 0),
      renderTargetDescriptor(width = 8193),
      renderTargetDescriptor(usage = {gtuSampled}),
      renderTargetDescriptor(usage = {gtuRenderTarget, gtuReadback}),
      renderTargetDescriptor(label = repeat('x', maxGpuResourceLabelBytes + 1))
    ]:
      expect GpuHostError:
        discard host.createGpuRenderTarget(namespace, descriptor)

    check context.renderTargetCreates == 0
    check host.gpuNamespaceUsage(namespace) == GpuResourceUsage()
    host.close()

  test "render target budget callback and backend failures preserve accounting":
    block budgetFailure:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "target-budget",
        GpuResourceBudget(persistentBytes: 255, maxResources: 1)
      )
      expect GpuHostError:
        discard host.createGpuRenderTarget(namespace, renderTargetDescriptor())
      check context.renderTargetCreates == 0
      host.close()

    block missingCallback:
      let context = newContext()
      var value = context.backend
      value.createRenderTarget = nil
      let host = openGpuHost(value, ghoOwned)
      let namespace = host.createGpuNamespace("missing-target", standardBudget())
      expect GpuHostError:
        discard host.createGpuRenderTarget(namespace, renderTargetDescriptor())
      check context.renderTargetCreates == 0
      host.close()

    block backendFailure:
      let context = newContext()
      context.createRenderTargetStatus = gbsFailed
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("failed-target", standardBudget())
      expect GpuHostError:
        discard host.createGpuRenderTarget(namespace, renderTargetDescriptor())
      check context.renderTargetCreates == 1
      check context.resourceDestroys == 0
      check host.gpuNamespaceUsage(namespace) == GpuResourceUsage()
      host.close()

  test "render target device loss and frame boundaries invalidate safely":
    block deviceLoss:
      let context = newContext()
      context.createRenderTargetStatus = gbsDeviceLost
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("target-loss", standardBudget())
      expect GpuHostError:
        discard host.createGpuRenderTarget(namespace, renderTargetDescriptor())
      check host.state == ghsDeviceLost
      check context.resourceDestroys == 0
      host.close()

    block activeFrame:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("target-frame", standardBudget())
      let token = host.beginGpuFrame()
      expect GpuHostError:
        discard host.createGpuRenderTarget(namespace, renderTargetDescriptor())
      check context.renderTargetCreates == 0
      host.endGpuFrame(token)
      let target = host.createGpuRenderTarget(namespace, renderTargetDescriptor())
      check host.isGpuResourceLive(target)
      host.close()
      check context.resourceDestroys == 1

gpuSuite "GPU shader mapping":
  test "compiled shader bytecode is accounted and destroyed":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("shader", standardBudget())
    let descriptor = shaderDescriptor(gssFragment, "panel-fragment")
    let bytecode = @[0x43'u8, 0x42'u8, 0x53'u8, 0x53'u8]
    let shader = host.createGpuShader(namespace, descriptor, bytecode)

    check shader.kind == grkShader
    check host.isGpuResourceLive(shader)
    check context.shaderCreates == 1
    check context.lastShader == descriptor
    check context.lastShaderBytecodeBytes == bytecode.len
    check host.gpuNamespaceUsage(namespace).persistentBytes == 4
    check host.gpuNamespaceUsage(namespace).resourceCount == 1

    check host.releaseGpuResource(shader)
    check context.resourceDestroys == 1
    check context.destroyedResources == @[1'u64]
    check host.gpuNamespaceUsage(namespace) == GpuResourceUsage()
    host.close()

  test "shader validation happens before backend allocation":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("invalid-shaders", standardBudget())

    expect GpuHostError:
      discard host.createGpuShader(namespace, shaderDescriptor(), @[])
    expect GpuHostError:
      discard host.createGpuShader(
        namespace,
        shaderDescriptor(label = repeat('x', maxGpuResourceLabelBytes + 1)),
        @[1'u8]
      )
    let validBuffer = GpuShaderStorageBufferLayout(
      stage: 0, format: gsbfFloat32, access: gsaRead
    )
    let validImage = GpuShaderStorageImageLayout(
      stage: 1, format: gtfRgba32F, access: gsaWrite
    )
    let validUniform = GpuShaderUniformLayout(
      nameId: gpuBindingNameId("u_material"),
      uniformType: gutVec4,
      arrayLength: 1
    )
    expect GpuHostError:
      discard host.createGpuShader(
        namespace,
        shaderDescriptor(gssCompute),
        @[1'u8],
        GpuShaderBindingLayout(storageBuffers: @[validBuffer])
      )
    expect GpuHostError:
      discard host.createGpuShader(
        namespace,
        shaderDescriptor(gssFragment),
        @[1'u8],
        GpuShaderBindingLayout(known: true, storageImages: @[validImage])
      )
    for layout in [
      GpuShaderBindingLayout(
        known: true,
        storageBuffers: @[
          validBuffer,
          GpuShaderStorageBufferLayout(
            stage: 0, format: gsbfUint32, access: gsaWrite
          )
        ]
      ),
      GpuShaderBindingLayout(
        known: true,
        storageBuffers: @[validBuffer],
        storageImages: @[
          GpuShaderStorageImageLayout(
            stage: 0, format: gtfRgba32F, access: gsaWrite
          )
        ]
      ),
      GpuShaderBindingLayout(
        known: true,
        storageImages: @[
          GpuShaderStorageImageLayout(
            stage: uint8(maxGpuStorageImageBindings),
            format: gtfRgba32F,
            access: gsaWrite
          )
        ]
      ),
      GpuShaderBindingLayout(
        known: true,
        uniforms: @[
          validUniform,
          GpuShaderUniformLayout(
            nameId: validUniform.nameId,
            uniformType: gutMat4,
            arrayLength: 1
          )
        ]
      ),
      GpuShaderBindingLayout(
        known: true,
        uniforms: @[
          GpuShaderUniformLayout(
            nameId: gpuBindingNameId("u_invalid"),
            uniformType: gutVec4
          )
        ]
      )
    ]:
      expect GpuHostError:
        discard host.createGpuShader(
          namespace,
          shaderDescriptor(gssCompute),
          @[1'u8],
          layout
        )
    var tooManyBuffers = GpuShaderBindingLayout(known: true)
    for stage in 0 .. maxGpuStorageBufferBindings:
      tooManyBuffers.storageBuffers.add GpuShaderStorageBufferLayout(
        stage: uint8(stage mod maxGpuStorageBufferBindings),
        format: gsbfFloat32,
        access: gsaRead
      )
    expect GpuHostError:
      discard host.createGpuShader(
        namespace,
        shaderDescriptor(gssCompute),
        @[1'u8],
        tooManyBuffers
      )
    var tooManyUniforms = GpuShaderBindingLayout(known: true)
    for index in 0 .. maxGpuUniformBindings:
      tooManyUniforms.uniforms.add GpuShaderUniformLayout(
        nameId: gpuBindingNameId("u_value_" & $index),
        uniformType: gutVec4,
        arrayLength: 1
      )
    expect GpuHostError:
      discard host.createGpuShader(
        namespace,
        shaderDescriptor(gssCompute),
        @[1'u8],
        tooManyUniforms
      )
    check context.shaderCreates == 0
    check host.gpuNamespaceUsage(namespace) == GpuResourceUsage()
    host.close()

    let noComputeContext = newContext()
    var noComputeBackend = noComputeContext.backend
    noComputeBackend.openOwned = proc(
        context: GpuBackendContext;
        config: GpuHostConfig;
        info: var GpuBackendInfo
    ): GpuBackendStatus {.nimcall, raises: [].} =
      discard context
      discard config
      info = GpuBackendInfo(rendererName: "no-compute", computeSupported: false)
      gbsOk
    let noComputeHost = openGpuHost(noComputeBackend, ghoOwned)
    let noComputeNamespace = noComputeHost.createGpuNamespace(
      "no-compute-shader",
      standardBudget()
    )
    expect GpuHostError:
      discard noComputeHost.createGpuShader(
        noComputeNamespace,
        shaderDescriptor(gssCompute),
        @[1'u8]
      )
    check noComputeContext.shaderCreates == 0
    noComputeHost.close()

  test "shader budget callback and backend failures preserve accounting":
    block budgetFailure:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "shader-budget",
        GpuResourceBudget(persistentBytes: 3, maxResources: 1)
      )
      expect GpuHostError:
        discard host.createGpuShader(
          namespace,
          shaderDescriptor(),
          @[1'u8, 2'u8, 3'u8, 4'u8]
        )
      check context.shaderCreates == 0
      host.close()

    block missingCallback:
      let context = newContext()
      var value = context.backend
      value.createShader = nil
      let host = openGpuHost(value, ghoOwned)
      let namespace = host.createGpuNamespace("missing-shader", standardBudget())
      expect GpuHostError:
        discard host.createGpuShader(namespace, shaderDescriptor(), @[1'u8])
      check context.shaderCreates == 0
      host.close()

    block backendFailure:
      let context = newContext()
      context.createShaderStatus = gbsFailed
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("failed-shader", standardBudget())
      expect GpuHostError:
        discard host.createGpuShader(namespace, shaderDescriptor(), @[1'u8])
      check context.shaderCreates == 1
      check context.resourceDestroys == 0
      check host.gpuNamespaceUsage(namespace) == GpuResourceUsage()
      host.close()

  test "shader device loss and frame boundaries invalidate safely":
    block deviceLoss:
      let context = newContext()
      context.createShaderStatus = gbsDeviceLost
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("shader-loss", standardBudget())
      expect GpuHostError:
        discard host.createGpuShader(namespace, shaderDescriptor(), @[1'u8])
      check host.state == ghsDeviceLost
      check context.resourceDestroys == 0
      host.close()

    block activeFrame:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("shader-frame", standardBudget())
      let token = host.beginGpuFrame()
      expect GpuHostError:
        discard host.createGpuShader(namespace, shaderDescriptor(), @[1'u8])
      check context.shaderCreates == 0
      host.endGpuFrame(token)
      let shader = host.createGpuShader(namespace, shaderDescriptor(), @[1'u8])
      check host.isGpuResourceLive(shader)
      host.close()
      check context.resourceDestroys == 1

gpuSuite "GPU pipeline mapping":
  test "graphics and compute pipelines retain typed shader dependencies":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "pipelines",
      GpuResourceBudget(persistentBytes: 32, maxResources: 5)
    )
    let vertex = host.createGpuShader(
      namespace,
      shaderDescriptor(gssVertex, "vertex"),
      @[1'u8]
    )
    let fragment = host.createGpuShader(
      namespace,
      shaderDescriptor(gssFragment, "fragment"),
      @[2'u8]
    )
    let graphicsDescriptor = graphicsPipelineDescriptor(vertex, fragment)
    let graphics = host.createGpuGraphicsPipeline(namespace, graphicsDescriptor)

    check graphics.kind == grkPipeline
    check host.isGpuResourceLive(graphics)
    check context.graphicsPipelineCreates == 1
    check context.lastGraphicsPipeline == graphicsDescriptor
    check context.lastPipelineShaders == @[1'u64, 2'u64]
    check host.gpuNamespaceUsage(namespace).persistentBytes == 2
    check host.gpuNamespaceUsage(namespace).resourceCount == 3
    expect GpuHostError:
      discard host.releaseGpuResource(vertex)

    check host.releaseGpuResource(graphics)
    check host.releaseGpuResource(vertex)
    check host.releaseGpuResource(fragment)

    let compute = host.createGpuShader(
      namespace,
      shaderDescriptor(gssCompute, "compute"),
      @[3'u8]
    )
    let computeDescriptor = computePipelineDescriptor(compute)
    let computePipeline = host.createGpuComputePipeline(
      namespace,
      computeDescriptor
    )
    check context.computePipelineCreates == 1
    check context.lastComputePipeline == computeDescriptor
    check context.lastPipelineShaders == @[4'u64]
    expect GpuHostError:
      discard host.releaseGpuResource(compute)
    check host.releaseGpuResource(computePipeline)
    check host.releaseGpuResource(compute)
    check host.gpuNamespaceUsage(namespace) == GpuResourceUsage()
    host.close()

  test "pipeline validation rejects unsafe shader relationships before backend work":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let budget = GpuResourceBudget(persistentBytes: 64, maxResources: 12)
    let first = host.createGpuNamespace("first-pipelines", budget)
    let second = host.createGpuNamespace("second-pipelines", budget)
    let vertex = host.createGpuShader(first, shaderDescriptor(gssVertex), @[1'u8])
    let fragment = host.createGpuShader(
      first,
      shaderDescriptor(gssFragment),
      @[2'u8]
    )
    let foreignFragment = host.createGpuShader(
      second,
      shaderDescriptor(gssFragment),
      @[3'u8]
    )

    expect GpuHostError:
      discard host.createGpuGraphicsPipeline(
        first,
        graphicsPipelineDescriptor(vertex, foreignFragment)
      )
    expect GpuHostError:
      discard host.createGpuGraphicsPipeline(
        first,
        graphicsPipelineDescriptor(fragment, vertex)
      )
    var noWrites = graphicsPipelineDescriptor(vertex, fragment)
    noWrites.blend.writeMask = {}
    expect GpuHostError:
      discard host.createGpuGraphicsPipeline(first, noWrites)
    var noLayout = graphicsPipelineDescriptor(vertex, fragment)
    noLayout.vertexLayout = @[]
    expect GpuHostError:
      discard host.createGpuGraphicsPipeline(first, noLayout)
    expect GpuHostError:
      discard host.createGpuGraphicsPipeline(
        first,
        graphicsPipelineDescriptor(
          vertex,
          fragment,
          repeat('p', maxGpuResourceLabelBytes + 1)
        )
      )
    expect GpuHostError:
      discard host.createGpuComputePipeline(
        first,
        computePipelineDescriptor(vertex)
      )
    check context.graphicsPipelineCreates == 0
    check context.computePipelineCreates == 0
    host.close()

  test "pipeline callback budget and backend failures preserve accounting":
    block missingCallback:
      let context = newContext()
      var value = context.backend
      value.createGraphicsPipeline = nil
      let host = openGpuHost(value, ghoOwned)
      let namespace = host.createGpuNamespace(
        "missing-pipeline",
        GpuResourceBudget(persistentBytes: 8, maxResources: 3)
      )
      let vertex = host.createGpuShader(
        namespace,
        shaderDescriptor(gssVertex),
        @[1'u8]
      )
      let fragment = host.createGpuShader(
        namespace,
        shaderDescriptor(gssFragment),
        @[2'u8]
      )
      expect GpuHostError:
        discard host.createGpuGraphicsPipeline(
          namespace,
          graphicsPipelineDescriptor(vertex, fragment)
        )
      check context.graphicsPipelineCreates == 0
      host.close()

    block resourceBudget:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "pipeline-budget",
        GpuResourceBudget(persistentBytes: 8, maxResources: 2)
      )
      let vertex = host.createGpuShader(
        namespace,
        shaderDescriptor(gssVertex),
        @[1'u8]
      )
      let fragment = host.createGpuShader(
        namespace,
        shaderDescriptor(gssFragment),
        @[2'u8]
      )
      expect GpuHostError:
        discard host.createGpuGraphicsPipeline(
          namespace,
          graphicsPipelineDescriptor(vertex, fragment)
        )
      check context.graphicsPipelineCreates == 0
      host.close()

    block backendFailure:
      let context = newContext()
      context.createGraphicsPipelineStatus = gbsFailed
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "failed-pipeline",
        GpuResourceBudget(persistentBytes: 8, maxResources: 3)
      )
      let vertex = host.createGpuShader(
        namespace,
        shaderDescriptor(gssVertex),
        @[1'u8]
      )
      let fragment = host.createGpuShader(
        namespace,
        shaderDescriptor(gssFragment),
        @[2'u8]
      )
      expect GpuHostError:
        discard host.createGpuGraphicsPipeline(
          namespace,
          graphicsPipelineDescriptor(vertex, fragment)
        )
      check context.graphicsPipelineCreates == 1
      check host.gpuNamespaceUsage(namespace).resourceCount == 2
      check context.resourceDestroys == 0
      host.close()

  test "pipeline device loss frame boundaries and teardown order are safe":
    block deviceLoss:
      let context = newContext()
      context.createComputePipelineStatus = gbsDeviceLost
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "pipeline-loss",
        GpuResourceBudget(persistentBytes: 8, maxResources: 2)
      )
      let compute = host.createGpuShader(
        namespace,
        shaderDescriptor(gssCompute),
        @[1'u8]
      )
      expect GpuHostError:
        discard host.createGpuComputePipeline(
          namespace,
          computePipelineDescriptor(compute)
        )
      check host.state == ghsDeviceLost
      check not host.isGpuResourceLive(compute)
      host.close()

    block activeFrame:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "pipeline-frame",
        GpuResourceBudget(persistentBytes: 8, maxResources: 3)
      )
      let vertex = host.createGpuShader(
        namespace,
        shaderDescriptor(gssVertex),
        @[1'u8]
      )
      let fragment = host.createGpuShader(
        namespace,
        shaderDescriptor(gssFragment),
        @[2'u8]
      )
      let token = host.beginGpuFrame()
      expect GpuHostError:
        discard host.createGpuGraphicsPipeline(
          namespace,
          graphicsPipelineDescriptor(vertex, fragment)
        )
      host.endGpuFrame(token)
      discard host.createGpuGraphicsPipeline(
        namespace,
        graphicsPipelineDescriptor(vertex, fragment)
      )
      host.close()
      check context.destroyedResources == @[3'u64, 2'u64, 1'u64]

gpuSuite "GPU binding resources":
  test "uniforms and samplers map typed descriptors and accounting":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "binding-resources",
      GpuResourceBudget(persistentBytes: 128, maxResources: 4)
    )
    let uniform = host.createGpuUniform(
      namespace,
      uniformDescriptor(
        name = "u_cbssPalette",
        uniformType = gutMat4,
        arrayLength = 2,
        label = "palette"
      )
    )
    let sampler = host.createGpuSampler(
      namespace,
      GpuSamplerDescriptor(
        name: "s_cbssSurface",
        addressU: gsamMirror,
        addressV: gsamClamp,
        addressW: gsamBorder,
        minFilter: gsfNearest,
        magFilter: gsfAnisotropic,
        mipFilter: gsfNearest,
        borderColorIndex: 15,
        label: "surface"
      )
    )

    check host.isGpuResourceLive(uniform)
    check host.isGpuResourceLive(sampler)
    check context.uniformCreates == 1
    check context.samplerCreates == 1
    check context.lastUniform.name == "u_cbssPalette"
    check context.lastUniform.uniformType == gutMat4
    check context.lastUniform.arrayLength == 2
    check context.lastSampler.addressW == gsamBorder
    check context.lastSampler.borderColorIndex == 15
    check host.gpuNamespaceUsage(namespace).persistentBytes == 128
    check host.gpuNamespaceUsage(namespace).resourceCount == 2

    check host.releaseGpuResource(sampler)
    check host.releaseGpuResource(uniform)
    check context.destroyedResources == @[2'u64, 1'u64]
    host.close()

  test "binding descriptors fail before backend allocation":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "invalid-bindings",
      GpuResourceBudget(persistentBytes: 256, maxResources: 8)
    )

    for name in ["", "1value", "bad-value", "bad value"]:
      expect GpuHostError:
        discard host.createGpuUniform(namespace, uniformDescriptor(name = name))
    expect GpuHostError:
      discard host.createGpuUniform(
        namespace,
        uniformDescriptor(arrayLength = 0)
      )
    expect GpuHostError:
      discard host.createGpuUniform(
        namespace,
        uniformDescriptor(label = repeat('u', maxGpuResourceLabelBytes + 1))
      )
    check context.uniformCreates == 0

    for name in ["", "2sampler", "bad-sampler", "bad sampler"]:
      expect GpuHostError:
        discard host.createGpuSampler(namespace, samplerDescriptor(name = name))
    var invalidBorder = samplerDescriptor()
    invalidBorder.borderColorIndex = 16
    expect GpuHostError:
      discard host.createGpuSampler(namespace, invalidBorder)
    var invalidMip = samplerDescriptor()
    invalidMip.mipFilter = gsfAnisotropic
    expect GpuHostError:
      discard host.createGpuSampler(namespace, invalidMip)
    check context.samplerCreates == 0

    let token = host.beginGpuFrame()
    expect GpuHostError:
      discard host.createGpuUniform(namespace, uniformDescriptor())
    expect GpuHostError:
      discard host.createGpuSampler(namespace, samplerDescriptor())
    host.endGpuFrame(token)
    host.close()

  test "binding callback budget failure and device loss preserve invariants":
    block missingCallbacks:
      let context = newContext()
      var backend = context.backend
      backend.createUniform = nil
      backend.createSampler = nil
      let host = openGpuHost(backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "missing-binding-callbacks",
        GpuResourceBudget(persistentBytes: 64, maxResources: 2)
      )
      expect GpuHostError:
        discard host.createGpuUniform(namespace, uniformDescriptor())
      expect GpuHostError:
        discard host.createGpuSampler(namespace, samplerDescriptor())
      check host.gpuNamespaceUsage(namespace).resourceCount == 0
      host.close()

    block budgetFailure:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "binding-budget",
        GpuResourceBudget(persistentBytes: 15, maxResources: 1)
      )
      expect GpuHostError:
        discard host.createGpuUniform(namespace, uniformDescriptor())
      check context.uniformCreates == 0
      check host.gpuNamespaceUsage(namespace).resourceCount == 0
      host.close()

    block backendFailure:
      let context = newContext()
      context.createSamplerStatus = gbsFailed
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "binding-failure",
        GpuResourceBudget(persistentBytes: 64, maxResources: 1)
      )
      expect GpuHostError:
        discard host.createGpuSampler(namespace, samplerDescriptor())
      check context.samplerCreates == 1
      check host.gpuNamespaceUsage(namespace).resourceCount == 0
      host.close()

    block deviceLoss:
      let context = newContext()
      context.createUniformStatus = gbsDeviceLost
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "binding-loss",
        GpuResourceBudget(persistentBytes: 64, maxResources: 1)
      )
      expect GpuHostError:
        discard host.createGpuUniform(namespace, uniformDescriptor())
      check host.state == ghsDeviceLost
      check host.gpuNamespaceUsage(namespace).resourceCount == 0
      host.close()

gpuSuite "GPU command bindings":
  test "draw and compute bindings resolve before backend submission":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace(
      "command-bindings",
      GpuResourceBudget(
        persistentBytes: 4096,
        workUnitsPerFrame: 4,
        maxResources: 16
      )
    )
    let drawing = host.createDrawingResources(namespace)
    let sampledTexture = host.createGpuTexture(
      namespace,
      textureDescriptor(usage = {gtuSampled})
    )
    let storageTexture = host.createGpuTexture(
      namespace,
      textureDescriptor(usage = {gtuSampled, gtuStorage})
    )
    let storageBuffer = host.createGpuBuffer(
      namespace,
      storageBufferDescriptor(storageFormat = gsbfFloat32x4)
    )
    let uniform = host.createGpuUniform(namespace, uniformDescriptor())
    let sampler = host.createGpuSampler(namespace, samplerDescriptor())
    let computeShader = host.createGpuShader(
      namespace,
      shaderDescriptor(gssCompute),
      @[3'u8]
    )
    let computePipeline = host.createGpuComputePipeline(
      namespace,
      computePipelineDescriptor(computeShader)
    )

    let token = host.beginGpuFrame()
    host.submitGpuDraw(
      namespace,
      graphicsPass(),
      GpuDrawCommand(
        pipeline: drawing.pipeline,
        vertexBuffer: drawing.vertexBuffer,
        vertexCount: 2,
        bindings: GpuBindingSet(
          uniforms: @[
            GpuUniformBinding(
              uniform: uniform,
              values: @[0.25'f32, 0.5'f32, 0.75'f32, 1'f32]
            )
          ],
          textures: @[
            GpuTextureBinding(
              stage: 3,
              sampler: sampler,
              texture: sampledTexture
            )
          ]
        )
      )
    )
    check context.lastBindings.uniforms.len == 1
    check context.lastBindings.uniforms[0].descriptor.name == "u_cbssValue"
    check context.lastBindings.uniforms[0].values[2] == 0.75'f32
    check context.lastBindings.textures.len == 1
    check context.lastBindings.textures[0].stage == 3
    check context.lastBindings.textures[0].samplerDescriptor.addressU == gsamClamp

    host.dispatchGpuCompute(
      namespace,
      GpuComputeCommand(
        pipeline: computePipeline,
        groupsX: 2,
        groupsY: 1,
        groupsZ: 1,
        bindings: GpuBindingSet(
          uniforms: @[
            GpuUniformBinding(
              uniform: uniform,
              values: @[1'f32, 2'f32, 3'f32, 4'f32]
            )
          ],
          storageImages: @[
            GpuStorageImageBinding(
              stage: 4,
              texture: storageTexture,
              access: gsaReadWrite
            )
          ],
          storageBuffers: @[
            GpuStorageBufferBinding(
              stage: 5,
              buffer: storageBuffer,
              access: gsaRead
            )
          ]
        )
      )
    )
    check context.lastBindings.storageImages.len == 1
    check context.lastBindings.storageImages[0].stage == 4
    check context.lastBindings.storageImages[0].format == gtfRgba8
    check context.lastBindings.storageImages[0].access == gsaReadWrite
    check context.lastBindings.storageBuffers.len == 1
    check context.lastBindings.storageBuffers[0].stage == 5
    check context.lastBindings.storageBuffers[0].descriptor.storageFormat ==
      gsbfFloat32x4
    check context.lastBindings.storageBuffers[0].access == gsaRead
    host.endGpuFrame(token)
    host.close()

  test "graphics and compute can sample earlier RenderTargets without feedback":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace(
      "multipass-graphics",
      GpuResourceBudget(
        persistentBytes: 8192,
        workUnitsPerFrame: 8,
        maxResources: 12
      )
    )
    let drawing = host.createDrawingResources(namespace)
    let sampler = host.createGpuSampler(namespace, samplerDescriptor())
    let source = host.createGpuRenderTarget(
      namespace, renderTargetDescriptor(label = "previous-pass")
    )
    let target = host.createGpuRenderTarget(
      namespace, renderTargetDescriptor(label = "next-pass")
    )
    let unsampled = host.createGpuRenderTarget(
      namespace, renderTargetDescriptor(
        usage = {gtuRenderTarget}, label = "unsampled-pass"
      )
    )
    let computeShader = host.createGpuShader(
      namespace, shaderDescriptor(gssCompute), @[3'u8]
    )
    let computePipeline = host.createGpuComputePipeline(
      namespace, computePipelineDescriptor(computeShader)
    )
    let pass = graphicsPass(width = 8, height = 8, renderTarget = target)
    let command = GpuDrawCommand(
      pipeline: drawing.pipeline,
      vertexBuffer: drawing.vertexBuffer,
      vertexCount: 2,
      bindings: GpuBindingSet(textures: @[
        GpuTextureBinding(stage: 0, sampler: sampler, texture: source)
      ])
    )
    let token = host.beginGpuFrame()
    host.submitGpuDraw(
      namespace,
      graphicsPass(width = 8, height = 8, renderTarget = source),
      GpuDrawCommand(
        pipeline: drawing.pipeline,
        vertexBuffer: drawing.vertexBuffer,
        vertexCount: 2
      )
    )
    host.submitGpuDraw(namespace, pass, command)
    check context.graphicsPassBegins == 2
    check context.drawSubmits == 2
    check context.presentationTextureResolves == 1
    check context.lastBindings.textures[0].texture.backendResourceIdValue() >=
      10_000'u64

    var invalid = command
    invalid.bindings.textures = @[
      GpuTextureBinding(stage: 0, sampler: sampler, texture: target)
    ]
    expect GpuHostError:
      host.submitGpuDraws(namespace, pass, [command, invalid])
    invalid.bindings.textures = @[
      GpuTextureBinding(stage: 0, sampler: sampler, texture: unsampled)
    ]
    expect GpuHostError:
      host.submitGpuDraw(namespace, pass, invalid)
    check context.graphicsPassBegins == 2
    check context.drawSubmits == 2
    check context.presentationTextureResolves == 1

    context.resolvePresentationTextureStatus = gbsUnsupported
    expect GpuHostError:
      host.submitGpuDraw(namespace, pass, command)
    check context.graphicsPassBegins == 2
    check context.drawSubmits == 2
    context.resolvePresentationTextureStatus = gbsOk
    host.dispatchGpuCompute(
      namespace,
      GpuComputeCommand(
        pipeline: computePipeline,
        groupsX: 1,
        groupsY: 1,
        groupsZ: 1,
        bindings: GpuBindingSet(textures: @[
          GpuTextureBinding(stage: 0, sampler: sampler, texture: source)
        ])
      )
    )
    check context.computeDispatches == 1
    check context.presentationTextureResolves == 3
    host.endGpuFrame(token)
    host.close()

  test "invalid command bindings never reach a graphics pass or dispatch":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let budget = GpuResourceBudget(
      persistentBytes: 8192,
      workUnitsPerFrame: 64,
      maxResources: 32
    )
    let namespace = host.createGpuNamespace("invalid-command-bindings", budget)
    let foreign = host.createGpuNamespace("foreign-command-bindings", budget)
    let drawing = host.createDrawingResources(namespace)
    let sampled = host.createGpuTexture(
      namespace,
      textureDescriptor(usage = {gtuSampled})
    )
    let notSampled = host.createGpuTexture(
      namespace,
      textureDescriptor(usage = {gtuBlitDestination})
    )
    let storage = host.createGpuTexture(
      namespace,
      textureDescriptor(usage = {gtuStorage})
    )
    let storageBuffer = host.createGpuBuffer(
      namespace,
      storageBufferDescriptor()
    )
    let readOnlyStorageBuffer = host.createGpuBuffer(
      namespace,
      storageBufferDescriptor(storageAccess = gsaRead)
    )
    let writeOnlyStorageBuffer = host.createGpuBuffer(
      namespace,
      storageBufferDescriptor(storageAccess = gsaWrite)
    )
    let uniform = host.createGpuUniform(namespace, uniformDescriptor())
    let sampler = host.createGpuSampler(namespace, samplerDescriptor())
    let foreignSampler = host.createGpuSampler(foreign, samplerDescriptor())
    let computeShader = host.createGpuShader(
      namespace,
      shaderDescriptor(gssCompute),
      @[3'u8]
    )
    let computePipeline = host.createGpuComputePipeline(
      namespace,
      computePipelineDescriptor(computeShader)
    )
    let base = GpuDrawCommand(
      pipeline: drawing.pipeline,
      vertexBuffer: drawing.vertexBuffer,
      vertexCount: 2
    )
    let token = host.beginGpuFrame()

    for values in [
      @[1'f32, 2'f32, 3'f32],
      @[1'f32, 2'f32, 3'f32, Inf.float32]
    ]:
      var command = base
      command.bindings.uniforms = @[
        GpuUniformBinding(uniform: uniform, values: values)
      ]
      expect GpuHostError:
        host.submitGpuDraw(namespace, graphicsPass(), command)

    var duplicateUniform = base
    duplicateUniform.bindings.uniforms = @[
      GpuUniformBinding(uniform: uniform, values: @[1'f32, 2, 3, 4]),
      GpuUniformBinding(uniform: uniform, values: @[4'f32, 3, 2, 1])
    ]
    expect GpuHostError:
      host.submitGpuDraw(namespace, graphicsPass(), duplicateUniform)

    for textureBinding in [
      GpuTextureBinding(stage: 0, sampler: foreignSampler, texture: sampled),
      GpuTextureBinding(stage: 0, sampler: sampler, texture: notSampled),
      GpuTextureBinding(stage: uint8(maxGpuTextureBindings), sampler: sampler,
        texture: sampled)
    ]:
      var command = base
      command.bindings.textures = @[textureBinding]
      expect GpuHostError:
        host.submitGpuDraw(namespace, graphicsPass(), command)

    var duplicateStage = base
    duplicateStage.bindings.textures = @[
      GpuTextureBinding(stage: 1, sampler: sampler, texture: sampled),
      GpuTextureBinding(stage: 1, sampler: sampler, texture: sampled)
    ]
    expect GpuHostError:
      host.submitGpuDraw(namespace, graphicsPass(), duplicateStage)

    var storageOnDraw = base
    storageOnDraw.bindings.storageImages = @[
      GpuStorageImageBinding(stage: 0, texture: storage, access: gsaRead)
    ]
    expect GpuHostError:
      host.submitGpuDraw(namespace, graphicsPass(), storageOnDraw)
    storageOnDraw.bindings.storageImages = @[]
    storageOnDraw.bindings.storageBuffers = @[
      GpuStorageBufferBinding(
        stage: 0,
        buffer: storageBuffer,
        access: gsaReadWrite
      )
    ]
    expect GpuHostError:
      host.submitGpuDraw(namespace, graphicsPass(), storageOnDraw)

    let computeBase = GpuComputeCommand(
      pipeline: computePipeline,
      groupsX: 1,
      groupsY: 1,
      groupsZ: 1
    )
    for imageBinding in [
      GpuStorageImageBinding(stage: 0, texture: sampled, access: gsaRead),
      GpuStorageImageBinding(stage: 0, texture: storage, access: gsaWrite, mip: 1),
      GpuStorageImageBinding(stage: uint8(maxGpuStorageImageBindings),
        texture: storage, access: gsaReadWrite)
    ]:
      var command = computeBase
      command.bindings.storageImages = @[imageBinding]
      expect GpuHostError:
        host.dispatchGpuCompute(namespace, command)

    for bufferBinding in [
      GpuStorageBufferBinding(
        stage: 0,
        buffer: drawing.vertexBuffer,
        access: gsaRead
      ),
      GpuStorageBufferBinding(
        stage: 0,
        buffer: readOnlyStorageBuffer,
        access: gsaWrite
      ),
      GpuStorageBufferBinding(
        stage: 0,
        buffer: writeOnlyStorageBuffer,
        access: gsaRead
      ),
      GpuStorageBufferBinding(
        stage: uint8(maxGpuStorageBufferBindings),
        buffer: storageBuffer,
        access: gsaReadWrite
      )
    ]:
      var command = computeBase
      command.bindings.storageBuffers = @[bufferBinding]
      expect GpuHostError:
        host.dispatchGpuCompute(namespace, command)

    var duplicateStorageBuffer = computeBase
    duplicateStorageBuffer.bindings.storageBuffers = @[
      GpuStorageBufferBinding(stage: 0, buffer: storageBuffer, access: gsaRead),
      GpuStorageBufferBinding(stage: 1, buffer: storageBuffer, access: gsaWrite)
    ]
    expect GpuHostError:
      host.dispatchGpuCompute(namespace, duplicateStorageBuffer)

    var crossStage = computeBase
    crossStage.bindings.textures = @[
      GpuTextureBinding(stage: 2, sampler: sampler, texture: sampled)
    ]
    crossStage.bindings.storageImages = @[
      GpuStorageImageBinding(stage: 2, texture: storage, access: gsaReadWrite)
    ]
    expect GpuHostError:
      host.dispatchGpuCompute(namespace, crossStage)

    crossStage.bindings.storageImages = @[]
    crossStage.bindings.storageBuffers = @[
      GpuStorageBufferBinding(stage: 2, buffer: storageBuffer, access: gsaRead)
    ]
    expect GpuHostError:
      host.dispatchGpuCompute(namespace, crossStage)

    var tooManyUniforms = base
    for index in 0 .. maxGpuUniformBindings:
      discard index
      tooManyUniforms.bindings.uniforms.add GpuUniformBinding(
        uniform: uniform,
        values: @[1'f32, 2, 3, 4]
      )
    expect GpuHostError:
      host.submitGpuDraw(namespace, graphicsPass(), tooManyUniforms)

    var tooManyStorageBuffers = computeBase
    for stage in 0 .. maxGpuStorageBufferBindings:
      tooManyStorageBuffers.bindings.storageBuffers.add GpuStorageBufferBinding(
        stage: uint8(stage mod maxGpuStorageBufferBindings),
        buffer: storageBuffer,
        access: gsaRead
      )
    expect GpuHostError:
      host.dispatchGpuCompute(namespace, tooManyStorageBuffers)

    check context.graphicsPassBegins == 0
    check context.drawSubmits == 0
    check context.computeDispatches == 0
    check host.gpuNamespaceUsage(namespace).workUnits == 0
    host.endGpuFrame(token)
    host.close()

  test "typed compute layouts reject mismatched runtime storage bindings":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace(
      "typed-compute-layout",
      GpuResourceBudget(
        persistentBytes: 32768,
        workUnitsPerFrame: 32,
        maxResources: 16
      )
    )
    let layout = GpuShaderBindingLayout(
      known: true,
      storageBuffers: @[
        GpuShaderStorageBufferLayout(
          stage: 1, format: gsbfFloat32x4, access: gsaReadWrite
        )
      ],
      storageImages: @[
        GpuShaderStorageImageLayout(
          stage: 3, format: gtfRgba32F, access: gsaWrite
        )
      ]
    )
    let shader = host.createGpuShader(
      namespace,
      shaderDescriptor(gssCompute, "typed-compute"),
      @[1'u8],
      layout
    )
    let pipeline = host.createGpuComputePipeline(
      namespace,
      computePipelineDescriptor(shader)
    )
    let matchingBuffer = host.createGpuBuffer(
      namespace,
      storageBufferDescriptor(storageFormat = gsbfFloat32x4)
    )
    let wrongFormatBuffer = host.createGpuBuffer(
      namespace,
      storageBufferDescriptor(storageFormat = gsbfUint32x4)
    )
    let matchingImage = host.createGpuTexture(
      namespace,
      textureDescriptor(format = gtfRgba32F, usage = {gtuStorage})
    )
    let wrongFormatImage = host.createGpuTexture(
      namespace,
      textureDescriptor(format = gtfRgba16F, usage = {gtuStorage})
    )

    proc command(
        buffer = matchingBuffer;
        image = matchingImage;
        bufferStage = 1'u8;
        imageStage = 3'u8;
        bufferAccess = gsaReadWrite;
        imageAccess = gsaWrite
    ): GpuComputeCommand =
      GpuComputeCommand(
        pipeline: pipeline,
        groupsX: 1,
        groupsY: 1,
        groupsZ: 1,
        bindings: GpuBindingSet(
          storageBuffers: @[
            GpuStorageBufferBinding(
              stage: bufferStage,
              buffer: buffer,
              access: bufferAccess
            )
          ],
          storageImages: @[
            GpuStorageImageBinding(
              stage: imageStage,
              texture: image,
              access: imageAccess
            )
          ]
        )
      )

    let token = host.beginGpuFrame()
    host.dispatchGpuCompute(namespace, command())
    check context.computeDispatches == 1

    var invalidCommands = @[
      command(buffer = wrongFormatBuffer),
      command(image = wrongFormatImage),
      command(bufferStage = 2),
      command(imageStage = 4),
      command(bufferAccess = gsaRead),
      command(imageAccess = gsaReadWrite)
    ]
    var missingBuffer = command()
    missingBuffer.bindings.storageBuffers.setLen(0)
    invalidCommands.add missingBuffer
    var missingImage = command()
    missingImage.bindings.storageImages.setLen(0)
    invalidCommands.add missingImage
    for invalid in invalidCommands:
      expect GpuHostError:
        host.dispatchGpuCompute(namespace, invalid)

    check context.computeDispatches == 1
    check host.gpuNamespaceUsage(namespace).workUnits == 1
    host.endGpuFrame(token)
    host.close()

  test "typed compute layouts validate uniform identity type and array length":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace(
      "typed-compute-uniforms",
      GpuResourceBudget(
        persistentBytes: 32768,
        workUnitsPerFrame: 32,
        maxResources: 16
      )
    )
    let shader = host.createGpuShader(
      namespace,
      shaderDescriptor(gssCompute, "typed-uniform-compute"),
      @[1'u8],
      GpuShaderBindingLayout(
        known: true,
        uniforms: @[
          GpuShaderUniformLayout(
            nameId: gpuBindingNameId("u_material"),
            uniformType: gutVec4,
            arrayLength: 1
          )
        ]
      )
    )
    let pipeline = host.createGpuComputePipeline(
      namespace,
      computePipelineDescriptor(shader)
    )
    let matching = host.createGpuUniform(
      namespace,
      uniformDescriptor(name = "u_material")
    )
    let wrongName = host.createGpuUniform(
      namespace,
      uniformDescriptor(name = "u_other")
    )
    let wrongType = host.createGpuUniform(
      namespace,
      uniformDescriptor(name = "u_material", uniformType = gutMat4)
    )
    let wrongLength = host.createGpuUniform(
      namespace,
      uniformDescriptor(name = "u_material", arrayLength = 2)
    )
    let duplicateName = host.createGpuUniform(
      namespace,
      uniformDescriptor(name = "u_material", label = "duplicate")
    )

    proc command(
        uniform = matching;
        values: seq[float32] = @[1'f32, 2'f32, 3'f32, 4'f32]
    ): GpuComputeCommand =
      GpuComputeCommand(
        pipeline: pipeline,
        groupsX: 1,
        groupsY: 1,
        groupsZ: 1,
        bindings: GpuBindingSet(
          uniforms: @[GpuUniformBinding(uniform: uniform, values: values)]
        )
      )

    let token = host.beginGpuFrame()
    host.dispatchGpuCompute(namespace, command())
    check context.computeDispatches == 1
    check context.lastBindings.uniforms[0].nameId ==
      gpuBindingNameId("u_material")

    var invalidCommands = @[
      command(uniform = wrongName),
      command(uniform = wrongType, values = newSeq[float32](16)),
      command(uniform = wrongLength, values = newSeq[float32](8))
    ]
    var missing = command()
    missing.bindings.uniforms.setLen(0)
    invalidCommands.add missing
    var extra = command()
    extra.bindings.uniforms.add GpuUniformBinding(
      uniform: wrongName,
      values: @[1'f32, 2'f32, 3'f32, 4'f32]
    )
    invalidCommands.add extra
    var duplicate = command()
    duplicate.bindings.uniforms.add GpuUniformBinding(
      uniform: duplicateName,
      values: @[4'f32, 3'f32, 2'f32, 1'f32]
    )
    invalidCommands.add duplicate

    for invalid in invalidCommands:
      expect GpuHostError:
        host.dispatchGpuCompute(namespace, invalid)
    check context.computeDispatches == 1
    check host.gpuNamespaceUsage(namespace).workUnits == 1
    host.endGpuFrame(token)
    host.close()

  test "typed empty layouts reject storage while raw shaders remain permissive":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace(
      "known-and-raw-layouts",
      GpuResourceBudget(
        persistentBytes: 4096,
        workUnitsPerFrame: 4,
        maxResources: 8
      )
    )
    let storage = host.createGpuBuffer(namespace, storageBufferDescriptor())
    let typedShader = host.createGpuShader(
      namespace,
      shaderDescriptor(gssCompute, "typed-empty"),
      @[1'u8],
      GpuShaderBindingLayout(known: true)
    )
    let rawShader = host.createGpuShader(
      namespace,
      shaderDescriptor(gssCompute, "raw"),
      @[2'u8]
    )
    let typedPipeline = host.createGpuComputePipeline(
      namespace,
      computePipelineDescriptor(typedShader)
    )
    let rawPipeline = host.createGpuComputePipeline(
      namespace,
      computePipelineDescriptor(rawShader)
    )
    let bindings = GpuBindingSet(
      storageBuffers: @[
        GpuStorageBufferBinding(
          stage: 0,
          buffer: storage,
          access: gsaReadWrite
        )
      ]
    )
    let token = host.beginGpuFrame()
    expect GpuHostError:
      host.dispatchGpuCompute(
        namespace,
        GpuComputeCommand(
          pipeline: typedPipeline,
          groupsX: 1,
          groupsY: 1,
          groupsZ: 1,
          bindings: bindings
        )
      )
    host.dispatchGpuCompute(
      namespace,
      GpuComputeCommand(
        pipeline: rawPipeline,
        groupsX: 1,
        groupsY: 1,
        groupsZ: 1,
        bindings: bindings
      )
    )
    check context.computeDispatches == 1
    host.endGpuFrame(token)
    host.close()

  test "compute batches validate complete ordered sequences before dispatch":
    let context = newContext()
    var config = presentationConfig()
    config.viewIdBase = 40
    config.viewIdCount = 3
    let host = openGpuHost(context.backend, ghoOwned, config)
    let namespace = host.createGpuNamespace(
      "compute-batch",
      GpuResourceBudget(
        persistentBytes: 4096,
        workUnitsPerFrame: 3,
        maxResources: 4
      )
    )
    let shader = host.createGpuShader(
      namespace,
      shaderDescriptor(gssCompute, "compute-batch"),
      @[1'u8]
    )
    let pipeline = host.createGpuComputePipeline(
      namespace,
      computePipelineDescriptor(shader)
    )

    proc command(groupsX: uint32): GpuComputeCommand =
      GpuComputeCommand(
        pipeline: pipeline,
        groupsX: groupsX,
        groupsY: 1,
        groupsZ: 1
      )

    let firstFrame = host.beginGpuFrame()
    host.dispatchGpuComputes(
      namespace,
      [command(1), command(2), command(3)]
    )
    check context.computeDispatches == 3
    check context.lastViewId == 42
    check context.lastComputeCommand.groupsX == 3
    check host.gpuNamespaceUsage(namespace).workUnits == 3
    host.endGpuFrame(firstFrame)

    let invalidFrame = host.beginGpuFrame()
    expect GpuHostError:
      host.dispatchGpuComputes(namespace, [command(1), command(0), command(3)])
    expect GpuHostError:
      host.dispatchGpuComputes(namespace, newSeq[GpuComputeCommand]())
    check context.computeDispatches == 3
    check host.gpuNamespaceUsage(namespace).workUnits == 0
    host.endGpuFrame(invalidFrame)

    let exhaustedViews = host.beginGpuFrame()
    host.dispatchGpuCompute(namespace, command(1))
    expect GpuHostError:
      host.dispatchGpuComputes(
        namespace,
        [command(1), command(2), command(3)]
      )
    check context.computeDispatches == 4
    check context.lastViewId == 40
    check host.gpuNamespaceUsage(namespace).workUnits == 1
    host.endGpuFrame(exhaustedViews)
    host.close()

  test "compute batch budgets reject the whole sequence atomically":
    let context = newContext()
    var config = presentationConfig()
    config.viewIdBase = 70
    config.viewIdCount = 8
    let host = openGpuHost(context.backend, ghoOwned, config)
    let namespace = host.createGpuNamespace(
      "compute-batch-budget",
      GpuResourceBudget(
        persistentBytes: 4096,
        workUnitsPerFrame: 2,
        maxResources: 4
      )
    )
    let shader = host.createGpuShader(
      namespace,
      shaderDescriptor(gssCompute, "compute-batch-budget"),
      @[1'u8]
    )
    let pipeline = host.createGpuComputePipeline(
      namespace,
      computePipelineDescriptor(shader)
    )
    let command = GpuComputeCommand(
      pipeline: pipeline,
      groupsX: 1,
      groupsY: 1,
      groupsZ: 1
    )

    let token = host.beginGpuFrame()
    expect GpuHostError:
      host.dispatchGpuComputes(namespace, [command, command, command])
    check context.computeDispatches == 0
    check host.gpuNamespaceUsage(namespace).workUnits == 0
    host.endGpuFrame(token)
    host.close()

gpuSuite "GPU bounded submission":
  test "clear-only pass touches one bounded view without drawing":
    let context = newContext()
    var config = presentationConfig()
    config.viewIdBase = 60
    config.viewIdCount = 1
    let host = openGpuHost(context.backend, ghoOwned, config)
    let namespace = host.createGpuNamespace("clear-only",
      GpuResourceBudget(persistentBytes: 1024, workUnitsPerFrame: 1,
        maxResources: 2))
    let foreign = host.createGpuNamespace("foreign-clear",
      GpuResourceBudget(persistentBytes: 1024, workUnitsPerFrame: 1,
        maxResources: 2))
    let target = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(width = 8, height = 8))
    let otherTarget = host.createGpuRenderTarget(foreign,
      renderTargetDescriptor(width = 8, height = 8))
    var pass = graphicsPass(8, 8, target)
    pass.clearColorEnabled = true
    pass.clearColor = GpuClearColor(red: 0.25, alpha: 1)
    let frame = host.beginGpuFrame()
    var invalid = pass
    invalid.clearColorEnabled = false
    expect GpuHostError:
      host.clearGpuGraphicsPass(namespace, invalid)
    invalid = pass
    invalid.renderTarget = otherTarget
    expect GpuHostError:
      host.clearGpuGraphicsPass(namespace, invalid)
    check context.graphicsPassBegins == 0
    check host.gpuNamespaceUsage(namespace).workUnits == 0

    context.beginGraphicsPassStatus = gbsFailed
    expect GpuHostError:
      host.clearGpuGraphicsPass(namespace, pass)
    check context.graphicsPassTouches == 0
    check host.gpuNamespaceUsage(namespace).workUnits == 0
    context.beginGraphicsPassStatus = gbsOk
    host.clearGpuGraphicsPass(namespace, pass)
    check context.graphicsPassTouches == 1
    check context.drawSubmits == 0
    check context.lastViewId == 60
    check context.lastGraphicsPass == pass
    check host.gpuNamespaceUsage(namespace).workUnits == 1
    expect GpuHostError:
      host.clearGpuGraphicsPass(namespace, pass)
    check context.graphicsPassBegins == 2
    host.endGpuFrame(frame)
    context.touchGraphicsPassStatus = gbsFailed
    let failedTouch = host.beginGpuFrame()
    expect GpuHostError:
      host.clearGpuGraphicsPass(namespace, pass)
    check context.graphicsPassTouches == 2
    check host.gpuNamespaceUsage(namespace).workUnits == 1
    expect GpuHostError:
      host.clearGpuGraphicsPass(namespace, pass)
    host.endGpuFrame(failedTouch)
    check host.releaseGpuResource(target)
    check host.releaseGpuResource(otherTarget)
    host.close()

  test "draw and compute commands map resources onto reserved view identifiers":
    let context = newContext()
    var config = presentationConfig()
    config.viewIdBase = 20
    config.viewIdCount = 3
    let host = openGpuHost(context.backend, ghoOwned, config)
    let namespace = host.createGpuNamespace(
      "submission",
      GpuResourceBudget(
        persistentBytes: 1024,
        workUnitsPerFrame: 4,
        maxResources: 8
      )
    )
    let drawing = host.createDrawingResources(namespace)
    let target = host.createGpuRenderTarget(
      namespace,
      renderTargetDescriptor(width = 8, height = 8)
    )
    let computeShader = host.createGpuShader(
      namespace,
      shaderDescriptor(gssCompute, "dispatch"),
      @[3'u8]
    )
    let computePipeline = host.createGpuComputePipeline(
      namespace,
      computePipelineDescriptor(computeShader)
    )
    var pass = graphicsPass(8, 8, target)
    pass.scissorEnabled = true
    pass.scissor = GpuViewport(x: 1, y: 1, width: 6, height: 6)
    pass.clearColorEnabled = true
    pass.clearColor = GpuClearColor(
      red: 0.1,
      green: 0.2,
      blue: 0.3,
      alpha: 1
    )
    let indexed = GpuDrawCommand(
      pipeline: drawing.pipeline,
      vertexBuffer: drawing.vertexBuffer,
      firstVertex: 0,
      vertexCount: 2,
      indexBuffer: drawing.indexBuffer,
      firstIndex: 1,
      indexCount: 5,
      depth: 7
    )
    let plain = GpuDrawCommand(
      pipeline: drawing.pipeline,
      vertexBuffer: drawing.vertexBuffer,
      vertexCount: 2
    )

    let token = host.beginGpuFrame()
    host.submitGpuDraws(namespace, pass, [indexed, plain])
    check context.graphicsPassBegins == 1
    check context.drawSubmits == 2
    check context.lastViewId == 20
    check context.lastGraphicsPass == pass
    check context.lastDrawCommand == plain
    check context.lastSubmissionResources == @[3'u64, 4'u64, 0'u64]
    check host.gpuNamespaceUsage(namespace).workUnits == 2

    let compute = GpuComputeCommand(
      pipeline: computePipeline,
      groupsX: 2,
      groupsY: 3,
      groupsZ: 4
    )
    host.dispatchGpuCompute(namespace, compute)
    check context.computeDispatches == 1
    check context.lastViewId == 21
    check context.lastComputeCommand == compute
    check context.lastSubmissionResources == @[8'u64]
    check host.gpuNamespaceUsage(namespace).workUnits == 3
    host.endGpuFrame(token)

    let next = host.beginGpuFrame()
    host.submitGpuDraw(namespace, graphicsPass(), plain)
    check context.graphicsPassBegins == 2
    check context.lastViewId == 20
    host.endGpuFrame(next)
    host.close()

  test "draw validation rejects unsafe passes buffers pipelines and ranges":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let budget = GpuResourceBudget(
      persistentBytes: 2048,
      workUnitsPerFrame: 20,
      maxResources: 12
    )
    let namespace = host.createGpuNamespace("draw-validation", budget)
    let foreign = host.createGpuNamespace("foreign-draw", budget)
    let drawing = host.createDrawingResources(namespace)
    let foreignDrawing = host.createDrawingResources(foreign)
    let target = host.createGpuRenderTarget(
      namespace,
      renderTargetDescriptor(width = 8, height = 8)
    )
    let wrongTarget = host.createGpuRenderTarget(
      namespace,
      renderTargetDescriptor(width = 8, height = 8, format = gtfBgra8)
    )
    let unmappedPipeline = host.reserveGpuResource(
      namespace,
      grkPipeline,
      0
    )
    let unmappedBuffer = host.reserveGpuResource(namespace, grkBuffer, 0)
    let command = GpuDrawCommand(
      pipeline: drawing.pipeline,
      vertexBuffer: drawing.vertexBuffer,
      vertexCount: 2
    )

    expect GpuHostError:
      host.submitGpuDraw(namespace, graphicsPass(), command)
    let token = host.beginGpuFrame()

    for pass in [
      graphicsPass(width = 0),
      graphicsPass(width = 1281),
      graphicsPass(8, 8, wrongTarget)
    ]:
      expect GpuHostError:
        host.submitGpuDraw(namespace, pass, command)

    var badScissor = graphicsPass()
    badScissor.scissorEnabled = true
    badScissor.scissor = GpuViewport(x: 1279, width: 2, height: 1)
    expect GpuHostError:
      host.submitGpuDraw(namespace, badScissor, command)

    var badClear = graphicsPass()
    badClear.clearColorEnabled = true
    badClear.clearColor = GpuClearColor(red: -0.1, alpha: 1)
    expect GpuHostError:
      host.submitGpuDraw(namespace, badClear, command)

    for badCommand in [
      GpuDrawCommand(
        pipeline: foreignDrawing.pipeline,
        vertexBuffer: drawing.vertexBuffer,
        vertexCount: 2
      ),
      GpuDrawCommand(
        pipeline: unmappedPipeline,
        vertexBuffer: drawing.vertexBuffer,
        vertexCount: 2
      ),
      GpuDrawCommand(
        pipeline: drawing.pipeline,
        vertexBuffer: unmappedBuffer,
        vertexCount: 1
      ),
      GpuDrawCommand(
        pipeline: drawing.pipeline,
        vertexBuffer: drawing.indexBuffer,
        vertexCount: 2
      ),
      GpuDrawCommand(
        pipeline: drawing.pipeline,
        vertexBuffer: drawing.vertexBuffer,
        firstVertex: 1,
        vertexCount: 2
      ),
      GpuDrawCommand(
        pipeline: drawing.pipeline,
        vertexBuffer: drawing.vertexBuffer,
        vertexCount: 2,
        firstIndex: 1,
        indexCount: 1
      ),
      GpuDrawCommand(
        pipeline: drawing.pipeline,
        vertexBuffer: drawing.vertexBuffer,
        vertexCount: 2,
        indexBuffer: drawing.indexBuffer,
        firstIndex: 5,
        indexCount: 2
      )
    ]:
      expect GpuHostError:
        host.submitGpuDraw(namespace, graphicsPass(), badCommand)

    expect GpuHostError:
      host.submitGpuDraws(namespace, graphicsPass(), newSeq[GpuDrawCommand]())
    check context.drawSubmits == 0
    check host.gpuNamespaceUsage(namespace).workUnits == 0
    host.endGpuFrame(token)
    discard target
    host.close()

  test "submission callbacks budgets view ranges and device loss fail closed":
    block missingCallback:
      let context = newContext()
      var backend = context.backend
      backend.beginGraphicsPass = nil
      let host = openGpuHost(backend, ghoOwned, presentationConfig())
      let namespace = host.createGpuNamespace(
        "missing-submit",
        GpuResourceBudget(
          persistentBytes: 128,
          workUnitsPerFrame: 2,
          maxResources: 5
        )
      )
      let drawing = host.createDrawingResources(namespace)
      let token = host.beginGpuFrame()
      expect GpuHostError:
        host.submitGpuDraw(
          namespace,
          graphicsPass(),
          GpuDrawCommand(
            pipeline: drawing.pipeline,
            vertexBuffer: drawing.vertexBuffer,
            vertexCount: 2
          )
        )
      host.endGpuFrame(token)
      host.close()

    block missingDrawCallback:
      let context = newContext()
      var backend = context.backend
      backend.submitDraw = nil
      let host = openGpuHost(backend, ghoOwned, presentationConfig())
      let namespace = host.createGpuNamespace(
        "missing-draw",
        GpuResourceBudget(
          persistentBytes: 128,
          workUnitsPerFrame: 1,
          maxResources: 5
        )
      )
      let drawing = host.createDrawingResources(namespace)
      let token = host.beginGpuFrame()
      expect GpuHostError:
        host.submitGpuDraw(
          namespace,
          graphicsPass(),
          GpuDrawCommand(
            pipeline: drawing.pipeline,
            vertexBuffer: drawing.vertexBuffer,
            vertexCount: 2
          )
        )
      check context.graphicsPassBegins == 0
      host.endGpuFrame(token)
      host.close()

    block failedPassDoesNotConsumeViewOrWork:
      let context = newContext()
      context.beginGraphicsPassStatus = gbsInvalidConfiguration
      var config = presentationConfig()
      config.viewIdBase = 42
      config.viewIdCount = 1
      let host = openGpuHost(context.backend, ghoOwned, config)
      let namespace = host.createGpuNamespace(
        "failed-pass",
        GpuResourceBudget(
          persistentBytes: 128,
          workUnitsPerFrame: 1,
          maxResources: 5
        )
      )
      let drawing = host.createDrawingResources(namespace)
      let command = GpuDrawCommand(
        pipeline: drawing.pipeline,
        vertexBuffer: drawing.vertexBuffer,
        vertexCount: 2
      )
      let token = host.beginGpuFrame()
      expect GpuHostError:
        host.submitGpuDraw(namespace, graphicsPass(), command)
      check context.graphicsPassBegins == 1
      check context.drawSubmits == 0
      check host.gpuNamespaceUsage(namespace).workUnits == 0

      context.beginGraphicsPassStatus = gbsOk
      host.submitGpuDraw(namespace, graphicsPass(), command)
      check context.graphicsPassBegins == 2
      check context.drawSubmits == 1
      check context.lastViewId == 42
      check host.gpuNamespaceUsage(namespace).workUnits == 1
      host.endGpuFrame(token)
      host.close()

    block boundedViewsAndWork:
      let context = newContext()
      var config = presentationConfig()
      config.viewIdBase = 255
      config.viewIdCount = 1
      let host = openGpuHost(context.backend, ghoOwned, config)
      let namespace = host.createGpuNamespace(
        "bounded-submit",
        GpuResourceBudget(
          persistentBytes: 128,
          workUnitsPerFrame: 2,
          maxResources: 5
        )
      )
      let drawing = host.createDrawingResources(namespace)
      let command = GpuDrawCommand(
        pipeline: drawing.pipeline,
        vertexBuffer: drawing.vertexBuffer,
        vertexCount: 2
      )
      let token = host.beginGpuFrame()
      host.submitGpuDraw(namespace, graphicsPass(), command)
      check context.lastViewId == 255
      expect GpuHostError:
        host.submitGpuDraw(namespace, graphicsPass(), command)
      check host.gpuNamespaceUsage(namespace).workUnits == 1
      host.endGpuFrame(token)
      host.close()

    block deviceLoss:
      let context = newContext()
      context.submitDrawStatus = gbsDeviceLost
      let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
      let namespace = host.createGpuNamespace(
        "lost-submit",
        GpuResourceBudget(
          persistentBytes: 128,
          workUnitsPerFrame: 1,
          maxResources: 5
        )
      )
      let drawing = host.createDrawingResources(namespace)
      discard host.beginGpuFrame()
      expect GpuHostError:
        host.submitGpuDraw(
          namespace,
          graphicsPass(),
          GpuDrawCommand(
            pipeline: drawing.pipeline,
            vertexBuffer: drawing.vertexBuffer,
            vertexCount: 2
          )
        )
      check host.state == ghsDeviceLost
      check not host.isGpuResourceLive(drawing.pipeline)
      host.close()

  test "compute dispatch validates pipeline groups capability and namespace":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let budget = GpuResourceBudget(
      persistentBytes: 128,
      workUnitsPerFrame: 4,
      maxResources: 5
    )
    let namespace = host.createGpuNamespace("compute-submit", budget)
    let foreign = host.createGpuNamespace("foreign-compute", budget)
    let shader = host.createGpuShader(
      namespace,
      shaderDescriptor(gssCompute),
      @[1'u8]
    )
    let pipeline = host.createGpuComputePipeline(
      namespace,
      computePipelineDescriptor(shader)
    )
    let foreignShader = host.createGpuShader(
      foreign,
      shaderDescriptor(gssCompute),
      @[2'u8]
    )
    let foreignPipeline = host.createGpuComputePipeline(
      foreign,
      computePipelineDescriptor(foreignShader)
    )
    let token = host.beginGpuFrame()
    for command in [
      GpuComputeCommand(pipeline: pipeline),
      GpuComputeCommand(pipeline: pipeline, groupsX: 65536, groupsY: 1, groupsZ: 1),
      GpuComputeCommand(
        pipeline: foreignPipeline,
        groupsX: 1,
        groupsY: 1,
        groupsZ: 1
      )
    ]:
      expect GpuHostError:
        host.dispatchGpuCompute(namespace, command)
    check context.computeDispatches == 0
    host.endGpuFrame(token)
    host.close()

  test "invalid view ranges are rejected and zero count normalizes to all views":
    let context = newContext()
    var config = presentationConfig()
    config.viewIdBase = 1
    config.viewIdCount = maxGpuViewCount
    expect GpuHostError:
      discard openGpuHost(context.backend, ghoOwned, config)

    config = presentationConfig()
    let host = openGpuHost(context.backend, ghoOwned, config)
    check host.config.viewIdCount == maxGpuViewCount
    host.close()

gpuSuite "GPU texture transfer and readback":

  test "readback byte accounting follows every texture format":
    for format in GpuTextureFormat:
      let bytesPerPixel =
        case format
        of gtfR8: 1'u64
        of gtfR16F: 2'u64
        of gtfRgba8, gtfBgra8, gtfR32F, gtfRg16F: 4'u64
        of gtfRg32F, gtfRgba16F: 8'u64
        of gtfRgba32F: 16'u64
      let expectedBytes = 4'u64 * bytesPerPixel
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "readback-format-" & $format,
        GpuResourceBudget(
          persistentBytes: expectedBytes,
          readbackBytesPerFrame: expectedBytes,
          workUnitsPerFrame: 1,
          maxResources: 1
        )
      )
      let texture = host.createGpuTexture(
        namespace,
        textureDescriptor(
          width = 2,
          height = 2,
          format = format,
          usage = {gtuBlitDestination, gtuReadback}
        )
      )
      let frame = host.beginGpuFrame()
      let readback = host.requestGpuReadback(namespace, texture)
      check context.lastReadbackBytes == expectedBytes
      check host.gpuNamespaceUsage(namespace).readbackBytes == expectedBytes
      host.endGpuFrame(frame)
      context.readbackReady = true
      var data: GpuReadbackData
      check host.tryTakeGpuReadback(readback, data)
      check data.format == format
      check data.rowStride == uint32(2'u64 * bytesPerPixel)
      check uint64(data.pixels.len) == expectedBytes
      host.close()

  test "render target copies complete into retained readback data":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "canvas-transfer",
      GpuResourceBudget(
        persistentBytes: 64,
        readbackBytesPerFrame: 32,
        workUnitsPerFrame: 2,
        maxResources: 2
      )
    )
    let target = host.createGpuRenderTarget(
      namespace,
      GpuRenderTargetDescriptor(
        width: 4,
        height: 2,
        format: gtfRgba8,
        usage: {gtuRenderTarget, gtuBlitSource}
      )
    )
    let readbackTexture = host.createGpuTexture(
      namespace,
      textureDescriptor(
        width = 4,
        height = 2,
        usage = {gtuBlitDestination, gtuReadback}
      )
    )

    let frame = host.beginGpuFrame()
    host.copyGpuTexture(namespace, target, readbackTexture)
    let readback = host.requestGpuReadback(namespace, readbackTexture)
    check context.textureCopies == 1
    check context.readbackRequests == 1
    check context.lastCopySourceKind == grkRenderTarget
    check context.lastCopyRegion == GpuTextureCopyRegion(width: 4, height: 2)
    check context.lastReadbackBytes == 32
    check host.gpuNamespaceUsage(namespace).readbackBytes == 32
    check host.gpuNamespaceUsage(namespace).workUnits == 2
    check host.pendingGpuReadbackCount(namespace) == 1
    check host.gpuReadbackState(readback) == grsPending
    expect GpuHostError:
      discard host.releaseGpuResource(readbackTexture)
    host.endGpuFrame(frame)

    context.readbackReady = true
    check host.gpuReadbackState(readback) == grsReady
    var data: GpuReadbackData
    check host.tryTakeGpuReadback(readback, data)
    check data.width == 4
    check data.height == 2
    check data.format == gtfRgba8
    check data.rowStride == 16
    check data.pixels.len == 32
    check data.pixels[0] == 0
    check data.pixels[31] == 31
    check host.gpuReadbackState(readback) == grsInvalid
    check host.pendingGpuReadbackCount(namespace) == 0
    check host.releaseGpuResource(readbackTexture)
    check host.releaseGpuResource(target)
    host.close()

  test "texture readback normalizes bottom-origin rows to top-origin data":
    let context = newContext()
    context.originBottomLeft = true
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "bottom-origin-readback",
      GpuResourceBudget(
        persistentBytes: 32,
        readbackBytesPerFrame: 16,
        workUnitsPerFrame: 2,
        maxResources: 2
      )
    )
    let target = host.createGpuRenderTarget(
      namespace,
      GpuRenderTargetDescriptor(
        width: 2,
        height: 2,
        format: gtfRgba8,
        usage: {gtuRenderTarget, gtuBlitSource}
      )
    )
    let texture = host.createGpuTexture(
      namespace,
      textureDescriptor(
        width = 2,
        height = 2,
        usage = {gtuBlitDestination, gtuReadback}
      )
    )

    let frame = host.beginGpuFrame()
    host.copyGpuTexture(namespace, target, texture)
    let readback = host.requestGpuReadback(namespace, texture)
    host.endGpuFrame(frame)
    context.readbackReady = true

    var data: GpuReadbackData
    check host.tryTakeGpuReadback(readback, data)
    check data.rowStride == 8
    check data.pixels == @[
      8'u8, 9, 10, 11, 12, 13, 14, 15,
      0, 1, 2, 3, 4, 5, 6, 7
    ]
    check host.releaseGpuResource(texture)
    check host.releaseGpuResource(target)
    host.close()

  test "bottom-origin normalization leaves a one-row texture unchanged":
    let context = newContext()
    context.originBottomLeft = true
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "one-row-readback",
      GpuResourceBudget(
        persistentBytes: 16,
        readbackBytesPerFrame: 8,
        workUnitsPerFrame: 2,
        maxResources: 2
      )
    )
    let target = host.createGpuRenderTarget(
      namespace,
      GpuRenderTargetDescriptor(
        width: 2,
        height: 1,
        format: gtfRgba8,
        usage: {gtuRenderTarget, gtuBlitSource}
      )
    )
    let texture = host.createGpuTexture(
      namespace,
      textureDescriptor(
        width = 2,
        height = 1,
        usage = {gtuBlitDestination, gtuReadback}
      )
    )

    let frame = host.beginGpuFrame()
    host.copyGpuTexture(namespace, target, texture)
    let readback = host.requestGpuReadback(namespace, texture)
    host.endGpuFrame(frame)
    context.readbackReady = true

    var data: GpuReadbackData
    check host.tryTakeGpuReadback(readback, data)
    check data.pixels == @[0'u8, 1, 2, 3, 4, 5, 6, 7]
    check host.releaseGpuResource(texture)
    check host.releaseGpuResource(target)
    host.close()

  test "top-origin texture copies are not flipped by a bottom-origin backend":
    let context = newContext()
    context.originBottomLeft = true
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "top-origin-readback",
      GpuResourceBudget(
        persistentBytes: 32,
        readbackBytesPerFrame: 16,
        workUnitsPerFrame: 2,
        maxResources: 2
      )
    )
    let source = host.createGpuTexture(
      namespace,
      textureDescriptor(
        width = 2,
        height = 2,
        usage = {gtuSampled, gtuBlitSource}
      )
    )
    let texture = host.createGpuTexture(
      namespace,
      textureDescriptor(
        width = 2,
        height = 2,
        usage = {gtuBlitDestination, gtuReadback}
      )
    )

    let frame = host.beginGpuFrame()
    host.copyGpuTexture(namespace, source, texture)
    let readback = host.requestGpuReadback(namespace, texture)
    host.endGpuFrame(frame)
    context.readbackReady = true

    var data: GpuReadbackData
    check host.tryTakeGpuReadback(readback, data)
    check data.pixels == @[
      0'u8, 1, 2, 3, 4, 5, 6, 7,
      8, 9, 10, 11, 12, 13, 14, 15
    ]
    check host.releaseGpuResource(texture)
    check host.releaseGpuResource(source)
    host.close()

  test "deferred texture destinations survive namespace copies and frames":
    let context = newContext()
    context.deferReadbackWrites = true
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "deferred-texture-readback",
      GpuResourceBudget(
        persistentBytes: 4,
        transientBytesPerFrame: 1,
        readbackBytesPerFrame: 8,
        workUnitsPerFrame: 3,
        maxResources: 1
      )
    )
    let texture = host.createGpuTexture(
      namespace,
      textureDescriptor(
        width = 1,
        height = 1,
        usage = {gtuBlitDestination, gtuReadback}
      )
    )

    let frame = host.beginGpuFrame()
    let first = host.requestGpuReadback(namespace, texture)
    let second = host.requestGpuReadback(namespace, texture)
    host.reserveGpuFrameWork(
      namespace,
      transientBytes = 1,
      workUnits = 1
    )
    host.endGpuFrame(frame)

    let nextFrame = host.beginGpuFrame()
    let obsolete = host.requestGpuReadback(namespace, texture)
    host.endGpuFrame(nextFrame)
    check not host.discardReadyGpuReadback(obsolete)
    check host.pendingGpuReadbackCount(namespace) == 3
    check context.pendingReadbackWrites.len == 3
    context.readbackReady = true
    check host.discardReadyGpuReadback(obsolete)
    check host.gpuReadbackState(obsolete) == grsInvalid
    check not host.discardReadyGpuReadback(obsolete)
    check context.pendingReadbackWrites.len == 2
    expect GpuHostError:
      discard host.releaseGpuResource(texture)
    var firstData, secondData: GpuReadbackData
    check host.tryTakeGpuReadback(first, firstData)
    check host.tryTakeGpuReadback(second, secondData)
    check firstData.pixels == @[0'u8, 1, 2, 3]
    check secondData.pixels == @[1'u8, 2, 3, 4]
    check context.pendingReadbackWrites.len == 0
    check host.releaseGpuResource(texture)
    host.close()

  test "partial texture copies preserve the typed region":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "partial-transfer",
      GpuResourceBudget(
        persistentBytes: 512,
        workUnitsPerFrame: 1,
        maxResources: 2
      )
    )
    let source = host.createGpuTexture(
      namespace,
      textureDescriptor(usage = {gtuBlitSource})
    )
    let destination = host.createGpuTexture(
      namespace,
      textureDescriptor(usage = {gtuBlitDestination})
    )
    let region = GpuTextureCopyRegion(
      sourceX: 1,
      sourceY: 2,
      destinationX: 3,
      destinationY: 4,
      width: 2,
      height: 3
    )
    let frame = host.beginGpuFrame()
    host.copyGpuTexture(namespace, source, destination, region)
    check context.lastCopySourceKind == grkTexture
    check context.lastCopyRegion == region
    host.endGpuFrame(frame)
    host.close()

  test "copy validation finishes before backend work or budget consumption":
    let context = newContext()
    context.originBottomLeft = true
    let host = openGpuHost(context.backend, ghoOwned)
    let budget = GpuResourceBudget(
      persistentBytes: 2048,
      workUnitsPerFrame: 4,
      maxResources: 8
    )
    let namespace = host.createGpuNamespace("invalid-transfer", budget)
    let foreign = host.createGpuNamespace("foreign-transfer", budget)
    let source = host.createGpuTexture(
      namespace, textureDescriptor(usage = {gtuBlitSource})
    )
    let destination = host.createGpuTexture(
      namespace, textureDescriptor(usage = {gtuBlitDestination})
    )
    let ordinary = host.createGpuTexture(namespace, textureDescriptor())
    let mismatched = host.createGpuTexture(
      namespace,
      textureDescriptor(format = gtfBgra8, usage = {gtuBlitDestination})
    )
    let foreignSource = host.createGpuTexture(
      foreign, textureDescriptor(usage = {gtuBlitSource})
    )
    let target = host.createGpuRenderTarget(
      namespace,
      GpuRenderTargetDescriptor(
        width: 8,
        height: 8,
        format: gtfRgba8,
        usage: {gtuRenderTarget, gtuBlitSource}
      )
    )
    let frame = host.beginGpuFrame()
    for invalid in [
      GpuTextureCopyRegion(),
      GpuTextureCopyRegion(sourceX: 8, width: 1, height: 1),
      GpuTextureCopyRegion(destinationY: 7, width: 2, height: 2)
    ]:
      expect GpuHostError:
        host.copyGpuTexture(namespace, source, destination, invalid)
    expect GpuHostError:
      host.copyGpuTexture(namespace, ordinary, destination)
    expect GpuHostError:
      host.copyGpuTexture(namespace, source, ordinary)
    expect GpuHostError:
      host.copyGpuTexture(namespace, source, mismatched)
    expect GpuHostError:
      host.copyGpuTexture(namespace, foreignSource, destination)
    expect GpuHostError:
      host.copyGpuTexture(namespace, source, target)
    expect GpuHostError:
      host.copyGpuTexture(
        namespace,
        target,
        destination,
        GpuTextureCopyRegion(width: 1, height: 1)
      )
    check context.textureCopies == 0
    check host.gpuNamespaceUsage(namespace).workUnits == 0
    host.endGpuFrame(frame)
    host.close()

  test "readback textures enforce CPU-only usage and frame budgets":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "readback-validation",
      GpuResourceBudget(
        persistentBytes: 512,
        readbackBytesPerFrame: 31,
        workUnitsPerFrame: 1,
        maxResources: 4
      )
    )
    expect GpuHostError:
      discard host.createGpuTexture(
        namespace,
        textureDescriptor(
          width = 4,
          height = 2,
          usage = {gtuSampled, gtuBlitDestination, gtuReadback}
        )
      )
    expect GpuHostError:
      discard host.createGpuTexture(
        namespace,
        textureDescriptor(
          width = 4,
          height = 2,
          usage = {gtuBlitDestination, gtuReadback}
        ),
        newSeq[byte](32)
      )
    let ordinary = host.createGpuTexture(namespace, textureDescriptor())
    let readbackTexture = host.createGpuTexture(
      namespace,
      textureDescriptor(
        width = 4,
        height = 2,
        usage = {gtuBlitDestination, gtuReadback}
      )
    )
    let frame = host.beginGpuFrame()
    expect GpuHostError:
      discard host.requestGpuReadback(namespace, ordinary)
    expect GpuHostError:
      discard host.requestGpuReadback(namespace, readbackTexture)
    check context.readbackRequests == 0
    check host.gpuNamespaceUsage(namespace).readbackBytes == 0
    check host.gpuNamespaceUsage(namespace).workUnits == 0
    host.endGpuFrame(frame)
    host.close()

  test "pending readbacks are bounded and retain namespace lifetime":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "bounded-readbacks",
      GpuResourceBudget(
        persistentBytes: 4,
        readbackBytesPerFrame: 4 * maxGpuPendingReadbacksPerNamespace,
        workUnitsPerFrame: maxGpuPendingReadbacksPerNamespace,
        maxResources: 1
      )
    )
    let texture = host.createGpuTexture(
      namespace,
      textureDescriptor(
        width = 1,
        height = 1,
        usage = {gtuBlitDestination, gtuReadback}
      )
    )
    let frame = host.beginGpuFrame()
    var readbacks: seq[GpuReadbackHandle]
    for index in 0 ..< maxGpuPendingReadbacksPerNamespace:
      discard index
      readbacks.add host.requestGpuReadback(namespace, texture)
    expect GpuHostError:
      discard host.requestGpuReadback(namespace, texture)
    check context.readbackRequests == maxGpuPendingReadbacksPerNamespace
    host.endGpuFrame(frame)
    expect GpuHostError:
      discard host.closeGpuNamespace(namespace)
    context.readbackReady = true
    for readback in readbacks:
      var data: GpuReadbackData
      check host.tryTakeGpuReadback(readback, data)
    check host.closeGpuNamespace(namespace)
    host.close()

  test "backend failures and capability gaps remain atomic":
    block missingCapability:
      let context = newContext()
      context.readbackSupported = false
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "unsupported-readback",
        GpuResourceBudget(persistentBytes: 4, maxResources: 1)
      )
      expect GpuHostError:
        discard host.createGpuTexture(
          namespace,
          textureDescriptor(
            width = 1,
            height = 1,
            usage = {gtuBlitDestination, gtuReadback}
          )
        )
      host.close()

    block backendFailure:
      let context = newContext()
      context.requestReadbackStatus = gbsFailed
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "failed-readback",
        GpuResourceBudget(
          persistentBytes: 4,
          readbackBytesPerFrame: 4,
          workUnitsPerFrame: 1,
          maxResources: 1
        )
      )
      let texture = host.createGpuTexture(
        namespace,
        textureDescriptor(
          width = 1,
          height = 1,
          usage = {gtuBlitDestination, gtuReadback}
        )
      )
      let frame = host.beginGpuFrame()
      expect GpuHostError:
        discard host.requestGpuReadback(namespace, texture)
      check host.pendingGpuReadbackCount(namespace) == 0
      check host.gpuNamespaceUsage(namespace).readbackBytes == 0
      host.endGpuFrame(frame)
      check host.releaseGpuResource(texture)
      host.close()

  test "device loss invalidates pending readback handles":
    let context = newContext()
    context.deferReadbackWrites = true
    context.pollReadbackStatus = gbsDeviceLost
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "lost-readback",
      GpuResourceBudget(
        persistentBytes: 4,
        readbackBytesPerFrame: 4,
        workUnitsPerFrame: 1,
        maxResources: 1
      )
    )
    let texture = host.createGpuTexture(
      namespace,
      textureDescriptor(
        width = 1,
        height = 1,
        usage = {gtuBlitDestination, gtuReadback}
      )
    )
    let frame = host.beginGpuFrame()
    let readback = host.requestGpuReadback(namespace, texture)
    host.endGpuFrame(frame)
    expect GpuHostError:
      discard host.gpuReadbackState(readback)
    check host.state == ghsDeviceLost
    check host.gpuReadbackState(readback) == grsInvalid
    check context.pendingReadbackWrites.len == 0
    host.close()

  test "manually marked loss retains readback destinations through owned teardown":
    for restore in [false, true]:
      let context = newContext()
      context.deferReadbackWrites = true
      context.flushDeferredReadbacksOnClose = true
      context.flushDeferredReadbacksOnRestore = true
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("lost-with-live-readbacks",
        standardBudget())
      let texture = host.createGpuTexture(namespace,
        textureDescriptor(1, 1, usage = {gtuBlitDestination, gtuReadback}))
      let buffer = host.createGpuBuffer(namespace,
        storageBufferDescriptor(storageFormat = gsbfFloat32))
      let frame = host.beginGpuFrame()
      let pixels = host.requestGpuReadback(namespace, texture)
      let bytes = host.requestGpuBufferReadback(namespace, buffer, 0, 4)
      host.endGpuFrame(frame)
      require context.pendingReadbackWrites.len == 2

      require host.markGpuDeviceLost()
      check host.gpuReadbackState(pixels) == grsInvalid
      check host.gpuReadbackState(bytes) == grsInvalid
      check host.pendingGpuReadbackCount(namespace) == 0
      check host.closeGpuNamespace(namespace)
      check context.pendingReadbackWrites.len == 2
      if restore:
        context.restoreStatus = gbsFailed
        expect GpuHostError:
          host.restoreGpuHost()
        check host.state == ghsDeviceLost
        check context.pendingReadbackWrites.len == 2
        context.restoreStatus = gbsOk
        host.restoreGpuHost()
        check host.state == ghsReady
        check context.pendingReadbackWrites.len == 0
      host.close()
      check context.pendingReadbackWrites.len == 0
      check context.ownedCloses == 1

  test "recovery drains old writes before retrying a capped host with valid capabilities":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 3)
    context.deferReadbackWrites = true
    context.flushDeferredReadbacksOnRestore = true
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig(),
      persistentByteLimit = 4)
    defer: host.close()
    let first = host.createGpuNamespace("first", standardBudget())
    let second = host.createGpuNamespace("second", standardBudget())
    let descriptor = textureDescriptor(1, 1, usage = {gtuBlitDestination, gtuReadback})
    let staging = host.createGpuTexture(first, descriptor)
    let frame = host.beginGpuFrame()
    let pending = host.requestGpuReadback(first, staging)
    host.endGpuFrame(frame)
    require host.markGpuDeviceLost()
    check context.pendingReadbackWrites.len == 1
    context.maxDirectBuffers = 1
    expect GpuHostError:
      host.restoreGpuHost()
    check context.pendingReadbackWrites.len == 0
    check host.state == ghsDeviceLost
    check not host.discardReadyGpuReadback(pending)
    expect GpuHostError:
      discard openGpuHost(context.backend, ghoBorrowed, presentationConfig())

    context.maxDirectBuffers = 2
    host.restoreGpuHost()
    let replacement = host.createGpuTexture(second, descriptor)
    expect GpuHostError:
      discard host.createGpuTexture(first, descriptor)
    check host.gpuNamespaceUsage(first).persistentBytes == 0
    check host.gpuNamespaceUsage(second).persistentBytes == 4
    check host.releaseGpuResource(replacement)

  test "borrowed hosts must drain readbacks before detaching":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoBorrowed)
    let namespace = host.createGpuNamespace(
      "borrowed-readback",
      GpuResourceBudget(
        persistentBytes: 4,
        readbackBytesPerFrame: 4,
        workUnitsPerFrame: 1,
        maxResources: 1
      )
    )
    let texture = host.createGpuTexture(
      namespace,
      textureDescriptor(
        width = 1,
        height = 1,
        usage = {gtuBlitDestination, gtuReadback}
      )
    )
    let frame = host.beginGpuFrame()
    let readback = host.requestGpuReadback(namespace, texture)
    host.endGpuFrame(frame)
    expect GpuHostError:
      host.close()
    check context.borrowedDetaches == 0
    expect GpuHostError:
      discard host.markGpuDeviceLost()
    check host.isReady()
    check host.pendingGpuReadbackCount(namespace) == 1
    context.readbackReady = true
    var data: GpuReadbackData
    check host.tryTakeGpuReadback(readback, data)
    host.close()
    check context.borrowedDetaches == 1

  test "borrowed device owner can confirm it stopped readback writes":
    let context = newContext()
    context.deferReadbackWrites = true
    let host = openGpuHost(context.backend, ghoBorrowed)
    let namespace = host.createGpuNamespace("borrowed-readback-loss",
      standardBudget())
    let texture = host.createGpuTexture(namespace,
      textureDescriptor(1, 1, usage = {gtuBlitDestination, gtuReadback}))
    let frame = host.beginGpuFrame()
    let readback = host.requestGpuReadback(namespace, texture)
    host.endGpuFrame(frame)
    require context.pendingReadbackWrites.len == 1
    context.discardPendingReadbacks(writeBeforeDiscard = false)
    check host.markGpuDeviceLost(readbackWritesStopped = true)
    check host.gpuReadbackState(readback) == grsInvalid
    host.close()
    check context.borrowedDetaches == 1

  test "owned shutdown retains deferred destinations until backend close":
    let context = newContext()
    context.deferReadbackWrites = true
    context.flushDeferredReadbacksOnClose = true
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "shutdown-readbacks",
      GpuResourceBudget(
        persistentBytes: 68,
        readbackBytesPerFrame: 8,
        workUnitsPerFrame: 2,
        maxResources: 2
      )
    )
    let texture = host.createGpuTexture(
      namespace,
      textureDescriptor(
        width = 1,
        height = 1,
        usage = {gtuBlitDestination, gtuReadback}
      )
    )
    let buffer = host.createGpuBuffer(
      namespace,
      storageBufferDescriptor(
        storageFormat = gsbfUint32,
        storageAccess = gsaReadWrite
      )
    )
    let frame = host.beginGpuFrame()
    discard host.requestGpuReadback(namespace, texture)
    discard host.requestGpuBufferReadback(namespace, buffer, 0, 4)
    host.endGpuFrame(frame)

    host.close()
    check context.ownedCloses == 1
    check context.pendingReadbackWrites.len == 0

gpuSuite "GPU storage buffer transfer and readback":

  test "partial copies and asynchronous readback preserve byte ranges":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "buffer-transfer",
      GpuResourceBudget(
        persistentBytes: 128,
        readbackBytesPerFrame: 32,
        workUnitsPerFrame: 2,
        maxResources: 2
      )
    )
    let source = host.createGpuBuffer(
      namespace,
      storageBufferDescriptor(access = gbaStatic, storageAccess = gsaRead),
      newSeq[byte](64)
    )
    let destination = host.createGpuBuffer(
      namespace,
      storageBufferDescriptor(storageAccess = gsaReadWrite)
    )
    let region = GpuBufferCopyRegion(
      sourceOffsetBytes: 16,
      destinationOffsetBytes: 32,
      byteCount: 16
    )

    let frame = host.beginGpuFrame()
    host.copyGpuBuffer(namespace, source, destination, region)
    let readback = host.requestGpuBufferReadback(
      namespace, destination, offsetBytes = 16, byteCount = 32
    )
    check context.bufferCopies == 1
    check context.lastBufferCopyRegion == region
    check context.bufferReadbackRequests == 1
    check context.lastReadbackBytes == 32
    check host.gpuNamespaceUsage(namespace).readbackBytes == 32
    check host.gpuNamespaceUsage(namespace).workUnits == 2
    check host.pendingGpuReadbackCount(namespace) == 1
    expect GpuHostError:
      discard host.releaseGpuResource(destination)
    host.endGpuFrame(frame)

    context.readbackReady = true
    var textureData: GpuReadbackData
    expect GpuHostError:
      discard host.tryTakeGpuReadback(readback, textureData)
    var data: GpuBufferReadbackData
    check host.tryTakeGpuBufferReadback(readback, data)
    check data.offsetBytes == 16
    check data.bytes.len == 32
    check data.bytes[0] == 16
    check data.bytes[31] == 47
    check host.gpuReadbackState(readback) == grsInvalid
    check host.releaseGpuResource(destination)
    check host.releaseGpuResource(source)
    host.close()

  test "deferred buffer destinations survive namespace copies and frames":
    let context = newContext()
    context.deferReadbackWrites = true
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "deferred-buffer-readback",
      GpuResourceBudget(
        persistentBytes: 64,
        transientBytesPerFrame: 1,
        readbackBytesPerFrame: 8,
        workUnitsPerFrame: 3,
        maxResources: 1
      )
    )
    let buffer = host.createGpuBuffer(
      namespace,
      storageBufferDescriptor(
        storageFormat = gsbfUint32,
        storageAccess = gsaReadWrite
      )
    )

    let frame = host.beginGpuFrame()
    let first = host.requestGpuBufferReadback(namespace, buffer, 0, 4)
    let second = host.requestGpuBufferReadback(namespace, buffer, 4, 4)
    host.reserveGpuFrameWork(
      namespace,
      transientBytes = 1,
      workUnits = 1
    )
    host.endGpuFrame(frame)

    let nextFrame = host.beginGpuFrame()
    host.endGpuFrame(nextFrame)
    context.readbackReady = true
    var firstData, secondData: GpuBufferReadbackData
    check host.tryTakeGpuBufferReadback(first, firstData)
    check host.tryTakeGpuBufferReadback(second, secondData)
    check firstData.bytes == @[0'u8, 1, 2, 3]
    check secondData.bytes == @[5'u8, 6, 7, 8]
    check context.pendingReadbackWrites.len == 0
    check host.releaseGpuResource(buffer)
    host.close()

  test "whole buffer copy uses the source capacity":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "whole-buffer-transfer",
      GpuResourceBudget(
        persistentBytes: 128,
        workUnitsPerFrame: 1,
        maxResources: 2
      )
    )
    let source = host.createGpuBuffer(
      namespace,
      storageBufferDescriptor(access = gbaStatic, storageAccess = gsaRead),
      newSeq[byte](64)
    )
    let destination = host.createGpuBuffer(namespace, storageBufferDescriptor())
    let frame = host.beginGpuFrame()
    host.copyGpuBuffer(namespace, source, destination)
    check context.lastBufferCopyRegion == GpuBufferCopyRegion(byteCount: 64)
    host.endGpuFrame(frame)
    host.close()

  test "whole buffer readback uses the retained buffer capacity":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "whole-buffer-readback",
      GpuResourceBudget(
        persistentBytes: 64,
        readbackBytesPerFrame: 64,
        workUnitsPerFrame: 1,
        maxResources: 1
      )
    )
    let buffer = host.createGpuBuffer(namespace, storageBufferDescriptor())
    let frame = host.beginGpuFrame()
    let readback = host.requestGpuBufferReadback(namespace, buffer)
    check context.lastBufferReadbackOffset == 0
    check context.lastReadbackBytes == 64
    host.endGpuFrame(frame)

    context.readbackReady = true
    var data: GpuBufferReadbackData
    check host.tryTakeGpuBufferReadback(readback, data)
    check data.offsetBytes == 0
    check data.bytes.len == 64
    let nextFrame = host.beginGpuFrame()
    let obsolete = host.requestGpuBufferReadback(namespace, buffer)
    host.endGpuFrame(nextFrame)
    check host.discardReadyGpuReadback(obsolete)
    check not host.tryTakeGpuBufferReadback(obsolete, data)
    check host.releaseGpuResource(buffer)
    host.close()

  test "buffer transfer rejects incompatible access format range and ownership":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let budget = GpuResourceBudget(
      persistentBytes: 1024,
      readbackBytesPerFrame: 128,
      workUnitsPerFrame: 8,
      maxResources: 12
    )
    let namespace = host.createGpuNamespace("invalid-buffer-transfer", budget)
    let foreign = host.createGpuNamespace("foreign-buffer-transfer", budget)
    let source = host.createGpuBuffer(
      namespace,
      storageBufferDescriptor(access = gbaStatic, storageAccess = gsaRead),
      newSeq[byte](64)
    )
    let destination = host.createGpuBuffer(namespace, storageBufferDescriptor())
    let writeOnly = host.createGpuBuffer(
      namespace, storageBufferDescriptor(storageAccess = gsaWrite)
    )
    let readOnly = host.createGpuBuffer(
      namespace, storageBufferDescriptor(storageAccess = gsaRead)
    )
    let mismatched = host.createGpuBuffer(
      namespace, storageBufferDescriptor(storageFormat = gsbfUint32x4)
    )
    let vertex = host.createGpuBuffer(
      namespace,
      vertexBufferDescriptor(access = gbaDynamic),
      newSeq[byte](24)
    )
    let foreignSource = host.createGpuBuffer(
      foreign,
      storageBufferDescriptor(access = gbaStatic, storageAccess = gsaRead),
      newSeq[byte](64)
    )

    let frame = host.beginGpuFrame()
    for invalid in [
      GpuBufferCopyRegion(),
      GpuBufferCopyRegion(sourceOffsetBytes: 1, byteCount: 16),
      GpuBufferCopyRegion(destinationOffsetBytes: 16, byteCount: 60),
      GpuBufferCopyRegion(sourceOffsetBytes: 64, byteCount: 16)
    ]:
      expect GpuHostError:
        host.copyGpuBuffer(namespace, source, destination, invalid)
    for pair in [
      (writeOnly, destination),
      (source, readOnly),
      (source, mismatched),
      (source, vertex),
      (foreignSource, destination),
      (source, source)
    ]:
      expect GpuHostError:
        host.copyGpuBuffer(
          namespace, pair[0], pair[1], GpuBufferCopyRegion(byteCount: 16)
        )
    for request in [
      (source, 0'u64, 16'u64),
      (destination, 1'u64, 16'u64),
      (destination, 0'u64, 0'u64),
      (destination, 48'u64, 32'u64),
      (foreignSource, 0'u64, 16'u64)
    ]:
      expect GpuHostError:
        discard host.requestGpuBufferReadback(
          namespace, request[0], request[1], request[2]
        )
    check context.bufferCopies == 0
    check context.bufferReadbackRequests == 0
    check host.gpuNamespaceUsage(namespace).readbackBytes == 0
    check host.gpuNamespaceUsage(namespace).workUnits == 0
    host.endGpuFrame(frame)
    host.close()

  test "buffer transfer capability and backend failures remain atomic":
    block missingCapabilities:
      let context = newContext()
      context.bufferCopySupported = false
      context.bufferReadbackSupported = false
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "unsupported-buffer-transfer",
        GpuResourceBudget(
          persistentBytes: 128,
          readbackBytesPerFrame: 16,
          workUnitsPerFrame: 2,
          maxResources: 2
        )
      )
      let source = host.createGpuBuffer(
        namespace,
        storageBufferDescriptor(access = gbaStatic, storageAccess = gsaRead),
        newSeq[byte](64)
      )
      let destination = host.createGpuBuffer(namespace, storageBufferDescriptor())
      let frame = host.beginGpuFrame()
      expect GpuHostError:
        host.copyGpuBuffer(namespace, source, destination)
      expect GpuHostError:
        discard host.requestGpuBufferReadback(namespace, destination, 0, 16)
      check context.bufferCopies == 0
      check context.bufferReadbackRequests == 0
      host.endGpuFrame(frame)
      host.close()

    block backendFailures:
      let context = newContext()
      context.copyBufferStatus = gbsFailed
      context.requestBufferReadbackStatus = gbsFailed
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "failed-buffer-transfer",
        GpuResourceBudget(
          persistentBytes: 128,
          readbackBytesPerFrame: 16,
          workUnitsPerFrame: 2,
          maxResources: 2
        )
      )
      let source = host.createGpuBuffer(
        namespace,
        storageBufferDescriptor(access = gbaStatic, storageAccess = gsaRead),
        newSeq[byte](64)
      )
      let destination = host.createGpuBuffer(namespace, storageBufferDescriptor())
      let frame = host.beginGpuFrame()
      expect GpuHostError:
        host.copyGpuBuffer(namespace, source, destination)
      expect GpuHostError:
        discard host.requestGpuBufferReadback(namespace, destination, 0, 16)
      check host.pendingGpuReadbackCount(namespace) == 0
      check host.gpuNamespaceUsage(namespace).readbackBytes == 0
      check host.gpuNamespaceUsage(namespace).workUnits == 0
      host.endGpuFrame(frame)
      host.close()

gpuSuite "GPU canvas composition bridge":

  test "canvas filters its sampled target before alpha-correct UI readback":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("gpu-canvas-filtered",
      GpuResourceBudget(persistentBytes: 65536,
        readbackBytesPerFrame: 4,
        workUnitsPerFrame: 3, maxResources: 20))
    var config = defaultGpuCanvasConfig(1, 1)
    config.readbackSlots = 1
    config.sampledTarget = true
    let canvas = host.newGpuCanvasSurface(namespace, config)
    let ui = initUiRoot()
    let handle = ui.gpuCanvas(canvas)
    discard ui.consumeInvalidation()
    check gtuSampled in host.gpuPresentableResourceInfo(
      canvas.renderTarget()).usage
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let material = host.newGpuChannelMatrixMaterial(namespace,
      artifact(gpuChannelMatrixVertexSource()),
      artifact(gpuChannelMatrixFragmentSource()))
    let chain = host.newGpuFilterChain(namespace,
      [channelMatrixStage(identityGpuChannelMatrix())],
      channelMatrix = material)
    let destination = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(1, 1,
        usage = {gtuRenderTarget, gtuSampled, gtuBlitSource}))
    let scratch = [host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(1, 1)), host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(1, 1)), host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(1, 1))]
    let blocked = host.beginGpuFrame()
    host.reserveGpuFrameWork(namespace, workUnits = 1)
    expect GpuHostError:
      discard handle.queueFilteredGpuFrame(chain, destination, scratch)
    check context.drawSubmits == 0
    check context.textureCopies == 0
    host.endGpuFrame(blocked)
    let frame = host.beginGpuFrame()
    check handle.queueFilteredGpuFrame(chain, destination, scratch)
    check context.drawSubmits == 1
    check context.textureCopies == 1
    check not handle.queueFilteredGpuFrame(chain, destination, scratch)
    check context.drawSubmits == 1
    host.endGpuFrame(frame)
    context.readbackReady = true
    check handle.collectGpuFrame()
    check ui.consumeInvalidation().domains == {ddPaint}
    check canvas.rasterSurface.pixels == @[0'u8, 85, 170, 3]
    check canvas.closeGpuCanvasSurface()
    material.release()
    for handle in [destination, scratch[0], scratch[1], scratch[2]]:
      doAssert host.releaseGpuResource(handle)
    doAssert host.closeGpuNamespace(namespace)
    host.close()

  test "UI attachment publishes only the completed GPU canvas surface":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "gpu-canvas-ui",
      GpuResourceBudget(
        persistentBytes: 8,
        readbackBytesPerFrame: 4,
        workUnitsPerFrame: 2,
        maxResources: 2
      )
    )
    var config = defaultGpuCanvasConfig(1, 1)
    config.readbackSlots = 1
    let canvas = host.newGpuCanvasSurface(namespace, config)
    let ui = initUiRoot()
    let handle = ui.gpuCanvas(
      canvas,
      uiStyle([
        decl("width", px(24)),
        decl("height", px(12)),
        decl("border-radius", px(6)),
        decl("overflow", keyword("hidden"))
      ]),
      code = "gpu-accent"
    )

    check handle.valid
    check handle.nodeHandle.valid
    check ui.tree.nodes[handle.nodeHandle.id.nodeIndex].kind == nkBox
    check ui.tree.nodes[handle.nodeHandle.id.nodeIndex].code == "gpu-accent"
    var diagnostics: Diagnostics
    let styles = resolveTreeStyles(
      ui.tree, ui.styleSheets(), defaultProperties(), diagnostics
    )
    let layout = computeLayout(ui.tree, styles, size(80, 60))
    check not diagnostics.hasErrors
    check layout.boxes[handle.nodeHandle.id.nodeIndex].rect.w == 24
    check layout.boxes[handle.nodeHandle.id.nodeIndex].rect.h == 12
    discard ui.consumeInvalidation()

    let frame = host.beginGpuFrame()
    check handle.queueGpuFrame()
    check not handle.queueGpuFrame()
    host.endGpuFrame(frame)
    check not handle.collectGpuFrame()
    check not ui.hasPendingInvalidation

    context.readbackReady = true
    check handle.collectGpuFrame()
    check canvas.rasterSurface.revision == 2
    let invalidation = ui.consumeInvalidation()
    check invalidation.domains == {ddPaint}
    check invalidation.roots == @[handle.nodeHandle.id]
    check not handle.collectGpuFrame()
    check not ui.hasPendingInvalidation

    check canvas.closeGpuCanvasSurface()
    check not handle.valid
    check not handle.queueGpuFrame()
    check not handle.collectGpuFrame()
    host.close()

  test "GPU paint material composes through Style without an attachment node":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "gpu-style-material",
      GpuResourceBudget(
        persistentBytes: 8,
        readbackBytesPerFrame: 4,
        workUnitsPerFrame: 2,
        maxResources: 2
      )
    )
    var config = defaultGpuCanvasConfig(1, 1)
    config.readbackSlots = 1
    let canvas = host.newGpuCanvasSurface(namespace, config)
    let ui = initUiRoot()
    let button = ui.button(
      "Render",
      style = uiStyle([
        decl("width", px(96)),
        decl("height", px(36)),
        decl("overflow", keyword("hidden")),
        customPaint("gpu-accent", cpsUnderlay)
      ])
    )
    let nodeCount = ui.tree.nodes.len
    var material = ui.registerGpuPaintMaterial("gpu-accent", canvas)

    check material.valid
    check material.material == "gpu-accent"
    check ui.tree.nodes.len == nodeCount

    var diagnostics: Diagnostics
    let styles = resolveTreeStyles(
      ui.tree, ui.styleSheets(), defaultProperties(), diagnostics
    )
    let layout = computeLayout(ui.tree, styles, size(160, 80))
    let commands = ui.buildPaintCommands(styles, layout)
    var rasterIndex = -1
    var textIndex = -1
    for index, command in commands:
      if command.kind == pcDrawRasterSurface:
        rasterIndex = index
        check command.owner == some(button.container.id)
      elif command.kind == pcDrawText and command.node == button.labelNode.id:
        textIndex = index

    check not diagnostics.hasErrors
    check rasterIndex >= 0
    check textIndex >= 0
    check rasterIndex < textIndex
    check ui.takeCustomPaintDiagnostics().len == 0

    discard ui.consumeInvalidation()
    let frame = host.beginGpuFrame()
    check material.queueGpuFrame()
    check not material.queueGpuFrame()
    host.endGpuFrame(frame)
    check not material.collectGpuFrame()
    check not ui.hasPendingInvalidation

    context.readbackReady = true
    check material.collectGpuFrame()
    let invalidation = ui.consumeInvalidation()
    check invalidation.domains == {ddPaint}
    check invalidation.roots == @[button.container.id]

    check material.unregister()
    check not material.valid
    check not material.unregister()
    check canvas.closeGpuCanvasSurface()
    host.close()

  test "GPU paint material supports masks and rejects filters":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "gpu-style-material-invalid",
      GpuResourceBudget(persistentBytes: 8, maxResources: 2)
    )
    var config = defaultGpuCanvasConfig(1, 1)
    config.readbackSlots = 1
    let canvas = host.newGpuCanvasSurface(namespace, config)
    let ui = initUiRoot()
    var material = ui.registerGpuPaintMaterial("gpu-accent", canvas)

    expect ValueError:
      discard ui.registerGpuPaintMaterial("gpu-accent", canvas)
    var maskMaterial = ui.registerGpuPaintMaterial(
      "gpu-mask", canvas, {cpsMask}
    )
    expect ValueError:
      discard ui.registerGpuPaintMaterial(
        "gpu-filter", canvas, {cpsFilter}
      )

    check maskMaterial.unregister()
    check material.unregister()
    check canvas.closeGpuCanvasSurface()
    host.close()

  test "UI attachment rejects nil and closed GPU canvases":
    let ui = initUiRoot()
    expect ValueError:
      discard ui.gpuCanvas(nil)

    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "gpu-canvas-ui-closed",
      GpuResourceBudget(persistentBytes: 8, maxResources: 2)
    )
    var config = defaultGpuCanvasConfig(1, 1)
    config.readbackSlots = 1
    let canvas = host.newGpuCanvasSurface(namespace, config)
    check canvas.closeGpuCanvasSurface()
    expect ValueError:
      discard ui.gpuCanvas(canvas)
    host.close()

  test "GPU visual underlay fills a button without owning pointer semantics":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "gpu-button-underlay",
      GpuResourceBudget(
        persistentBytes: 8,
        readbackBytesPerFrame: 4,
        workUnitsPerFrame: 2,
        maxResources: 2
      )
    )
    var config = defaultGpuCanvasConfig(1, 1)
    config.readbackSlots = 1
    let canvas = host.newGpuCanvasSurface(namespace, config)
    let ui = initUiRoot()
    let button = ui.button(
      "Render",
      style = uiStyle([
        decl("width", px(96)),
        decl("height", px(36)),
        decl("overflow", keyword("hidden"))
      ])
    )
    let layer = ui.gpuVisualLayer(
      button.container,
      canvas,
      code = "render-button-gpu"
    )

    var diagnostics: Diagnostics
    let styles = resolveTreeStyles(
      ui.tree, ui.styleSheets(), defaultProperties(), diagnostics
    )
    let layout = computeLayout(ui.tree, styles, size(160, 80))
    let layerStyle = styles.styles[layer.nodeHandle.id.nodeIndex]
    let ownerBox = layout.boxFor(button.container.id).rect
    let layerBox = layout.boxFor(layer.nodeHandle.id).rect
    let hit = hitTest(
      buildHitRegions(ui.tree, layout, styles),
      vec2(ownerBox.x + ownerBox.w * 0.5, ownerBox.y + ownerBox.h * 0.5)
    )

    check not diagnostics.hasErrors
    check layer.valid
    check layer.placement == gvlUnderlay
    check ui.tree.nodes[layer.nodeHandle.id.nodeIndex].parent == some(button.container.id)
    check layerStyle.layout.position == pkAbsolute
    check layerStyle.layout.zIndex == -1
    check layerStyle.visual.pointerEvents == peNone
    check ui.tree.semanticInfo(layer.nodeHandle.id).hidden
    check layerBox == ownerBox
    check hit.isSome
    check hit.get.node == button.container.id

    ui.syncRenderSurfaces(styles, layout)
    let commands = buildPaintCommands(
      ui.tree, styles, layout, ui.scroll, ui.canvasPaintProvider()
    )
    var rasterIndex = -1
    var textIndex = -1
    for index, command in commands:
      if command.kind == pcDrawRasterSurface:
        rasterIndex = index
      elif command.kind == pcDrawText and command.node == button.labelNode.id:
        textIndex = index
    check rasterIndex >= 0
    check textIndex >= 0
    check rasterIndex < textIndex

    discard ui.consumeInvalidation()
    let frame = host.beginGpuFrame()
    check layer.queueGpuFrame()
    host.endGpuFrame(frame)
    context.readbackReady = true
    check layer.collectGpuFrame()
    let invalidation = ui.consumeInvalidation()
    check invalidation.domains == {ddPaint}
    check invalidation.roots == @[layer.nodeHandle.id]

    check canvas.closeGpuCanvasSurface()
    host.close()

  test "GPU visual layer invariants override conflicting caller geometry and input":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "gpu-button-overlay",
      GpuResourceBudget(
        persistentBytes: 8,
        readbackBytesPerFrame: 4,
        workUnitsPerFrame: 2,
        maxResources: 2
      )
    )
    var config = defaultGpuCanvasConfig(1, 1)
    config.readbackSlots = 1
    let canvas = host.newGpuCanvasSurface(namespace, config)
    let ui = initUiRoot()
    let owner = ui.box(uiStyle([
      decl("width", px(72)),
      decl("height", px(28))
    ]))
    let label = ui.text(owner, "Status")
    let layer = ui.gpuVisualLayer(
      owner,
      canvas,
      placement = gvlOverlay,
      style = uiStyle([
        decl("position", keyword("relative")),
        decl("width", px(5)),
        decl("height", px(6)),
        decl("z-index", number(99)),
        decl("pointer-events", keyword("auto")),
        decl("opacity", number(0.6))
      ])
    )

    var diagnostics: Diagnostics
    let styles = resolveTreeStyles(
      ui.tree, ui.styleSheets(), defaultProperties(), diagnostics
    )
    let layout = computeLayout(ui.tree, styles, size(120, 60))
    let layerStyle = styles.styles[layer.nodeHandle.id.nodeIndex]

    check not diagnostics.hasErrors
    check layer.placement == gvlOverlay
    check layerStyle.layout.position == pkAbsolute
    check layerStyle.layout.zIndex == 1
    check layerStyle.visual.pointerEvents == peNone
    check abs(layerStyle.visual.opacity - 0.6) < 0.001
    check layout.boxFor(layer.nodeHandle.id).rect == layout.boxFor(owner.id).rect

    ui.syncRenderSurfaces(styles, layout)
    let commands = buildPaintCommands(
      ui.tree, styles, layout, ui.scroll, ui.canvasPaintProvider()
    )
    var rasterIndex = -1
    var textIndex = -1
    for index, command in commands:
      if command.kind == pcDrawRasterSurface:
        rasterIndex = index
      elif command.kind == pcDrawText and command.node == label.id:
        textIndex = index
    check rasterIndex >= 0
    check textIndex >= 0
    check rasterIndex > textIndex

    check canvas.closeGpuCanvasSurface()
    host.close()

  test "GPU visual layer rejects invalid and foreign owners":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "gpu-layer-owner-validation",
      GpuResourceBudget(persistentBytes: 8, maxResources: 2)
    )
    var config = defaultGpuCanvasConfig(1, 1)
    config.readbackSlots = 1
    let canvas = host.newGpuCanvasSurface(namespace, config)
    let ui = initUiRoot()
    let other = initUiRoot()
    let foreignOwner = other.box()

    expect ValueError:
      discard ui.gpuVisualLayer(foreignOwner, canvas)
    expect ValueError:
      discard ui.gpuVisualLayer(NodeHandle(), canvas)

    check canvas.closeGpuCanvasSurface()
    host.close()

  test "canvas owns a render target and bounded readback ring":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "gpu-canvas-lifecycle",
      GpuResourceBudget(
        persistentBytes: 32,
        readbackBytesPerFrame: 24,
        workUnitsPerFrame: 6,
        maxResources: 4
      )
    )
    let canvas = host.newGpuCanvasSurface(namespace, 2, 1)
    check canvas.width == 2
    check canvas.height == 1
    check canvas.pendingFrameCount == 0
    check canvas.queuedFrameNumber == 0
    check canvas.completedFrameNumber == 0
    check canvas.renderTarget.kind == grkRenderTarget
    check gtuSampled notin host.gpuPresentableResourceInfo(
      canvas.renderTarget()).usage
    check canvas.rasterSurface.width == 2
    check canvas.rasterSurface.height == 1
    check context.renderTargetCreates == 1
    check context.textureCreates == DefaultGpuCanvasReadbackSlots
    check host.gpuNamespaceUsage(namespace).resourceCount == 4
    check canvas.closeGpuCanvasSurface()
    check canvas.isClosed
    check context.resourceDestroys == 4
    check host.gpuNamespaceUsage(namespace).resourceCount == 0
    check not canvas.closeGpuCanvasSurface()
    host.close()

  test "queued frames use backpressure and publish only the latest ready frame":
    let context = newContext()
    context.deferReadbackWrites = true
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "gpu-canvas-frames",
      GpuResourceBudget(
        persistentBytes: 24,
        readbackBytesPerFrame: 16,
        workUnitsPerFrame: 4,
        maxResources: 3
      )
    )
    var config = defaultGpuCanvasConfig(2, 1)
    config.readbackSlots = 2
    let canvas = host.newGpuCanvasSurface(namespace, config)
    let frame = host.beginGpuFrame()
    check canvas.queueGpuCanvasFrame()
    check canvas.queueGpuCanvasFrame()
    check not canvas.queueGpuCanvasFrame()
    check canvas.pendingFrameCount == 2
    check canvas.queuedFrameNumber == 2
    check context.textureCopies == 2
    check context.readbackRequests == 2
    require context.pendingReadbackWrites.len == 2
    let latestStorage = context.pendingReadbackWrites[^1].destination
    host.endGpuFrame(frame)

    check not canvas.collectGpuCanvasFrame()
    check canvas.rasterSurface.pendingUpdateCount == 0
    context.readbackReady = true
    check canvas.collectGpuCanvasFrame()
    check canvas.pendingFrameCount == 0
    check canvas.completedFrameNumber == 2
    check canvas.rasterSurface.pendingUpdateCount == 1
    check canvas.rasterSurface.revision == 1
    check canvas.rasterSurface.publish()
    check canvas.rasterSurface.revision == 2
    check canvas.rasterSurface.pixels == @[1'u8, 2, 3, 4, 5, 6, 7, 8]
    check cast[pointer](unsafeAddr canvas.rasterSurface.pixels[0]) == latestStorage
    check canvas.closeGpuCanvasSurface()
    host.close()

  test "canvas preflights copy and readback before using a GPU view":
    for useReadbackBytes in [false, true]:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "gpu-canvas-preflight-" & $useReadbackBytes,
        GpuResourceBudget(persistentBytes: 8,
          readbackBytesPerFrame: 4,
          workUnitsPerFrame: 2, maxResources: 2))
      var config = defaultGpuCanvasConfig(1, 1)
      config.readbackSlots = 1
      let canvas = host.newGpuCanvasSurface(namespace, config)
      let blocked = host.beginGpuFrame()
      if useReadbackBytes:
        host.reserveGpuFrameWork(namespace, readbackBytes = 1)
      else:
        host.reserveGpuFrameWork(namespace, workUnits = 1)
      expect GpuHostError:
        discard canvas.queueGpuCanvasFrame()
      check context.textureCopies == 0
      check context.readbackRequests == 0
      check canvas.pendingFrameCount == 0
      check canvas.queuedFrameNumber == 0
      host.endGpuFrame(blocked)

      let retry = host.beginGpuFrame()
      check canvas.queueGpuCanvasFrame()
      host.endGpuFrame(retry)
      check context.textureCopies == 1
      check context.readbackRequests == 1
      context.readbackReady = true
      check canvas.collectGpuCanvasFrame()
      check canvas.closeGpuCanvasSurface()
      host.close()

    let context = newContext()
    var hostConfig = presentationConfig()
    hostConfig.viewIdCount = 1
    let host = openGpuHost(context.backend, ghoOwned, hostConfig)
    let namespace = host.createGpuNamespace("gpu-canvas-view-preflight",
      GpuResourceBudget(persistentBytes: 12,
        readbackBytesPerFrame: 4,
        workUnitsPerFrame: 3, maxResources: 3))
    var config = defaultGpuCanvasConfig(1, 1)
    config.readbackSlots = 1
    let canvas = host.newGpuCanvasSurface(namespace, config)
    let extra = host.createGpuTexture(namespace,
      textureDescriptor(width = 1, height = 1,
        usage = {gtuBlitDestination, gtuReadback}))
    let blocked = host.beginGpuFrame()
    host.copyGpuTexture(namespace, canvas.renderTarget(), extra)
    expect GpuHostError:
      discard canvas.queueGpuCanvasFrame()
    check context.textureCopies == 1
    check context.readbackRequests == 0
    check canvas.pendingFrameCount == 0
    host.endGpuFrame(blocked)

    let retry = host.beginGpuFrame()
    check canvas.queueGpuCanvasFrame()
    host.endGpuFrame(retry)
    check context.textureCopies == 2
    check context.readbackRequests == 1
    context.readbackReady = true
    check canvas.collectGpuCanvasFrame()
    check canvas.closeGpuCanvasSurface()
    doAssert host.releaseGpuResource(extra)
    doAssert host.closeGpuNamespace(namespace)
    host.close()

  test "cancelled readbacks drain safely without replacing visible pixels":
    let context = newContext()
    context.originBottomLeft = true
    context.deferReadbackWrites = true
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "gpu-canvas-cancel",
      GpuResourceBudget(
        persistentBytes: 24,
        readbackBytesPerFrame: 16,
        workUnitsPerFrame: 4,
        maxResources: 3
      )
    )
    var config = defaultGpuCanvasConfig(1, 2)
    config.readbackSlots = 2
    let canvas = host.newGpuCanvasSurface(namespace, config)

    let firstToken = host.beginGpuFrame()
    check canvas.queueGpuCanvasFrame()
    check canvas.queueGpuCanvasFrame()
    check canvas.cancelGpuCanvasFrame(2)
    check not canvas.cancelGpuCanvasFrame(2)
    check not canvas.cancelGpuCanvasFrame(0)
    host.endGpuFrame(firstToken)
    check not canvas.collectGpuCanvasFrame()
    check canvas.pendingFrameCount == 2
    check not canvas.closeGpuCanvasSurface()
    context.readbackReady = true
    check canvas.collectGpuCanvasFrame()
    check canvas.pendingFrameCount == 0
    check canvas.completedFrameNumber == 2
    check canvas.rasterSurface.publish()
    check canvas.rasterSurface.pixels == @[4'u8, 5, 6, 7, 0, 1, 2, 3]

    let secondToken = host.beginGpuFrame()
    check canvas.queueGpuCanvasFrame()
    check canvas.queueGpuCanvasFrame()
    check canvas.cancelGpuCanvasFrame(3)
    host.endGpuFrame(secondToken)
    check canvas.collectGpuCanvasFrame()
    check canvas.completedFrameNumber == 4
    check canvas.rasterSurface.publish()
    check canvas.rasterSurface.pixels == @[7'u8, 8, 9, 10, 3, 4, 5, 6]

    let thirdToken = host.beginGpuFrame()
    check canvas.queueGpuCanvasFrame()
    check canvas.cancelGpuCanvasFrame(5)
    host.endGpuFrame(thirdToken)
    check not canvas.collectGpuCanvasFrame()
    check canvas.completedFrameNumber == 5
    check canvas.pendingFrameCount == 0
    check canvas.rasterSurface.pendingUpdateCount == 0
    check canvas.rasterSurface.pixels == @[7'u8, 8, 9, 10, 3, 4, 5, 6]
    check context.pendingReadbackWrites.len == 0
    check not canvas.cancelGpuCanvasFrame(5)
    check canvas.closeGpuCanvasSurface()
    host.close()

  test "readback formats and alpha modes normalize to straight RGBA":
    for format in [gtfRgba8, gtfBgra8, gtfR8]:
      for alphaMode in [gcamStraight, gcamPremultiplied, gcamOpaque]:
        let context = newContext()
        let host = openGpuHost(context.backend, ghoOwned)
        let bytesPerTexture = if format == gtfR8: 1'u64 else: 4'u64
        let namespace = host.createGpuNamespace(
          "gpu-canvas-conversion-" & $format & "-" & $alphaMode,
          GpuResourceBudget(
            persistentBytes: bytesPerTexture * 2,
            readbackBytesPerFrame: bytesPerTexture,
            workUnitsPerFrame: 2,
            maxResources: 2
          )
        )
        var config = defaultGpuCanvasConfig(1, 1)
        config.format = format
        config.alphaMode = alphaMode
        config.readbackSlots = 1
        let canvas = host.newGpuCanvasSurface(namespace, config)
        let frame = host.beginGpuFrame()
        check canvas.queueGpuCanvasFrame()
        host.endGpuFrame(frame)
        context.readbackReady = true
        check canvas.collectGpuCanvasFrame()
        check canvas.rasterSurface.publish()
        case format
        of gtfR8:
          check canvas.rasterSurface.pixels == @[0'u8, 0, 0, 255]
        of gtfBgra8:
          case alphaMode
          of gcamStraight:
            check canvas.rasterSurface.pixels == @[2'u8, 1, 0, 3]
          of gcamPremultiplied:
            check canvas.rasterSurface.pixels == @[170'u8, 85, 0, 3]
          of gcamOpaque:
            check canvas.rasterSurface.pixels == @[2'u8, 1, 0, 255]
        of gtfRgba8:
          case alphaMode
          of gcamStraight:
            check canvas.rasterSurface.pixels == @[0'u8, 1, 2, 3]
          of gcamPremultiplied:
            check canvas.rasterSurface.pixels == @[0'u8, 85, 170, 3]
          of gcamOpaque:
            check canvas.rasterSurface.pixels == @[0'u8, 1, 2, 255]
        else:
          check false
        check canvas.closeGpuCanvasSurface()
        host.close()

  test "construction validates capabilities configuration and resource budgets":
    block invalidConfiguration:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "gpu-canvas-invalid-config",
        GpuResourceBudget(persistentBytes: 64, maxResources: 4)
      )
      var config = defaultGpuCanvasConfig(1, 1)
      config.readbackSlots = maxGpuPendingReadbacksPerNamespace + 1
      expect ValueError:
        discard host.newGpuCanvasSurface(namespace, config)
      config = defaultGpuCanvasConfig(1, 1)
      config.label = repeat('x', maxGpuResourceLabelBytes)
      expect ValueError:
        discard host.newGpuCanvasSurface(namespace, config)
      config = defaultGpuCanvasConfig(1, 1)
      config.format = gtfR8
      config.sampledTarget = true
      expect ValueError:
        discard host.newGpuCanvasSurface(namespace, config)
      for format in [
          gtfR16F, gtfR32F, gtfRg16F, gtfRg32F, gtfRgba16F, gtfRgba32F
      ]:
        config = defaultGpuCanvasConfig(1, 1)
        config.format = format
        expect ValueError:
          discard host.newGpuCanvasSurface(namespace, config)
      check context.renderTargetCreates == 0
      host.close()

    block missingCapability:
      let context = newContext()
      context.copySupported = false
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "gpu-canvas-no-copy",
        GpuResourceBudget(persistentBytes: 8, maxResources: 2)
      )
      expect GpuHostError:
        discard host.newGpuCanvasSurface(namespace, 1, 1)
      check context.renderTargetCreates == 0
      host.close()

    for hostLimit in [0'u64, 32'u64]:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned,
        persistentByteLimit = hostLimit)
      var producer: GpuNamespaceId
      if hostLimit != 0:
        producer = host.createGpuNamespace("gpu-canvas-competing-producer", standardBudget())
        discard host.reserveGpuResource(producer, grkTexture, 16)
      let canvasBudget = if hostLimit == 0: 16'u64 else: 32'u64
      let namespace = host.createGpuNamespace(
        "gpu-canvas-rollback",
        GpuResourceBudget(persistentBytes: canvasBudget, maxResources: 4)
      )
      var config = defaultGpuCanvasConfig(2, 1)
      config.readbackSlots = 3
      expect GpuHostError:
        discard host.newGpuCanvasSurface(namespace, config)
      check context.renderTargetCreates == 1
      check context.textureCreates == 1
      check context.resourceDestroys == 2
      check host.gpuNamespaceUsage(namespace).persistentBytes == 0
      check host.gpuNamespaceUsage(namespace).resourceCount == 0
      if hostLimit != 0:
        check host.gpuNamespaceUsage(producer).persistentBytes == 16
        check host.closeGpuNamespace(producer)
        let canvas = host.newGpuCanvasSurface(namespace, config)
        check canvas.closeGpuCanvasSurface()
      host.close()

  test "canvas close preserves the ring while its target is retained":
    let context = newContext()
    context.enableDirectPresentation()
    let host = openGpuHost(context.backend, ghoOwned)
    defer: host.close()
    let namespace = host.createGpuNamespace("gpu-canvas-retained-target",
      GpuResourceBudget(persistentBytes: 12, readbackBytesPerFrame: 4,
        workUnitsPerFrame: 2, maxResources: 3))
    var config = defaultGpuCanvasConfig(1, 1)
    config.sampledTarget = true
    config.readbackSlots = 2
    let canvas = host.newGpuCanvasSurface(namespace, config)
    let target = canvas.renderTarget()
    let direct = host.newGpuDirectSurface(namespace,
      defaultGpuDirectSurfaceConfig(1, 1))
    let frame = host.beginGpuFrame()
    require direct.queueGpuDirectSurfaceFrame(target, frame)
    host.endGpuFrame(frame)
    require direct.collectGpuDirectSurfaceFrame()
    var lease = direct.acquireGpuDirectSurfaceFrame().get
    defer:
      discard lease.release()
      discard direct.closeGpuDirectSurface()
    require not canvas.closeGpuCanvasSurface()
    check host.gpuNamespaceUsage(namespace).resourceCount == 3
    check host.gpuNamespaceUsage(namespace).persistentBytes == 12
    check context.resourceDestroys == 0

    require lease.release()
    require direct.closeGpuDirectSurface()
    let readback = host.beginGpuFrame()
    check not canvas.closeGpuCanvasSurface()
    require canvas.queueGpuCanvasFrame()
    host.endGpuFrame(readback)
    context.readbackReady = true
    check canvas.collectGpuCanvasFrame()
    require canvas.closeGpuCanvasSurface()
    check host.gpuNamespaceUsage(namespace).resourceCount == 0
    check host.gpuNamespaceUsage(namespace).persistentBytes == 0
    check context.resourceDestroys == 3
    check host.closeGpuNamespace(namespace)

  test "pending frames retain resources and device loss makes the canvas stale":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "gpu-canvas-stale",
      GpuResourceBudget(
        persistentBytes: 8,
        readbackBytesPerFrame: 4,
        workUnitsPerFrame: 2,
        maxResources: 2
      )
    )
    var config = defaultGpuCanvasConfig(1, 1)
    config.readbackSlots = 1
    let canvas = host.newGpuCanvasSurface(namespace, config)
    let frame = host.beginGpuFrame()
    check canvas.queueGpuCanvasFrame()
    host.endGpuFrame(frame)
    check not canvas.closeGpuCanvasSurface()
    check host.markGpuDeviceLost()
    expect GpuHostError:
      discard canvas.collectGpuCanvasFrame()
    expect GpuHostError:
      discard canvas.renderTarget
    check canvas.closeGpuCanvasSurface()
    check canvas.isClosed
    host.close()

gpuSuite "GPU resource namespace budgets":

  test "host persistent budget is shared by mapped resources across namespaces":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, persistentByteLimit = 128)
    let first = host.createGpuNamespace("budget-textures", standardBudget())
    let second = host.createGpuNamespace("budget-targets", standardBudget())
    let texture = textureDescriptor(width = 4, height = 4)
    let target = renderTargetDescriptor(width = 4, height = 4)
    let firstTexture = host.createGpuTexture(first, texture)
    discard host.createGpuRenderTarget(second, target)

    expect GpuHostError:
      discard host.createGpuTexture(first, texture)
    expect GpuHostError:
      discard host.createGpuRenderTarget(second, target)
    check context.textureCreates == 1
    check context.renderTargetCreates == 1
    check host.gpuNamespaceUsage(first).persistentBytes == 64
    check host.gpuNamespaceUsage(second).persistentBytes == 64
    discard host.reserveGpuResource(second, grkSampler, 0)

    check host.releaseGpuResource(firstTexture)
    context.createTextureStatus = gbsFailed
    expect GpuHostError:
      discard host.createGpuTexture(first, texture)
    check context.textureCreates == 2
    check host.gpuNamespaceUsage(first).persistentBytes == 0
    context.createTextureStatus = gbsOk
    discard host.createGpuTexture(first, texture)
    check host.closeGpuNamespace(second)
    discard host.createGpuRenderTarget(first, target)
    check host.gpuNamespaceUsage(first).persistentBytes == 128
    host.close()

  test "host persistent budget does not wrap and is reclaimed after device loss":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned,
      persistentByteLimit = high(uint64))
    let budget = GpuResourceBudget(persistentBytes: high(uint64), maxResources: 2)
    let first = host.createGpuNamespace("budget-full", budget)
    let second = host.createGpuNamespace("budget-replacement", budget)
    let old = host.reserveGpuResource(first, grkBuffer, high(uint64))
    expect GpuHostError:
      discard host.reserveGpuResource(second, grkTexture, 1)
    check host.gpuNamespaceUsage(second).resourceCount == 0

    check host.markGpuDeviceLost()
    host.restoreGpuHost()
    check not host.isGpuResourceLive(old)
    discard host.reserveGpuResource(second, grkBuffer, high(uint64))
    expect GpuHostError:
      discard host.reserveGpuResource(first, grkTexture, 1)
    host.close()

  test "persistent byte and resource count budgets reject overflow":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("bounded", standardBudget())
    discard host.reserveGpuResource(namespace, grkBuffer, 1024)
    expect GpuHostError:
      discard host.reserveGpuResource(namespace, grkTexture, 1)
    discard host.reserveGpuResource(namespace, grkSampler, 0)
    expect GpuHostError:
      discard host.reserveGpuResource(namespace, grkPipeline, 0)
    host.close()

  test "frame budgets reset at the next frame and preserve persistent usage":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("motion", standardBudget())
    discard host.reserveGpuResource(namespace, grkBuffer, 100)

    let first = host.beginGpuFrame()
    host.reserveGpuFrameWork(namespace, 200, 100, 8)
    expect GpuHostError:
      host.reserveGpuFrameWork(namespace, 57, 0, 0)
    expect GpuHostError:
      host.reserveGpuFrameWork(namespace, 0, 29, 0)
    expect GpuHostError:
      host.reserveGpuFrameWork(namespace, 0, 0, 3)
    host.endGpuFrame(first)

    let second = host.beginGpuFrame()
    check host.gpuNamespaceUsage(namespace).persistentBytes == 100
    check host.gpuNamespaceUsage(namespace).transientBytes == 0
    check host.gpuNamespaceUsage(namespace).readbackBytes == 0
    check host.gpuNamespaceUsage(namespace).workUnits == 0
    host.reserveGpuFrameWork(namespace, 256, 128, 10)
    host.endGpuFrame(second)
    host.close()

  test "device loss invalidates handles while preserving namespaces":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("recoverable", standardBudget())
    let oldTexture = host.reserveGpuResource(namespace, grkTexture, 512)
    check host.markGpuDeviceLost()
    check not host.markGpuDeviceLost()
    check host.state == ghsDeviceLost
    check not host.isGpuResourceLive(oldTexture)
    check host.hasGpuNamespace(namespace)
    check host.gpuNamespaceUsage(namespace).persistentBytes == 0

    host.restoreGpuHost()
    check host.state == ghsReady
    check context.restores == 1
    check host.backendInfo.rendererName == "mock-restored"
    check not host.backendInfo.computeSupported
    let replacement = host.reserveGpuResource(namespace, grkTexture, 512)
    check replacement.generation != oldTexture.generation
    check host.isGpuResourceLive(replacement)
    host.close()

  test "namespace close releases accounting and rejects future use":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("temporary", standardBudget())
    let resource = host.reserveGpuResource(namespace, grkTexture, 100)
    check host.closeGpuNamespace(namespace)
    check not host.closeGpuNamespace(namespace)
    check not host.isGpuResourceLive(resource)
    expect GpuHostError:
      discard host.reserveGpuResource(namespace, grkTexture, 1)
    host.close()

  test "invalid namespace definitions are rejected":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    expect GpuHostError:
      discard host.createGpuNamespace("", standardBudget())
    expect GpuHostError:
      discard host.createGpuNamespace(
        "empty",
        GpuResourceBudget(persistentBytes: 10)
      )
    discard host.createGpuNamespace("duplicate", standardBudget())
    expect GpuHostError:
      discard host.createGpuNamespace("duplicate", standardBudget())
    expect GpuHostError:
      discard host.createGpuNamespace(
        repeat('x', maxGpuNamespaceNameBytes + 1),
        standardBudget()
      )
    host.close()

gpuSuite "GPU direct surface lifecycle":

  test "capability negotiation rejects unsupported formats and buffer counts":
    let context = newContext()
    context.enableDirectPresentation(
      formats = {gtfRgba8, gtfRgba16F},
      maxBuffers = 3
    )
    let host = openGpuHost(context.backend, ghoOwned)
    var config = defaultGpuDirectSurfaceConfig(64, 32)
    check host.supportsGpuDirectSurface(config)
    config.format = gtfRgba16F
    check host.supportsGpuDirectSurface(config)
    config.format = gtfBgra8
    check not host.supportsGpuDirectSurface(config)
    check host.gpuDirectSurfaceLimitations(config) == {gdslFormatUnsupported}
    config = defaultGpuDirectSurfaceConfig(64, 32)
    config.bufferCount = 4
    check not host.supportsGpuDirectSurface(config)
    check host.gpuDirectSurfaceLimitations(config) == {
      gdslBufferCountUnsupported
    }
    config.bufferCount = 1
    expect ValueError:
      discard host.supportsGpuDirectSurface(config)
    config = defaultGpuDirectSurfaceConfig(8193, 32)
    check not host.supportsGpuDirectSurface(config)
    check host.gpuDirectSurfaceLimitations(config) == {
      gdslTextureSizeLimitExceeded
    }
    host.close()

  test "capability negotiation enforces alpha modes and direct dimensions":
    let context = newContext()
    context.enableDirectPresentation(
      maxBuffers = 2,
      alphaModes = {gcamPremultiplied, gcamOpaque},
      maxWidth = 640,
      maxHeight = 360
    )
    let host = openGpuHost(context.backend, ghoOwned)
    var config = defaultGpuDirectSurfaceConfig(640, 360)
    config.bufferCount = 2

    for alphaMode in GpuAlphaMode:
      config.alphaMode = alphaMode
      check host.supportsGpuDirectSurface(config) ==
        (alphaMode in {gcamPremultiplied, gcamOpaque})

    config.alphaMode = gcamPremultiplied
    config.width = 641
    check not host.supportsGpuDirectSurface(config)
    config.width = 640
    config.height = 361
    check not host.supportsGpuDirectSurface(config)
    config.width = 1
    config.height = 1
    check host.supportsGpuDirectSurface(config)

    var displayConfig = defaultGpuDisplaySurfaceConfig(641, 360)
    displayConfig.bufferCount = 2
    displayConfig.alphaMode = gcamPremultiplied
    let capabilities = host.gpuDisplaySurfaceCapabilities(displayConfig)
    check not capabilities.direct
    check capabilities.directLimitations == {gdslWidthLimitExceeded}
    check capabilities.readbackFallback
    check capabilities.directAlphaModes == {gcamPremultiplied, gcamOpaque}
    check capabilities.maxDirectBuffers == 2
    check capabilities.maxDirectWidth == 640
    check capabilities.maxDirectHeight == 360
    host.close()

  test "capability diagnostics report every independent incompatibility":
    let context = newContext()
    context.enableDirectPresentation(
      formats = {gtfRgba8},
      maxBuffers = 2,
      computeOutput = false,
      alphaModes = {gcamStraight},
      maxWidth = 640,
      maxHeight = 360
    )
    let host = openGpuHost(context.backend, ghoOwned)
    var config = defaultGpuDirectSurfaceConfig(641, 361, gtfBgra8)
    config.bufferCount = 3
    config.alphaMode = gcamPremultiplied
    config.acceptComputeOutput = true
    check host.gpuDirectSurfaceLimitations(config) == {
      gdslFormatUnsupported,
      gdslAlphaModeUnsupported,
      gdslBufferCountUnsupported,
      gdslWidthLimitExceeded,
      gdslHeightLimitExceeded,
      gdslComputeOutputUnsupported
    }

    config = defaultGpuDirectSurfaceConfig(8193, 8193)
    config.bufferCount = 2
    check host.gpuDirectSurfaceLimitations(config) == {
      gdslWidthLimitExceeded,
      gdslHeightLimitExceeded,
      gdslTextureSizeLimitExceeded
    }
    host.close()
    check host.gpuDirectSurfaceLimitations(
      defaultGpuDirectSurfaceConfig(1, 1)
    ) == {gdslHostUnavailable}
    check GpuHost(nil).gpuDirectSurfaceLimitations(
      defaultGpuDirectSurfaceConfig(1, 1)
    ) == {gdslHostUnavailable}

    let unsupportedContext = newContext()
    let unsupportedHost = openGpuHost(unsupportedContext.backend, ghoOwned)
    check unsupportedHost.gpuDirectSurfaceLimitations(
      defaultGpuDirectSurfaceConfig(1, 1)
    ) == {gdslPresentationPathUnsupported}
    unsupportedHost.close()

  test "unsupported hosts fail before retaining resources":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "direct-unsupported",
      GpuResourceBudget(persistentBytes: 64, maxResources: 2)
    )
    let config = defaultGpuDirectSurfaceConfig(2, 2)
    check not host.supportsGpuDirectSurface(config)
    expect GpuHostError:
      discard host.newGpuDirectSurface(namespace, config)
    check host.gpuNamespaceUsage(namespace).resourceCount == 0
    host.close()

  test "a completed frame is published and protected until retired":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "direct-double-buffer",
      GpuResourceBudget(persistentBytes: 32, workUnitsPerFrame: 4, maxResources: 2)
    )
    var config = defaultGpuDirectSurfaceConfig(2, 2)
    config.bufferCount = 2
    let surface = host.newGpuDirectSurface(namespace, config)
    let first = host.createGpuRenderTarget(
      namespace, renderTargetDescriptor(2, 2, label = "direct-first")
    )
    let second = host.createGpuRenderTarget(
      namespace, renderTargetDescriptor(2, 2, label = "direct-second")
    )

    let firstToken = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(first, firstToken)
    check not surface.collectGpuDirectSurfaceFrame()
    check surface.presentedRevision == 0
    host.endGpuFrame(firstToken)
    check host.isGpuFrameComplete(firstToken)
    let nextToken = host.beginGpuFrame()
    check host.isGpuFrameComplete(firstToken)
    host.endGpuFrame(nextToken)
    check surface.collectGpuDirectSurfaceFrame()
    check surface.presentedRevision == 1
    var firstLease = surface.acquireGpuDirectSurfaceFrame().get
    check firstLease.resource == first
    check firstLease.provider == gpkCustom
    check firstLease.backendResource.backendResourceIdValue() != 0
    expect GpuHostError:
      discard host.releaseGpuResource(first)
    expect GpuHostError:
      discard host.closeGpuNamespace(namespace)

    let secondToken = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(second, secondToken)
    host.endGpuFrame(secondToken)
    check surface.collectGpuDirectSurfaceFrame()
    check surface.presentedRevision == 2
    check host.isGpuResourcePresentationRetained(first)
    check firstLease.release()
    check not host.isGpuResourcePresentationRetained(first)
    check host.releaseGpuResource(first)

    var secondLease = surface.acquireGpuDirectSurfaceFrame().get
    check secondLease.resource == second
    check not surface.closeGpuDirectSurface()
    check secondLease.release()
    check surface.closeGpuDirectSurface()
    check not host.isGpuResourcePresentationRetained(second)
    check host.releaseGpuResource(second)
    host.close()

  test "triple buffering applies backpressure and coalesces completed frames":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 3)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "direct-triple-buffer",
      GpuResourceBudget(persistentBytes: 64, maxResources: 4)
    )
    let surface = host.newGpuDirectSurface(
      namespace, defaultGpuDirectSurfaceConfig(1, 1)
    )
    var resources: seq[GpuResourceHandle]
    for index in 0 .. 3:
      resources.add host.createGpuRenderTarget(
        namespace,
        renderTargetDescriptor(1, 1, label = "direct-" & $index)
      )
    let token = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(resources[0], token)
    check surface.queueGpuDirectSurfaceFrame(resources[1], token)
    check surface.queueGpuDirectSurfaceFrame(resources[2], token)
    check not surface.queueGpuDirectSurfaceFrame(resources[3], token)
    check surface.pendingFrameCount == 3
    host.endGpuFrame(token)
    check surface.collectGpuDirectSurfaceFrame()
    check surface.pendingFrameCount == 0
    check surface.retainedFrameCount == 1
    let current = surface.acquireGpuDirectSurfaceFrame().get
    check current.resource == resources[2]
    var mutableCurrent = current
    check mutableCurrent.release()
    for index in 0 .. 1:
      check not host.isGpuResourcePresentationRetained(resources[index])
      check host.releaseGpuResource(resources[index])
    check surface.closeGpuDirectSurface()
    for index in 2 .. 3:
      check host.releaseGpuResource(resources[index])
    host.close()

  test "cancelled presentation waits for its frame boundary and never publishes":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "direct-cancel",
      GpuResourceBudget(persistentBytes: 32, maxResources: 2)
    )
    var config = defaultGpuDirectSurfaceConfig(2, 2)
    config.bufferCount = 2
    let surface = host.newGpuDirectSurface(namespace, config)
    let cancelled = host.createGpuRenderTarget(
      namespace, renderTargetDescriptor(2, 2, label = "cancelled")
    )
    let visible = host.createGpuRenderTarget(
      namespace, renderTargetDescriptor(2, 2, label = "visible")
    )

    let firstToken = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(cancelled, firstToken)
    check surface.cancelGpuDirectSurfaceFrame(cancelled)
    check not surface.cancelGpuDirectSurfaceFrame(cancelled)
    check surface.pendingFrameCount == 1
    check host.isGpuResourcePresentationRetained(cancelled)
    check not surface.closeGpuDirectSurface()
    expect GpuHostError:
      discard host.releaseGpuResource(cancelled)
    host.endGpuFrame(firstToken)
    check not surface.collectGpuDirectSurfaceFrame()
    check surface.presentedRevision == 0
    check surface.pendingFrameCount == 0
    check not host.isGpuResourcePresentationRetained(cancelled)

    let secondToken = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(cancelled, secondToken)
    check surface.queueGpuDirectSurfaceFrame(visible, secondToken)
    check surface.cancelGpuDirectSurfaceFrame(cancelled)
    host.endGpuFrame(secondToken)
    check surface.collectGpuDirectSurfaceFrame()
    check surface.presentedRevision == 3
    var lease = surface.acquireGpuDirectSurfaceFrame().get
    check lease.resource == visible
    check not host.isGpuResourcePresentationRetained(cancelled)
    check not surface.cancelGpuDirectSurfaceFrame(visible)
    check lease.release()
    let thirdToken = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(cancelled, thirdToken)
    host.endGpuFrame(thirdToken)
    check surface.cancelGpuDirectSurfaceFrame(cancelled)
    check surface.pendingFrameCount == 0
    check surface.presentedRevision == 3
    check not host.isGpuResourcePresentationRetained(cancelled)
    check host.releaseGpuResource(cancelled)
    check surface.closeGpuDirectSurface()
    check host.releaseGpuResource(visible)
    host.close()

  test "late direct queueing rejects a failed frame after later accepted frames":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("direct-late-queue",
      GpuResourceBudget(persistentBytes: 32, maxResources: 2))
    var config = defaultGpuDisplaySurfaceConfig(2, 2)
    config.bufferCount = 2
    config.fallback = gdsfRequireDirect
    let display = host.newGpuDisplaySurface(namespace, config)
    let surface = display.directSurface()
    let first = host.createGpuRenderTarget(namespace, renderTargetDescriptor(2, 2))
    let next = host.createGpuRenderTarget(namespace, renderTargetDescriptor(2, 2))
    let ui = initUiRoot()
    let view = ui.gpuDisplaySurface(display)
    discard ui.consumeInvalidation()

    let initial = host.beginGpuFrame()
    host.endGpuFrame(initial)
    require view.queueGpuFrame(first, initial)
    require view.collectGpuFrame()
    discard ui.consumeInvalidation()

    let rejected = host.beginGpuFrame()
    context.endStatus = gbsFailed
    expect GpuHostError:
      host.endGpuFrame(rejected)
    check not host.isGpuFrameComplete(rejected)
    context.endStatus = gbsOk
    let retry = host.beginGpuFrame()
    host.endGpuFrame(retry)
    for index in 0 ..< 8:
      discard index
      let later = host.beginGpuFrame()
      host.endGpuFrame(later)
    check host.isGpuFrameKnown(rejected)
    check not host.isGpuFrameComplete(rejected)
    expect GpuHostError:
      discard view.queueGpuFrame(next, rejected)
    check not host.isGpuResourcePresentationRetained(next)
    check not view.collectGpuFrame()
    check surface.presentedRevision == 1
    check not ui.hasPendingInvalidation

    check host.isGpuFrameComplete(retry)
    check view.queueGpuFrame(next, retry)
    check view.collectGpuFrame()
    check surface.presentedRevision == 2
    check ui.consumeInvalidation().domains == {ddPaint}
    check display.closeGpuDisplaySurface()
    check host.releaseGpuResource(first)
    check host.releaseGpuResource(next)
    check host.closeGpuNamespace(namespace)
    host.close()

  test "invalid resources and completion tokens fail atomically":
    let context = newContext()
    context.enableDirectPresentation(formats = {gtfRgba8}, maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let firstNamespace = host.createGpuNamespace(
      "direct-validation",
      GpuResourceBudget(persistentBytes: 128, maxResources: 4)
    )
    let secondNamespace = host.createGpuNamespace(
      "direct-foreign",
      GpuResourceBudget(persistentBytes: 64, maxResources: 2)
    )
    var config = defaultGpuDirectSurfaceConfig(2, 2)
    config.bufferCount = 2
    let surface = host.newGpuDirectSurface(firstNamespace, config)
    let wrongSize = host.createGpuRenderTarget(
      firstNamespace, renderTargetDescriptor(1, 2, label = "wrong-size")
    )
    let wrongFormat = host.createGpuRenderTarget(
      firstNamespace,
      renderTargetDescriptor(2, 2, gtfBgra8, label = "wrong-format")
    )
    let foreign = host.createGpuRenderTarget(
      secondNamespace, renderTargetDescriptor(2, 2, label = "foreign")
    )
    let valid = host.createGpuRenderTarget(
      firstNamespace, renderTargetDescriptor(2, 2, label = "valid")
    )
    let unsampled = host.createGpuRenderTarget(
      firstNamespace,
      renderTargetDescriptor(
        2, 2, usage = {gtuRenderTarget}, label = "unsampled"
      )
    )
    let token = host.beginGpuFrame()
    expect GpuHostError:
      discard surface.queueGpuDirectSurfaceFrame(wrongSize, token)
    expect GpuHostError:
      discard surface.queueGpuDirectSurfaceFrame(wrongFormat, token)
    expect GpuHostError:
      discard surface.queueGpuDirectSurfaceFrame(foreign, token)
    expect GpuHostError:
      discard surface.queueGpuDirectSurfaceFrame(unsampled, token)
    expect GpuHostError:
      discard surface.queueGpuDirectSurfaceFrame(
        valid,
        GpuFrameToken(number: token.number + 1, generation: token.generation)
      )
    check surface.retainedFrameCount == 0
    host.endGpuFrame(token)
    check surface.closeGpuDirectSurface()
    for resource in [wrongSize, wrongFormat, valid, unsampled]:
      check host.releaseGpuResource(resource)
    check host.releaseGpuResource(foreign)
    host.close()

  test "compute output requires an explicit direct capability":
    let context = newContext()
    context.enableDirectPresentation(
      maxBuffers = 2,
      computeOutput = false
    )
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "direct-compute",
      GpuResourceBudget(persistentBytes: 32, maxResources: 2)
    )
    var config = defaultGpuDirectSurfaceConfig(2, 2)
    config.bufferCount = 2
    config.acceptComputeOutput = false
    let surface = host.newGpuDirectSurface(namespace, config)
    let texture = host.createGpuTexture(
      namespace,
      textureDescriptor(
        2, 2, usage = {gtuSampled, gtuStorage}, label = "compute-output"
      )
    )
    let token = host.beginGpuFrame()
    expect GpuHostError:
      discard surface.queueGpuDirectSurfaceFrame(texture, token)
    host.endGpuFrame(token)
    check surface.closeGpuDirectSurface()
    check host.releaseGpuResource(texture)
    host.close()

  test "presentation retention rejects writes and device loss clears stale frames":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "direct-write-protection",
      GpuResourceBudget(
        persistentBytes: 64,
        workUnitsPerFrame: 4,
        maxResources: 3
      )
    )
    var config = defaultGpuDirectSurfaceConfig(2, 2)
    config.bufferCount = 2
    let surface = host.newGpuDirectSurface(namespace, config)
    let source = host.createGpuTexture(
      namespace,
      textureDescriptor(2, 2, usage = {gtuBlitSource}, label = "copy-source")
    )
    let destination = host.createGpuTexture(
      namespace,
      textureDescriptor(
        2, 2,
        usage = {gtuSampled, gtuBlitDestination},
        label = "presented-destination"
      )
    )
    let token = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(destination, token)
    expect GpuHostError:
      host.copyGpuTexture(namespace, source, destination)
    host.endGpuFrame(token)
    check surface.collectGpuDirectSurfaceFrame()
    let commands = [drawGpuDirectSurface(NodeId(1), surface, rect(2, 2, 4, 4))]
    var damage = initRetainedDamageTracker(32, 16, tileSize = 8)
    discard damage.plan(commands)
    check damage.plan(commands).dirtyTiles == 0
    check host.markGpuDeviceLost()
    check surface.isStale
    check damage.plan(commands).regions == @[rect(0, 0, 8, 8)]
    check not surface.acquireGpuDirectSurfaceFrame().isSome
    check surface.closeGpuDirectSurface()
    check not host.isGpuResourceLive(source)
    check not host.isGpuResourceLive(destination)
    host.close()

gpuSuite "GPU display surface negotiation and UI":

  test "filtered GPU images use negotiated display paths without premature work":
    for (fallback, renderTargets) in [(gdsfRequireDirect, true),
        (gdsfRequireReadback, true), (gdsfRequireHybrid, true),
        (gdsfRequireDirect, false), (gdsfRequireHybrid, false)]:
      let context = newContext()
      context.enableDirectPresentation(maxBuffers = 2, renderTargets = renderTargets)
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace("filtered-display-" & $fallback,
        GpuResourceBudget(persistentBytes: 65536,
          readbackBytesPerFrame: 8,
          workUnitsPerFrame: 3, maxResources: 24))
      var config = defaultGpuDisplaySurfaceConfig(1, 1)
      config.bufferCount = 2
      config.fallback = fallback
      config.alphaMode = gcamPremultiplied
      let display = host.newGpuDisplaySurface(namespace, config)
      let ui = initUiRoot()
      let handle = ui.gpuDisplaySurface(display)
      discard ui.consumeInvalidation()
      proc artifact(source: GpuShaderSource): GpuShaderArtifact =
        GpuShaderArtifact(
          descriptor: GpuShaderDescriptor(stage: source.stage),
          bindingLayout: source.gpuShaderBindingLayout(),
          bytecode: @[1'u8],
          sourceHash: source.gpuShaderSourceHash())
      let material = host.newGpuChannelMatrixMaterial(namespace,
        artifact(gpuChannelMatrixVertexSource()),
        artifact(gpuChannelMatrixFragmentSource()))
      let chain = host.newGpuFilterChain(namespace,
        [channelMatrixStage(identityGpuChannelMatrix())],
        channelMatrix = material)
      let source = host.createGpuTexture(namespace,
        textureDescriptor(width = 1, height = 1, usage = {gtuSampled}))
      let destination = host.createGpuRenderTarget(namespace,
        renderTargetDescriptor(1, 1,
          usage = {gtuRenderTarget, gtuSampled, gtuBlitSource}))
      let scratch = [host.createGpuRenderTarget(namespace,
        renderTargetDescriptor(1, 1)), host.createGpuRenderTarget(namespace,
        renderTargetDescriptor(1, 1)), host.createGpuRenderTarget(namespace,
        renderTargetDescriptor(1, 1))]
      if not renderTargets:
        let frame = host.beginGpuFrame()
        expect GpuHostError:
          discard handle.queueFilteredGpuFrame(chain, source, destination,
            scratch, frame)
        check context.drawSubmits == 0
        check context.textureCopies == 0
        check host.gpuNamespaceUsage(namespace).workUnits == 0
        host.endGpuFrame(frame)
        check display.closeGpuDisplaySurface()
        material.release()
        check host.closeGpuNamespace(namespace)
        host.close()
        continue
      if fallback != gdsfRequireDirect:
        let blocked = host.beginGpuFrame()
        host.reserveGpuFrameWork(namespace, workUnits = 1)
        expect GpuHostError:
          discard handle.queueFilteredGpuFrame(chain, source, destination,
            scratch, blocked)
        check context.drawSubmits == 0
        check context.textureCopies == 0
        host.endGpuFrame(blocked)
      var largerConfig = config
      largerConfig.width = 2
      let largerDisplay = host.newGpuDisplaySurface(namespace, largerConfig)
      let frame = host.beginGpuFrame()
      expect GpuHostError:
        discard largerDisplay.queueFilteredGpuDisplayFrame(chain, source,
          destination, scratch, frame)
      check context.drawSubmits == 0
      check context.textureCopies == 0
      check host.pendingGpuReadbackCount(namespace) == 0
      check host.gpuNamespaceUsage(namespace).workUnits == 0
      check host.gpuNamespaceUsage(namespace).readbackBytes == 0
      check not host.isGpuResourcePresentationRetained(destination)
      check handle.queueFilteredGpuFrame(chain, source, destination,
        scratch, frame)
      check context.drawSubmits == 1
      check context.textureCopies ==
        (if fallback == gdsfRequireDirect: 0 else: 1)
      host.endGpuFrame(frame)
      context.readbackReady = true
      check handle.collectGpuFrame()
      check ui.consumeInvalidation().domains == {ddPaint}
      if fallback != gdsfRequireDirect:
        check display.readbackSurface().rasterSurface().pixels ==
          @[0'u8, 85, 170, 3]
      check largerDisplay.closeGpuDisplaySurface()
      check display.closeGpuDisplaySurface()
      material.release()
      for resource in [source, destination, scratch[0], scratch[1],
          scratch[2]]:
        doAssert host.releaseGpuResource(resource)
      doAssert host.closeGpuNamespace(namespace)
      host.close()

  test "direct surfaces participate in normal layout paint and component semantics":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "display-direct",
      GpuResourceBudget(persistentBytes: 64, maxResources: 2)
    )
    var config = defaultGpuDisplaySurfaceConfig(4, 2)
    config.bufferCount = 2
    config.alphaMode = gcamPremultiplied
    let display = host.newGpuDisplaySurface(namespace, config)
    check display.path == gdspDirect
    check display.directSurface() != nil
    check display.readbackSurface().isNil

    let target = host.createGpuRenderTarget(
      namespace, renderTargetDescriptor(4, 2, label = "display-target")
    )
    let ui = initUiRoot()
    let owner = ui.box(uiStyle([
      decl("width", px(120)),
      decl("height", px(48)),
      decl("overflow", keyword("hidden")),
      decl("border-radius", px(8))
    ]))
    let label = ui.text(owner, "GPU")
    let layer = ui.gpuDisplayVisualLayer(
      owner,
      display,
      placement = gdsvOverlay,
      style = uiStyle([decl("opacity", number(0.6))])
    )
    check layer.valid
    discard ui.consumeInvalidation()

    let token = host.beginGpuFrame()
    check layer.queueGpuFrame(target, token)
    check not layer.collectGpuFrame()
    check ui.consumeInvalidation().domains == {}
    host.endGpuFrame(token)
    check layer.collectGpuFrame()
    let invalidation = ui.consumeInvalidation()
    check ddPaint in invalidation.domains
    check layer.nodeHandle.id in invalidation.roots

    var diagnostics: Diagnostics
    let styles = resolveTreeStyles(
      ui.tree, ui.styleSheets(), defaultProperties(), diagnostics
    )
    let layout = computeLayout(ui.tree, styles, size(180, 80))
    let ownerBox = layout.boxFor(owner.id).rect
    let layerBox = layout.boxFor(layer.nodeHandle.id).rect
    check not diagnostics.hasErrors
    check layerBox == ownerBox
    let layerStyle = styles.styles[layer.nodeHandle.id.nodeIndex]
    check layerStyle.layout.position == pkAbsolute
    check layerStyle.layout.zIndex == 1
    check layerStyle.visual.pointerEvents == peNone
    check ui.tree.semanticInfo(layer.nodeHandle.id).hidden
    let hit = hitTest(
      buildHitRegions(ui.tree, layout, styles),
      vec2(ownerBox.x + 4, ownerBox.y + 4)
    )
    check hit.isSome
    check hit.get.node != layer.nodeHandle.id

    ui.syncRenderSurfaces(styles, layout)
    let commands = ui.buildPaintCommands(styles, layout)
    var gpuIndex = -1
    var textIndex = -1
    for index, command in commands:
      if command.kind == pcDrawGpuDirectSurface:
        gpuIndex = index
        check command.gpuSurfaceRect == ownerBox
        check abs(command.gpuSurfaceOpacity - 0.6) < 0.001
      elif command.kind == pcDrawText and command.node == label.id:
        textIndex = index
    check gpuIndex >= 0
    check textIndex >= 0
    check gpuIndex > textIndex

    var callbackCount = 0
    let compositeContext = GpuDirectCompositeContext(
      targetKind: gdctWindow,
      targetBounds: rect(0, 0, 800, 600),
      clipBounds: some(rect(4, 5, 100, 80)),
      pixelScale: 1.5'f32
    )
    let status = commands[gpuIndex].compositeGpuDirectSurface(
      compositeContext,
      proc(
          request: GpuDirectCompositeRequest
      ): GpuDirectCompositeStatus =
        inc callbackCount
        check request.frame.resource == target
        check request.frame.backendResource.backendResourceIdValue() != 0
        check request.frame.alphaMode == gcamPremultiplied
        check request.frame.revision == 1
        check request.destination == ownerBox
        check abs(request.opacity - 0.6) < 0.001
        check request.context == compositeContext
        check not display.closeGpuDisplaySurface()
        gdcsPresented
    )
    check status == gdcsPresented
    check callbackCount == 1
    check display.closeGpuDisplaySurface()
    check host.releaseGpuResource(target)
    host.close()

  test "direct compositor releases its lease on retry and exceptions":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "display-compositor-cleanup",
      GpuResourceBudget(persistentBytes: 16, maxResources: 1)
    )
    var config = defaultGpuDisplaySurfaceConfig(2, 2)
    config.bufferCount = 2
    let display = host.newGpuDisplaySurface(namespace, config)
    let target = host.createGpuRenderTarget(
      namespace, renderTargetDescriptor(2, 2, label = "cleanup-target")
    )
    let token = host.beginGpuFrame()
    check display.queueGpuDisplayFrame(target, token)
    host.endGpuFrame(token)
    check display.collectGpuDisplayFrame()
    let command = drawGpuDirectSurface(
      NodeId(0), display.directSurface(), rect(0, 0, 2, 2)
    )

    check command.compositeGpuDirectSurface(
      proc(request: GpuDirectCompositeRequest): GpuDirectCompositeStatus =
        check request.frame.backendResource.backendResourceIdValue() != 0
        gdcsRetry
    ) == gdcsRetry
    expect GpuHostError:
      host.close()
    expect ValueError:
      discard command.compositeGpuDirectSurface(
        proc(request: GpuDirectCompositeRequest): GpuDirectCompositeStatus =
          discard request
          raise newException(ValueError, "compositor failed")
      )

    let targetContext = GpuDirectCompositeContext(
      targetKind: gdctWindow,
      targetBounds: rect(0, 0, 2, 2),
      pixelScale: 1
    )
    let typedRetry = newGpuDirectCompositor(
      gpuDirectCompositeCapabilities(
        {gdctWindow},
        sourceProviders = {gpkCustom},
        sourceKinds = {grkRenderTarget},
        sourceFormats = {gtfRgba8}
      ),
      proc(request: GpuDirectCompositeRequest): GpuDirectCompositeStatus =
        check request.frame.resource == target
        gdcsRetry
    )
    check command.compositeGpuDirectSurface(
      targetContext, typedRetry
    ) == gdcsRetry

    let typedFailure = newGpuDirectCompositor(
      typedRetry.capabilities,
      proc(request: GpuDirectCompositeRequest): GpuDirectCompositeStatus =
        discard request
        raise newException(ValueError, "typed compositor failed")
    )
    expect ValueError:
      discard command.compositeGpuDirectSurface(targetContext, typedFailure)

    check display.closeGpuDisplaySurface()
    check host.releaseGpuResource(target)
    host.close()

  test "readback fallback keeps the same queue collect and UI contract":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "display-fallback",
      GpuResourceBudget(
        persistentBytes: 64,
        readbackBytesPerFrame: 8,
        workUnitsPerFrame: 2,
        maxResources: 4
      )
    )
    var config = defaultGpuDisplaySurfaceConfig(2, 1)
    config.bufferCount = 2
    let capabilities = host.gpuDisplaySurfaceCapabilities(config)
    check not capabilities.direct
    check capabilities.readbackFallback
    let display = host.newGpuDisplaySurface(namespace, config)
    check display.path == gdspReadback
    check display.directSurface().isNil
    check display.readbackSurface() != nil
    let source = host.createGpuTexture(
      namespace,
      textureDescriptor(
        2, 1, usage = {gtuBlitSource}, label = "fallback-source"
      )
    )
    let ui = initUiRoot()
    let handle = ui.gpuDisplaySurface(
      display,
      uiStyle([decl("width", px(80)), decl("height", px(40))])
    )
    discard ui.consumeInvalidation()

    let token = host.beginGpuFrame()
    check handle.queueGpuFrame(source, token)
    host.endGpuFrame(token)
    expect GpuHostError:
      discard display.queueGpuDisplayFrame(source, token)
    check not handle.collectGpuFrame()
    check ui.consumeInvalidation().domains == {}
    context.readbackReady = true
    check handle.collectGpuFrame()
    let invalidation = ui.consumeInvalidation()
    check ddPaint in invalidation.domains
    check handle.nodeHandle.id in invalidation.roots

    var diagnostics: Diagnostics
    let styles = resolveTreeStyles(
      ui.tree, ui.styleSheets(), defaultProperties(), diagnostics
    )
    let layout = computeLayout(ui.tree, styles, size(100, 60))
    ui.syncRenderSurfaces(styles, layout)
    let commands = ui.buildPaintCommands(styles, layout)
    check commands.anyIt(it.kind == pcDrawRasterSurface)
    check commands.allIt(it.kind != pcDrawGpuDirectSurface)
    check display.readbackSurface().rasterSurface().revision == 2

    check display.closeGpuDisplaySurface()
    check host.releaseGpuResource(source)
    host.close()

  test "SDL texture layers can require readback despite direct support":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "display-sdl-layer",
      GpuResourceBudget(
        persistentBytes: 64,
        readbackBytesPerFrame: 8,
        workUnitsPerFrame: 2,
        maxResources: 4
      )
    )
    var config = defaultGpuDisplaySurfaceConfig(2, 1)
    config.bufferCount = 2
    check host.gpuDisplaySurfaceCapabilities(config).direct
    check host.gpuDisplaySurfaceCapabilities(config).readbackFallback
    config.fallback = gdsfRequireReadback
    let display = host.newGpuDisplaySurface(namespace, config)
    check display.path == gdspReadback
    check display.directSurface().isNil
    let source = host.createGpuTexture(
      namespace,
      textureDescriptor(
        2, 1, usage = {gtuBlitSource}, label = "sdl-layer-source"
      )
    )
    let ui = initUiRoot()
    let handle = ui.gpuDisplaySurface(display)
    let token = host.beginGpuFrame()
    check handle.queueGpuFrame(source, token)
    host.endGpuFrame(token)
    context.readbackReady = true
    check handle.collectGpuFrame()
    var diagnostics: Diagnostics
    let styles = resolveTreeStyles(
      ui.tree, ui.styleSheets(), defaultProperties(), diagnostics
    )
    let layout = computeLayout(ui.tree, styles, size(10, 10))
    ui.syncRenderSurfaces(styles, layout)
    let commands = ui.buildPaintCommands(styles, layout)
    check commands.anyIt(it.kind == pcDrawRasterSurface)
    check commands.allIt(it.kind != pcDrawGpuDirectSurface)
    check display.closeGpuDisplaySurface()
    check host.releaseGpuResource(source)
    host.close()

    let noReadback = newContext()
    noReadback.enableDirectPresentation(maxBuffers = 2)
    noReadback.readbackSupported = false
    let directOnlyHost = openGpuHost(noReadback.backend, ghoOwned)
    let directOnlyNamespace = directOnlyHost.createGpuNamespace(
      "display-no-sdl-layer-path",
      GpuResourceBudget(persistentBytes: 64, maxResources: 4)
    )
    check directOnlyHost.gpuDisplaySurfaceCapabilities(config).direct
    check not directOnlyHost.gpuDisplaySurfaceCapabilities(config).readbackFallback
    expect GpuHostError:
      discard directOnlyHost.newGpuDisplaySurface(directOnlyNamespace, config)
    directOnlyHost.close()

  test "hybrid display keeps direct frames and a raster fallback for SDL layers":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "display-hybrid",
      GpuResourceBudget(
        persistentBytes: 64,
        readbackBytesPerFrame: 8,
        workUnitsPerFrame: 2,
        maxResources: 4
      )
    )
    var config = defaultGpuDisplaySurfaceConfig(2, 1)
    config.bufferCount = 2
    config.fallback = gdsfRequireHybrid
    let display = host.newGpuDisplaySurface(namespace, config)
    check display.path == gdspHybrid
    check display.directSurface() != nil
    check display.readbackSurface() != nil
    let source = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(2, 1,
        usage = {gtuRenderTarget, gtuSampled, gtuBlitSource},
        label = "hybrid-source"))
    let ui = initUiRoot()
    let handle = ui.gpuDisplaySurface(display)
    discard ui.consumeInvalidation()
    let token = host.beginGpuFrame()
    check handle.queueGpuFrame(source, token)
    host.endGpuFrame(token)
    check handle.collectGpuFrame()
    check display.directSurface().presentedRevision == 1
    context.readbackReady = true
    check handle.collectGpuFrame()
    check display.readbackSurface().rasterSurface().revision == 2
    check ddPaint in ui.consumeInvalidation().domains

    var diagnostics: Diagnostics
    let styles = resolveTreeStyles(
      ui.tree, ui.styleSheets(), defaultProperties(), diagnostics)
    let layout = computeLayout(ui.tree, styles, size(10, 10))
    ui.syncRenderSurfaces(styles, layout)
    let commands = ui.buildPaintCommands(styles, layout)
    let gpuCommands = commands.filterIt(it.kind == pcDrawGpuDirectSurface)
    check gpuCommands.len == 1
    check gpuCommands[0].gpuFallbackSurface ==
      display.readbackSurface().rasterSurface()
    let offscreen = GpuDirectCompositeContext(
      targetKind: gdctOffscreen, targetBounds: rect(0, 0, 2, 1),
      pixelScale: 1)
    let windowOnly = newGpuDirectCompositor(
      gpuDirectCompositeCapabilities({gdctWindow}),
      proc(request: GpuDirectCompositeRequest): GpuDirectCompositeStatus =
        discard request
        gdcsPresented)
    check gpuCommands[0].compositeGpuDirectSurface(offscreen, windowOnly) ==
      gdcsUnsupported
    display.readbackSurface().rasterSurface().replacePixels(
      @[255'u8, 0, 0, 255, 0, 255, 0, 255])
    discard display.readbackSurface().rasterSurface().publish()
    let image = render(gpuCommands, 2, 1, rgb(0, 0, 0))
    check image.pixels[0 .. 5] == @[255'u8, 0, 0, 0, 255, 0]

    let closingFrame = host.beginGpuFrame()
    check not display.closeGpuDisplaySurface()
    check not display.directSurface().isClosed
    check not display.readbackSurface().isClosed
    check host.isGpuResourcePresentationRetained(source)
    host.endGpuFrame(closingFrame)

    let canvasTarget = display.readbackSurface().renderTarget()
    host.retainGpuResourceForPresentation(canvasTarget)
    check not display.closeGpuDisplaySurface()
    check not display.directSurface().isClosed
    check not display.readbackSurface().isClosed
    check host.isGpuResourcePresentationRetained(source)
    check host.gpuNamespaceUsage(namespace).resourceCount == 4
    check host.releaseGpuResourceFromPresentation(canvasTarget)

    check display.closeGpuDisplaySurface()
    check host.releaseGpuResource(source)
    host.close()

    let noReadback = newContext()
    noReadback.enableDirectPresentation(maxBuffers = 2)
    noReadback.readbackSupported = false
    let directOnlyHost = openGpuHost(noReadback.backend, ghoOwned)
    let directOnlyNamespace = directOnlyHost.createGpuNamespace(
      "hybrid-no-readback", GpuResourceBudget(persistentBytes: 64,
        maxResources: 4))
    expect GpuHostError:
      discard directOnlyHost.newGpuDisplaySurface(directOnlyNamespace, config)
    directOnlyHost.close()

  test "hybrid readback backpressure permits retry in the same frame":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("hybrid-readback-backpressure",
      GpuResourceBudget(persistentBytes: 20, readbackBytesPerFrame: 8,
        workUnitsPerFrame: 4, maxResources: 5))
    var config = defaultGpuDisplaySurfaceConfig(1, 1)
    config.bufferCount = 2
    config.fallback = gdsfRequireHybrid
    let display = host.newGpuDisplaySurface(namespace, config)
    let direct = display.directSurface()
    let canvas = display.readbackSurface()
    let descriptor = textureDescriptor(1, 1, usage = {gtuSampled, gtuBlitSource})
    let first = host.createGpuTexture(namespace, descriptor)
    let second = host.createGpuTexture(namespace, descriptor)
    let fill = host.beginGpuFrame()
    check display.queueGpuDisplayFrame(first, fill)
    check display.queueGpuDisplayFrame(second, fill)
    host.endGpuFrame(fill)
    require direct.collectGpuDirectSurfaceFrame()
    check direct.retainedFrameCount == 1
    check direct.presentedRevision == 2
    check canvas.pendingFrameCount == 2

    let retry = host.beginGpuFrame()
    try:
      check not display.queueGpuDisplayFrame(first, retry)
      check not host.isGpuResourcePresentationRetained(first)
      check direct.retainedFrameCount == 1
      check direct.pendingFrameCount == 0
      check canvas.pendingFrameCount == 2
      check host.gpuNamespaceUsage(namespace).workUnits == 0
      context.readbackReady = true
      check display.collectGpuDisplayFrame()
      check display.queueGpuDisplayFrame(first, retry)
    finally:
      host.endGpuFrame(retry)
    check display.collectGpuDisplayFrame()
    check direct.presentedRevision == 3
    check canvas.completedFrameNumber == 3
    check display.closeGpuDisplaySurface()
    check host.releaseGpuResource(first)
    check host.releaseGpuResource(second)
    check host.closeGpuNamespace(namespace)
    host.close()

  test "hybrid validates readback budget and source before retaining a frame":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned, GpuHostConfig(viewIdCount: 1))
    let namespace = host.createGpuNamespace("hybrid-readback-preflight",
      GpuResourceBudget(persistentBytes: 64, readbackBytesPerFrame: 8,
        workUnitsPerFrame: 4, maxResources: 5))
    var config = defaultGpuDisplaySurfaceConfig(2, 1)
    config.bufferCount = 2
    config.fallback = gdsfRequireHybrid
    let display = host.newGpuDisplaySurface(namespace, config)
    let canvas = display.readbackSurface()
    let direct = display.directSurface()
    let source = host.createGpuTexture(namespace,
      textureDescriptor(2, 1, usage = {gtuSampled, gtuBlitSource}))
    let noBlitSource = host.createGpuTexture(namespace,
      textureDescriptor(2, 1, usage = {gtuSampled}))

    for (bytes, work) in [(1'u64, 0'u32), (0'u64, 3'u32)]:
      let frame = host.beginGpuFrame()
      host.reserveGpuFrameWork(namespace, readbackBytes = bytes, workUnits = work)
      expect GpuHostError:
        discard display.queueGpuDisplayFrame(source, frame)
      check not host.isGpuResourcePresentationRetained(source)
      check direct.retainedFrameCount == 0
      let usage = host.gpuNamespaceUsage(namespace)
      check usage.readbackBytes == bytes
      check usage.workUnits == work
      host.endGpuFrame(frame)
      check not display.collectGpuDisplayFrame()

    let fullViews = host.beginGpuFrame()
    host.clearGpuGraphicsPass(namespace, GpuGraphicsPassDescriptor(
      viewport: GpuViewport(width: 2, height: 1),
      renderTarget: canvas.renderTarget(), clearColorEnabled: true))
    expect GpuHostError:
      discard display.queueGpuDisplayFrame(source, fullViews)
    check direct.retainedFrameCount == 0
    check host.gpuNamespaceUsage(namespace).workUnits == 1
    host.endGpuFrame(fullViews)
    check not display.collectGpuDisplayFrame()

    let retry = host.beginGpuFrame()
    expect GpuHostError:
      discard display.queueGpuDisplayFrame(noBlitSource, retry)
    check not host.isGpuResourcePresentationRetained(noBlitSource)
    check direct.retainedFrameCount == 0
    check canvas.queuedFrameNumber == 0
    check context.textureCopies == 0
    check context.readbackRequests == 0
    check display.queueGpuDisplayFrame(source, retry)
    host.endGpuFrame(retry)
    context.readbackReady = true
    check display.collectGpuDisplayFrame()
    check direct.presentedRevision == 1
    check canvas.completedFrameNumber == 1
    check display.closeGpuDisplaySurface()
    check host.closeGpuNamespace(namespace)
    host.close()

  test "hybrid backend readback failure cancels the retained direct frame":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "hybrid-rejection",
      GpuResourceBudget(persistentBytes: 64,
        readbackBytesPerFrame: 8, workUnitsPerFrame: 2,
        maxResources: 4))
    var config = defaultGpuDisplaySurfaceConfig(2, 1)
    config.bufferCount = 2
    config.fallback = gdsfRequireHybrid
    let display = host.newGpuDisplaySurface(namespace, config)
    let source = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(2, 1,
        usage = {gtuRenderTarget, gtuSampled, gtuBlitSource}))
    context.requestReadbackStatus = gbsFailed
    let token = host.beginGpuFrame()
    expect GpuHostError:
      discard display.queueGpuDisplayFrame(source, token)
    check display.directSurface().pendingFrameCount() == 1
    check host.isGpuResourcePresentationRetained(source)
    check context.textureCopies == 1
    check context.readbackRequests == 1
    check host.gpuNamespaceUsage(namespace).workUnits == 1
    host.endGpuFrame(token)
    check not display.collectGpuDisplayFrame()
    check display.directSurface().pendingFrameCount() == 0
    check display.readbackSurface().pendingFrameCount() == 0
    check not host.isGpuResourcePresentationRetained(source)
    context.requestReadbackStatus = gbsOk
    let retry = host.beginGpuFrame()
    check display.queueGpuDisplayFrame(source, retry)
    host.endGpuFrame(retry)
    context.readbackReady = true
    check display.collectGpuDisplayFrame()
    check display.closeGpuDisplaySurface()
    check host.releaseGpuResource(source)
    host.close()

  test "hybrid collection retries a readback poll failure without losing pixels":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    context.deferReadbackWrites = true
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("hybrid-poll-retry",
      GpuResourceBudget(persistentBytes: 40, readbackBytesPerFrame: 16,
        workUnitsPerFrame: 4, maxResources: 5))
    var config = defaultGpuDisplaySurfaceConfig(2, 1)
    config.bufferCount = 2
    config.fallback = gdsfRequireHybrid
    let display = host.newGpuDisplaySurface(namespace, config)
    let canvas = display.readbackSurface()
    let direct = display.directSurface()
    let descriptor = textureDescriptor(2, 1, usage = {gtuSampled, gtuBlitSource})
    let first = host.createGpuTexture(namespace, descriptor)
    let second = host.createGpuTexture(namespace, descriptor)
    let ui = initUiRoot()
    let handle = ui.gpuDisplaySurface(display)
    discard ui.consumeInvalidation()
    let frame = host.beginGpuFrame()
    require handle.queueGpuFrame(first, frame)
    require handle.queueGpuFrame(second, frame)
    host.endGpuFrame(frame)
    require canvas.cancelGpuCanvasFrame(2)

    context.readbackReady = true
    context.failReadbackPoll = 2
    expect GpuHostError:
      discard handle.collectGpuFrame()
    check context.readbackPolls == 2
    check host.pendingGpuReadbackCount(namespace) == 2
    check canvas.pendingFrameCount == 2
    check canvas.completedFrameNumber == 0
    check direct.presentedRevision == 0
    check ui.consumeInvalidation().domains == {}

    check handle.collectGpuFrame()
    check context.readbackPolls == 3
    check host.pendingGpuReadbackCount(namespace) == 0
    check canvas.completedFrameNumber == 2
    check canvas.rasterSurface.pixels == @[0'u8, 1, 2, 3, 4, 5, 6, 7]
    check direct.presentedRevision == 2
    check ui.consumeInvalidation().domains == {ddPaint}
    check not handle.collectGpuFrame()
    check display.closeGpuDisplaySurface()
    check host.closeGpuNamespace(namespace)
    host.close()

  test "hybrid close discards pending work from a lost generation":
    for restoreFirst in [false, true]:
      let context = newContext()
      context.enableDirectPresentation(maxBuffers = 2)
      let host = openGpuHost(context.backend, ghoOwned)
      defer: host.close()
      let namespace = host.createGpuNamespace("hybrid-device-loss",
        GpuResourceBudget(persistentBytes: 32, readbackBytesPerFrame: 8,
          workUnitsPerFrame: 2, maxResources: 4))
      var config = defaultGpuDisplaySurfaceConfig(2, 1)
      config.bufferCount = 2
      config.fallback = gdsfRequireHybrid
      let display = host.newGpuDisplaySurface(namespace, config)
      let direct = display.directSurface()
      let canvas = display.readbackSurface()
      let source = host.createGpuRenderTarget(namespace, renderTargetDescriptor(2, 1,
        usage = {gtuRenderTarget, gtuSampled, gtuBlitSource}))
      let frame = host.beginGpuFrame()
      require display.queueGpuDisplayFrame(source, frame)
      host.endGpuFrame(frame)
      check canvas.pendingFrameCount == 1
      check not display.closeGpuDisplaySurface()

      require host.markGpuDeviceLost()
      var replacement: GpuDisplaySurface
      if restoreFirst:
        host.restoreGpuHost()
        replacement = host.newGpuDisplaySurface(namespace, config)
      let usage = host.gpuNamespaceUsage(namespace)
      check host.pendingGpuReadbackCount(namespace) == 0
      check not host.isGpuResourceLive(source)
      check display.closeGpuDisplaySurface()
      check direct.isClosed and canvas.isClosed
      check direct.retainedFrameCount == 0 and canvas.pendingFrameCount == 0
      check host.gpuNamespaceUsage(namespace).resourceCount == usage.resourceCount
      check host.gpuNamespaceUsage(namespace).persistentBytes == usage.persistentBytes
      if restoreFirst:
        check host.isGpuResourceLive(replacement.readbackSurface().renderTarget())
        check replacement.closeGpuDisplaySurface()
      check host.closeGpuNamespace(namespace)

  test "required direct mode and unsupported fallback formats fail closed":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "display-no-path",
      GpuResourceBudget(persistentBytes: 64, maxResources: 4)
    )
    var config = defaultGpuDisplaySurfaceConfig(2, 2)
    config.fallback = gdsfRequireDirect
    expect GpuHostError:
      discard host.newGpuDisplaySurface(namespace, config)
    config.fallback = gdsfAllowReadback
    config.format = gtfRgba32F
    let capabilities = host.gpuDisplaySurfaceCapabilities(config)
    check not capabilities.direct
    check not capabilities.readbackFallback
    expect GpuHostError:
      discard host.newGpuDisplaySurface(namespace, config)

    config = defaultGpuDisplaySurfaceConfig(2, 2)
    config.maxRasterBytes = 15
    check not host.gpuDisplaySurfaceCapabilities(config).readbackFallback
    config.maxRasterBytes = 16
    config.label = repeat(
      'x', maxGpuResourceLabelBytes - len("-readback-8") + 1
    )
    check not host.gpuDisplaySurfaceCapabilities(config).readbackFallback
    host.close()

gpuSuite "GPU display surface quality matrix":

  test "direct compositor capabilities reject unsupported and malformed contexts":
    let windowOnly = gpuDirectCompositeCapabilities(
      {gdctWindow}, clipBoundsSupported = true
    )
    check windowOnly.supports(GpuDirectCompositeContext(
      targetKind: gdctWindow,
      targetBounds: rect(0, 0, 800, 600),
      pixelScale: 1
    ))
    check not windowOnly.supports(GpuDirectCompositeContext(
      targetKind: gdctWindow,
      targetBounds: rect(0, 0, 800, 600),
      offscreenTarget: GpuResourceHandle(
        namespace: GpuNamespaceId(1),
        resource: GpuResourceId(1),
        generation: 1,
        kind: grkRenderTarget
      ),
      pixelScale: 1
    ))
    check windowOnly.supports(GpuDirectCompositeContext(
      targetKind: gdctWindow,
      targetBounds: rect(0, 0, 800, 600),
      clipBounds: some(rect(10, 20, 0, 0)),
      pixelScale: 2
    ))
    for targetKind in [gdctUnspecified, gdctOffscreen]:
      check not windowOnly.supports(GpuDirectCompositeContext(
        targetKind: targetKind,
        targetBounds: rect(0, 0, 800, 600),
        pixelScale: 1
      ))
    for scale in [0.0'f32, -1.0'f32, NaN.float32, Inf.float32]:
      check not windowOnly.supports(GpuDirectCompositeContext(
        targetKind: gdctWindow,
        targetBounds: rect(0, 0, 800, 600),
        pixelScale: scale
      ))
    for bounds in [
      rect(0, 0, 0, 600),
      rect(0, 0, -1, 600),
      rect(NaN.float32, 0, 800, 600)
    ]:
      check not windowOnly.supports(GpuDirectCompositeContext(
        targetKind: gdctWindow,
        targetBounds: bounds,
        pixelScale: 1
      ))
    check not windowOnly.supports(GpuDirectCompositeContext(
      targetKind: gdctWindow,
      targetBounds: rect(0, 0, 800, 600),
      clipBounds: some(rect(0, 0, NaN.float32, 10)),
      pixelScale: 1
    ))
    check not windowOnly.supports(GpuDirectCompositeContext(
      targetKind: gdctWindow,
      targetBounds: rect(0, 0, 800, 600),
      clipBounds: some(rect(0, 0, 20, 10)),
      requiresClipMask: true,
      pixelScale: 1
    ))
    let noClip = gpuDirectCompositeCapabilities({gdctWindow})
    check not noClip.supports(GpuDirectCompositeContext(
      targetKind: gdctWindow,
      targetBounds: rect(0, 0, 800, 600),
      clipBounds: some(rect(0, 0, 20, 10)),
      pixelScale: 1
    ))

    let masked = gpuDirectCompositeCapabilities(
      {gdctWindow, gdctOffscreen},
      clipBoundsSupported = true,
      clipMaskSupported = true
    )
    var maskedContext = GpuDirectCompositeContext(
      targetKind: gdctOffscreen,
      targetBounds: rect(0, 0, 64, 64),
      clipBounds: some(rect(2, 3, 40, 30)),
      pixelScale: 1.5
    )
    check maskedContext.addGpuDirectClipMask(
      gpuDirectClipMask(rect(2, 3, 40, 30), 6)
    )
    check masked.supports(maskedContext)
    var typedOffscreen = maskedContext
    typedOffscreen.offscreenTarget = GpuResourceHandle(
      namespace: GpuNamespaceId(1),
      resource: GpuResourceId(1),
      generation: 1,
      kind: grkRenderTarget
    )
    check masked.supports(typedOffscreen)
    let typedTargetOnly = gpuDirectCompositeCapabilities(
      {gdctWindow, gdctOffscreen}, typedOffscreenTargetRequired = true
    )
    check not typedTargetOnly.supports(GpuDirectCompositeContext(
      targetKind: gdctOffscreen,
      targetBounds: rect(0, 0, 64, 64),
      pixelScale: 1
    ))
    check typedTargetOnly.supports(GpuDirectCompositeContext(
      targetKind: gdctOffscreen,
      targetBounds: rect(0, 0, 64, 64),
      offscreenTarget: typedOffscreen.offscreenTarget,
      pixelScale: 1
    ))
    expect ValueError:
      discard gpuDirectCompositeCapabilities(
        {gdctWindow}, typedOffscreenTargetRequired = true
      )
    typedOffscreen.offscreenTarget.kind = grkTexture
    check not masked.supports(typedOffscreen)
    check not masked.supports(GpuDirectCompositeContext(
      targetKind: gdctWindow,
      targetBounds: rect(0, 0, 64, 64),
      requiresClipMask: true,
      pixelScale: 1
    ))

    var inconsistent = maskedContext
    inconsistent.requiresClipMask = false
    check not masked.supports(inconsistent)
    inconsistent = maskedContext
    inconsistent.clipMaskCount = 0
    check not masked.supports(inconsistent)
    inconsistent = maskedContext
    inconsistent.clipMasks[0].radius = NaN.float32
    check not masked.supports(inconsistent)

    var bounded = GpuDirectCompositeContext(
      targetKind: gdctWindow,
      targetBounds: rect(0, 0, 64, 64),
      clipBounds: some(rect(0, 0, 64, 64)),
      pixelScale: 1
    )
    for index in 0 ..< maxGpuDirectClipMasks:
      check bounded.addGpuDirectClipMask(
        gpuDirectClipMask(rect(index.float32, 0, 64 - index.float32, 64), 4)
      )
    check masked.supports(bounded)
    check not bounded.addGpuDirectClipMask(
      gpuDirectClipMask(rect(0, 0, 1, 1), 1)
    )
    check bounded.clipMaskOverflow
    check not masked.supports(bounded)

    for invalid in [
      GpuDirectClipMask(bounds: rect(0, 0, 0, 1), radius: 1),
      GpuDirectClipMask(bounds: rect(0, 0, 1, 1), radius: 0),
      GpuDirectClipMask(bounds: rect(0, 0, 1, 1), radius: Inf.float32)
    ]:
      expect ValueError:
        discard gpuDirectClipMask(invalid.bounds, invalid.radius)

    expect ValueError:
      discard gpuDirectCompositeCapabilities({})
    expect ValueError:
      discard gpuDirectCompositeCapabilities(
        {gdctWindow}, clipMaskSupported = true
      )
    expect ValueError:
      discard gpuDirectCompositeCapabilities(
        {gdctWindow}, sourceProviders = {}
      )
    expect ValueError:
      discard gpuDirectCompositeCapabilities(
        {gdctWindow}, sourceKinds = {}
      )
    expect ValueError:
      discard gpuDirectCompositeCapabilities(
        {gdctWindow}, sourceKinds = {grkBuffer}
      )
    expect ValueError:
      discard gpuDirectCompositeCapabilities(
        {gdctWindow}, sourceFormats = {}
      )
    expect ValueError:
      discard gpuDirectCompositeCapabilities(
        {gdctWindow}, alphaModes = {}
      )
    expect ValueError:
      discard newGpuDirectCompositor(windowOnly, GpuDirectCompositeProc(nil))
    expect ValueError:
      discard newGpuDirectCompositor(
        GpuDirectCompositeCapabilities(
          targetKinds: {gdctWindow},
          clipMaskSupported: true
        ),
        proc(request: GpuDirectCompositeRequest): GpuDirectCompositeStatus =
          discard request
          gdcsPresented
      )

  test "configuration boundaries normalize valid defaults and reject invalid input":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = uint8(MaxGpuDirectSurfaceBuffers))
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("matrix-config", standardBudget())

    var config = defaultGpuDirectSurfaceConfig(1, 1)
    config.bufferCount = 0
    config.label = ""
    let defaults = host.newGpuDirectSurface(namespace, config)
    check defaults.config().bufferCount == DefaultGpuDirectSurfaceBuffers
    check defaults.config().label == "gpu-direct-surface"
    check defaults.closeGpuDirectSurface()

    for bufferCount in [MinGpuDirectSurfaceBuffers, MaxGpuDirectSurfaceBuffers]:
      config = defaultGpuDirectSurfaceConfig(1, 1)
      config.bufferCount = bufferCount
      check host.supportsGpuDirectSurface(config)

    config = defaultGpuDirectSurfaceConfig(8192, 8192)
    config.bufferCount = 2
    check host.supportsGpuDirectSurface(config)
    config.width = 8193
    check not host.supportsGpuDirectSurface(config)
    config = defaultGpuDirectSurfaceConfig(1, 1)
    config.label = repeat('x', maxGpuResourceLabelBytes)
    check host.supportsGpuDirectSurface(config)

    for bufferCount in [MinGpuDirectSurfaceBuffers - 1,
                        MaxGpuDirectSurfaceBuffers + 1]:
      config = defaultGpuDirectSurfaceConfig(1, 1)
      config.bufferCount = bufferCount
      expect ValueError:
        discard host.supportsGpuDirectSurface(config)
    for dimensions in [(0'u32, 1'u32), (1'u32, 0'u32), (0'u32, 0'u32)]:
      config = defaultGpuDirectSurfaceConfig(dimensions[0], dimensions[1])
      expect ValueError:
        discard host.supportsGpuDirectSurface(config)
    config = defaultGpuDirectSurfaceConfig(1, 1)
    config.label = repeat('x', maxGpuResourceLabelBytes + 1)
    expect ValueError:
      discard host.supportsGpuDirectSurface(config)

    host.close()

  test "texture render-target and compute capabilities are enforced independently":
    block textureOnly:
      let context = newContext()
      context.enableDirectPresentation(
        maxBuffers = 2, textures = true, renderTargets = false,
        computeOutput = true
      )
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "matrix-texture", GpuResourceBudget(persistentBytes: 64,
            maxResources: 2)
      )
      var config = defaultGpuDirectSurfaceConfig(2, 2)
      config.bufferCount = 2
      config.acceptComputeOutput = true
      let surface = host.newGpuDirectSurface(namespace, config)
      let texture = host.createGpuTexture(
        namespace,
        textureDescriptor(2, 2, usage = {gtuSampled, gtuStorage})
      )
      let target = host.createGpuRenderTarget(
        namespace, renderTargetDescriptor(2, 2)
      )
      let token = host.beginGpuFrame()
      check surface.queueGpuDirectSurfaceFrame(texture, token)
      expect GpuHostError:
        discard surface.queueGpuDirectSurfaceFrame(target, token)
      host.endGpuFrame(token)
      check surface.collectGpuDirectSurfaceFrame()
      check surface.closeGpuDirectSurface()
      check host.releaseGpuResource(texture)
      check host.releaseGpuResource(target)
      host.close()

    block computeNegotiation:
      let context = newContext()
      context.enableDirectPresentation(maxBuffers = 2, computeOutput = true)
      let host = openGpuHost(context.backend, ghoOwned)
      var config = defaultGpuDisplaySurfaceConfig(2, 2)
      config.bufferCount = 2
      check host.gpuDisplaySurfaceCapabilities(config).direct
      check not host.gpuDisplaySurfaceCapabilities(config).computeOutputDirect
      config.acceptComputeOutput = true
      check host.gpuDisplaySurfaceCapabilities(config).direct
      check host.gpuDisplaySurfaceCapabilities(config).computeOutputDirect
      host.close()

    block renderTargetOnly:
      let context = newContext()
      context.enableDirectPresentation(
        maxBuffers = 2, textures = false, renderTargets = true,
        computeOutput = false
      )
      let host = openGpuHost(context.backend, ghoOwned)
      let namespace = host.createGpuNamespace(
        "matrix-target", GpuResourceBudget(persistentBytes: 64, maxResources: 2)
      )
      var config = defaultGpuDirectSurfaceConfig(2, 2)
      config.bufferCount = 2
      let surface = host.newGpuDirectSurface(namespace, config)
      let texture = host.createGpuTexture(
        namespace, textureDescriptor(2, 2)
      )
      let target = host.createGpuRenderTarget(
        namespace, renderTargetDescriptor(2, 2)
      )
      let token = host.beginGpuFrame()
      check surface.queueGpuDirectSurfaceFrame(target, token)
      expect GpuHostError:
        discard surface.queueGpuDirectSurfaceFrame(texture, token)
      host.endGpuFrame(token)
      check surface.collectGpuDirectSurfaceFrame()
      check surface.closeGpuDirectSurface()
      check host.releaseGpuResource(texture)
      check host.releaseGpuResource(target)
      host.close()

  test "duplicate queue and backpressure failures are atomic and recoverable":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "matrix-backpressure",
      GpuResourceBudget(persistentBytes: 64, maxResources: 3)
    )
    var config = defaultGpuDirectSurfaceConfig(1, 1)
    config.bufferCount = 2
    let surface = host.newGpuDirectSurface(namespace, config)
    var resources: seq[GpuResourceHandle]
    for index in 0 .. 2:
      resources.add host.createGpuRenderTarget(
        namespace, renderTargetDescriptor(1, 1, label = "matrix-" & $index)
      )

    let token = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(resources[0], token)
    expect GpuHostError:
      discard surface.queueGpuDirectSurfaceFrame(resources[0], token)
    check surface.pendingFrameCount == 1
    check surface.retainedFrameCount == 1
    check surface.queueGpuDirectSurfaceFrame(resources[1], token)
    check not surface.queueGpuDirectSurfaceFrame(resources[2], token)
    check surface.pendingFrameCount == 2
    check not host.isGpuResourcePresentationRetained(resources[2])
    host.endGpuFrame(token)

    check surface.collectGpuDirectSurfaceFrame()
    check surface.pendingFrameCount == 0
    check surface.retainedFrameCount == 1
    let next = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(resources[2], next)
    host.endGpuFrame(next)
    check surface.collectGpuDirectSurfaceFrame()
    check surface.closeGpuDirectSurface()
    for resource in resources:
      check host.releaseGpuResource(resource)
    host.close()

  test "close waits for incomplete work and succeeds without an explicit collect":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "matrix-close", GpuResourceBudget(persistentBytes: 16, maxResources: 1)
    )
    var config = defaultGpuDirectSurfaceConfig(2, 2)
    config.bufferCount = 2
    let surface = host.newGpuDirectSurface(namespace, config)
    let target = host.createGpuRenderTarget(
      namespace, renderTargetDescriptor(2, 2)
    )
    let token = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(target, token)
    check not surface.closeGpuDirectSurface()
    check host.isGpuResourcePresentationRetained(target)
    host.endGpuFrame(token)
    check surface.closeGpuDirectSurface()
    check not host.isGpuResourcePresentationRetained(target)
    check not surface.closeGpuDirectSurface()
    check host.releaseGpuResource(target)
    host.close()

  test "multiple leases keep retired frames alive until the last release":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 3)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "matrix-leases", GpuResourceBudget(persistentBytes: 32, maxResources: 2)
    )
    let surface = host.newGpuDirectSurface(
      namespace, defaultGpuDirectSurfaceConfig(2, 2)
    )
    let first = host.createGpuRenderTarget(
      namespace, renderTargetDescriptor(2, 2, label = "lease-first")
    )
    let second = host.createGpuRenderTarget(
      namespace, renderTargetDescriptor(2, 2, label = "lease-second")
    )
    var token = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(first, token)
    host.endGpuFrame(token)
    check surface.collectGpuDirectSurfaceFrame()
    var firstLease = surface.acquireGpuDirectSurfaceFrame().get
    var secondLease = surface.acquireGpuDirectSurfaceFrame().get

    token = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(second, token)
    host.endGpuFrame(token)
    check surface.collectGpuDirectSurfaceFrame()
    check host.isGpuResourcePresentationRetained(first)
    check firstLease.release()
    check host.isGpuResourcePresentationRetained(first)
    check secondLease.release()
    check not host.isGpuResourcePresentationRetained(first)
    check not secondLease.release()
    check host.releaseGpuResource(first)

    check surface.closeGpuDirectSurface()
    check host.releaseGpuResource(second)
    host.close()

  test "device loss invalidates pending frames and outstanding leases safely":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "matrix-device-loss",
      GpuResourceBudget(persistentBytes: 32, maxResources: 2)
    )
    var config = defaultGpuDirectSurfaceConfig(2, 2)
    config.bufferCount = 2
    let surface = host.newGpuDirectSurface(namespace, config)
    let presented = host.createGpuRenderTarget(
      namespace, renderTargetDescriptor(2, 2, label = "loss-presented")
    )
    let pending = host.createGpuRenderTarget(
      namespace, renderTargetDescriptor(2, 2, label = "loss-pending")
    )
    var token = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(presented, token)
    host.endGpuFrame(token)
    check surface.collectGpuDirectSurfaceFrame()
    var lease = surface.acquireGpuDirectSurfaceFrame().get
    token = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(pending, token)
    host.endGpuFrame(token)

    check host.markGpuDeviceLost()
    check surface.isStale
    check not surface.collectGpuDirectSurfaceFrame()
    check not surface.acquireGpuDirectSurfaceFrame().isSome
    check not lease.release()
    check surface.pendingFrameCount == 0
    check surface.retainedFrameCount == 0
    check surface.closeGpuDirectSurface()
    host.close()

  test "bounded frame cycling remains stable across thousands of revisions":
    const FrameCount = 4096
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 3)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "matrix-soak", GpuResourceBudget(persistentBytes: 48, maxResources: 3)
    )
    let surface = host.newGpuDirectSurface(
      namespace, defaultGpuDirectSurfaceConfig(2, 2)
    )
    var resources: seq[GpuResourceHandle]
    for index in 0 .. 2:
      resources.add host.createGpuRenderTarget(
        namespace, renderTargetDescriptor(2, 2, label = "soak-" & $index)
      )

    for frameNumber in 1 .. FrameCount:
      let token = host.beginGpuFrame()
      check surface.queueGpuDirectSurfaceFrame(
        resources[(frameNumber - 1) mod resources.len], token
      )
      host.endGpuFrame(token)
      check surface.collectGpuDirectSurfaceFrame()
      check surface.presentedRevision == uint64(frameNumber)
      check surface.pendingFrameCount == 0
      check surface.retainedFrameCount == 1
      var lease = surface.acquireGpuDirectSurfaceFrame().get
      check lease.revision == uint64(frameNumber)
      check lease.release()

    check surface.closeGpuDirectSurface()
    for resource in resources:
      check host.releaseGpuResource(resource)
    check host.gpuNamespaceUsage(namespace).resourceCount == 0
    host.close()

  test "compositor result matrix never leaks a presentation lease":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "matrix-compositor", GpuResourceBudget(persistentBytes: 16,
          maxResources: 1)
    )
    var config = defaultGpuDirectSurfaceConfig(2, 2)
    config.bufferCount = 2
    let surface = host.newGpuDirectSurface(namespace, config)
    let target = host.createGpuRenderTarget(
      namespace, renderTargetDescriptor(2, 2)
    )
    let emptyCommand = drawGpuDirectSurface(
      NodeId(0), surface, rect(0, 0, 2, 2)
    )
    check emptyCommand.compositeGpuDirectSurface(
      proc(request: GpuDirectCompositeRequest): GpuDirectCompositeStatus =
      discard request
      gdcsPresented
    ) == gdcsNoFrame
    check PaintCommand().compositeGpuDirectSurface(nil) == gdcsUnsupported

    let defaultContext = defaultGpuDirectCompositeContext()
    check defaultContext.targetKind == gdctUnspecified
    check defaultContext.clipBounds.isNone
    check defaultContext.pixelScale == 1.0'f32

    var typedCalls = 0
    let windowCompositor = newGpuDirectCompositor(
      gpuDirectCompositeCapabilities({gdctWindow}),
      proc(request: GpuDirectCompositeRequest): GpuDirectCompositeStatus =
        discard request
        inc typedCalls
        gdcsPresented
    )
    check emptyCommand.compositeGpuDirectSurface(
      GpuDirectCompositeContext(
        targetKind: gdctOffscreen,
        targetBounds: rect(0, 0, 2, 2),
        pixelScale: 1
      ),
      windowCompositor
    ) == gdcsUnsupported
    check typedCalls == 0

    let token = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(target, token)
    host.endGpuFrame(token)
    check surface.collectGpuDirectSurfaceFrame()
    check emptyCommand.compositeGpuDirectSurface(
      GpuDirectCompositeContext(
        targetKind: gdctWindow,
        targetBounds: rect(0, 0, 2, 2),
        pixelScale: 1
      ),
      windowCompositor
    ) == gdcsPresented
    check typedCalls == 1

    let sourceCapabilityCases = [
      gpuDirectCompositeCapabilities(
        {gdctWindow}, sourceProviders = {gpkBgfx}
      ),
      gpuDirectCompositeCapabilities(
        {gdctWindow}, sourceKinds = {grkTexture}
      ),
      gpuDirectCompositeCapabilities(
        {gdctWindow}, sourceFormats = {gtfBgra8}
      ),
      gpuDirectCompositeCapabilities(
        {gdctWindow}, alphaModes = {gcamPremultiplied}
      ),
      gpuDirectCompositeCapabilities(
        {gdctWindow}, maxSourceWidth = 1
      ),
      gpuDirectCompositeCapabilities(
        {gdctWindow}, maxSourceHeight = 1
      )
    ]
    for capabilities in sourceCapabilityCases:
      var rejectedCalls = 0
      let rejectingCompositor = newGpuDirectCompositor(
        capabilities,
        proc(request: GpuDirectCompositeRequest): GpuDirectCompositeStatus =
          discard request
          inc rejectedCalls
          gdcsPresented
      )
      check emptyCommand.compositeGpuDirectSurface(
        GpuDirectCompositeContext(
          targetKind: gdctWindow,
          targetBounds: rect(0, 0, 2, 2),
          pixelScale: 1
        ),
        rejectingCompositor
      ) == gdcsUnsupported
      check rejectedCalls == 0
      check surface.retainedFrameCount == 1

    var sourceAcceptedCalls = 0
    let sourceAccepted = newGpuDirectCompositor(
      gpuDirectCompositeCapabilities(
        {gdctWindow},
        sourceProviders = {gpkCustom},
        sourceKinds = {grkRenderTarget},
        sourceFormats = {gtfRgba8},
        alphaModes = {gcamStraight},
        maxSourceWidth = 2,
        maxSourceHeight = 2
      ),
      proc(request: GpuDirectCompositeRequest): GpuDirectCompositeStatus =
        check request.frame.resource == target
        inc sourceAcceptedCalls
        gdcsPresented
    )
    check emptyCommand.compositeGpuDirectSurface(
      GpuDirectCompositeContext(
        targetKind: gdctWindow,
        targetBounds: rect(0, 0, 2, 2),
        pixelScale: 1
      ),
      sourceAccepted
    ) == gdcsPresented
    check sourceAcceptedCalls == 1
    for expected in [gdcsPresented, gdcsRetry, gdcsUnsupported, gdcsFailed]:
      check emptyCommand.compositeGpuDirectSurface(
        proc(request: GpuDirectCompositeRequest): GpuDirectCompositeStatus =
        check request.frame.resource == target
        expected
      ) == expected
      check surface.retainedFrameCount == 1
    check surface.closeGpuDirectSurface()
    check host.releaseGpuResource(target)
    host.close()

  test "fallback capability matrix rejects arithmetic overflow and missing backend features":
    block formats:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned)
      for format in GpuTextureFormat:
        let config = defaultGpuDisplaySurfaceConfig(2, 2, format)
        check host.gpuDisplaySurfaceCapabilities(config).readbackFallback ==
          (format in {gtfR8, gtfRgba8, gtfBgra8})

      var overflow = defaultGpuDisplaySurfaceConfig(
        0x80000000'u32, 0x80000000'u32
      )
      overflow.maxRasterBytes = high(int)
      check not host.gpuDisplaySurfaceCapabilities(overflow).readbackFallback
      host.close()

    for missingCopy in [false, true]:
      let context = newContext()
      context.copySupported = not missingCopy
      context.readbackSupported = missingCopy
      let host = openGpuHost(context.backend, ghoOwned)
      let config = defaultGpuDisplaySurfaceConfig(2, 2)
      check not host.gpuDisplaySurfaceCapabilities(config).readbackFallback
      host.close()

  test "closed display surfaces and handles reject further work without mutation":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace(
      "matrix-closed", GpuResourceBudget(persistentBytes: 16, maxResources: 1)
    )
    var config = defaultGpuDisplaySurfaceConfig(2, 2)
    config.bufferCount = 2
    let display = host.newGpuDisplaySurface(namespace, config)
    let target = host.createGpuRenderTarget(
      namespace, renderTargetDescriptor(2, 2)
    )
    let ui = initUiRoot()
    let handle = ui.gpuDisplaySurface(display)
    check handle.valid
    check display.closeGpuDisplaySurface()
    check display.isClosed
    check not handle.valid
    check not display.closeGpuDisplaySurface()
    check not display.collectGpuDisplayFrame()
    let token = host.beginGpuFrame()
    check not display.queueGpuDisplayFrame(target, token)
    host.endGpuFrame(token)
    check not host.isGpuResourcePresentationRetained(target)
    check host.releaseGpuResource(target)
    host.close()

  test "UI safety styles and ownership validation hold for both layer placements":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("matrix-ui", standardBudget())
    var config = defaultGpuDisplaySurfaceConfig(2, 2)
    config.bufferCount = 2
    let display = host.newGpuDisplaySurface(namespace, config)
    let ui = initUiRoot()
    let foreignUi = initUiRoot()
    let owner = ui.box(uiStyle([
      decl("width", px(40)), decl("height", px(20))
    ]))
    let foreignOwner = foreignUi.box()
    expect ValueError:
      discard ui.gpuDisplayVisualLayer(foreignOwner, display)
    expect ValueError:
      discard ui.gpuDisplayVisualLayer(NodeHandle(), display)

    for placement in [gdsvUnderlay, gdsvOverlay]:
      let layer = ui.gpuDisplayVisualLayer(
        owner,
        display,
        placement = placement,
        style = uiStyle([
          decl("z-index", number(99)),
          decl("pointer-events", keyword("auto"))
        ])
      )
      var diagnostics: Diagnostics
      let styles = resolveTreeStyles(
        ui.tree, ui.styleSheets(), defaultProperties(), diagnostics
      )
      check not diagnostics.hasErrors
      let style = styles.styles[layer.nodeHandle.id.nodeIndex]
      check style.visual.pointerEvents == peNone
      check style.layout.position == pkAbsolute
      check style.layout.zIndex == (if placement == gdsvUnderlay: -1 else: 1)
      check ui.tree.semanticInfo(layer.nodeHandle.id).hidden

    check display.closeGpuDisplaySurface()
    expect ValueError:
      discard ui.gpuDisplaySurface(display)
    host.close()

gpuSuite "GPU color matrix postprocess":
  test "matrix records and alpha mode submit through one bounded graphics pass":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("color-matrix",
      GpuResourceBudget(persistentBytes: 65536,
        workUnitsPerFrame: 2, maxResources: 12))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let vertex = artifact(gpuColorMatrixVertexSource())
    let fragment = artifact(gpuColorMatrixFragmentSource())
    var wrong = fragment
    inc wrong.sourceHash
    expect ValueError:
      discard host.newGpuColorMatrixMaterial(namespace, vertex, wrong)
    check context.shaderCreates == 0
    let material = host.newGpuColorMatrixMaterial(namespace, vertex, fragment)
    let source = host.createGpuTexture(namespace,
      textureDescriptor(width = 2, height = 1, usage = {gtuSampled}))
    let target = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(2, 1))
    let swapRedBlue = colorMatrixFilter([
      0'f32, 0, 1, 0,
      0'f32, 1, 0, 0,
      1'f32, 0, 0, 0
    ])
    expect GpuHostError:
      discard material.submit(source, target, swapRedBlue)
    let frame = host.beginGpuFrame()
    check material.submit(source, target, swapRedBlue, gcamPremultiplied)
    check context.drawSubmits == 1
    check context.lastGraphicsPass.renderTarget == target
    check context.lastBindings.uniforms.len == 3
    check context.lastBindings.uniforms[0].values == @[
      0'f32, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 0]
    check context.lastBindings.uniforms[1].values == @[
      float32(ord(gcamPremultiplied)), 1, 0, 0]
    check context.lastBindings.textures.len == 1
    check context.lastBindings.textures[0].stage == 0
    expect ValueError:
      discard material.submit(source, source, swapRedBlue)
    expect ValueError:
      discard material.submit(source, target, swapRedBlue,
        opacity = Inf.float32)
    check context.drawSubmits == 1
    host.endGpuFrame(frame)
    let faded = host.beginGpuFrame()
    check material.submit(source, target, nil,
      gcamStraight, opacity = 0.5)
    check context.lastBindings.uniforms[1].values == @[
      float32(ord(gcamStraight)), 0.5, 0, 0]
    host.endGpuFrame(faded)
    material.release()
    doAssert host.releaseGpuResource(source)
    doAssert host.releaseGpuResource(target)
    doAssert host.closeGpuNamespace(namespace)
    host.close()

gpuSuite "GPU channel matrix postprocess":
  test "RGBA rows and offsets transform sampled channels in direct and chained passes":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("channel-matrix",
      GpuResourceBudget(persistentBytes: 65536,
        workUnitsPerFrame: 3, maxResources: 20))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let vertex = artifact(gpuChannelMatrixVertexSource())
    let fragment = artifact(gpuChannelMatrixFragmentSource())
    var wrong = fragment
    inc wrong.sourceHash
    expect ValueError:
      discard host.newGpuChannelMatrixMaterial(namespace, vertex, wrong)
    check context.shaderCreates == 0
    var invalid: array[20, float32]
    invalid[0] = NaN.float32
    expect ValueError:
      discard gpuChannelMatrix(invalid)
    invalid[0] = MaxGpuChannelMatrixCoefficient + 1'f32
    expect ValueError:
      discard gpuChannelMatrix(invalid)
    let matrix = gpuChannelMatrix([
      1'f32, 0, 0, 0.25'f32, 0.1'f32,
      0'f32, 1, 0, 0, 0,
      0'f32, 0, 1, 0, 0,
      0.5'f32, 0, 0, 0.5'f32, 0
    ])
    let material = host.newGpuChannelMatrixMaterial(namespace,
      vertex, fragment)
    let source = host.createGpuTexture(namespace,
      textureDescriptor(width = 2, height = 2, usage = {gtuSampled}))
    let destination = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(2, 2))
    let wrongSize = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(3, 2))
    let scratch = [host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(2, 2)), host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(2, 2)), host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(2, 2))]
    expect ValueError:
      discard host.newGpuFilterChain(namespace,
        [channelMatrixStage(matrix)])
    let chain = host.newGpuFilterChain(namespace,
      [channelMatrixStage(matrix)], channelMatrix = material)
    expect ValueError:
      discard material.submit(source, source, matrix)
    expect ValueError:
      discard material.submit(source, wrongSize, matrix)
    expect GpuHostError:
      discard material.submit(source, destination, matrix)
    let frame = host.beginGpuFrame()
    check material.submit(source, destination, matrix,
      gcamPremultiplied)
    check context.lastBindings.uniforms[0].values == @[
      1'f32, 0, 0, 0.25'f32,
      0'f32, 1, 0, 0,
      0'f32, 0, 1, 0,
      0.5'f32, 0, 0, 0.5'f32]
    check context.lastBindings.uniforms[1].values == @[
      0.1'f32, 0, 0, 0]
    check context.lastBindings.uniforms[2].values[0] ==
      float32(ord(gcamPremultiplied))
    check chain.submit(source, destination, scratch)
    check context.lastBindings.uniforms[2].values[0] ==
      float32(ord(gcamStraight))
    check context.drawSubmits == 2
    host.endGpuFrame(frame)
    material.release()
    for handle in [source, destination, wrongSize,
        scratch[0], scratch[1], scratch[2]]:
      doAssert host.releaseGpuResource(handle)
    doAssert host.closeGpuNamespace(namespace)
    host.close()

gpuSuite "GPU alpha mask postprocess":
  test "mask alpha multiplies coverage with ordered source and mask bindings":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("alpha-mask",
      GpuResourceBudget(persistentBytes: 65536,
        workUnitsPerFrame: 5, maxResources: 21))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let vertex = artifact(gpuAlphaMaskVertexSource())
    let fragment = artifact(gpuAlphaMaskFragmentSource())
    var wrong = fragment
    inc wrong.sourceHash
    expect ValueError:
      discard host.newGpuAlphaMaskMaterial(namespace, vertex, wrong)
    expect ValueError:
      discard host.newGpuAlphaMaskMaterial(namespace, vertex, fragment,
        maskFilter = gsfAnisotropic)
    check context.shaderCreates == 0
    let material = host.newGpuAlphaMaskMaterial(namespace, vertex, fragment)
    let source = host.createGpuTexture(namespace,
      textureDescriptor(width = 2, height = 2, usage = {gtuSampled}))
    let mask = host.createGpuTexture(namespace,
      textureDescriptor(width = 2, height = 2, usage = {gtuSampled}))
    let wrongSize = host.createGpuTexture(namespace,
      textureDescriptor(width = 3, height = 2, usage = {gtuSampled}))
    let output = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(2, 2))
    expect GpuHostError:
      discard material.submit(source, mask, output)
    let frame = host.beginGpuFrame()
    expect ValueError:
      discard material.submit(source, mask, source)
    expect ValueError:
      discard material.submit(source, wrongSize, output)
    let placement = gpuAlphaMaskPlacement(-1, 0, 3, 2)
    check not GpuAlphaMaskPlacement().isMaskPlaced
    check placement.isMaskPlaced
    expect ValueError:
      discard gpuAlphaMaskPlacement(0, 0, 0, 2)
    expect ValueError:
      discard gpuAlphaMaskPlacement(0, 0, 2, 0)
    let crop = gpuAlphaMaskCrop(0, 0, 2, 2)
    expect ValueError:
      discard gpuAlphaMaskCrop(0, 0, 0, 2)
    expect ValueError:
      discard material.submit(source, mask, output,
        maskCrop = gpuAlphaMaskCrop(1, 1, 2, 2))
    for invalid in [NaN.float32, Inf.float32, NegInf.float32,
        -0.1'f32, 1.1'f32]:
      expect ValueError:
        discard material.submit(source, mask, output,
          maskStrength = invalid)
      expect ValueError:
        discard alphaMaskStage(mask, maskStrength = invalid)
    check context.drawSubmits == 0
    check material.submit(source, mask, output)
    check context.drawSubmits == 1
    check context.lastGraphicsPass.renderTarget == output
    check context.lastBindings.uniforms[0].values == @[
      float32(ord(gcamStraight)), 0, 1, 0]
    check context.lastBindings.uniforms[3].values == @[
      0'f32, 0'f32, 1'f32, 1'f32]
    check context.lastBindings.textures.len == 2
    check context.lastBindings.textures[0].stage == 0
    check context.lastBindings.textures[0].texture.backendResourceIdValue() != 0
    check context.lastBindings.textures[1].texture.backendResourceIdValue() != 0
    check context.lastBindings.textures[0].texture.backendResourceIdValue() !=
      context.lastBindings.textures[1].texture.backendResourceIdValue()
    check context.lastBindings.textures[1].stage == 1
    check material.submit(source, source, output,
      maskMode = gmmLuminance)
    check context.drawSubmits == 2
    check context.lastBindings.uniforms[0].values == @[
      float32(ord(gcamStraight)), 0, 1, 1]
    check material.submit(source, mask, output, invertMask = true,
      maskStrength = 0.5'f32, maskMode = gmmLuminance,
      maskAlphaMode = gcamPremultiplied)
    check context.lastBindings.uniforms[0].values == @[
      float32(ord(gcamStraight)), 1, 0.5'f32, 2]
    check material.submit(source, mask, output, maskStrength = 0'f32,
      maskMode = gmmLuminance, maskAlphaMode = gcamOpaque)
    check context.lastBindings.uniforms[0].values == @[
      float32(ord(gcamStraight)), 0, 0, 3]
    check material.submit(source, wrongSize, output,
      maskPlacement = placement, maskCrop = crop)
    check context.lastBindings.uniforms[3].values == @[
      -0.5'f32, 0'f32, 1.5'f32, 1'f32]
    check context.lastBindings.uniforms[2].values == @[
      0'f32, 0'f32, 2'f32 / 3'f32, 1'f32]
    check context.lastBindings.uniforms[4].values == @[
      1'f32 / 6'f32, 0.25'f32, 0.5'f32, 0.75'f32]
    check context.drawSubmits == 5
    host.endGpuFrame(frame)
    material.release()
    let linear = host.newGpuAlphaMaskMaterial(namespace, vertex, fragment,
      maskFilter = gsfLinear)
    check context.lastSampler.minFilter == gsfLinear
    check context.lastSampler.magFilter == gsfLinear
    linear.release()
    for handle in [source, mask, wrongSize, output]:
      doAssert host.releaseGpuResource(handle)
    doAssert host.closeGpuNamespace(namespace)
    host.close()

gpuSuite "GPU source-over composition":
  test "two inputs use separate alpha modes and reject target feedback":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("composite",
      GpuResourceBudget(persistentBytes: 65536,
        workUnitsPerFrame: 26, maxResources: 25))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let vertex = artifact(gpuCompositeVertexSource())
    let fragment = artifact(gpuCompositeFragmentSource())
    var wrong = fragment
    inc wrong.sourceHash
    expect ValueError:
      discard host.newGpuCompositeMaterial(namespace, vertex, wrong)
    expect ValueError:
      discard host.newGpuCompositeMaterial(namespace, vertex, fragment,
        foregroundFilter = gsfAnisotropic)
    check context.shaderCreates == 0
    let material = host.newGpuCompositeMaterial(namespace, vertex, fragment)
    let backdrop = host.createGpuTexture(namespace,
      textureDescriptor(width = 2, height = 2, usage = {gtuSampled}))
    let foreground = host.createGpuTexture(namespace,
      textureDescriptor(width = 2, height = 2, usage = {gtuSampled}))
    let wrongSize = host.createGpuTexture(namespace,
      textureDescriptor(width = 3, height = 2, usage = {gtuSampled}))
    let output = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(2, 2))
    let scratch = [host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(2, 2)), host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(2, 2)), host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(2, 2))]
    expect GpuHostError:
      discard material.submit(backdrop, foreground, output)
    expect ValueError:
      discard host.newGpuFilterChain(namespace,
        [compositeStage(foreground)])
    let chain = host.newGpuFilterChain(namespace,
      [compositeStage(foreground, gcamPremultiplied, gcbmMultiply)],
      composite = material)
    let overlayChain = host.newGpuFilterChain(namespace,
      [compositeStage(foreground, blendMode = gcbmOverlay)],
      composite = material)
    let softLightChain = host.newGpuFilterChain(namespace,
      [compositeStage(foreground, blendMode = gcbmSoftLight)],
      composite = material)
    let hueChain = host.newGpuFilterChain(namespace,
      [compositeStage(foreground, blendMode = gcbmHue)],
      composite = material)
    let plusLighterChain = host.newGpuFilterChain(namespace,
      [compositeStage(foreground, blendMode = gcbmPlusLighter)],
      composite = material)
    let fadedChain = host.newGpuFilterChain(namespace,
      [compositeStage(foreground, blendMode = gcbmScreen,
        foregroundOpacity = 0.5'f32)], composite = material)
    let placement = gpuCompositePlacement(-1, 0, 3, 2)
    let placedChain = host.newGpuFilterChain(namespace,
      [compositeStage(wrongSize, foregroundPlacement = placement)],
      composite = material)
    check not GpuCompositePlacement().isPlaced
    check placement.isPlaced
    expect ValueError:
      discard gpuCompositePlacement(0, 0, 0, 2)
    expect ValueError:
      discard gpuCompositePlacement(0, 0, 2, 0)
    let crop = gpuCompositeCrop(0, 0, 2, 2)
    expect ValueError:
      discard gpuCompositeCrop(0, 0, 2, 0)
    for invalid in [NaN.float32, Inf.float32, NegInf.float32,
        -0.1'f32, 1.1'f32]:
      expect ValueError:
        discard compositeStage(foreground, foregroundOpacity = invalid)
    let invalidChain = host.newGpuFilterChain(namespace,
      [compositeStage(output)], composite = material)
    let frame = host.beginGpuFrame()
    expect ValueError:
      discard material.submit(backdrop, foreground, backdrop)
    expect ValueError:
      discard material.submit(backdrop, wrongSize, output)
    expect ValueError:
      discard material.submit(backdrop, foreground, output,
        foregroundCrop = gpuCompositeCrop(1, 1, 2, 2))
    expect ValueError:
      discard invalidChain.submit(backdrop, output, scratch)
    for invalid in [NaN.float32, Inf.float32, NegInf.float32,
        -0.1'f32, 1.1'f32]:
      expect ValueError:
        discard material.submit(backdrop, foreground, output,
          foregroundOpacity = invalid)
    check context.drawSubmits == 0
    check material.submit(backdrop, foreground, output,
      gcamOpaque, gcamStraight)
    check context.lastBindings.uniforms[0].values == @[
      float32(ord(gcamOpaque)), float32(ord(gcamStraight)), 0, 1]
    check context.lastBindings.uniforms[3].values == @[
      0'f32, 0'f32, 1'f32, 1'f32]
    check context.lastBindings.textures.len == 2
    check context.lastBindings.textures[0].stage == 0
    check context.lastBindings.textures[1].stage == 1
    check material.submit(backdrop, foreground, output,
      blendMode = gcbmMultiply)
    check context.lastBindings.uniforms[0].values == @[
      float32(ord(gcamStraight)), float32(ord(gcamStraight)), 1, 1]
    check material.submit(backdrop, foreground, output,
      blendMode = gcbmScreen)
    check context.lastBindings.uniforms[0].values == @[
      float32(ord(gcamStraight)), float32(ord(gcamStraight)), 2, 1]
    for mode in [gcbmOverlay, gcbmDarken, gcbmLighten,
        gcbmDifference, gcbmExclusion, gcbmColorDodge,
        gcbmColorBurn, gcbmHardLight, gcbmSoftLight,
        gcbmHue, gcbmSaturation, gcbmColor, gcbmLuminosity,
        gcbmPlusLighter]:
      check material.submit(backdrop, foreground, output, blendMode = mode)
      check context.lastBindings.uniforms[0].values == @[
        float32(ord(gcamStraight)), float32(ord(gcamStraight)),
        float32(ord(mode)), 1]
    check material.submit(backdrop, foreground, output,
      foregroundOpacity = 0'f32)
    check context.lastBindings.uniforms[0].values == @[
      float32(ord(gcamStraight)), float32(ord(gcamStraight)), 0, 0]
    check chain.submit(backdrop, output, scratch)
    check context.lastBindings.uniforms[0].values == @[
      float32(ord(gcamStraight)), float32(ord(gcamPremultiplied)), 1, 1]
    check overlayChain.submit(backdrop, output, scratch)
    check context.lastBindings.uniforms[0].values == @[
      float32(ord(gcamStraight)), float32(ord(gcamStraight)), 3, 1]
    check softLightChain.submit(backdrop, output, scratch)
    check context.lastBindings.uniforms[0].values == @[
      float32(ord(gcamStraight)), float32(ord(gcamStraight)), 11, 1]
    check hueChain.submit(backdrop, output, scratch)
    check context.lastBindings.uniforms[0].values == @[
      float32(ord(gcamStraight)), float32(ord(gcamStraight)), 12, 1]
    check plusLighterChain.submit(backdrop, output, scratch)
    check context.lastBindings.uniforms[0].values == @[
      float32(ord(gcamStraight)), float32(ord(gcamStraight)), 16, 1]
    check fadedChain.submit(backdrop, output, scratch)
    check context.lastBindings.uniforms[0].values == @[
      float32(ord(gcamStraight)), float32(ord(gcamStraight)), 2, 0.5'f32]
    check material.submit(backdrop, wrongSize, output,
      foregroundPlacement = placement, foregroundCrop = crop)
    check context.lastBindings.uniforms[3].values == @[
      -0.5'f32, 0'f32, 1.5'f32, 1'f32]
    check context.lastBindings.uniforms[2].values == @[
      0'f32, 0'f32, 2'f32 / 3'f32, 1'f32]
    check context.lastBindings.uniforms[4].values == @[
      1'f32 / 6'f32, 0.25'f32, 0.5'f32, 0.75'f32]
    check placedChain.submit(backdrop, output, scratch)
    check context.lastBindings.uniforms[3].values == @[
      -0.5'f32, 0'f32, 1.5'f32, 1'f32]
    check context.drawSubmits == 26
    host.endGpuFrame(frame)
    material.release()
    let linear = host.newGpuCompositeMaterial(namespace, vertex, fragment,
      foregroundFilter = gsfLinear)
    check context.lastSampler.minFilter == gsfLinear
    check context.lastSampler.magFilter == gsfLinear
    linear.release()
    for handle in [backdrop, foreground, wrongSize, output,
        scratch[0], scratch[1], scratch[2]]:
      doAssert host.releaseGpuResource(handle)
    doAssert host.closeGpuNamespace(namespace)
    host.close()

gpuSuite "GPU displacement postprocess":
  test "map channels displace sampled pixels with bounded work and chain ownership":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("displacement",
      GpuResourceBudget(persistentBytes: 65536,
        workUnitsPerFrame: 3, maxResources: 20))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let vertex = artifact(gpuDisplacementVertexSource())
    let fragment = artifact(gpuDisplacementFragmentSource())
    var wrong = fragment
    inc wrong.sourceHash
    expect ValueError:
      discard host.newGpuDisplacementMaterial(namespace, vertex, wrong)
    expect ValueError:
      discard host.newGpuDisplacementMaterial(namespace, vertex, fragment,
        mapFilter = gsfAnisotropic)
    check context.shaderCreates == 0
    let material = host.newGpuDisplacementMaterial(namespace, vertex, fragment,
      sourceFilter = gsfLinear, mapFilter = gsfLinear)
    check context.lastSampler.minFilter == gsfLinear
    let source = host.createGpuTexture(namespace,
      textureDescriptor(width = 4, height = 3, usage = {gtuSampled}))
    let displacementMap = host.createGpuTexture(namespace,
      textureDescriptor(width = 4, height = 3, usage = {gtuSampled}))
    let wrongSize = host.createGpuTexture(namespace,
      textureDescriptor(width = 2, height = 3, usage = {gtuSampled}))
    let output = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(4, 3))
    let scratch = [host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(4, 3)), host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(4, 3)), host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(4, 3))]
    expect ValueError:
      discard displacementStage(displacementMap, NaN.float32, 0'f32)
    expect ValueError:
      discard displacementStage(displacementMap,
        MaxGpuDisplacementPixels + 1'f32, 0'f32)
    expect GpuHostError:
      discard material.submit(source, displacementMap, output, 1'f32, 0'f32)
    expect ValueError:
      discard host.newGpuFilterChain(namespace,
        [displacementStage(displacementMap, 1'f32, 0'f32)])
    let chain = host.newGpuFilterChain(namespace,
      [displacementStage(displacementMap, 1'f32, -1'f32)],
      displacement = material)
    let aliasChain = host.newGpuFilterChain(namespace,
      [displacementStage(output, 1'f32, 0'f32)],
      displacement = material)
    let wrongSizeChain = host.newGpuFilterChain(namespace,
      [displacementStage(wrongSize, 1'f32, 0'f32)],
      displacement = material)
    let frame = host.beginGpuFrame()
    expect ValueError:
      discard material.submit(source, wrongSize, output, 1'f32, 0'f32)
    expect ValueError:
      discard material.submit(source, displacementMap, source,
        1'f32, 0'f32)
    expect ValueError:
      discard material.submit(source, displacementMap, output,
        Inf.float32, 0'f32)
    expect ValueError:
      discard aliasChain.submit(source, output, scratch)
    expect ValueError:
      discard wrongSizeChain.submit(source, output, scratch)
    check context.drawSubmits == 0
    check material.submit(source, displacementMap, output,
      1'f32, -1'f32, gcamPremultiplied)
    check context.lastBindings.uniforms[0].values == @[
      0.25'f32, -1'f32 / 3'f32,
      float32(ord(gcamPremultiplied)), 0'f32]
    check context.lastBindings.textures.len == 2
    check context.lastBindings.textures[0].stage == 0
    check context.lastBindings.textures[1].stage == 1
    check chain.submit(source, output, scratch)
    check context.lastBindings.uniforms[0].values == @[
      0.25'f32, -1'f32 / 3'f32,
      float32(ord(gcamStraight)), 0'f32]
    check context.drawSubmits == 2
    host.endGpuFrame(frame)
    material.release()
    for handle in [source, displacementMap, wrongSize, output,
        scratch[0], scratch[1], scratch[2]]:
      doAssert host.releaseGpuResource(handle)
    doAssert host.closeGpuNamespace(namespace)
    host.close()

gpuSuite "GPU convolution postprocess":
  test "bounded kernels submit one premultiplied pass and chain in order":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("convolution",
      GpuResourceBudget(persistentBytes: 65536,
        workUnitsPerFrame: 3, maxResources: 20))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let vertex = artifact(gpuConvolutionVertexSource())
    let fragment = artifact(gpuConvolutionFragmentSource())
    var wrong = fragment
    inc wrong.sourceHash
    expect ValueError:
      discard host.newGpuConvolutionMaterial(namespace, vertex, wrong)
    check context.shaderCreates == 0
    expect ValueError:
      discard gpuConvolutionKernel([float32(Inf), 0, 0, 0, 1, 0, 0, 0, 0])
    expect ValueError:
      discard gpuConvolutionKernel([17'f32, 0, 0, 0, 1, 0, 0, 0, 0])
    let material = host.newGpuConvolutionMaterial(namespace, vertex, fragment)
    let source = host.createGpuTexture(namespace,
      textureDescriptor(width = 3, height = 3, usage = {gtuSampled}))
    let destination = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(3, 3))
    let scratch = [host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(3, 3)), host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(3, 3)), host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(3, 3))]
    let wrongSize = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(2, 3))
    let topNeighbor = gpuConvolutionKernel([
      0'f32, 1, 0, 0, 0, 0, 0, 0, 0])
    expect ValueError:
      discard host.newGpuFilterChain(namespace,
        [convolutionStage(topNeighbor)])
    let chain = host.newGpuFilterChain(namespace,
      [convolutionStage(identityGpuConvolutionKernel()),
        convolutionStage(topNeighbor, preserveAlpha = false)],
      convolution = material)
    check chain.requiredWorkUnits() == 2
    expect GpuHostError:
      discard material.submit(source, destination, topNeighbor)
    let frame = host.beginGpuFrame()
    expect ValueError:
      discard material.submit(source, source, topNeighbor)
    expect ValueError:
      discard material.submit(source, wrongSize, topNeighbor)
    check material.submit(source, destination, topNeighbor)
    check context.drawSubmits == 1
    check context.lastBindings.uniforms[0].values == @[
      0'f32, 1, 0, 0,
      0'f32, 0, 0, 0,
      0'f32, 0, 0, 0]
    check context.lastBindings.uniforms[1].values == @[
      1'f32 / 3, 1'f32 / 3, float32(ord(gcamStraight)), 1'f32]
    check chain.submit(source, destination, scratch)
    check context.drawSubmits == 3
    check context.lastBindings.uniforms[1].values == @[
      1'f32 / 3, 1'f32 / 3, float32(ord(gcamPremultiplied)), 0'f32]
    expect GpuHostError:
      discard material.submit(source, destination, topNeighbor)
    check context.drawSubmits == 3
    host.endGpuFrame(frame)
    material.release()
    for handle in [source, destination, wrongSize,
        scratch[0], scratch[1], scratch[2]]:
      doAssert host.releaseGpuResource(handle)
    doAssert host.closeGpuNamespace(namespace)
    host.close()

gpuSuite "GPU morphology postprocess":
  test "dilation and erosion use bounded premultiplied two-pass draws":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("morphology",
      GpuResourceBudget(persistentBytes: 65536,
        workUnitsPerFrame: 6, maxResources: 20))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let vertex = artifact(gpuMorphologyVertexSource())
    let fragment = artifact(gpuMorphologyFragmentSource())
    var wrong = fragment
    inc wrong.sourceHash
    expect ValueError:
      discard host.newGpuMorphologyMaterial(namespace, vertex, wrong)
    check context.shaderCreates == 0
    let material = host.newGpuMorphologyMaterial(namespace, vertex, fragment)
    let source = host.createGpuTexture(namespace,
      textureDescriptor(width = 5, height = 5, usage = {gtuSampled}))
    let destination = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(5, 5))
    let scratch = [host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(5, 5)), host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(5, 5)), host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(5, 5))]
    let wrongSize = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(3, 5))
    expect ValueError:
      discard material.submit(source, scratch[0], destination,
        radius = -1)
    expect ValueError:
      discard morphologyStage(gmmErode, MaxGpuMorphologyRadius + 1)
    expect ValueError:
      discard material.submit(source, wrongSize, destination)
    expect ValueError:
      discard material.submit(source, scratch[0], scratch[0])
    expect ValueError:
      discard host.newGpuFilterChain(namespace,
        [morphologyStage(gmmDilate)])
    let chain = host.newGpuFilterChain(namespace,
      [morphologyStage(gmmErode), morphologyStage(gmmDilate)],
      morphology = material)
    check chain.requiredWorkUnits() == 4
    expect GpuHostError:
      discard material.submit(source, scratch[0], destination)
    let frame = host.beginGpuFrame()
    check material.submit(source, scratch[0], destination,
      gcamStraight, gmmErode, 1)
    check context.drawSubmits == 2
    check context.lastBindings.uniforms[0].values == @[
      0'f32, 0.2'f32, float32(ord(gcamPremultiplied)), -1'f32]
    check chain.submit(source, destination, scratch)
    check context.drawSubmits == 6
    check context.lastBindings.uniforms[0].values == @[
      0'f32, 0.2'f32, float32(ord(gcamPremultiplied)), 1'f32]
    expect GpuHostError:
      discard material.submit(source, scratch[0], destination)
    check context.drawSubmits == 6
    host.endGpuFrame(frame)
    material.release()
    for handle in [source, destination, wrongSize,
        scratch[0], scratch[1], scratch[2]]:
      doAssert host.releaseGpuResource(handle)
    doAssert host.closeGpuNamespace(namespace)
    host.close()

gpuSuite "GPU Gaussian blur postprocess":
  test "two ordered passes convert straight alpha and reject feedback":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("gaussian-blur",
      GpuResourceBudget(persistentBytes: 65536,
        workUnitsPerFrame: 3, maxResources: 12))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let vertex = artifact(gpuGaussianBlurVertexSource())
    let fragment = artifact(gpuGaussianBlurFragmentSource())
    var wrong = fragment
    inc wrong.sourceHash
    expect ValueError:
      discard host.newGpuGaussianBlurMaterial(namespace, vertex, wrong)
    check context.shaderCreates == 0
    let material = host.newGpuGaussianBlurMaterial(namespace, vertex, fragment)
    let source = host.createGpuTexture(namespace,
      textureDescriptor(width = 5, height = 5, usage = {gtuSampled}))
    let scratch = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(5, 5))
    let output = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(5, 5))
    expect ValueError:
      discard material.submit(source, scratch, output, radius = -1)
    expect ValueError:
      discard material.submit(source, scratch, output, radius = 17)
    expect ValueError:
      discard material.submit(source, scratch, scratch)
    expect GpuHostError:
      discard material.submit(source, scratch, output)
    let frame = host.beginGpuFrame()
    check material.submit(source, scratch, output)
    check context.drawSubmits == 2
    expect GpuHostError:
      discard material.submit(source, scratch, output)
    check context.drawSubmits == 2
    check host.gpuNamespaceUsage(namespace).workUnits == 2
    check context.lastGraphicsPass.renderTarget == output
    check context.lastBindings.textures[0].texture.backendResourceIdValue() != 0
    check context.lastBindings.uniforms[0].values == @[
      0'f32, 0.2'f32, float32(ord(gcamPremultiplied)), 2'f32]
    check context.lastBindings.uniforms[1].values == @[
      0.375'f32, 0.25, 0.0625, 0,
      0'f32, 0, 0, 0, 0, 0, 0, 0,
      0'f32, 0, 0, 0, 0, 0, 0, 0]
    expect ValueError:
      discard material.submit(output, source, scratch)
    check context.drawSubmits == 2
    host.endGpuFrame(frame)
    let narrowFrame = host.beginGpuFrame()
    check material.submit(source, scratch, output, radius = 0)
    check context.lastBindings.uniforms[1].values == @[
      1'f32, 0, 0, 0, 0, 0, 0, 0,
      0'f32, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    host.endGpuFrame(narrowFrame)
    let wideFrame = host.beginGpuFrame()
    check material.submit(source, scratch, output, radius = 4)
    check context.lastBindings.uniforms[0].values[3] == 4'f32
    check context.lastBindings.uniforms[1].values == @[
      0.2734375'f32, 0.21875, 0.109375, 0.03125,
      0.00390625'f32, 0, 0, 0, 0, 0, 0, 0,
      0'f32, 0, 0, 0, 0, 0, 0, 0]
    host.endGpuFrame(wideFrame)
    let widerFrame = host.beginGpuFrame()
    check material.submit(source, scratch, output, radius = 8)
    check context.lastBindings.uniforms[0].values[3] == 8'f32
    let wideWeights = context.lastBindings.uniforms[1].values
    check abs(wideWeights[0] - 12870'f32 / 65536) < 0.000001
    check wideWeights[8] == 1'f32 / 65536
    var total = wideWeights[0]
    for index in 1 .. 8:
      total += 2 * wideWeights[index]
    check abs(total - 1) < 0.000001
    host.endGpuFrame(widerFrame)
    let widestFrame = host.beginGpuFrame()
    check material.submit(source, scratch, output, radius = 16)
    check context.lastBindings.uniforms[0].values[3] == 16'f32
    let widestWeights = context.lastBindings.uniforms[1].values
    check widestWeights.len == 20
    check abs(widestWeights[0] - 601080390'f32 / 4294967296'f32) < 0.000001
    check widestWeights[16] == 1'f32 / 4294967296'f32
    total = widestWeights[0]
    for index in 1 .. 16:
      total += 2 * widestWeights[index]
    check abs(total - 1) < 0.000001
    host.endGpuFrame(widestFrame)
    material.release()
    doAssert host.releaseGpuResource(source)
    doAssert host.releaseGpuResource(scratch)
    doAssert host.releaseGpuResource(output)
    doAssert host.closeGpuNamespace(namespace)
    host.close()

gpuSuite "GPU drop shadow postprocess":
  test "shadow submits blur and composition with bounded inputs":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("drop-shadow",
      GpuResourceBudget(persistentBytes: 65536,
        workUnitsPerFrame: 4, maxResources: 24))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let blurVertex = artifact(gpuGaussianBlurVertexSource())
    let blurFragment = artifact(gpuGaussianBlurFragmentSource())
    let shadowVertex = artifact(gpuDropShadowVertexSource())
    let shadowFragment = artifact(gpuDropShadowFragmentSource())
    var wrong = shadowFragment
    inc wrong.sourceHash
    expect ValueError:
      discard host.newGpuDropShadowMaterial(namespace,
        blurVertex, blurFragment, shadowVertex, wrong)
    check context.shaderCreates == 0
    let material = host.newGpuDropShadowMaterial(namespace,
      blurVertex, blurFragment, shadowVertex, shadowFragment)
    let source = host.createGpuTexture(namespace,
      textureDescriptor(width = 5, height = 5, usage = {gtuSampled}))
    let scratch = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(5, 5))
    let blurred = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(5, 5))
    let output = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(5, 5))
    expect ValueError:
      discard material.submit(source, scratch, blurred, blurred,
        1, 0, rgb(0, 0, 1))
    expect ValueError:
      discard material.submit(source, scratch, blurred, output,
        Inf.float32, 0, rgb(0, 0, 1))
    expect ValueError:
      discard material.submit(source, scratch, blurred, output,
        1, 0, rgb(0, 0, 1), blurRadius = 17)
    expect GpuHostError:
      discard material.submit(source, scratch, blurred, output,
        1, 0, rgb(0, 0, 1))
    let frame = host.beginGpuFrame()
    check material.submit(source, scratch, blurred, output,
      1, 0, rgb(0, 0, 1))
    check context.drawSubmits == 3
    expect GpuHostError:
      discard material.submit(source, scratch, blurred, output,
        1, 0, rgb(0, 0, 1))
    check context.drawSubmits == 3
    check host.gpuNamespaceUsage(namespace).workUnits == 3
    check context.lastGraphicsPass.renderTarget == output
    check context.lastBindings.textures.len == 2
    check context.lastBindings.uniforms[0].values == @[
      0.2'f32, 0'f32, float32(ord(gcamStraight)), 0'f32]
    check context.lastBindings.uniforms[1].values == @[
      0'f32, 0, 1, 1]
    host.endGpuFrame(frame)
    material.release()
    for handle in [source, scratch, blurred, output]:
      doAssert host.releaseGpuResource(handle)
    doAssert host.closeGpuNamespace(namespace)
    host.close()

gpuSuite "GPU filter chain":
  test "ordered matrix blur and shadow stages reuse bounded scratch targets":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("filter-chain",
      GpuResourceBudget(persistentBytes: 262144,
        workUnitsPerFrame: 6, maxResources: 64))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let matrix = host.newGpuColorMatrixMaterial(namespace,
      artifact(gpuColorMatrixVertexSource()),
      artifact(gpuColorMatrixFragmentSource()))
    let blur = host.newGpuGaussianBlurMaterial(namespace,
      artifact(gpuGaussianBlurVertexSource()),
      artifact(gpuGaussianBlurFragmentSource()))
    let shadow = host.newGpuDropShadowMaterial(namespace,
      artifact(gpuGaussianBlurVertexSource()),
      artifact(gpuGaussianBlurFragmentSource()),
      artifact(gpuDropShadowVertexSource()),
      artifact(gpuDropShadowFragmentSource()))
    let alphaMask = host.newGpuAlphaMaskMaterial(namespace,
      artifact(gpuAlphaMaskVertexSource()),
      artifact(gpuAlphaMaskFragmentSource()))
    let swapRedBlue = colorMatrixFilter([
      0'f32, 0, 1, 0,
      0'f32, 1, 0, 0,
      1'f32, 0, 0, 0
    ])
    expect ValueError:
      discard host.newGpuFilterChain(namespace,
        [gaussianBlurStage()], colorMatrix = matrix)
    expect ValueError:
      discard gaussianBlurStage(17)
    expect ValueError:
      discard dropShadowStage(1, 0, rgb(0, 0, 1), blurRadius = 17)
    expect ValueError:
      discard opacityStage(-0.1)
    expect ValueError:
      discard opacityStage(NaN.float32)
    expect ValueError:
      discard dropShadowStage(1, 0, rgb(0, 0, 1), blurRadius = -1)
    let chain = host.newGpuFilterChain(namespace,
      [colorMatrixStage(swapRedBlue), gaussianBlurStage(),
        dropShadowStage(1, 0, rgb(0, 0, 1))],
      colorMatrix = matrix, gaussianBlur = blur, dropShadow = shadow)
    check chain.stageCount() == 3
    check chain.requiredWorkUnits() == 6
    let source = host.createGpuTexture(namespace,
      textureDescriptor(width = 5, height = 5, usage = {gtuSampled}))
    let mask = host.createGpuTexture(namespace,
      textureDescriptor(width = 5, height = 5, usage = {gtuSampled}))
    let smallerMask = host.createGpuTexture(namespace,
      textureDescriptor(width = 2, height = 2, usage = {gtuSampled}))
    proc target(): GpuResourceHandle =
      host.createGpuRenderTarget(namespace, renderTargetDescriptor(5, 5))
    let scratch = [target(), target(), target()]
    let output = target()
    expect GpuHostError:
      discard chain.submit(source, output, scratch)
    let frame = host.beginGpuFrame()
    expect ValueError:
      discard chain.submit(source, output,
        [scratch[0], output, scratch[2]])
    check chain.submit(source, output, scratch)
    check context.drawSubmits == 6
    check context.lastGraphicsPass.renderTarget == output
    check context.lastBindings.uniforms[0].values == @[
      0.2'f32, 0'f32, float32(ord(gcamPremultiplied)), 0'f32]
    host.endGpuFrame(frame)
    let budgetFrame = host.beginGpuFrame()
    check matrix.submit(source, output, nil)
    let drawsBeforeBudget = context.drawSubmits
    expect GpuHostError:
      discard chain.submit(source, output, scratch)
    check context.drawSubmits == drawsBeforeBudget
    check host.gpuNamespaceUsage(namespace).workUnits == 1
    host.endGpuFrame(budgetFrame)
    let wideChain = host.newGpuFilterChain(namespace,
      [gaussianBlurStage(8)], gaussianBlur = blur)
    let wideFrame = host.beginGpuFrame()
    check wideChain.submit(source, output, scratch)
    check context.lastBindings.uniforms[0].values[3] == 8'f32
    check context.lastBindings.uniforms[1].values[8] == 1'f32 / 65536
    host.endGpuFrame(wideFrame)
    expect ValueError:
      discard host.newGpuFilterChain(namespace,
        [alphaMaskStage(mask)])
    expect ValueError:
      discard host.newGpuFilterChain(namespace,
        [alphaMaskStage(GpuResourceHandle())], alphaMask = alphaMask)
    let badMaskChain = host.newGpuFilterChain(namespace,
      [alphaMaskStage(output)], alphaMask = alphaMask)
    let maskChain = host.newGpuFilterChain(namespace,
      [colorMatrixStage(swapRedBlue), alphaMaskStage(mask)],
      colorMatrix = matrix, alphaMask = alphaMask)
    let invertedMaskChain = host.newGpuFilterChain(namespace,
      [alphaMaskStage(mask, invertMask = true,
        maskStrength = 0.5'f32)], alphaMask = alphaMask)
    let mismatchedMaskChain = host.newGpuFilterChain(namespace,
      [alphaMaskStage(smallerMask)], alphaMask = alphaMask)
    let placedMaskChain = host.newGpuFilterChain(namespace,
      [alphaMaskStage(smallerMask,
        maskPlacement = gpuAlphaMaskPlacement(1, 1, 2, 2))],
      alphaMask = alphaMask)
    let maskFrame = host.beginGpuFrame()
    let drawsBeforeMask = context.drawSubmits
    expect ValueError:
      discard badMaskChain.submit(source, output, scratch)
    expect ValueError:
      discard mismatchedMaskChain.submit(source, output, scratch)
    check context.drawSubmits == drawsBeforeMask
    check maskChain.submit(source, output, scratch)
    check context.drawSubmits == drawsBeforeMask + 2
    check context.lastBindings.textures[1].texture.backendResourceIdValue() != 0
    check invertedMaskChain.submit(source, output, scratch)
    check context.lastBindings.uniforms[0].values == @[
      float32(ord(gcamStraight)), 1, 0.5'f32, 0]
    check placedMaskChain.submit(source, output, scratch)
    check context.lastBindings.uniforms[3].values == @[
      0.2'f32, 0.2'f32, 0.4'f32, 0.4'f32]
    host.endGpuFrame(maskFrame)
    let opacityChain = host.newGpuFilterChain(namespace,
      [opacityStage(0.5)], colorMatrix = matrix)
    let opacityFrame = host.beginGpuFrame()
    check opacityChain.submit(source, output, scratch)
    check context.lastBindings.uniforms[1].values == @[
      float32(ord(gcamStraight)), 0.5, 0, 0]
    host.endGpuFrame(opacityFrame)
    matrix.release()
    blur.release()
    shadow.release()
    alphaMask.release()
    for handle in [source, mask, smallerMask, output,
        scratch[0], scratch[1], scratch[2]]:
      doAssert host.releaseGpuResource(handle)
    doAssert host.closeGpuNamespace(namespace)
    host.close()

  test "filter chain preflights all view identifiers before drawing":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned,
      GpuHostConfig(viewIdCount: 1))
    let namespace = host.createGpuNamespace("filter-chain-views",
      GpuResourceBudget(persistentBytes: 65536,
        workUnitsPerFrame: 3, maxResources: 20))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let matrix = host.newGpuColorMatrixMaterial(namespace,
      artifact(gpuColorMatrixVertexSource()),
      artifact(gpuColorMatrixFragmentSource()))
    let chain = host.newGpuFilterChain(namespace,
      [opacityStage(0.5'f32), opacityStage(0.5'f32)],
      colorMatrix = matrix)
    check chain.requiredWorkUnits() == 2
    let single = host.newGpuFilterChain(namespace,
      [opacityStage(0.5'f32)], colorMatrix = matrix)
    let source = host.createGpuTexture(namespace,
      textureDescriptor(width = 2, height = 2, usage = {gtuSampled}))
    proc target(): GpuResourceHandle =
      host.createGpuRenderTarget(namespace, renderTargetDescriptor(2, 2))
    let output = target()
    let scratch = [target(), target(), target()]
    let frame = host.beginGpuFrame()
    expect GpuHostError:
      discard chain.submit(source, output, scratch)
    check context.drawSubmits == 0
    check host.gpuNamespaceUsage(namespace).workUnits == 0
    check single.submit(source, output, scratch)
    check context.drawSubmits == 1
    host.endGpuFrame(frame)
    matrix.release()
    for handle in [source, output, scratch[0], scratch[1], scratch[2]]:
      doAssert host.releaseGpuResource(handle)
    doAssert host.closeGpuNamespace(namespace)
    host.close()

proc mirrorGpuDirectFrame(host: GpuHost; namespace: GpuNamespaceId;
    source: GpuDirectSurface): GpuDirectSurface =
  result = host.newGpuDirectSurface(namespace, source.config())
  var frame = source.acquireGpuDirectSurfaceFrame().get
  defer: discard frame.release()
  let token = host.beginGpuFrame()
  try:
    doAssert result.queueGpuDirectSurfaceFrame(frame.resource, token)
  finally:
    host.endGpuFrame(token)
  doAssert result.collectGpuDirectSurfaceFrame()

gpuSuite "GPU-owned filter display":
  test "retained filters negotiate presentation for their render targets":
    for (renderTargets, readback) in [(false, true), (false, false), (true, true)]:
      let context = newContext()
      context.enableDirectPresentation(maxBuffers = 2,
        textures = not renderTargets, renderTargets = renderTargets,
        computeOutput = false)
      context.readbackSupported = readback
      context.readbackReady = true
      let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
      let namespace = host.createGpuNamespace("filter-display-negotiation",
        GpuResourceBudget(persistentBytes: 65536, readbackBytesPerFrame: 8,
          workUnitsPerFrame: 8, maxResources: 32))
      proc artifact(source: GpuShaderSource): GpuShaderArtifact =
        GpuShaderArtifact(
          descriptor: GpuShaderDescriptor(stage: source.stage),
          bindingLayout: source.gpuShaderBindingLayout(),
          bytecode: @[1'u8], sourceHash: source.gpuShaderSourceHash())
      let material = host.newGpuColorMatrixMaterial(namespace,
        artifact(gpuColorMatrixVertexSource()),
        artifact(gpuColorMatrixFragmentSource()))
      let chain = host.newGpuFilterChain(namespace,
        [opacityStage(0.5'f32)], colorMatrix = material)
      let texture = host.createGpuTexture(namespace,
        textureDescriptor(width = 1, height = 1, usage = {gtuSampled}))
      let raster = newRasterSurface(1, 1, [255'u8, 0, 0, 255])
      var config = defaultGpuFilterDisplayConfig(1, 1)
      config.bufferCount = 2
      let general = host.newGpuDisplaySurface(namespace, config)
      check general.path == gdspDirect
      check general.closeGpuDisplaySurface()
      let usage = host.gpuNamespaceUsage(namespace)

      for fallback in [gdsfAllowReadback, gdsfRequireDirect,
          gdsfRequireReadback, gdsfRequireHybrid]:
        checkpoint "RenderTarget direct: " & $renderTargets &
          ", readback: " & $readback & ", fallback: " & $fallback
        config.fallback = fallback
        let canUseDirect = renderTargets and fallback != gdsfRequireReadback
        let canUseReadback = readback and fallback != gdsfRequireDirect
        if (not canUseDirect and not canUseReadback) or
            (fallback == gdsfRequireHybrid and
              (not canUseDirect or not canUseReadback)):
          let targetCreates = context.renderTargetCreates
          expect GpuHostError:
            discard host.newGpuFilterDisplay(namespace, chain, config)
          expect GpuHostError:
            discard host.newGpuRasterFilterDisplay(namespace, raster, chain, config)
          check context.renderTargetCreates == targetCreates
        else:
          let expected =
            if fallback == gdsfRequireHybrid: gdspHybrid
            elif canUseDirect: gdspDirect
            else: gdspReadback
          let gpuDisplay = host.newGpuFilterDisplay(namespace, chain, config)
          let rasterDisplay = host.newGpuRasterFilterDisplay(namespace,
            raster, chain, config)
          require gpuDisplay.displaySurface().path == expected
          require rasterDisplay.displaySurface().path == expected
          let frame = host.beginGpuFrame()
          check gpuDisplay.queueGpuFilterDisplayFrame(texture, frame)
          check rasterDisplay.queueUpdatedGpuRasterFrame(frame)
          host.endGpuFrame(frame)
          check gpuDisplay.collectGpuFilterDisplayFrame()
          check rasterDisplay.collectGpuRasterFrame()
          check gpuDisplay.closeGpuFilterDisplay()
          check rasterDisplay.closeGpuRasterFilterDisplay()
        check host.gpuNamespaceUsage(namespace).resourceCount == usage.resourceCount
        check host.gpuNamespaceUsage(namespace).persistentBytes == usage.persistentBytes

      material.release()
      check host.releaseGpuResource(texture)
      check host.closeGpuNamespace(namespace)
      host.close()

  test "owned output ring filters GPU revisions through hybrid UI display":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("gpu-owned-filter-display",
      GpuResourceBudget(persistentBytes: 65536,
        readbackBytesPerFrame: 4,
        workUnitsPerFrame: 3, maxResources: 30))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let material = host.newGpuChannelMatrixMaterial(namespace,
      artifact(gpuChannelMatrixVertexSource()),
      artifact(gpuChannelMatrixFragmentSource()))
    let chain = host.newGpuFilterChain(namespace,
      [channelMatrixStage(identityGpuChannelMatrix())],
      channelMatrix = material)
    var config = defaultGpuFilterDisplayConfig(1, 1)
    config.bufferCount = 2
    config.fallback = gdsfRequireHybrid
    let wrong = defaultGpuDisplaySurfaceConfig(1, 1)
    expect ValueError:
      discard host.newGpuFilterDisplay(namespace, chain, wrong)
    let filtered = host.newGpuFilterDisplay(namespace, chain, config)
    let display = filtered.displaySurface()
    check display.path == gdspHybrid
    let source = host.createGpuTexture(namespace,
      textureDescriptor(width = 1, height = 1, usage = {gtuSampled}))
    let ui = initUiRoot()
    let handle = ui.gpuDisplaySurface(display)
    discard ui.consumeInvalidation()
    for index in 0 ..< 2:
      let frame = host.beginGpuFrame()
      check filtered.queueGpuFilterDisplayFrame(source, frame)
      host.endGpuFrame(frame)
      check context.drawSubmits == index + 1
    let blocked = host.beginGpuFrame()
    check not filtered.queueGpuFilterDisplayFrame(source, blocked)
    check context.drawSubmits == 2
    host.endGpuFrame(blocked)
    context.readbackReady = true
    check handle.collectGpuFrame()
    check ui.consumeInvalidation().domains == {ddPaint}
    check display.readbackSurface().rasterSurface().pixels ==
      @[64'u8, 128, 191, 4]
    let mirror = host.mirrorGpuDirectFrame(namespace, display.directSurface())
    let usage = host.gpuNamespaceUsage(namespace)
    check not filtered.closeGpuFilterDisplay()
    check not filtered.isStale
    check not display.directSurface().isClosed
    check not display.readbackSurface().isClosed
    check host.gpuNamespaceUsage(namespace).resourceCount == usage.resourceCount
    check host.gpuNamespaceUsage(namespace).persistentBytes == usage.persistentBytes
    let retry = host.beginGpuFrame()
    check filtered.queueGpuFilterDisplayFrame(source, retry)
    host.endGpuFrame(retry)
    check context.drawSubmits == 3
    check handle.collectGpuFrame()
    # The mirror now holds an older output which the producer has retired.
    check not filtered.closeGpuFilterDisplay()
    check not filtered.isStale
    check display.directSurface().presentedRevision == 3
    check mirror.closeGpuDirectSurface()
    check filtered.closeGpuFilterDisplay()
    check not filtered.closeGpuFilterDisplay()
    material.release()
    doAssert host.releaseGpuResource(source)
    doAssert host.closeGpuNamespace(namespace)
    host.close()

gpuSuite "GPU raster filter display":
  test "a rejected raster filter frame preserves display pixels and retries uploads":
    for fallback in [gdsfRequireDirect, gdsfRequireReadback, gdsfRequireHybrid]:
      checkpoint $fallback
      let context = newContext()
      context.enableDirectPresentation(maxBuffers = 2)
      context.deferReadbackWrites = true
      let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
      let namespace = host.createGpuNamespace("raster-filter-rejected-frame",
        GpuResourceBudget(persistentBytes: 65536, transientBytesPerFrame: 4,
          readbackBytesPerFrame: 16, workUnitsPerFrame: 8, maxResources: 32))
      proc artifact(source: GpuShaderSource): GpuShaderArtifact =
        GpuShaderArtifact(
          descriptor: GpuShaderDescriptor(stage: source.stage),
          bindingLayout: source.gpuShaderBindingLayout(),
          bytecode: @[1'u8], sourceHash: source.gpuShaderSourceHash())
      let material = host.newGpuColorMatrixMaterial(namespace,
        artifact(gpuColorMatrixVertexSource()),
        artifact(gpuColorMatrixFragmentSource()))
      let chain = host.newGpuFilterChain(namespace,
        [opacityStage(0.5'f32)], colorMatrix = material)
      let raster = newRasterSurface(2, 2, [255'u8, 0, 0, 255])
      var config = defaultGpuRasterFilterDisplayConfig(2, 2)
      config.bufferCount = 2
      config.fallback = fallback
      let filtered = host.newGpuRasterFilterDisplay(namespace, raster, chain, config)
      let display = filtered.displaySurface()
      let direct = display.directSurface()
      let canvas = display.readbackSurface()
      let ui = initUiRoot()
      let view = ui.gpuDisplaySurface(display)
      discard ui.consumeInvalidation()

      let initialRevision = raster.revision
      context.readbackSeed = 10
      context.readbackReady = true
      let first = host.beginGpuFrame()
      require filtered.queueUpdatedGpuRasterFrame(first)
      host.endGpuFrame(first)
      check view.collectGpuFrame()
      discard ui.consumeInvalidation()

      raster.updateRegion(rasterRegion(1, 1, 1, 1), @[0'u8, 255, 0, 255])
      require raster.publish()
      context.readbackSeed = 20
      let rejected = host.beginGpuFrame()
      require filtered.queueUpdatedGpuRasterFrame(rejected)
      check not view.collectGpuFrame()
      context.endStatus = gbsFailed
      expect GpuHostError:
        host.endGpuFrame(rejected)
      check filtered.lastQueuedRevision == initialRevision
      check context.textureUpdates == 1

      if not canvas.isNil:
        context.readbackReady = false
        check not view.collectGpuFrame()
        check canvas.pendingFrameCount == 1

      context.endStatus = gbsOk
      let progress = host.beginGpuFrame()
      host.endGpuFrame(progress)
      context.readbackReady = true
      check not view.collectGpuFrame()
      check not ui.hasPendingInvalidation
      if not direct.isNil:
        check direct.presentedRevision == 1
        check direct.retainedFrameCount == 1
      if not canvas.isNil:
        check canvas.pendingFrameCount == 0
        check canvas.rasterSurface().pixels[3] == 13'u8

      context.readbackSeed = 40
      let retry = host.beginGpuFrame()
      check filtered.queueUpdatedGpuRasterFrame(retry)
      host.endGpuFrame(retry)
      check view.collectGpuFrame()
      check ui.consumeInvalidation().domains == {ddPaint}
      check filtered.lastQueuedRevision == raster.revision
      check context.textureUpdates == 2
      check context.lastTextureUpdateRegion ==
        GpuTextureUpdateRegion(x: 1, y: 1, width: 1, height: 1)
      if not canvas.isNil:
        check canvas.rasterSurface().pixels[3] == 43'u8

      check filtered.requestReprocess()
      let rejectedRefresh = host.beginGpuFrame()
      check filtered.queueUpdatedGpuRasterFrame(rejectedRefresh)
      context.endStatus = gbsFailed
      expect GpuHostError:
        host.endGpuFrame(rejectedRefresh)
      context.endStatus = gbsOk
      let retryRefresh = host.beginGpuFrame()
      check filtered.queueUpdatedGpuRasterFrame(retryRefresh)
      host.endGpuFrame(retryRefresh)
      check view.collectGpuFrame()
      check context.textureUpdates == 2
      check filtered.closeGpuRasterFilterDisplay()
      material.release()
      check host.gpuNamespaceUsage(namespace).resourceCount == 0
      check host.closeGpuNamespace(namespace)
      host.close()

  test "readback budget and slot pressure reject before filtering":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("raster-filter-readback-budget",
      GpuResourceBudget(persistentBytes: 65536,
        transientBytesPerFrame: 256,
        readbackBytesPerFrame: 16,
        workUnitsPerFrame: 4, maxResources: 32))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let material = host.newGpuColorMatrixMaterial(namespace,
      artifact(gpuColorMatrixVertexSource()),
      artifact(gpuColorMatrixFragmentSource()))
    let chain = host.newGpuFilterChain(namespace,
      [opacityStage(0.5'f32)], colorMatrix = material)
    let source = host.createGpuTexture(namespace,
      textureDescriptor(width = 2, height = 2))
    let target = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(2, 2))
    let raster = newRasterSurface(2, 2, [255'u8, 0, 0, 255])
    var config = defaultGpuRasterFilterDisplayConfig(2, 2)
    config.bufferCount = 2
    config.fallback = gdsfRequireReadback
    let filtered = host.newGpuRasterFilterDisplay(namespace,
      raster, chain, config)
    check filtered.displaySurface().path == gdspReadback

    let initial = host.beginGpuFrame()
    check filtered.queueUpdatedGpuRasterFrame(initial)
    host.endGpuFrame(initial)
    check context.drawSubmits == 1
    check context.textureCopies == 1
    check context.readbackRequests == 1
    context.readbackReady = true
    check filtered.collectGpuRasterFrame()

    raster.updateRegion(rasterRegion(0, 0, 1, 1),
      @[0'u8, 255, 0, 255])
    check raster.publish()
    let previousRevision = filtered.lastQueuedRevision
    let blocked = host.beginGpuFrame()
    check material.submit(source, target, nil)
    expect GpuHostError:
      discard filtered.queueUpdatedGpuRasterFrame(blocked)
    check host.gpuNamespaceUsage(namespace).workUnits == 1
    check context.drawSubmits == 2
    check context.textureUpdates == 0
    check context.textureCopies == 1
    check context.readbackRequests == 1
    check filtered.lastQueuedRevision == previousRevision
    host.endGpuFrame(blocked)

    let retry = host.beginGpuFrame()
    check filtered.queueUpdatedGpuRasterFrame(retry)
    host.endGpuFrame(retry)
    check context.drawSubmits == 3
    check context.textureUpdates == 1
    check context.textureCopies == 2
    check context.readbackRequests == 2
    check filtered.lastQueuedRevision == raster.revision
    check filtered.collectGpuRasterFrame()

    context.readbackReady = false
    for red in [50'u8, 100'u8]:
      raster.updateRegion(rasterRegion(0, 0, 1, 1),
        @[red, 0'u8, 0, 255])
      check raster.publish()
      let frame = host.beginGpuFrame()
      check filtered.queueUpdatedGpuRasterFrame(frame)
      host.endGpuFrame(frame)
    check filtered.displaySurface().readbackSurface().pendingFrameCount() == 2
    let drawsBeforePressure = context.drawSubmits
    let uploadsBeforePressure = context.textureUpdates
    raster.updateRegion(rasterRegion(0, 0, 1, 1),
      @[150'u8, 0, 0, 255])
    check raster.publish()
    let pressured = host.beginGpuFrame()
    check not filtered.queueUpdatedGpuRasterFrame(pressured)
    host.endGpuFrame(pressured)
    check context.drawSubmits == drawsBeforePressure
    check context.textureUpdates == uploadsBeforePressure
    check filtered.lastQueuedRevision < raster.revision

    context.readbackReady = true
    check filtered.collectGpuRasterFrame()
    let recovered = host.beginGpuFrame()
    check filtered.queueUpdatedGpuRasterFrame(recovered)
    host.endGpuFrame(recovered)
    check filtered.lastQueuedRevision == raster.revision
    check context.textureUpdates == uploadsBeforePressure + 1
    check filtered.collectGpuRasterFrame()
    check filtered.closeGpuRasterFilterDisplay()
    material.release()
    doAssert host.releaseGpuResource(source)
    doAssert host.releaseGpuResource(target)
    doAssert host.closeGpuNamespace(namespace)
    host.close()

  test "combined upload and filter budget fails before upload and retries":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("raster-filter-budget",
      GpuResourceBudget(persistentBytes: 65536,
        transientBytesPerFrame: 256,
        workUnitsPerFrame: 3, maxResources: 32))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let material = host.newGpuColorMatrixMaterial(namespace,
      artifact(gpuColorMatrixVertexSource()),
      artifact(gpuColorMatrixFragmentSource()))
    let chain = host.newGpuFilterChain(namespace,
      [opacityStage(0.5'f32), opacityStage(0.5'f32)],
      colorMatrix = material)
    let source = host.createGpuTexture(namespace,
      textureDescriptor(width = 2, height = 2))
    let target = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(2, 2))
    let raster = newRasterSurface(2, 2, [255'u8, 0, 0, 255])
    var config = defaultGpuRasterFilterDisplayConfig(2, 2)
    config.bufferCount = 2
    config.fallback = gdsfRequireDirect
    let filtered = host.newGpuRasterFilterDisplay(namespace,
      raster, chain, config)

    let initial = host.beginGpuFrame()
    check filtered.queueUpdatedGpuRasterFrame(initial)
    host.endGpuFrame(initial)
    check context.drawSubmits == 2
    check context.textureUpdates == 0
    check filtered.displaySurface().collectGpuDisplayFrame()
    let previousRevision = filtered.lastQueuedRevision

    raster.replacePixels(@[0'u8, 255, 0, 255,
      0, 255, 0, 255, 0, 255, 0, 255, 0, 255, 0, 255])
    check raster.publish()
    let blocked = host.beginGpuFrame()
    check material.submit(source, target, nil)
    expect GpuHostError:
      discard filtered.queueUpdatedGpuRasterFrame(blocked)
    check host.gpuNamespaceUsage(namespace).workUnits == 1
    check context.drawSubmits == 3
    check context.textureUpdates == 0
    check filtered.lastQueuedRevision == previousRevision
    host.endGpuFrame(blocked)

    let retry = host.beginGpuFrame()
    check filtered.queueUpdatedGpuRasterFrame(retry)
    host.endGpuFrame(retry)
    check context.drawSubmits == 5
    check context.textureUpdates == 1
    check filtered.lastQueuedRevision == raster.revision
    check filtered.displaySurface().collectGpuDisplayFrame()

    check filtered.closeGpuRasterFilterDisplay()
    material.release()
    doAssert host.releaseGpuResource(source)
    doAssert host.releaseGpuResource(target)
    doAssert host.closeGpuNamespace(namespace)
    host.close()

  test "published raster changes filter and queue without overwriting retained output":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("raster-filter-display",
      GpuResourceBudget(persistentBytes: 65536,
        transientBytesPerFrame: 256,
        workUnitsPerFrame: 8, maxResources: 32))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let material = host.newGpuColorMatrixMaterial(namespace,
      artifact(gpuColorMatrixVertexSource()),
      artifact(gpuColorMatrixFragmentSource()))
    let chain = host.newGpuFilterChain(namespace,
      [colorMatrixStage(nil)], colorMatrix = material)
    let raster = newRasterSurface(2, 2, [255'u8, 0, 0, 255])
    var config = defaultGpuRasterFilterDisplayConfig(2, 2)
    config.bufferCount = 2
    config.fallback = gdsfRequireDirect
    var wrong = config
    wrong.alphaMode = gcamStraight
    expect ValueError:
      discard host.newGpuRasterFilterDisplay(namespace, raster, chain, wrong)
    let filtered = host.newGpuRasterFilterDisplay(namespace,
      raster, chain, config)
    check filtered.displaySurface().path == gdspDirect
    let first = host.beginGpuFrame()
    expect GpuHostError:
      discard filtered.closeGpuRasterFilterDisplay()
    check filtered.queueUpdatedGpuRasterFrame(first)
    check filtered.lastQueuedRevision == raster.revision
    check not filtered.queueUpdatedGpuRasterFrame(first)
    host.endGpuFrame(first)
    check context.drawSubmits == 1
    check context.textureUpdates == 0

    raster.replacePixels(@[0'u8, 255, 0, 255,
      0, 255, 0, 255, 0, 255, 0, 255, 0, 255, 0, 255])
    check raster.publish()
    let second = host.beginGpuFrame()
    check filtered.queueUpdatedGpuRasterFrame(second)
    host.endGpuFrame(second)
    check context.drawSubmits == 2
    check context.textureUpdates == 1

    raster.replacePixels(@[0'u8, 0, 255, 255,
      0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255, 255])
    check raster.publish()
    check filtered.requestReprocess()
    let blocked = host.beginGpuFrame()
    check not filtered.queueUpdatedGpuRasterFrame(blocked)
    host.endGpuFrame(blocked)
    check not filtered.requestReprocess()
    check context.drawSubmits == 2
    check context.textureUpdates == 1
    check filtered.displaySurface().collectGpuDisplayFrame()
    let retry = host.beginGpuFrame()
    check filtered.queueUpdatedGpuRasterFrame(retry)
    host.endGpuFrame(retry)
    check context.drawSubmits == 3
    check context.textureUpdates == 2
    discard filtered.displaySurface().collectGpuDisplayFrame()
    let replacement = newRasterSurface(2, 2, [0'u8, 255, 255, 255])
    expect ValueError:
      discard filtered.replaceSource(newRasterSurface(3, 2))
    check filtered.source == raster
    check filtered.replaceSource(replacement)
    check filtered.source == replacement
    check filtered.lastQueuedRevision == 0
    check not filtered.replaceSource(replacement)
    let swapped = host.beginGpuFrame()
    check filtered.queueUpdatedGpuRasterFrame(swapped)
    host.endGpuFrame(swapped)
    check context.drawSubmits == 4
    check context.textureUpdates == 3
    discard filtered.displaySurface().collectGpuDisplayFrame()
    let display = filtered.displaySurface()
    let alternateChain = host.newGpuFilterChain(namespace,
      [colorMatrixStage(invertColorFilter(1))], colorMatrix = material)
    expect ValueError:
      discard filtered.replaceFilterChain(nil)
    check filtered.replaceFilterChain(alternateChain)
    check filtered.displaySurface() == display
    check filtered.source() == replacement
    check filtered.lastQueuedRevision == 0
    check not filtered.replaceFilterChain(alternateChain)
    let recolored = host.beginGpuFrame()
    check filtered.queueUpdatedGpuRasterFrame(recolored)
    host.endGpuFrame(recolored)
    check context.drawSubmits == 5
    check context.textureUpdates == 3
    discard display.collectGpuDisplayFrame()
    check filtered.lastQueuedRevision == replacement.revision
    check filtered.requestReprocess()
    check not filtered.requestReprocess()
    check filtered.lastQueuedRevision == replacement.revision
    let requested = host.beginGpuFrame()
    check filtered.queueUpdatedGpuRasterFrame(requested)
    check not filtered.queueUpdatedGpuRasterFrame(requested)
    host.endGpuFrame(requested)
    check filtered.lastQueuedRevision == replacement.revision
    check context.drawSubmits == 6
    check context.textureUpdates == 3
    discard display.collectGpuDisplayFrame()
    check filtered.closeGpuRasterFilterDisplay()
    material.release()
    doAssert host.closeGpuNamespace(namespace)
    host.close()

gpuSuite "GPU raster filter Style material":
  test "direct filtered raster draws in a Style underlay without another node":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("raster-filter-style-direct",
      GpuResourceBudget(persistentBytes: 65536,
        transientBytesPerFrame: 256,
        workUnitsPerFrame: 8, maxResources: 32))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let matrix = host.newGpuColorMatrixMaterial(namespace,
      artifact(gpuColorMatrixVertexSource()),
      artifact(gpuColorMatrixFragmentSource()))
    let chain = host.newGpuFilterChain(namespace,
      [colorMatrixStage(nil)], colorMatrix = matrix)
    var config = defaultGpuRasterFilterDisplayConfig(2, 2)
    config.bufferCount = 2
    config.fallback = gdsfRequireDirect
    let filtered = host.newGpuRasterFilterDisplay(namespace,
      newRasterSurface(2, 2), chain, config)
    let ui = initUiRoot()
    let button = ui.button("Filtered", style = uiStyle([
      decl("width", px(96)), decl("height", px(36)),
      customPaint("filtered-accent", cpsUnderlay)
    ]))
    let nodeCount = ui.tree.nodes.len
    var material = ui.registerGpuRasterFilterMaterial(
      "filtered-accent", filtered)
    expect ValueError:
      discard ui.registerGpuRasterFilterMaterial(
        "filtered-mask", filtered, {cpsMask})
    check material.valid
    check material.material == "filtered-accent"
    check ui.tree.nodes.len == nodeCount
    var diagnostics: Diagnostics
    let styles = resolveTreeStyles(
      ui.tree, ui.styleSheets(), defaultProperties(), diagnostics)
    let layout = computeLayout(ui.tree, styles, size(160, 80))
    let commands = ui.buildPaintCommands(styles, layout)
    var gpuIndex = -1
    var textIndex = -1
    for index, command in commands:
      if command.kind == pcDrawGpuDirectSurface:
        gpuIndex = index
        check command.owner == some(button.container.id)
        check command.gpuDirectSurface == filtered.displaySurface().directSurface()
      elif command.kind == pcDrawText and command.node == button.labelNode.id:
        textIndex = index
    check not diagnostics.hasErrors
    check gpuIndex >= 0 and textIndex > gpuIndex
    discard ui.consumeInvalidation()
    let frame = host.beginGpuFrame()
    check material.queueGpuFrame(frame)
    host.endGpuFrame(frame)
    check material.collectGpuFrame()
    let invalidation = ui.consumeInvalidation()
    check invalidation.domains == {ddPaint}
    check invalidation.roots == @[button.container.id]
    check filtered.replaceSource(
      newRasterSurface(2, 2, [0'u8, 255, 0, 255]))
    check material.valid
    let replacementFrame = host.beginGpuFrame()
    check material.queueGpuFrame(replacementFrame)
    host.endGpuFrame(replacementFrame)
    check material.collectGpuFrame()
    check ui.consumeInvalidation().roots == @[button.container.id]
    let alternateChain = host.newGpuFilterChain(namespace,
      [colorMatrixStage(invertColorFilter(1))], colorMatrix = matrix)
    check filtered.replaceFilterChain(alternateChain)
    check material.valid
    let recoloredFrame = host.beginGpuFrame()
    check material.queueGpuFrame(recoloredFrame)
    host.endGpuFrame(recoloredFrame)
    check material.collectGpuFrame()
    check ui.consumeInvalidation().roots == @[button.container.id]
    let unchangedRevision = filtered.source().revision
    check filtered.requestReprocess()
    let effectFrame = host.beginGpuFrame()
    check material.queueGpuFrame(effectFrame)
    host.endGpuFrame(effectFrame)
    check material.collectGpuFrame()
    check filtered.source().revision == unchangedRevision
    check ui.consumeInvalidation().roots == @[button.container.id]
    check material.unregister()
    check not material.valid
    check filtered.closeGpuRasterFilterDisplay()
    matrix.release()
    doAssert host.closeGpuNamespace(namespace)
    host.close()

  test "readback filtered raster supplies Style overlay and invalidates consumers":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned)
    let namespace = host.createGpuNamespace("raster-filter-style-readback",
      GpuResourceBudget(persistentBytes: 65536,
        transientBytesPerFrame: 256,
        readbackBytesPerFrame: 256,
        workUnitsPerFrame: 8, maxResources: 32))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let matrix = host.newGpuColorMatrixMaterial(namespace,
      artifact(gpuColorMatrixVertexSource()),
      artifact(gpuColorMatrixFragmentSource()))
    let chain = host.newGpuFilterChain(namespace,
      [colorMatrixStage(nil)], colorMatrix = matrix)
    var config = defaultGpuRasterFilterDisplayConfig(2, 2)
    config.bufferCount = 2
    config.fallback = gdsfRequireReadback
    let filtered = host.newGpuRasterFilterDisplay(namespace,
      newRasterSurface(2, 2), chain, config)
    let ui = initUiRoot()
    let button = ui.button("Filtered", style = uiStyle([
      decl("width", px(96)), decl("height", px(36)),
      customPaint("filtered-accent", cpsOverlay)
    ]))
    let maskBox = ui.box(uiStyle([
      decl("width", px(2)), decl("height", px(2)),
      customPaint("filtered-mask", cpsMask)
    ]), parent = some(button.container))
    var material = ui.registerGpuRasterFilterMaterial(
      "filtered-accent", filtered, {cpsOverlay})
    var maskMaterial = ui.registerGpuRasterFilterMaterial(
      "filtered-mask", filtered, {cpsMask})
    expect ValueError:
      discard ui.registerGpuRasterFilterMaterial(
        "filtered-accent", filtered)
    expect ValueError:
      discard ui.registerGpuRasterFilterMaterial(
        "filtered-filter", filtered, {cpsFilter})
    var diagnostics: Diagnostics
    let styles = resolveTreeStyles(
      ui.tree, ui.styleSheets(), defaultProperties(), diagnostics)
    let layout = computeLayout(ui.tree, styles, size(160, 80))
    let commands = ui.buildPaintCommands(styles, layout)
    var rasterIndex = -1
    var maskIndex = -1
    var destinationInIndex = -1
    var textIndex = -1
    for index, command in commands:
      if command.kind == pcDrawRasterSurface:
        if command.owner == some(button.container.id):
          rasterIndex = index
        elif command.owner == some(maskBox.id):
          maskIndex = index
        check command.rasterSurface ==
          filtered.displaySurface().readbackSurface().rasterSurface()
      elif command.kind == pcPushLayer and
          command.layerCompositeMode == lcmDestinationIn:
        destinationInIndex = index
      elif command.kind == pcDrawText and command.node == button.labelNode.id:
        textIndex = index
    check not diagnostics.hasErrors
    check rasterIndex > textIndex
    check maskIndex > destinationInIndex and destinationInIndex >= 0
    discard ui.consumeInvalidation()
    let frame = host.beginGpuFrame()
    check material.queueGpuFrame(frame)
    host.endGpuFrame(frame)
    check not material.collectGpuFrame()
    context.readbackReady = true
    check material.collectGpuFrame()
    check maskMaterial.collectGpuFrame()
    check not maskMaterial.collectGpuFrame()
    let invalidation = ui.consumeInvalidation()
    check invalidation.domains == {ddPaint}
    check invalidation.roots == @[button.container.id]
    check maskMaterial.unregister()
    check material.unregister()
    check filtered.closeGpuRasterFilterDisplay()
    matrix.release()
    doAssert host.closeGpuNamespace(namespace)
    host.close()

  test "hybrid Style material includes a raster fallback for SDL layers":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("raster-filter-style-hybrid",
      GpuResourceBudget(persistentBytes: 65536,
        transientBytesPerFrame: 256,
        readbackBytesPerFrame: 256,
        workUnitsPerFrame: 8, maxResources: 32))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let matrix = host.newGpuColorMatrixMaterial(namespace,
      artifact(gpuColorMatrixVertexSource()),
      artifact(gpuColorMatrixFragmentSource()))
    let chain = host.newGpuFilterChain(namespace,
      [colorMatrixStage(nil)], colorMatrix = matrix)
    var config = defaultGpuRasterFilterDisplayConfig(2, 2)
    config.bufferCount = 2
    config.fallback = gdsfRequireHybrid
    let filtered = host.newGpuRasterFilterDisplay(namespace,
      newRasterSurface(2, 2), chain, config)
    let ui = initUiRoot()
    let accentBox = ui.box(uiStyle([
      decl("width", px(2)), decl("height", px(2)),
      customPaint("filtered-accent", cpsUnderlay)
    ]))
    let maskBox = ui.box(uiStyle([
      decl("width", px(2)), decl("height", px(2)),
      customPaint("filtered-mask", cpsMask)
    ]), parent = some(accentBox))
    var material = ui.registerGpuRasterFilterMaterial(
      "filtered-accent", filtered, {cpsUnderlay})
    var maskMaterial = ui.registerGpuRasterFilterMaterial(
      "filtered-mask", filtered, {cpsMask})
    var diagnostics: Diagnostics
    let styles = resolveTreeStyles(
      ui.tree, ui.styleSheets(), defaultProperties(), diagnostics)
    let layout = computeLayout(ui.tree, styles, size(8, 8))
    let commands = ui.buildPaintCommands(styles, layout)
    var found = false
    var maskFound = false
    for command in commands:
      if command.kind == pcDrawGpuDirectSurface:
        found = true
        check command.owner == some(accentBox.id)
        check command.gpuFallbackSurface ==
          filtered.displaySurface().readbackSurface().rasterSurface()
      elif command.kind == pcDrawRasterSurface:
        maskFound = true
        check command.owner == some(maskBox.id)
        check command.rasterSurface ==
          filtered.displaySurface().readbackSurface().rasterSurface()
    check not diagnostics.hasErrors
    check found
    check maskFound
    discard ui.consumeInvalidation()
    let frame = host.beginGpuFrame()
    check material.queueGpuFrame(frame)
    host.endGpuFrame(frame)
    check material.collectGpuFrame()
    check not maskMaterial.collectGpuFrame()
    check ui.consumeInvalidation().roots == @[accentBox.id]
    context.readbackReady = true
    check maskMaterial.collectGpuFrame()
    check ui.consumeInvalidation().roots == @[maskBox.id]
    let display = filtered.displaySurface()
    let mirror = host.mirrorGpuDirectFrame(namespace, display.directSurface())
    let usage = host.gpuNamespaceUsage(namespace)
    check not filtered.closeGpuRasterFilterDisplay()
    check not filtered.isStale
    check not display.readbackSurface().isClosed
    check host.gpuNamespaceUsage(namespace).resourceCount == usage.resourceCount
    check host.gpuNamespaceUsage(namespace).persistentBytes == usage.persistentBytes
    check mirror.closeGpuDirectSurface()
    check maskMaterial.unregister()
    check material.unregister()
    check filtered.closeGpuRasterFilterDisplay()
    matrix.release()
    doAssert host.closeGpuNamespace(namespace)
    host.close()

gpuSuite "GPU raster filter construction":
  test "resource failure releases its partial upload and targets":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("raster-filter-rollback",
      GpuResourceBudget(persistentBytes: 65536,
        maxResources: 11))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let material = host.newGpuColorMatrixMaterial(namespace,
      artifact(gpuColorMatrixVertexSource()),
      artifact(gpuColorMatrixFragmentSource()))
    let chain = host.newGpuFilterChain(namespace,
      [colorMatrixStage(nil)], colorMatrix = material)
    let retained = host.gpuNamespaceUsage(namespace).resourceCount
    var config = defaultGpuRasterFilterDisplayConfig(2, 2)
    config.bufferCount = 2
    config.fallback = gdsfRequireDirect
    expect GpuHostError:
      discard host.newGpuRasterFilterDisplay(namespace,
        newRasterSurface(2, 2), chain, config)
    check host.gpuNamespaceUsage(namespace).resourceCount == retained
    material.release()
    doAssert host.closeGpuNamespace(namespace)
    host.close()

gpuSuite "GPU host direct compositor":
  test "standard alpha blend states preserve straight and premultiplied inputs":
    let straight = alphaGpuBlendState()
    check straight.enabled
    check straight.sourceColor == gbfSourceAlpha
    check straight.destinationColor == gbfOneMinusSourceAlpha
    check straight.sourceAlpha == gbfOne
    check straight.destinationAlpha == gbfOneMinusSourceAlpha
    check straight.writeMask == {gccRed, gccGreen, gccBlue, gccAlpha}

    let premultiplied = premultipliedAlphaGpuBlendState()
    check premultiplied.enabled
    check premultiplied.sourceColor == gbfOne
    check premultiplied.destinationColor == gbfOneMinusSourceAlpha
    check premultiplied.sourceAlpha == gbfOne
    check premultiplied.destinationAlpha == gbfOneMinusSourceAlpha
    check premultiplied.writeMask == {gccRed, gccGreen, gccBlue, gccAlpha}

    let stageTwo = gpuHostDirectCompositeFragmentSource(2)
    check "SAMPLER2D(s_cbssSurface, 2);" in stageTwo.source
    let maskedStageTwo = gpuHostDirectCompositeMaskedFragmentSource(2)
    check "SAMPLER2D(s_cbssSurface, 2);" in maskedStageTwo.source
    check "uniform vec4 u_cbssClipMasks[17];" in maskedStageTwo.source
    check "float clipCoverage = 1.0;" in maskedStageTwo.source
    check "1.0 - smoothstep(-0.5, 0.5," in maskedStageTwo.source
    check "distanceToMask * u_cbssClipMasks[0].w" in maskedStageTwo.source
    expect ValueError:
      discard gpuHostDirectCompositeFragmentSource(
        uint8(maxGpuTextureBindings)
      )
    expect ValueError:
      discard gpuHostDirectCompositeMaskedFragmentSource(
        uint8(maxGpuTextureBindings)
      )

  test "standard compositor clips one retained texture without namespace leakage":
    let context = newContext()
    context.enableDirectPresentation(
      renderTargets = false,
      computeOutput = false,
      alphaModes = {gcamStraight}
    )
    let host = openGpuHost(
      context.backend,
      ghoOwned,
      GpuHostConfig(width: 1600, height: 900, presentation: true)
    )
    let compositorNamespace = host.createGpuNamespace(
      "direct-compositor",
      GpuResourceBudget(
        persistentBytes: 8192,
        workUnitsPerFrame: 8,
        maxResources: 12
      )
    )
    let sourceNamespace = host.createGpuNamespace(
      "direct-source",
      GpuResourceBudget(persistentBytes: 4096, maxResources: 4)
    )
    let drawing = host.createDrawingResources(compositorNamespace)
    let compositeUniform = host.createGpuUniform(
      compositorNamespace, uniformDescriptor("u_cbssComposite")
    )
    let uvRectUniform = host.createGpuUniform(
      compositorNamespace, uniformDescriptor("u_cbssUvRect")
    )
    let sampler = host.createGpuSampler(
      compositorNamespace, samplerDescriptor("s_cbssSurface")
    )
    var pipelines: array[GpuAlphaMode, GpuResourceHandle]
    pipelines[gcamStraight] = drawing.pipeline
    let compositor = newGpuHostDirectCompositor(
      host,
      GpuHostDirectCompositeMaterial(
        namespace: compositorNamespace,
        pipelines: pipelines,
        vertexBuffer: drawing.vertexBuffer,
        compositeUniform: compositeUniform,
        uvRectUniform: uvRectUniform,
        sampler: sampler,
        textureStage: 2,
        vertexCount: 2
      )
    )
    check compositor.capabilities.targetKinds == {gdctWindow, gdctOffscreen}
    check compositor.capabilities.sourceKinds == {grkTexture}
    check compositor.capabilities.alphaModes == {gcamStraight}
    check not compositor.capabilities.clipMaskSupported

    var surfaceConfig = defaultGpuDirectSurfaceConfig(8, 8)
    surfaceConfig.alphaMode = gcamStraight
    let surface = host.newGpuDirectSurface(sourceNamespace, surfaceConfig)
    let source = host.createGpuTexture(
      sourceNamespace,
      textureDescriptor(width = 8, height = 8, usage = {gtuSampled})
    )
    var token = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(source, token)
    host.endGpuFrame(token)
    check surface.collectGpuDirectSurfaceFrame()
    let command = drawGpuDirectSurface(
      NodeId(0), surface, rect(100, 50, 400, 200), 0.75'f32
    )
    let compositionContext = GpuDirectCompositeContext(
      targetKind: gdctWindow,
      targetBounds: rect(0, 0, 1280, 720),
      clipBounds: some(rect(200, 75, 200, 100)),
      pixelScale: 1.25'f32
    )
    check command.compositeGpuDirectSurface(
      compositionContext, compositor
    ) == gdcsRetry

    token = host.beginGpuFrame()
    check command.compositeGpuDirectSurface(
      compositionContext, compositor
    ) == gdcsPresented
    check context.graphicsPassBegins == 1
    check context.drawSubmits == 1
    check context.lastGraphicsPass.viewport == GpuViewport(
      x: 250, y: 93, width: 250, height: 126
    )
    check context.lastBindings.textures.len == 1
    check context.lastBindings.textures[0].stage == 2
    check context.lastBindings.uniforms.len == 2
    check context.lastBindings.uniforms[0].values == @[
      0.75'f32, float32(ord(gcamStraight)), 0.0'f32, 0.0'f32
    ]
    let croppedUv = context.lastBindings.uniforms[1].values
    for index, expected in [0.25'f32, 0.122'f32, 0.75'f32, 0.626'f32]:
      check abs(croppedUv[index] - expected) < 0.000001'f32
    check context.presentationTextureResolves == 0
    var wrongScaleContext = compositionContext
    wrongScaleContext.pixelScale = 1
    check command.compositeGpuDirectSurface(
      wrongScaleContext, compositor
    ) == gdcsUnsupported
    check context.drawSubmits == 1
    host.endGpuFrame(token)

    host.resizeGpuHost(960, 540)
    let outsideResizedWindow = drawGpuDirectSurface(
      NodeId(0), surface, rect(800, 100, 40, 40)
    )
    var unclippedWindowContext = compositionContext
    unclippedWindowContext.clipBounds = none(Rect)
    token = host.beginGpuFrame()
    check outsideResizedWindow.compositeGpuDirectSurface(
      unclippedWindowContext, compositor
    ) == gdcsUnsupported
    check context.drawSubmits == 1

    var resizedContext = unclippedWindowContext
    resizedContext.targetBounds = rect(0, 0, 768, 432)
    let insideResizedWindow = drawGpuDirectSurface(
      NodeId(0), surface, rect(600, 80, 40, 40)
    )
    check insideResizedWindow.compositeGpuDirectSurface(
      resizedContext, compositor
    ) == gdcsPresented
    check context.drawSubmits == 2
    check context.lastGraphicsPass.viewport == GpuViewport(
      x: 750, y: 100, width: 50, height: 50
    )
    host.endGpuFrame(token)

    host.resizeGpuHost(1600, 900)
    token = host.beginGpuFrame()
    check outsideResizedWindow.compositeGpuDirectSurface(
      unclippedWindowContext, compositor
    ) == gdcsPresented
    check context.drawSubmits == 3
    check context.lastGraphicsPass.viewport == GpuViewport(
      x: 1000, y: 125, width: 50, height: 50
    )
    host.endGpuFrame(token)

    # The viewport is rounded to whole physical pixels. Its UV endpoints must
    # describe those rounded edges so texels stay aligned at fractional origins.
    let fractional = drawGpuDirectSurface(
      NodeId(0), surface, rect(100.2, 50.2, 400, 200)
    )
    token = host.beginGpuFrame()
    check fractional.compositeGpuDirectSurface(
      unclippedWindowContext, compositor
    ) == gdcsPresented
    check context.lastGraphicsPass.viewport == GpuViewport(
      x: 125, y: 62, width: 501, height: 251
    )
    let fractionalUv = context.lastBindings.uniforms[1].values
    check abs(fractionalUv[0] -
      ((125.0'f32 / 1.25'f32 - 100.2'f32) / 400.0'f32)) < 0.000001'f32
    check abs(fractionalUv[1] -
      ((62.0'f32 / 1.25'f32 - 50.2'f32) / 200.0'f32)) < 0.000001'f32
    check abs(fractionalUv[2] -
      ((626.0'f32 / 1.25'f32 - 100.2'f32) / 400.0'f32)) < 0.000001'f32
    check abs(fractionalUv[3] -
      ((313.0'f32 / 1.25'f32 - 50.2'f32) / 200.0'f32)) < 0.000001'f32
    host.endGpuFrame(token)

    host.resizeGpuHost(162, 101)
    let fractionalExtent = GpuDirectCompositeContext(
      targetKind: gdctWindow,
      targetBounds: rect(10, 20, 129, 80),
      targetPixelWidth: 162,
      targetPixelHeight: 101,
      clipBounds: some(rect(30, 60, 43, 17)),
      pixelScale: 1.25'f32
    )
    let sizedDraw = drawGpuDirectSurface(NodeId(0), surface, rect(20, 40, 100, 60))
    token = host.beginGpuFrame()
    check sizedDraw.compositeGpuDirectSurface(
      fractionalExtent, compositor
    ) == gdcsPresented
    check context.lastGraphicsPass.viewport == GpuViewport(
      x: 25, y: 50, width: 55, height: 22
    )
    let sizedUv = context.lastBindings.uniforms[1].values
    check abs(sizedUv[0] - ((10 + 25'f32 * 129 / 162 - 20) / 100)) < 0.000001'f32
    check abs(sizedUv[1] - ((20 + 50'f32 * 80 / 101 - 40) / 60)) < 0.000001'f32

    var pixelClipped = fractionalExtent
    let pixelClip = GpuViewport(x: 24, y: 52, width: 52, height: 17)
    pixelClipped.clipPixelBounds = some(pixelClip)
    check sizedDraw.compositeGpuDirectSurface(pixelClipped, compositor) == gdcsPresented
    check context.lastGraphicsPass.viewport == pixelClip
    let clippedUv = context.lastBindings.uniforms[1].values
    check abs(clippedUv[0] - ((10 + 24'f32 * 129 / 162 - 20) / 100)) < 0.000001'f32
    check abs(clippedUv[3] - ((20 + 69'f32 * 80 / 101 - 40) / 60)) < 0.000001'f32
    let submitted = context.drawSubmits
    pixelClipped.clipPixelBounds = some(GpuViewport())
    check sizedDraw.compositeGpuDirectSurface(pixelClipped, compositor) == gdcsPresented
    check context.drawSubmits == submitted
    pixelClipped.clipPixelBounds = some(GpuViewport(x: 161, width: 2, height: 1))
    check sizedDraw.compositeGpuDirectSurface(pixelClipped, compositor) == gdcsUnsupported
    check context.drawSubmits == submitted

    var staleExtent = fractionalExtent
    staleExtent.targetPixelWidth = 161
    check sizedDraw.compositeGpuDirectSurface(staleExtent, compositor) == gdcsUnsupported
    staleExtent.targetPixelHeight = 0
    check not compositor.capabilities.supports(staleExtent)
    host.endGpuFrame(token)

    check surface.closeGpuDirectSurface()
    host.close()

  test "standard compositor draws into a typed same-host offscreen target":
    let context = newContext()
    context.enableDirectPresentation(
      renderTargets = true,
      computeOutput = false,
      alphaModes = {gcamStraight}
    )
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let compositorNamespace = host.createGpuNamespace(
      "offscreen-compositor",
      GpuResourceBudget(
        persistentBytes: 600_000,
        workUnitsPerFrame: 8,
        maxResources: 16
      )
    )
    let sourceNamespace = host.createGpuNamespace(
      "offscreen-source",
      GpuResourceBudget(persistentBytes: 300_000, maxResources: 4)
    )
    let drawing = host.createDrawingResources(compositorNamespace)
    let compositeUniform = host.createGpuUniform(
      compositorNamespace, uniformDescriptor("u_cbssComposite")
    )
    let uvRectUniform = host.createGpuUniform(
      compositorNamespace, uniformDescriptor("u_cbssUvRect")
    )
    let sampler = host.createGpuSampler(
      compositorNamespace, samplerDescriptor("s_cbssSurface")
    )
    let offscreenTarget = host.createGpuRenderTarget(
      compositorNamespace,
      renderTargetDescriptor(320, 180, label = "offscreen-destination")
    )
    let foreignTarget = host.createGpuRenderTarget(
      sourceNamespace,
      renderTargetDescriptor(320, 180, label = "foreign-destination")
    )
    let staleTarget = host.createGpuRenderTarget(
      compositorNamespace,
      renderTargetDescriptor(320, 180, label = "stale-destination")
    )
    check host.releaseGpuResource(staleTarget)
    let wrongFormatTarget = host.createGpuRenderTarget(
      compositorNamespace,
      renderTargetDescriptor(
        320, 180, format = gtfBgra8, label = "wrong-format-destination"
      )
    )
    var pipelines: array[GpuAlphaMode, GpuResourceHandle]
    pipelines[gcamStraight] = drawing.pipeline
    let compositor = newGpuHostDirectCompositor(
      host,
      GpuHostDirectCompositeMaterial(
        namespace: compositorNamespace,
        pipelines: pipelines,
        vertexBuffer: drawing.vertexBuffer,
        compositeUniform: compositeUniform,
        uvRectUniform: uvRectUniform,
        sampler: sampler,
        vertexCount: 2
      )
    )
    let surface = host.newGpuDirectSurface(
      sourceNamespace, defaultGpuDirectSurfaceConfig(8, 8)
    )
    let source = host.createGpuTexture(
      sourceNamespace,
      textureDescriptor(width = 8, height = 8, usage = {gtuSampled})
    )
    var token = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(source, token)
    host.endGpuFrame(token)
    check surface.collectGpuDirectSurfaceFrame()
    let command = drawGpuDirectSurface(
      NodeId(0), surface, rect(10, 20, 100, 50)
    )
    var offscreenContext = GpuDirectCompositeContext(
      targetKind: gdctOffscreen,
      targetBounds: rect(0, 0, 160, 90),
      offscreenTarget: offscreenTarget,
      pixelScale: 2
    )

    token = host.beginGpuFrame()
    check command.compositeGpuDirectSurface(
      offscreenContext, compositor
    ) == gdcsPresented
    check context.graphicsPassBegins == 1
    check context.drawSubmits == 1
    check context.lastGraphicsPass.renderTarget == offscreenTarget
    check context.lastGraphicsPass.viewport == GpuViewport(
      x: 20, y: 40, width: 200, height: 100
    )
    check context.lastSubmissionResources[0] != 0

    offscreenContext.offscreenTarget = GpuResourceHandle()
    check compositor.capabilities.typedOffscreenTargetRequired
    check not compositor.capabilities.supports(offscreenContext)
    check command.compositeGpuDirectSurface(
      offscreenContext, compositor
    ) == gdcsUnsupported
    offscreenContext.offscreenTarget = foreignTarget
    check command.compositeGpuDirectSurface(
      offscreenContext, compositor
    ) == gdcsUnsupported
    offscreenContext.offscreenTarget = staleTarget
    check command.compositeGpuDirectSurface(
      offscreenContext, compositor
    ) == gdcsUnsupported
    offscreenContext.offscreenTarget = wrongFormatTarget
    check command.compositeGpuDirectSurface(
      offscreenContext, compositor
    ) == gdcsFailed
    offscreenContext.offscreenTarget = offscreenTarget
    offscreenContext.targetBounds = rect(0, 0, 159, 90)
    check command.compositeGpuDirectSurface(
      offscreenContext, compositor
    ) == gdcsUnsupported
    offscreenContext.targetBounds = rect(0, 0, high(float32), 90)
    check command.compositeGpuDirectSurface(
      offscreenContext, compositor
    ) == gdcsUnsupported
    check context.graphicsPassBegins == 1
    check context.drawSubmits == 1
    host.endGpuFrame(token)

    let feedbackSurface = host.newGpuDirectSurface(
      compositorNamespace, defaultGpuDirectSurfaceConfig(320, 180)
    )
    token = host.beginGpuFrame()
    check feedbackSurface.queueGpuDirectSurfaceFrame(offscreenTarget, token)
    host.endGpuFrame(token)
    check feedbackSurface.collectGpuDirectSurfaceFrame()
    let feedbackCommand = drawGpuDirectSurface(
      NodeId(0), feedbackSurface, rect(0, 0, 160, 90)
    )
    offscreenContext.targetBounds = rect(0, 0, 160, 90)
    token = host.beginGpuFrame()
    check feedbackCommand.compositeGpuDirectSurface(
      offscreenContext, compositor
    ) == gdcsUnsupported
    check context.graphicsPassBegins == 1
    check context.drawSubmits == 1
    host.endGpuFrame(token)

    check feedbackSurface.closeGpuDirectSurface()
    check surface.closeGpuDirectSurface()
    host.close()

  test "presentation binding rejects mutable and duplicate-stage sources":
    let context = newContext()
    context.enableDirectPresentation(
      renderTargets = false,
      computeOutput = false,
      alphaModes = {gcamStraight}
    )
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let compositorNamespace = host.createGpuNamespace(
      "binding-compositor",
      GpuResourceBudget(
        persistentBytes: 8192,
        workUnitsPerFrame: 8,
        maxResources: 12
      )
    )
    let sourceNamespace = host.createGpuNamespace(
      "binding-source",
      GpuResourceBudget(persistentBytes: 4096, maxResources: 4)
    )
    let drawing = host.createDrawingResources(compositorNamespace)
    let sampler = host.createGpuSampler(
      compositorNamespace, samplerDescriptor("s_cbssSurface")
    )
    let source = host.createGpuTexture(
      sourceNamespace, textureDescriptor(usage = {gtuSampled})
    )
    let token = host.beginGpuFrame()
    let pass = graphicsPass(width = 1280, height = 720)
    let baseCommand = GpuDrawCommand(
      pipeline: drawing.pipeline,
      vertexBuffer: drawing.vertexBuffer,
      vertexCount: 2
    )
    expect GpuHostError:
      host.submitGpuPresentationDraw(
        compositorNamespace,
        pass,
        baseCommand,
        GpuPresentationTextureBinding(
          stage: 0, sampler: sampler, texture: source
        )
      )
    check context.graphicsPassBegins == 0

    host.retainGpuResourceForPresentation(source)
    var duplicate = baseCommand
    duplicate.bindings.textures = @[
      GpuTextureBinding(stage: 0, sampler: sampler, texture: source)
    ]
    expect GpuHostError:
      host.submitGpuPresentationDraw(
        compositorNamespace,
        pass,
        duplicate,
        GpuPresentationTextureBinding(
          stage: 0, sampler: sampler, texture: source
        )
      )
    check context.graphicsPassBegins == 0
    check host.releaseGpuResourceFromPresentation(source)
    host.endGpuFrame(token)
    host.close()

  test "render targets resolve through the backend only during presentation":
    let context = newContext()
    context.originBottomLeft = true
    context.enableDirectPresentation(
      textures = false,
      renderTargets = true,
      computeOutput = false,
      alphaModes = {gcamStraight}
    )
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let compositorNamespace = host.createGpuNamespace(
      "target-compositor",
      GpuResourceBudget(
        persistentBytes: 8192,
        workUnitsPerFrame: 8,
        maxResources: 12
      )
    )
    let sourceNamespace = host.createGpuNamespace(
      "target-source",
      GpuResourceBudget(persistentBytes: 4096, maxResources: 4)
    )
    let drawing = host.createDrawingResources(compositorNamespace)
    let compositeUniform = host.createGpuUniform(
      compositorNamespace, uniformDescriptor("u_cbssComposite")
    )
    let uvRectUniform = host.createGpuUniform(
      compositorNamespace, uniformDescriptor("u_cbssUvRect")
    )
    let sampler = host.createGpuSampler(
      compositorNamespace, samplerDescriptor("s_cbssSurface")
    )
    var pipelines: array[GpuAlphaMode, GpuResourceHandle]
    pipelines[gcamStraight] = drawing.pipeline
    let compositor = newGpuHostDirectCompositor(
      host,
      GpuHostDirectCompositeMaterial(
        namespace: compositorNamespace,
        pipelines: pipelines,
        vertexBuffer: drawing.vertexBuffer,
        compositeUniform: compositeUniform,
        uvRectUniform: uvRectUniform,
        sampler: sampler,
        vertexCount: 2
      )
    )
    check compositor.capabilities.sourceKinds == {grkRenderTarget}

    let surface = host.newGpuDirectSurface(
      sourceNamespace, defaultGpuDirectSurfaceConfig(8, 8)
    )
    let source = host.createGpuRenderTarget(
      sourceNamespace, renderTargetDescriptor(width = 8, height = 8)
    )
    var token = host.beginGpuFrame()
    check surface.queueGpuDirectSurfaceFrame(source, token)
    host.endGpuFrame(token)
    check surface.collectGpuDirectSurfaceFrame()
    let command = drawGpuDirectSurface(
      NodeId(0), surface, rect(0, 0, 8, 8)
    )

    token = host.beginGpuFrame()
    check command.compositeGpuDirectSurface(
      GpuDirectCompositeContext(
        targetKind: gdctWindow,
        targetBounds: rect(0, 0, 1280, 720),
        pixelScale: 1
      ),
      compositor
    ) == gdcsPresented
    check context.presentationTextureResolves == 1
    check context.lastBindings.textures.len == 1
    check context.lastBindings.textures[0].texture.backendResourceIdValue() >=
      10_000'u64
    check context.lastBindings.uniforms[1].values == @[
      0.0'f32, 1.0'f32, 1.0'f32, 0.0'f32
    ]
    host.endGpuFrame(token)

    check surface.closeGpuDirectSurface()
    host.close()

  test "construction and unsupported geometry fail before backend submission":
    block computeOnly:
      let context = newContext()
      context.enableDirectPresentation(
        renderTargets = false,
        computeOutput = false,
        alphaModes = {gcamStraight}
      )
      let host = openGpuHost(context.backend, ghoOwned)
      expect ValueError:
        discard newGpuHostDirectCompositor(
          host, GpuHostDirectCompositeMaterial()
        )
      host.close()

    block incompleteMaterial:
      let context = newContext()
      context.enableDirectPresentation(
        renderTargets = false,
        computeOutput = false,
        alphaModes = {gcamStraight}
      )
      let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
      expect ValueError:
        discard newGpuHostDirectCompositor(
          host, GpuHostDirectCompositeMaterial(vertexCount: 6)
        )
      host.close()

    block incompatibleBindings:
      let context = newContext()
      context.enableDirectPresentation(
        renderTargets = false,
        computeOutput = false,
        alphaModes = {gcamStraight}
      )
      let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
      let namespace = host.createGpuNamespace(
        "invalid-binding-compositor",
        GpuResourceBudget(
          persistentBytes: 8192,
          workUnitsPerFrame: 8,
          maxResources: 16
        )
      )
      let drawing = host.createDrawingResources(namespace)
      let wrongCompositeUniform = host.createGpuUniform(
        namespace, uniformDescriptor("u_wrongComposite")
      )
      let compositeUniform = host.createGpuUniform(
        namespace, uniformDescriptor("u_cbssComposite")
      )
      let uvRectUniform = host.createGpuUniform(
        namespace, uniformDescriptor("u_cbssUvRect")
      )
      let shortClipMasksUniform = host.createGpuUniform(
        namespace,
        uniformDescriptor(
          "u_cbssClipMasks",
          arrayLength = gpuHostDirectCompositeClipUniformArrayLength - 1
        )
      )
      let sampler = host.createGpuSampler(
        namespace, samplerDescriptor("s_cbssSurface")
      )
      var repeating = samplerDescriptor("s_cbssSurface")
      repeating.addressU = gsamRepeat
      let repeatingSampler = host.createGpuSampler(namespace, repeating)
      var pipelines: array[GpuAlphaMode, GpuResourceHandle]
      pipelines[gcamStraight] = drawing.pipeline
      var maskedPipelines: array[GpuAlphaMode, GpuResourceHandle]
      maskedPipelines[gcamStraight] = drawing.pipeline
      expect ValueError:
        discard newGpuHostDirectCompositor(
          host,
          GpuHostDirectCompositeMaterial(
            namespace: namespace,
            pipelines: pipelines,
            vertexBuffer: drawing.vertexBuffer,
            compositeUniform: wrongCompositeUniform,
            uvRectUniform: uvRectUniform,
            sampler: sampler,
            vertexCount: 2
          )
        )
      expect ValueError:
        discard newGpuHostDirectCompositor(
          host,
          GpuHostDirectCompositeMaterial(
            namespace: namespace,
            pipelines: pipelines,
            maskedPipelines: maskedPipelines,
            vertexBuffer: drawing.vertexBuffer,
            compositeUniform: compositeUniform,
            uvRectUniform: uvRectUniform,
            sampler: sampler,
            vertexCount: 2
          )
        )
      expect ValueError:
        discard newGpuHostDirectCompositor(
          host,
          GpuHostDirectCompositeMaterial(
            namespace: namespace,
            pipelines: pipelines,
            maskedPipelines: maskedPipelines,
            vertexBuffer: drawing.vertexBuffer,
            compositeUniform: compositeUniform,
            uvRectUniform: uvRectUniform,
            clipMasksUniform: shortClipMasksUniform,
            sampler: sampler,
            vertexCount: 2
          )
        )
      expect ValueError:
        discard newGpuHostDirectCompositor(
          host,
          GpuHostDirectCompositeMaterial(
            namespace: namespace,
            pipelines: pipelines,
            vertexBuffer: drawing.vertexBuffer,
            compositeUniform: compositeUniform,
            uvRectUniform: uvRectUniform,
            sampler: repeatingSampler,
            vertexCount: 2
          )
        )
      host.close()

    block roundedClip:
      let context = newContext()
      context.enableDirectPresentation(
        renderTargets = false,
        computeOutput = false,
        alphaModes = {gcamStraight}
      )
      let host = openGpuHost(
        context.backend,
        ghoOwned,
        GpuHostConfig(width: 1920, height: 1080, presentation: true)
      )
      let compositorNamespace = host.createGpuNamespace(
        "rounded-compositor",
        GpuResourceBudget(
          persistentBytes: 8192,
          workUnitsPerFrame: 8,
          maxResources: 12
        )
      )
      let sourceNamespace = host.createGpuNamespace(
        "rounded-source",
        GpuResourceBudget(persistentBytes: 4096, maxResources: 4)
      )
      let drawing = host.createDrawingResources(compositorNamespace)
      let compositeUniform = host.createGpuUniform(
        compositorNamespace, uniformDescriptor("u_cbssComposite")
      )
      let uvRectUniform = host.createGpuUniform(
        compositorNamespace, uniformDescriptor("u_cbssUvRect")
      )
      let clipMasksUniform = host.createGpuUniform(
        compositorNamespace,
        uniformDescriptor(
          "u_cbssClipMasks",
          arrayLength = gpuHostDirectCompositeClipUniformArrayLength
        )
      )
      let sampler = host.createGpuSampler(
        compositorNamespace, samplerDescriptor("s_cbssSurface")
      )
      var pipelines: array[GpuAlphaMode, GpuResourceHandle]
      pipelines[gcamStraight] = drawing.pipeline
      var maskedPipelines: array[GpuAlphaMode, GpuResourceHandle]
      maskedPipelines[gcamStraight] = drawing.pipeline
      let compositor = newGpuHostDirectCompositor(
        host,
        GpuHostDirectCompositeMaterial(
          namespace: compositorNamespace,
          pipelines: pipelines,
          maskedPipelines: maskedPipelines,
          vertexBuffer: drawing.vertexBuffer,
          compositeUniform: compositeUniform,
          uvRectUniform: uvRectUniform,
          clipMasksUniform: clipMasksUniform,
          sampler: sampler,
          vertexCount: 2
        )
      )
      check compositor.capabilities.clipMaskSupported
      let surface = host.newGpuDirectSurface(
        sourceNamespace, defaultGpuDirectSurfaceConfig(8, 8)
      )
      let source = host.createGpuTexture(
        sourceNamespace,
        textureDescriptor(width = 8, height = 8, usage = {gtuSampled})
      )
      var token = host.beginGpuFrame()
      check surface.queueGpuDirectSurfaceFrame(source, token)
      host.endGpuFrame(token)
      check surface.collectGpuDirectSurfaceFrame()
      let command = drawGpuDirectSurface(
        NodeId(0), surface, rect(0, 0, 8, 8)
      )
      var roundedContext = GpuDirectCompositeContext(
        targetKind: gdctWindow,
        targetBounds: rect(0, 0, 1280, 720),
        clipBounds: some(rect(0, 0, 8, 8)),
        pixelScale: 1.5
      )
      check roundedContext.addGpuDirectClipMask(
        gpuDirectClipMask(rect(1, 2, 6, 4), 2)
      )
      check roundedContext.addGpuDirectClipMask(
        gpuDirectClipMask(rect(2, 1, 4, 6), 1)
      )
      token = host.beginGpuFrame()
      check command.compositeGpuDirectSurface(
        roundedContext,
        compositor
      ) == gdcsPresented
      check context.graphicsPassBegins == 1
      check context.drawSubmits == 1
      check context.lastBindings.uniforms.len == 3
      let clipValues = context.lastBindings.uniforms[2].values
      check clipValues.len ==
        int(gpuHostDirectCompositeClipUniformArrayLength) * 4
      check clipValues[0 .. 3] == @[2.0'f32, 8.0'f32, 8.0'f32, 1.5'f32]
      check clipValues[4 .. 8] == @[
        1.0'f32, 2.0'f32, 7.0'f32, 6.0'f32, 2.0'f32
      ]
      check clipValues[12 .. 16] == @[
        2.0'f32, 1.0'f32, 6.0'f32, 7.0'f32, 1.0'f32
      ]
      host.endGpuFrame(token)

      roundedContext.clipBounds = some(rect(0, 0, 9, 9))
      let fractional = drawGpuDirectSurface(
        NodeId(0), surface, rect(0.25, 0.25, 8, 8)
      )
      token = host.beginGpuFrame()
      check fractional.compositeGpuDirectSurface(
        roundedContext, compositor
      ) == gdcsPresented
      check context.lastGraphicsPass.viewport == GpuViewport(
        x: 0, y: 0, width: 13, height: 13
      )
      let fractionalClipValues = context.lastBindings.uniforms[2].values
      check abs(fractionalClipValues[1] - (13.0'f32 / 1.5'f32)) <
        0.000001'f32
      check fractionalClipValues[4] == 1.0'f32
      check fractionalClipValues[5] == 2.0'f32
      host.endGpuFrame(token)

      check surface.closeGpuDirectSurface()
      host.close()


gpuSuite "GPU instanced draws":
  test "filtered Motion Scene display retries revisions and refreshes a static scene":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("motion-filtered",
      GpuResourceBudget(persistentBytes: 65536,
        readbackBytesPerFrame: 1024,
        workUnitsPerFrame: 8, maxResources: 32))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8], sourceHash: source.gpuShaderSourceHash())
    let matrix = host.newGpuColorMatrixMaterial(namespace,
      artifact(gpuColorMatrixVertexSource()),
      artifact(gpuColorMatrixFragmentSource()))
    let chain = host.newGpuFilterChain(namespace,
      [opacityStage(0.5'f32)], colorMatrix = matrix)
    let scene = newMotionScene(motionSceneSnapshot(size(8, 8), [
      motionRect(MotionObjectId(1), rect(1, 1, 3, 3), rgb(1, 0, 0))]))
    var config = defaultGpuMotionSceneFilterDisplayConfig(8, 8)
    config.bufferCount = 2
    config.fallback = gdsfRequireHybrid
    var wrong = config
    wrong.width = 7
    expect ValueError:
      discard host.newGpuMotionSceneFilterDisplay(namespace, scene,
        chain, wrong, artifact(gpuMotionRectVertexSource()),
        artifact(gpuMotionRectFragmentSource()))
    let resourcesBefore = host.gpuNamespaceUsage(namespace).resourceCount
    var wrongVertex = artifact(gpuMotionRectVertexSource())
    inc wrongVertex.sourceHash
    expect ValueError:
      discard host.newGpuMotionSceneFilterDisplay(namespace, scene,
        chain, config, wrongVertex,
        artifact(gpuMotionRectFragmentSource()))
    check host.gpuNamespaceUsage(namespace).resourceCount == resourcesBefore
    let renderer = host.newGpuMotionSceneFilterDisplay(namespace, scene,
      chain, config, artifact(gpuMotionRectVertexSource()),
      artifact(gpuMotionRectFragmentSource()))
    check renderer.displaySurface().path == gdspHybrid
    let ui = initUiRoot()
    let view = ui.gpuMotionSceneFilterDisplay(renderer)
    discard ui.consumeInvalidation()
    check view.publish()
    check not view.publish()
    check context.drawSubmits == 2
    discard scene.replaceSnapshot(motionSceneSnapshot(size(8, 8), [
      motionRect(MotionObjectId(1), rect(2, 1, 3, 3), rgb(0, 1, 0))]))
    check view.publish()
    check context.drawSubmits == 4
    discard scene.replaceSnapshot(motionSceneSnapshot(size(8, 8), [
      motionRect(MotionObjectId(1), rect(3, 1, 3, 3), rgb(0, 0, 1))]))
    check not view.publish()
    check context.drawSubmits == 4
    context.readbackReady = true
    check view.collectGpuFrame()
    check ui.consumeInvalidation().domains == {ddPaint}
    check context.drawSubmits == 6
    check view.collectGpuFrame()
    discard ui.consumeInvalidation()
    renderer.requestRefresh()
    check renderer.hasUnqueuedRevision()
    check view.publish()
    check context.drawSubmits == 8
    check view.collectGpuFrame()
    discard ui.consumeInvalidation()
    let replacement = host.newGpuFilterChain(namespace,
      [opacityStage(0.25'f32)], colorMatrix = matrix)
    check renderer.replaceFilterChain(replacement)
    check view.publish()
    check view.collectGpuFrame()
    let timeline = newMotionTimeline(scene, [motionTrack(MotionObjectId(1),
      mspX, [FloatKeyframe(offset: 0, value: 3),
        FloatKeyframe(offset: 1, value: 4)])], 1, 0)
    var scheduler = initFrameScheduler()
    check timeline.advance(view, scheduler, 0.5)
    check scheduler.nextDeadline.isSome
    check view.collectGpuFrame(scheduler, 0.51)
    check scheduler.consumeDirty() == {ddPaint}
    check renderer.close()
    check not view.valid
    matrix.release()
    check host.gpuNamespaceUsage(namespace).resourceCount == 0
    check host.closeGpuNamespace(namespace)
    host.close()

  test "filtered Motion Scene discards rejected output on every display path":
    for fallback in [gdsfRequireDirect, gdsfRequireReadback, gdsfRequireHybrid]:
      let context = newContext()
      context.enableDirectPresentation(maxBuffers = 2)
      context.deferReadbackWrites = true
      let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
      let namespace = host.createGpuNamespace("motion-filtered-rejected",
        GpuResourceBudget(persistentBytes: 65536,
          readbackBytesPerFrame: 1024,
          workUnitsPerFrame: 8, maxResources: 32))
      proc artifact(source: GpuShaderSource): GpuShaderArtifact =
        GpuShaderArtifact(
          descriptor: GpuShaderDescriptor(stage: source.stage),
          bindingLayout: source.gpuShaderBindingLayout(),
          bytecode: @[1'u8], sourceHash: source.gpuShaderSourceHash())
      let matrix = host.newGpuColorMatrixMaterial(namespace,
        artifact(gpuColorMatrixVertexSource()),
        artifact(gpuColorMatrixFragmentSource()))
      let chain = host.newGpuFilterChain(namespace,
        [opacityStage(0.5'f32)], colorMatrix = matrix)
      let scene = newMotionScene(motionSceneSnapshot(size(8, 8), [
        motionRect(MotionObjectId(1), rect(1, 1, 3, 3), rgb(1, 0, 0))]))
      var config = defaultGpuMotionSceneFilterDisplayConfig(8, 8)
      config.bufferCount = 2
      config.fallback = fallback
      let renderer = host.newGpuMotionSceneFilterDisplay(namespace, scene,
        chain, config, artifact(gpuMotionRectVertexSource()),
        artifact(gpuMotionRectFragmentSource()))
      let display = renderer.displaySurface()
      let direct = display.directSurface()
      let canvas = display.readbackSurface()
      let ui = initUiRoot()
      let view = ui.gpuMotionSceneFilterDisplay(renderer)
      discard ui.consumeInvalidation()
      context.readbackSeed = 10
      require view.publish()

      discard scene.replaceSnapshot(motionSceneSnapshot(size(8, 8), []))
      context.readbackSeed = 20
      context.endStatus = gbsFailed
      expect GpuHostError:
        discard view.publish()
      check renderer.hasUnqueuedRevision()
      check not ui.hasPendingInvalidation
      if not direct.isNil:
        check direct.pendingFrameCount == 1
      if not canvas.isNil:
        check canvas.pendingFrameCount == 2

      # A later successful boundary and ready readbacks cannot publish the
      # rejected frame. Collect without automatically resubmitting the scene.
      context.endStatus = gbsOk
      let progress = host.beginGpuFrame()
      host.endGpuFrame(progress)
      context.readbackReady = true
      check view.attachment.collectGpuFrame()
      check ui.consumeInvalidation().domains == {ddPaint}
      if not direct.isNil:
        check direct.presentedRevision == 1
      if not canvas.isNil:
        check canvas.pendingFrameCount == 0
        check canvas.rasterSurface().pixels[3] == 13'u8
      check not view.attachment.collectGpuFrame()
      check not ui.hasPendingInvalidation

      context.readbackSeed = 40
      check view.publish()
      check view.collectGpuFrame()
      check ui.consumeInvalidation().domains == {ddPaint}
      if not direct.isNil:
        check direct.presentedRevision == 2
      if not canvas.isNil:
        check canvas.rasterSurface().pixels[3] == 43'u8
      check not renderer.hasUnqueuedRevision()
      check renderer.close()
      matrix.release()
      check host.gpuNamespaceUsage(namespace).resourceCount == 0
      check host.closeGpuNamespace(namespace)
      host.close()

  test "direct Motion Scene UI presents revisions without readback or target reuse":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("motion-direct",
      GpuResourceBudget(persistentBytes: 65536,
        workUnitsPerFrame: 6, maxResources: 10))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8], sourceHash: source.gpuShaderSourceHash())
    let vertex = artifact(gpuMotionRectVertexSource())
    let fragment = artifact(gpuMotionRectFragmentSource())
    let scene = newMotionScene(motionSceneSnapshot(size(8, 8), [
      motionRect(MotionObjectId(1), rect(1, 1, 4, 4), rgb(1, 0, 0))]))
    var config = defaultGpuMotionSceneDirectConfig(8, 8)
    config.bufferCount = 2
    var wrongSize = config
    wrongSize.width = 7
    expect ValueError:
      discard host.newGpuMotionSceneDirect(namespace, scene, wrongSize,
        vertex, fragment)
    var wrongAlpha = config
    wrongAlpha.alphaMode = gcamStraight
    expect ValueError:
      discard host.newGpuMotionSceneDirect(namespace, scene, wrongAlpha,
        vertex, fragment)
    check host.gpuNamespaceUsage(namespace).resourceCount == 0
    let tightNamespace = host.createGpuNamespace("motion-direct-budget",
      GpuResourceBudget(persistentBytes: 65536,
        workUnitsPerFrame: 6, maxResources: 5))
    expect GpuHostError:
      discard host.newGpuMotionSceneDirect(tightNamespace, scene, config,
        vertex, fragment)
    check host.gpuNamespaceUsage(tightNamespace).resourceCount == 0
    check host.closeGpuNamespace(tightNamespace)
    let targetCreatesBefore = context.renderTargetCreates
    let renderer = host.newGpuMotionSceneDirect(namespace, scene, config,
      vertex, fragment)
    let ui = initUiRoot()
    let view = ui.gpuMotionSceneDirect(renderer)
    discard ui.consumeInvalidation()
    check view.publish()
    check not view.publish()
    check context.drawSubmits == 1
    check context.renderTargetCreates == targetCreatesBefore + 2
    check context.readbackRequests == 0
    check context.textureCopies == 0
    check view.collectGpuFrame()
    check ui.consumeInvalidation().domains == {ddPaint}
    var first = renderer.surface().acquireGpuDirectSurfaceFrame().get
    check not renderer.close()

    discard scene.replaceSnapshot(motionSceneSnapshot(size(8, 8), []))
    check view.publish()
    check context.graphicsPassTouches == 1
    check view.collectGpuFrame()
    check ui.consumeInvalidation().domains == {ddPaint}
    check renderer.surface().retainedFrameCount() == 2
    discard scene.replaceSnapshot(motionSceneSnapshot(size(8, 8), [
      motionRect(MotionObjectId(1), rect(2, 2, 3, 3), rgb(0, 1, 0))]))
    check not view.publish() # A leased older target prevents reuse.
    check context.drawSubmits == 1
    check first.release()
    check not view.collectGpuFrame() # Collection retries the newest revision.
    check context.drawSubmits == 2
    check view.collectGpuFrame()
    check ui.consumeInvalidation().domains == {ddPaint}
    check renderer.surface().presentedRevision == 3
    let closingFrame = host.beginGpuFrame()
    check not renderer.close()
    host.endGpuFrame(closingFrame)
    check view.valid
    let mirror = host.mirrorGpuDirectFrame(namespace, renderer.surface())
    let usage = host.gpuNamespaceUsage(namespace)
    check not renderer.close()
    check view.valid
    check renderer.surface().presentedRevision == 3
    check host.gpuNamespaceUsage(namespace).resourceCount == usage.resourceCount
    check host.gpuNamespaceUsage(namespace).persistentBytes == usage.persistentBytes
    check mirror.closeGpuDirectSurface()
    check renderer.close()
    check not view.valid
    check host.gpuNamespaceUsage(namespace).resourceCount == 0
    check host.closeGpuNamespace(namespace)
    host.close()

  test "direct Motion Scene preserves a pending frame when its replacement fails":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("motion-direct-failed-replacement",
      GpuResourceBudget(persistentBytes: 65536,
        workUnitsPerFrame: 6, maxResources: 10))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8], sourceHash: source.gpuShaderSourceHash())
    let scene = newMotionScene(motionSceneSnapshot(size(8, 8), [
      motionRect(MotionObjectId(1), rect(1, 1, 4, 4), rgb(1, 0, 0))]))
    var config = defaultGpuMotionSceneDirectConfig(8, 8)
    config.bufferCount = 2
    let renderer = host.newGpuMotionSceneDirect(namespace, scene, config,
      artifact(gpuMotionRectVertexSource()), artifact(gpuMotionRectFragmentSource()))
    let surface = renderer.surface()
    let ui = initUiRoot()
    let view = ui.gpuMotionSceneDirect(renderer)
    discard ui.consumeInvalidation()
    require view.publish()
    let firstTarget = context.lastGraphicsPass.renderTarget

    discard scene.replaceSnapshot(motionSceneSnapshot(size(8, 8), []))
    context.touchGraphicsPassStatus = gbsFailed
    expect GpuHostError:
      discard view.publish()
    let replacement = context.lastGraphicsPass.renderTarget
    check replacement != firstTarget
    check host.isGpuResourcePresentationRetained(firstTarget)
    check surface.pendingFrameCount == 1

    context.touchGraphicsPassStatus = gbsOk
    context.endStatus = gbsFailed
    expect GpuHostError:
      discard view.publish()
    check not host.hasActiveGpuFrame()
    check host.isGpuResourcePresentationRetained(firstTarget)
    check not host.isGpuResourcePresentationRetained(replacement)
    check surface.pendingFrameCount == 1
    check not ui.hasPendingInvalidation
    check renderer.hasUnqueuedRevision()

    context.endStatus = gbsOk
    check view.collectGpuFrame() # Present the previous frame and retry the latest.
    check surface.presentedRevision == 1
    check surface.pendingFrameCount == 1
    check ui.consumeInvalidation().domains == {ddPaint}
    check view.collectGpuFrame()
    check surface.presentedRevision == 2
    check surface.pendingFrameCount == 0
    check not host.isGpuResourcePresentationRetained(firstTarget)
    check ui.consumeInvalidation().domains == {ddPaint}
    check not renderer.hasUnqueuedRevision()
    check renderer.close()
    check host.gpuNamespaceUsage(namespace).resourceCount == 0
    check host.closeGpuNamespace(namespace)
    host.close()

  test "Motion Timeline retries direct presentation after a leased frame retires":
    let context = newContext()
    context.enableDirectPresentation(maxBuffers = 2)
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("motion-timeline-direct",
      GpuResourceBudget(persistentBytes: 65536,
        workUnitsPerFrame: 6, maxResources: 10))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8], sourceHash: source.gpuShaderSourceHash())
    let scene = newMotionScene(motionSceneSnapshot(size(8, 8), [
      motionRect(MotionObjectId(1), rect(1, 1, 2, 2), rgb(1, 0, 0))]))
    let timeline = newMotionTimeline(scene, [motionTrack(MotionObjectId(1),
      mspX, [FloatKeyframe(offset: 0, value: 1),
        FloatKeyframe(offset: 1, value: 5)])], 1, 0)
    var config = defaultGpuMotionSceneDirectConfig(8, 8)
    config.bufferCount = 2
    let renderer = host.newGpuMotionSceneDirect(namespace, scene, config,
      artifact(gpuMotionRectVertexSource()),
      artifact(gpuMotionRectFragmentSource()))
    let ui = initUiRoot()
    let view = ui.gpuMotionSceneDirect(renderer)
    discard ui.consumeInvalidation()
    var scheduler = initFrameScheduler()
    scheduler.requestDeadline(0.6)
    check timeline.advance(view, scheduler, 0.5)
    check scheduler.nextDeadline.get < 0.6
    check scheduler.consumeDirty() == {}
    check not ui.hasPendingInvalidation
    check view.collectGpuFrame(scheduler, 0.51)
    check scheduler.consumeDirty() == {ddPaint}
    check ui.consumeInvalidation().domains == {ddPaint}
    var first = renderer.surface().acquireGpuDirectSurfaceFrame().get

    scheduler.clearDeadline()
    check timeline.advance(view, scheduler, 0.75)
    check view.collectGpuFrame(scheduler, 0.76)
    check scheduler.consumeDirty() == {ddPaint}
    check ui.consumeInvalidation().domains == {ddPaint}
    check renderer.surface().retainedFrameCount() == 2

    scheduler.clearDeadline()
    check not timeline.advance(view, scheduler, 1.0)
    check timeline.state == mtsFinished
    check renderer.hasUnqueuedRevision()
    check scheduler.nextDeadline.isSome
    check scheduler.consumeDirty() == {}
    scheduler.clearDeadline()
    check not view.collectGpuFrame(scheduler, 1.01)
    check scheduler.nextDeadline.isSome
    check not ui.hasPendingInvalidation
    check context.drawSubmits == 2

    check first.release()
    scheduler.clearDeadline()
    check not view.collectGpuFrame(scheduler, 1.02)
    check context.drawSubmits == 3
    check scheduler.nextDeadline.isSome
    scheduler.clearDeadline()
    check view.collectGpuFrame(scheduler, 1.03)
    check scheduler.consumeDirty() == {ddPaint}
    check ui.consumeInvalidation().domains == {ddPaint}
    check not renderer.hasUnqueuedRevision()
    check scheduler.nextDeadline.isNone
    check context.readbackRequests == 0
    check not timeline.advance(view, scheduler, 1.1)
    check scheduler.nextDeadline.isNone
    check renderer.close()
    check host.closeGpuNamespace(namespace)
    host.close()

  test "Motion Timeline schedules GPU publication only after readback":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("motion-timeline-gpu",
      GpuResourceBudget(persistentBytes: 65536,
        readbackBytesPerFrame: 256, workUnitsPerFrame: 6,
        maxResources: 10))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8], sourceHash: source.gpuShaderSourceHash())
    let scene = newMotionScene(motionSceneSnapshot(size(8, 8), [
      motionRect(MotionObjectId(1), rect(1, 1, 2, 2), rgb(1, 0, 0))]))
    let timeline = newMotionTimeline(scene, [motionTrack(MotionObjectId(1),
      mspX, [FloatKeyframe(offset: 0, value: 1),
        FloatKeyframe(offset: 1, value: 5)])], 1, 0)
    var config = defaultGpuMotionSceneCanvasConfig(8, 8)
    config.readbackSlots = 1
    let renderer = host.newGpuMotionSceneCanvas(namespace, scene, config,
      artifact(gpuMotionRectVertexSource()),
      artifact(gpuMotionRectFragmentSource()))
    let ui = initUiRoot()
    let view = ui.gpuMotionScene(renderer)
    discard ui.consumeInvalidation()
    var scheduler = initFrameScheduler()
    scheduler.requestDeadline(0.6)
    check timeline.advance(view, scheduler, 0.5)
    check context.drawSubmits == 1
    check scheduler.consumeDirty() == {}
    check not ui.hasPendingInvalidation
    check scheduler.nextDeadline.get < 0.6
    scheduler.clearDeadline()
    check not view.collectGpuFrame(scheduler, 0.51)
    check scheduler.nextDeadline.isSome
    check scheduler.consumeDirty() == {}

    scheduler.clearDeadline()
    check not timeline.advance(view, scheduler, 0.75)
    check context.drawSubmits == 1
    check scheduler.consumeDirty() == {}
    context.readbackReady = true
    check not view.collectGpuFrame(scheduler, 0.76)
    check context.drawSubmits == 2
    check not ui.hasPendingInvalidation
    check view.collectGpuFrame(scheduler, 0.78)
    check scheduler.consumeDirty() == {ddPaint}
    check ui.consumeInvalidation().domains == {ddPaint}

    scheduler.clearDeadline()
    check timeline.advance(view, scheduler, 1.0)
    check timeline.state == mtsFinished
    check scheduler.nextDeadline.isSome
    check scheduler.consumeDirty() == {}
    check view.collectGpuFrame(scheduler, 1.02)
    check scheduler.consumeDirty() == {ddPaint}
    discard ui.consumeInvalidation()
    scheduler.clearDeadline()
    check not timeline.advance(view, scheduler, 1.1)
    check scheduler.nextDeadline.isNone
    check scheduler.consumeDirty() == {}
    check renderer.close()
    check host.closeGpuNamespace(namespace)
    host.close()

  test "GPU Motion Scene UI publishes changed and empty revisions":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("motion-canvas",
      GpuResourceBudget(persistentBytes: 65536,
        readbackBytesPerFrame: 256, workUnitsPerFrame: 6,
        maxResources: 10))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8], sourceHash: source.gpuShaderSourceHash())
    let scene = newMotionScene(motionSceneSnapshot(size(8, 8), [
      motionRect(MotionObjectId(1), rect(1, 1, 4, 4), rgb(1, 0, 0))]))
    var config = defaultGpuMotionSceneCanvasConfig(8, 8)
    config.readbackSlots = 1
    var wrongSize = config
    wrongSize.width = 7
    expect ValueError:
      discard host.newGpuMotionSceneCanvas(namespace, scene, wrongSize,
        artifact(gpuMotionRectVertexSource()),
        artifact(gpuMotionRectFragmentSource()))
    var wrongAlpha = config
    wrongAlpha.alphaMode = gcamStraight
    expect ValueError:
      discard host.newGpuMotionSceneCanvas(namespace, scene, wrongAlpha,
        artifact(gpuMotionRectVertexSource()),
        artifact(gpuMotionRectFragmentSource()))
    check host.gpuNamespaceUsage(namespace).resourceCount == 0
    let renderer = host.newGpuMotionSceneCanvas(namespace, scene, config,
      artifact(gpuMotionRectVertexSource()),
      artifact(gpuMotionRectFragmentSource()))
    let ui = initUiRoot()
    let handle = ui.gpuMotionScene(renderer)
    discard ui.consumeInvalidation()
    check handle.publish()
    check context.drawSubmits == 1
    check context.graphicsPassTouches == 0
    check not handle.publish()
    check not renderer.close() # Pending readback retains its slot.

    discard scene.replaceSnapshot(motionSceneSnapshot(size(8, 8), []))
    check not handle.publish() # Backpressure cancels the old publication.
    context.readbackReady = true
    check not handle.collectGpuFrame()
    check context.graphicsPassTouches == 1
    check context.drawSubmits == 1
    check not ui.hasPendingInvalidation
    check handle.collectGpuFrame()
    let invalidation = ui.consumeInvalidation()
    check invalidation.domains == {ddPaint}
    check invalidation.roots == @[handle.nodeHandle.id]
    check not handle.publish()
    check renderer.close()
    check not handle.valid
    check host.gpuNamespaceUsage(namespace).resourceCount == 0
    check host.closeGpuNamespace(namespace)
    host.close()

  test "Motion Scene Canvas preserves a pending frame when its replacement fails":
    let context = newContext()
    context.deferReadbackWrites = true
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("motion-canvas-failed-replacement",
      GpuResourceBudget(persistentBytes: 65536, readbackBytesPerFrame: 256,
        workUnitsPerFrame: 6, maxResources: 12))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8], sourceHash: source.gpuShaderSourceHash())
    let scene = newMotionScene(motionSceneSnapshot(size(8, 8), [
      motionRect(MotionObjectId(1), rect(1, 1, 4, 4), rgb(1, 0, 0))]))
    var config = defaultGpuMotionSceneCanvasConfig(8, 8)
    config.readbackSlots = 2
    let renderer = host.newGpuMotionSceneCanvas(namespace, scene, config,
      artifact(gpuMotionRectVertexSource()), artifact(gpuMotionRectFragmentSource()))
    let canvas = renderer.canvas()
    require renderer.queueFrame()
    discard scene.replaceSnapshot(motionSceneSnapshot(size(8, 8), []))
    context.requestReadbackStatus = gbsFailed
    expect GpuHostError:
      discard renderer.queueFrame()
    check canvas.queuedFrameNumber == 1
    check canvas.pendingFrameCount == 1
    check not host.hasActiveGpuFrame()

    context.requestReadbackStatus = gbsOk
    context.endStatus = gbsFailed
    expect GpuHostError:
      discard renderer.queueFrame()
    check canvas.queuedFrameNumber == 2
    check canvas.pendingFrameCount == 2
    check not host.hasActiveGpuFrame()

    context.readbackReady = true
    check renderer.collectFrame()
    check canvas.completedFrameNumber == 2
    check canvas.rasterSurface.pixels[0 .. 3] == @[0'u8, 85, 170, 3]

    context.endStatus = gbsOk
    require renderer.queueFrame()
    check renderer.collectFrame()
    check canvas.completedFrameNumber == 3
    check canvas.rasterSurface.pixels[0 .. 3] == @[102'u8, 153, 204, 5]
    check not renderer.queueFrame()
    check renderer.close()
    check host.gpuNamespaceUsage(namespace).resourceCount == 0
    check host.closeGpuNamespace(namespace)
    host.close()

  test "Motion Scene material owns its pipeline and submits synchronized batches":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("motion-material", GpuResourceBudget(
      persistentBytes: 65536, workUnitsPerFrame: 2, maxResources: 8))
    let vertexSource = gpuMotionRectVertexSource()
    let fragmentSource = gpuMotionRectFragmentSource()
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8],
        sourceHash: source.gpuShaderSourceHash())
    let vertex = artifact(vertexSource)
    let fragment = artifact(fragmentSource)
    var wrong = vertex
    inc wrong.sourceHash
    expect ValueError:
      discard host.newGpuMotionRectMaterial(namespace, wrong, fragment)
    check context.shaderCreates == 0

    context.createGraphicsPipelineStatus = gbsFailed
    expect GpuHostError:
      discard host.newGpuMotionRectMaterial(namespace, vertex, fragment)
    check host.gpuNamespaceUsage(namespace).resourceCount == 0
    check context.resourceDestroys == 2
    context.createGraphicsPipelineStatus = gbsOk

    let material = host.newGpuMotionRectMaterial(namespace, vertex, fragment)
    check context.shaderCreates == 4
    check context.graphicsPipelineCreates == 2
    check context.bufferCreates == 1
    check context.lastGraphicsPipeline.instanceDataVec4Count ==
      gpuMotionRectVec4Count
    check context.lastGraphicsPipeline.blend ==
      premultipliedAlphaGpuBlendState()
    let target = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(width = 64, height = 64))
    let scene = newMotionScene(motionSceneSnapshot(size(64, 64), [
      motionRect(MotionObjectId(1), rect(3, 4, 12, 10), rgb(1, 0, 0))]))
    let batch = newGpuMotionRectBatch()
    check batch.sync(host, namespace, scene)
    let pass = graphicsPass(64, 64, target)
    let first = host.beginGpuFrame()
    check material.submit(batch, pass)
    check context.lastDrawCommand.instances.instanceCount == 1
    check context.lastDrawCommand.vertexCount == 4
    host.endGpuFrame(first)

    discard scene.replaceSnapshot(motionSceneSnapshot(size(64, 64), [
      motionRect(MotionObjectId(1), rect(8, 4, 12, 10), rgb(1, 0, 0))]))
    let stale = host.beginGpuFrame()
    expect ValueError:
      discard material.submit(batch, pass)
    host.endGpuFrame(stale)
    check batch.sync(host, namespace, scene)
    let second = host.beginGpuFrame()
    check material.submit(batch, pass)
    host.endGpuFrame(second)
    check context.drawSubmits == 2

    let empty = newMotionScene(motionSceneSnapshot(size(64, 64), []))
    let emptyBatch = newGpuMotionRectBatch()
    check not emptyBatch.sync(host, namespace, empty)
    let idle = host.beginGpuFrame()
    check not material.submit(emptyBatch, pass)
    host.endGpuFrame(idle)
    check context.drawSubmits == 2
    emptyBatch.release()
    batch.release()
    check host.releaseGpuResource(target)
    material.release()
    check material.isClosed
    material.release()
    check host.gpuNamespaceUsage(namespace).resourceCount == 0
    check host.closeGpuNamespace(namespace)
    host.close()

  test "Motion Scene images and shapes share one ordered GPU pass":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("motion-images", GpuResourceBudget(
      persistentBytes: 65536, workUnitsPerFrame: 8, maxResources: 16))
    proc artifact(source: GpuShaderSource): GpuShaderArtifact =
      GpuShaderArtifact(
        descriptor: GpuShaderDescriptor(stage: source.stage),
        bindingLayout: source.gpuShaderBindingLayout(),
        bytecode: @[1'u8], sourceHash: source.gpuShaderSourceHash())
    let vertex = artifact(gpuMotionRectVertexSource())
    let shapes = host.newGpuMotionRectMaterial(namespace, vertex,
      artifact(gpuMotionRectFragmentSource()))
    let images = host.newGpuMotionImageMaterial(namespace, vertex,
      artifact(gpuMotionImageFragmentSource()))
    let target = host.createGpuRenderTarget(namespace,
      renderTargetDescriptor(width = 16, height = 16))
    let asset = newMotionImageAsset(2, 1,
      @[255'u8, 0, 0, 128, 0, 255, 0, 255])
    let scene = newMotionScene(motionSceneSnapshot(size(16, 16), [
      motionRect(MotionObjectId(1), rect(0, 0, 16, 16), rgb(0, 0, 1)),
      motionImage(MotionObjectId(2), rect(2, 2, 4, 4), asset),
      motionSprite(MotionObjectId(3), rect(6, 2, 4, 4), asset,
        rasterRegion(1, 0, 1, 1), tint = rgba(1, 0.5, 1, 0.5)),
      motionPolygon(MotionObjectId(4),
        @[vec2(4, 4), vec2(8, 4), vec2(8, 8), vec2(4, 8)],
        rgb(1, 1, 0)),
      motionRect(MotionObjectId(5), rect(4, 4, 4, 4), rgb(0, 1, 0))]))
    let batch = newGpuMotionRectBatch()
    check batch.sync(host, namespace, scene)
    check context.textureCreates == 1
    check context.lastTextureDataBytes == 8
    check context.lastTexture.access == gtaStatic
    let records = gpuMotionRectRecords(scene.snapshot)
    check records[1][4][2] == 1'f32
    check records[2][0][3] == 0.5'f32
    check records[2][4][2] == 0.5'f32
    check records[2][3] == [1'f32, 0.5'f32, 1'f32, 0.5'f32]
    let pass = graphicsPass(16, 16, target)
    let frame = host.beginGpuFrame()
    check submitMotionScene(shapes, images, batch, pass)
    host.endGpuFrame(frame)
    check context.graphicsPassBegins == 1
    check context.drawSubmits == 3
    check context.drawCommands[0].instances.firstInstance == 0
    check context.drawCommands[0].instances.instanceCount == 1
    check context.drawCommands[1].instances.firstInstance == 1
    check context.drawCommands[1].instances.instanceCount == 2
    check context.drawCommands[1].bindings.textures.len == 1
    check context.drawCommands[2].bindings.textures.len == 0
    check context.lastDrawCommand.instances.firstInstance == 3
    check context.lastDrawCommand.instances.instanceCount == 3
    let spriteTimeline = newMotionTimeline(scene, [
      motionTrack(MotionObjectId(3), mspColorG, [
        FloatKeyframe(offset: 0, value: 0.5),
        FloatKeyframe(offset: 1, value: 1)]),
      motionTrack(MotionObjectId(3), mspColorA, [
        FloatKeyframe(offset: 0, value: 0.5),
        FloatKeyframe(offset: 1, value: 1)])], 1, 0,
      spriteTracks = [motionSpriteTrack(MotionObjectId(3), [
        MotionSpriteKeyframe(offset: 0,
          sourceRegion: rasterRegion(1, 0, 1, 1)),
        MotionSpriteKeyframe(offset: 1,
          sourceRegion: rasterRegion(0, 0, 1, 1))])])
    var spriteScheduler = initFrameScheduler()
    let updatesBefore = context.bufferUpdates
    check spriteTimeline.advance(spriteScheduler, 0.5)
    check gpuMotionRectRecords(scene.snapshot)[2][3] ==
      [1'f32, 0.75'f32, 1'f32, 0.75'f32]
    check batch.sync(host, namespace, scene)
    check context.bufferUpdates == updatesBefore + 1
    check context.textureCreates == 1
    check spriteTimeline.advance(spriteScheduler, 1)
    check gpuMotionRectRecords(scene.snapshot)[2][3] ==
      [1'f32, 1'f32, 1'f32, 1'f32]
    check batch.sync(host, namespace, scene)
    check context.bufferUpdates == updatesBefore + 2
    check context.textureCreates == 1
    discard scene.replaceSnapshot(motionSceneSnapshot(size(16, 16), [
      motionImage(MotionObjectId(2), rect(3, 2, 4, 4), asset)]))
    check batch.sync(host, namespace, scene)
    check context.textureCreates == 1
    let second = host.beginGpuFrame()
    check submitMotionScene(shapes, images, batch, pass)
    host.endGpuFrame(second)
    check context.drawSubmits == 4
    let replacement = newMotionImageAsset(1, 1, @[0'u8, 255, 0, 255])
    discard scene.replaceSnapshot(motionSceneSnapshot(size(16, 16), [
      motionImage(MotionObjectId(2), rect(3, 2, 4, 4), replacement)]))
    check batch.sync(host, namespace, scene)
    check context.textureCreates == 2
    let third = host.beginGpuFrame()
    check submitMotionScene(shapes, images, batch, pass)
    host.endGpuFrame(third)
    check context.drawSubmits == 5
    batch.release()
    check host.releaseGpuResource(target)
    images.release()
    shapes.release()
    check host.gpuNamespaceUsage(namespace).resourceCount == 0
    check host.closeGpuNamespace(namespace)
    host.close()

  test "Motion Scene sync detects image rebindings without uploading records":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("motion-image-rebindings",
      GpuResourceBudget(persistentBytes: 4096, maxResources: 4))
    let red = newMotionImageAsset(1, 1, [255'u8, 0, 0, 255])
    let blue = newMotionImageAsset(1, 1, [0'u8, 0, 255, 255])
    proc snapshot(lastImage: MotionImageAsset; hitTestable = true):
        MotionSceneSnapshot =
      motionSceneSnapshot(size(16, 8), [
        motionImage(MotionObjectId(1), rect(0, 0, 4, 4), red),
        motionImage(MotionObjectId(2), rect(4, 0, 4, 4), blue),
        motionImage(MotionObjectId(3), rect(8, 0, 4, 4), lastImage,
          hitTestable = hitTestable)])
    let scene = newMotionScene(snapshot(red))
    let batch = newGpuMotionRectBatch()
    check batch.sync(host, namespace, scene)
    check scene.replaceSnapshot(snapshot(blue))
    check batch.sync(host, namespace, scene)
    check batch.instanceBinding.instanceCount == 3
    check context.bufferCreates == 1
    check context.bufferUpdates == 0
    check context.textureCreates == 2
    check scene.replaceSnapshot(snapshot(blue, hitTestable = false))
    check not batch.sync(host, namespace, scene)
    batch.release()
    check host.closeGpuNamespace(namespace)
    host.close()

  test "Motion Scene angle and transform tracks update one GPU instance":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("motion-sector-angles",
      GpuResourceBudget(persistentBytes: 4096,
        workUnitsPerFrame: 2, maxResources: 4))
    let scene = newMotionScene(motionSceneSnapshot(size(32, 32), [
      motionAnnularSector(MotionObjectId(1), rect(4, 4, 24, 24),
        rgb(0, 1, 0), 0, PI.float32 * 0.5'f32,
        innerRadius = 0.5)]))
    let batch = newGpuMotionRectBatch()
    check batch.sync(host, namespace, scene)
    let timeline = newMotionTimeline(scene, [
      motionTrack(MotionObjectId(1), mspStartAngle, [
        FloatKeyframe(offset: 0, value: 0),
        FloatKeyframe(offset: 1, value: PI)]),
      motionTrack(MotionObjectId(1), mspSweepAngle, [
        FloatKeyframe(offset: 0, value: PI * 0.5),
        FloatKeyframe(offset: 1, value: PI)])], 1, 0)
    var scheduler = initFrameScheduler()
    check timeline.advance(scheduler, 0.5)
    check batch.sync(host, namespace, scene)
    check context.bufferUpdates == 1
    check context.lastBufferUpdateBytes == sizeof(GpuMotionRectRecord)
    let record = gpuMotionRectRecords(scene.snapshot)[0]
    check abs(record[0][3] - PI.float32 * 0.75'f32) < 0.0001'f32
    check abs(record[2][2] - PI.float32 * 0.5'f32) < 0.0001'f32
    let transformTimeline = newMotionTimeline(scene, [
      motionTrack(MotionObjectId(1), mspRotation, [
        FloatKeyframe(offset: 0, value: 0),
        FloatKeyframe(offset: 1, value: PI * 0.5)]),
      motionTrack(MotionObjectId(1), mspScaleX, [
        FloatKeyframe(offset: 0, value: 1),
        FloatKeyframe(offset: 1, value: 2)])], 1, 1)
    check transformTimeline.advance(scheduler, 1.5)
    check batch.sync(host, namespace, scene)
    check context.bufferUpdates == 2
    check context.bufferCreates == 1
    let transformed = gpuMotionRectRecords(scene.snapshot)[0]
    check abs(transformed[0][0] - cos(PI.float32 * 0.25'f32) * 1.5) <
      0.0001'f32
    batch.release()
    host.close()

  test "Motion Scene visibility tracks reuse the GPU instance buffer":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("motion-visibility",
      GpuResourceBudget(persistentBytes: 4096,
        workUnitsPerFrame: 2, maxResources: 4))
    let scene = newMotionScene(motionSceneSnapshot(size(16, 8), [
      motionRect(MotionObjectId(1), rect(0, 0, 8, 8), rgb(1, 0, 0)),
      motionRect(MotionObjectId(2), rect(8, 0, 8, 8), rgb(0, 1, 0))]))
    let batch = newGpuMotionRectBatch()
    check batch.sync(host, namespace, scene)
    check batch.instanceBinding.instanceCount == 2
    let timeline = newMotionTimeline(scene, [], 1, 0,
      visibilityTracks = [
        motionVisibilityTrack(MotionObjectId(1), [
          MotionVisibilityKeyframe(offset: 0, visible: true),
          MotionVisibilityKeyframe(offset: 0.5, visible: false),
          MotionVisibilityKeyframe(offset: 1, visible: true)]),
        motionVisibilityTrack(MotionObjectId(2), [
          MotionVisibilityKeyframe(offset: 0, visible: true),
          MotionVisibilityKeyframe(offset: 0.75, visible: false),
          MotionVisibilityKeyframe(offset: 1, visible: true)])])
    var scheduler = initFrameScheduler()
    check timeline.advance(scheduler, 0.5)
    check batch.sync(host, namespace, scene)
    check batch.instanceBinding.instanceCount == 1
    check context.bufferCreates == 1
    check context.bufferUpdates == 1
    check timeline.advance(scheduler, 0.75)
    check batch.sync(host, namespace, scene)
    check batch.instanceBinding.instanceCount == 0
    check context.bufferCreates == 1
    check context.bufferUpdates == 1
    check timeline.advance(scheduler, 1)
    check batch.sync(host, namespace, scene)
    check batch.instanceBinding.instanceCount == 2
    check context.bufferCreates == 1
    check context.bufferUpdates == 2
    check context.lastBufferUpdateBytes == 2 * sizeof(GpuMotionRectRecord)
    batch.release()
    host.close()

  test "Motion Scene batches create, update changed spans, and resize":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("motion-batch", GpuResourceBudget(
      persistentBytes: 4096, workUnitsPerFrame: 2, maxResources: 4))
    let scene = newMotionScene(motionSceneSnapshot(size(64, 64), []))
    let batch = newGpuMotionRectBatch()
    check not batch.sync(host, namespace, scene)
    check batch.instanceBinding.instanceCount == 0
    check context.bufferCreates == 0

    proc frame(lastX: float32; count: int): MotionSceneSnapshot =
      var objects: seq[MotionObject]
      for index in 0 ..< count:
        objects.add motionRect(MotionObjectId(uint64(index + 1)),
          rect(if index == 2: lastX else: index.float32 * 10, 0, 8, 8),
          rgb(1, 0, 0))
      motionSceneSnapshot(size(64, 64), objects)

    discard scene.replaceSnapshot(frame(20, 3))
    check batch.sync(host, namespace, scene)
    check batch.instanceBinding.instanceCount == 3
    check context.bufferCreates == 1
    check context.lastBufferDataBytes == 3 * sizeof(GpuMotionRectRecord)
    check not batch.sync(host, namespace, scene)
    check context.bufferUpdates == 0

    discard scene.replaceSnapshot(frame(25, 3))
    check batch.sync(host, namespace, scene)
    check context.bufferUpdates == 1
    check context.lastBufferUpdateOffset == 2 * uint64(sizeof(GpuMotionRectRecord))
    check context.lastBufferUpdateBytes == sizeof(GpuMotionRectRecord)

    discard scene.replaceSnapshot(frame(26, 3))
    context.updateBufferStatus = gbsFailed
    expect GpuHostError:
      discard batch.sync(host, namespace, scene)
    context.updateBufferStatus = gbsOk
    check batch.sync(host, namespace, scene)
    check context.bufferUpdates == 3
    check context.lastBufferUpdateOffset == 2 * uint64(sizeof(GpuMotionRectRecord))

    discard scene.replaceSnapshot(frame(25, 1))
    check batch.sync(host, namespace, scene)
    check batch.instanceBinding.instanceCount == 1
    check context.bufferUpdates == 3

    discard scene.replaceSnapshot(frame(25, 4))
    check batch.sync(host, namespace, scene)
    check batch.instanceBinding.instanceCount == 4
    check context.bufferCreates == 2
    check context.resourceDestroys == 1

    let foreign = host.createGpuNamespace("other-motion-batch", GpuResourceBudget(
      persistentBytes: 4096, workUnitsPerFrame: 2, maxResources: 4))
    expect ValueError:
      discard batch.sync(host, foreign, scene)
    batch.release()
    check context.resourceDestroys == 2
    check batch.sync(host, foreign, scene)
    check batch.instanceBinding.instanceCount == 4
    batch.release()
    host.close()

  test "static and dynamic instance records resolve once for an indexed draw":
    for access in [gbaStatic, gbaDynamic]:
      let context = newContext()
      let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
      let namespace = host.createGpuNamespace("instances", GpuResourceBudget(
        persistentBytes: 4096, workUnitsPerFrame: 2, maxResources: 10))
      let drawing = host.createDrawingResources(namespace, 2)
      let descriptor = gpuInstanceBufferDescriptor(2, 4, access)
      let instances = host.createGpuBuffer(namespace, descriptor, newSeq[byte](128))
      if access == gbaDynamic:
        host.updateGpuBuffer(instances, 32, newSeq[byte](32))
        check context.lastBufferUpdateOffset == 32
      let token = host.beginGpuFrame()
      host.submitGpuDraw(namespace, graphicsPass(), GpuDrawCommand(
        pipeline: drawing.pipeline, vertexBuffer: drawing.vertexBuffer, vertexCount: 1,
        indexBuffer: drawing.indexBuffer, indexCount: 3,
        instances: GpuInstanceBinding(buffer: instances, firstInstance: 1, instanceCount: 3)))
      check context.drawSubmits == 1
      check context.graphicsPassBegins == 1
      check context.lastBindings.instances.buffer.backendResourceIdValue() != 0
      check context.lastBindings.instances.descriptor == descriptor
      check context.lastBindings.instances.firstInstance == 1
      check context.lastBindings.instances.instanceCount == 3
      check host.gpuNamespaceUsage(namespace).workUnits == 1
      expect GpuHostError: host.updateGpuBuffer(instances, 0, newSeq[byte](32))
      host.endGpuFrame(token)
      check host.releaseGpuResource(instances)
      host.close()

  test "malformed instance ranges layouts and ownership reject the whole batch":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let budget = GpuResourceBudget(persistentBytes: 4096, workUnitsPerFrame: 32, maxResources: 20)
    let namespace = host.createGpuNamespace("instances", budget)
    let foreign = host.createGpuNamespace("foreign", budget)
    let drawing = host.createDrawingResources(namespace, 2)
    let plain = host.createDrawingResources(namespace)
    let instances = host.createGpuBuffer(namespace, gpuInstanceBufferDescriptor(2, 4))
    let other = host.createGpuBuffer(foreign, gpuInstanceBufferDescriptor(2, 4))
    let narrow = host.createGpuBuffer(namespace, gpuInstanceBufferDescriptor(1, 4))
    var packed = gpuInstanceBufferDescriptor(2, 4)
    packed.vertexLayout[0].componentType = gvctInt16
    packed.vertexLayout[0].asInteger = true
    packed.byteSize = 96
    let integer = host.createGpuBuffer(namespace, packed)
    let stale = host.createGpuBuffer(namespace, gpuInstanceBufferDescriptor(2, 4))
    check host.releaseGpuResource(stale)
    let valid = GpuDrawCommand(pipeline: drawing.pipeline, vertexBuffer: drawing.vertexBuffer,
      vertexCount: 1, instances: GpuInstanceBinding(buffer: instances, instanceCount: 4))
    let token = host.beginGpuFrame()
    for binding in [
        GpuInstanceBinding(),
        GpuInstanceBinding(buffer: instances),
        GpuInstanceBinding(buffer: instances, firstInstance: 1, instanceCount: 4),
        GpuInstanceBinding(buffer: instances, firstInstance: high(uint32), instanceCount: 1),
        GpuInstanceBinding(buffer: instances, instanceCount: maxGpuInstancesPerDraw + 1),
        GpuInstanceBinding(buffer: other, instanceCount: 1),
        GpuInstanceBinding(buffer: narrow, instanceCount: 1),
        GpuInstanceBinding(buffer: integer, instanceCount: 1),
        GpuInstanceBinding(buffer: drawing.indexBuffer, instanceCount: 1),
        GpuInstanceBinding(buffer: stale, instanceCount: 1)]:
      var invalid = valid
      invalid.instances = binding
      expect GpuHostError: host.submitGpuDraws(namespace, graphicsPass(), [valid, invalid])
    var unexpected = valid
    unexpected.pipeline = plain.pipeline
    expect GpuHostError: host.submitGpuDraw(namespace, graphicsPass(), unexpected)
    unexpected.instances = GpuInstanceBinding(firstInstance: 1)
    expect GpuHostError: host.submitGpuDraw(namespace, graphicsPass(), unexpected)
    check context.drawSubmits == 0
    check context.graphicsPassBegins == 0
    check host.gpuNamespaceUsage(namespace).workUnits == 0
    host.endGpuFrame(token)
    host.close()

  test "unsupported devices and excessive record sizes fail before pipeline creation":
    let context = newContext()
    context.instancingSupported = false
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("unsupported", GpuResourceBudget(
      persistentBytes: 4096, workUnitsPerFrame: 2, maxResources: 20))
    expect GpuHostError: discard host.createDrawingResources(namespace, 1)
    expect GpuHostError: discard host.createDrawingResources(namespace, maxGpuInstanceVec4Count + 1)
    check context.graphicsPipelineCreates == 0
    discard host.createDrawingResources(namespace)
    check context.graphicsPipelineCreates == 1
    host.close()
    for count in [0'u8, maxGpuInstanceVec4Count + 1]:
      expect GpuHostError: discard gpuInstanceBufferDescriptor(count, 1)
    for count in [0'u32, maxGpuInstancesPerDraw + 1]:
      expect GpuHostError: discard gpuInstanceBufferDescriptor(1, count)

  test "maximum batch remains one draw and released instance buffers cannot be reused":
    let context = newContext()
    let host = openGpuHost(context.backend, ghoOwned, presentationConfig())
    let namespace = host.createGpuNamespace("bounded", GpuResourceBudget(
      persistentBytes: 2 * 1024 * 1024, workUnitsPerFrame: 1, maxResources: 10))
    let drawing = host.createDrawingResources(namespace, 1)
    let instances = host.createGpuBuffer(namespace, gpuInstanceBufferDescriptor(1, maxGpuInstancesPerDraw))
    let command = GpuDrawCommand(pipeline: drawing.pipeline, vertexBuffer: drawing.vertexBuffer,
      vertexCount: 1, instances: GpuInstanceBinding(buffer: instances, instanceCount: maxGpuInstancesPerDraw))
    let token = host.beginGpuFrame()
    host.submitGpuDraw(namespace, graphicsPass(), command)
    check context.drawSubmits == 1
    expect GpuHostError: host.submitGpuDraw(namespace, graphicsPass(), command)
    check context.drawSubmits == 1
    host.endGpuFrame(token)
    check host.releaseGpuResource(instances)
    let next = host.beginGpuFrame()
    expect GpuHostError: host.submitGpuDraw(namespace, graphicsPass(), command)
    check context.drawSubmits == 1
    host.endGpuFrame(next)
    host.close()

# Release unittest's global console formatter before the Valgrind exit check.
resetOutputFormatters()
