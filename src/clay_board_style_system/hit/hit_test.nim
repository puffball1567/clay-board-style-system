import std/options
import ../core/[computed_style, geometry, node, style_resolver]
import ../layout/layout
import ../layout/overflow_geometry
import ../layout/presentation
import ../layout/scroll_state
import ../layout/scrollbar_geometry
import ../layout/transform_geometry

type
  TouchPanAxis* = enum
    tpaHorizontal, tpaVertical

  HitRegionKind* = enum
    hrContent,
    hrScrollbarTrackX,
    hrScrollbarThumbX,
    hrScrollbarTrackY,
    hrScrollbarThumbY

  HitRegion* = object
    node*: NodeId
    rect*: Rect
    localOrigin*: Option[Vec2]
    zIndex*: int
    cursor*: Option[CursorKind]
    kind*: HitRegionKind
    scrollbarTrack*: Option[Rect]
    scrollbarThumb*: Option[Rect]
    shape*: Option[TransformedRect]
    clipShapes*: seq[TransformedRect]
    blockedTouchPan*: set[TouchPanAxis]

  HitTestResult* = object
    node*: NodeId
    local*: Vec2
    cursor*: Option[CursorKind]
    kind*: HitRegionKind
    scrollbarTrack*: Option[Rect]
    scrollbarThumb*: Option[Rect]
    blockedTouchPan*: set[TouchPanAxis]

proc blockedPan(action: TouchAction): set[TouchPanAxis] =
  case action
  of taNoneTouch, taPinchZoom: {tpaHorizontal, tpaVertical}
  of taPanX: {tpaVertical}
  of taPanY: {tpaHorizontal}
  of taAutoTouch, taManipulation: {}

proc isScrollbar*(kind: HitRegionKind): bool =
  kind != hrContent

proc isScrollbarThumb*(kind: HitRegionKind): bool =
  kind in {hrScrollbarThumbX, hrScrollbarThumbY}

proc isHorizontalScrollbar*(kind: HitRegionKind): bool =
  kind in {hrScrollbarTrackX, hrScrollbarThumbX}

proc buildHitRegions*(layout: LayoutResult): seq[HitRegion] =
  for index, item in layout.boxes:
    if item.rect.w > 0 and item.rect.h > 0:
      result.add HitRegion(
        node: item.node,
        rect: item.rect,
        localOrigin: some(vec2(item.rect.x, item.rect.y)),
        zIndex: item.zIndex * 100000 + index
      )

proc buildHitRegions*(layout: LayoutResult; styles: ResolvedTree): seq[HitRegion] =
  for index, item in layout.boxes:
    let visual {.cursor.} = styles.styles[item.node.nodeIndex].visual
    if item.rect.w > 0 and item.rect.h > 0 and visual.visible and visual.pointerEvents != peNone:
      result.add HitRegion(
        node: item.node,
        rect: item.rect,
        localOrigin: some(vec2(item.rect.x, item.rect.y)),
        zIndex: item.zIndex * 100000 + index,
        cursor: visual.cursor,
        blockedTouchPan: visual.touchAction.blockedPan
      )

proc hidesContents(style: ComputedStyle): bool =
  style.visual.contentVisibility.isSome and style.visual.contentVisibility.get == "hidden"

proc inheritedCursor(tree: Tree; styles: ResolvedTree; id: NodeId): Option[CursorKind] =
  var current = some(id)
  while current.isSome:
    let currentId = current.get
    let cursor {.cursor.} = styles.styles[currentId.nodeIndex].visual.cursor
    if cursor.isSome:
      return cursor
    current = tree.nodes[currentId.nodeIndex].parent
  none(CursorKind)

