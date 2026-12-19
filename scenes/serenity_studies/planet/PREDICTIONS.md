# Planet study: theory and predictions

The predictions below were written after the variant-0 match render and one look at a
first 10.25 s sheet, before any measurement. That order is noted honestly; it is not a
blind prediction for the first sheet.

## What the shot is

The geometry (worked from `fitted-lens.js`, `out/serenity-study-planet` scripts):

- The planet is fixed in the world, and the camera is one unit from its centre; its radius is .83 (half angle 56°).
  Only the camera moves. "The planet turns" is the camera sliding over a fixed globe.
- **The whole visible disc is in daylight.** n·sun is .78–.92 at 7 s and .64–.83 at
  10.25 s. The sun is behind the camera. There is no terminator and no night side on
  screen at any time from 4 to 13 s. Night-side lightning, airglow on a dark limb and a terminator
  colour shift **cannot be seen in this shot** without moving the sun, so I did not build
  them. The city lights are an authored day-side effect, and I keep them.
- `day = .18+.82*smoothstep(-.36,.64,n·sun)` saturates at 1 over the entire disc. In the
  original the globe has **no shading at all**: the only variation comes from the cloud value.
  Lambert shading alone would vary brightness by ±12% across the disc at 10.25 s.
- The specular point (the half vector along n) is on screen at 8.5–12 s. At 10.25 s it
  falls at about (424,348) at 1200×520, **directly behind the engine cage**. A sea glint
  therefore sits under the hull, so it has to stay broad and dim.
- Footprint. One pixel at 1200×520 covers px ≈ .0005 globe radii at mid-disc at 10.25 s,
  .0019 at 7 s and .0037 at 5 s. A 2400 render halves those values. So 10.25 s can resolve a 1000-cycle
  scale, but 5 s cannot resolve more than about 130 cycles.

## What is wrong with the original, in terms of its formula

1. `ground = mix(dark, bright, cloud²)`. One scalar makes land, sea and cloud alike, so the globe has no second
   layer of information.
2. The cloud field is four value-noise taps at 23/54/23 (a y-stretch in world axes,
   unrelated to any wind), 62/146, 140/330 and 417 cycles. Its spectrum is a smooth
   blob with no organisation above one octave. Nothing is long, curled or cellular.
3. `cloudDetail` fades the 417-cycle tap by **limb distance**, not by footprint. At 5 s
   that tap's period is under one pixel over most of the disc (417 × .0037 ≈ 1.5 cycles
   per pixel), so the original should alias there. I predict the original's
   camera-compensated residual at 7 s is dominated by this tap and the district lights.
4. City lights come from an isotropic zone mask. They ignore land, coasts and any
   network.
5. The lights switch from district() to a constant at pitch .0016. The windows fade to
   zero there, but the constant does not, so a small step can pop.

## Variants and predictions

Each variant adds a separate physical layer. Every new scale passes through `psFade`,
which brings it to its mean before 0.35 cycles per pixel.

| # | name | layer | prediction |
|---|---|---|---|
| 1 | weather | synoptic fronts, decks and open cells at two heights, with parallax and shadow | Long, curved bands read at sheet size. Cloud shadows lie 3–8 px from their clouds at 10.25 s (h = .0025, tan i ≈ .9–1.2, px ≈ .0005). Mean luminance stays within ±10%. Residual at 10.25 s ≤ 1.3× the original, because parallax is real motion that the warp leaves uncompensated. |
| 2 | coasts | land/sea/shelf, thinner cloud, Cox-Munk glint | Coastlines are visible only in gaps between clouds. The glint is a soft lift of about +0.01 linear behind the cage at 10.25 s, invisible at sheet size. Mean luminance within ±8%. |
| 3 | cities | power-law metros, coast and river affinity, highways, glow through cloud | Lights cluster into a few bright knots with dark land between them, and fewer scattered specks. Total light energy falls (mean −3 to −8%). At 2400 the highways read as faint lines. |
| 4 | relief | ridged ranges lit along the sun azimuth, snow | Hardly visible. Sun elevation is 40–70°, so tan i is .4–1.2 and the shading is about ±10% on an already dark ground (.02). I expect this to be the weakest variant. |
| 5 | atmosphere | Lambert, aerial perspective, two layers above the limb | The disc darkens by about 10% toward the lower left and the limb side gets hazier, which gives depth. The two upper layers each carry about 3–5% of the line's energy and are visible only at 2400. |
| 6 | storms | a cyclone (vortex warp, eye, eyewall, bands) and towers with shadows | This is the boldest. The cyclone is a strong focal point left of the cage at 8.5–10.25 s and risks competing with the ship. |
| 7 | blend | cloud parallax and shadow, half-contrast coasts, city network, aerial perspective | Mean luminance within ±5%. Silhouette-band detail ≤ 1.1× the original. This is the intended pick. |

Ideas inherited: fBm and domain warping, Worley cells, Cox-Munk/Beckmann glint, Lambert
and Beer–Lambert aerial perspective, and the footprint fade (standard texture filtering).
Ideas specific to this shot: the day-saturated disc diagnosis (which rules out the
night-side layers), placing the cyclone and judging the glint from the specular-point
track, the parallax cloud shell as a free depth cue for a moving camera, and measuring
shimmer as a residual after warping by the known ground-point motion, rather than as a
raw frame difference.

