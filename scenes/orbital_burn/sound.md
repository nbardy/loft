# Orbital burn · sound

The imagined listener is in the hull. Vibrations reach this listener on the picture clock. The exterior pressure wave and the hanging chord after the ship vanishes are musical cues. The mix uses oscillators, seeded filtered noise and two cross-coupled delay lines. It uses no sampled film audio.

## Playback

Load [fireflies.js](fireflies.js), create the shared sampler with `const driveAt = makeFireflies()`, then load [sound.js](sound.js) as a classic browser script. On a user gesture, resume an AudioContext and call `bakeScore(ctx)` once. The resulting stereo AudioBuffer holds 864,000 frames at 48 kHz. To seek, stop the previous source, connect a fresh AudioBufferSourceNode to the same buffer and call `source.start(when, offsetSeconds)`. Use the context clock to advance the picture from that offset.

For the matching 16-bit interleaved PCM file, run this from the repository root.

```sh
node scenes/orbital_burn/sound.js drive.wav
```

## Cue decisions

| Seconds | Sound |
| --- | --- |
| 0–3 | The close pickup follows the roll inside the vessel. Local bursts of light excite a pair of glass resonances. |
| 0–6 | The motor pulse peaks at 0.85 s and every 2.1 s thereafter. A 36.71 Hz motor drives the first harmonic group. Air above the fundamental widens with each cycle. |
| 6–10.5 | Four opposing pairs of vanes release 116 ms apart. Each motor slows near its stop. The latches settle between 9.782 and 10.232 s. |
| 9–12.55 | As sparks escape, the glass response shortens and gives way to a brief spray. Rising partials draw together over increasing airflow. Both delayed returns fall away with the drive. |
| 12.55–12.95 | A 400 ms hush leaves room for ignition. |
| 13–14.3 | Pressure hits first. The low resonance falls toward 33 Hz. A second sweep rises past it, drops in pitch and releases a short wake. |
| 14.3–18 | The upper chord persists after the engine disappears and fades to silence. |

## How the flashes drive the sound

The score reads the same 96 Hz trajectories as the picture. The pickup tracks each firefly by ID and detects its brightness crossing 0.65. Retiring a neighbor can change the row containing this firefly without creating a false onset. At least two nearby flashes in the preceding 105 ms must reinforce it. Only the strongest such group within 125 ms on either side excites the glass. That keeps a chain of replies audible as a single gesture. Emission and arrival share the same frame on the hull pickup.

A few milliseconds of filtered turbulence drive two damped modes near 1.09 and 2.68 kHz. Pressure and position shift both modes. The lens orientation controls the stereo balance, and the wide orbit attenuates the pickup. The last groups enter the same delay lines and pre-ignition fade as the motor.

## Verification

The 18-second preview contains 432 pictures and a stereo AAC track at 48 kHz. Measurements below use the decoded signal. The mono column averages left and right before computing RMS. The ignition rises by 52 dB from the hush in mono.

| Cue | Seconds | Mono RMS in dBFS | Peak across both channels in dBFS |
| --- | --- | ---: | ---: |
| Chamber | 0–3 | −25.86 | −12.91 |
| Hush | 12.55–12.95 | −66.09 | −50.57 |
| Ignition | 13–14.3 | −14.03 | −1.73 |
