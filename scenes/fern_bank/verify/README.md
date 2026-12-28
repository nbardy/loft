# Fern Bank numerical probes

From the Loft root with a lab build of `loft-tools`, capture and score the table.

```sh
mkdir -p out/studies/fern-bank &&
tools/gpu_lock.sh target/lab/loft-tools dump scenes/fern_bank/verify/main.loft \
  --size 16x16 --skip-render --table Measurements=out/studies/fern-bank/checks.f32 &&
uv run --no-project tools/loft-verify/fern_bank.py out/studies/fern-bank/checks.f32
```

The [probe](probe.wgsl) dispatches 1,667 groups of 64 threads. Each of the
106,688 rows holds two little-endian `vec4f` values (3,414,016 bytes total).
The 16×16 preview is skipped. The [scorer](../../../tools/loft-verify/fern_bank.py)
exits nonzero for a wrong size, nonfinite value or failed bound.

Numerical tolerances check the sampled models. Limits on silhouettes,
colour shifts and spray density guard artistic choices. Assess composition,
motion and resemblance to the reference in the rendered views.

## Packed mesh

Rows `[97472, 105664)` round-trip the [128-bit vertex codec](../packed.wgsl).
Tag bits 20 and 21 each occupy one spare bit in a UV word. Bit 20 once
leaked into V and duplicated part of the fish eye. For all four high-bit
patterns, sweep V from 0 to 2047 with `U = (17 + 29V) mod 2048`. This
covers each axis completely. Require exact recovery of the 22-bit tag.

Allow 19 µm per position axis for half a 31.25 µm step plus roundoff.
The octahedral and UV inputs already lie on the 12-bit and 11-bit grids.
Their limits of 1.6e−5 and 8e−6 cover the final 16-bit conversions only.

## First water crossings

Rows `[105664, 106688)` cover a 64-ray grazing sweep, 64 flat controls
and 448 rays from each side of the moving surface. With `|dy| = .027–.19`,
these rays exclude the steeper branch above .217.
The grazing sweep uses the centre pixel at 961×541, a 36 mm lens, pitch
−3°, eye `(.3, −.02, .1)` m and time `.09 − i/32000` s. Expect the first
ray to hit at .44093265 m within 6 µm.

The [solver](../../../stdlib/lighting/ripple_focus.wgsl) searches the wave
envelope (±5.12 mm at full amplitude) in steps up to 7 mm along the ray.
It checks local minima between samples before bisecting. An independent search
scans the same filtered waves across ±5.25 mm at 1/16384 m spacing,
interpolating sign changes. Count a miss if the hit passes the midpoint
between the first entry and its exit. Require zero misses, ≤6 µm peak
vertical residual, ≤6 µm p99 range error for single entries in each
wave group and ≤2 µm peak range error for flat water.

The 2026-12-29 study logs (`notes/before-extrema.txt` and
`notes/verification.txt`) show why the first entry matters. The earlier
search missed 9 of 64 sweep hits and erred by up to 48.833 mm despite a
peak vertical residual of just 0.526 µm. Checking minima reduced misses
to zero across 960 wave rays, including 41 with multiple entries.
A finite scan can still miss a tangency or an excursion narrower than
its sample spacing.

## Surface and refracted sunlight

* At 64 sites, a zero footprint matrix should reproduce the unfiltered
  curved surface to within 0.000002 in height and slope. A 1 m square
  removes every mode since even the shortest projected wave vector has
  magnitude at least `13 × (1 − .424) > 3.86`.
* Compare both directions of dielectric Fresnel against the sine and
  tangent forms at 64 incident cosines. For index 1.333 expect 0.02037319
  at normal incidence and total internal reflection on the water side
  below cosine 0.661225. Allow 0.000004 absolute error.
* At 256 paired sites, compare both [current modes](../../../stdlib/lighting/ripple_focus.wgsl)
  with a fourth-order centred derivative at 1/2048 m spacing. Phase steps
  are bounded by `13 × 1.594⁸/2048 < .265` rad for straight flow and
  `238 × 1.424/2048 < .166` rad including shear for curved flow. Allow .00025
  peak and .00005 RMS absolute slope error including f32 cancellation.
  The two currents must produce measurably different slopes.
