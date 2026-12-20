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

# After the first bake (19 Dec 2026), and what the second bake should show

Twelve stems, one hold of the GPU (4 to 6 s each; 452 s of wall, of which 400 s was the queue).

## The first bake against the table above

| Engine | Predicted 20-60 / 60-120 / 120-400 / above 400, laptop | Measured | Verdict |
|---|---|---|---|
| bottle | 66 / 12 / 22 / 0.1 %, -6.9 dB | 62.7 / 13.8 / 23.4 / 0.1 %, -6.6 dB | hit (within 4 points) |
| dive | 51 / 31 / 16 / 1.4 %, -8.7 dB | 51.3 / 31.2 / 16.1 / 1.4 %, -8.7 dB | hit (to the decimal) |
| horn | 43 / 33 / 24 / 0.0 %, -8.5 dB | 42.8 / 33.3 / 23.9 / 0.0 %, -8.5 dB | hit (to the decimal) |
| beat, crystal | 55-75 / 15-30 / 8-20 / under 2 %, -9 to -14 dB | 40.9 / 24.2 / 33.1 / 1.9 %, -5.1 dB | **miss**: more of it is above 120 Hz than I guessed |

Marks: bottle's blow 16.6 dB over its first 750 ms (16), first blow 7.6 dB under the second (7); the dive is digital
silence before 0.79 s and its strongest line reads 217, 167, 100, 67, 50 Hz at 3.96, 4.0, 4.1, 4.2, 4.3 s (239 at
3.94, 95 at 4.1, 48 at 4.4: hit, the analysis window is 60 ms wide); the horn's note 44.0, 48.0, 50.0 Hz at 2.0,
4.25, 5.75 s (44.5, 47.7, 50.5) and its rise 24.6 dB (25); at the ring it is 4.6 dB over the gap (4.5).

The sketch and the GPU agree where there was a sketch. Where there was none (the beat) I was wrong twice:
- **The beat is not a steady hum.** I wrote "still within 10 dB at 5.5 s". It is 21.5 dB down. A T60 of 3 to 7 s is
  9 to 20 dB a second, and the square of the ring falls twice as fast. The beat is a bloom of about a second after
  each wave of strikes: a step of 28 dB at the second ring (predicted 8 to 14).
- **Its lines are 96, 105, 47, 161, 152 Hz**, not 37, 46, 96. Six sample points do not isolate neighbouring modes:
  every pair leaks in, as the risk said. 46.7 and 96 Hz are there; 37 Hz is not among the six strongest.

Engine checks: all four hold. Everything baked together against the sum of the parts: -123.9 dB (predicted under
-60). The horn baked twice: the same bytes. Strikes dropped by the bank: 0. Strike rows against the existing
opening, 0 to 6 s: 190 of 190 identical.

Three faults, found by reading the spectrograms:
1. **Bottle has a pitched line that is an artefact.** Every ember beyond 0.2 m (21 % of them) was clamped onto the top
   rung, which then sang at 280 to 333 Hz, rising with the field straight through the glass's 290, 327 and 336 Hz.
   That line was most of its 120 to 400 Hz share, so the "hit" above was partly luck.
2. **Bottle has a line at 384 Hz**, 23 dB over its neighbours at 4.0 s: four slots a tick is a 384 Hz lattice.
3. **Beat lets the sum tones through**: 1.9 % above 400 Hz under crystal, 4.6 % under bright (limit 2 %).

My own rule "nothing above 1 kHz within 50 dB" was stricter than the fire is (its roar alone is at -38 dB): bottle
is at -42 dB (the skirts of struck resonators), dive at -37 dB (the fifth and sixth harmonics of the first 50 ms,
which its own section predicts). Neither is hiss. The second bake reports a tone-against-noise measure instead.

## Changes for the second bake, and their predictions

- **Bottle's field profile.** The rungs become 24 shells of the chamber, evenly spaced in pitch, with the pitch
  climbing as (radius / 0.35 m)^0.6: steep near the axis, flat toward the glass, no clamp. The pilot's core now
  spans 43 to 82 Hz. Eight slots a tick (768 Hz, above every rung). Predicted from the sketch:
  51 / 30 / 19 / 0 %, laptop -8.8 dB, blow 15 dB over the first 750 ms; no line at 280 to 333 Hz; no line at 384 Hz.
