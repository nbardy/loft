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

# Round 3: theory and predictions (written before the first round 3 render)

The owner: "Knotwarp is nice it just needs a little more volume, original has more volume especially in the centre
cone. Also the [linger variants] are kinda trash and they introduce a weird straight line artifact in the bottom left
of the trail that seems to just appear and not line up with thrust positions".

## A. Where knotwarp's volume went, by formula

Against the original (which is `jetShade` with cool = 1, soot = 0, flux 1), knotwarp (`jetMixer`, warp 1, knots 1)
loses volume in five places:

1. **Flux between knots.** life × (0.55 + 1.25 pulse). `jetPulse` is a sin⁴ spike at 7 Hz, one pulse in three misfires,
   and its mean is about 0.13. So the mean flux is about 0.71 of the original, and 0.55 in the gaps. This is the dark gap.
2. **Heat between knots.** cool × (0.5 + 0.8 pulse). The white core term is (0.4 + 0.6 cool) and the body (0.7 + 0.3 cool),
   so in a gap the core is about 0.7 and the body about 0.85 of the original, on top of (1).
3. **Radius between knots.** R × (0.86 + …): the gaps are 14% narrower, so the cone pinches between knots.
4. **The warp moves the core off the axis.** Even at the core the lateral warp displaces the body by about a third of its
   amplitude, so the hot cone (exp(−9.8 radial²), only about 0.3 radius wide) is split into thin folded strands instead
   of one bright cone on the axis.
5. **Soot** takes up to 45% off gas older than 0.7 s, the part near the camera.

Together, in a gap the centre is at about 0.55 × 0.7 ≈ 0.4 of the original and the body at about 0.45. That is "a narrow
spine with bright lumps".

