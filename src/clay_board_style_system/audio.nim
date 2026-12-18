## Opt-in audio. All public operations run on one application thread.
## Only the C backend touches the device callback. Close owners explicitly.
import std/[math, os, tables]

const cbssMiniaudioDir {.strdefine.} = ""
when cbssMiniaudioDir.len > 0:
  {.passC: "-I" & quoteShell(cbssMiniaudioDir).}
when defined(linux):
  {.passL: "-lm -lpthread -ldl".}
{.compile: "backends/audio_bridge.c".}

{.push cdecl.}
proc errorText(code: cint): cstring {.importc: "cbss_audio_error".}
proc openMixer(outPtr: ptr pointer; output, rate: cint): cint {.importc: "cbss_mixer_open".}
proc closeMixer(p: pointer) {.importc: "cbss_mixer_close".}
proc suspendMixer(p: pointer; suspend: cint): cint {.importc: "cbss_mixer_suspend".}
proc mixerRunning(p: pointer): cint {.importc: "cbss_mixer_running".}
proc mixerClock(p: pointer): uint64 {.importc: "cbss_mixer_clock".}
proc renderFrames(p, dst: pointer; frames: uint64): cint {.importc: "cbss_mixer_render".}
proc groupGain(p: pointer; group: cint; gain: cfloat) {.importc: "cbss_group_gain".}
proc openVoice(p: pointer; outPtr: ptr pointer; group: cint; path: cstring;
    stream: cint; samples: pointer; frames: uint64): cint {.importc: "cbss_voice_open".}
proc closeVoice(p: pointer) {.importc: "cbss_voice_close".}
proc playVoice(p: pointer; frame: uint64; loop: cint): cint {.importc: "cbss_voice_play".}
proc pauseVoice(p: pointer): cint {.importc: "cbss_voice_pause".}
proc seekVoice(p: pointer; frame: uint64): cint {.importc: "cbss_voice_seek".}
proc playing(p: pointer): cint {.importc: "cbss_voice_playing".}
proc ended(p: pointer): cint {.importc: "cbss_voice_ended".}
proc voiceGain(p: pointer; gain: cfloat) {.importc: "cbss_voice_gain".}
proc voicePan(p: pointer; pan: cfloat) {.importc: "cbss_voice_pan".}
proc voicePosition(p: pointer; enabled: cint; x, y, z: cfloat) {.importc: "cbss_voice_position".}
proc openCapture(outPtr: ptr pointer; rate, capacity, silent: cint): cint {.importc: "cbss_capture_open".}
proc captureRunning(p: pointer): cint {.importc: "cbss_capture_running".}
proc captureDropped(p: pointer): uint64 {.importc: "cbss_capture_dropped".}
proc readCapture(p, dst: pointer; limit: cint): cint {.importc: "cbss_capture_read".}
proc closeCapture(p: pointer) {.importc: "cbss_capture_close".}
{.pop.}

type
  AudioError* = object of CatchableError
  AudioOutput* = enum
    aoOffline, aoPlayback, aoSilent
  AudioGroup* = enum
    agEffects, agMusic
  CaptureSource* = enum
    acSilence, acMicrophone
  AudioMixer* = ref object
    native: pointer
    output: AudioOutput
    rate: int
    nextKey: uint64
    voices: Table[uint64, pointer]
  AudioVoice* = object
    owner: AudioMixer
    key: uint64
  AudioCapture* = ref object
    native: pointer
    rate: int

proc requireSuccess(code: cint) =
  if code != 0: raise newException(AudioError, $errorText(code))

proc checkRate(rate: int) =
  if rate notin 8000 .. 192000: raise newException(ValueError, "Invalid audio sample rate")

proc newAudioMixer*(output = aoOffline; sampleRate = 48000): AudioMixer =
  checkRate(sampleRate)
  result = AudioMixer(output: output, rate: sampleRate)
  requireSuccess openMixer(addr result.native, output.ord.cint, sampleRate.cint)

proc isOpen*(mixer: AudioMixer): bool =
  not mixer.isNil and not mixer.native.isNil

proc isRunning*(mixer: AudioMixer): bool =
  mixer.isOpen and mixerRunning(mixer.native) != 0

proc close*(mixer: AudioMixer) =
  if not mixer.isOpen: return
  for p in mixer.voices.values: closeVoice(p)
  mixer.voices.clear()
  closeMixer(mixer.native)
  mixer.native = nil

proc requireOpen(mixer: AudioMixer) =
  if not mixer.isOpen: raise newException(AudioError, "Audio mixer is closed")

proc setSuspended*(mixer: AudioMixer; suspended: bool) =
  ## Stop or restart a device from the host thread, preserving the graph.
  mixer.requireOpen()
  if mixer.output == aoOffline:
    raise newException(AudioError, "Offline rendering has no device")
  if mixer.isRunning == suspended:
    requireSuccess suspendMixer(mixer.native, suspended.cint)

proc sampleRate*(mixer: AudioMixer): int = mixer.rate

proc frameClock*(mixer: AudioMixer): uint64 =
  mixer.requireOpen()
  mixerClock(mixer.native)