* At zero depth expect unit gain, zero path and Snell refraction from the
  curved surface normal. Check unit direction, path length, entry plane
  and ray displacement within 2–3 parts per million or micrometres.
* At each of 8, 35 and 110 cm depth, evaluate 4,096 matched positions
  and times at 3 and 19 mm footprints. The cubic response bounds gain
  to .05686–5.05640. Require mean gain within .05 of one in each set
  and standard deviation .10–.60 at 35 cm with 3 mm pixels.

## Water-column transport

For [one lit interval](../../../stdlib/lighting/water_column.wgsl), let
`d(t) = depth − dy × t` and let `q(t)` measure distance in water since
the eye. Clip the interval to `d ≥ 0`. Air contributes no attenuation.
With RGB extinction σ and downwelling decay k, the endpoint receives
weight `exp(−σq)`. The scattered source receives the integral of
`σ exp(−σq − kd)` along the clipped interval. Each segment retains the
view attenuation from earlier segments, so their weights add directly.

Over wet length L the exponent changes by `(σ − k dy)L`. Factor out the
brighter endpoint and integrate the remainder as `(1−exp(−x))/x`, with
`x = |σ − k dy| L`. The limit at zero is one. In the matched 2 m test
with `dy = .5` and `k = 2σ`, expect scatter `2σ exp(−2σ)`. With k zero
the complete ray should satisfy `scatter + transmission = 1`.

Compare 16 rays and both pieces of each split against 2,048-panel Simpson
quadrature. Include air entry and exit, slopes ±2⁻²⁴, a 1.91 µm final
segment and a reversed exponent of 106.4. The largest per-step exponent
is .052, giving leading relative quadrature error `.052⁴/180 < 4.1e−8`.
Allow 2e−6 absolute error, 1e−5 relative scatter error with a 1e−10
denominator floor and 3e−6 when recombining lit intervals.

## Stream sand and rock orchids

* At 64 [sand](../../../stdlib/materials/stream_sand.wgsl) sites, shift
  the water table to give 400, 25 and −310 mm clearance. Expect dry pores
  at 400 mm, saturation underwater and an exposed coat only on the middle
  band. Check all components and both normals. Widening pixels from 0.2
  to 80 mm should lower dry RMS slope by at least 25% while retaining
  roughness to within a 0.015 downward tolerance.
* For 32 individual faceted grains, integrate one square pixel and then
  its four quadrants independently. Their mean should recover the whole
  pixel's coverage, pigment and both slope moments to within 0.00002.
* Draw the 320 mm [orchid](../../../stdlib/botany/stream_orchid.wgsl)
  at 0 and 2 seconds. Expect 2,304 nondegenerate triangles per pose.
  Check vertex normals, charts, organ counts and all 17 scape rings plus
  both end rings of six flower and bud stalks. Their seams should close
  and their centres should meet the drawn attachment points within 2 µm.
  The lower lip projects 2.4% of the bloom radius, or 0.725–1.072 mm.
* Root Z = −1.16 m puts the primary gust near opposite extrema. The
  secondary gust has amplitude 0.37, bounding tip motion between
  `0.032 × 320 × (1.26 − 0.74)` and 20.48 mm. Expect 5–21 mm with
  stationary leaf bases. With a full-chart footprint the filtered veins
  should converge to their triangle-profile areas across all five tissues.

## River dace

For a 140 mm [dace](../../../stdlib/fauna/river_dace.wgsl), check all
1,152 triangles at quarter turns of one stroke. Expect positive areas,
outward hull winding and exact reversed edge partners except at the
24 eye and 162 fin boundary edges. Averaging the 16 corners at station
.798 cancels lateral offsets. Quadrature phases recover the amplitude
`140 × (.005 + stroke × .798³)`, or 7.87–8.90 mm against .70 mm at the
snout. Both lobes should extend at least 4 mm beyond the tail notch.

An oblique viewer sees the scales shift during the beat. Fin and eye
pigments should remain fixed. Test grazing colour, fin-ray contrast and
the pupil separately. At full-chart footprint the triangular fin rays
average .203 and the iris albedo should converge across the eye.

## Plunging water