- **Beat's low-pass**: four poles at 200 Hz instead of two at 250 Hz. Predicted: under 0.5 % above 400 Hz for both
  shells, above 1 kHz under -60 dB; the 152 and 161 Hz lines lose 3 dB; shares move toward 50 / 28 / 22.
- **Lurch (Dragon only).** The lit embers push the field outward: `field = 1 + 0.58 x pressure + 0.25 x light`.
  The note should read 51.2 Hz at 4.1 s (47.4 without), sag to 50.1 at 4.6 s and 49.5 at 5.0 s: the blow lands
  0.9 semitone sharp and droops, and every flash wave bends the horn upward by a quarter to half a semitone.
- **Dragon** = horn (flare 4, lurch 0.25) + dive at twice the horn's level where it lands (4.2 to 4.6 s) + bottle
  level with the horn at the pilot's blow (3.93 to 4.03 s). Predicted: 50 / 30 / 20 / 0.5 %, laptop -8 dB;
  the film's meters pass.
- **Bloom**, a second developed engine with no horn in it, for an ear that hears the horn as a motor: bottle for the
  grain, dive for the blow, and the glass's own beat for the tail. Predicted: 50 / 28 / 21 / 1 %, laptop -7.5 dB;
  silent in neither gap (the bottle's bed), loudest at 4.3 to 4.5 s.
- **The film's flash fizz** (1 to 6.7 kHz noise sprays, one per flash) is left out of the alien rows for the first
  six seconds and returns by 7 s: without it the film's own meter fails `escape_mono` at 9 to 12.55 s (12.7 dB
  notch, gate 10; 6.6 dB with it), measured on the first bake. Predicted: every alien row passes `escape_mono`.

# After the second and third bakes