## Score (after two rounds)

Measured at 10.25 s and 1200x520, as ratios to the original. "mean" is the mean linear luminance of
the planet outside the hull mask. "band" is the RMS of fine detail (Y minus a 9-pixel box blur) in
a 3–12 px ring outside the silhouette. r7 and r10 are camera-compensated frame-to-frame residuals:
frame k+1 is warped onto frame k through the ground point, using planet-only renders at 48 fps.

| variant | mean | band | r7 1200/2400 | r10 1200/2400 | planet-only GPU ms (orig 5.2) |
|---|---|---|---|---|---|
| weather | 1.04 | 1.20 | 0.91 / 0.95 | 1.06 / 1.07 | 8.0 |
| coasts | 0.96 | 1.14 | 1.07 / 1.11 | 1.07 / 1.07 | 7.0 |
| cities | 0.91 | 0.53 | 1.14 / 1.10 | 0.84 / 0.85 | 8.1 |
| relief | 1.02 | 1.00 | 0.98 / 0.98 | 0.99 / 1.00 | 9.5 |
| atmosphere | 1.02 | 0.95 | 0.90 / 0.89 | 0.94 / 0.95 | 5.7 |
| storms | 0.98 | 1.19 | 1.06 / 1.10 | 1.05 / 1.05 | 6.0 |
| blend | 1.10 | 0.83 | 0.99 / 0.97 | 0.89 / 0.91 | 11.8 |

- Weather. Bands read at sheet size: right. Mean within ±10%: right (+4%). Residual ≤ 1.3×:
  right (1.07). The shadow offset of 3–8 px was not measured separately, so I do not score it.
- Coasts. The glint is invisible at sheet size: right. Coasts show only between clouds: right.
  Mean −4%: right.
- Cities. Lights gather into knots with dark sea between them: right. My mean prediction of
  −3 to −8% was wrong. The first round gave −13%. After lighter coasts and a 1.3× gain it is −9%.
  The variant also removes most of the sparkle next to the hull (band 0.53), which I did not predict.
- Relief. The weakest, nearly invisible variant: right, even after the slope gain was raised 7×. Land
  covers little of the visible cap, and the sun is high.
- Atmosphere. Subtle depth with the limb layers visible only at 2400: right.
- Storms. The cyclone is the boldest change and competes: right. The first round's clear eye
  read as a black hole, which needed a floor.
- Blend. Mean within ±5% and band ≤ 1.1×: half right. The band is 0.83, but the mean is +10% after round two
  added the fronts at 60%. It sits at the edge of the tolerance.
- Original aliasing at 5–7 s. **Not confirmed as a visible problem.** r7 is higher than r10
  for every variant, including the original (1.77 against 1.32 grey levels), which agrees with a
  coarser footprint. But variants that fade their own scales did not reduce it much, so I cannot
  attribute it to the 417-cycle tap.
- Round one had a miss I did not predict. Open convective cells (3D Worley walls at 150 and then 260
  cycles) read as a dark honeycomb net, so I cut them. At this footprint a real open cell is
  only 1–2 px.

Overall, 9 of 13 scored statements were right or mostly right.

## Round 2: crisp, charted, final (written before their first render)

**Diagnosis of round 1.** Blend lifted the mean by 10%, smoothed the shadows and halved the
sparkle, so it read as haze. Weather's fronts are smooth fBm bands, with no texture above about 100
cycles. Coasts painted land olive.

**Crisp, the mechanism.** I keep the original coverage `c²` as the *local mean* and replace most of it
(70%) with a threshold of a high-frequency texture `u` that I rank-normalise to uniform:
`α = smoothstep(-.09,.09, c² − u)`. Since P(u < c²) = c², cells appear in clear air and holes in
thick cloud, all with sharp edges, without moving the mean. The texture runs from 70 to
about 2300 cycles. It is stretched east-west by 2.1× to make filaments and curled by a 31-cycle warp. Every octave passes
through `psFade`, and the rank map uses only the variance that survives the footprint, so
as px grows the threshold returns to `c²` exactly. Creases are noise zero-crossings 3.5 px wide at
2400×1040. Edge light is `1 + 1.2(α(n) − α(n + 1.5px·sun))`, which has zero mean. The ground shadow is
`α` sampled .002 sunward (6–16 px at 2400). This is inherited: thresholded noise and the zero-mean
directional difference used for bump lighting. Mine: preserving the mean by rank-normalising, and
fading the variance with the footprint.

**Charted.** This is crisp at 85% opacity over a coastline at sea level .455, chosen so that more land shows than
at .47. Land is teal-grey (.016,.028,.034). Lights use `psTown` (the original
district renderer) under a mask of land × (interior .12 + coast 1.3) × metro density, so they stop at
the sea. **Final** is crisp at 92% over the same coast at 75% contrast.