The [gorge jet](../../../stdlib/domains/plunge.wgsl) starts at
`(−.91, 2.56, −11.50)`, with .436 m width and .732 m reach. Downward
launch speed is `.43 √(.436/.72)` m/s. Solving `drop = v₀t + 4.905t²`
predicts 0.689133 s to the pool at Z = −10.768 m and 7.17408 m/s at
impact. Check eight flight positions within 3 µm.

At six heights from 2.40 to 0.08 m, integrate 128 midpoint samples
along −Z over the box. Report p10, p50 and p90 of `1 − exp(−Σ σ Δz)`
across 128 transverse sites and four times at 3 and 19 mm footprints.
Keep the curtain centroid within .15 m of ballistic Z at each height.
The two interleaved 64-step estimates diagnose sensitivity to step phase.

For each footprint, pool the upper four heights. The art target allows
median loss .35–.85, p90 at most .97 and p90−p10 at least .25. The lower
two heights include rebound and are reported separately. All losses
precede lighting and compositing.

## Projected sphere occlusion

With direction cosine `a` to the centre and `s = radius/distance ≤ 1`,
the blocked fraction of uniform diffuse light equals area on the
projected unit disk divided by π. Set `b = √(1−a²)` and `c = √(1−s²)`.
For `|a| < s`, the [shader](../../../stdlib/lighting/sphere_occlusion.wgsl)
projects the cap rim to `(bc−as cos λ, −s sin λ)`. Height above the
horizon is `ac+bs cos λ`. With `e = √(s²−a²)` the visible rim runs
from `−θ` to `θ = atan2(e,−ac)` and intersects the circle at `(c,±e)/b`.
Integrating `(x dy−y dx)/2` over the rim gives `a s² θ−ce`. The closing
circle arc adds `atan2(e,c)`. At the tangencies expect zero and `s³`.
Contact gives `(1+a)/2`. Subtracting the two opposite elevations must
recover signed projection `a s²`.

The independent scorer slices the disk at `y = s sin t`. Write
`R = √(1−y²)` and parameterize the remaining semicircle by
`(x,z) = R(sin φ,cos φ)`. Intersect
`|φ−acos(a)| ≤ acos(c/R)` with the upper hemisphere. Integrate the
resulting chord length times `s cos t` over `[0,π/2]` and multiply by
`2/π` for symmetry. Across 128 paired elevations, including 49 partially
clipped pairs, allow 1e−7 change from 512 to 1,024 midpoint slices and
3e−6 absolute shader error.

## Aquatic leaves and bamboo

At 0 and 2.7 seconds, check all 23,040 submitted vertices per pose for
finite positions and unit normals, positive triangle areas and unchanged
UV, organ, age and tone. Recover anatomy from drawn edges.

* Both [ribbon](../../../stdlib/botany/ribbon_grass.wgsl) clumps have
  16 equal links per midrib. A 720 mm span gives 347–713 mm arc lengths.
  Expect 2 µm maximum link spread across both poses, stationary first
  links and at least 10 mm peak tip motion. At half length the centre
  to edge distance divided by arc length is .0078–.0174 on the 24 fine
  blades and .070–.188 on the eight pleated leaves, including fold and wear.
* For [bamboo](../../../stdlib/botany/river_bamboo.wgsl), averaging ten
  corners cancels the oval and seam harmonics. Recover 97 ring centres
  and check cap closure, shared edges and all 16 raised collars.
  The shoulder to waist ratio starts at `1.137/.985` before taper.
  Three-corner twig means locate 12 fork and 90 leaf sockets within 3 µm.
  The 5 m culm starts at phase −1.4986 and ends at 1.5065 rad. The
  secondary gust can change by ±.508, predicting 77–161 mm tip travel.
  Each ring must follow that displacement times `(Y/5)²`, including the
  buried heel below the stationary soil plane.
* Sample both faces of all five tissues at .001 and 1 UV footprints.
  Check reciprocal transmission, energy bounds, culm wrap and raised
  underside ribs. At mid-length the full-width triangular midrib covers
  `.0505/2` on broad leaves and `.181/2` on fine ones. Parallel fibres
  cover another `.49 × .17` of the latter's remaining area.

## Existing shape, material and lighting probes