The fix, as one knob `fill` (0 = knotwarp, 1 = the original's volume): the gap flux, heat and radius return toward the
original by (1 − fill); the hot cone and half the body use the unwarped lateral coordinate (the centre cone back on the
axis under the folds); the core is up to 22% wider; soot falls by (1 − fill). Knots keep their +1.25 pulse boost and the
silhouette keeps the full warp.

Instrument (`volume.py`): the recovered gas across the trail at every resolved hull distance, as ratios to the original
at 13.35, 13.6 and 14.0 s. Width is the RMS spread, brightness is the integral across the section, centre is the gas
within 0.3 radii of the axis.

| variant | fill | width | brightness | centre | at a glance |
|---|---|---|---|---|---|
| knotwarp | 0 | 1.0–1.1 | 0.6–0.75 | 0.4–0.6 | thin spine, bright lumps, dark gaps |
| kw-core | .35 | ≈ 1.05 | 0.75–0.85 | 0.65–0.8 | a visible cone under the knots |
| kw-full | .7 | ≈ 1.1 | 0.9–1.0 | 0.85–1.0 | full cone, knots and folds still plain |
| kw-fullest | 1 | 1.1–1.2 | 1.0–1.15 | 0.95–1.15 | as full as the original with knots on top |

## B. The straight line, and one more attempt

**The line (found before this round's renders, from round 2's `linger-long` clip, frames 11–15 = 13.36–13.53 s):** the
beam always reaches `travel + 4.08` hull behind the nozzle, about 4 hull past the ignition point toward the camera. With
the drift that dies away, `jetBirthW` clamps every parcel behind the launch point to te = 12.96. So that stretch has one
age, one label, one pulse and one radius: a uniform cylinder with straight edges and streaks along the axis. It showed
only while that clamped age was inside the hand-off fade (0.3–0.66 s), that is from 13.26 to 13.62 s. It is not a march
bound or the `jetUntil` switch.

**Attempt `stay` (no volume).** The kw-full jet itself stays. Its gas keeps a world label (where it was one second of
drift ago), the drift dies in 0.5 s, and the flux it was laid with is kept: the engine winds down by emission time,
13.72–14.57 s, the same window as the film's intensity. The film's screen-fraction fade goes. With age the radius swells
by up to 0.55 hull, gas between knots thins to 0.12 while knots swell, so the knots separate into puffs. Heat goes with
exp(−(a − 0.5)/0.8) to smoke lit across the axis by the sun's side, and it fades over 2.5 s. The launch end is a round
cap (radius and flux fall off together), so the clamp makes no cylinder.

Prediction: puffs of the flame's own texture strung along the old trail from 14.5 s, cooling from orange to gray
by about 15.5 s and mostly gone by 17.5 s. Coverage (≥ 3/255) is about 25% at 15 s, 15% at 16.2 s and under 5% at
17.1 s. No straight edge anywhere in 12.9–18 s. The silhouette of a tube seen in perspective is a pair of nearly
straight lines toward the vanishing point, so the swelling and puffs must break it; that is the risk. Cost about
equal to knotwarp (no volume).

## Round 3 score

Volume against the original (`volume.json`; width / brightness / centre, 1.00 = the original):

| variant | 13.35 s | 13.6 s | 14.0 s | prediction (width / brightness / centre) |
|---|---|---|---|---|
| knotwarp | 1.07 / .85 / .75 | .90 / .58 / .56 | 1.06 / .57 / .48 | 1.0–1.1 ✓ / .6–.75 ✓ (13.35 is higher) / .4–.6 ✓ |
| kw-core | 1.10 / 1.15 / .94 | .95 / .83 / .78 | 1.08 / .84 / .70 | ≈1.05 ✓ / .75–.85 ✓ (13.35 over) / .65–.8 ✓ (13.35 over) |
| kw-full | 1.17 / 1.48 / 1.11 | 1.00 / 1.13 / .99 | 1.12 / 1.20 / .97 | ≈1.1 ✓ / .9–1.0 ✗ over / .85–1.0 ✓ |
| kw-fullest | 1.24 / 1.79 / 1.23 | 1.06 / 1.42 / 1.14 | 1.17 / 1.55 / 1.17 | 1.1–1.2 ✓ / 1.0–1.15 ✗ over / .95–1.15 ✓ (13.35 over) |

The diagnosis holds: knotwarp's centre is at half the original's by 14 s (.48), and the gaps are the cause. The fill
restores it in proportion. I underestimated the total brightness of the fuller two: once the gaps are back at the
original's level, the knots' +1.25 pulse boost sits on top, so kw-full is 1.1–1.5× the original and kw-fullest
1.4–1.8×. The centre cone is matched at fill .7 (kw-full: .97–1.11).

Regularity: restoring the gaps evens the edge again (burst .49 → .40 → .32 → .26, original .13). Knots and folds stay
visible, and autocorrelation rises slightly (.17 → .24) as the knots grow more regular against a fuller body.

B: the predicted risk happened. `stay` fails near the camera, so I stopped and rendered no clip (see NOTES).

# Final round: theory and predictions (written before the first final-round render)

The owner: "on the trails I really like original and it starts out straight and nice and physical, but the way the
waves warp stuff in the others looks is nice, especially kw-full and kw-fullest, but we'd like to start a little
straight then go to that. Merge the best of both and finalize".

## The measured curve (grow.py on round 3's frames; edge = RMS edge displacement in hull, mod = RMS brightness modulation)

At 13.35 s, where the nozzle is resolved:

| d from nozzle | age | original edge / mod | kw-full edge / mod | kw-fullest edge / mod |
|---|---|---|---|---|
| 0.5–1 hull | 0.05 s | .087 / .09 | .056 / .29 | .059 / .23 |
| 1–2 hull | 0.12 s | .036 / .06 | .064 / .33 | .043 / .25 |
| 2–4 hull | 0.34 s | .050 / .05 | .114 / .26 | .125 / .21 |
| 4–8 hull | 1.2 s | .075 / .05 | .291 / .23 | .267 / .20 |

At 13.6 s (0–16 hull, ages up to 0.8 s) the same pattern holds: kw-full's edge rises to .17 and its modulation to .36
at 8–16 hull, against .13 and .11 for the original. (The 0–0.5 hull bin includes the nozzle glow and the hull, and I
ignore it.) In words: the original is straight and even everywhere. kw-full has its knots, the brightness modulation,
at 4–5× the original from the first hull, and its waves, the edge displacement, grow past about 0.3 s of age, to 3–4×
by 1.2 s.

## The reading I built

The straight part is the young gas, at every moment. The clock is the parcel's age, and it never runs before the main
engine fires: a_eff = min(age, t − 12.96). This one rule also makes the first instants of the launch (13.0 to about
13.2 s) exactly the original, because no gas is old enough to have changed. Without the clamp, the pre-launch pilot
gas by the camera would count as over a second old and start in kw-full at 13.0 s.

Each variant is `jetOnset(w0, w1, g0, g1, tau)`. The light is (1 − w)·original + w·kw-full(g):

- w(a_eff) = smoothstep(w0, w1, a_eff) hands the body over from the original to kw-full's volume (fill .7).
- g(a_eff) scales kw-full's warp and knots, growing from 0 (small ripples) to 1. It is a smoothstep, or with tau > 0 a
  logistic 1/(1 + e^{−(a − g0)/tau}).
- Where w = 0 the original is returned untouched.

kw-fullest's brightness is not used: it measured 1.4–1.8× the original (round 3), which blows out.

| variant | w (body) | g (waves and knots) | straight section |
|---|---|---|---|
| onset-short | .06 → .18 s | .10 → .35 s | about 1–2 hull at 13.35 s: the original's own near-field before its edge settles |
| onset-long | .25 → .50 s | .35 → .90 s | about 3–6 hull at 13.35 s, and most of the frame at 14 s |
| onset-growth | .20 → .40 s | logistic, centre .30 s, e-fold .07 s | ripples grow e-fold every 0.07 s from 1% at birth, and saturate at about .45 s |

The rule for `onset-growth` is mine, from shear-layer (Kelvin–Helmholtz) growth: an instability grows exponentially in
time, at a rate set by the shear over the layer's thickness. The layer thickens as the gas ages (R grows about 0.3 hull
per second), so the growth saturates. That gives a logistic. Its centre, 0.3 s, is where kw-full's own edge was measured
to start growing.

