# Jet study: theory and predictions

Written before the first variant render. Scored at the end of this file.

## What the original does, by formula

`gasOriginal` (the film's `jumpGas`) builds the main exhaust in film space. The facts that matter here:

1. **The width stops growing at d ≈ 7.5 hull.** `R(d) = .097 + .348(1-e^{-2.35d}) + min(.158,.021d)`
   reaches its ceiling of about 0.60 hull units at d = 7.5. Past that point the trail is a cylinder of constant width.
2. **The texture is stationary along the trail.** `stream = d - travel - 3.45 age` is a good material label: it is
   fixed for each parcel of gas, so the gas stays put in the coasting frame. The trouble is what is evaluated on it:
   single octaves of value noise at fixed frequencies (2.6, 5.2 and 13 per hull unit) everywhere. Every stretch of
   the trail has the same eddy size, the same amplitude and the same colour.
3. **Where the camera is.** The camera coasts near the ignition plane, so the trail runs from the camera to the
   receding ship. At 14.0 s the trail is 77 hull long, but d < 50 covers under 20 px. The 850 px that fill the
   frame are d = 62 to 77, at between 13 and 100 px per hull unit. A uniform cylinder with a stationary texture in that
   perspective is exactly "a row of scallops shrinking into the distance".
4. **Regular terms.** `sin(2 stream + 3 age)` snakes the whole trail sideways with a period of π hull. In `q` its
   amplitude (.045 × spread) is comparable to the noise (.152 × billow, standard deviation about .047). It moves both
   edges together, so the upper edge goes out while the lower edge comes in. `cos(16.2 log(1+1.73d) - 5.3 age)` is a
   shock-cell train. It already decays as e^{-.35d}, so it matters only within about 3 hull of the nozzle.
5. **The lattice wraps.** `jumpNoise` repeats every 256 cells: 19.7 hull for the 13/hull grain and 49 hull for the
   5.2/hull roll. At 14.0 s the grain repeats four times over the trail. It is weighted .19 × `fine`, so it is a
   minor contributor.

The brief's claim "the two edges use nearly the same noise" does not hold for the original. The edges sit at
lateral ±0.7 and the noise's lateral frequency is 3.4, so they are 4.8 lattice cells apart and independent. The only
common term is the sin snake, which makes the two edges anti-correlated. I measure this instead of assuming it.

## What is special about this shot (the idea the variants build on)

The ship accelerates as `travel = L²(9 + 52L³)`, with L = t − 12.96. Gas keeps its coasting position, so the gas
at distance d behind the nozzle was emitted at the time te that solves `travel(te) + 3.45(te−13) = travel(t) − d +
3.45(t−13)`. Its **age** is t − te. On the visible part of the trail the age varies a lot. At 14.0 s the frame shows
gas between about 0.15 s old (far up the trail) and 1.5 s old (beside the camera, emitted before launch). This is a
fixed property of each parcel, so anything keyed to (material label, emission time, age) cannot swim. The original
ignores age, and that is why the near end looks like a scaled copy of the far end. In every variant except
`warp`, width, eddy size, heat and colour follow the parcel's age: old gas is wider, has bigger and cooler eddies,
and is redder. This idea is mine. The inherited ideas are domain warping, curl noise, shock cells near the nozzle
only, and eddy pairing in shear layers.

## Instrument

`measure.py` recovers the gas from each picture exactly. The composite is
`out = 1 − (1 − plate)·e^{−gas}·(glows)`, so `gas = −ln((1 − out)/(1 − bare))`, where `bare` is the same frame
with no jet. For each hull distance d (perspective-correct, from the projection with heat = thrust = 1), it finds
the upper and lower edges where the recovered gas falls below a threshold. It detrends each edge over 1 hull, keeps
only stretches with at least 10 px per hull unit, and pools four times: 13.1, 13.35, 13.6 and 14.0 s.

- **acf**: the largest autocorrelation of the edge displacement past its first zero crossing. Periodic structure
  scores high.
- **band**: the share of edge power within half an octave of the spectral peak. A narrow-band signal reads as a
  regular row of scallops.
- **growth**: the dominant wavelength in the oldest third of each window divided by that in the youngest third, in
  hull units. A stationary texture scores 1.
- **sym**: the correlation between the upper and lower edges.

## Predictions

| variant | acf | band | growth | sym | what it shows |
|---|---|---|---|---|---|
| original | .25 ± .1, at a lag of about π hull | .45 | 1.0 ± .2 | −.2 | even scallops shrinking toward the ship |
| warp | ≤ .15 | .35 | 1.2–1.5 | −.4 | the same texture bent into large swirls that grow toward the camera; edges wander together |
| selfsim | ≤ .12 | .30 | ≥ 1.6 | ≈ 0 | fine streaks near the ship, big lumpy billows near the camera, a wider old end |
| pairing | .20–.35 | .45 | ≥ 2 | +.3 | discrete ring bulges that double in spacing with age; calm and violent stretches |
| throttle | ≤ .15 | .35 | ≈ 1.2 | +.3 | bright knots and thin gaps; knots near the camera are close together, far ones long |
| billows | ≤ .15 | ≤ .30 | 1.5–2 | +.2 | a continuous hot jet that breaks into separate cooling puffs with dark soot |
| mix | ≤ .12 | ≤ .30 | ≥ 1.6 | ≈ −.1 | selfsim plus mild warp, faint throttle knots, and cooling with soot at the old end |

Visual predictions: no variant swims in the clips, because every coordinate is a material label or an age.
`throttle` flickers slightly at the nozzle (the pulse rate is about 9 Hz) because that is where its knots are born.
`pairing` will be the most likely to look regular again, because rings are discrete.

Cost: the original makes 5 `jumpNoise` calls per jet pixel. Each is a 16-step LCG ladder over 4 lanes, about
220 ALU operations. The new noise is a pcg3d hash at 8 corners, about 170 operations. The variants make 6 to 10
calls (warp 3 + 4, selfsim 7, mix 9), so I predict a display-pass cost of 1.0–1.8× the original, inside the jet
footprint only.

## What changed after the first pictures (written before scoring)

Round 1 showed a regular comb of teeth near the nozzle in `selfsim` and `pairing`, which my theory had not
predicted. I found three causes, none in the list above:

- **Lattice alignment, and foreshortening.** Value noise sampled along a line parallel to a lattice axis has one
  bump per cell. Rotating the lattice is not enough. Up the trail the axis is foreshortened 5 to 10 times, which turns
  any lattice line near 0° or 90° into a row perpendicular to the beam. Each octave now turns by a different angle
  between 20° and 69° (`jetOct`).
- **A narrow band is regular even when it moves.** My first `jetBands` was a band-pass of 0.56 octave around the
  local eddy size. That is one lump per cell again. It is now fractal above the eddy scale (power falls 0.75 octave
  per octave) and cut off below it.
- **Antialiasing made a row.** I faded out unresolved octaves and then renormalised, which pushed all the energy into
  the finest octave that survived, right at the cutoff. That produced an even row of slivers about 6 px apart.
  Normalising before the fade fixes it. The far trail is now a clean streak, and the original's crawling hair (its
  texture aliasing below a pixel along the axis) is gone from every variant.