proc mixInto*(mixer: AudioMixer; stereo: var openArray[float32]) =
  ## Non-device rendering into an interleaved L,R buffer.
  mixer.requireOpen()
  if mixer.output != aoOffline: raise newException(AudioError, "Mixer has live output")
  if stereo.len mod 2 != 0: raise newException(ValueError, "Incomplete stereo frame")
  if stereo.len > 0:
    requireSuccess renderFrames(mixer.native, addr stereo[0], uint64(stereo.len div 2))

proc addVoice(mixer: AudioMixer; group: AudioGroup; path: cstring; stream: bool;
              samples: pointer; frames: uint64): AudioVoice =
  mixer.requireOpen()
  var p: pointer
  requireSuccess openVoice(mixer.native, addr p, group.ord.cint, path, stream.cint,
    samples, frames)
  inc mixer.nextKey
  mixer.voices[mixer.nextKey] = p
  AudioVoice(owner: mixer, key: mixer.nextKey)

proc loadSound*(mixer: AudioMixer; path: string; group = agEffects;
                stream = false): AudioVoice =
  if path.len == 0 or '\0' in path: raise newException(ValueError, "Invalid audio path")
  mixer.addVoice(group, path.cstring, stream, nil, 0)

proc newSound*(mixer: AudioMixer; stereo: openArray[float32];
               group = agEffects): AudioVoice =
  ## Samples are copied at the mixer's sample rate. Caller storage can be reused.
  if stereo.len == 0 or stereo.len mod 2 != 0:
    raise newException(ValueError, "Expected complete stereo frames")
  for value in stereo:
    if value.classify in {fcNan, fcInf, fcNegInf}:
      raise newException(ValueError, "Audio samples must be finite")
  mixer.addVoice(group, nil, false, unsafeAddr stereo[0], uint64(stereo.len div 2))

proc isOpen*(voice: AudioVoice): bool =
  voice.owner.isOpen and voice.key in voice.owner.voices

proc handle(voice: AudioVoice): pointer =
  if not voice.isOpen: raise newException(AudioError, "Audio voice is closed")
  voice.owner.voices[voice.key]

proc close*(voice: AudioVoice) =
  if voice.isOpen:
    closeVoice(voice.handle)
    voice.owner.voices.del(voice.key)

proc play*(voice: AudioVoice; loop = false; atFrame = 0'u64) =
  ## atFrame is an absolute mixer timestamp. A past timestamp starts immediately.
  requireSuccess playVoice(voice.handle, atFrame, loop.cint)

proc pause*(voice: AudioVoice) =
  requireSuccess pauseVoice(voice.handle)

proc seek*(voice: AudioVoice; frame: uint64) =
  requireSuccess seekVoice(voice.handle, frame)

proc stop*(voice: AudioVoice) =
  voice.pause()
  voice.seek(0)

proc isPlaying*(voice: AudioVoice): bool =
  voice.isOpen and playing(voice.handle) != 0

proc atEnd*(voice: AudioVoice): bool =
  voice.isOpen and ended(voice.handle) != 0

proc checkGain(gain: float32) =
  if not (gain >= 0 and gain <= 1): raise newException(ValueError, "Volume is outside 0..1")

proc setVolume*(voice: AudioVoice; gain: float32) =
  checkGain(gain)
  voiceGain(voice.handle, gain)

proc setVolume*(mixer: AudioMixer; group: AudioGroup; gain: float32) =
  mixer.requireOpen()
  checkGain(gain)
  groupGain(mixer.native, group.ord.cint, gain)

proc setPan*(voice: AudioVoice; pan: float32) =
  if not (pan >= -1 and pan <= 1): raise newException(ValueError, "Pan is outside -1..1")
  voicePan(voice.handle, pan)

proc setPosition*(voice: AudioVoice; x, y, z: float32) =
  for coord in [x, y, z]:
    if coord.classify in {fcNan, fcInf, fcNegInf}:
      raise newException(ValueError, "Audio position must be finite")
  voicePosition(voice.handle, 1, x, y, z)

proc disableSpatialAudio*(voice: AudioVoice) =
  voicePosition(voice.handle, 0, 0, 0, 0)

proc newAudioCapture*(source: CaptureSource; sampleRate = 48000;
                      capacityFrames = 8192): AudioCapture =
  ## acMicrophone is an explicit request for the default recording device.
  checkRate(sampleRate)
  if capacityFrames notin 1 .. 1_048_576:
    raise newException(ValueError, "Invalid capture capacity")
  result = AudioCapture(rate: sampleRate)
  requireSuccess openCapture(addr result.native, sampleRate.cint, capacityFrames.cint,
    cint(source == acSilence))

proc sampleRate*(capture: AudioCapture): int = capture.rate

proc isOpen*(capture: AudioCapture): bool =
  not capture.isNil and not capture.native.isNil

proc isRunning*(capture: AudioCapture): bool =
  capture.isOpen and captureRunning(capture.native) != 0

proc droppedFrames*(capture: AudioCapture): uint64 =
  if not capture.isOpen: raise newException(AudioError, "Capture is closed")
  captureDropped(capture.native)

proc readInto*(capture: AudioCapture; mono: var openArray[float32]): int =
  if not capture.isOpen: raise newException(AudioError, "Capture is closed")
  if mono.len == 0: return 0
  readCapture(capture.native, addr mono[0], min(mono.len, cint.high.int).cint).int

proc close*(capture: AudioCapture) =
  if capture.isOpen:
    closeCapture(capture.native)
    capture.native = nil