* Check both standalone bridge key 17 and the valley key 117961 (scene seed
  17 plus 184 × 641). For each, expect 12,288 finite triangles with positive
  area, downward caps, unit vertex normals and exact position and normal
  agreement on all paired edges. Include the periodic wrap and fold each
  buried fan into adjacent pairs. At 64 roots per bridge expect no more
  than 8 µm of position error and 0.00003 of normal error.
* For an orthographic view down local −Z, intersect each submitted triangle
  with horizontal scan lines. The innermost hits across the whole depth
  give the clear widths. Allow 1.10–1.70, .83–1.52 and .23–1.02 m at
  local heights 0, .6 and .9 m, and .96–1.42 m clearance above Y=0 at
  X=.18 m. These measurements exclude the riverbed, other stones and plants.
* At 32,768 signed coordinates with independent seeds the cubic lattice
  field should retain mean squares .160354 for value and .584715 for
  each derivative within 4%. A centred 1/1024 step checks the gradient.
* Each of 256 binary blocks should match the mean first hit on 24 directed axial
  rays. RGB identifies the child coordinates so swapped colors are observable.
* At 128 equator nodes, fixing joint strength at one and changing only fill
  should raise unfiltered dry relief by 3.60 mm and cavity from 0.50 to 1.
* For both forms 2 and 3 the stone should close at all 972 shared edge samples. At 256 roots
  on both triangle orientations, position should agree within 2 µm and the
  unit normal within 0.00003 of normalized barycentric interpolation.
* Compare analytic normals to centred differences at two spacings. Keep
  stencils agreeing within 0.10°. On form 3 also skip points where opposing
  one-sided estimates differ by over 0.50° across a facet edge. Require at
  least 120/128 and 70/128 retained respectively, with at most 0.25° error.
* At the front centre of form 2 the joint should retreat 187.97 mm from the cleaved
  block. Five rows higher the overhang should face down with normal Y below −0.6.
* At the same bearing on form 3 the wall plane wins. Coarse, middle and fine
  chip values of −0.404169, −0.092601 and 0.208987 give 684.435 mm before
  spalling. The chisel removes a fraction
  `0.125 × (1 − 0.19/4 + 0.49 × 0.486521) × (0.64 + 0.36 × 0.678919)`.
  Expect a 13.166% recess to 594.326 mm, with opposite slopes one row either side.
* For the 48 sector directions, cosine convolution should scale constant,
  linear and trace-free quadratic terms by 1, 2/3 and 1/4 respectively.
* Compare 128 crust gradients with 61 µm centred differences at footprints
  of 0–56 mm. Above 46 mm both relief and gradient should vanish. At 80 wet
  and dry sites, check the film normal, roughness and slope left after
  subtracting the fraction of rock slope followed by the film.

## Lossless view checks

Use the prebuilt render CLI under one GPU lock. Omit `--loft target/lab/loft`
to rescore the saved `filter/`, `shore/` and `shafts/` PNGs without using the GPU.

```sh
tools/gpu_lock.sh uv run --script tools/loft-verify/fern_bank_views.py \
  --loft target/lab/loft --out out/studies/fern-bank/views
```

The eleven 960×540 renders explicitly set subject 5, camera, sun, time
zero and one sample. Channel 18 must be black without leaf transmission,
sun or plants. Restoring the bank settings must reproduce the master RGB
exactly. For this view, transmitted light should cover 2–80% of pixels.
The master should differ from the opaque control by more than .25 RGB
codes RMS with the largest positive mean change in green.

At the flat interface, a 36 mm sensor and 20 mm lens predict each pixel's
angle against the 48.606626° critical angle. Require zero mask errors
and ≤1 sRGB code of Fresnel error. Waves should change 0.5–10% of the
frame. Check the resulting query masks and report radial residuals on
geometry separately for reflected and transmitted rays.

The twelfth render checks the return shot at 1536 × 864 and 8.4475 s on
channel 16. More than 90% of the frame must have a surface range and
more than 100 pixels must show tag 215. This tag includes wet debris on
the bed and floating leaves. Any nonzero range without an ID fails.
The diagnostic once lost 52 IDs at this shore even though the displayed
colours stayed finite. Each shot is a fresh process with one ray. The
test does not exercise cache reuse or the duration of a multi-ray exposure.