I also rebuilt the instrument once: a single traced edge was too noisy (±0.2 on the autocorrelation), so it now
averages 16 lateral rows of the unrolled gas. Power is taken per octave, and only scales resolved along the whole
window are used. I added **burst**, the coefficient of variation of the edge roughness over 1 hull windows, because
round 1 suggested that the original's problem is evenness, not periodicity.

## Score (final pictures; pooled 13.1/13.35/13.6/14.0 s)

| variant | acf (pred) | band (pred) | growth (pred) | sym (pred) | burst |
|---|---|---|---|---|---|
| original | **.10** (.25) ✗ | .41 (.45) ✓ | .97 (1.0) ✓ | −.12 (−.2) ✓ | .13 |
| warp | .18 (≤.15) ✗ | .37 (.35) ✓ | .90 (1.2–1.5) ✗ | +.34 (−.4) ✗ | .13 |
| selfsim | .13 (≤.12) ✗ | .50 (.30) ✗ | .89 (≥1.6) ✗ | +.07 (≈0) ✓ | .17 |
| pairing | .29 (.20–.35) ✓ | .49 (.45) ✓ | .87 (≥2) ✗ | +.63 (+.3) ✓ | .21 |
| throttle | .27 (≤.15) ✗ | .36 (.35) ✓ | .98 (≈1.2) ✗ | +.70 (+.3) ✓ | .44 |
| billows | .24 (≤.15) ✗ | .43 (≤.30) ✗ | .86 (1.5–2) ✗ | +.39 (+.2) ✓ | .14 |
| mix | .16 (≤.12) ✗ | .46 (≤.30) ✗ | .95 (≥1.6) ✗ | +.19 (≈−.1) ✗ | .25 |

11 of 28 numeric predictions hold. What the misses say:

- **The original is not periodic.** Its autocorrelation peak of .10 is the lowest of all seven. My central
  prediction, a peak near lag π from the sin snake, is wrong: the snake shows only as a mild anti-correlation between
  the two edges (−.12, which I did predict). The repetition the owner sees comes from evenness and alignment: the
  same eddy size, the same amplitude, and one bump per lattice cell along an edge parallel to the lattice. It is not
  a period in the autocorrelation. The new burst column measures that evenness, and the original is the lowest
  (.13, tied with `warp`). `mix` (.25) and `throttle` (.44) break it most.
- **Growth is invisible to this instrument.** The windows that are resolved at 16 px per hull are at most 10 hull long
  (13.6 s and 14.0 s). Across them the gas ages by only about 0.3 s, so the radius changes by about 10%, which is
  within noise. The growth is visible across the full frame (compare where the trail leaves the frame with the middle
  of the stills), but the instrument cannot measure it. To test it, the analysis needs a scale-free comparison over
  the whole frame.
- **Discrete structures raise the autocorrelation.** Knots, rings and puffs (`throttle`, `pairing`, `billows`) all
  score .24 to .29, and their edges are correlated (+.4 to +.7), because a knot or ring bulges both sides at once.
  `pairing` is the most regular, as predicted.
- Visual predictions: no variant swims (checked frame to frame in the clips). `pairing` is the most likely to look
  regular, and it does.

## Cost (`study.cjs cost`)

Each figure is the wall time of 400 extra display passes over the 13.6 s frame at 1200x520, divided by 400. It is
the median of three rounds that alternate variants, and the jet's share is the figure minus the jet-free
frame. **The GPU was shared** (`agent-build --gpu-share`, with three other studies queued), and the rounds vary by
up to ±30%. Treat these as ratios, not absolute times.

| variant | ms per display pass | jet share | vs original |
|---|---|---|---|
| original | 0.96 | 0.54 | 1.00 |
| warp | 0.76 | 0.34 | 0.63 |
| selfsim | 0.93 | 0.51 | 0.95 |
| pairing | 0.73 | 0.31 | 0.58 |
| throttle | 0.83 | 0.41 | 0.76 |
| billows | 0.84 | 0.41 | 0.77 |
| mix | 1.08 | 0.66 | 1.22 |

Noise evaluations per jet pixel: original 4 `jumpNoise` calls, each a 16-step LCG ladder over 4 lanes, about 300
ALU operations. The variants use the pcg3d value noise at 8 corners, about 165 operations. Counts: warp 2 + 4,
selfsim 7 + 1, pairing 8, throttle 5, billows 7, mix 10, plus a 5-step Newton solve for the emission time. I
predicted 1.0–1.8× the original. `mix` at 1.2× is inside that range. `selfsim` (0.95×) and the single-octave
variants (0.6–0.8×) are cheaper than predicted, because the old lattice ladder costs more than I counted.

# Round 2: theory and predictions (written before the first round 2 render)

The owner, after round 1: "Boost jet mix is pretty good, but i do love the domain warp a lot and throttle maybe focus
on those too more" and "billows doesn't feel like billows it would be fun if the trail sits around more and disperses
in billows over time".

## A. The mix, leaning toward warp and knots

All four share one handler body, `jetMixer`, with knobs (warp, knots, ribbon). Diagnosis of round 1's weak spots:

- **Marble in `warp`.** The warp displaced a texture made of three smooth fixed-frequency octaves plus a strand term at
  24 cycles per radius. By the camera the gas is resolved and old, so the warp is at full strength, and what shows is
  smooth layers folded into long veins. Fix: the warp acts on the scale-space bands (which have fractal detail, not
  smooth layers), and the fine strands take only 30% of the warp, at 14 rather than 24 cycles per radius, and thin out
  by 60% with age.
- **Even comb in `mix` at 14 s.** The edge was pushed mostly by the band at the eddy scale, one tooth per eddy; in
  perspective that is a row of equal tips. Fix: the edge leans on the broad band (weights .09 eddy, .13 broad instead
  of .152, .06), and the burst field's contrast rises from 0.45–1.35 to 0.3–1.55, so tips come in clusters.

Predictions (the round 1 measure, pooled over 13.1–14.0 s; round 1 mix: acf .16, band .46, burst .25, sym +.19):

