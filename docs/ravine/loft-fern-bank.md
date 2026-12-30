[Ravine guide](README.md) · [Run Fern Bank](../../scenes/fern_bank/README.md) · [Numerical checks](../../scenes/fern_bank/verify/README.md)

# How much of Ravine can Loft get back?

Start at the right-hand bend. A sunlit shelf, a dark overhang, a second strip of sand and a tree beyond it give the eye a route around the rock. A brighter sun alone cannot tell us whether the space continues. Now follow a small stem from the overhang. Its root has to sit on that very rock. Its colour should respond differently to a slit of sky, a warm reflection from sand and a vein on the back of a leaf. The same three-dimensional choices should survive a walk into the pool.

[Fern Bank](../../scenes/fern_bank/main.loft) is an original Loft scene built to test that chain. The [captured application](README.md) supplied a visual target and evidence about implementation. The meshes, plant species, lighting, water, fish and camera paths here are authored in this checkout. The renderer uses the generic Loft runner. The comparison builds of North Shore and `ravine_loft` remain separate.

## 1. A view that survives moving the camera

| Scale | Cause in the scene | How to challenge it |
|---|---|---|
| Gorge | Two tilted walls pinch the view around a shelf at (−0.91, 2.56, −11.50) m. Water launches from a 436 mm lip. | Move the eye toward the fall. The slot should widen at different rates on its two sides. |
| Crossing | A [closed rock bridge](../../stdlib/domains/rock_bridge.wgsl) has a soffit, abutments and an open path. A root behind it is planted on the far bank. | In clay, follow the passage past the arch. In indirect light, look for a return from the sand under the ceiling. |
| Bend | The bank turns around a scour channel. Coarser stones sit by the toe. Smaller chips drift along and across this contour. | Inspect the same gravel from below. A grazing ray can send its reflection above a visible stem. |
| Outcrop | The ledges, displaced rock, secondary shelves and their colonists form successive surfaces. | Look along the edge. The moss should break the profile even if the rock has one neutral colour. |
| Leaf | A folded pinna receives a different hemisphere on each side. A wet coating can catch the sun independently of the green tissue. | Reverse the sun with fixed exposure. Check shadow, transmitted sunlight and pigment independently. |

**The initial failure had several causes.** A deep dark area can be missing geometry, a blocked view, or a valid surface with too little incident light. The diagnostic for this scene is a single pinhole sample. Use `channel=16` for identity and range, `2` for clay and `7` for indirect light. A zero tag with a nonzero range is a fault. A stone immediately behind the opening is an obstruction. Sand at two distinct ranges with a black strip between them calls for a lighting check. These require different fixes.

### 1.1 What the geometry costs

The [base table](../../scenes/fern_bank/grow.wgsl) has 5,588,736 slots of 24 bytes, just under the 128 MiB per-binding limit on the test path. The [additional table](../../scenes/fern_bank/banks.wgsl) has 6,992,640 slots of 16 bytes. The combined 12,581,376 slots give a ceiling of 4,193,792 triangles. Some slots hold rejected plants or degenerate tip triangles. The visible triangle count is smaller than these draw capacities.

The coverage pass orders contributions by a 10-bit quantised area followed by a 22-bit triangle address. Zero means empty. That leaves `2²² − 1 − 4,193,792 = 511` spare triangle addresses. Adding another patch of geometry to the end of the stream can silently corrupt light transport if this limit is exceeded.

[The compact chart](../../scenes/fern_bank/packed.wgsl) rounds metre positions with `round((p + 16.384) × 32000)`. One step is 31.25 µm. The cube extends from −16.384 m through 16.38396875 m per axis. Two angular normal components take 12 bits each. Each UV has 11 bits. Together with the 22-bit identity this uses all 128 bits. The proof checks the two tag bits shared with UV storage in all four combinations. This catches a real defect where one high bit changed the vertical UV and produced a second iris on a fish.

## 2. From a wall to a root

