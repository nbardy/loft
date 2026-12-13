# Orbital burn · sound

The imagined listener is in the hull. Vibrations reach this listener on the picture clock. The exterior pressure wave and the hanging chord after the ship vanishes are musical cues. The mix uses oscillators, seeded filtered noise and two cross-coupled delay lines. It uses no sampled film audio.

## Playback

Load [sound.js](sound.js) as a classic browser script. On a user gesture, resume an AudioContext and call `bakeScore(ctx)` once. The resulting stereo AudioBuffer holds 864,000 frames at 48 kHz. To seek, stop the previous source, connect a fresh AudioBufferSourceNode to the same buffer and call `source.start(when, offsetSeconds)`. Use the context clock to advance the picture from that offset.

For the matching 16-bit interleaved PCM file, run this from the repository root.

```sh
node scenes/orbital_burn/sound.js drive.wav
```

## Cue decisions

| Seconds | Sound |
| --- | --- |
| 0–6 | The opening pulse peaks at 0.85 s and every 2.1 s thereafter. A 36.71 Hz motor drives the first harmonic group. Air above the fundamental widens with each cycle. |
| 6–10.5 | Four opposing pairs of vanes release 116 ms apart. Each motor slows near its stop. The latches settle between 9.782 and 10.232 s. |
| 9–12.55 | Rising partials draw together over increasing airflow. Both delayed returns fall away with the drive. |
| 12.55–12.95 | A 400 ms hush leaves room for ignition. |
| 13–14.3 | Pressure hits first. The low resonance falls toward 33 Hz. A second sweep rises past it, drops in pitch and releases a short wake. |
| 14.3–18 | The upper chord persists after the engine disappears and fades to silence. |

The first orbit sounded almost steady in the listening preview. Adding a higher, pulsed air layer and two quiet harmonics made the cycle audible. The first latch transient pulled attention from the jump. Reducing the short steel tap brought the crest over 6–10.5 s from 16.68 to 15.05 dB.

## Checks

Measured the 18.000 s PCM export against the in-memory channels. Every sample matched after rounding, both ends were silent and all floats were finite. The 13 s hit crosses 0.12 full scale at 13.00169 s. FFmpeg EBU R128 measured −20.6 LUFS integrated and −1.7 dBTP for both the master and a decoded 192 kb/s AAC test.

| Window | Stereo RMS, dBFS | Crest, dB | L/R correlation |
| --- | ---: | ---: | ---: |
| 0–18 s | −20.90 | 19.23 | +0.842 |
| 0.5–5.9 s | −23.67 | 15.16 | +0.842 |
| 6–10.5 s | −21.11 | 15.05 | +0.830 |
| 12.55–12.95 s | −65.94 | 15.55 | +0.941 |
| 13–14.3 s | −13.65 | 11.98 | +0.846 |

The largest sample was 0.825. Peak adjacent change was 0.238 and absolute channel means were below 0.000003. Folding down to mono reduced whole-file RMS by 0.36 dB. I auditioned the full synthesis and decoded AAC through 24 kHz listening proxies. The pairs of latches stayed distinct over the hiss, the silence opened cleanly and the low hit survived the mono fold. The AAC test was audio only. Check attack timing again on any final picture mux.
