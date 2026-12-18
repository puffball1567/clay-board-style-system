## Shared collision rules. The world snapshots the rules at creation time.
import std/options

const
  maxPhysicsLayers* = 32
  maxPhysicsQueryHits* = 4096
  staticPhysicsLayer* = 0
  dynamicPhysicsLayer* = 1

type
  PhysicsLayers* = object
    count: int
    masks: array[maxPhysicsLayers, uint32]

  PhysicsOverlap* = object
    bodyKeys*: seq[uint64]  ## Unique keys, sorted within the returned subset.
    truncated*: bool        ## At least one more body matched.

func len*(layers: PhysicsLayers): int = layers.count

func checkPhysicsLayer*(layer: int; count = maxPhysicsLayers) =
  if layer < 0 or layer >= count or layer >= maxPhysicsLayers:
    raise newException(ValueError, "physics layer outside the configured range")

func setCollision*(layers: var PhysicsLayers; a, b: int; enabled: bool) =
  ## Configure both directions, including same-layer pairs.
  checkPhysicsLayer(a, layers.count)
  checkPhysicsLayer(b, layers.count)
  if enabled:
    layers.masks[a] = layers.masks[a] or (1'u32 shl b)
    layers.masks[b] = layers.masks[b] or (1'u32 shl a)
  else:
    layers.masks[a] = layers.masks[a] and not (1'u32 shl b)
    layers.masks[b] = layers.masks[b] and not (1'u32 shl a)

func initPhysicsLayers*(count = 2; enableAll = true): PhysicsLayers =
  ## By default every pair except static-layer self-collision is enabled.
  if count notin 2 .. maxPhysicsLayers:
    raise newException(ValueError, "expected 2 to 32 physics layers")
  result.count = count
  if enableAll:
    let mask = uint32((1'u64 shl count) - 1)
    for i in 0 ..< count: result.masks[i] = mask
    result.setCollision(staticPhysicsLayer, staticPhysicsLayer, false)

func collisionMask*(layers: PhysicsLayers; layer: int): uint32 =
  checkPhysicsLayer(layer, layers.count)
  layers.masks[layer]

func canCollide*(layers: PhysicsLayers; a, b: int): bool =
  checkPhysicsLayer(b, layers.count)
  (layers.collisionMask(a) and (1'u32 shl b)) != 0

func bodyLayer*(layer: Option[int]; dynamic: bool): int =
  result = layer.get(if dynamic: dynamicPhysicsLayer else: staticPhysicsLayer)
  checkPhysicsLayer(result)

func checkPhysicsQueryLimit*(maxHits: int) =
  if maxHits notin 1 .. maxPhysicsQueryHits:
    raise newException(ValueError, "expected a physics query limit from 1 to 4096")