| | Predicted | Measured | Verdict |
|---|---|---|---|
| bottle, new field profile | 51 / 30 / 19 / 0 %, laptop -8.8 dB | 37.5 / 38.6 / 23.9 / 0.0 %, -7.8 dB | **miss** in the low band by 13 points: the sketch left the field out, and the field lifts the bottom rungs (43 to 47 Hz and up) across the 60 Hz edge |
| bottle, blow over the first 750 ms | 15 dB | 14.8 dB | hit |
| bottle, the clamp's line at 280 to 333 Hz | gone | strongest bin of 270 to 340 Hz is 0.3 dB over the median below it | hit |
| bottle, slot comb | none at 384 Hz | 384 Hz: 6.9 dB over neighbours at -46 dB re the stem. But eight fixed slots made a new comb at 768 Hz, 29 dB over its neighbours at -41 dB. | **miss**, fixed in the third bake: each rung's kick is placed at random inside its eighth; 768 Hz is then 5.0 dB over its neighbours at -62 dB |
| beat, four poles at 200 Hz | under 0.5 % above 400 Hz; above 1 kHz under -60 dB; toward 50 / 28 / 22 | crystal 0.0 %, -67 dB, 61.4 / 23.2 / 15.4; bright 0.1 %, -53 dB, 45.1 / 35.2 / 19.6 | hit on the first; bright misses the 1 kHz figure by 7 dB; shares missed (the low band gained, not the middle) |
| lurch: the note at 4.1, 4.6, 5.0 s | 51.2, 50.1, 49.5 Hz (47.4, 48.4, 49.1 without) | 50.7, 51.3, 49.6 Hz (47.1, 48.5, 48.9 without), read in 300 ms windows | hit at 4.1 and 5.0 s; at 4.6 s it is 1.2 Hz sharper than predicted (the window still holds the peak) |
| flare: the horn's jump at the 5.5 s flash wave | 6 to 9 dB | 7.0 dB | hit |
| Dragon | 50 / 30 / 20 / 0.5 %, -8 dB; film meters pass | 36.3 / 39.5 / 23.4 / 0.8 %, -7.4 dB; pass under both shells | bands **miss** (same cause as the bottle's); meters hit |
| Bloom | 50 / 28 / 21 / 1 %, -7.5 dB; loudest at 4.3 to 4.5 s | 42.2 / 37.3 / 19.5 / 1.1 %, -7.8 dB; loudest at 4.40 s; pass under both shells | low band misses by 8 points; the rest hit |
| every alien row passes `escape_mono` with the fizz back by 7 s | pass | 6.6 dB notch in every row (gate 10) | hit |

Two things were changed after measuring and are not predictions:
- **Dragon's balance.** With the dive at twice the horn's level where it lands, the ring only matched the flash wave
  at 5.6 s. It is now three times; the ring's landing is the loudest 100 ms (4.27 s), the flash wave is 2.4 dB under
  it, and `throat_crest` is 13.3 dB (gate 16). The bottle's level was first set from a 100 ms window at the pilot's
  blow, which is over in 30 ms, so the bottle came out 12 dB too loud and its grain buried the horn; it is now set
  from its rms over six seconds, 8 dB under the horn.
- **"Alone" on the page** is played 6 dB above its level in the mix, not 8: at 8 the fire roar alone clipped.

Checks, final: glass and four engines baked together against the sum of the stems, -124.3 dB; Dragon under crystal
baked as one scene against the page's weighted sum of its stems, -123.0 dB; the horn baked twice, the same bytes;
strikes dropped, 0; strike rows against the existing opening, 190 of 190; the fire stems baked here against the main
page's `use2/crystal` and `use2/bright`, the same bytes over their 6.5 s; the film's score rebuilt, the same bytes.

Film meters (`serenity-audio.py`, 18 s mix): Dragon, Bloom, Horn and Bottle pass under both shells. Dive alone fails
`throat_crest` (16.1 and 17.3 dB); Beat alone fails `iris_crest` under crystal (16.3) and `throat_crest` under bright
(17.4): each is a hit with too little bed. The fire reference fails `throat_crest` (18.5 and 18.3), as on the main page.

What a small speaker keeps (everything above 150 Hz against the whole stem, alone): fire -16.6 dB; bottle -7.8,
dive -8.7, horn -8.5, beat -8.8 (crystal), Dragon -7.4, Bloom -7.8. In the film's mix the loudest 400 ms of the ring
loses 8.9 dB on such a speaker with the fire roar and 5.6 dB with Dragon.

What I could not measure: whether the horn reads as a motor, whether the bottle reads as a fire's rumble, whether
the dive's first 50 ms reads as a zap or a click. The owner's ear is the judge.

# Round 2 (19 Dec 2026): Bloom without the pluck, on the machine's own bed. Written before the bake

The owner's words on the first page: "Bloom ... has a sick roar, but then it also has some weird laser pluck. Also
all the 'under bright' and 'under crystal' just seem to play the same fire thing", and "the 'alone' each has a
different noise and then the 'under' has the old fire again".

## What was wrong, measured

**The "under" rows.** They were `rest + g x chamber`, and `rest` is the film's own bed (the throat's wheel stroke, valve
and duct air): a combustion-style rumble. The coordinator fitted `bloom-crystal` as bed x 0.99 + Bloom x 0.50 + fire
roar x 0.00: bed -27.1 dBFS, Bloom -34.1, the shell -42.3 over 0 to 6 s. The bed was 7 dB over the engine and 15 dB
over the shell, and "alone" played the engine 6 dB hotter than it sat in the mix. My rule ("as loud as the fire roar
under that shell") put the engine where the fire roar had been: under the film's bed.

**The pluck.** It is the Dive's fall. Measure: every 5 ms, the strongest true spectral peak between 100 Hz and 2 kHz
(43 ms window), if within 30 dB of the stem's strongest line; a slide is a run in which that peak only moves down.
- Dive alone, second ring: one slide from 240 Hz at 3.921 s to 132 Hz at 4.031 s, 0.87 octave in 110 ms, at -12 dB
  re the stem's loudest line; 1.65 octaves in three slides (the harmonics follow). First ring: 220 to 123 Hz.
- Bloom alone as first built: 246 to 164 Hz from 3.926 to 4.011 s; 1.41 octaves in four slides.
- The measure's floor: the bottle's grain alone gives chance runs of up to 0.5 octave (random pips), the beat and
  the horn give none at the rings. So "gone" means no slide that starts above 200 Hz at a ring, and a total at the
  bottle's own level.

## The mix rule for every alien "under" row

No film bed before the film's hush (12.75 s); the film's own jump and wake after it. Three layers, all the machine's:
- **Shell**: the struck glass, 4 dB under the engine (rms, 0 to 6 s).
- **Engine**: the roar.
- **Bed**: the windings' hum (below), 1 dB under the engine's quietest half second between 1 and 6 s, and never more
  than the engine less 3 dB.
- One gain on the three together, solved so 0 to 5 s has the film's loudness (the original + 0.8 LU), as before.
- "Alone" is the engine at exactly its level in the crystal mix: pressing a shell button adds the glass and the bed
  and changes nothing else. "No bed" is the same mix with the bed muted.

Predicted for every row: engine over bed 0 to 6 s between 6 and 12 dB (it is set by the engine's own gaps); engine
over bed in the worst half second +1.0 dB by construction; shell 4.0 dB under the engine by construction. For the
Dive and the Beat, which are silent between rings, the rule leaves no audible bed at all. The crystal shell's
energy is at 290 to 850 Hz (94 % of it below 400 Hz), so in the 600 Hz to 4 kHz band it is far below the engine's
level; the bright shell lives there. Predicted difference between a bright mix and its crystal twin in that band:
at least 10 dB.

## The machine's bed: the hum

*What vibrates.* The bottle's windings and the hull they are bolted to. *What drives it.* The force between
windings goes as the field squared; the supply ripples at the engine's note, so the windings press at the note and
its harmonics, each half the one below (four of them: 43 to 51, 86 to 102, 129 to 153, 172 to 204 Hz in the
opening). *Why it lives.* It grows as the field squared (so with the swarm's charge), swells by 3 x the swarm's
light at each wave, and its harmonics flare as they cross the keel (48 Hz at 4.3 s) and the frame (92 Hz at 3.4 s).
No air, no turbulence: it is what a transformer does. Predicted alone: 89 / 9 / 1.5 / 0 %, laptop -21 dB (a small
speaker gets none of it; the floor there is the bottle's grain), level within 3 dB from 0 to 6 s apart from a 4 dB
swell at the second ring. Risk: a mains transformer. That is what it is.

## Three Blooms (sketch of the new parts, plus the measured bottle and beat stems)

| | Bloom as first built | A Struck | B Sway | C Breath |
|---|---|---|---|---|
| The blow at the landing | Dive (falls from 239 Hz) | the embers' own strikes shove the mount | Dive that only leans: 71 to 51 Hz | a bubble that never leaves the note, fed by the ring |
| 20-60 / 60-120 / 120-400 / above 400 % | 46 / 35 / 18 / 1 | 54 / 30 / 16 / 0 | 59 / 30 / 11 / 0 | 68 / 22 / 10 / 0 |
| Laptop keeps | -8.1 dB | -9.1 dB | -10.6 dB | -11.3 dB |
| Longest slide above 100 Hz at the second ring | 0.6 octave from 208 Hz (in the sum) | 0.17 octave from 185 Hz (grain) | 0.15 octave from 182 Hz (grain) | none |
| Ring (4.2 to 4.6 s) over the gap (2.5 to 3.5 s) | 15.8 dB | 13.0 dB | 15.5 dB | 11.1 dB |
| Quietest half second under its mean, 1 to 6 s | 8.7 dB | 7.0 dB | 8.5 dB | 5.3 dB |
| Crest, 3 to 6 s, alone | 16.0 dB | 16.9 dB | 18.2 dB | 16.9 dB |
| Loudest 100 ms | 4.40 s | 4.43 s | 4.40 s | 4.43 s |

**A. Struck: no Dive at all.** *What makes it roar:* the glass's beat (the square of the ring) and the keel and frame
taking the embers' strikes directly. An ember that strikes the glass also shoves the mount; 96 strikes between 4.05
and 4.75 s, most at 4.3 to 4.45 s, are a roll of blows on the hull's own modes that builds for 0.4 s and is the
landing. The bottle's grain is the floor (a third of the beat's level). Its swell into the landing is the strikes'
own build-up: 12.7 dB from 4.0 to 4.4 s. Risk: the landing is a roll, not one blow; under the bright shell the
beat is nearer a rumble; of the three it has the least sustained roar. Shares 54 / 30 / 16.

**B. Sway: the fall kept as a shift of weight.** The first Bloom with one law changed. The bubble starts at 1.5 times
the note (71 Hz, not 239), so the whole fall is below 100 Hz and takes the ring's full half second; it starts 14 dB
down (its push grows with the wall's radius, not its square root); and its pulse is a sine while the wall is far
from the glass and sharpens as the cube of the way there, so no harmonic is loud while it moves. At the glass it is
the first Bloom's roar exactly (the same pulse, k = 6). *What makes it roar:* the landed bubble's pulse train at 48
to 51 Hz with five harmonics, ringing for two seconds, against the glass's beat at 47, 96 and 105 Hz. Predicted:
its second harmonic slides 120 to 108 Hz for 40 ms (0.15 octave, alone); nothing above 130 Hz moves. Risk: the
weight shift may read as a tom being detuned; crest 18.2 dB alone, so a film crest gate may fail.

**C. Breath: my answer.** The bubble does not fall at all. It sits on the engine's note and breathes with the
swarm: 15 % of every clock flash feeds it in step, so it idles between rings (8 to 10 dB under its landing) and
barks with each wave of flashes; the ring feeds it by how far out each ember is lit, so the pilot's core barely
moves it and the ring swells it for the whole half second. Its pulse sharpens with its own amplitude (k from 3 when
quiet to 8.4 at the landing): louder is brighter, as brass is. *What makes it roar:* one oscillation, always there,
whose loudness is the swarm's flashing and whose teeth come out as it swells; plus the beat and the strikes' shove
at the landing. The swell into the landing is 10 dB over 1.25 s (3.0 to 4.5 s), not 12 dB in 0.4 s. Predicted:
no slide at all; 68 / 22 / 10 %; the quietest half second only 5.3 dB under its mean. Risk: it is a continuous
pulse at 43 to 51 Hz, which is the horn's risk (a motor); it keeps the least for a small speaker (-11.3 dB).

Film meters, predicted: with nothing but these three layers before 12.75 s, the crest gates (7 to 16 dB per cue) are
the risk. C should pass; A and B are within 1 to 2 dB of the gate alone and may fail `chamber_crest` or
`throat_crest`. The dive's first-bake stem must come out the same bytes after the shader gained its new laws.

# Round 2, after the bake

**The new parts against the sketch** (shares 20-60 / 60-120 / 120-400 %): hum 89.2 / 9.3 / 1.5 (predicted 89 / 9 / 1.5);
the strikes' shove 76.6 / 19.3 / 4.0 (76.6 / 19.3 / 4.0); the leaning bubble 71.6 / 22.9 / 5.5 (71.5 / 22.9 / 5.6); the
breathing bubble 71.3 / 19.4 / 9.2 (71.3 / 19.4 / 9.2, after its pulse was made sharper than first written: at most
k = 9 and half as sharp at amplitude 4, because the first setting kept only -16.8 dB for a small speaker).
**Missed:** the first Dive's stem was to be the same bytes under the new shader. It differs at -101 dB: the same
arithmetic in a different order. Every stem was baked again from the final shader.

**The pluck, gone.** Longest slide of a tone above 100 Hz at the second ring (3.90 to 4.40 s), each roar alone:

| | Longest slide | Octaves slid in the half second | Starts above 200 Hz |
|---|---|---|---|
| Dive alone | 240 to 132 Hz in 110 ms (0.87 octave, -12.3 dB) | 1.65 | yes |
| Bloom as first built | 246 to 164 Hz in 85 ms (0.58 octave, -17.7 dB) | 1.41 | yes |
| A Struck | none | 0 | no |
| B Sway | 120 to 105 Hz in 10 ms (0.19 octave, -10.6 dB) | 0.52 | no |
| C Breath | 170 to 152 Hz in 10 ms (0.16 octave, -12.6 dB) | 0.16 | no |
| the bottle's grain alone (the measure's floor) | 188 to 132 Hz in 85 ms (0.51 octave, -13.8 dB) | 0.67 | no |

At the first ring the new Blooms' longest runs are 0.24 to 0.31 octave from 170 to 182 Hz (the grain); the first
Bloom's started at 220 Hz. Sway's second harmonic does slide as predicted (0.19 octave from 120 Hz against 0.15).

**The three Blooms against the table above** (alone, 0 to 6 s):

| | A Struck | B Sway | C Breath |
|---|---|---|---|
| Shares, predicted | 54 / 30 / 16 | 59 / 30 / 11 | 68 / 22 / 10 |
| Shares, measured | 52.6 / 30.3 / 17.0 | 52.5 / 31.2 / 16.2 (low band missed by 6.5) | 63.1 / 23.2 / 13.6 |
| Laptop keeps: predicted, measured | -9.1, -8.9 dB | -10.6, -8.8 dB | -11.3, -9.6 dB |
| Ring over gap: predicted, measured | 13.0, 13.8 dB | 15.5, 16.5 dB | 11.1, 11.3 dB |
| Crest 3 to 6 s: predicted, measured | 16.9, 19.5 dB (**miss**) | 18.2, 16.6 dB | 16.9, 14.3 dB |
| Loudest 100 ms: predicted, measured | 4.43, 4.45 s | 4.40, 4.51 s | 4.43, 4.47 s |
| Swell, 3.0 to 4.4 s (the first Bloom: 18.8 dB, 9.4 of it after 4.0 s) | 15.6 dB, 10.8 after 4.0 s | 17.0 dB, 7.3 after 4.0 s | 10.3 dB, 4.6 after 4.0 s: it starts at 3.5 s |

**Every "with a shell" row** (rows.json `fore`; rms 0 to 6 s in the mix). By construction the glass is 4.0 dB under the
engine and the engine is 1.0 dB over the bed in its worst half second, in all 18 rows. Engine over bed, 0 to 6 s:
Breath 5.7 (crystal) and 5.4 dB (bright); Sway 10.2 and 11.6; Struck 8.4 and 8.0; first Bloom 10.7 and 11.8; Dragon 8.3
and 8.3; Bottle 6.9 and 6.9; Horn 15.6 and 15.6; Beat 19.0 and 23.8; Dive 47.1 and 47.1 (no audible bed: it is silent
between rings). Predicted 6 to 12 dB: Breath is just under, Horn, Beat and Dive are over. The bright mix over its
crystal twin from 600 Hz to 4 kHz: 10.1 to 12.3 dB (predicted at least 10). Engine levels: -28.4 to -32.4 dBFS, against
-34.1 on the first page; the film's bed, where it is kept for comparison, is at -27.4 dBFS; the hum under Breath
is at -35.5 dBFS.

**Film meters on the new mixes** (no film bed, no fizz before 12.75 s). Predicted: C should pass, A and B may fail a crest
gate. Measured:
- Breath, crystal: fails `iris_crest` only (17.3 dB at 6 to 9 s; gate 16). The two cues of the opening pass (15.4, 13.5).
- Sway, crystal: `chamber_crest` 17.3, `iris_crest` 16.7, `escape_crest` 17.8. Struck, crystal: 18.3, 19.1, 17.8, 16.6.
- Dragon, crystal: `escape_crest` 16.3 only. Horn, crystal: `chamber_crest` 16.1, `escape_crest` 16.1.
- **Every bright row fails `chamber_mono`**: 16.8 to 17.0 dB of cancellation when folded to mono, 0 to 3 s. It is the
  bright shell's own (the same in every engine's row); the film's bed covered it (0.4 dB on the fire row).
- The comparison row (Breath, crystal, on the film's bed with the film's late fizz, as the first page mixed): passes.
So no engine-in-front mix passes all of the film's gates. The gates assume the film's bed: it is what kept the crest
under 16 dB and the mono fold filled. That is a finding about the gates and the bright shell as much as the engines.

One check did not run: Dragon as one scene at round 2's levels (`bake.js batch check-dragon`) waited 40 minutes for the
GPU and gave up. The one-scene bake on disk is round 1's (-123.0 dB against the sum of its stems at round 1's levels);
`analyze.py` now reports it as stale instead of comparing it with the new levels.

# Round 3 (19 Dec 2026): Horn and Beat together. Written before anything is rendered

The owner's words on round 2: "beat and horn with crystal on the hum are both good, I'd like best of both worlds".
The page had no such combination. The GPU queue is closed (14 GB of disk free, it needs 20), so all three are made
from the stems already baked (`horn`, `beat-crystal`, `beat-bright`, `hum`, the shells), on the CPU, by `combine.py`.
The mix rule is round 2's: engine in front, the glass 4 dB under it, the hum 1 dB under the engine's quietest half
second.

What the two stems do alone (250 ms rms, stem units, dB): the Horn climbs 30 -> 37 (1 s) -> 47 (2.5 s) -> 50 (4.3 s)
-> 55 (5.8 s). The Beat is 6 at 1.25 to 1.75 s, about -5 between, 14 at 4.25 to 4.5 s, then 12, 8, 7, -1, -8 each
quarter second after. The Horn's note is 43.7 Hz at the first landing and 47.1 to 48.5 Hz at the second; the Beat's
strongest lines under crystal are 46.7, 96.0 and 105.3 Hz.

## 1. Both: the Beat rides on the Horn

A plain sum on the mount. The Beat is set 6 dB over the Horn in the half second after the second landing (4.3 to
4.8 s), so it stays over the Horn for about 0.75 s and is 5 to 20 dB under it between waves. At the first landing the
Horn is still faint and the Beat is 12 dB over it. The Horn's fundamental (47.1 to 48.5 Hz) and the Beat's 46.7 Hz
line are 0.4 to 1.8 Hz apart there, so the bottom throbs once or twice a second while the glass rings.
Predicted alone: 53 / 28 / 19 / 0 %, laptop -8.7 dB; the throb in the 40 to 55 Hz band over 4.3 to 4.9 s at
least 3 dB peak to peak. Risk: two things at once, grinding at the landing; the Beat is as much of the energy as
the Horn, so it may be the Beat with a drone under it.

## 2. Hand-over: the mount takes one push at a time

A mount that is pressed hard takes less of another push. The Horn's push is divided by (1 + the Beat's envelope /
a third of its peak at the second landing): the Horn ducks 12 dB as the second wave lands and 6 to 7 dB at the first,
and is back within 3 dB about a second later. The Beat is at the same level as in 1, so at the landing it is 18 dB
over the Horn and owns it. Predicted alone: 55 / 27 / 18 %, laptop -8.8 dB; Horn's own level at 4.3 to 4.5 s 11 to
13 dB under its level in 1. Risk: the duck may be heard as a hole (pumping), and the Horn's return as a second swell.