| variant | acf | band | burst | sym | what it shows |
|---|---|---|---|---|---|
| warpmix | ≤ .16 | ≤ .42 | ≥ .30 | ≈ 0 | big folds and swirls of the silhouette that grow toward the camera; turbulent, not liquid, by the camera |
| knots | .2–.3 | ≈ .40 | ≥ .40 | ≥ +.5 | bright bulging knots with dim misfire gaps, still separate bulges by the camera |
| knotwarp | .15–.25 | ≤ .40 | ≥ .40 | +.3 | knots bent into swirls |
| ribbon | ≤ .2 | ≤ .42 | ≥ .30 | ≈ 0 | a white-hot filament that snakes inside the orange flame, offset up to about a third of the radius |

## B. A trail that lingers and breaks into billows

**Why the round 1 trail cannot stay.** Three things tie it to the ship: `intensity` fades the whole jet between 13.72
and 14.57 s, the beam is drawn as a screen-space tube from the nozzle to the ignition point, and the whole jet pass is
cut at 14.81 s twice (in `jump()` and in `fitted-display.wgsl`). The last is outside `jumpGas`, so B needs the cut to
move. In this fork the cut is a constant `jetUntil` written per variant into `gen/gas.wgsl` (14.81 for every launch
variant, 18.5 for linger), used in `jump()` and in a forked `display.wgsl`. That is a one-word change in each, outside
the functions I own; it must be carried along if a linger variant wins.

**The formula (mine).** Exhaust is a volume fixed in the world (ship-frame z plus travel), ray-marched in 40 log-spaced
steps. At each sample:

- *Age.* Gas laid at te sits at u = travel(te) − D(t − te) ahead of the ignition point, where the drift
  D(a) = 3.45 τ (1 − e^{−a/τ}) starts at the film's 3.45 hull/s and dies over τ = 0.5 s, so the gas stops where it
  was laid (at most 1.7 hull back). g(te) is increasing and convex, so six Newton steps from an upper bound find te.
- *Mass.* The line density is high where the ship was slow: λ = (6 / (6 + travel′(te)))^0.6. This makes a launch cloud
  by the ignition point and a thread up the trail (λ ≈ .9 at 13.0 s, .6 at 13.26 s, .2 at 13.7 s, .1 at 14 s).
- *Expansion and turbulence scale.* R(a) = 0.45 + G (1 − e^{−a/τg}); eddy size ℓ = 0.6 R. Fixed octaves of 2.4 to
  0.15 hull are weighted by ℓ, so the eddies grow by moving to coarser octaves and nothing zooms. A curl warp of
  amplitude about ℓ grows with age. Lateral noise coordinates scale by √(0.45/R), so the billows inflate with the cloud.
- *Breaking up.* Density is a level set: smoothstep(θ, θ + .28, e^{−r²/R²} + γ F). The threshold θ rises from .18 to
  .48 with age, so the tube first reads as continuous smoke and later as separate billows.
- *Cooling and light.* Ember glow e^{−(a − .4)/τh} goes from the flame's orange to dark red, then to smoke lit by the sun
  on the level set's normal, with a faint blue fill. The fade is e^{−(a − .5)/τf}, with mass ∝ (.45/R)^1.2.
- *Hand-off.* The beam (the mix) fades out between ages 0.45 and 1.0 s, and the volume fades in between 0.3 and 0.9 s.

Limits of the composite: the jet pass can only brighten (out = 1 − (1 − plate) e^{−gas}), so smoke cannot dim the stars
behind it. Thick smoke over the sky will glow faintly but leave the stars showing.

| variant | G, τg | τf | eddy | prediction |
|---|---|---|---|---|
| linger-short | 1.0, 1.4 s | 1.2 s | 1× | the trail stays as glowing ember, then gray smoke; by 16.5 s under 5% of the frame is visibly covered |
| linger-long | 1.5, 2.4 s | 4 s | 1× | hangs to the end; at 17.4 s 15–30% of the frame is visibly covered, mostly the lower left |
| linger-big | 2.4, 3.5 s | 5 s | 1.6× | a launch cloud over a third or more of the lower-left frame, slow large billows; 30–50% covered at 16.4 s |

Visual predictions: no swimming or popping, because every coordinate is a world position, an emission time or an age.
The far thread runs toward the vanishing point (about x = 880, y = 90 px) and fades within about 1 s, because its line
density is low. The near launch cloud dominates. Cost: about 40 steps × 6 noise evaluations, roughly 20–40× the original
jet's share at 16 s over most of the frame, and the launch variants about 1.2–1.4× the original.

## Round 2: what changed after the first pictures (written before scoring)