| quantity at 10.25 s | crisp | charted | final | target |
|---|---|---|---|---|
| mean luminance ratio | 0.98–1.03 (shadow −1.3%, creases −1%, threshold smoothing +3%) | 0.93–1.0 (thinner cloud, darker sea) | 0.95–1.01 | ±3% |
| 5th percentile ratio | 0.85–1.0 (shadows deepen the darkest ground) | 0.8–0.95 | 0.85–1.0 | ≤ 1 |
| HF 2–8 px at 2400, open planet | 1.6–2.5× | 1.5–2.2× | 1.6–2.4× | ≥ 1.5 |
| band next to hull | **1.3–1.6, fails** | 0.9–1.2 | 1.0–1.25 | ≤ 1.15 |
| motion residual 7/10 s, both sizes | 1.1–1.4: sharp edges leave bilinear-warp residue | similar | similar | ≤ 1.15 |

I expect two conflicts. First, HF ≥ 1.5 against band ≤ 1.15: the band is planet too, and the detail
is uniform across the globe. Second, sharp edges against the residual: the measure interpolates
frame k+1 bilinearly, so any edge of 1–2 px leaves a residue even when it does not crawl. If
both bind, I will show the trade and not mask around the ship.

### Round 2 score (final numbers at 10.25 s; r = camera-compensated residual)

| | mean | p5 | HF 2–8 px | band | r7 1200/2400 | r10 1200/2400 | planet-only ms (orig 6.3) |
|---|---|---|---|---|---|---|---|
| crisp | 0.99 | 0.93 | 1.45 | 1.73 | 1.37 / 1.51 | 1.42 / 1.43 | 10.5 |
| charted | 1.00 | 0.77 | 1.52 | 1.48 | 1.96 / 1.91 | 1.66 / 1.51 | 11.9 |
| final | 1.01 | 0.78 | 1.54 | 1.53 | 1.94 / 1.90 | 1.67 / 1.53 | 11.8 |

- Mean: right for crisp; wrong range for charted and final. The first try came in at 0.94, and I
  restored it with a 1.25–1.3× light gain. All three are now within ±1.5%.
- p5 ≤ 1: right for all three.
- HF: crisp's 1.6–2.5 was wrong (1.45). Charted and final reach 1.5 because the gathered lights add
  edges. The first threshold of value noise came out as flat camouflage patches and then as stair-stepped
  cube contours. It took two fixes: a coarse-only mean field, and quintic gradient noise with a measured
  std of .1909. The predicted creases looked like rivers and were cut.
- Band: crisp failing was right (1.73). I predicted charted and final would pass, and they fail
  (1.48–1.53). A world-fixed clear anticyclone under the hull was tried. At a radius that
  stays behind the hull it only moved the band from 1.48 to 1.36 and cost 5% of the mean, so it was cut.
- Residual: predicted 1.1–1.4, measured 1.4–1.96, a fail. The residual lies along cloud edges and
  coastlines as thin lines. Stepping through four 48 fps frames at 2× shows the cells hold their
  shapes, with no popping or speckle. That matches interpolation residue at sharp edges more than
  crawling, but I have not proven it. Charted and final are higher than crisp because their lights are
  1.25–1.3× brighter.
- The conflicts are real. Every target on detail (HF ≥ 1.5) fights the band (≤ 1.15) and the residual
  (≤ 1.15). Weather and blend sit at the other end (HF 0.84–1.10, band 0.83–1.20, residual ≤ 1.07).
  Nothing I built meets all three.

## Round 3: soft (written before its first render)

The crisp threshold gave every edge the same sharpness and every patch the same flat grey. Soft
keeps the original cloud `c²` as the body, with no threshold. A zero-mean modulation multiplies it:
`α = c²·(1 + 2.4·thin·(m − .5))`. Here `m` is three octaves (160, 330 and 680 cycles) of quintic gradient noise
stretched 2.1× east-west, and `thin = 1 − smoothstep(.1,.55,c²)`. So wisps and streaks are
strongest in thin cloud and at the fringes, which dissolve at different rates, while thick cores
keep the original. Cores get only a gentle sunward term, `1 + .5(c²(n) − c²(n + .004·sun))`, which has zero mean
and acts at a fixed scale, not per pixel. The ground shadow is `.35·c²` sampled .002 sunward, blurred by
construction because `c²` is smooth. Under it is charted's coast at 78% contrast. The land field is cut to six
octaves (to about 160 cycles), so no small isolated lakes or inlets form. Lights gather on the coast
(interior weight .05 instead of .12), so the top-left land is no longer an even star field.

| at 10.25 s | prediction | target |
|---|---|---|
| mean | 0.98–1.02 | ±3% |
| p5 | 0.85–0.97 | ≤ 1 |
| HF 2–8 px at 2400 | 1.2–1.35 (lights and coast about +.25, wisps about +.05) | 1.2–1.35 |
| band next to hull | 1.1–1.3 | ≤ 1.2 |
| residual 7/10 s, both sizes | 1.05–1.3: no cloud edges, but the coast edge and the lights at 1.25× stay | ≤ 1.2 |

The risk is the residual and band coming from the lights, since charted's gathered sparkle is brighter than the
original's. If it misses, the next lever is light gain against the sparkle budget.

