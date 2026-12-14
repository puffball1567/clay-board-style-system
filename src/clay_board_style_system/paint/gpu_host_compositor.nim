import std/[math, options]

import ../core/geometry
import ../runtime/gpu_host
import ../runtime/gpu_shader_builder
import ./gpu_direct_compositor

const
  gpuHostDirectCompositeClipUniformArrayLength* =
    uint16(1 + maxGpuDirectClipMasks * 2)

  gpuHostDirectCompositeVaryingDefinitions* = """
vec2 v_texcoord0 : TEXCOORD0 = vec2(0.0, 0.0);

vec3 a_position  : POSITION;
vec2 a_texcoord0 : TEXCOORD0;
"""

  gpuHostDirectCompositeVertexShader* = """$input a_position, a_texcoord0
$output v_texcoord0

#include "bgfx_shader.sh"

uniform vec4 u_cbssComposite;

void main()
{
  float y = mix(a_position.y, -a_position.y, u_cbssComposite.z);
  gl_Position = vec4(a_position.x, y, a_position.z, 1.0);
  v_texcoord0 = a_texcoord0;
}
"""

type
  GpuHostDirectCompositeMaterial* = object
    ## Resources are retained by their owner and must outlive the compositor.
    ## The shaders consume a full-viewport position/UV vertex stream,
    ## u_cbssComposite = (opacity, alphaMode, offscreenTargetTopDown, 0), and
    ## u_cbssUvRect = (u0, v0, u1, v1). Masked pipelines additionally consume
    ## the fixed-size u_cbssClipMasks array. The sampler must clamp U and V:
    ## pixel-rounded viewport edges can extend past the source rectangle.
    namespace*: GpuNamespaceId
    pipelines*: array[GpuAlphaMode, GpuResourceHandle]
    maskedPipelines*: array[GpuAlphaMode, GpuResourceHandle]
    vertexBuffer*: GpuResourceHandle
    compositeUniform*: GpuResourceHandle
    uvRectUniform*: GpuResourceHandle
    clipMasksUniform*: GpuResourceHandle
    sampler*: GpuResourceHandle
    textureStage*: uint8
    vertexCount*: uint32

proc gpuFullscreenQuadVertexSource*(): GpuShaderSource =
  ## Fixed orientation for effects that submit the complete target.
  GpuShaderSource(
    stage: gssVertex,
    label: "cbss-direct-composite-vertex",
    source: """$input a_position, a_texcoord0
$output v_texcoord0

#include "bgfx_shader.sh"

void main()
{
  gl_Position = vec4(a_position, 1.0);
  v_texcoord0 = a_texcoord0;
}
""",
    varyingDefinitions: gpuHostDirectCompositeVaryingDefinitions,
    inputs: @[
      GpuShaderInterfaceEntry(slot: gsisPosition, valueType: gsvtVec3),
      GpuShaderInterfaceEntry(slot: gsisTexCoord0, valueType: gsvtVec2)
    ],
    outputs: @[
      GpuShaderInterfaceEntry(slot: gsisTexCoord0, valueType: gsvtVec2)
    ]
  )

proc gpuHostDirectCompositeVertexSource*(): GpuShaderSource =
  result = gpuFullscreenQuadVertexSource()
  result.source = gpuHostDirectCompositeVertexShader
  result.uniforms = @[GpuShaderUniformEntry(name: "u_cbssComposite", valueType: gsvtVec4)]

