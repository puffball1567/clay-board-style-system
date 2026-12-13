import std/[options, unittest]
import clay_board_style_system
import clay_board_style_system/backends/ppm/raster
import clay_board_style_system/runtime/[motion_scene, motion_scene_gpu,
  motion_scene_timeline, motion_scene_ui, sprite_animation, sprite_animation_ui]

const id = MotionObjectId(1)

proc frame(x, ms: int): SpriteFrame =
  SpriteFrame(sourceRegion: rasterRegion(x, 0, 1, 1), durationMs: ms)

proc clip(): SpriteClip =
  newSpriteClip([frame(0, 100), frame(1, 250), frame(2, 50)])

proc initial(): MotionScene =
  let atlas = newMotionImageAsset(3, 1, @[
    255'u8, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255])
  newMotionScene(motionSceneSnapshot(size(8, 8), [
    motionSprite(id, rect(0, 0, 8, 8), atlas, rasterRegion(0, 0, 1, 1))]))

proc sprite(scene: MotionScene): MotionObject =
  scene.snapshot.objectById(id).get

suite "Duration-based sprite animation":
  test "unequal holds wake at boundaries and sample the same CPU and GPU region":
    let scene = initial()
    let atlas = scene.sprite.image
    let revision = scene.revision
    var frames = @[frame(0, 100), frame(1, 250), frame(2, 50)]
    let authored = newSpriteClip(frames)
    frames[1] = frame(2, 1)
    check authored.durationMs == 400
    let player = newSpritePlayer(scene, id, authored, 5000)
    var scheduler = initFrameScheduler()
    check player.currentFrame.isNone
    check player.advance(scheduler, 5000).get.index == 0
    check scheduler.nextDeadline.get == 5.1
    check player.advance(scheduler, 5099).isNone
    check scene.revision == revision
    check scheduler.consumeDirty() == {}
    scheduler.clearDeadline()
    check player.advance(scheduler, 5100).get.index == 1
    check scheduler.nextDeadline.get == 5.35
    check scheduler.consumeDirty() == {ddPaint}
    check scene.sprite.image == atlas
    check gpuMotionRectRecords(scene.snapshot)[0][0][3] == 1'f32 / 3'f32
    let image = render(scene.canvas.paintCommands(NodeId(0), rect(0, 0, 8, 8)),
      8, 8, rgb(0, 0, 0))
    check image.pixels[0 .. 2] == @[0'u8, 255, 0]
    scheduler.clearDeadline()
    check player.advance(scheduler, 5350).get.index == 2
    check scheduler.nextDeadline.get == 5.4
    scheduler.clearDeadline()
    check player.advance(scheduler, 5400).isNone
    check player.state == spsFinished
    check scheduler.nextDeadline.isNone
    check scene.sprite.sourceRegion.x == 2

  test "loop entries coalesce after sleep and the last frame holds":
    var scheduler = initFrameScheduler()
    let player = newSpritePlayer(initial(), id, clip(), 0, iterations = 3)
    check player.advance(scheduler, 400).get.iteration == 1
    check player.currentFrame.get.index == 0
    check player.advance(scheduler, 399).isNone
    scheduler.clearDeadline()
    let last = player.advance(scheduler, 9000).get
    check last.iteration == 2 and last.index == 2
    check player.state == spsFinished
    check scheduler.nextDeadline.isNone
    check not player.cancel()
    let looping = newSpritePlayer(initial(), id, clip(), 0, iterations = 0)
    let late = looping.advance(scheduler, 400_000_000_350'i64).get
    check late.iteration == 1_000_000_000 and late.index == 2
    check scheduler.nextDeadline.get == 400_000_000.4
    check looping.cancel()
    scheduler.clearDeadline()
    check looping.advance(scheduler, 400_000_000_400'i64).isNone
    check scheduler.nextDeadline.isNone

  test "repeated regions notify without paint and respect earlier deadlines":
    let scene = initial()
    let revision = scene.revision
    let player = newSpritePlayer(scene, id,
      newSpriteClip([frame(0, 20), frame(0, 30)]), 0, iterations = 0)
    var scheduler = initFrameScheduler()
    scheduler.requestDeadline(0.01)
    check player.advance(scheduler, 0).get.index == 0
    check scheduler.nextDeadline.get == 0.01
    scheduler.clearDeadline()
    check player.advance(scheduler, 20).get.index == 1
    check player.advance(scheduler, 20).isNone
    check player.advance(scheduler, 70).get.iteration == 1
    check scheduler.consumeDirty() == {}
    check scene.revision == revision

  test "pause samples once and excludes all paused wake-ups":
    let player = newSpritePlayer(initial(), id, clip(), 0)
    var scheduler = initFrameScheduler()
    check player.pause(scheduler, 125).get.index == 1
    check player.state == spsPaused
    check scheduler.consumeDirty() == {ddPaint}
    check player.advance(scheduler, 500).isNone
    check player.pause(scheduler, 700).isNone
    check scheduler.nextDeadline.isNone
    check player.resume(1000)
    check player.advance(scheduler, 1000).isNone
    check scheduler.nextDeadline.get == 1.225
    check player.advance(scheduler, 1225).get.index == 2

  test "unrelated edits survive and replacement of the source cancels":
    let scene = initial()
    let player = newSpritePlayer(scene, id, clip(), 0)
    var scheduler = initFrameScheduler()
    var changed = scene.sprite
    changed.bounds.x = 1
    let other = motionRect(MotionObjectId(2), rect(0, 0, 1, 1), rgb(1, 0, 0))
    scene.replaceSnapshot(motionSceneSnapshot(size(8, 8), [other, changed]))
    player.advance(scheduler, 100)
    check scene.snapshot.objectCount == 2 and scene.sprite.bounds.x == 1
    scheduler.clearDeadline()
    scene.replaceSnapshot(motionSceneSnapshot(size(8, 8), [changed]))
    check player.advance(scheduler, 350).isNone
    check scene.sprite.sourceRegion.x == 0
    check player.state == spsCancelled
    check scheduler.nextDeadline.isNone
    let paused = newSpritePlayer(scene, id, clip(), 0)
    paused.pause(scheduler, 0)
    scene.replaceSnapshot(initial().snapshot)
    check not paused.resume(200)
    check paused.state == spsCancelled

  test "a mounted sprite invalidates only paint and stops on disposal":
    let scene = initial()
    let player = newSpritePlayer(scene, id, clip(), 0)
    let ui = initUiRoot()
    let view = ui.motionScene(scene)
    var scheduler = initFrameScheduler()
    expect ValueError:
      discard player.advance(ui.motionScene(initial()), scheduler, 0)
    discard ui.consumeInvalidation()
    player.advance(view, scheduler, 100)
    check ui.consumeInvalidation().domains == {ddPaint}
    player.advance(view, scheduler, 120)
    check not ui.hasPendingInvalidation
    var interaction = initInteractionState()
    check ui.disposeSubtree(view.nodeHandle, interaction)
    scheduler.clearDeadline()
    player.advance(view, scheduler, 350)
    check player.state == spsCancelled
    check scheduler.nextDeadline.isNone

  test "duration clips can share a timeline with other properties":
    let scene = initial()
    let authored = clip()
    let timeline = newMotionTimeline(scene, [motionTrack(id, mspX, [
      FloatKeyframe(offset: 0, value: 0), FloatKeyframe(offset: 1, value: 8)])],
      authored.durationMs.float64 / 1000, 0,
      spriteTracks = [motionSpriteTrack(id, authored)])
    var scheduler = initFrameScheduler()
    timeline.advance(scheduler, 0.1)
    check scene.sprite.sourceRegion.x == 1
    check scene.sprite.bounds.x == 2

  test "invalid authoring and atlas overflows fail before any publication":
    let scene = initial()
    let before = scene.snapshot
    expect ValueError: discard newSpriteClip([])
    expect ValueError: discard newSpriteClip([frame(0, 0)])
    expect ValueError: discard newSpriteClip([frame(-1, 10)])
    expect ValueError: discard newSpriteClip([frame(0, high(int32)), frame(1, 1)])
    expect ValueError:
      discard newSpriteClip(newSeq[SpriteFrame](maxMotionTrackKeyframes + 1))
    expect ValueError: discard newSpritePlayer(scene, id, nil, 0)
    expect ValueError: discard newSpritePlayer(nil, id, clip(), 0)
    expect ValueError: discard newSpritePlayer(scene, id, clip(), -1)
    expect ValueError: discard newSpritePlayer(scene, id, clip(), 0, -1)
    expect ValueError:
      discard newSpritePlayer(scene, MotionObjectId(2), clip(), 0)
    expect ValueError:
      discard newSpritePlayer(scene, id,
        newSpriteClip([frame(0, 1), frame(high(int), 1)]), 0)
    check scene.snapshot == before

resetOutputFormatters()
