import std/[math, options, tables]

import ../core/[color, computed_style, geometry, node, raster_surface]
import ../input/[events, gamepad, touch_gestures]
import ../paint/[layer_color_filter, paint_command, path_geometry]
import ./canvas_stroke
import ./gpu_direct_surface
import ./render_surface

export canvas_stroke, touch_gestures

type
  CanvasCommandKind* = enum
    cckSaveTransform,
    cckRestoreTransform,
    cckPushTransform,
    cckPushLayer,
    cckPopLayer,
    cckPushClip,
    cckPopClip,
    cckFillRect,
    cckFillLinearGradient,
    cckStrokeRect,
    cckFillPath,
    cckStrokePath,
    cckDrawText,
    cckDrawImage,
    cckDrawRasterSurface,
    cckDrawGpuDirectSurface

  CanvasCommand* = object
    case kind*: CanvasCommandKind
    of cckSaveTransform, cckRestoreTransform:
      discard
    of cckPushTransform:
      transform*: Affine2D
    of cckPushLayer:
      layerBounds*: Rect
      layerOpacity*: float32
      layerCompositeMode*: LayerCompositeMode
      layerColorFilter*: LayerColorFilter
    of cckPopLayer:
      discard
    of cckPushClip:
      clipRect*: Rect
      clipRadius*: float32
    of cckPopClip:
      discard
    of cckFillRect:
      fillRect*: Rect
      fillColor*: Color
      fillRadius*: float32
    of cckFillLinearGradient:
      gradientRect*: Rect
      gradient*: LinearGradient
      gradientRadius*: float32
    of cckStrokeRect:
      strokeRect*: Rect
      strokeColor*: Color
      strokeWidth*: float32
      strokeRadius*: float32
    of cckFillPath:
      fillPathValue*: Path2D
      fillPathColor*: Color
      fillPathRule*: PathFillRule
    of cckStrokePath:
      path*: Path2D
      pathOutline*: Path2D
      pathColor*: Color
      pathWidth*: float32
      pathLineCap*: StrokeLineCap
      pathLineJoin*: StrokeLineJoin
      pathMiterLimit*: float32
      pathDashPattern*: seq[float32]
      pathDashOffset*: float32
    of cckDrawText:
      text*: string
      textPosition*: Vec2
      textMaxWidth*: Option[float32]
      textColor*: Color
      textStyle*: ComputedTextStyle
    of cckDrawImage:
      imageSource*: string
      imageRect*: Rect
      imageOpacity*: float32
      imageStyle*: ComputedImageStyle
    of cckDrawRasterSurface:
      rasterSurface*: RasterSurface
      rasterRect*: Rect
      rasterSourceRegion*: RasterRegion
      rasterOpacity*: float32
      rasterTint*: Color
      rasterFillContent*: bool
    of cckDrawGpuDirectSurface:
      gpuDirectSurface*: GpuDirectSurface
      gpuFallbackSurface*: RasterSurface
      gpuSurfaceRect*: Rect
      gpuSurfaceOpacity*: float32
      gpuSurfaceFillContent*: bool

  Canvas2D* = ref object
    commands*: seq[CanvasCommand]
    revision*: uint64
    onGamepad*: proc(canvas: Canvas2D; event: GamepadEvent): bool {.closure.}
    onInput*: proc(canvas: Canvas2D; event: RenderSurfaceInput): bool {.closure.}
    onTouchGesture*: proc(canvas: Canvas2D; event: TouchGesture) {.closure.}
      ## Opt in to tap, long press, pan and two-finger pinch/rotation.
    onFrame*: proc(canvas: Canvas2D; frame: RenderSurfaceFrame): RenderSurfaceFrameResult {.closure.}
    nextFrameObserverId: uint64
    frameObservers: seq[CanvasFrameObserverBinding]
    frameObserverIndex: Table[uint64, int]
    frameObserverDispatchDepth: int
    inactiveFrameObserverCount: int

  CanvasFrameObserver* = proc(
    canvas: Canvas2D;
    frame: RenderSurfaceFrame
  ): RenderSurfaceFrameResult {.closure.}
    ## Observes frames for one mounted use of a retained Canvas display list.

  CanvasDisposeObserver* = proc(canvas: Canvas2D) {.closure.}
    ## Receives disposal of the RenderSurface associated with a subscription.

  CanvasFrameSubscription* = object
    ## Opaque handle for an additive Canvas frame subscription.
    id*: uint64

  CanvasFrameObserverBinding = object
    id: uint64
    surface: RenderSurfaceId
    onFrame: CanvasFrameObserver
    onDispose: CanvasDisposeObserver
    active: bool