- **A bug, not theory.** My first volume put the camera thousands of hull away after 13.5 s. `Lens[4].w` is the
  distance to the ship, not the rig's coasting range (8.09). Fixed in `jetEyeZ`.
- **The first visible trail was a gray blanket over most of the frame.** I underestimated how close this camera is: it
  sits 2.9 hull off the axis and 5.5 hull behind the launch point, so a trail of radius 1.4 hull at a depth of 4 to 6
  hull is 250 px or more in radius. I cut the growth to G = 0.6 / 0.9 / 1.8 hull (short, long, big). I also bounded the
  noise by the envelope (a straight hard edge showed at the march's bound), raised the noise and threshold so the cloud
  breaks into lumps, and raised the smoke's albedo 2.3× because lit smoke at 0.05 display vanished into the sky.
- **Log-step slices showed as rings** around the vanishing point. A fixed per-pixel step offset turns them into grain.
- **Radial streaks near the camera.** The axial noise coordinate was the emission position, which is crushed about
  8× in the launch pile (all of it laid within 0.2 hull). It is now where the gas was one second of drift ago.
- **A:** the marble in `warp` comes from the `strand` term (streaks along the axis, about 7:1) following the folds, more
  than from the warp itself. Under the strong warp, strands now fade with age. `ribbon` was invisible under the white
  flame body, so the body is dimmed 45% there and the core gets its own white-hot line.

## Round 2 score (final pictures)

Regularity, pooled 13.1/13.35/13.6/14.0 s (`original` and `mix` reproduce round 1's numbers exactly):

| variant | acf (pred) | band (pred) | burst (pred) | sym (pred) |
|---|---|---|---|---|
| warpmix | .17 (≤.16) ✗ | .30 (≤.42) ✓ | .17 (≥.30) ✗ | +.07 (≈0) ✓ |
| knots | .20 (.2–.3) ✓ | .48 (≈.40) ✗ | .51 (≥.40) ✓ | +.68 (≥+.5) ✓ |
| knotwarp | .17 (.15–.25) ✓ | .37 (≤.40) ✓ | .49 (≥.40) ✓ | +.71 (+.3) ✗ |
| ribbon | .20 (≤.2) ✓ | .34 (≤.42) ✓ | .38 (≥.30) ✓ | +.56 (≈0) ✗ |
| linger-short | .14 | .30 | .27 | +.32 |
| linger-long | .16 | .39 | .26 | +.20 |
| linger-big | .16 | .45 | .26 | .00 |

11 of 16 A predictions hold. Misses: `warpmix` is the least narrow-band of all (band .30, against .46 for `mix`), but
its burst fell to .17. The strong warp makes every stretch of the edge equally folded, so its roughness is even, though
not periodic. Knots bulge both edges at once, so `knotwarp` and `ribbon` are as symmetric as `knots`. I had expected the
warp to break that.

Coverage of the sky (`cover.json`: share of the frame where the trail adds at least 3/255, and at least 12/255):

| t (s) | short (pred) | long (pred) | big (pred) |
|---|---|---|---|
| 15.0 | 32 / 18% | 39 / 30% | 48 / 43% |
| 16.2 | 18 / 0% (<5% by 16.5 ✓) | 38 / 20% | 53 / 35% (30–50% ✓) |
| 17.1 | 1 / 0% | 36 / 8% (15–30% at 17.4 ✗, 26/0% at 17.5) | 56 / 30% |

The strongly covered region runs from the lower left (x ≈ 20–800 px, y ≈ 90–510 px) up to the vanishing point at
about (880, 90), where the jet was. Nothing lies right of x = 880. The film's fade to black (16.8–18 s) removes all of it
by 17.9 s. My prediction for `linger-long` at 17.4 s was too high: by then the film's fade has taken most of it.

Motion: the mean frame-to-frame change after 14.6 s is 0.2–0.5 gray levels per frame, and the largest single step is
1.5 levels, during the film's fade. Nothing pops. The grain from the jittered steps is fixed to the pixel and does not
crawl visibly at 24 fps in the clips.

Cost (shared GPU, rough; jet share over the original's jet share at 13.6 s): `warpmix` .79, `knots` .78,
`knotwarp` .82, `ribbon` 1.01, `mix` .88 (1.22 in round 1: these runs vary ±30%). The linger variants cost 13–16× at
13.6 s and 32–41× at 16 s, when the volume fills half the frame: 21–27 ms per display pass at 1200x520. I predicted
20–40×, and that holds. At 2400x1040 that is about 0.1 s a frame, which is fine offline but needs a cheaper march
(fewer steps, or half resolution) for live playback.