proc addHitRegions(
    tree: Tree;
    layout: LayoutResult;
    boxIndices: openArray[int];
    styles: ResolvedTree;
    scroll: ScrollState;
    id: NodeId;
    translation: Vec2;
    inheritedClip: Option[Rect];
    inheritedClipShapes: seq[TransformedRect];
    inheritedTransform: Affine2D;
    inheritedPanBlocks: set[TouchPanAxis];
    output: var seq[HitRegion]
) =
  let boxIndex = boxIndices.boxIndexFor(id)
  if boxIndex < 0:
    return
  let item = layout.boxes[boxIndex]
  let style {.cursor.} = styles.styles[id.nodeIndex]
  if not style.visual.visible or style.layout.display == dkNone:
    return
  let panBlocks = inheritedPanBlocks + style.visual.touchAction.blockedPan

  let nodeRect = item.rect.translated(translation)
  let worldTransform = inheritedTransform * resolvedTransform(
    style, nodeRect, item.padding
  )
  let nodeShape = transformedRect(nodeRect, worldTransform)
  var visibleRect = nodeShape.bounds
  if inheritedClip.isSome:
    visibleRect = visibleRect.intersection(inheritedClip.get)

  if not visibleRect.isEmpty and style.visual.pointerEvents != peNone:
    output.add HitRegion(
      node: id,
      rect: visibleRect,
      localOrigin: some(vec2(nodeRect.x, nodeRect.y)),
      zIndex: item.zIndex * 100000 + boxIndex,
      cursor: tree.inheritedCursor(styles, id),
      shape: some(nodeShape),
      clipShapes: inheritedClipShapes,
      blockedTouchPan: panBlocks
    )

  if style.hidesContents:
    return

  var childClip = inheritedClip
  var childClipShapes = inheritedClipShapes
  if tree.nodes[id.nodeIndex].kind == nkBox and style.clipsOverflow():
    let ownClipSource = overflowClipRect(nodeRect, style, item.padding)
    let ownClipShape = transformedRect(ownClipSource, worldTransform)
    let ownClip = ownClipShape.bounds
    childClipShapes.add ownClipShape
    childClip =
      if childClip.isSome: some(childClip.get.intersection(ownClip))
      else: some(ownClip)
    if childClip.get.isEmpty:
      return

  let offset = scroll.scrollOffset(id)
  let childTranslation = vec2(translation.x - offset.x, translation.y - offset.y)
  for child in tree.nodes[id.nodeIndex].children:
    addHitRegions(
      tree, layout, boxIndices, styles, scroll, child, childTranslation,
      childClip, childClipShapes, worldTransform, panBlocks, output
    )

  if tree.nodes[id.nodeIndex].kind == nkBox and
      style.visual.pointerEvents != peNone:
    let metrics = scroll.metricsFor(id)
    if metrics.isSome:
      let scrollbars = scrollbarGeometry(nodeRect, style, metrics.get)
      template addScrollbarRegions(
          axis: ScrollbarAxisGeometry;
          trackKind, thumbKind: HitRegionKind
      ) =
        var visibleTrack = axis.track
        var visibleThumb = axis.thumb
        if inheritedClip.isSome:
          visibleTrack = visibleTrack.intersection(inheritedClip.get)
          visibleThumb = visibleThumb.intersection(inheritedClip.get)
        if not visibleTrack.isEmpty:
          output.add HitRegion(
            node: id,
            rect: visibleTrack,
            localOrigin: some(vec2(nodeRect.x, nodeRect.y)),
            zIndex: item.zIndex * 100000 + boxIndex,
            kind: trackKind,
            scrollbarTrack: some(axis.track),
            scrollbarThumb: some(axis.thumb),
            shape: some(transformedRect(axis.track, worldTransform)),
            clipShapes: inheritedClipShapes
          )
        if not visibleThumb.isEmpty:
          output.add HitRegion(
            node: id,
            rect: visibleThumb,
            localOrigin: some(vec2(nodeRect.x, nodeRect.y)),
            zIndex: item.zIndex * 100000 + boxIndex,
            kind: thumbKind,
            scrollbarTrack: some(axis.track),
            scrollbarThumb: some(axis.thumb),
            shape: some(transformedRect(axis.thumb, worldTransform)),
            clipShapes: inheritedClipShapes
          )
      if scrollbars.horizontal.isSome:
        addScrollbarRegions(
          scrollbars.horizontal.get, hrScrollbarTrackX, hrScrollbarThumbX
        )
      if scrollbars.vertical.isSome:
        addScrollbarRegions(
          scrollbars.vertical.get, hrScrollbarTrackY, hrScrollbarThumbY
        )

proc buildHitRegions*(
    tree: Tree;
    layout: LayoutResult;
    styles: ResolvedTree;
    scroll: ScrollState
): seq[HitRegion] =
  if tree.root.isSome:
    withLayoutBoxIndices(layout, tree.nodes.len, boxIndices):
      addHitRegions(
        tree, layout, boxIndices, styles, scroll, tree.root.get, vec2(0, 0),
        none(Rect), @[], identityAffine2D(), {}, result
      )

