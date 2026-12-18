# An engine with no fire in it: predictions, written before the first bake

19 Dec 2026. The owner's words: "sci fi fire roaring dragon breath" that is "a new type of alien roaring laser boom
engine with no combustion and fire sounds but a similar rumbling made from something else". This file says what each
engine is, what its spectrogram should show and what it risks sounding like. Results are scored against it at the end.

Nothing here burns. There is no noise generator in any of the four engines: no band noise, no turbulence, no hiss.
Every sample is a sum of sinusoids whose amplitudes, phases and instants are read from the swarm's own tables.

## What the swarm does in the opening (measured once, from the film's swarm on the GPU)

One bake of the existing opening with `Vessel` and `Sprites` streamed per tick (1,390 ticks, lead-in included).

| Film time | Embers N | Lock R (the swarm's `alignment`) | N x R | What happens |
|---|---|---|---|---|
| 0.0 s | 183 | 0.04 | 7 | clocks at random |
| 1.0 s | 299 | 0.11 | 32 | first ignition ring (pilot fired at 0.79 s) |
| 2.5 s | 475 | 0.26 | 122 | first clusters of clocks |
| 3.25 s | 561 | 0.09 | 49 | clusters drift apart |
| 4.0 s | 638 | 0.35 | 225 | second ring (pilot at 3.93 s) |
| 5.0 s | 699 | 0.14 | 99 | |
| 6.0 s | 726 | 0.42 | 308 | one tight cluster holds 345 of 724 clocks within 0.1 of a cycle |
| 8.0 s | 757 | 0.58 | 440 | (after the opening) |

- The clocks run at 0.32 Hz. The pilot fires every 3.125 s: 0.79, 3.93, 7.04, 10.17 s.
- A ring is not one event. At 3.927 s the 190 embers within 59 mm of the axis light in a single tick. Then the front
  walks outward at 0.42 m/s, lighting about 15 embers per tick, and reaches the glass (0.30 to 0.35 m) at 4.4 to 4.6 s.
  Glass strikes follow the front: 96 of them between 4.05 and 4.75 s, most at 4.3 to 4.45 s.
- Clock flashes come in bursts that tighten: 118 in 250 ms at 2.0 s, 100 in 40 ms at 5.44 s, 141 in 40 ms at 5.62 s.
- Embers crowd the axis: 28 % inside 50 mm, 65 % inside 150 mm.

So the picture has two things a sound can follow: a slow, uneven climb in lock (N x R rises 33 dB from 0 to 6 s, with
dips), and two ignition rings that start with a bang on the axis and land on the glass half a second later.

## The machine: a magnetic bottle of charged embers

The embers are charged. The vessel holds them in a magnetic bottle whose field is weakest on the axis and rises toward
the windings at the glass. Nothing is burnt; the embers' flashes are discharges. The hull feels the embers through
the bottle's windings: a moving charge induces a current in them, and the current pushes back on the mounts. That
push is what the ship's keel and frame modes (38, 48, 69, 92, 113 Hz, the film's own) ring to, and what the camera
hears through the structure.

The field is charged by the flashes: `field = 1 + 0.58 x pressure`, where `pressure` is the swarm's own charge
(0.007 at 0 s, 0.20 at 4.3 s, 0.33 at 6 s, 0.70 at 12.5 s). Every frequency in the bottle is proportional to the
field. The engine's note is `43 Hz x field`: 43.1 Hz at 0 s, 47.7 at 4.25 s, 51.0 at 6 s, 60 at 12.5 s. It crosses
the keel's 48 Hz as the second ring lands.

## The four engines

Predicted shares are of the engine's own stem over 0 to 6 s, alone, as the camera hears it through the hull. They
come from a CPU sketch of the laws below driven by the measured swarm (hull modes as two-pole filters, no camera
path). I expect the bake within 8 points per band and 3 dB on the laptop figure; a larger miss means the WGSL or
the theory is wrong, and I find out which before touching a constant.

"Laptop" is the level of everything above 150 Hz against the whole stem.

| Engine | 20-60 Hz | 60-120 Hz | 120-400 Hz | above 400 Hz | Laptop | Mark that tells it apart |
|---|---|---|---|---|---|---|
| 1 bottle | 66 % | 12 % | 22 % | 0.1 % | -6.9 dB | loudest 250 ms at 3.75 to 4.0 s, 16 dB over the mean of 0 to 0.75 s; a second peak at 0.75 to 1.0 s, 7 dB lower |
| 2 dive | 51 % | 31 % | 16 % | 1.4 % | -8.7 dB | silent before 0.79 s; a line falling from 239 Hz at 3.94 s through 95 Hz at 4.1 s to 48 Hz at 4.4 s, then level |
| 3 horn | 43 % | 33 % | 24 % | 0.0 % | -8.5 dB | a comb of 8 lines at multiples of 43 to 51 Hz; rms of 5.5 to 6.0 s is 25 dB over 0 to 0.25 s |
| 4 beat | 55 to 75 % | 15 to 30 % | 8 to 20 % | under 2 % | -9 to -14 dB | lines within 3 Hz of 37, 46 and 96 Hz under the crystal shell; nothing before the first strike |

