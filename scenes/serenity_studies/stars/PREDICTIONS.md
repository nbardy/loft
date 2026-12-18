# Stars study: theory and predictions

Written after a first exploratory render of every variant (to place the
composition), before the measured round. Scored at the bottom.

## What is wrong with the original, in its formula

`lsStars` draws at most one star per lattice cell, at `.19 + .62 * rnd` inside
the cell, with brightness `(.08 + .92 * peak^3)` where `peak = 1 - rnd.z/chance` is
uniform. So:

1. **No bright tail.** Brightness is bounded by the layer weight (.60, .28, .24·tint).
   The distribution `P(F > f) = 1 - f^(1/3)` has a hard ceiling, so the brightest
   stars in any frame are all the same brightness: measured top-five fluxes at
   16.5 s are .487, .468, .439, .432, .426 (top1/top5 = 1.14). A real sky follows
   `N(>F) ~ F^-alpha` with alpha 1 to 1.5, so the brightest of five is ~3.6x the fifth.
2. **Even spacing.** The padded jitter (.19 to .81) keeps every star at least .38
   cell from its neighbours on one lattice, so the bright layer reads as a sprinkle.
3. **No structure at frame scale.** The gas is five octaves of value noise through
   `smoothstep(.32,.81)`, about .004 to .013 in radiance; at 40 px blocks the
   relative standard deviation is .26 and nothing in it is placed for this camera.
   The film's develop curve is ~.21c + 18c^2 near black, so this range lands on
   sRGB codes 10 to 20: a dim mottle.

## What is special about this shot

The camera holds from 14.5 to 18 s with a 2.2 degree pan (about 13 px/s at 1200
wide, a quarter pixel per 48 fps frame). The ship flies along +z and winks out at
pixel (880, 96) at 14.3 s; its jet is a straight line from there to the lower-left
corner. In world terms the vanishing point is `VANISH = (.019, -.005, 1)` and the
jet lies on the great circle with pole `(.2765, .961, 0)`. The display fades from
16.77 s, so the sky is fully seen for about 2 s.

Composition (mine): structure goes on the jet's great circle and on a focus just
below-left of the vanishing point, (850, 160) at 16.5 s, near the upper-right third.
That focus is past the right edge at 7.0 and 13.1 s, so a focal object cannot
compete with the ship there; only the band itself crosses those frames.

## The shared star model (inherited and mine)

Inherited: the footprint-conserving disc of `lsStars` (each star integrates to
its flux whatever the pixel footprint), latitude-scaled occupancy, the hash.
Mine: a Pareto flux law per layer (alpha 1.25, ~3.2x per magnitude), stars anywhere
in their cell with a 2x2 neighbourhood instead of padding, sigma at least .53 px,
blackbody tints with a hot/cool mix, density fields evaluated per pixel that
cluster the faint populations, and dust that extinguishes and reddens only the
distant layers (the bright layers are near and lie in front of it).

## Predictions

| Quantity | Original | Variants |
|---|---|---|
| top1/top5 flux at 16.5 s | 1.14 | 2 to 4 |
| top/median flux | 44 | > 200 |
| 40 px block structure (std/mean) | .26 | > .6 for band, nursery, rift; < .3 for deep |
| Clark-Evans ratio (1 = Poisson) | .94 | .9 to 1.1; below 1 where a density field is strong |
| star flux step between 48 fps frames, p95 | a few % | no worse than the original |
| summed star flux step, rms | < 1% | < 1% |
| sky pass cost at 1200x520 | x | 2x to 4x of x, still < 5% of the frame |
| stars surviving SVT-AV1 CRF 42 (decoded/lossless) | .4 to .6 | .4 to .6 |

Flicker reasoning: a Gaussian of sigma s pixels sampled on the pixel grid has a
summed-flux ripple of about `2 exp(-2 pi^2 s^2)` per axis as it moves: 1.5% at
.53 px, 0.04% at .8 px. Both the original (`fp` term) and the variants sit near
.5 px at 1200 wide and 2400 wide, so the ripple is ~1 to 2% in both.

## Score

