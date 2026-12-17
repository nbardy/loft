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