### 1. Bottle: every flash rings the embers' own gyration

*What vibrates.* Each ember circles the field line it sits on at the local gyration rate, lowest on the axis and
rising toward the glass: `f(r) = note x (1 + (r / 88 mm)^2)`, capped at 280 Hz x field, just under the glass's
lowest mode (290 Hz). The 28 % of embers inside 50 mm sit between 43 and 57 Hz.
*What drives it.* A flash is a discharge: it kicks the ember's gyration by its own flash energy (0.76 for a clock
flash, 0.24 for an ignition; the swarm's numbers).
*Why it rumbles.* Kicked at random, the gyrations add as powers: a bed of soft low pips, most of them between 43
and 150 Hz. It is a rumble with the same band as a fire's and none of its hiss.
*Why it roars as the swarm locks.* Embers kicked on the same tick start in step and add as amplitudes: N instead
of the square root of N. The pilot's 190 axis embers all sit on the bottom rungs, so the ignition is one blow at
43 to 62 Hz, 190-fold. Clock bursts do the same as they tighten.
*On the engine.* 24 modes of the bank, 1.4 semitones apart, T60 0.35 s; flashes are summed per rung and per
quarter tick and logged as impacts; the field retunes the rungs through a push's pitch. The hull hears the rungs.

Spectrogram: a grainy band from 43 to 330 Hz, densest at the bottom; a bright vertical bar below 70 Hz at 0.79
and 3.93 s, lasting 0.3 s; smaller bars at 5.44 and 5.62 s.
Risk to the ear: between the blows it may read as a distant drum roll, or as rain on a tank. The blow may read as a
kick drum: it is short (0.3 s) and has no tail of its own.

### 2. Dive: the lit core is a bubble, and the ring is its wall

*What vibrates.* The ignited core is a region of different stiffness: a bubble inside the bottle. Its breathing rate
falls as it grows, as a bubble's does: `f = note x 0.30 m / radius`, where the radius is the ignition front's own
(the mean radius of the embers lighting on that tick). It starts at 59 mm (5 x the note, 239 Hz) and lands on the
note when the front reaches 0.30 m.
*What drives it.* The pilot's blow starts it (amplitude 18 at the first ring, 42 at the second: the summed ignition
energy). Every ember the front lights afterwards adds its energy in step with the oscillation that lit it:
stimulated emission, the one honest use of the word laser here. The oscillation grows while it falls: 42 to 67
between 3.94 and 4.3 s. It rings on with T60 2.5 s.
*Why it rumbles.* It lands on the engine's note, next to the keel, and stays there.
*Why it roars.* A bubble's oscillation is not a sine: it is sharp at the collapse. The pulse is
`exp(6 (sin - 1))`: harmonics at -2, -6, -11, -18, -25 dB. Its push on the hull grows with the wall's area
(square root of radius here): the start is 7 dB under the landing.
*On the engine.* One oscillator in the source pass (amplitude and phase), because an oscillation fed in step with
itself is not something the bank can do; its push goes to the mount, where the hull hears it.

Spectrogram: nothing until 0.79 s. A falling hook with five harmonics, steep at first (239 to 95 Hz in 160 ms),
flattening onto 44 Hz at 1.3 s; the same again from 3.93 s onto 48 Hz at 4.4 s, 8 dB louder. Flat lines at 48, 96,
144, 192 Hz afterwards, fading 6 dB every 250 ms.
Risk to the ear: a slowed-down cartoon laser, or a tom-tom with a pitch bend. After landing it is a 48 Hz buzz
that may read as a mains transformer. It is two events in six seconds and silent in between.

### 3. Horn: the swarm bunches, and a bunch radiates as N squared

*What vibrates.* Treat the clock dial as a ring: an ember's clock phase is its place on it, and the field carries
the dial round at the engine's note. Each ember passes the pickup winding once a turn and induces one pulse. This
is a storage ring, and the hull is its pickup.
*What drives it.* Nothing more than the embers being there. The sound is the sum of their pulses.
*Why it rumbles.* The pulses repeat at the note: 43 to 51 Hz in the opening, with harmonics.
*Why it roars as the swarm locks.* Harmonic m of the sum has amplitude `|sum over embers of exp(-i m 2 pi phase)|`
= N x R_m, the swarm's order parameters. Scattered clocks give the square root of N on every harmonic: a faint
buzz. A cluster of clocks is a bunch: it gives N on every harmonic up to one over its width. Power goes as N
squared: coherent radiation, the law of a bunched beam and of a free-electron laser. Loudness is lock, and
brightness is how tight the lock is. Induction weights harmonic m by `m exp(-(m / 4)^2)`: the peak is at the third
and fourth harmonic and nothing passes 400 Hz, so the horn stays under the glass.
*On the engine.* The source pass sums twelve order parameters over `Sprites` each tick (the swarm publishes only
the first, as `alignment`), interpolates them across the tick and pushes the mount.