## 3. One voice: the bunch locks to the glass

Two oscillators that push the same mount at nearly the same pitch pull each other into step: this is the film's own
subject. The Beat's 46.7 Hz push on the mount pulls the Horn's dial as a forced oscillator is pulled (Adler:
d(phase)/dt = detuning - K sin(phase difference)), with K proportional to the Beat's push in the 38 to 58 Hz band
and 10 Hz at its peak after the second landing. While the glass rings hard the Horn's note is captured: predicted
46.7 +/- 0.3 Hz from 4.3 to 4.8 s (47.4 to 48.8 Hz in 1), and briefly at the first landing (K is 4 Hz there, the
detuning 3 Hz) a lean of the note from 43.7 up to 46.7 Hz and back. Locked, the two fundamentals add in step:
the throb of 1 is gone (under 1.5 dB peak to peak in the 40 to 55 Hz band) and that band is 1 to 3 dB louder. Outside
the blooms it is the Horn. The glass sets the engine's pitch: under bright the Beat's lines are 42.7 and 50.0 Hz and
the capture will differ. Predicted alone: as 1 within 2 points. Risk: the lean at the first landing is a pitch bend
of 1.2 semitones in a tenth of a second, below 100 Hz; its fourth harmonic moves 175 to 187 Hz, which the pluck
measure may flag at a tenth of an octave.
From stems this is a time-warp of the Horn's stem by the phase the pull adds; the hull's own filtering is warped with
it (an error of under 3 Hz in where its modes sit, for half a second). A bake would do it in the source pass, where
the Beat's push is already in hand (`st.turn += pull * beat * dial.x / RATE`), and could close the loop the other
way too: the Horn's sixth and seventh harmonics cross the crystal's 290, 327 and 336 Hz modes exactly at the second
landing (note 46.7 to 48.3 Hz), so a Horn that pushed the glass would ring it, and the Beat would then be made of the
Horn. That needs the shell to hear the mount and cannot be made from stems.

