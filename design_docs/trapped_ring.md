# The ring stays in the bulb

19 Dec 2026, before any render. The owner, on a stem with the bright shell: "the ringing should stop when we leave the
bulb, like [it] traps it". Today the quartz ring is carried to the camera through air from six places on the glass
wherever the camera is; only a mild obstruction (at most -7.5 dB, 1.2 kHz) grows with distance, and the film's pickup
gets more sensitive as it pulls away, so the ring follows the camera out.

## What the engine gains

`listen` takes one more optional function, `gate(j, eye) -> [gain, cutoff Hz]`: how much of place j reaches a
listener at `eye`, and how dull. It is a door between a place and the ear. It applies to places heard through air
and to places heard through the structure, so a sound can move from one path to the other as the listener leaves a
room. Scenes that do not pass it are unchanged (`open_gate`).

## The geometry (from the film's camera)

x(t) is how far the camera is beyond the nozzle lip (z = -2.199 m) along the axis, theta its angle off the axis.

| t | 3.23 s | 3.73 | 4.25 | 4.69 | 5.00 | 5.31 | 5.50 | 5.70 | 5.96 | 7.0 |
|---|---|---|---|---|---|---|---|---|---|---|
| x | 0 (the lip) | 0.05 m | 0.08 | 0.12 | 0.18 | 0.30 | 0.42 | 0.60 | 1.0 | 2.5 |
| theta | | 0 deg | 6 | 13 | 19 | 25 | 28 | 31 | 36 | 50 |

The camera sits at the lip until about 4.5 s and then leaves quickly: "leaving the bulb" is x from 0.1 to 0.6 m,
4.5 to 5.7 s.

## Three doors

What passes each door: the six glass places, the jets, the throat mouth (all gas-borne). What does not pass through
any door, because it never used the gas: the hull's low modes at its own pickup. What takes over as a door closes: the
glass at the hull mount, conducted, dull (two poles at 400 Hz), 14 dB below its level inside.

| Door | Gain of the gas-borne places | Cutoff | In words |
|---|---|---|---|
| soft | 1 - smoothstep(0.10, 0.90, x) | 6 kHz falling to 1.5 kHz across the same span | the ring recedes into the hull over about 1.4 s (4.5 to 5.9 s) |
| firm | 1 - smoothstep(0.10, 0.18, x) | 6 kHz falling to 800 Hz | shut within half a second of leaving (4.5 to 5.0 s) |
| aperture | 1 - x / sqrt(x^2 + D^2), D = 0.178 m the throat's diameter | c / (2 pi a sin theta), a = 0.089 m, c = 582 m/s: 6.6 kHz at 9 deg, 3.2 kHz at 19, 1.8 kHz at 36 | what an opening of that size lets out: level by the solid angle it still fills, top by how far off its axis you are. Starts at the lip, -11 dB at 5.0 s, -22 dB at 5.5 s, -37 dB at 6.0 s |

The roar outside: the hull's 38 to 113 Hz modes stay (structure); the jets, the mouth and combustion's direct path
close with the door (gas).

## Predictions (ring band = 250 Hz to 8 kHz of the shell's part; level against its mean over 3.0 to 4.0 s)

| | at 5.0 s | at 5.5 s | at 6.0 s | at 7.0 s |
|---|---|---|---|---|
| today | within 3 dB | within 4 dB | within 6 dB | within 8 dB |
| soft | -1 to -4 dB | -8 to -14 dB | at or below -20 dB | remnant: -22 to -30 dB, nothing above 600 Hz |
| firm | at or below -25 dB | remnant only | remnant only | remnant only |
| aperture | -9 to -13 dB | -19 to -25 dB | at or below -28 dB | remnant only |

Energy below 120 Hz in 5.0 to 7.0 s changes by less than 1 dB under every door. No door adds a click: no curvature
outlier within 20 ms of 4.5 s that the open stem does not have.

Until the GPU queue opens (disk), the doors are previewed on the CPU from stems already baked: the shell-only stem
above 250 Hz stands for the six glass places, and each roar-alone stem above 150 Hz for its gas-borne part. That
preview cannot tell the glass places from the mount, or the jets from the hull above 150 Hz; the engine version can.
