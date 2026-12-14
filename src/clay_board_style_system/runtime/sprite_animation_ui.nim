## Optional bridge to a mounted Canvas. Disposing the mount stops playback.
import std/options
import ./[frame_scheduler, invalidation, motion_scene_ui, sprite_animation]

proc advance*(player: SpritePlayer; view: MotionSceneHandle;
    scheduler: var FrameScheduler; nowMs: int64): Option[SpriteFrameEvent] {.discardable.} =
  if player.isNil or view.isNil or view.scene != player.scene:
    raise newException(ValueError, "sprite player and view must share a scene")
  if not view.valid:
    discard player.cancel()
    return
  result = player.advance(scheduler, nowMs)
  if view.publish(): scheduler.markDirty(ddPaint)