Soft, round 1 (measured): mean 1.063, p5 0.81, HF 1.13, band 0.83, residual 1.62 / 1.46 at 7 s and
1.33 / 1.16 at 10 s. Band and p5 were right. Mean was high, HF low and residual high, all against the prediction.
The residual map at 7 s sits on the lit land: the packed lights carry the original
district renderer's own shimmer. Round 2 drops the light gain from 1.25 to .85 with flatter metros, raises
the wisp strength from 2.4 to 3.6 over a wider thin range, and doubles the gentle sunward term. Prediction: mean 1.00–1.03,
HF 1.15–1.25, band 0.8–0.95, residual 1.1–1.3 at 7 s.

Soft, round 2 (measured, the last round): mean 1.002 ✓, p5 0.81 ✓, band 0.70 ✓, residual 1.20 /
1.07 at 7 s and 1.04 / 0.98 at 10 s ✓ (just at the 1.2 limit), **HF 0.93 ✗** (target 1.2–1.35).
Mean, band and residual were right; HF was wrong. Taking the light gain down to fix the residual
also removed most of the high-frequency energy, because the lights, not the wisps, were carrying the
2–8 px band. The wisps add visible streaks inside thin cloud, but they sit at 160–680 cycles, which is mostly
coarser than 8 px at 2400. A small dark inlet beside the bay above the upper fin survives the six-octave
land; the bay itself is a large-scale feature of the land field. I stopped here, as asked.

## Round 4: toward the ISS photographs (written before the first render)

The owner sent three photographs from orbit (`earth-day`, a day limb with the sun in frame; `earth-night-a22`, a wide
night view; `earth-night-a09`, a closer view under a full moon) and asked for a planet that looks more like them. They had
said "Soft planet is good", so soft is the baseline. The photographs are a reference for structure and light only:
nothing is copied, and the land is noise, not a map.

### A correction to round 1: the film's light