proc newCanvas2D*(): Canvas2D =
  Canvas2D(
    commands: @[],
    revision: 1,
    nextFrameObserverId: 1,
    frameObserverIndex: initTable[uint64, int]()
  )

proc compactFrameObservers(canvas: Canvas2D) =
  if canvas.isNil or canvas.inactiveFrameObserverCount == 0 or
      canvas.frameObserverDispatchDepth > 0:
    return
  var retained = newSeqOfCap[CanvasFrameObserverBinding](
    canvas.frameObservers.len - canvas.inactiveFrameObserverCount
  )
  for binding in canvas.frameObservers:
    if binding.active:
      retained.add binding
  canvas.frameObservers = move(retained)
  canvas.inactiveFrameObserverCount = 0
  canvas.frameObserverIndex.clear()
  for index, binding in canvas.frameObservers:
    canvas.frameObserverIndex[binding.id] = index

proc observeFrames*(
    canvas: Canvas2D;
    surface: RenderSurfaceId;
    onFrame: CanvasFrameObserver;
    onDispose: CanvasDisposeObserver = nil
): CanvasFrameSubscription =
  ## Adds a surface-scoped observer without replacing `Canvas2D.onFrame`.
  if canvas.isNil:
    raise newException(ValueError, "canvas cannot be nil")
  if onFrame.isNil:
    raise newException(ValueError, "canvas frame observer cannot be nil")
  if surface.renderSurfaceIdValue == 0:
    raise newException(ValueError, "canvas frame observer surface is invalid")
  if canvas.nextFrameObserverId == 0:
    raise newException(
      ValueError,
      "canvas frame observer identifier space exhausted"
    )
  result = CanvasFrameSubscription(id: canvas.nextFrameObserverId)
  inc canvas.nextFrameObserverId
  canvas.frameObservers.add CanvasFrameObserverBinding(
    id: result.id,
    surface: surface,
    onFrame: onFrame,
    onDispose: onDispose,
    active: true
  )
  canvas.frameObserverIndex[result.id] = canvas.frameObservers.high

proc unsubscribeFrames*(
    canvas: Canvas2D;
    subscription: CanvasFrameSubscription
): bool {.discardable.} =
  ## Removes a frame observer. Repeated removal is a safe no-op.
  if canvas.isNil or subscription.id == 0:
    return false
  if subscription.id notin canvas.frameObserverIndex:
    return false
  let index = canvas.frameObserverIndex[subscription.id]
  if index < 0 or index >= canvas.frameObservers.len or
      not canvas.frameObservers[index].active or
      canvas.frameObservers[index].id != subscription.id:
    canvas.frameObserverIndex.del(subscription.id)
    return false
  canvas.frameObservers[index].active = false
  canvas.frameObservers[index].onFrame = nil
  canvas.frameObservers[index].onDispose = nil
  canvas.frameObserverIndex.del(subscription.id)
  inc canvas.inactiveFrameObserverCount
  if canvas.frameObserverDispatchDepth == 0 and
      (canvas.inactiveFrameObserverCount >= 64 or
        canvas.inactiveFrameObserverCount * 2 >= canvas.frameObservers.len):
    canvas.compactFrameObservers()
  true