proc gpuHostDirectCompositeFragmentSource*(
    textureStage = 0'u8
): GpuShaderSource =
  if textureStage >= uint8(maxGpuTextureBindings):
    raise newException(ValueError, "GPU compositor texture stage is invalid")
  GpuShaderSource(
    stage: gssFragment,
    label: "cbss-direct-composite-fragment-" & $textureStage,
    source: "$input v_texcoord0\n\n" &
      "#include \"bgfx_shader.sh\"\n\n" &
      "SAMPLER2D(s_cbssSurface, " & $textureStage & ");\n" &
      "uniform vec4 u_cbssComposite;\n" &
      "uniform vec4 u_cbssUvRect;\n\n" &
      "void main()\n" &
      "{\n" &
      "  vec2 uv = mix(u_cbssUvRect.xy, u_cbssUvRect.zw, v_texcoord0);\n" &
      "  vec4 color = texture2D(s_cbssSurface, uv);\n" &
      "  float opacity = clamp(u_cbssComposite.x, 0.0, 1.0);\n" &
      "  float alphaMode = u_cbssComposite.y;\n" &
      "  if (alphaMode < 0.5)\n" &
      "  {\n" &
      "    color.a *= opacity;\n" &
      "  }\n" &
      "  else if (alphaMode < 1.5)\n" &
      "  {\n" &
      "    color *= opacity;\n" &
      "  }\n" &
      "  else\n" &
      "  {\n" &
      "    color.a = opacity;\n" &
      "  }\n" &
      "  gl_FragColor = color;\n" &
      "}\n",
    varyingDefinitions: gpuHostDirectCompositeVaryingDefinitions,
    inputs: @[
      GpuShaderInterfaceEntry(slot: gsisTexCoord0, valueType: gsvtVec2)
    ]
  )