Round 1 said "the sun is behind the camera". That is wrong. From the Lens table (sunDir, planet axis, camera
basis; script in this round's notes) the light on the visible ground from 5 to 12 s is:

| t | n·sun over the disc | phase angle (sun, ground, camera) | sun azimuth on screen |
|---|---|---|---|
| 7 s | .80 | 91° | 2° (from the right) |
| 8.5 s | .73–.91 | 89–108° | 48–54° |
| 10.25 s | .64–.83 | 87–111° | 51–76° (upper right) |
| 12 s | .67 | 104° | 67° |

The whole disc is in **full day**, with the sun 40–65° above the ground. It comes from the upper right and slightly
from beyond the planet. There is no terminator and no night anywhere in 4–13 s. This is nearly the geometry of
`earth-day`, whose sun also sits beyond the limb at the upper right. Two things follow. (1) The relief the day photograph
shows is physically present in this shot. At phase ~100° about half of every cumulus dome is in its own shade, and a
cloud at h = .002 casts a shadow .002/tan(elev) ≈ .0015–.0025 toward the lower left, which is 3–5 px at 1200 and 6–10 px
at 2400 at 10.25 s. Round 1 dismissed relief because of the wrong geometry. (2) City lights cannot be seen in this light.
The film draws them anyway, and it draws the disc at about 1/10 of the brightness a sunlit cloud would have next to the sunlit hull. Photometrically,
then, the film's planet is already a moonlit night, with sunlight on the ship: a "day-for-night". Soft keeps that, and so
do the variants that keep the lights.

### What the photographs have that soft lacks, by term

| # | in the photographs | soft now | term that has to change |
|---|---|---|---|
| 1 | Lights trace coasts and valley floors and join into a web; amber, with white-hot cores (a09, a22) | `psTown` = `district()` buildings, scattered evenly under a coast mask: a star field of specks, some blue-white | Replace `psTown` with a settlement field of lines (coast, valley, river, highway) lit by point lights; colour amber; brightness grows with metro density so the cores saturate |
| 2 | Lights bloom through thin cloud (a22) | light × (1 − .88a): cloud only dims | add a glow ∝ metro density × cover |
| 3 | Snow ranges: bright ridges cut by dark branching valleys (a09) | no relief (round 1's `relief` was shading, invisible) | an albedo term: snow on belts minus a dendritic valley net. Under a high sun this is albedo, not shading, so it shows |
| 4 | Cloud in regimes: broken cumulus fields beside smooth sheets and long fronts (day) | one isotropic field `c²` with wisps | split `a` by a coarse regime field: a mean-preserving cumulus threshold, soft's sheet, fronts |
| 5 | Cloud relief: lit tops, dark sides, cast shadows (day) | `lit = 1 + (c² − c²(n+.004 st))`, a 2–8 px gradient; a blurred shadow | a per-pixel sunward difference of the cumulus field, ×2.2; the shadow from the full cover at the sunward point |
| 6 | Ocean near black away from a broad soft glint (day); smooth dark sea (a09) | sea = .78·mix(PS_DARK) + .22·PS_DARK, about .008, with no glint | sea ×.6 or lower; a Cox-Munk lobe with s² = .05 |
| 7 | A razor-thin blue limb over a deeper blue haze (day) | line (1.68,1.91,1.98), nearly white; teal haze | haze and line colours toward blue |
| 8 | Airglow: a thin green shell off the limb with faint red above; stars down to it (a22) | none, which is correct in daylight | only with night lighting: a green layer at h ≈ .015 (1.49h = .022 rad off the limb, 16 px at 7 s and 26 px at 12 s at 1200 wide) and red at h ≈ .035 |
| 9 | Blue-grey streaky moonlit cloud; pale turquoise shallows | teal-grey; shelf (.011,.028,.034) | palette |
| 10 | — (soft's own defect) a dark bay above the upper fin at 10.25 s | `psBroadLand` | move the land field (new offset) |

### Variants (all on soft's camera, ship and film print)

| # | name | the move | fits the film's light? |
|---|---|---|---|
| 12 | web | rows 1, 2 and 10 only | as much as soft does (day-for-night) |
| 13 | alpine | web + row 3, with lights threading the valley floors | same |
| 14 | daylit | rows 4–7, snow, **no lights**: the film's real sun read as the day photograph | **yes, exactly** |
| 15 | moonlit | night under a full moon standing where the sun is: blue-grey cloud, snow, web ×1.6, airglow, the limb line ×.22 | **no**: see the cost below |
| 16 | all | 14's cloud and sea + 13's snow and lights + the blue limb | day-for-night |
| 17 | quiet | soft + the bay gone, sea ×.8, half snow, web ×.8 | same as soft |

The cost of moonlit. For the ground under the visible disc to be in night, the sun would have to be behind the planet,
and then the ship's warm key light from the upper right could not exist. The hull would have to be rim-lit. We keep the ship
as it is, so in moonlit the ship's light and the planet's light disagree. Soft already contains half of this
disagreement: its lights are shown in daylight.

Inherited: point lights with an energy-preserving footprint (as `lsStars`), zero-crossing lines of noise for valleys and
rivers, Cox-Munk glint, the airglow emission heights (557.7 nm near 95 km, 630 nm at 150–300 km), and crisp's
rank-threshold for cumulus. Mine: reading the a09 Alps as albedo rather than shading, which is why it works under a high sun
where round 1's shading did not; one valley field shared by the snow (as dark lines) and the lights (as their path);
fading each valley octave into its mean darkening rather than to zero; and the photometric reading of the film's
planet as day-for-night, which makes moonlit a rebalance (reflected light down, emission up) rather than a different scene.

### Predictions (ratios to soft at 10.25 s, 1200 wide unless noted; HF at 2400)

| | mean | p5 | HF 2–8 px | band | residual 7/10 s | at a glance |
|---|---|---|---|---|---|---|
| web | 0.97–1.05 | 0.95–1.05 | 1.1–1.4 | 0.8–1.3 | ≤ 1.15 | strings and knots of amber light along coasts, no even star field; a few white cores |
| alpine | 1.03–1.12 | 0.95–1.05 | 1.3–1.8 | ≤ 1.4 | 1.0–1.3 (thin valley lines are the risk) | pale branching ranges on land at 10.25 and 12 s |
| daylit | 0.9–1.1 | 0.4–0.7 | 1.6–2.5 | 1.3–2.0 | 1.2–1.6 (sharp cumulus edges, as crisp) | bright, half-shaded cloud fields with shadows to the lower left; black sea; no lights. The most photographic in stills, and it may compete with the hull |
| moonlit | 0.75–0.95 | 0.6–0.9 | 1.2–1.6 | ≤ 1.3 | 1.0–1.2 | green band 16 px (7 s) and 26 px (12 s) off the limb with dim red above; the white limb line gone; the lights carry it |
| all | 1.0–1.15 | 0.5–0.8 | 2.0–3.0 | 1.5–2.2 | 1.2–1.6 | the busiest; I expect it to compete with the ship |
| quiet | 0.97–1.03 | 0.85–1.0 | 1.1–1.3 | ≤ 1.1 | ≤ 1.1 | soft, with lights in lines and faint ranges |

Against the original, soft's HF is .93, so web at 1.1–1.4 × soft puts it at 1.0–1.3 × the original, near round 1's aim
of 1.2–1.35. The hull: the hull passes read the unforked `limb.wgsl`, so opaque hull pixels must be bit-identical.
Only glazing and additive motes over the planet can differ. I predict ≥ 95% of hull-mask pixels are exactly equal.
I expect to pick web or quiet for the film, with alpine as the runner-up. Daylit and moonlit are for the owner to judge
against the photographs.

### Round 4 score (final numbers; ratios to soft at 10.25 s; residual = camera-compensated, as ratio to soft)

Three render passes came before these numbers. The first gave means 1.25–2.4× soft: the snow belts covered far too much land,
and a .04 base density plus metro density spread points evenly over all land. The second gave readable coast strings but
maze-like valleys, ribbon-shaped belts and paper cut-out cumulus. The third fixed the belts as regions, turned the cumulus
into a multiplicative texture, and gave the airglow its real (olive, 4.5e-3 thick) band instead of a laser line.

| | mean | p5 | HF | band | r7 1200/2400 | r10 1200/2400 | vs original: HF, band, r7, r10 (1200) |
|---|---|---|---|---|---|---|---|
| quiet | 0.98 | 1.30 | 0.81 | 0.80 | 0.49 / 0.52 | 0.60 / 0.82 | 0.75, 0.56, 0.58, 0.62 |
| web | 1.04 | 1.33 | 1.04 | 1.03 | 0.51 / 0.60 | 0.68 / 0.93 | 0.97, 0.72, 0.61, 0.71 |
| alpine | 1.02 | 1.32 | 0.96 | 0.93 | 0.54 / 0.59 | 0.65 / 0.89 | 0.89, 0.65, 0.65, 0.68 |
| all | 1.02 | 1.26 | 1.26 | 1.38 | 0.67 / 0.77 | 0.70 / 0.91 | 1.17, 0.97, 0.80, 0.73 |
| daylit | 1.05 | 0.47 | 1.19 | 1.63 | 0.90 / 0.80 | 0.65 / 0.78 | 1.11, 1.14, 1.07, 0.68 |
| moonlit | 0.80 | 0.69 | 1.23 | 1.29 | 0.83 / 0.76 | 0.75 / 1.01 | 1.14, 0.90, 1.00, 0.79 |

- Mean: right for web, alpine, quiet and all after one calibration (the first pass was far off, as above). Daylit 1.05 and
  moonlit 0.80 are inside their predicted ranges, but only after a calibration of the reflected light (daylit
  ×.7 on the cloud, moonlit ×1.4).
- p5: **wrong** for the soft-palette variants. I predicted 0.95–1.05 and they measure 1.26–1.33, because moving the
  land removed soft's dark bay, and that bay was soft's darkest 5%. Daylit (0.47) and moonlit (0.69) are right.
- HF: web 1.04 against a prediction of 1.1–1.4, so **short**. Against the original that is 0.97, still under round 1's aim of
  1.2–1.35. The fine point scales are above 0.35 cycles per pixel at 1200, and the film's depth of field blurs 10.25 s. Moonlit
  (1.23) and all (1.26) are in range. Alpine is lower than web (0.96): the snow covers lit land.
- Band: right for all six (≤ predicted). The ship still reads first. Daylit is highest, at 1.63 × soft, which equals 1.14 × the original.
- Residual: **better than predicted** everywhere. Every variant is at or below the original at both sizes (0.58–1.07). Points
  that widen at constant energy do not shimmer, and removing the district sparkle removed soft's residual.
- Airglow: the predicted position was right. The band sits .022 rad off the limb, about 26 px at 12 s at 1200. Its first thickness was wrong
  (1.2e-3 drew a laser line; 4.5e-3 matches a22).
- Hull: the predicted "≥ 95% exactly equal" was **wrong as stated**. 57–65% of ship pixels are equal, and so are only 65% of round 1's soft,
  because the ship's silhouette includes the plume, the glazing and the motes, which show the planet. The right test is that
  no ship pixel differs by more than the planet behind it: 0 px out of 229,913 for every variant. Where the planet behind is
  unchanged, the largest difference is 2 sRGB levels, the same as soft's.
- Not achieved: the dendritic valleys of a09. A zero-crossing cascade read as mazes and a ridged multifractal as blotches. At
  10.25 s the depth of field removes that scale anyway. Daylit's cumulus are not the day photograph's popcorn. At 10.25 s
  daylit and all show blocky patches: pushing the opacity toward 0 and 1 brings out the lattice of the original's value-noise taps,
  the same stair-step round 2 met.

## Round 5: the cloud over alpine without a grid (written before the variant renders)

The owner chose alpine and said that the cloud on top of it looks "griddy ... a weird 90 degree grid, like a uniform pattern".
This round changes only the cloud layer. Alpine's ground, snow and lights stay as they are.

### The grid, found and measured

The cloud layer was rendered alone as grey (diagnostic variants 18–20, planet-only, 2400 wide, at 7, 10.25 and 12 s) and
measured in 256 px tiles (`grid.py`). **A4** is the 4-fold harmonic of the edge-orientation histogram: 1 is a perfect 90° grid,
and an isotropic control gives 0.005 for fine noise and 0.086 for thresholded blobs like cloud. **S4** is the FFT energy
along that axis pair over the diagonals (control 1.0 and 1.52). Medians over the tiles:

| layer | A4 at 7 / 10.25 / 12 s | S4 at 7 / 10.25 / 12 s |
|---|---|---|
| alpine's cloud opacity | 0.31 / 0.16 / 0.37 | 4.6 / 2.5 / 2.8 |
| its body `psCloud` c² | 0.28 / 0.11 / 0.34 | 3.8 / 1.9 / 2.5 |
| its wisp field `psWisps` | 0.43 / 0.29 / 0.46 | 4.9 / 3.3 / 4.2 |

Where it comes from:

1. **Body: value noise on the world axes.** `psCloud` sums four `lsNoise` taps. `.yzx` and `.zxy` only permute the same three
   axes, and the 54-cycle y stretch is along a world axis too. At a lattice node, value noise holds one random value with zero
   slope (smoothstep weights). At a cell centre it is the mean of eight values, so its variance there is 1/8 of the variance at
   a node. The field is therefore a lattice of extremes, and the `smoothstep(.34,.76)` threshold followed by squaring turns them
   into blobs whose edges run along the cell faces: right-angle corners, visible in the 3× contrast crops. All four taps share
   the same axes, so nothing averages the pattern out.
2. **Wisps: a uniform lattice texture.** The first octave of `psWisps` is gradient noise in a sheared frame that is still aligned with the world
   axes. Its octave ratio is 2.06, so successive lattices are nearly commensurate, and its amplitude is the same everywhere. It
   multiplies every thin cloud, so the same small square-ish weave sits on all the cloud. That is the owner's "uniform pattern".
   It is the more gridded of the two.

Ruled out: the depth-of-field blur is isotropic and only softens the pattern. There is no latitude-longitude or cube mapping
(the noise is 3D, sampled on the sphere), and no table or texture is sampled.

### What real cloud does that ours does not

From the owner's three photographs and eight NASA views added to `planet-round2/reference/` (open and closed cells, streets,
a front, a cirrus arc, a hurricane, popcorn convection from the ISS, an oblique field):

- **Many scales at once.** Decks of 500 km beside cells of 10–40 km, beside popcorn of 1–2 km. Ours has one blob scale (23–140
  cycles) and one texture scale.
- **It follows the flow.** Streets are parallel rows 5–10 times longer than wide; fronts and cirrus are long curved arcs; the cyclone is a
  spiral. The direction changes across the view, so there is no compass direction. Ours is isotropic in a frame fixed to the world axes.
- **Cell fields vary in size.** Open cells grow larger downstream, and closed cells are bright with thin dark rims.
- **Clear lanes.** Popcorn convection stops along rivers and coasts (the Congo photograph: clear ribbons along every river). This
  is the one I use to keep alpine's lights and valleys visible.
- **Sharp lit tops with soft thin edges, and regions with no texture at all.** Ours puts the same wisp weave everywhere.

### The fix, and the variants (all on alpine's ground, snow and lights)

Shared: `pcBent` is gradient noise whose sample point moves by about 0.6 of a cell along a smooth field three times coarser
than the cell, so no lattice plane stays straight over more than a few cells. Each octave gets its own rotation (R, R², Rᵀ),
at non-commensurate ratios (2.71, 6.13, 18.13). The body keeps psCloud's frequencies and weights and matches its mean and
standard deviation (0.0965, from the value-noise statistics), so the amount of cloud stays alpine's. The stretch follows the
zonal wind about `PS_POLE` instead of the world y axis.

| # | name | the cloud | at a glance |
|---|---|---|---|
| 21 | calm | the bent body; the wisp weave replaced by streaks along the wind whose strength varies by region (none in some places) | alpine's amount and look, without the weave |
| 22 | flow | the body sampled through a two-stage wind warp (curls and folds), stretched 3× across the wind; streets in the warped frame | curved bands, folds and streets |
| 23 | cells | the bent body × Worley cells (closed and bright in thick cloud, open in thin), blending 75- and 140-cycle cells by region | a cellular deck of varying size |
| 24 | mix | the wind warp by region, cells over the sea, popcorn convection over the land that stops at coasts, valley floors and snow | several types in one view |

Inherited: domain warping, gradient noise, Worley cells, the rotation of octaves. Mine: the diagnosis (the 8× swing of node to
centre variance as the source of the blob lattice) and its measurement by tile; matching the new body's mean and standard deviation to the old
one's so the amount of cloud is preserved; clear lanes over the valleys and coasts, which is a physical reason for the lights to show through.

### Predictions (2400 wide planet-only cloud renders; other measures at 10.25 s against soft and original as before)

| | A4 median, 7 / 10.25 / 12 s | S4 median | mean vs alpine | band vs soft | residual vs original |
|---|---|---|---|---|---|
| calm | ≤ 0.10 everywhere (blob floor 0.086) | ≤ 1.7 | 0.95–1.05 | 0.9–1.1 | ≤ 1.0 |
| flow | ≤ 0.12 (curved bands add some local 2-fold, not 4-fold) | ≤ 1.8 | 0.93–1.07 | 0.9–1.2 | ≤ 1.05 |
| cells | ≤ 0.12 | ≤ 1.8 | 0.9–1.1 | 1.0–1.4 (cell rims add edges) | ≤ 1.15 |
| mix | ≤ 0.12 | ≤ 1.8 | 0.95–1.15 (popcorn adds cover on land) | 1.0–1.4 | ≤ 1.15 |

The cost goes up. `pcBent` is four gradient taps per octave, so I expect planet-only GPU time of 1.5–2.5× alpine's (contended,
rough). The ship cannot change (the hull passes read the unforked shader). The test is as before: no ship pixel differs by more
than the planet behind it.

### Round 5, revised diagnosis (written after the first variant renders, before the snow renders)

The first variant scores went the wrong way: A4 rose to 0.30–0.49 for the new layers. A 4-fold orientation harmonic also fires
on plain streaks, and the new layers are streaked along the wind on purpose; the film's oblique view adds its own
foreshortening streak. Measured on controls: streaks give A4 0.19, against 0.15 for a synthetic grid. Three corrections:

- **H90 and SG** (`grid.py`): the weaker of the two histogram peaks (and spectral wedges) 90° apart, over the diagonals. On the controls:
  streaks 0.41 and 0.32, isotropic 1.0 and 0.8–0.9, grid 1.56 and 49.5. In screen tiles every layer, alpine's included, comes out at
  0.3–0.6, which reads as streaks. The screen view cannot see the lattice: its period (~170 px) exceeds the tile and
  foreshortening dominates.
- **The chart view**: a top-down patch of the globe at the film's 2400 footprint (`Planet.z = 1`, applied in the dispatcher),
  as a satellite sees it, measured by **periodicity**, the strongest off-centre peak of the autocorrelation. Controls: noise
  0–0.065, a noisy lattice 0.47. Alpine's cloud scores **0.162** (its value-noise body 0.167): it repeats. Calm 0.057, cells 0.045, flow
  0.067: noise level. The wisp weave scores 0.027. It is not periodic; its high A4 was streak anisotropy.
- **The snow.** At 100% in the film view at 12 s, the most regular pattern is rows of dark round holes in the pale ranges. They are
  identical under all four new cloud layers, so they are not cloud. `prAlps` takes its crest as `1 − smoothstep(0, .3, |psGrad|)`, and gradient noise is
  exactly 0 at every lattice node, so every node of the dominant 70-cycle octave is a snow peak. A 0.05-cell warp does not hide
  that. Pale snow reads as cloud at film size, so this is likely most of what the owner called a grid "on top".

Prediction: snow-alpine periodicity ≥ 0.2 in the chart; snow-bent (the same snow with crests on `pcBent` lattices) ≤ 0.08,
with snow cover within ±10%. Variant `calm` keeps alpine's snow (the cloud fix alone), and `clean` has both fixes, so the
two causes can be judged apart. `mix` is dropped from the clips; its marbled flow read as paint. Flow's wind is halved for the same reason.

Inherited from the research note (`NIGHT_SKY_AND_ORBITAL_CLOUDS.md`): measuring orientation in the noise's own frame (my chart
view does this) and the size power law as a second check (`grid.sizes`: cumulative N(>l) slope and perimeter dimension). Its
first readings, cloud-only charts: alpine −1.12 / D 1.33; calm −1.22 / 1.40; flow −1.22 / 1.45; cells −1.29 / 1.31, against the note's
−0.66 / 1.35 for real cloud. None of these layers has the note's power law; all are steeper (too few large clouds). Left for a later
round: the multiplicative cascade, coverage set exactly by the threshold, τ-based lighting and a hero storm.

