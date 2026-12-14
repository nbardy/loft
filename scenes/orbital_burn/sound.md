# Orbital burn · sound

The imagined listener is in the hull. Vibrations reach this listener on the picture clock. The exterior pressure wave and the hanging chord after the ship vanishes are musical cues. The mix uses oscillators, seeded filtered noise and two cross-coupled delay lines. It uses no sampled film audio.

## Playback

The gallery movies contain the encoded stereo mix. Native playback uses the media clock and pauses both tracks together. The player uses the following Web Audio path for a procedural build, an on-demand Loft film or a browser without AV1 support.

Load [fireflies.js](fireflies.js), create the shared sampler with `const driveAt = makeFireflies()`, then load [sound.js](sound.js) as a classic browser script. On a user gesture, resume an AudioContext and call `bakeScore(ctx)` once. The resulting stereo AudioBuffer holds 864,000 frames at 48 kHz. To seek, stop the previous source, connect a fresh AudioBufferSourceNode to the same buffer and call `source.start(when, offsetSeconds)`. Use the context clock to advance the picture from that offset.

For the matching 16-bit interleaved PCM file, run this from the repository root.

```sh
node scenes/orbital_burn/sound.js drive.wav
```

## Cue decisions

| Seconds | Sound |
| --- | --- |
| 0–3 | The close pickup follows the roll inside the vessel. Each flash makes a short crackle. Local bursts of light excite a pair of glass resonances. |
| 0–6 | The motor pulse peaks at 0.85 s and every 2.1 s thereafter. A 36.71 Hz motor drives the first harmonic group. Air above the fundamental widens with each cycle. |
| 6–10.5 | Four opposing pairs of vanes release 116 ms apart. Each motor slows near its stop. The latches settle between 9.782 and 10.232 s. |
| 9–12.55 | As sparks escape, the glass response shortens and gives way to a brief spray. Rising partials draw together over increasing airflow. Both delayed returns fall away with the drive. |
| 12.55–12.95 | A 400 ms hush leaves room for ignition. |
| 13–14.3 | Pressure hits first. The low resonance falls toward 33 Hz. A second sweep rises past it, drops in pitch and releases a short wake. |
| 14.3–18 | The upper chord persists after the engine disappears and fades to silence. |

## How the flashes drive the sound

The score reads the same 96 Hz trajectories as the picture. The pickup tracks each firefly by ID and detects its brightness crossing 0.65. Retiring a neighbor can change the row containing this firefly without creating a false onset. Each crossing starts a 40 ms grain on the same stereo pickup as the glass. ID and tick set its brightness, level and sub-tick onset, keeping a simultaneous wave from sounding like a single digital click. The attack takes 0.25 ms. A sharp initial crack decays into a quieter spray that lasts longer and reaches higher frequencies outside the throat. The flash count within two ticks on either side reduces each grain's energy in a crowd. This leaves the other instruments at their original gain.

For the glass, at least two nearby flashes in the preceding 105 ms must reinforce it. Only the strongest such group within 125 ms on either side excites the glass. That keeps a chain of replies audible as a single gesture. Emission and arrival share the same frame on the hull pickup.

A few milliseconds of filtered turbulence drive two damped modes near 1.09 and 2.68 kHz. Pressure and position shift both modes. The lens orientation controls the stereo balance, and the wide orbit attenuates the pickup. The last groups enter the same delay lines and pre-ignition fade as the motor.

## Verification

Measure the decoded 48 kHz stereo mix across the chamber (0–3 s), hush (12.55–12.95 s) and ignition (13–14.3 s). Compare mono RMS and channel peaks, then listen for distinct short attacks as the wave spreads and a clean break before ignition. The final scale uses one gain for the full 18 seconds, targeting a sample peak of 0.825 before encoding.

In the generated 16-bit WAV, the mono RMS was 0.05092 inside the chamber, 0.00050 during the hush and 0.19946 at ignition. The left and right peaks were 0.8226 and 0.8250. The mix measured −20.6 LUFS integrated and −1.7 dBTP. The crest factor was 13.2 dB over the opening, 12.0 dB over the jump and 19.2 dB over the whole film, which includes the hush. The decoded AAC track in the weathered 48 fps movie peaked at −1.7 dBTP. A listening pass on the final mix remains open. In Swarm lab, **Crackle** or M enables a separate live pickup. It follows the total light in the existing meter updates, at most ten updates per second on WebGPU. Each update scatters up to 22 grains across 100 ms. This keeps the particle data on the GPU. The film uses exact per-ember onsets from the recorded swarm.