Predictions:

- In each variant, the mean edge and modulation below w0 equal the original's (identical pixels where w = 0) and above
  g1 equal kw-full's.
- At 13.35 s, `onset-short`'s modulation passes 2× the original's by 1–2 hull, `onset-growth`'s by 2–4 hull, and
  `onset-long`'s only at 4–8 hull.
- Launch frames 12.9–13.15 s are pixel-identical to the original in all three. `onset-long` stays identical to
  13.2 s.
- Regularity (13.1–14.0 s pooled): between the original's and kw-full's: acf .12–.2, burst .2–.3.
- Volume: the centre is .95–1.1 and the brightness 1.0–1.3 of the original.
- Cost: where the two overlap both shaders run, so 1.3–1.8× the original's jet share, and at most kw-full's elsewhere.
- No seam: the hand-over is a crossfade in age, which is continuous along the trail and in time. The risk is a doubled
  texture inside the overlap band, read as ghosting.

## Final round score

Growth at 13.35 s (edge in hull / modulation; the original is .036–.087 / .05–.09 throughout):

| d (age) | onset-short | onset-long | onset-growth (= final) | kw-full |
|---|---|---|---|---|
| 0.5–1 h (.05 s) | .086 / .09 | .087 / .09 | .087 / .09 | .056 / .29 |
| 1–2 h (.12 s) | .056 / .05 | .036 / .06 | .036 / .06 | .064 / .33 |
| 2–4 h (.34 s) | .120 / .20 | .056 / .06 | .136 / .16 | .114 / .26 |
| 4–8 h (1.2 s) | .291 / .23 | .196 / .08 | .309 / .25 | .291 / .23 |

Predicted onsets: modulation past 2× the original by 1–2 h (short), 2–4 h (growth), 4–8 h (long). Short reaches 4× at
2–4 h, not 1–2 h ✗ (at 0.12 s its knots are still at 2% amplitude; the body hand-over alone does not modulate). Growth
reaches 2.7× at 2–4 h ✓. Long's modulation stays below 2× even at 4–8 h (.08) ✗: its knots are at about 0.9 amplitude
only past 0.9 s. Its edge reaches 2.6× there, so the waves arrive but the knots barely do.

Launch, frame by frame against the original (12.9–13.28 s): long is pixel-identical through 13.194 s (predicted 13.2 ✓)
and growth through 13.152 s (predicted 13.15 ✓). Short differs from 13.152 s on (predicted identical to 13.15 ✗: its
hand-over starts at 0.06 s of age, so at 13.15 s the oldest launch gas, 0.19 s, has already changed).

Regularity (pooled 13.1–14.0 s; predicted acf .12–.2, burst .2–.3): short acf .21 / burst .33 ✗ (it is kw-full), long
.12 / .19 ✓/✗, growth .15 / .20 ✓ ✓.

Volume (width / brightness / centre against the original; predicted centre .95–1.1, brightness 1.0–1.3):

| variant | 13.35 s | 13.6 s | 14.0 s |
|---|---|---|---|
| onset-short | 1.03 / 1.29 / 1.04 | 1.00 / 1.17 / 1.05 | 1.12 / 1.20 / .97 |
| onset-long | 1.00 / 1.10 / 1.02 | 1.00 / 1.05 / 1.02 | 1.13 / 1.29 / 1.08 |
| onset-growth = final | 1.00 / 1.26 / 1.04 | 1.00 / 1.09 / 1.02 | 1.12 / 1.23 / .99 |

All ✓. No seam or pop: the final clip's frame-to-frame profile follows the original's (the largest step is at 13.36 s
in both, from the launch shock and camera; there is no extra spike in the hand-over).

Cost: not measured. The timing batch was cancelled when the owner asked to stop. By construction, `final` runs both
the original and kw-full only for gas aged 0.2–0.4 s, the original alone for younger gas, and kw-full alone for older
gas. Round 3 timed kw-full's family at about 0.8× the original's jet share on the shared GPU, so I expect about 1.0–1.3×
the original. That estimate is unchecked.