[Cliff bedding](../../scenes/fern_bank/cliffs.wgsl) starts with `h = .121x + y − .168z + .16a + .047b + .29`. The fields a and b deform the plane at different scales. Use the nearest signed circular distance to levels 0, .551 and 1.631 m in a 2.445 m succession. Each lip has an opening, a fill and a weathering factor. A younger oblique fault cuts across the succession. Tumbled blocks instead carry their bedding with their own rotation. See [stone](loft-stone.md) for the finer deposits and [karst](../../stdlib/materials/karst.wgsl) for the coupled pigment and slopes.

**Placement uses the triangles on screen.** For a quad divided from 00 to 11 with fractional coordinates `s,t`, the three weights are `1 − max(s,t)`, `|s − t|` and `min(s,t)`. The middle vertex is 10 when `s ≥ t` and 01 otherwise. Heights, support vectors and habitat follow the same diagonal. Evaluating continuous terrain at the root instead would let a grain float when its radius is smaller than the tessellation error. The [bank grid](../../scenes/fern_bank/valley.wgsl) gives more cells to the toe and fewer to distant flats.

In the 03:48 mesh capture, all 160 bar stones and 32 submerged stones had vertices on both sides of the submitted ground. The largest absolute error in stored support height at the clast centre was 0.00073 mm. This checks contact with the bed. It says nothing about overlap between neighbouring stones.

[Planting](loft-flora.md) spends shape where it changes the outline. Shoots root in a shared habitat. The inclination of a culm depends on its position within its clump. On a hanging stem, occupancy and colour use separate random draws. Using the same draw for both selects only mature, yellow-green leaves when a stem is sparse. The plant would change colour with density even in perfectly constant light.

## 3. Trace the light to its source

The directional test in [Loft lighting](loft-light.md) concerns the **fill** at a point. It says nothing about the position of the brightest opening. This scene uses several different paths to that point.

### 3.1 Sun, leaf and second surface

[Two orthographic depth maps](../../scenes/fern_bank/view.wgsl) cover 22.8 m with 3,072 texels per side. The pitch is 7.42 mm. At the first surface the fragment stores a transmitted RGB fraction, zero on solid objects. A second depth pass rejects anything within 72 µm of that first surface. At a sample with receiver depth `z`, first depth `z₁` and second depth `z₂`,

- `z ≤ z₁` admits the clear beam,
- `z₁ < z ≤ z₂` admits the first leaf's tinted fraction,
- `z > z₂` blocks both estimates.

A receiver plane corrects depth across the filter. Eight search taps estimate mean separation `h` from blockers. The sun’s angular radius gives a penumbra width of about `0.00465 h` m. For the primary eye the shader combines 16 visibility comparisons, with a footprint clamped to 1.06–9.2 texels. The clear beam can make a sharp highlight. The transmitted fraction lights diffuse tissue. The model stops after one sheet. A stack of translucent leaves can look too opaque.

### 3.2 Broad daylight and reflected sand