Measured on lossless 1200x520 frames at 16.5 s (stats), 15.0 to 16.0 s at 48 fps
(flicker, stars matched frame to frame), and the same second through SVT-AV1 CRF 42.
The GPU was shared with three other study workers throughout, so the timings are
medians of three runs under contention; compare them only with each other.

| Quantity | Predicted | Original | band | cluster | veil | deep | nursery | rift | Verdict |
|---|---|---|---|---|---|---|---|---|---|
| top1/top5 flux | 1.14; variants 2 to 4 | 1.14 | 2.30 | 2.37 | 1.93 | 2.29 | 1.72 | 2.32 | hit for 5 of 7; veil and nursery fall just under 2, because L0 is capped at 19 and has only 1 to 3 stars in frame |
| top/median flux | > 200 | 44 | 283 | 239 | 226 | 470 | 290 | 304 | hit |
| 40 px structure | > .6 band/nursery/rift; < .3 deep | .26 | 1.55 | .53 | 1.42 | .24 | 2.68 | .88 | hit |
| Clark-Evans | .9 to 1.1, below 1 where clustered | .94 | 1.04 | 1.04 | .94 | 1.11 | .99 | 1.02 | half: in range, but the density fields do not pull detected stars below 1; deep is slightly even |
| star step p95, 1200 | no worse than original | .189 | .186 | .213 | .138 | | | | hit for band and veil, cluster 13% worse |
| star step median, 1200 / 2400 | | .035 / .034 | .025 / .018 | .020 / .012 | .026 / | | | | variants steadier |
| summed flux step rms, 1200 / 2400 | < 1% | .11% / .08% | .08% / .05% | .29% / .09% | .08% / | | | | hit; cluster's dense 4 px cells clip a little at 1200 |
| sky pass, one exposure | 2x to 4x, < 5% of frame | .375 ms | 2.85 ms (7.6x) | 1.64 ms (4.4x) | 2.35 ms (6.3x) | | | | **miss**: ~40 noise lookups and 16 star cells a pixel |
| whole frame | | 9.97 ms | 12.58 ms | 10.79 ms | 11.55 ms | | | | band costs +26% at 1200x520 |
| AV1 survival (stars found after / before) | .4 to .6 for all | .14 | .45 | .39 | .53 | | | | **miss for the original**: its stars are too faint and small to survive at all |

The star step p95 (~19% for both) is dominated by aperture photometry on 5x5
pixels with a 9 px median background and the develop dither, not by the stars;
it is a relative measure only. Pops (bright stars without a partner within 1 px
next frame) are 4% original, 7% band, 6% cluster, 17% veil; in veil most are
filament texture detected as peaks.