proc gpuHostDirectCompositeMaskedFragmentSource*(
    textureStage = 0'u8
): GpuShaderSource =
  ## Emits the bounded rounded-clip variant. Element zero stores
  ## (maskCount, visibleWidth, visibleHeight, pixelScale); each mask occupies two
  ## vec4 values: local bounds and (radius, 0, 0, 0). Header w stores the
  ## physical pixel scale used for one-pixel edge antialiasing.
  if textureStage >= uint8(maxGpuTextureBindings):
    raise newException(ValueError, "GPU compositor texture stage is invalid")
  var source = "$input v_texcoord0\n\n" &
    "#include \"bgfx_shader.sh\"\n\n" &
    "SAMPLER2D(s_cbssSurface, " & $textureStage & ");\n" &
    "uniform vec4 u_cbssComposite;\n" &
    "uniform vec4 u_cbssUvRect;\n" &
    "uniform vec4 u_cbssClipMasks[" &
      $gpuHostDirectCompositeClipUniformArrayLength & "];\n\n" &
    "float cbssRoundedRectDistance(vec2 localPoint, vec4 bounds, float radius)\n" &
    "{\n" &
    "  vec2 halfSize = max((bounds.zw - bounds.xy) * 0.5, vec2(0.0));\n" &
    "  float boundedRadius = clamp(radius, 0.0, min(halfSize.x, halfSize.y));\n" &
    "  vec2 center = (bounds.xy + bounds.zw) * 0.5;\n" &
    "  vec2 delta = abs(localPoint - center) - max(halfSize - vec2(boundedRadius), vec2(0.0));\n" &
    "  return length(max(delta, vec2(0.0))) + min(max(delta.x, delta.y), 0.0) - boundedRadius;\n" &
    "}\n\n" &
    "void main()\n" &
    "{\n" &
    "  vec2 localPoint = v_texcoord0 * u_cbssClipMasks[0].yz;\n" &
    "  float clipCoverage = 1.0;\n"
  for index in 0 ..< maxGpuDirectClipMasks:
    let boundsIndex = 1 + index * 2
    let radiusIndex = boundsIndex + 1
    source.add "  if (u_cbssClipMasks[0].x > " &
      $(index.float32 + 0.5'f32) &
      ")\n" &
      "  {\n" &
      "    float distanceToMask = cbssRoundedRectDistance(localPoint, u_cbssClipMasks[" &
      $boundsIndex & "], u_cbssClipMasks[" & $radiusIndex & "].x);\n" &
      "    clipCoverage = min(clipCoverage, 1.0 - smoothstep(-0.5, 0.5, " &
      "distanceToMask * u_cbssClipMasks[0].w));\n" &
      "  }\n"
  source.add(
    "  vec2 uv = mix(u_cbssUvRect.xy, u_cbssUvRect.zw, v_texcoord0);\n" &
    "  vec4 color = texture2D(s_cbssSurface, uv);\n" &
    "  float opacity = clamp(u_cbssComposite.x, 0.0, 1.0) * clipCoverage;\n" &
    "  float alphaMode = u_cbssComposite.y;\n" &
    "  if (alphaMode < 0.5)\n" &
    "  {\n" &
    "    color.a *= opacity;\n" &
    "  }\n" &
    "  else if (alphaMode < 1.5)\n" &
    "  {\n" &
    "    color *= opacity;\n" &
    "  }\n" &
    "  else\n" &
    "  {\n" &
    "    color.a = opacity;\n" &
    "  }\n" &
    "  gl_FragColor = color;\n" &
    "}\n"
  )
  GpuShaderSource(
    stage: gssFragment,
    label: "cbss-direct-composite-masked-fragment-" & $textureStage,
    source: move(source),
    varyingDefinitions: gpuHostDirectCompositeVaryingDefinitions,
    inputs: @[
      GpuShaderInterfaceEntry(slot: gsisTexCoord0, valueType: gsvtVec2)
    ]
  )

proc finite(value: float32): bool {.inline.} =
  value.classify notin {fcNan, fcInf, fcNegInf}

proc validRect(value: Rect): bool {.inline.} =
  value.x.finite and value.y.finite and value.w.finite and value.h.finite and
    value.w > 0 and value.h > 0

proc validPlacement(request: GpuDirectCompositeRequest): bool =
  request.destination.validRect and request.context.targetBounds.validRect and
    request.opacity.finite and request.opacity >= 0 and request.opacity <= 1

proc gpuDirectSourceInfo*(
    host: GpuHost; request: GpuDirectCompositeRequest
): Option[GpuPresentableResourceInfo] =
  let frame = request.frame
  try:
    let info = host.gpuPresentableResourceInfo(frame.resource)
    if info.kind == frame.resource.kind and info.width == frame.width and
        info.height == frame.height and info.format == frame.format:
      result = some(info)
  except GpuHostError:
    discard

proc handlePresent(handle: GpuResourceHandle): bool {.inline.} =
  handle.resource.resourceIdValue() != 0

proc floorToInt64Saturated(value: float64): int64 {.inline.} =
  let rounded = floor(value)
  if rounded <= float64(low(int64)):
    low(int64)
  elif rounded >= float64(high(int64)):
    high(int64)
  else:
    int64(rounded)

proc ceilToInt64Saturated(value: float64): int64 {.inline.} =
  let rounded = ceil(value)
  if rounded <= float64(low(int64)):
    low(int64)
  elif rounded >= float64(high(int64)):
    high(int64)
  else:
    int64(rounded)

proc matchesPhysicalExtent(
    logicalExtent, scale: float32;
    physicalExtent: uint32
): bool {.inline.} =
  let expected = ceil(float64(logicalExtent) * float64(scale))
  expected >= 1.0 and expected <= float64(high(uint32)) and
    uint64(expected) == uint64(physicalExtent)

proc validateMaterial(
    host: GpuHost;
    material: GpuHostDirectCompositeMaterial;
    alphaModes: set[GpuAlphaMode]
) =
  if material.vertexCount == 0:
    raise newException(ValueError, "GPU compositor vertex count must be positive")
  if material.textureStage >= uint8(maxGpuTextureBindings):
    raise newException(ValueError, "GPU compositor texture stage is invalid")
  for handle in [
    material.vertexBuffer,
    material.compositeUniform,
    material.uvRectUniform,
    material.sampler
  ]:
    if handle.namespace != material.namespace or
        not host.isGpuResourceLive(handle):
      raise newException(
        ValueError, "GPU compositor resources must be live in one namespace"
      )
  if material.vertexBuffer.kind != grkBuffer or
      material.compositeUniform.kind != grkUniform or
      material.uvRectUniform.kind != grkUniform or
      material.sampler.kind != grkSampler:
    raise newException(ValueError, "GPU compositor resource kinds are invalid")
  if not host.gpuUniformMatches(
      material.compositeUniform, "u_cbssComposite", gutVec4
    ) or not host.gpuUniformMatches(
      material.uvRectUniform, "u_cbssUvRect", gutVec4
    ) or not host.gpuSamplerMatches(
      material.sampler, "s_cbssSurface", requireClamp = true
    ):
    raise newException(
      ValueError, "GPU compositor bindings do not match the standard shader interface"
    )
  for alphaMode in alphaModes:
    let pipeline = material.pipelines[alphaMode]
    if not pipeline.handlePresent or pipeline.namespace != material.namespace or
        pipeline.kind != grkPipeline or not host.isGpuResourceLive(pipeline):
      raise newException(
        ValueError, "GPU compositor is missing a live pipeline for an alpha mode"
      )
  let hasClipMasksUniform = material.clipMasksUniform.handlePresent
  if hasClipMasksUniform:
    if material.clipMasksUniform.namespace != material.namespace or
        material.clipMasksUniform.kind != grkUniform or
        not host.gpuUniformMatches(
          material.clipMasksUniform,
          "u_cbssClipMasks",
          gutVec4,
          gpuHostDirectCompositeClipUniformArrayLength
        ):
      raise newException(
        ValueError, "GPU compositor clip-mask uniform does not match the standard interface"
      )
    for alphaMode in alphaModes:
      let pipeline = material.maskedPipelines[alphaMode]
      if not pipeline.handlePresent or pipeline.namespace != material.namespace or
          pipeline.kind != grkPipeline or not host.isGpuResourceLive(pipeline):
        raise newException(
          ValueError, "GPU compositor is missing a clip-mask pipeline for an alpha mode"
        )
  else:
    for alphaMode in alphaModes:
      if material.maskedPipelines[alphaMode].handlePresent:
        raise newException(
          ValueError, "GPU compositor clip-mask pipelines require their uniform"
        )

proc physicalBounds(
    logical: Rect;
    target: Rect;
    scaleX, scaleY: float64;
    width, height: uint32
): GpuViewport =
  let left = floorToInt64Saturated(
    (float64(logical.x) - float64(target.x)) * scaleX
  )
  let top = floorToInt64Saturated(
    (float64(logical.y) - float64(target.y)) * scaleY
  )
  let right = ceilToInt64Saturated(
    (float64(logical.x) + float64(logical.w) - float64(target.x)) *
      scaleX
  )
  let bottom = ceilToInt64Saturated(
    (float64(logical.y) + float64(logical.h) - float64(target.y)) *
      scaleY
  )
  let clippedLeft = clamp(left, 0'i64, int64(width))
  let clippedTop = clamp(top, 0'i64, int64(height))
  let clippedRight = clamp(right, 0'i64, int64(width))
  let clippedBottom = clamp(bottom, 0'i64, int64(height))
  if clippedRight <= clippedLeft or clippedBottom <= clippedTop:
    return GpuViewport()
  GpuViewport(
    x: uint32(clippedLeft),
    y: uint32(clippedTop),
    width: uint32(clippedRight - clippedLeft),
    height: uint32(clippedBottom - clippedTop)
  )

proc uvRect(
    destination: Rect;
    sampled: Rect;
    rowsBottomUp = false
): array[4, float32] =
  let inverseWidth = 1.0'f32 / destination.w
  let inverseHeight = 1.0'f32 / destination.h
  result = [
    (sampled.x - destination.x) * inverseWidth,
    (sampled.y - destination.y) * inverseHeight,
    (sampled.x + sampled.w - destination.x) * inverseWidth,
    (sampled.y + sampled.h - destination.y) * inverseHeight
  ]
  if rowsBottomUp:
    swap(result[1], result[3])

proc sampledLogicalBounds(
    viewport: GpuViewport;
    target: Rect;
    scaleX, scaleY: float64
): Rect =
  ## The full pixel-aligned viewport is rasterized, even when its edges extend
  ## past the requested logical rectangle. UVs and masks must use those edges.
  rect(
    target.x + float32(viewport.x.float64 / scaleX),
    target.y + float32(viewport.y.float64 / scaleY),
    float32(viewport.width.float64 / scaleX),
    float32(viewport.height.float64 / scaleY)
  )

proc intersectPixels(bounds, clip: GpuViewport): GpuViewport =
  let left = max(bounds.x, clip.x)
  let top = max(bounds.y, clip.y)
  let right = min(bounds.x + bounds.width, clip.x + clip.width)
  let bottom = min(bounds.y + bounds.height, clip.y + clip.height)
  if right > left and bottom > top:
    result = GpuViewport(x: left, y: top, width: right - left, height: bottom - top)

proc clippedViewport(
    request: GpuDirectCompositeRequest;
    scaleX, scaleY: float64;
    width, height: uint32
): GpuViewport =
  let context = request.context
  var visible = request.destination.intersection(context.targetBounds)
  if context.clipPixelBounds.isNone and context.clipBounds.isSome:
    visible = visible.intersection(context.clipBounds.get)
  if visible.isEmpty:
    return GpuViewport()
  result = physicalBounds(visible, context.targetBounds, scaleX, scaleY, width, height)
  if context.clipPixelBounds.isSome:
    result = result.intersectPixels(context.clipPixelBounds.get)

proc isGpuDirectDrawFullyClipped*(
    request: GpuDirectCompositeRequest; width, height: uint32
): bool =
  ## Preflight a capability-validated request before acquiring an external
  ## target. Exact extents and a physical clip keep this in sync with drawing.
  let context = request.context
  if context.clipPixelBounds.isNone or context.targetPixelWidth != width or
      context.targetPixelHeight != height or not request.validPlacement:
    return false
  let viewport = request.clippedViewport(width.float64 / context.targetBounds.w.float64,
    height.float64 / context.targetBounds.h.float64, width, height)
  viewport.width == 0 or viewport.height == 0

proc clipMaskUniformValues(
    context: GpuDirectCompositeContext;
    sampled: Rect
): seq[float32] =
  result = newSeq[float32](
    int(gpuHostDirectCompositeClipUniformArrayLength) * 4
  )
  result[0] = float32(context.clipMaskCount)
  result[1] = sampled.w
  result[2] = sampled.h
  result[3] = context.pixelScale
  for index in 0 ..< int(context.clipMaskCount):
    let mask = context.clipMasks[index]
    let offset = (1 + index * 2) * 4
    result[offset] = mask.bounds.x - sampled.x
    result[offset + 1] = mask.bounds.y - sampled.y
    result[offset + 2] = mask.bounds.x + mask.bounds.w - sampled.x
    result[offset + 3] = mask.bounds.y + mask.bounds.h - sampled.y
    result[offset + 4] = mask.radius

proc newGpuHostDirectCompositor*(
    host: GpuHost;
    material: GpuHostDirectCompositeMaterial;
    clipBoundsSupported = true
): GpuDirectCompositor =
  ## Creates the standard same-host Texture/RenderTarget compositor. The caller
  ## begins and ends exactly one GpuHost frame around the surrounding paint
  ## stream; this callback never presents independently.
  if host.isNil or not host.isReady():
    raise newException(ValueError, "GPU compositor requires a ready host")
  let info = host.backendInfo()
  var sourceKinds: set[GpuResourceKind]
  if info.directTexturePresentationSupported:
    sourceKinds.incl grkTexture
  if info.directRenderTargetPresentationSupported:
    sourceKinds.incl grkRenderTarget
  if sourceKinds == {} or info.directPresentationFormats == {} or
      info.directPresentationAlphaModes == {}:
    raise newException(
      ValueError, "GPU host has no qualified direct presentation profile"
    )
  host.validateMaterial(material, info.directPresentationAlphaModes)
  let supportsClipMasks = material.clipMasksUniform.handlePresent

  let capabilities = gpuDirectCompositeCapabilities(
    (if host.config().presentation: {gdctWindow, gdctOffscreen}
     else: {gdctOffscreen}),
    clipBoundsSupported = clipBoundsSupported,
    clipMaskSupported = supportsClipMasks,
    sourceProviders = {host.provider()},
    sourceKinds = sourceKinds,
    sourceFormats = info.directPresentationFormats,
    alphaModes = info.directPresentationAlphaModes,
    maxSourceWidth = info.maxDirectPresentationWidth,
    maxSourceHeight = info.maxDirectPresentationHeight,
    typedOffscreenTargetRequired = true
  )

  newGpuDirectCompositor(
    capabilities,
    proc(request: GpuDirectCompositeRequest): GpuDirectCompositeStatus =
      if not host.isReady():
        return gdcsFailed
      if not capabilities.supports(request.context) or
          not capabilities.supports(request.frame):
        return gdcsUnsupported
      if not host.hasActiveGpuFrame():
        return gdcsRetry
      if not request.validPlacement:
        return gdcsFailed
      if request.frame.alphaMode notin info.directPresentationAlphaModes:
        return gdcsUnsupported

      let source = host.gpuDirectSourceInfo(request)
      if source.isNone:
        return gdcsUnsupported
      let sourceInfo = source.get

      var passTarget: GpuResourceHandle
      var targetPixelWidth, targetPixelHeight: uint32
      case request.context.targetKind
      of gdctWindow:
        if not request.context.offscreenTarget.isEmptyGpuHandle():
          return gdcsUnsupported
        let currentConfig = host.config()
        targetPixelWidth = currentConfig.width
        targetPixelHeight = currentConfig.height
      of gdctOffscreen:
        passTarget = request.context.offscreenTarget
        if passTarget.isEmptyGpuHandle() or
            passTarget.kind != grkRenderTarget or
            passTarget.namespace != material.namespace or
            passTarget == request.frame.resource or
            not host.isGpuResourceLive(passTarget):
          return gdcsUnsupported
        var targetInfo: GpuPresentableResourceInfo
        try:
          targetInfo = host.gpuPresentableResourceInfo(passTarget)
        except GpuHostError:
          return gdcsUnsupported
        if gtuRenderTarget notin targetInfo.usage:
          return gdcsUnsupported
        targetPixelWidth = targetInfo.width
        targetPixelHeight = targetInfo.height
      of gdctUnspecified:
        return gdcsUnsupported

      let targetBounds = request.context.targetBounds
      var scaleX = request.context.pixelScale.float64
      var scaleY = scaleX
      if request.context.targetPixelWidth != 0:
        if request.context.targetPixelWidth != targetPixelWidth or
            request.context.targetPixelHeight != targetPixelHeight:
          return gdcsUnsupported
        scaleX = targetPixelWidth.float64 / targetBounds.w.float64
        scaleY = targetPixelHeight.float64 / targetBounds.h.float64
      elif not matchesPhysicalExtent(targetBounds.w, request.context.pixelScale, targetPixelWidth) or
          not matchesPhysicalExtent(targetBounds.h, request.context.pixelScale, targetPixelHeight):
        return gdcsUnsupported

      var viewport = request.clippedViewport(scaleX, scaleY, targetPixelWidth, targetPixelHeight)
      if viewport.width == 0 or viewport.height == 0:
        return gdcsPresented
      let sampled = viewport.sampledLogicalBounds(
        targetBounds, scaleX, scaleY
      )

      let pipeline =
        if request.context.requiresClipMask:
          material.maskedPipelines[request.frame.alphaMode]
        else:
          material.pipelines[request.frame.alphaMode]
      var uniforms = @[
        GpuUniformBinding(
          uniform: material.compositeUniform,
          values: @[
            request.opacity,
            float32(ord(request.frame.alphaMode)),
            (if request.context.offscreenTargetTopDown: 1.0'f32 else: 0.0'f32),
            0.0'f32
          ]
        ),
        GpuUniformBinding(
          uniform: material.uvRectUniform,
          values: @(
            request.destination.uvRect(sampled, sourceInfo.rowsBottomUp)
          )
        )
      ]
      if request.context.requiresClipMask:
        uniforms.add GpuUniformBinding(
          uniform: material.clipMasksUniform,
          values: request.context.clipMaskUniformValues(sampled)
        )
      try:
        if request.context.offscreenTargetTopDown:
          viewport.y = targetPixelHeight - viewport.y - viewport.height
        host.submitGpuPresentationDraw(
          material.namespace,
          GpuGraphicsPassDescriptor(
            viewport: viewport,
            renderTarget: passTarget
          ),
          GpuDrawCommand(
            pipeline: pipeline,
            vertexBuffer: material.vertexBuffer,
            vertexCount: material.vertexCount,
            bindings: GpuBindingSet(uniforms: move(uniforms))
          ),
          GpuPresentationTextureBinding(
            stage: material.textureStage,
            sampler: material.sampler,
            texture: request.frame.resource
          )
        )
        gdcsPresented
      except GpuHostError as error:
        when defined(cbssGpuCompositorDiagnostics):
          stderr.writeLine("CBSS GPU compositor: " & error.msg)
        else:
          discard error
        gdcsFailed
  )