[Coverage and transport](../../scenes/fern_bank/transport.wgsl) build a field of 80 × 48 × 80 cells at 240 mm, with successive widths of 480, 960 and 1,920 mm. The 40 × 24 × 40 incident probes each look in 48 directions. Two gathers mean 3,686,400 cone queries on a rebuild. Each starts .78 cells away, takes at most 24 steps and stops at an edge or below .008 remaining transmission. The next step spans `2^l` cells for `l = clamp(round(log₂(.362 t)), 0, 3)`. The [lighting study](loft-light.md#2-how-fern-bank-reconstructs-the-light) derives the direction basis and the opacity reduction. A cuticle adjustment must refresh this field because the first solar surface changed. A camera pan can reuse it.

A 480 mm probe interval cannot resolve which side of a narrow opening is bright. The [six local projections](../../scenes/fern_bank/openings.wgsl) add that control. Five measure daylight around the wall, sand, passage, upstream crown and rear clearing. One measures reflected light just above the sand. Each samples 64 positions on a disk and uses its own 1,024² central shadow view. A six-tap blocker estimate drives a wider 24-tap visibility test at the primary eye. The approximate projected area of a facing disk of radius `a` at range `r` is `a²/(a²+r²)`. Multiply that by angular response, measured colour, visibility, a finite range window and an authored gain. Channel 15 isolates this term.

**These projections are art direction.** Their illumination overlaps the broad probe field. The gains and the assumed canopy colours are chosen for the shot. This is a useful approximation for a movable camera, with no guarantee of energy conservation or equivalence to a path tracer. A wider light on the wrong side of the arch can leave a black floor. Placing the projection in open air and aiming it down the passage lights the tree and foreground sand at different ranges.

### 3.3 Contact, water and air

The [eye pass](../../scenes/fern_bank/water.wgsl) keeps the RGB fill separate. It estimates shelter in two projected neighbourhoods, about 87 mm and 276 mm in radius before pixel limits. The larger occlusion wins because both can see the same lip. Subtract the sheltered share of fill once. This is view-dependent and loses blockers outside the current view. [Sphere occlusion](../../stdlib/lighting/sphere_occlusion.wgsl) gives the small stones a separate object-space contact on the sand.

In [mist](../../scenes/fern_bank/spray.wgsl) a segment of length Δ with extinction σ adds `T (1 − exp(−σΔ)) S`, then updates `T ← T exp(−σΔ)`. The source S includes visible daylight, leaf transmission and a forward lobe with `g = .53`. The waterfall and adjacent humid air both enter the reflected ray. Integrate the leg between pool and bank before weighting by Fresnel. Integrate the leg between pool and eye once afterward. Omitting the first leg isolates the bright white reflection against a darker band than the eye sees above it.

See [the pool study](loft-pool.md) for the two secondary cameras, gravity and capillary waves, immersed light, total internal reflection, radial residuals, the articulated fish and the limits of the single-depth maps.

### 3.4 How the spray stays soft

The first detailed fall had a good outline and too many bright pinpricks beside it. A particle travelling 7.17 m/s covers 71.7 mm in 10 ms. At a range of 16 m a 22.34 mm lens on a 36 mm sensor projects that to about 2.7 pixels across a 960 pixel frame. At 7 m on the 43.5 mm lens, it is about 16 pixels across 1,280. This makes the close shot a more demanding test.

[The exposure](../../scenes/fern_bank/water.wgsl) begins with a centred sample. In quartet j, set `t = fract(.224 + .381966011 j)`. The four times are the centre plus `±2.5t` ms and `±2.5(2 − t)` ms. Their mean is exactly the scene time. That one clock drives the falling sheet, droplets, self-shadowing in the spray, foam and their reflected images. The film uses nine rays per pixel. The wind, moving fish, ripple shape, sun and their light fields remain at the centre time. This limits the cost to the eye passes. Fast fins and narrow highlights can still strobe.

The first sheet filter used the full image pixel even when a ray occupied a fraction of it. For a pixel of width w and subcell ratio q, the new curtain footprint is `w max(.605,q)`. The floor filters some subpixel beads that would otherwise flash at nine rays. Primary surface waves use the same q in their first crossing and their normal. The secondary colour charts have independent resolutions.

## 4. What changed on screen

[Open the review](../../out/studies/fern-bank-20261229/index.html) · [Full still](../../out/studies/fern-bank-20261229/print/approach.webp) · [Five moving views](../../out/studies/fern-bank-20261229/fern-bank.mp4)

The local study directory is under `out/studies/fern-bank-20261229` and includes camera settings, images, diagnostic passes and measurements. Only the reference figures come from the captured application. Running [the scene](../../scenes/fern_bank/README.md) does not require the study directory.

### 4.1 The same output size

The most useful comparison is the opening at 960 × 540. Set `Y = .2126R + .7152G + .0722B` on the displayed 0–255 bytes. Chroma here means the image average of `max(R,G,B) − min(R,G,B)`. At separation k pixels the contrast statistic is the square root of the mean of the horizontal and vertical mean squared differences of Y. It registers edges, texture, aliasing and noise together. It cannot tell a well-formed fern from random speckle.

| Capture | Y₀₅ | Median Y | Y₉₅ | Chroma | RMS 1 px | 8 px | 64 px |
|---|---:|---:|---:|---:|---:|---:|---:|
| [Ravine](figures/approach.webp) | 7.93 | 59.06 | 160.83 | 39.61 | 27.83 | 45.87 | 58.52 |
| [Local gorge, first capture](../../out/studies/fern-bank-20261229/baseline/ravine_loft.webp) | 29.65 | 74.95 | 181.13 | 36.15 | 11.06 | 24.04 | 42.96 |
| [Local gorge, 03:40](../../out/studies/fern-bank-20261229/local0340/ravine_loft.webp) | 8.79 | 42.61 | 149.89 | 36.73 | 23.26 | 40.33 | 53.75 |
| [Local gorge, 04:20](../../out/studies/fern-bank-20261229/local0420/ravine_loft.webp) | 8.79 | 38.08 | 139.47 | 32.70 | 22.11 | 39.62 | 52.68 |
| [Before finer planting](../../out/studies/fern-bank-20261229/control/bank.webp) | 5.92 | 53.43 | 153.06 | 38.34 | 18.11 | 37.83 | 50.90 |
| [Fern Bank](../../out/studies/fern-bank-20261229/read/bank.webp) | 6.28 | 55.30 | 148.40 | 38.77 | 19.18 | 39.73 | 52.82 |

The local gorge changed during the study. The three local gorge captures are snapshots of a separate project. The review also includes [North Shore v7](../../out/studies/fern-bank-20261229/local0420/north_shore_v7.webp) as a different forest scene. Each pair of comparison snapshots has source checksums alongside the images. Their cameras, render budgets and frame contents differ. The last two rows use the **same** 33-ray lens, focus, camera, exposure, sun direction, simulation time and resolution. The last changes include planting, the wall light, the denser water calculation, the shape of the mist and the spray shutter.

**A deliberate trade.** The reference has brighter isolated tips and more contrast at one pixel. The lower rim of its moss breaks into separate cushions. Its reflection catches larger yellow flecks. Here the pool is quieter, the palm has more regular ribs, and the lip of the near rock is still comparatively straight. The new image preserves a visible route through the rock and the dark framing around the fall. Hardening every edge to match the 1 px score would also harden the mist and the water.

### 4.2 Did we only change exposure?

The left wall gives a local check. Take the rectangle from (3%, 17%) to (30%, 61.2%) of the frame, with the origin at top left. At fixed exposure its median and 95th percentile moved from 29 and 79 to 44 and 112 after attaching the roots to the damp faces and moving the daylight projection. Although the highlights reached the desired range, the wall had become too even. A narrower projection brought these readings to 38 and 104. Ravine measures 35 and 113 there. In the same two final views the median by the arch stayed at 62. Its rectangle spans (55%, 55.5%) to (70.3%, 73.4%). The upper centre, (40%, 6.8%) to (54.6%, 43%), went from 124 before the new growth to 113 at the end. The light shifted between parts of the image.

For a separate controlled test, [match the mean display value of scalar fill](loft-light.md#3-separate-a-change-in-brightness-from-a-change-in-direction). The two direct-only frames have identical bytes. The scalar and angular images still differ by 8.88/255 RGB RMS after exposure compensation. This measures how much direction changes the result. Deciding which arrangement is pleasing takes a visual judgment.

### 4.3 Is the detail sampling noise?

In a pinhole test before the final planting, a 65-ray, 960 × 540 image used a material footprint of .124 px as a reference. At nine rays the RMS RGB difference was 6.678/255 with a full-pixel footprint, 4.779 with .5 px and 4.157 with .333 px. Filtering every sample as a full pixel smoothed the same texture twice. The [pupil study](loft-light.md#32-a-circular-lens-that-sampled-an-ellipse) isolates a second error that gets worse at close focus. It compares defocused edges with an analytic integral through a circular lens. Neither experiment justifies sharpening the frame.

For the motion study, an original reed passed within 23 mm of the lens, obscuring up to 32.18% of the image inside 175 mm. Moving the eye downstream left a minimum of 409 mm in 32 depth views sampled every third frame at 384 × 216. The reed remained in place. This is a sampled clearance check. In the first complete sequence that obstruction made the frame mean jump by 14.33 display levels between neighbours. In the replacement 96-frame shot the largest change was 0.38. Both use the 8-bit greyscale conversion of the lossless frames. Other changes in the scene and shader also separate those runs.

### 4.4 How many rays do we need?

[Drag across the original frames](../../out/studies/fern-bank-20261229/index.html#sampling) · [Measurements](../../out/studies/fern-bank-20261229/notes/sampling.txt)

Freeze the camera, sun, exposure, simulation time and seed at one frame of each shot. Use a primary footprint of `1/√N` pixels with N eye samples. Compare the original lossless PNGs at 1280 × 720. At one ray both shutter and lens sample their centre. At higher counts the lens, motion of the spray and subpixel offsets contribute together. The 129-ray frame is a finite reference that shares earlier samples in the sequence.

Each number is the square root of the mean squared difference over all RGB bytes in the specified area. The first three columns compare to 129 rays. Use the largest absolute Y difference to the four nearest neighbours in the reference for the next two columns. Smooth pixels have a difference below 4. Edges exceed 16. The last column compares the final MP4 decoded with FFmpeg to its nine-ray PNG, including the two colour conversions.

| Frame | 1 ray | 9 rays | 33 rays | 9, smooth | 9, edges | MP4 vs 9 |
|---|---:|---:|---:|---:|---:|---:|
| 0 · Approach | 13.63 | 4.10 | 1.94 | 1.09 | 5.47 | 8.00 |
| 142 · Cataract | 5.24 | 2.14 | 1.07 | 0.90 | 4.03 | 5.18 |
| 190 · Dace | 3.97 | 1.32 | 0.83 | 0.92 | 3.47 | 5.42 |
| 320 · Window | 10.21 | 2.96 | 1.41 | 0.64 | 6.81 | 9.45 |
| 413 · Return | 9.86 | 3.03 | 1.47 | 0.86 | 4.88 | 8.26 |

The largest gap between smooth areas and edges occurs in the upward view through water. At nine rays, the 99.9th percentile RGB difference per pixel is 38.8 levels there. The whole-frame figure of 2.96 hides those outliers. A sharp boundary can shimmer when it crosses pixels even with a deterministic sampler. In the opening frame, one-pixel contrast falls from 26.78 at one ray to 18.91 at nine, 18.04 at 33 and 17.80 at 129. The compressed film measures 16.29. Inspect the PNG at the intended size before changing surface relief or adding more samples. These five comparisons isolate the total change from the render settings at a fixed pose. They cannot measure temporal flicker during a camera move.

**Playback colour also matters.** The first encode left the matrix unspecified. In Chrome the fish frame lost 5.32 levels of green on average. Specifying the BT.709 conversion and retaining the sRGB transfer function reduced the discrepancy to 0.08. The five-frame mean RGB error in Chrome went from 7.53 to 7.21 levels. The [two decodes](../../out/studies/fern-bank-20261229/notes/colour-tagged.log) use the same renderer inputs and compression settings. The tagged version is the one in the gallery. Chrome and FFmpeg do not always reconstruct identical RGB values.

### 4.5 Can we trust the image after moving the camera?

[Source snapshot](../../out/studies/fern-bank-20261229/fern-bank-source.zip) · [Camera settings](../../out/studies/fern-bank-20261229/shots.json) · [Geometry and transport](../../out/studies/fern-bank-20261229/notes/verification.txt) · [Surface checks](../../out/studies/fern-bank-20261229/notes/views.txt) · [Frame checks](../../out/studies/fern-bank-20261229/notes/film.txt)

* **Cold replay.** Unpack the source and render each of the five frames in a fresh CLI process with the original live inputs. All five PNGs and the 960 × 540 comparison WebP matched byte for byte on this machine. This exercises the separate depth targets in the [motion schedule](../../scenes/fern_bank/render_motion.py). The 432 sequential frames had finite output and every within-shot neighbour pair differed. The largest jump in mean grey level was 1.20 in the upward view.
* **Change one cause.** In an [eleven-step session](../../out/studies/fern-bank-20261229/notes/cache-check.txt), the same sun, time and waves produced an identical underwater light volume on either side of the water. The camera move left the geometry and lighting refresh flags at zero. Flattening the surface changed the volume. Removing the leaf coating changed the probes, local daylight and volume without rebuilding the mesh. Restoring the controls restored the corresponding hashes and PNGs. Each comparison in the log reports byte equality. A false value is expected for different light inputs.
* **Independent checks.** The GPU wrote 106,688 finite measurement rows and all 240 numerical bounds passed. A separate image check found 1,099 wet or floating leaf pixels among 1,327,104 shoreline hits and zero missing surface IDs. The filtered-sun pass was nonzero over 21.24% of its frame. Removing foliage, direct sun or the filter extinguished it. These are checks on particular camera and scene settings.

## 5. Read a point in the scene

The [interactive inspector](../../out/studies/fern-bank-20261229/index.html#light) reads three single-sample PNGs at 960 × 540. On the solid depth pass, R is the identity byte and `(256G + B)/2048` is the radial distance in metres. The sun pass stores the visible fraction of the clear beam after local surface occlusion. It excludes the coloured transmission contribution. The water pass stores interface Fresnel reflectance in green. Decode those latter two fractions through the inverse sRGB curve before quoting percentages. Use the centre of the pixel, with coordinates increasing to the right and down.

| Pixel | What the pinhole hits | Range | Clear sun | Water reflectance |
|---|---|---:|---:|---:|
| 40, 195 | West wall, 181 | 4.74 m | 0% | — |
| 545, 325 | Secondary ledge, 185 | 7.92 m | 62% | — |
| 625, 419 | Sand, 170 | 7.44 m | 19% | — |
| 550, 485 | Ribbon grass, 209 | 6.85 m | 62% | 17% |
| 446, 300 | Rear wall, 183 | 16.25 m | 0% | — |

That last point looks white in the photograph. In the solid pass the same ray reaches a wall in shade. The spray contributes light **in front of the wall**. For the grass, the inspector reports where a straight ray would land without refraction. The actual view blends a bent ray with a reflection. A lens sample can straddle two different leaves even when the centre ray identifies only one.

### 5.1 What to carry into other Loft scenes

1. Start with two views of a recognisable place. Build the overhang and the ground beyond it. Use clay and a range check before changing the illumination.
2. Keep the habitat, surface and support triangles together. The [bedded rock](../../stdlib/domains/bedded_rock.wgsl), [cuticle](../../stdlib/botany/cuticle.wgsl), [sediment](../../stdlib/materials/stream_sand.wgsl) and [water column](../../stdlib/lighting/water_column.wgsl) can be used separately. For a different forest, use its own species, climate and light sources.
3. Keep the existing [directional irradiance](../../stdlib/lighting/directional_irradiance.wgsl) and [partial coverage](../../stdlib/lighting/ravine_canopy.wgsl) where the scene needs broad angular fill. They cannot encode a thin sun path or decide where an opening should be. Test dry stone and a thin blade under the same source.
4. Budget the full schedule before using it elsewhere. The offline check sees 34 modules, 38 scheduled passes, 296.62 MiB of storage tables and a maximum binding of 127.92 MiB, before render targets. A nine-ray film frame expands the five eye passes to 45, for 78 passes total. Additional eye samples reuse the geometry, sun, probes and secondary views. The measurements in this study concern pictures and numerical behaviour. There is no clean comparison of interactive frame times.

The strongest next visual test is the foreground lip at grazing incidence. Larger moss cushions need to interrupt that silhouette. The pool needs smaller isolated points of reflected canopy and more ochre toward the shallows. Keep the current camera and exposure for both tests.