AV1 by flux (fraction surviving): stars above .05 survive 64 to 78% in the
variants and 25 to 31% in the original; stars below .02 almost all vanish in
both. In band the faint grain survives in some 64 px superblocks and not their
neighbours, which shows as faint rectangles in the upper left of the clip. That is
an encoder decision at CRF 42; a lower CRF for the delivered film, or dropping the
grain layer (`distant`'s second population) where the band is thin, would remove it.

## Round 2: reveal2 and reveal2-bold (written before their first render)

Timeline. The film's fade is `min(1, (18 - t)/1.23)` through a smoothstep in
fitted-display.wgsl, so it begins at **16.77 s** (0.90 at 17.0 s, 0.38 at 17.5 s).
reveal2 returns `skyOriginal` before 13.2 s, mixes original and new sky over
13.2 to 14.6 s (under the jet: at 13.6 and 14.0 s the plume covers the lower-left
half), and adapts from 14.2 to 15.8 s. Full sky holds for ~1 s before the fade.

| Quantity | band (round 1) | reveal2 predicted | reveal2-bold predicted |
|---|---|---|---|
| RGBA hash at 7.0, 10.25, 13.1 s | differs | identical to variant 0 | identical to variant 0 |
| sky pass at 7.0 s vs original | | 1.00 to 1.05x | same |
| sky pass at 16.5 s vs original (.375 ms) | 7.6x | ~3.5x (1.3 ms): ~22 noise lookups and 14 star cells inside the band, 3 and 6 outside | same as reveal2 within 5% |
| stars detected at 16.5 s, 1200x520 | 6456 | ~9000 | ~13000 |
| 40 px structure | 1.55 | ~1.8 | ~2.3 |
| mean luminance, left half of frame | 1x | >= 1.3x band | >= 2x band |
| AV1 CRF 42 survival, all detected stars | .45 | >= .5, and no block patches in the dark upper left | >= .5 |
| star step median / summed rms, 15.8-16.74 s | | <= original's | <= original's |
| CRF 42 / CRF 30 clip size | ~50 KB | ~60 KB / ~200 KB | ~70 KB / ~250 KB |

### Round 2 score

Final code (after one cost/flicker pass: grain at 1300 cells instead of 1800,
single-octave detail, filaments only where the band is thick). The GPU was
shared with three other workers; sky pass = (257 draws - 1 draw)/256, median of 3.

| Quantity | Predicted | original | reveal2 | reveal2-bold | Verdict |
|---|---|---|---|---|---|
| RGBA hash at 7.0, 10.25, 13.1 s | identical | | identical | identical | hit |
| sky pass at 7.0 s | 1.00 to 1.05x | .515 ms | .359 ms | .373 ms | the code path is the original's by construction; the instrument's noise (+-30% here, frames are ~265 ms) cannot resolve 5% |
| sky pass at 16.5 s | ~3.5x (1.3 ms) | .401 ms | 1.84 ms (4.6x) | 1.88 ms (4.7x) | **miss**, over the 4x target; first cut was 2.53 ms |
| whole frame at 16.5 s | | 10.15 ms | 10.16 ms | 11.12 ms | |
| stars detected at 16.5 s | ~9000 / ~13000 | 1189 | 8738 | 9856 | reveal2 hit, bold low (more stars sit in the dust) |
| 40 px structure | ~1.8 / ~2.3 | .26 | 1.10 | 1.32 | **miss**: lower than band's 1.55; the glow now spreads down the whole diagonal, so the frame is more even |
| left-half mean luminance vs band (.00347) | >= 1.3x / >= 2x | | 1.28x | 1.59x | near miss / miss |
| AV1 survival | >= .5 | .09 | .64 | .72 | hit; no block patches seen in the upper left |
| star step median, 1200 / 2400 | <= original | .033 / .034 | .026 / .015 | .026 / .015 | hit |
| star step p95, 1200 / 2400 | <= original | .181 / .235 | .265 / .198 | .259 / .198 | **miss at 1200**, hit at 2400 |
| summed flux step rms, 1200 / 2400 | <= original | .08% / .07% | .17% / .12% | .16% / .08% | **miss**; all under .2%. The sum includes nebula texture in the residual, which now moves under the fixed dither |
| CRF 42 / CRF 30 clip | ~60 / ~200 KB | 33 KB | 80 / 222 KB | 96 / 222 KB | close |

## Round 3: continuum dust (written before the first round 3 render)

The owner: reveal and reveal2 are nice, but there is a little too much dust, and the dust that reads well at
thumbnail size is a simple pattern at full size. Use reference photographs and the Continuum Materials idea for
multi-scale handling.

### What the reference photographs show that reveal2 lacks

From `out/serenity-studies/stars-round3/reference/` (ESO Milky Way panorama, M101, Pipe Nebula, Pillars, Barnard 68,
Lupus 3, Rho Ophiuchi; the Sombrero file turned out to be a multiwavelength composite and is useful only for the lane's
silhouette):

1. **Lanes follow the structure and are long.** In the Milky Way the rift runs along the band, a little off its
   midline, broken into clouds that let star clouds through; in M101 the lanes trace the arms and are thin against them.
   reveal2's ridged noise makes a net of veins that branch in every direction, densest at the core.
2. **Feathers.** M101's lanes throw off thin spurs at a large angle every arm-width or so; the Milky Way's rift edges are
   ragged at every scale. Ours have one scale of soft edge.
3. **Edges differ by side.** Lanes are crisp where they cross a bright star cloud and fade gradually where they leave it
   (the Pipe's clouds thin out over a long distance on one side). reveal2's edges are all the same Gaussian softness.
4. **Self-similar edges.** Zooming into the Pipe or the Milky Way rift, each crop shows smaller wiggles and tongues on the
   edge; the cloud boundary is fractal (measured perimeter-area dimension about 1.4). reveal2 at 4x is a smooth blur.
5. **Small dark globules**, often comet-shaped, near the lanes (Pipe, Lupus 3, Barnard 68), and **bright rims** on the side
   facing the light (Pillars).
6. **Reddening at thin edges** and **stars showing through thin dust** (Barnard 68's edge, Lupus 3): the star density falls
   gradually into the cloud and the surviving stars turn red. reveal2 has the reddening but only on its one soft scale.
7. **The core is not veined.** Near the bulge one smooth rift crosses it (Milky Way centre, Sombrero), not a web.

### What carries over from Continuum Materials, and what does not

Carries over (inherited): the causal order (macro always live, each finer scale placed by the one above it); the
footprint gate (a scale is drawn only when its cells span about two pixels); folding unresolved detail into the
quantity that filters linearly; anchored features (everything is a function of sky direction, so a lane edge stays put
from 1x to 15x).

Does not: the baked moment pyramid and its tables (a sky function has no texture bank, and the field is analytic),
slope moments, roughness and BRDF lobes (dust has no surface). The stdlib module is not included.

Mine, the dust version of the fold: an edge is a Gaussian CDF of signed distance, `Phi(d/w)`. Displacing it by noise of
variance s^2 averages to `Phi(d/sqrt(w^2 + s^2))`. So an unresolved displacement octave becomes edge width, exactly as
unresolved slope variance becomes roughness, and because the lane's opacity is linear in that cover, its mean is
conserved. Streaks are odd functions of value noise (symmetric about .5), so their mean is exactly zero and they can be
gated off with no change of brightness. Globules are drawn when resolved and replaced by their analytic mean per cell
(`occ * 3 pi E[s^2] / C^2`) otherwise. The rim on the sharp edge is normalised by edge width, so its integral is fixed.

Cost gate: displacement octaves stop when the next one is unresolved, and also as soon as no lane edge lies within the
displacement the remaining octaves could add (the causal skip): most of the band is either inside or outside a lane.
Streaks are evaluated only where a lane covers the pixel, globules only near edges and only for resolved sizes.

### Variants

| name | amount | character |
|---|---|---|
| lanes-small | small cut | feathered: main rift + two side lanes, tongues across the lane leaning 27 degrees, streaks, globules |
| lanes-bold | bold cut | feathered, thinner side lanes, more breaks |
| lanes-least | least | main rift only, broken |
| threads | bold cut | edges split into strands along the lane (displacement varies fast across it), strong parallel streaks |
| chimneys | bold cut | one strong rift, wisps at right angles to it |

### Predictions

| Quantity | reveal2 | lanes-small | lanes-bold | lanes-least | threads | chimneys |
|---|---|---|---|---|---|---|
| dust mean opacity vs reveal2 (probe, frame) | 1 | .65 to .8 | .35 to .5 | .15 to .3 | .35 to .55 | .3 to .5 |
| zoom window mean vs 1x, picture, worst of 2.5/6/15x | | within 5% | within 5% | within 5% | within 5% | within 5% |
| the same, dust alone | | within 2% | within 2% | within 2% | within 2% | within 2% |
| fine detail of the dust at 15x / at 1x | < .1 (smooth when magnified) | .4 to 2 (new structure at each step) | same | same | same | same |
| pixels at 7.0, 10.25, 13.1 s = original | yes | yes | yes | yes | yes | yes |
| stars detected at 16.5 s (reveal2 8738) | 8738 | >= 8738 | more | more | more | more |
| star step p95, 1200 / 2400 (reveal2 .265 / .198) | | <= reveal2 | | | | |
| summed flux step rms, 1200 / 2400 (reveal2 .17% / .12%) | | <= reveal2 | | | | |
| sky pass vs original | 4.6x | 3.5x to 4.2x: the new dust costs about half of reveal2's 26 hash evaluations per band pixel | | | | |

Variant 0 still matches fitted-native to the pixel (the zoom and probe are off when Lens row 11's y is 0).

### Round 3 score

One retune happened after the first render, before any measurement round: the first amounts gave mean dust opacity
.06 / .035 / .024 (.18x, .11x, .07x of reveal2), far below the predicted bands, so lane widths, depths and the
cloud floor were raised and the comb-like across-lane tongues (across .4) made rounder (.8). The table scores the
retuned code. Shared GPU throughout; costs are rough, medians of three, and comparable only with each other.

| Quantity | Predicted | reveal2 | lanes-small | lanes-bold | lanes-least | threads | chimneys | Verdict |
|---|---|---|---|---|---|---|---|---|
| dust mean opacity (probe) | | .330 | .223 | .162 | .074 | .153 | .163 | |
| vs reveal2 | .65-.8 / .35-.5 / .15-.3 / .35-.55 / .3-.5 | 1 | .68 | .49 | .22 | .46 | .49 | hit for all five (after the retune) |
| zoom window mean, picture, worst of 2.5/6/15x | within 5% | .3% | 1.2% | 1.0% | .5% | .4% | .9% | hit |
| the same, dust alone | within 2% | .5% | 2.3% | 2.3% | .7% | 1.5% | 1.4% | hit for three, **near miss** for lanes-small and lanes-bold at 15x (+2.3%): the comet globules' mean ignores the cell window that fades their tails |
| fine detail of the dust, 15x / 1x | reveal2 < .1, new .4 to 2 | .40 | 2.95 | 2.40 | 1.93 | 2.09 | 2.32 | new: more structure than predicted at every step (miss high, the good direction); reveal2 does lose detail as it is magnified (.032 to .013) but not as fast as predicted |
| pixels at 7.0, 10.25, 13.1 s = variant 0 | identical | | yes | yes | yes | yes | yes | hit |
| stars detected at 16.5 s | >= 8738 | 8738 | 9177 | 10215 | 11566 | 10402 | 10271 | hit |
| star step p95, 1200 / 2400 | <= .265 / .198 | .265 / .198 | .289 / .205 | .311 / .216 | .343 / .224 | .309 / .217 | .312 / .219 | **miss**; see below |
| summed flux step rms, 1200 / 2400 | <= .17% / .12% | .17% / .12% | .19% / .11% | .17% / .10% | .15% / .09% | .17% / .10% | .18% / .10% | equal within .02%; hit at 2400 |
| sky pass at 16.5 s (original .409 ms) | 3.5x to 4.2x | 1.81 (4.4x) | 1.83 (4.5x) | 1.78 (4.4x) | 1.55 (3.8x) | 1.71 (4.2x) | 1.81 (4.4x) | **miss** except least and threads: the new dust is no cheaper than reveal2's in practice |

The star step p95 rises in the order of *less* dust (reveal2 .265, small .289, bold .311, least .343): fewer stars are
hidden, so more faint ones enter the measurement, and faint stars have the noisiest 5x5 photometry. A test render of
lanes-small with every fine-scale gate tightened by ~1.6x (octaves and streaks only from ~3 px cells, globules from
sigma 1.5 px, edge prefilter doubled) gave .293 against .289, so the new fine scale is not what moves it, and the
summed flux, which would show a shimmering field, is as steady as reveal2's. No twinkle or crawl is visible in the
clips. Still, by the agreed metric this is worse than reveal2 at 1200 wide.

Variant 0 does not match fitted-native to the pixel: at 16.5 s 9 of 624,000 pixels differ by one 8-bit code (3 at
7.0 s, 1 at 13.1 s). Bisection: round 1's sky.wgsl matches exactly; round 2's committed sky.wgsl (c4ffea26) already
differs the same way; this round's file with the variant switch made unreachable matches again. So the Metal compiler
rounds `skyOriginal` differently once the shader holds the larger reachable code; the original's maths is unchanged.
The new variants' pre-launch frames are identical to variant 0 through the fork.