Spectrogram: eight parallel lines rising slowly together (43 to 51 Hz and multiples). Faint until 2 s, a swell at
2.25 to 3.0 s, a dip at 3.25 s (6 dB under 3.5 s), full from 3.5 s, another dip at 5.0 to 5.25 s, loudest from 5.5 s. Lines
flare as they cross hull modes: the fundamental through 48 Hz at 4.3 s, the second harmonic through 92 Hz at 3.5 s.
Risk to the ear: a regular pulse at 43 to 51 Hz is also what a large diesel at idle makes. If it reads as a motor
the fire has only been swapped for a piston. It may also read as a didgeridoo or a synthesiser's sawtooth. It does
not land a blow: at the ring it is 4.5 dB over the gap before it.

### 4. Beat: the glass's own ring pushes the hull sideways

*What vibrates.* The quartz shell, as struck, exactly the ring the owner chose. No new source.
*What drives the hull.* Sound in a wall presses on it in proportion to its intensity (radiation pressure). Where two
shell modes with n and n + 1 waves round the rim sound together, the intensity pattern has one lobe, and it sweeps
round the vessel at the difference of their frequencies: a sideways force on the mount. For the crystal shell the
neighbours are 290 and 327 Hz (37 Hz), 290 and 336 Hz (46 Hz), 336 and 432 Hz (96 Hz), 327 and 488 Hz (161 Hz).
The keel and frame are at 38, 48 and 92 Hz.
*Why it roars as the swarm locks.* The force is the square of the ring. Twice the strikes in step is four times
the push. It follows the ring's own long decay.
*On the engine.* A pass after `ring` squares what the six glass places hear and weights each by its direction;
the source pass pushes the mount with it one tick later (the bank has run by then). High-passed at 20 Hz,
low-passed at 250 Hz.

Spectrogram: silent until the first strikes at 1.0 s; steady lines near 37, 46 and 96 Hz, each a cluster a few Hz
wide that flutters slowly; a step up at 4.2 to 4.5 s of 8 to 14 dB; still within 10 dB of that at 5.5 s. Under the
bright shell (123 modes, T60 0.4 to 3.2 s) the lines are many and it decays faster.
Risk to the ear: a hum. It has no attack and no surge of its own; it may read as tinnitus-like pressure, or as the
hull droning. Six sample points stand in for the whole rim, so non-neighbour pairs leak in.

## The developed engine: Dragon (predicted before the bake, built after the four are measured)

Horn for the breath, Dive for the blow, Bottle for the grain between, on one note.
- `flare`: an ember's pulse on the pickup is stronger while it is lit: weight `1 + flare x glow`. Lit embers have
  just flashed, so their clock phases are all within 0.05 of zero: their pulses stack at the head of the bunch. With
  flare 4 the horn should jump 6 to 9 dB within 40 ms at each clock burst (5.44, 5.62 s) and fall back in 0.2 s.
  The breath surges with the picture's flashes.
- Dive is set so its landing (4.2 to 4.6 s) is 6 dB over the horn at that moment; Bottle so its blow at 3.93 s
  equals the horn's level there.
- Predicted shares: 45 / 32 / 22 / 1 %, laptop -8 dB, loudest 100 ms at 4.25 to 4.45 s.

## What must not appear

- Fire. No stem may have more than 2 % of its energy above 400 Hz, and nothing above 1 kHz within 50 dB of its
  total. No stem may be noise-like: spectral flatness of 400 Hz to 8 kHz below 0.05 wherever that band is within
  40 dB of the total.
- The tick. No line at 96 Hz or a multiple more than 6 dB over its neighbours in any half second, unless a law
  above puts one there (the dive's second harmonic at 96 Hz after 4.4 s; the beat's 96 Hz line).
- A different swarm. The strike rows of each bake must equal the existing opening's (`use2/crystal-events.json`):
  190 strikes in 0 to 6 s, same ids, same times, same impulses.

## Engine predictions

| Quantity | Prediction |
|---|---|
| Bake, 13 s cue, one engine | 6 to 12 s of GPU |
| Strikes dropped by `ring` (more than 64 on a mode in a tick) | 0: a rung hears at most 4 rows a tick, a shell mode at most 8 |
| Shell and engine baked together against the sum of the two baked apart | residual under -60 dB: nothing nonlinear is shared |
| Two bakes of the same settings | byte-identical |

## Levels

Each engine is baked alone at level 1 and is linear in its level, so the page sets levels after the bake. Under each
shell the engine gets the loudness the fire roar has under that shell: the K-weighted loudness of 0 to 5 s of the
existing stem minus the shell baked alone. The film mix is then solved exactly as the existing page solves it
(0 to 5 s at the original + 0.8 LU). The glass therefore sits at the level the owner chose, and each roar spends
the same loudness where its physics puts it.
