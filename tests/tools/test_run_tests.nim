import std/unittest

import ../../tools/run_tests

suite "test runner sharding":
  test "engine-dependent physics files run only through the native suite":
    for portable in [false, true]:
      for file in ["debug2d", "debug3d", "test_box2d", "test_jolt"]:
        check not isTestTarget("tests/physics/" & file & ".nim", portable)
      check isTestTarget("tests/physics/gui_only.nim", portable)
      check isTestTarget("tests/runtime/test_physics.nim", portable)

  test "one shard preserves every value in order":
    let values = @["a", "b", "c", "d"]
    check values.selectTestShard(0, 1) == values

  test "multiple shards partition values without overlap or loss":
    let values = @["a", "b", "c", "d", "e", "f", "g"]
    check values.selectTestShard(0, 3) == @["a", "d", "g"]
    check values.selectTestShard(1, 3) == @["b", "e"]
    check values.selectTestShard(2, 3) == @["c", "f"]

  test "invalid shard definitions fail closed":
    expect ValueError:
      discard @["a"].selectTestShard(0, 0)
    expect ValueError:
      discard @["a"].selectTestShard(-1, 1)
    expect ValueError:
      discard @["a"].selectTestShard(1, 1)