proc buildHitRegionsForSubtree*(
    tree: Tree;
    layout: LayoutResult;
    styles: ResolvedTree;
    root: NodeId;
    scroll: ScrollState
): seq[HitRegion] =
  ## Recomputes presentation coordinates only for `root` and its descendants.
  ## Ancestor scroll translations and overflow clips are retained so the
  ## result is interchangeable with the corresponding span of a full build.
  if root.nodeIndex < 0 or root.nodeIndex >= tree.nodes.len:
    return
  withLayoutBoxIndices(layout, tree.nodes.len, boxIndices):
    let context = ancestorPresentationContext(
      tree, layout, boxIndices, styles, scroll, root
    )
    if context.visible:
      var panBlocks: set[TouchPanAxis]
      var ancestor = tree.nodes[root.nodeIndex].parent
      while ancestor.isSome:
        let node = ancestor.get.nodeIndex
        panBlocks = panBlocks + styles.styles[node].visual.touchAction.blockedPan
        ancestor = tree.nodes[node].parent
      addHitRegions(
        tree, layout, boxIndices, styles, scroll, root, context.translation,
        context.clip, context.clipShapes, context.transform, panBlocks, result
      )

proc buildHitRegionsForSubtree*(
    tree: Tree;
    layout: LayoutResult;
    styles: ResolvedTree;
    root: NodeId
): seq[HitRegion] =
  buildHitRegionsForSubtree(
    tree, layout, styles, root, initScrollState()
  )

proc buildHitRegions*(tree: Tree; layout: LayoutResult; styles: ResolvedTree): seq[HitRegion] =
  buildHitRegions(tree, layout, styles, initScrollState())

proc stackingLayer(region: HitRegion): int =
  region.zIndex div 100000

proc isBetterHit(candidate, current: HitRegion): bool =
  let candidateLayer = candidate.stackingLayer()
  let currentLayer = current.stackingLayer()
  if candidateLayer != currentLayer:
    return candidateLayer > currentLayer

  if candidate.kind.isScrollbar != current.kind.isScrollbar:
    return candidate.kind.isScrollbar
  if candidate.kind.isScrollbarThumb != current.kind.isScrollbarThumb:
    return candidate.kind.isScrollbarThumb

  let currentArea = current.rect.w * current.rect.h
  let candidateArea = candidate.rect.w * candidate.rect.h
  candidateArea < currentArea or (candidateArea == currentArea and candidate.zIndex > current.zIndex)

proc localPoint*(region: HitRegion; point: Vec2): Vec2 =
  ## Convert a window point, including points outside a captured region.
  let untransformed =
    if region.shape.isSome and region.shape.get.inverseTransform.isSome:
      region.shape.get.inverseTransform.get.transformPoint(point)
    else:
      point
  let origin = region.localOrigin.get(vec2(region.rect.x, region.rect.y))
  vec2(untransformed.x - origin.x, untransformed.y - origin.y)

proc hitTest*(regions: openArray[HitRegion]; point: Vec2): Option[HitTestResult] =
  var best: Option[HitRegion]
  for region in regions:
    let insideShape =
      if region.shape.isSome: region.shape.get.contains(point)
      else: region.rect.contains(point)
    var insideClips = true
    if insideShape:
      for clip in region.clipShapes:
        if not clip.contains(point):
          insideClips = false
          break
    if insideShape and insideClips:
      if best.isNone:
        best = some(region)
      elif region.isBetterHit(best.get):
        best = some(region)

  if best.isSome:
    let region = best.get
    return some(HitTestResult(
      node: region.node,
      local: region.localPoint(point),
      cursor: region.cursor,
      kind: region.kind,
      scrollbarTrack: region.scrollbarTrack,
      scrollbarThumb: region.scrollbarThumb,
      blockedTouchPan: region.blockedTouchPan
    ))
  none(HitTestResult)

proc cursorAt*(regions: openArray[HitRegion]; point: Vec2): CursorKind =
  let hit = hitTest(regions, point)
  if hit.isSome and hit.get.cursor.isSome:
    hit.get.cursor.get
  else:
    ckDefault

proc cursorForHit*(hit: Option[HitTestResult]): CursorKind =
  if hit.isSome and hit.get.cursor.isSome:
    hit.get.cursor.get
  else:
    ckDefault