## Film meters, predicted

Round 2: `horn-crystal` failed `chamber_crest` and `escape_crest` by 0.1 dB each; `beat-crystal` failed four crest
gates by up to 5 dB; every bright row failed `chamber_mono` (the shell's own). So: every bright row here fails
`chamber_mono`; the crystal rows fail one or two crest gates by about 1 dB (the Beat's bloom is peaky, the Horn's
bed helps). If the pick misses by under 1 dB, the one change is the glass 6 dB under the engine instead of 4 (its
strikes are the peaks), which is still inside "within 6 dB".

# Round 3, after

All from stems, on the CPU (`combine.py`, then `page.js`). No bake.

| | 1. Both | 2. Hand-over | 3. One voice |
|---|---|---|---|
| Shares alone, predicted | 53 / 28 / 19 | 55 / 27 / 18 | as 1 within 2 points |
| Shares alone, measured | 48.4 / 32.2 / 19.4 | 49.6 / 31.4 / 19.0 | 49.7 / 30.6 / 19.7 |
| Laptop keeps: predicted, measured | -8.7, -9.1 dB | -8.8, -8.9 dB | -8.7, -8.7 dB |
| Horn over Beat between the waves (2.5 to 3.5 s) | 9.1 dB (predicted 5 to 20) | 6.9 dB | 9.1 dB |
| Beat over Horn after the second landing (4.3 to 5.05 s) | 4.3 dB | 12.7 dB (predicted 18 at the peak) | 4.8 dB |
| Beat over Horn after the first landing (1.25 to 1.75 s) | 11.4 dB (predicted 12) | 16.4 dB | 11.2 dB |
| Ring over gap, alone | 11.8 dB | 12.5 dB | 11.4 dB |
| Crest 3 to 6 s, alone | 16.7 dB | 18.1 dB | 16.7 dB |
| Engine over bed, crystal / bright | 8.1 / 9.5 dB | 6.8 / 10.1 dB | 8.1 / 10.7 dB |
| Bright mix over crystal mix, 600 Hz to 4 kHz | 12.1 dB | 12.0 dB | 11.8 dB |

The references under the same rule: Horn 40.9 / 36.6 / 22.5 %, engine 15.6 dB over the bed; Beat 56.2 / 26.5 / 17.3 %,
19.0 dB (crystal) and 23.8 dB (bright) over the bed. In every row the engine is 1.0 dB over the bed in its worst half
second and the glass is 4.0 dB under the engine.

**Hand-over.** The Horn ducks 11.3 dB at 4.5 s and 5.5 dB at 1.5 s (predicted 12 and 6 to 7). It is still 4.5 dB down at
5.5 s (predicted back within 3 dB after a second): the Beat's tail holds it.

**One voice.** Missed: I predicted the Horn captured at 46.7 +/- 0.3 Hz from 4.3 to 4.8 s. The Beat's line beside the
Horn is a cluster whose centre moves: 47.0 Hz at the first landing, 48.1 Hz at the second (42 to 52 Hz band). The
first version of the pull, proportional to the line's instantaneous level, did not lock at all (the level flutters
to nothing several times a second); the pull now follows the line's level through a 30 ms rise and 250 ms fall.
The Horn's own stem then reads 44.0 -> 47.2 Hz at 1.4 to 1.6 s (hit: a lean to the Beat's line), 48.05 and 47.43 Hz
at 4.3 to 4.5 and 4.5 to 4.8 s (free: 47.65 and 48.72), 48.53 Hz at 5.1 to 5.5 s (free 49.71), 1.7 turns added by 6 s.
The bottom (38 to 58 Hz) of the mix is 0.9 dB louder than in 1 (predicted 1 to 3). The throb I predicted would vanish
(under 1.5 dB) is 21.5 dB against 23.5 in 1: it is the Beat's own flutter (26.3 dB alone), not the two beating.