### Round 5 score (stopped early at the owner's request; no motion residuals, no GPU cost)

| | chart periodicity (cloud layer; noise 0–0.065, lattice 0.47) | mean vs alpine | p5 vs alpine | HF vs alpine | band vs alpine / vs original |
|---|---|---|---|---|---|
| alpine | 0.162 | 1 | 1 | 1 | 1 / 0.65 |
| calm | 0.057 | 0.93 | 0.88 | 1.07 | 1.32 / 0.86 |
| clean | 0.057 (same cloud as calm) + bent snow | 0.93 | 0.88 | 1.07 | 1.32 / 0.86 |
| flow (wind halved) | 0.109 | 0.93 | 0.88 | 1.24 | 1.62 / 1.06 |
| cells | 0.045 | 0.93 | 0.88 | 1.17 | 1.46 / 0.96 |

Snow alone, chart: alpine 0.441, bent 0.348.

- The A4 predictions (≤ 0.10–0.12) could not be scored as written: the measure was wrong for this job, as above. With the measure that
  works, the cloud grid is gone in calm, clean and cells (noise level). Flow sits just above noise (0.109): the wind warp still
  folds the deck into repeated bands.
- Snow ≤ 0.08: **wrong as a number**. By eye the round holes in rows are gone, but the index stays at 0.35 because the chart window
  holds only a small patch of snow. A measure that covers a range is needed before this can be scored.
