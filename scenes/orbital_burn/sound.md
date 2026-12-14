# Serenity Ultra sound

Start with **Inside** and press **Play**. Follow the quick attacks from the shaft into the walls, then listen for the glass receding as the camera clears the nozzle. **Iris** exposes the gears and the air leaving the throat. At the jump, a pressure front reaches the hull first. The airborne jet trails it and falls in pitch as its source recedes.

The film uses a fictional hull pickup plus a virtual chase microphone. The low mechanical vibration stays attached to the craft through the pullback. Sounds outside the ship and the two high notes left in the wake are cinematic cues. Nothing here assumes that sound travels across a vacuum.

## Reuse the propagation model

[Loft's arrival function](../../stdlib/audio/spatial/propagation.loft) takes the emitter offset in listener coordinates in metres, obstruction from zero to one, and a reference distance in metres. Positive X points right, Y up and Z forward. It returns the left and right flight times in seconds, pressure gain and low-pass cutoff in Hz. Add each delay to the **emission** time. A receding source naturally spreads adjacent arrivals apart.

```loft
use stdlib::audio::spatial::propagation::{arrival_path}

fn pass_by(t: f) -> v4 {
  arrival_path([34.3*t-5.0, 0.25, 2.0], 0.0, 2.0)
}
```

The [Loft example](../smoke_audio_arrival.loft) draws the two ear traces for a source moving across the listener. The lower half adds a bulkhead. The [portable companion](../../stdlib/audio/spatial/propagation.js) renders mono 48 kHz PCM into two existing float arrays. A stationary emitter takes a single tuple. A moving emitter takes a function of elapsed emission seconds.

```js
const mixSpatial = require('./stdlib/audio/spatial/propagation.js')
mixSpatial(left, right, dry, startSample, t => [34.3*t-5, .25, 2, 0], 2)
```

The mixer evaluates each ear path every 128 source samples, inverts the arrival intervals and reads the dry signal with cubic interpolation. It models diffraction with a head radius of 87.5 mm and a frequency-dependent shadow. Obstruction lowers both level and bandwidth. Use separate voices across camera cuts. The mixer rejects nonmonotone arrival times. In the launch shot the virtual microphone compresses the projected travel distance logarithmically to keep the acoustic proxy subsonic.

The film uses this portable renderer for both the offline encode and Web Audio fallback. It does not dispatch the GPU [binaural pipeline](../../stdlib/audio/spatial/spatial_pipeline.loft) or solve a volume wave equation. The native Loft function is available independently for scenes that need the arrival controls.

## What drives the mix

- **Chamber** — The same 96 Hz trajectories drive light and sound. A brightness crossing of 0.65 starts a 30 ms fracture whose gas cavity drops in pitch. The birth ID and tick set the fine timing. A neighbor's retirement cannot retrigger a surviving spark. Only the first tick of each contact excites the two quartz modes. The glass rings down while a short vent opens behind the impact.
- **Throat** — The camera’s rolled axes place sources at each ear. The 48 and 92 Hz frame modes carry structure-borne pressure. The rotor, duct, servo and latch stops read the measured heat, pressure, travel and valve opening. The four release and stop pairs fire on travel thresholds.
- **Iris and escape** — The ports at z = −1.79 and −1.91 generate independent turbulence. Putting all the air at one point caused a 14.2 dB mono cancellation near 6.25 kHz in this shot. Spreading the source across the aperture reduced the strongest measured coherent notch to 0.88 dB. The loaded feed limits the air admitted by simultaneous flashes. The microphone follows the camera from inside the bulb. Distance continuously controls sensitivity, the balance between the chamber and the surrounding air, and the amount of high-frequency loss. The mixer preserves travel time and filter history through the entire pullback.
- **Jump** — A 400 ms hush clears the four diffuse return paths. Three releases at 13, 13.147 and 13.392 seconds each have a compression and rarefaction that excite the 38, 69 and 113 Hz mounts. The free jet runs on its own moving path. The final chord fades with the wake.

The separation of structural and airborne sound follows the racing cockpit model and [Loft engine voice](../../tools/loft-audio/src/voices/engine.rs). The staggered pressure releases and independently excited body modes follow the [volcano voice](../../tools/loft-audio/src/voices/volcano.rs). Here the releases are compact analytic pulses. No recorded engine samples are included.

**Swarm lab** uses a separate live pickup. **Crackle** or M enables it. It scatters up to 17 spatial grains across each 100 ms interval using the existing aggregate light meter. Individual particle positions stay on the GPU. Exact per-contact audio is specific to the film.

## Reproduce and verify

```sh
node scenes/orbital_burn/sound.js out/orbital_burn/score.wav
node tools/loft-verify/serenity-audio.cjs
target/lab/loft check scenes/smoke_audio_arrival.loft
uv run --script tools/loft-verify/serenity-audio.py out/orbital_burn/score.wav
```

Append the two movie paths to the last command to verify the decoded audio, timing and waveform match. The Node test catches swapped ears, a lost leading impulse, incorrect attenuation and doubled Doppler. A 440 Hz tone moving radially at 34.3 m/s measured 490 Hz approaching and 400 Hz receding over a 400 ms counting window.

The 864,000-frame stereo master measured −23.0 LUFS integrated, −1.79 dBTP, 0.834 channel correlation and 0.159 maximum step. The meter found 0 flat tops and 0 high-frequency click groups. The chamber, throat, iris, escape and jump had crest factors of 14.3, 15.0, 15.3, 13.2 and 14.9 dB. With the quiet breaks and fading wake the whole film measured 22.3 dB. Both 192 kb/s AAC tracks decoded to −23.1 LUFS and −2.23 dBTP. Left and right waveform correlations against the master were 0.99803 and 0.99784.

The old drive concentrated most of its power below 120 Hz. The new mix keeps the low pressure pulse while giving the frame modes and turbine more space. These figures compare the uncompressed masters at the same sample rate.

| Measurement | Earlier version (`3f4692aa`) | Revised |
| --- | ---: | ---: |
| Overall loudness | −20.6 LUFS | −23.0 LUFS |
| Power from 20 to 120 Hz | 79.84% | 59.94% |
| Power from 120 to 400 Hz | 12.62% | 26.96% |
| Power from 1.8 to 8 kHz | 1.81% | 4.25% |
| Jump crest factor | 12.0 dB | 14.9 dB |

These are meter results. For a listening check, match loudness first. Switch between the two versions during the first wave, listen to the iris in mono and on headphones, then compare the hush and the first pressure front at the jump.