proc hasFrameObservers*(canvas: Canvas2D; surface: RenderSurfaceId): bool =
  ## Reports whether a mounted surface currently has additive frame work.
  if canvas.isNil:
    return false
  for binding in canvas.frameObservers:
    if binding.active and binding.surface == surface:
      return true

proc notifyCanvasDisposed*(canvas: Canvas2D; surface: RenderSurfaceId) =
  ## Completes disposal callbacks and removes all observers for one surface.
  if canvas.isNil or canvas.frameObservers.len == 0:
    return
  inc canvas.frameObserverDispatchDepth
  try:
    let count = canvas.frameObservers.len
    for index in 0 ..< count:
      if index < canvas.frameObservers.len and
          canvas.frameObservers[index].active and
          canvas.frameObservers[index].surface == surface and
          not canvas.frameObservers[index].onDispose.isNil:
        try:
          canvas.frameObservers[index].onDispose(canvas)
        except Exception:
          discard
  finally:
    dec canvas.frameObserverDispatchDepth
    for index in 0 ..< canvas.frameObservers.len:
      if canvas.frameObservers[index].active and
          canvas.frameObservers[index].surface == surface:
        canvas.frameObservers[index].active = false
        canvas.frameObservers[index].onFrame = nil
        canvas.frameObservers[index].onDispose = nil
        canvas.frameObserverIndex.del(canvas.frameObservers[index].id)
        inc canvas.inactiveFrameObserverCount
    canvas.compactFrameObservers()

proc runFrameObservers(
    canvas: Canvas2D;
    frame: RenderSurfaceFrame
): RenderSurfaceFrameResult =
  result = rsfIdle
  inc canvas.frameObserverDispatchDepth
  try:
    let count = canvas.frameObservers.len
    for index in 0 ..< count:
      if index < canvas.frameObservers.len and
          canvas.frameObservers[index].active and
          canvas.frameObservers[index].surface == frame.surface and
          not canvas.frameObservers[index].onFrame.isNil:
        if canvas.frameObservers[index].onFrame(canvas, frame) == rsfRequestNext:
          result = rsfRequestNext
  finally:
    dec canvas.frameObserverDispatchDepth
    canvas.compactFrameObservers()

proc touch(canvas: Canvas2D) =
  if canvas.revision == high(uint64):
    canvas.revision = 1
  else:
    inc canvas.revision

proc clear*(canvas: Canvas2D) =
  canvas.commands.setLen(0)
  canvas.touch()

proc finite(value: float32): bool {.inline.} =
  value.classify notin {fcNan, fcInf, fcNegInf}

proc finite(transform: Affine2D): bool {.inline.} =
  transform.m11.finite and transform.m12.finite and
    transform.m21.finite and transform.m22.finite and
    transform.tx.finite and transform.ty.finite

proc finite(bounds: Rect): bool {.inline.} =
  bounds.x.finite and bounds.y.finite and bounds.w.finite and bounds.h.finite

proc save*(canvas: Canvas2D) =
  ## Saves the current Canvas transform and clip scope depth.
  canvas.commands.add CanvasCommand(kind: cckSaveTransform)
  canvas.touch()

proc restore*(canvas: Canvas2D) =
  ## Restores the most recent saved transform and clip scope depth. An
  ## unmatched restore is retained as a safe no-op.
  canvas.commands.add CanvasCommand(kind: cckRestoreTransform)
  canvas.touch()

proc transform*(canvas: Canvas2D; value: Affine2D) =
  ## Concatenates a local affine transform for subsequent commands. Invalid
  ## and identity matrices cannot create an unusable render scope.
  if not value.finite or value.isIdentity:
    return
  canvas.commands.add CanvasCommand(kind: cckPushTransform, transform: value)
  canvas.touch()

proc translate*(canvas: Canvas2D; x, y: float32) =
  if not x.finite or not y.finite or (x == 0 and y == 0):
    return
  canvas.transform(translationAffine2D(x, y))

