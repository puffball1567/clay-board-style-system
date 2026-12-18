import std/options

import ../core/[geometry, raster_surface]
import ../runtime/gpu_direct_surface
import ./[dirty_tiles, paint_command]

type
  PaintResourceRevisions = tuple[primary, fallback: uint64]

  RetainedDamagePlan* = object
    ## Backend-neutral result for one retained paint comparison.
    dirtyTiles*, totalTiles*: int
    regions*: seq[Rect]
    fullRepaint*: bool

  RetainedDamageTracker* = object
    ## Retains the previous paint snapshot and maps bounded changes to tiles.
    ## Backend adapters consume the plan; this object owns no render resource.
    grid: DirtyTileGrid
    previousCommands: seq[PaintCommand]
    previousBounds: seq[Option[Rect]]
    previousResourceRevisions: seq[PaintResourceRevisions]
    initialized: bool

proc initRetainedDamageTracker*(
    width, height: int;
    tileSize = DefaultDirtyTileSize
): RetainedDamageTracker =
  ## Creates a bounded tracker for one fixed-size retained target.
  RetainedDamageTracker(grid: initDirtyTileGrid(width, height, tileSize))

proc width*(tracker: RetainedDamageTracker): int {.inline.} =
  tracker.grid.width

proc height*(tracker: RetainedDamageTracker): int {.inline.} =
  tracker.grid.height

proc tileSize*(tracker: RetainedDamageTracker): int {.inline.} =
  tracker.grid.tileSize

proc isInitialized*(tracker: RetainedDamageTracker): bool {.inline.} =
  tracker.initialized

proc reset*(
    tracker: var RetainedDamageTracker;
    width, height: int;
    tileSize = DefaultDirtyTileSize
) =
  ## Drops the retained snapshot after a target size or tile-policy change.
  tracker = initRetainedDamageTracker(width, height, tileSize)

proc resourceRevisions(commands: openArray[PaintCommand]): seq[PaintResourceRevisions] =
  result = newSeq[PaintResourceRevisions](commands.len)
  for index, command in commands:
    case command.kind
    of pcDrawRasterSurface:
      result[index].primary = command.rasterSurface.revision
    of pcDrawGpuDirectSurface:
      # The readback can complete on a different frame than direct publication.
      result[index].fallback = command.gpuFallbackSurface.revision
      if not command.gpuDirectSurface.isStale:
        result[index].primary = command.gpuDirectSurface.presentedRevision
    else:
      discard

proc markCommandDamage(
    grid: var DirtyTileGrid;
    command: PaintCommand;
    bounds: Option[Rect]
): bool =
  if command.isPaintScopeCommand or not command.hasConservativeDamageBounds or
      bounds.isNone:
    return false
  discard grid.markDirty(bounds.get)
  true

proc markRasterResourceDamage(
    grid: var DirtyTileGrid;
    commands: openArray[PaintCommand];
    commandIndex: int;
    previousRevision: uint64
): bool =
  let command = commands[commandIndex]
  if command.kind != pcDrawRasterSurface or command.rasterSurface.isNil or
      command.rasterRect.isEmpty:
    return false
  let source = command.rasterSourceRegion
  if source.width <= 0 or source.height <= 0:
    return false
  var regions: seq[RasterRegion]
  if not command.rasterSurface.collectDirtyRegionsSince(previousRevision, regions):
    return false
  for dirty in regions:
    let x0 = max(dirty.x, source.x)
    let y0 = max(dirty.y, source.y)
    let x1 = min(dirty.x + dirty.width, source.x + source.width)
    let y1 = min(dirty.y + dirty.height, source.y + source.height)
    if x0 >= x1 or y0 >= y1:
      continue
    let local = rect(
      command.rasterRect.x +
        (x0 - source.x).float32 / source.width.float32 * command.rasterRect.w,
      command.rasterRect.y +
        (y0 - source.y).float32 / source.height.float32 * command.rasterRect.h,
      (x1 - x0).float32 / source.width.float32 * command.rasterRect.w,
      (y1 - y0).float32 / source.height.float32 * command.rasterRect.h
    )
    let resolved = commands.resolvedVisualBoundsFor(commandIndex, local)
    if resolved.isSome:
      discard grid.markDirty(resolved.get)
  true

