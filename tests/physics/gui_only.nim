## This probe must build with no optional physics imports or installed bindings.
import clay_board_style_system
static:
  doAssert not declared(newAudioMixer)
  doAssert not declared(newAudioCapture)
  doAssert not declared(newSdl3CameraInput)
  doAssert not declared(capturePhysicsDebug)
  doAssert not declared(drawPhysicsDebug)
  doAssert not declared(newPhysics2D)
  doAssert not declared(newPhysics3D)
  doAssert not declared(initPhysicsClock)
  doAssert not declared(initPhysicsLayers)
  doAssert not declared(PhysicsSpring)
  doAssert not declared(addDistanceJoint)
let canvas = newCanvas2D()
canvas.fillRect(rect(0, 0, 10, 10), rgb(1, 0, 0))
doAssert canvas.commands.len == 1
