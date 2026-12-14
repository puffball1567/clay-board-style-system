## Opt-in, duration-based atlas playback. All times are monotonic milliseconds.
## The caller owns the UI loop and publishes the changed Motion Scene as usual.
import std/[algorithm, options]

import ../core/raster_surface
import ./[frame_scheduler, invalidation, motion_scene, motion_scene_timeline]

type
  SpriteFrame* = object
    sourceRegion*: RasterRegion
    durationMs*: int

  SpriteClip* = ref object
    regions: seq[RasterRegion]
    ends: seq[int64]  # Exclusive cumulative end times.

  SpriteFrameEvent* = object
    ## Sampled entries only. A late wake-up skips missed entries.
    index*: int
    iteration*: int64
    sourceRegion*: RasterRegion

  SpritePlaybackState* = enum
    spsRunning, spsPaused, spsFinished, spsCancelled

  SpritePlayer* = ref object
    clip: SpriteClip
    scene: MotionScene
    target: MotionObjectId
    atlas: MotionImageAsset
    expected: RasterRegion
    iterations: int
    originMs, lastMs: int64
    status: SpritePlaybackState
    current: Option[SpriteFrameEvent]

proc newSpriteClip*(frames: openArray[SpriteFrame]): SpriteClip =
  ## Copy the frame definitions so a clip can be shared across players.
  if frames.len == 0 or frames.len > maxMotionTrackKeyframes:
    raise newException(ValueError, "invalid sprite frame count")
  result = SpriteClip()
  var elapsed = 0'i64
  for frame in frames:
    let region = frame.sourceRegion
    if region.x < 0 or region.y < 0 or region.width <= 0 or region.height <= 0:
      raise newException(ValueError, "invalid sprite source region")
    if frame.durationMs <= 0 or frame.durationMs.int64 > high(int32).int64 - elapsed:
      raise newException(ValueError, "invalid sprite frame or clip duration")
    elapsed += frame.durationMs
    result.regions.add region
    result.ends.add elapsed

proc durationMs*(clip: SpriteClip): int64 =
  if clip.isNil or clip.ends.len == 0:
    raise newException(ValueError, "a sprite clip is required")
  clip.ends[^1]

proc sampleLoop*(clip: SpriteClip; elapsedMs: int64): tuple[
    index: int, sourceRegion: RasterRegion, remainingMs: int64] =
  ## Sample a repeating clip without allocating a player or changing a scene.
  if elapsedMs < 0:
    raise newException(ValueError, "negative sprite sample time")
  let position = elapsedMs mod clip.durationMs
  let index = clip.ends.upperBound(position)
  (index, clip.regions[index], clip.ends[index] - position)

proc motionSpriteTrack*(target: MotionObjectId; clip: SpriteClip): MotionSpriteTrack =
  ## Use a clip alongside position, color, and other tracks on a shared timeline.
  let total = clip.durationMs.float64
  var keys = newSeq[MotionSpriteKeyframe](clip.regions.len)
  for i, region in clip.regions:
    keys[i] = MotionSpriteKeyframe(sourceRegion: region,
      offset: if i == 0: 0.0 else: clip.ends[i - 1].float64 / total)
  motionSpriteTrack(target, keys)

proc newSpritePlayer*(
    scene: MotionScene; target: MotionObjectId; clip: SpriteClip;
    nowMs: int64; iterations = 1
): SpritePlayer =
  ## Zero iterations loops indefinitely. The first advance publishes the frame.
  discard clip.durationMs
  if nowMs < 0 or iterations < 0:
    raise newException(ValueError, "invalid sprite start time or iteration count")
  let value = scene.snapshot.objectById(target)
  if value.isNone or value.get.shape != msImage:
    raise newException(ValueError, "sprite playback requires an image object")
  let atlas = value.get.image
  for region in clip.regions:
    if region.x > atlas.width - region.width or
        region.y > atlas.height - region.height:
      raise newException(ValueError, "sprite frame is outside its image atlas")
  SpritePlayer(clip: clip, scene: scene, target: target, atlas: atlas,
    expected: value.get.sourceRegion, iterations: iterations, originMs: nowMs,
    lastMs: nowMs, status: spsRunning)