proc plan*(
    tracker: var RetainedDamageTracker;
    commands: openArray[PaintCommand];
    forceFullRepaint: bool;
    repaintRegions: openArray[Rect]
): RetainedDamagePlan =
  ## Compares and retains `commands`, returning regions that must be replayed.
  ## Merges explicitly requested repaint regions with changes in the snapshot.
  ## Unbounded changes conservatively mark the complete target.
  if tracker.grid.width <= 0 or tracker.grid.height <= 0:
    raise newException(ValueError, "retained damage tracker is not initialized")
  tracker.grid.clear()
  var currentResourceRevisions = resourceRevisions(commands)
  var currentBounds = resolvedVisualBounds(commands)
  var fullRepaint = forceFullRepaint or not tracker.initialized

  if not fullRepaint:
    var oldEnd = tracker.previousCommands.len
    var newEnd = commands.len
    # A wrapped map can change the number of draws before an unrelated panel.
    # Match the unchanged tail from the end so shifted indices alone cause no
    # damage. A changed scope in the remaining range still forces full repaint.
    if oldEnd != newEnd:
      while oldEnd > 0 and newEnd > 0 and
          tracker.previousResourceRevisions[oldEnd - 1] == currentResourceRevisions[newEnd - 1] and
          tracker.previousBounds[oldEnd - 1] == currentBounds[newEnd - 1] and
          samePaintCommand(tracker.previousCommands[oldEnd - 1], commands[newEnd - 1]):
        dec oldEnd
        dec newEnd
    let commonLength = min(oldEnd, newEnd)
    for index in 0 ..< commonLength:
      let commandChanged = not samePaintCommand(
        tracker.previousCommands[index], commands[index]
      )
      let resourceChanged =
        tracker.previousResourceRevisions[index] != currentResourceRevisions[index]
      if not commandChanged and not resourceChanged:
        continue
      if not commandChanged and resourceChanged and
          commands[index].kind == pcDrawRasterSurface:
        if not tracker.grid.markRasterResourceDamage(commands, index,
            tracker.previousResourceRevisions[index].primary) and
            not tracker.grid.markCommandDamage(commands[index], currentBounds[index]):
          fullRepaint = true
          break
        continue
      if not tracker.grid.markCommandDamage(
          tracker.previousCommands[index], tracker.previousBounds[index]
        ) or not tracker.grid.markCommandDamage(commands[index], currentBounds[index]):
        fullRepaint = true
        break

    if not fullRepaint and oldEnd > commonLength:
      for index in commonLength ..< oldEnd:
        if not tracker.grid.markCommandDamage(
            tracker.previousCommands[index], tracker.previousBounds[index]
        ):
          fullRepaint = true
          break
    if not fullRepaint and newEnd > commonLength:
      for index in commonLength ..< newEnd:
        if not tracker.grid.markCommandDamage(commands[index], currentBounds[index]):
          fullRepaint = true
          break

  if fullRepaint:
    tracker.grid.clear()
    tracker.grid.markAll()
  else:
    for region in repaintRegions:
      discard tracker.grid.markDirty(region)

  result = RetainedDamagePlan(
    dirtyTiles: tracker.grid.dirtyTileCount,
    totalTiles: tracker.grid.totalTileCount,
    fullRepaint: fullRepaint,
    regions: tracker.grid.dirtyPixelRegions()
  )
  tracker.previousCommands = @commands
  tracker.previousBounds = move(currentBounds)
  tracker.previousResourceRevisions = move(currentResourceRevisions)
  tracker.initialized = true

proc plan*(
    tracker: var RetainedDamageTracker;
    commands: openArray[PaintCommand];
    forceFullRepaint = false
): RetainedDamagePlan =
  ## Returns the damage caused by changes to the retained paint snapshot.
  tracker.plan(commands, forceFullRepaint, [])