**Film meters** (18 s, the film's jump and wake after the hush). None passes. Crest per cue (0 to 3, 3 to 6, 6 to 9, 9
to 12.55 s; gate 16 dB), crystal: Both 16.1, 17.2, 15.0, 15.3; Hand-over 16.2, 17.8, 17.6, 15.1; One voice 16.2,
17.1, 17.0, 15.0; Horn 16.1, 13.9, 15.3, 16.1; Beat 16.8, 19.9, 21.1, 17.5. Bright: all fail `chamber_mono` (16.9 dB)
and two to four crest gates. Predicted: one or two crest gates by about 1 dB under crystal, `chamber_mono` under
bright: hit for Both, low for the other two.
One small change for the pick (Both, crystal), tried and not kept, because none passes:
- glass 6 dB under the engine: 15.9, 16.8 (the first passes, the second still fails);
- Beat 3 dB over the Horn and glass 6 dB under: 16.4, 15.8 (the second passes, the first fails);
- Beat level with the Horn and glass 6 dB under: 16.6, 15.1;
- the mount stiffening under the Beat's own peaks (6 dB off the top of each bloom): 16.1 to 15.9, 17.4 to 17.1.

**A flaw in the bed for this round.** The `hum` stem was baked with the lurch (0.25 x the swarm's light) and the `horn`
stem without it, so at each ring the hum's bottom is up to 3.6 Hz above the Horn's for about a second. The hum is 8 dB
under the engine. It needs one bake of the hum without the lurch.