proc state*(player: SpritePlayer): SpritePlaybackState =
  if player.isNil: spsCancelled else: player.status

proc scene*(player: SpritePlayer): MotionScene =
  if player.isNil: nil else: player.scene

proc currentFrame*(player: SpritePlayer): Option[SpriteFrameEvent] =
  if player.isNil: none(SpriteFrameEvent) else: player.current

proc cancel*(player: SpritePlayer): bool {.discardable.} =
  if player.state notin {spsRunning, spsPaused}: return false
  player.status = spsCancelled
  true

proc stillBound(player: SpritePlayer): bool =
  # Keep edits to other objects and to this object's bounds or tint. Never
  # overwrite a replacement atlas or another producer's source-region change.
  let value = player.scene.snapshot.objectById(player.target)
  result = value.isSome and value.get.image == player.atlas and
    value.get.sourceRegion == player.expected
  if not result: discard player.cancel()

proc publish(player: SpritePlayer; region: RasterRegion) =
  let base = player.scene.snapshot
  var objects = newSeq[MotionObject](base.objectCount)
  for i in 0 ..< objects.len:
    objects[i] = base.objectAt(i).get
    if objects[i].id == player.target:
      objects[i].sourceRegion = region
  discard player.scene.replaceSnapshot(motionSceneSnapshot(base.viewportSize, objects))
  player.expected = region

proc updateTime(player: SpritePlayer; nowMs: int64) =
  let now = max(player.lastMs, nowMs)
  if player.status == spsPaused:
    player.originMs += now - player.lastMs
  player.lastMs = now

proc sample(player: SpritePlayer; scheduler: var FrameScheduler;
    nowMs: int64; pausing: bool): Option[SpriteFrameEvent] =
  if player.state notin {spsRunning, spsPaused} or not player.stillBound: return
  player.updateTime(nowMs)
  if player.status == spsPaused: return
  let elapsed = player.lastMs - player.originMs
  let duration = player.clip.durationMs
  var iteration = elapsed div duration
  var index: int
  if player.iterations > 0 and iteration >= player.iterations:
    player.status = spsFinished
    iteration = player.iterations.int64 - 1
    index = player.clip.regions.high
  else:
    let frame = player.clip.sampleLoop(elapsed)
    index = frame.index
    if pausing:
      player.status = spsPaused
    else:
      scheduler.requestDeadline((player.lastMs.float64 + frame.remainingMs.float64) / 1000.0)

  let entry = SpriteFrameEvent(index: index, iteration: iteration,
    sourceRegion: player.clip.regions[index])
  if player.current.isSome and player.current.get == entry: return
  if entry.sourceRegion != player.expected:
    player.publish(entry.sourceRegion)
    scheduler.markDirty(ddPaint)
  player.current = some(entry)
  player.current

proc advance*(player: SpritePlayer; scheduler: var FrameScheduler;
    nowMs: int64): Option[SpriteFrameEvent] {.discardable.} =
  ## Returns an event on first entry and when the sampled frame or loop changes.
  player.sample(scheduler, nowMs, false)

proc pause*(player: SpritePlayer; scheduler: var FrameScheduler;
    nowMs: int64): Option[SpriteFrameEvent] {.discardable.} =
  ## Sample the pause point without requesting a new wake-up.
  player.sample(scheduler, nowMs, true)

proc resume*(player: SpritePlayer; nowMs: int64): bool {.discardable.} =
  ## Call advance on this wake-up to merge the next deadline.
  if player.state != spsPaused or not player.stillBound: return false
  player.updateTime(nowMs)
  player.status = spsRunning
  true
