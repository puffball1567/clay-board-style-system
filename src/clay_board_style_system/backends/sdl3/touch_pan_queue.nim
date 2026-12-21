import std/options
import ../../hit/hit_test
import ../../input/events
import ./renderer

const maxPanSamples = 32
const maxPanSampleGapNs = 20_000_000'u64

proc mergeTouchPanMotion*(
    aggregate: var Sdl3Event; next: Sdl3Event; axis: TouchPanAxis; direction: float32
): bool =
  if aggregate.kind != sekTouchMove or next.kind != sekTouchMove or
      aggregate.pointer.isNone or next.pointer.isNone or
      aggregate.touchDeviceId != next.touchDeviceId or
      aggregate.pointer.get.deviceId != next.pointer.get.deviceId or
      next.timestamp < aggregate.timestamp or
      next.timestamp - aggregate.timestamp > maxPanSampleGapNs:
    return false
  let step = if axis == tpaHorizontal: next.touchX - aggregate.touchX
    else: next.touchY - aggregate.touchY
  if not (step * direction > 0):
    return false
  let dx = aggregate.touchDx + next.touchDx
  let dy = aggregate.touchDy + next.touchDy
  aggregate = next
  aggregate.touchDx = dx
  aggregate.touchDy = dy
  true

proc coalesceOwnedTouchPan*(
    renderer: var Sdl3Renderer; interaction: InteractionState;
    event, next: var Sdl3Event
): bool =
  ## Returns true when a nonmergeable event has been read into next.
  if event.kind != sekTouchMove:
    return
  let input = event.pointerInputEvent()
  if input.isNone:
    return
  let pan = interaction.activeTouchPan(input.get)
  if pan.isNone:
    return
  let last = pan.get.last
  let direction = if pan.get.axis == tpaHorizontal: event.touchX - last.x
    else: event.touchY - last.y
  if direction == 0:
    return
  let first = event.timestamp
  for i in 1 ..< maxPanSamples:
    if not renderer.pollEvent(next):
      return
    if next.timestamp < first or next.timestamp - first > maxPanSampleGapNs or
        not event.mergeTouchPanMotion(next, pan.get.axis, direction):
      return true
