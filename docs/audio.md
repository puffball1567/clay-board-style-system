# Optional audio mixer and capture

The Linux x86-64 profile uses [miniaudio 0.11.26](https://github.com/mackron/miniaudio/releases/tag/0.11.26).
Audio has a separate import. Building a normal CBSS form does not download
a header, open an audio device or link the audio engine.

## Setup

From a checkout, fetch the pinned header and verify its SHA-256 digest.

```sh
audio_dir=$(sh tools/audio/prepare.sh)
nim c -r --path:src -d:cbssMiniaudioDir="$audio_dir" tests/audio/test_audio.nim
```

Use the same define when compiling an application. The header stays in
the selected build directory. Run `sh tests/audio/run_native.sh` for ARC and
ORC tests under Valgrind. The tests use offline mixing and silent devices.

## Schedule playback

```nim
import clay_board_style_system/audio

proc playIntro() =
  let mixer = newAudioMixer(aoPlayback)
  defer: mixer.close()
  let music = mixer.loadSound("intro.wav", agMusic, stream = true)
  let bell = mixer.loadSound("bell.wav")
  mixer.setVolume(agMusic, 0.35)
  bell.setPan(-0.25)
  let start = mixer.frameClock + mixer.sampleRate.uint64 div 10
  music.play(atFrame = start)
  bell.play(atFrame = start + mixer.sampleRate.uint64)
  # Run the application event loop here while the mixer is alive.
```

Keep the mixer alive for the entire scene. Closing it closes every remaining
voice. For shorter-lived effects, close each voice when finished. A copied
handle shares its lifetime with the original. All application calls belong
on one host thread. No Nim handler runs in the audio callback.

- `newAudioMixer()` defaults to offline stereo. Supply an even-sized
  `float32` buffer to `mixInto`. Each pair of samples advances the clock
  by one frame. `newSound` copies interleaved stereo at the mixer rate.
- `aoPlayback` starts the default output. `aoSilent` exercises real-time
  scheduling using the null device. A missing physical device does not
  silently select that fallback. Choose one explicitly after an `AudioError`.
- Use `frameClock` as the common timeline in sample frames for scheduling
  sound, animation and media markers. This is the mix position, which can
  lead audible output by the device buffer latency.
- `agEffects` and `agMusic` each accept a volume between 0 and 1. Voice
  volume multiplies group volume. Pan spans −1 to 1. `setPosition(x,y,z)`
  enables spatial sound with the default listener. `disableSpatialAudio()`
  returns to stereo panning.
- `play(loop = true)` repeats a sound. `pause()` holds its position.
  `stop()` rewinds. `seek(frame)` uses the source frame index. Inspect
  `isPlaying` and `atEnd` on the host thread.
- Use `setSuspended(true)` and `setSuspended(false)` for device interruption
  and resume. Check `isRunning` when handling device changes. If restart
  fails, close the mixer and rebuild the application-owned scene.

## Capture

`newAudioCapture(acMicrophone)` explicitly requests the default input.
Call it only after user consent. Device initialization or permission failure
raises `AudioError`. Use `acSilence` for tests without microphone access.

The callback writes mono float samples to a preallocated ring of 8192 frames
by default. The host calls `readInto(samples)` and uses only the returned
number of samples. When the buffer fills, new samples are dropped and
`droppedFrames` increases. The host controls disk access and processing.
Call `close()` on capture before shutdown.