proc rotate*(canvas: Canvas2D; radians: float32) =
  if not radians.finite or radians == 0:
    return
  canvas.transform(rotationAffine2D(radians))

proc scale*(canvas: Canvas2D; x, y: float32) =
  if not x.finite or not y.finite or (x == 1 and y == 1):
    return
  canvas.transform(scaleAffine2D(x, y))

proc scale*(canvas: Canvas2D; value: float32) =
  canvas.scale(value, value)

proc beginLayer*(
    canvas: Canvas2D;
    bounds: Rect;
    opacity = 1.0'f32;
    compositeMode = lcmSourceOver;
    colorFilter: LayerColorFilter = nil
) =
  ## Begins a bounded offscreen composition scope. Invalid or empty bounds do
  ## not allocate a retained layer command.
  if not bounds.finite or bounds.isEmpty or not opacity.finite:
    return
  canvas.commands.add CanvasCommand(
    kind: cckPushLayer,
    layerBounds: bounds,
    layerOpacity: clamp(opacity, 0.0'f32, 1.0'f32),
    layerCompositeMode: compositeMode,
    layerColorFilter: colorFilter
  )
  canvas.touch()

proc endLayer*(canvas: Canvas2D) =
  canvas.commands.add CanvasCommand(kind: cckPopLayer)
  canvas.touch()

proc saveLayer*(
    canvas: Canvas2D;
    bounds: Rect;
    opacity = 1.0'f32;
    compositeMode = lcmSourceOver;
    colorFilter: LayerColorFilter = nil
) =
  canvas.beginLayer(bounds, opacity, compositeMode, colorFilter)

proc restoreLayer*(canvas: Canvas2D) =
  canvas.endLayer()