- Mean 0.95–1.05 of alpine: **slightly low** at 0.93 for all four. The gradient body has the old mean and spread, but its
  distribution is less skewed, so the threshold gives a little less cloud. A gain on the threshold would restore it.
- Band: calm and clean 1.32 × alpine (0.86 × original), above my 0.9–1.1 × soft. The wind streaks add edges next to the hull. Cells 1.46 × alpine, inside its range.
- The research note's size check: every layer, alpine's included, is steeper than real cloud (slope −1.1 to −1.3 against −0.66).
  Not a target this round.

## Round 6: moonlit-clean (the owner's default, without the grid)

Measured (planet-round4): cloud periodicity (top-down) 0.155 → 0.060; snow periodicity (film view, window on the snow, 12 s) 0.303 →
0.096; cloud cover (top-down mean) 0.0161 → 0.0171, so the −18% of round 3 is returned with a 6% overshoot by one threshold shift of
−0.019. Against moonlit at 10.25 s: sky, haze and airglow more than 12 px past the disc edge differ by at most 1 level (mean 0.05); lights
where both cloud layers are clear by at most 2 (mean 0.6). Mean 1.00, p5 0.92, HF 1.07, band 1.27 × moonlit. Motion residual at
1200: 1.25 × moonlit at 7 s, 1.06 × at 10 s (1.25 / 0.83 × the original). The 7 s rise is unexplained so far; the bent streak
texture is the likely source. Ship: 0 px beyond the planet behind; max 2 levels where it is unchanged. Variant 0 matches.
