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