proc pushClip*(canvas: Canvas2D; bounds: Rect; radius = 0.0'f32) =
  canvas.commands.add CanvasCommand(
    kind: cckPushClip,
    clipRect: bounds,
    clipRadius: max(0.0'f32, radius)
  )
  canvas.touch()

proc popClip*(canvas: Canvas2D) =
  canvas.commands.add CanvasCommand(kind: cckPopClip)
  canvas.touch()

proc fillRect*(
    canvas: Canvas2D;
    bounds: Rect;
    color: Color;
    radius = 0.0'f32
) =
  canvas.commands.add CanvasCommand(
    kind: cckFillRect,
    fillRect: bounds,
    fillColor: color,
    fillRadius: max(0.0'f32, radius)
  )
  canvas.touch()

proc fillLinearGradient*(
    canvas: Canvas2D;
    bounds: Rect;
    gradient: LinearGradient;
    radius = 0.0'f32
) =
  canvas.commands.add CanvasCommand(
    kind: cckFillLinearGradient,
    gradientRect: bounds,
    gradient: gradient,
    gradientRadius: max(0.0'f32, radius)
  )
  canvas.touch()

proc strokeRect*(
    canvas: Canvas2D;
    bounds: Rect;
    color: Color;
    width = 1.0'f32;
    radius = 0.0'f32
) =
  canvas.commands.add CanvasCommand(
    kind: cckStrokeRect,
    strokeRect: bounds,
    strokeColor: color,
    strokeWidth: max(0.0'f32, width),
    strokeRadius: max(0.0'f32, radius)
  )
  canvas.touch()

proc strokePath*(
    canvas: Canvas2D;
    path: Path2D;
    color: Color;
    width = 1.0'f32;
    lineCap = slcButt;
    lineJoin = sljMiter;
    miterLimit = 10.0'f32;
    dashPattern: openArray[float32] = [];
    dashOffset = 0.0'f32
) =
  ## Adds a retained path in Canvas-local coordinates. Empty paths are
  ## retained safely but produce no paint command.
  let normalizedWidth = if width.finite: max(0.0'f32, width) else: 0.0'f32
  let normalizedMiterLimit =
    if miterLimit.finite: max(1.0'f32, miterLimit) else: 1.0'f32
  let normalizedDashPattern = normalizeDashPattern(dashPattern)
  let normalizedDashOffset = if dashOffset.finite: dashOffset else: 0.0'f32
  canvas.commands.add CanvasCommand(
    kind: cckStrokePath,
    path: path,
    pathOutline: path.strokeOutline(
      normalizedWidth, lineCap, lineJoin, normalizedMiterLimit,
      dashPattern = normalizedDashPattern,
      dashOffset = normalizedDashOffset
    ),
    pathColor: color,
    pathWidth: normalizedWidth,
    pathLineCap: lineCap,
    pathLineJoin: lineJoin,
    pathMiterLimit: normalizedMiterLimit,
    pathDashPattern: normalizedDashPattern,
    pathDashOffset: normalizedDashOffset
  )
  canvas.touch()

proc fillPath*(
    canvas: Canvas2D;
    path: Path2D;
    color: Color;
    fillRule = pfrNonZero
) =
  canvas.commands.add CanvasCommand(
    kind: cckFillPath,
    fillPathValue: path,
    fillPathColor: color,
    fillPathRule: fillRule
  )
  canvas.touch()

proc strokePath*(
    canvas: Canvas2D;
    points: openArray[Vec2];
    color: Color;
    width = 1.0'f32;
    closed = false;
    lineCap = slcButt;
    lineJoin = sljMiter;
    miterLimit = 10.0'f32;
    dashPattern: openArray[float32] = [];
    dashOffset = 0.0'f32
) =
  canvas.strokePath(
    path2D(points, closed), color, width, lineCap, lineJoin, miterLimit,
    dashPattern, dashOffset
  )

proc strokeLine*(
    canvas: Canvas2D;
    startPoint, endPoint: Vec2;
    color: Color;
    width = 1.0'f32;
    lineCap = slcButt
) =
  canvas.strokePath(
    [startPoint, endPoint], color, width, lineCap = lineCap
  )

proc drawText*(
    canvas: Canvas2D;
    text: string;
    position: Vec2;
    color: Color;
    style: ComputedTextStyle;
    maxWidth = none(float32)
) =
  canvas.commands.add CanvasCommand(
    kind: cckDrawText,
    text: text,
    textPosition: position,
    textMaxWidth: maxWidth,
    textColor: color,
    textStyle: style
  )
  canvas.touch()

proc drawImage*(
    canvas: Canvas2D;
    source: string;
    bounds: Rect;
    opacity = 1.0'f32;
    style = ComputedImageStyle()
) =
  canvas.commands.add CanvasCommand(
    kind: cckDrawImage,
    imageSource: source,
    imageRect: bounds,
    imageOpacity: max(0.0'f32, min(1.0'f32, opacity)),
    imageStyle: style
  )
  canvas.touch()

proc drawRasterSurface*(
    canvas: Canvas2D;
    surface: RasterSurface;
    bounds: Rect;
    opacity = 1.0'f32;
    sourceRegion = RasterRegion();
    tint = rgb(1, 1, 1)
) =
  if canvas.isNil:
    raise newException(ValueError, "canvas cannot be nil")
  if surface.isNil:
    raise newException(ValueError, "raster surface cannot be nil")
  if not bounds.finite or bounds.isEmpty:
    raise newException(ValueError, "raster surface bounds must be finite and positive")
  for channel in [tint.r, tint.g, tint.b, tint.a]:
    if channel.classify in {fcNan, fcInf, fcNegInf} or
        channel < 0 or channel > 1:
      raise newException(ValueError, "raster tint must be in the unit interval")
  canvas.commands.add CanvasCommand(
    kind: cckDrawRasterSurface,
    rasterSurface: surface,
    rasterRect: bounds,
    rasterSourceRegion: surface.resolvedRasterSourceRegion(sourceRegion),
    rasterOpacity: clamp(opacity, 0.0'f32, 1.0'f32),
    rasterTint: tint,
    rasterFillContent: false
  )
  canvas.touch()

proc drawRasterSurfaceToContent*(
    canvas: Canvas2D;
    surface: RasterSurface;
    opacity = 1.0'f32;
    sourceRegion = RasterRegion();
    tint = rgb(1, 1, 1)
) =
  if canvas.isNil:
    raise newException(ValueError, "canvas cannot be nil")
  if surface.isNil:
    raise newException(ValueError, "raster surface cannot be nil")
  for channel in [tint.r, tint.g, tint.b, tint.a]:
    if channel.classify in {fcNan, fcInf, fcNegInf} or
        channel < 0 or channel > 1:
      raise newException(ValueError, "raster tint must be in the unit interval")
  canvas.commands.add CanvasCommand(
    kind: cckDrawRasterSurface,
    rasterSurface: surface,
    rasterRect: rect(0, 0, 0, 0),
    rasterSourceRegion: surface.resolvedRasterSourceRegion(sourceRegion),
    rasterOpacity: clamp(opacity, 0.0'f32, 1.0'f32),
    rasterTint: tint,
    rasterFillContent: true
  )
  canvas.touch()

proc drawGpuDirectSurface*(
    canvas: Canvas2D;
    surface: GpuDirectSurface;
    bounds: Rect;
    opacity = 1.0'f32;
    fallback: RasterSurface = nil
) =
  if canvas.isNil:
    raise newException(ValueError, "canvas cannot be nil")
  if surface.isNil or surface.isClosed:
    raise newException(ValueError, "GPU direct surface cannot be nil or closed")
  if not bounds.finite or bounds.isEmpty:
    raise newException(ValueError, "GPU direct surface bounds must be finite and positive")
  canvas.commands.add CanvasCommand(
    kind: cckDrawGpuDirectSurface,
    gpuDirectSurface: surface,
    gpuFallbackSurface: fallback,
    gpuSurfaceRect: bounds,
    gpuSurfaceOpacity: clamp(opacity, 0.0'f32, 1.0'f32),
    gpuSurfaceFillContent: false
  )
  canvas.touch()

proc drawGpuDirectSurfaceToContent*(
    canvas: Canvas2D;
    surface: GpuDirectSurface;
    opacity = 1.0'f32;
    fallback: RasterSurface = nil
) =
  if canvas.isNil:
    raise newException(ValueError, "canvas cannot be nil")
  if surface.isNil or surface.isClosed:
    raise newException(ValueError, "GPU direct surface cannot be nil or closed")
  canvas.commands.add CanvasCommand(
    kind: cckDrawGpuDirectSurface,
    gpuDirectSurface: surface,
    gpuFallbackSurface: fallback,
    gpuSurfaceRect: rect(0, 0, 0, 0),
    gpuSurfaceOpacity: clamp(opacity, 0.0'f32, 1.0'f32),
    gpuSurfaceFillContent: true
  )
  canvas.touch()

proc containsRasterSurface*(canvas: Canvas2D; surface: RasterSurface): bool =
  if canvas.isNil or surface.isNil:
    return false
  for command in canvas.commands:
    if command.kind == cckDrawRasterSurface and command.rasterSurface == surface:
      return true

proc noteRasterUpdate*(canvas: Canvas2D; surface: RasterSurface): bool =
  ## Advances the display-list revision without rebuilding retained commands.
  if not canvas.containsRasterSurface(surface):
    return false
  canvas.touch()
  true

proc withOpacity(color: Color; opacity: float32): Color =
  rgba(color.r, color.g, color.b, color.a * opacity)

proc withOpacity(gradient: LinearGradient; opacity: float32): LinearGradient =
  result = gradient
  result.stops.setLen(0)
  for stop in gradient.stops:
    result.stops.add colorStop(stop.color.withOpacity(opacity), stop.offset)

proc paintCommands*(
    canvas: Canvas2D;
    owner: NodeId;
    bounds: Rect;
    opacity = 1.0'f32;
    resolveBounds = true
): seq[PaintCommand] =
  ## Convert retained local commands at the paint boundary. The display list
  ## remains independent of window placement and can be reused after layout,
  ## scrolling, or DPI changes without being rebuilt.
  let offset = vec2(bounds.x, bounds.y)
  result = newSeqOfCap[PaintCommand](canvas.commands.len + 8)
  type CanvasPaintScope = enum
    cpsTransform,
    cpsLayer,
    cpsClip
  var scopes: seq[CanvasPaintScope]
  var savedScopeDepths: seq[int]
  var hasTransform = false
  for command in canvas.commands:
    case command.kind
    of cckSaveTransform:
      savedScopeDepths.add scopes.len
    of cckRestoreTransform:
      if savedScopeDepths.len > 0:
        let savedDepth = savedScopeDepths.pop()
        while scopes.len > savedDepth:
          case scopes.pop()
          of cpsTransform:
            result.add popTransform()
          of cpsLayer:
            result.add popLayer()
          of cpsClip:
            result.add popClip()
    of cckPushTransform:
      let placementTransform =
        translationAffine2D(offset.x, offset.y) *
        command.transform *
        translationAffine2D(-offset.x, -offset.y)
      result.add pushTransform(placementTransform)
      scopes.add cpsTransform
      hasTransform = true
    of cckPushLayer:
      result.add pushLayer(
        command.layerBounds.translated(offset),
        command.layerOpacity,
        command.layerCompositeMode,
        command.layerColorFilter
      )
      scopes.add cpsLayer
    of cckPopLayer:
      if scopes.len > 0 and scopes[^1] == cpsLayer:
        result.add popLayer()
        discard scopes.pop()
    of cckPushClip:
      result.add pushClip(command.clipRect.translated(offset), command.clipRadius)
      scopes.add cpsClip
    of cckPopClip:
      if scopes.len > 0 and scopes[^1] == cpsClip:
        result.add popClip()
        discard scopes.pop()
    of cckFillRect:
      result.add fillRect(
        command.fillRect.translated(offset),
        command.fillColor.withOpacity(opacity),
        command.fillRadius,
        some(owner)
      )
    of cckFillLinearGradient:
      result.add fillLinearGradient(
        command.gradientRect.translated(offset),
        command.gradient.withOpacity(opacity),
        command.gradientRadius,
        some(owner)
      )
    of cckStrokeRect:
      result.add strokeRect(
        command.strokeRect.translated(offset),
        command.strokeColor.withOpacity(opacity),
        command.strokeWidth,
        command.strokeRadius,
        some(owner)
      )
    of cckStrokePath:
      if command.path.drawable and command.pathWidth > 0:
        result.add PaintCommand(
          kind: pcStrokePath,
          owner: some(owner),
          path: command.path.translated(offset),
          pathOutline: command.pathOutline.translated(offset),
          pathColor: command.pathColor.withOpacity(opacity),
          pathWidth: command.pathWidth,
          pathLineCap: command.pathLineCap,
          pathLineJoin: command.pathLineJoin,
          pathMiterLimit: command.pathMiterLimit,
          pathDashPattern: command.pathDashPattern,
          pathDashOffset: command.pathDashOffset
        )
    of cckFillPath:
      if command.fillPathValue.fillable:
        result.add fillPath(
          command.fillPathValue.translated(offset),
          command.fillPathColor.withOpacity(opacity),
          command.fillPathRule,
          some(owner)
        )
    of cckDrawText:
      result.add drawText(
        owner,
        command.text,
        command.textPosition.translated(offset),
        command.textColor.withOpacity(opacity),
        command.textStyle,
        command.textMaxWidth
      )
    of cckDrawImage:
      result.add drawImage(
        owner,
        command.imageSource,
        command.imageRect.translated(offset),
        command.imageOpacity * opacity,
        command.imageStyle
      )
    of cckDrawRasterSurface:
      let destination =
        if command.rasterFillContent:
          bounds
        else:
          command.rasterRect.translated(offset)
      result.add drawRasterSurface(
        owner,
        command.rasterSurface,
        destination,
        command.rasterOpacity * opacity,
        command.rasterSourceRegion,
        command.rasterTint
      )
    of cckDrawGpuDirectSurface:
      let destination =
        if command.gpuSurfaceFillContent:
          bounds
        else:
          command.gpuSurfaceRect.translated(offset)
      result.add drawGpuDirectSurface(
        owner,
        command.gpuDirectSurface,
        destination,
        command.gpuSurfaceOpacity * opacity,
        command.gpuFallbackSurface
      )
  while scopes.len > 0:
    case scopes.pop()
    of cpsTransform:
      result.add popTransform()
    of cpsLayer:
      result.add popLayer()
    of cpsClip:
      result.add popClip()
  if resolveBounds and hasTransform:
    result.resolveTransformBounds()

proc renderSurfaceDescriptor*(
    canvas: Canvas2D;
    name = "canvas-2d";
    onUnmount: proc() {.closure.} = nil
): RenderSurfaceDescriptor =
  var gestures = initTouchGestureRecognizer()
  var lastTouchTime: uint64

  proc cancelGestures() =
    let canceled = gestures.cancel(lastTouchTime)
    if canceled.isSome and not canvas.onTouchGesture.isNil:
      canvas.onTouchGesture(canvas, canceled.get)

  RenderSurfaceDescriptor(
    name: name,
    callbacks: RenderSurfaceCallbacks(
      onGamepad: proc(event: GamepadEvent): bool =
        not canvas.onGamepad.isNil and canvas.onGamepad(canvas, event),
      onInput: proc(event: RenderSurfaceInput): bool =
        if event.event.kind == iekBlur:
          cancelGestures()
        if not canvas.onTouchGesture.isNil and
            event.event.kind in {iekTouchStart, iekTouchMove, iekTouchEnd, iekTouchCancel} and
            event.event.pointer.isSome and event.event.position.isSome:
          let sample = event.event
          let kind =
            case sample.kind
            of iekTouchStart: tgsDown
            of iekTouchMove: tgsMove
            of iekTouchEnd: tgsUp
            else: tgsCancel
          lastTouchTime = sample.timestamp
          let outcome = gestures.feedEvents(TouchGestureSample(kind: kind,
            contact: (sample.touchDeviceId, sample.pointer.get.deviceId),
            position: sample.position.get, timestamp: sample.timestamp))
          let callback = canvas.onTouchGesture
          if outcome.gesture.isSome:
            callback(canvas, outcome.gesture.get)
          if outcome.swipe.isSome and canvas.onTouchGesture == callback:
            callback(canvas, outcome.swipe.get)
          result = true
        if not canvas.onInput.isNil:
          result = canvas.onInput(canvas, event) or result,
      inputDeadline: proc(): Option[uint64] =
        if canvas.onTouchGesture.isNil: none(uint64)
        else: gestures.nextLongPressDeadline(),
      onInputDeadline: proc(nowNs: uint64) =
        let gesture = gestures.advanceTouchTime(nowNs)
        if gesture.isSome and not canvas.onTouchGesture.isNil:
          lastTouchTime = nowNs
          canvas.onTouchGesture(canvas, gesture.get),
      onInputCanceled: cancelGestures,
      onFrame: proc(frame: RenderSurfaceFrame): RenderSurfaceFrameResult =
        result = rsfIdle
        if not canvas.onFrame.isNil and
            canvas.onFrame(canvas, frame) == rsfRequestNext:
          result = rsfRequestNext
        if canvas.runFrameObservers(frame) == rsfRequestNext:
          result = rsfRequestNext,
      onVisibility: proc(visible: bool) =
        if not visible:
          cancelGestures(),
      onDeviceLost: cancelGestures,
      onUnmount: proc() =
        try:
          cancelGestures()
        finally:
          if not onUnmount.isNil:
            onUnmount()
    )
  )
