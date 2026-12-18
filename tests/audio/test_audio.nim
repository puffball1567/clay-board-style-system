import std/[os, tempfiles, unittest]
import clay_board_style_system/audio
import clay_board_style_system/runtime/[cue_media, signal]

proc testWave(): string =
  # Four signed 16-bit stereo frames at 48 kHz.
  "RIFF\x34\0\0\0WAVEfmt \x10\0\0\0\x01\0\x02\0\x80\xbb\0\0" &
    "\0\xee\x02\0\x04\0\x10\0data\x10\0\0\0" &
    "\0\x40\0\x20\0\x30\0\x10\0\x20\0\x08\0\x10\0\x04"

suite "optional audio":
  test "source ownership, absolute scheduling and exact short-sound boundaries":
    let mixer = newAudioMixer()
    defer: mixer.close()
    check mixer.isRunning and mixer.sampleRate == 48000
    var samples = [0.5'f32, 0.25, 0.375, 0.125]
    let voice = mixer.newSound(samples)
    samples[0] = 0
    voice.play(atFrame = 2)
    var buffer: array[12, float32]
    mixer.mixInto(buffer)
    check buffer == [0'f32, 0, 0, 0, 0.5, 0.25, 0.375, 0.125, 0, 0, 0, 0]
    check mixer.frameClock == 6
    check voice.atEnd
    voice.play()
    mixer.mixInto(buffer)
    check buffer[0] == 0.5
    mixer.close()
    check not voice.isOpen
    expect AudioError: voice.play()
    voice.close()

  test "media markers share the playback clock across a delayed UI tick":
    let mixer = newAudioMixer()
    defer: mixer.close()
    let track = newMediaMarkers([
      MediaMarker[string](position: 1, value: "intro"),
      MediaMarker[string](position: 4, value: "hit")])
    var seen: seq[string]
    let sub = track.occurrences.subscribe(proc(marker: MediaMarker[string]) =
      seen.add marker.value)
    defer: discard track.occurrences.unsubscribe(sub)
    let sound = mixer.newSound([0.5'f32, 0.5])
    sound.play(atFrame = 4)
    var samples: array[12, float32]
    mixer.mixInto(samples)
    check track.advanceTo(mixer.frameClock.int64) == 2
    check samples[8] == 0.5 and seen == @["intro", "hit"]
    check track.advanceTo(mixer.frameClock.int64) == 0

  test "independent group gain, pan, looping and pause":
    let mixer = newAudioMixer()
    defer: mixer.close()
    let samples = [0.5'f32, 0.5, 0.25, 0.25]
    let effect = mixer.newSound(samples)
    effect.setPan(-1)
    effect.setVolume(0.5)
    let music = mixer.newSound(samples, agMusic)
    music.setPan(1)
    mixer.setVolume(agMusic, 0.25)
    effect.play(loop = true)
    music.play(loop = true)
    var buffer: array[6, float32]
    mixer.mixInto(buffer)
    check buffer == [0.25'f32, 0.125, 0.125, 0.0625, 0.25, 0.125]
    effect.pause()
    check not effect.isPlaying
    mixer.mixInto(buffer)
    check buffer == [0'f32, 0.0625, 0, 0.125, 0, 0.0625]
    music.stop()
    effect.play()
    mixer.mixInto(buffer)
    check buffer[0] == 0.125 and buffer[1] == 0
    check not music.isPlaying
    music.setPosition(1, 2, -3)
    music.disableSpatialAudio()
    let copy = music
    music.close()
    let other = mixer.newSound(samples)
    check not copy.isOpen and other.isOpen
    expect AudioError: copy.setVolume(0.5)

  test "decoded and streamed file voices use the same stereo mixer":
    let mixer = newAudioMixer()
    defer: mixer.close()
    let tmp = createTempDir("cbss-audio-", "")
    defer: removeDir(tmp)
    let path = tmp / "tone.wav"
    writeFile(path, testWave())
    for stream in [false, true]:
      let sound = mixer.loadSound(path, agMusic, stream)
      sound.play()
      var buffer: array[12, float32]
      mixer.mixInto(buffer)
      check buffer[0] == 0.5 and buffer[1] == 0.25
      check buffer[6] == 0.125 and buffer[7] == 0.03125
      sound.close()
    expect AudioError: discard mixer.loadSound(tmp / "missing.wav")

  test "invalid inputs fail without opening any device":
    expect ValueError: discard newAudioMixer(sampleRate = 0)
    let mixer = newAudioMixer()
    defer: mixer.close()
    expect ValueError: discard mixer.newSound([1'f32])
    expect ValueError: discard mixer.newSound([NaN.float32, 0])
    expect ValueError: discard mixer.loadSound("a\0b.wav")
    expect ValueError: mixer.setVolume(agEffects, Inf)
    let voice = mixer.newSound([0'f32, 0])
    expect ValueError: voice.setPan(NaN)
    expect ValueError: voice.setPosition(0, Inf, 0)
    expect ValueError: voice.setVolume(-1)
    expect ValueError: discard newAudioCapture(acSilence, capacityFrames = 0)

  test "silent device suspends, resumes and shuts down with a looping voice":
    let mixer = newAudioMixer(aoSilent)
    defer: mixer.close()
    let voice = mixer.newSound([0.5'f32, -0.5])
    voice.play(loop = true)
    var buffer: array[4, float32]
    expect AudioError: mixer.mixInto(buffer)
    mixer.setSuspended(true)
    mixer.setSuspended(true)
    check not mixer.isRunning
    let paused = mixer.frameClock
    mixer.setSuspended(false)
    check mixer.isRunning
    for attempt in 0 ..< 200:
      if mixer.frameClock > paused: break
      sleep(10)
    check mixer.frameClock > paused

  test "silent capture uses a bounded queue and tolerates repeated shutdown":
    let capture = newAudioCapture(acSilence, capacityFrames = 32)
    defer: capture.close()
    check capture.isRunning
    for _ in 0 ..< 200:
      if capture.droppedFrames > 0: break
      sleep(10)
    check capture.droppedFrames > 0
    var samples: array[32, float32]
    samples[0] = 1
    let count = capture.readInto(samples)
    check count == 32
    check samples[0] == 0
    capture.close()
    check not capture.isRunning
    expect AudioError: discard capture.readInto(samples)

resetOutputFormatters()
