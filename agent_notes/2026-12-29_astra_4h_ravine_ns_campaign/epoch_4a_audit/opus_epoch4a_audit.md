# Epoch 4A audit: Ravine Loft and North Shore v7

| Scene | Epoch 4A | vs Epoch 3 | vs R6 | vs reference | cam0 / cam1 / cam2 |
|---|---:|---:|---:|---:|---|
| Ravine Loft | **6.0** | +2.1 | **−0.3** | −2.5 (Ravine 8.5) | 6.3 / 5.5 / 6.1 |
| North Shore v7 | **6.7** | +1.5 | +0.7 | **+0.2** (Stock v6 6.5) | 7.1 / 6.8 / 6.0 |

North Shore now narrowly beats stock v6. Ravine has recovered from Epoch 3, but R6 still had better light, mist, moss and falls.

I read both plates, the native renders, the R6 plates and the shaders. I ran nothing on the GPU, so **every timing saving below is an estimate**. Coordinates are native 1280×720 pixels.

## Ravine Loft: 6.0/10
The bamboo, plant variety, sandbar and sightline to the falls are good. The left 40% of the hero shot looks like airbrushed plaster.

**1. Flat light with no real shadows** (`gorge_light`, `ravine_common.wgsl`)
- **Evidence:** the darkest 5% of cam0 sits at 0.159 luma, against 0.031 in the reference. Mean luma is 0.383 against 0.267.
- **Cause:** the constant fill puts a floor of about 0.185 under a grey card. Its `(1.-.68*g.opening)` factor also gives the deepest crevices the *most* light.
- **Fix:** replace that factor with about `.35*(.5+.5*g.opening)`. Aim for a darkest 5% of 0.04–0.06 and a mean near 0.27.

**2. Bleached, smeared near boulders** (cam0 0–460, 290–720)
- **Evidence:** the upper boulder averages 0.60 luma, against 0.19 in the same area of the reference. Foreground pixel-to-pixel contrast is 4.7 against 22.1.
- **Cause:** `hp_footprint` divides by `n·v`, then blurs equally in both directions. On the foreground stone I estimate that wipes out detail below about 1 cm.
- **Fix:**
  - Divide by `sqrt(n·v)` and take two taps along the stretched axis.
  - Raise the moss nap amplitude in `hp_moss` about 3×.
  - Cut rock albedo to about 0.45×.
  - Move existing ferns and tufts onto these two stones, and remove the giant flat leaf at (0–200, 505–610).

**3. Grid of tiles on the moss** (cam1 0–560, 520–720)
- **Cause:** these are shadow-map texels. One texel projects to about 12–17 px there, and the tiles measure 14–15 px. `rav_vis` only smooths its samples where `p.x>.35`, so the left bank gets hard steps.
- **Fix:** use one 3×3 quadratic B-spline filter everywhere. That is 9 loads, against 12 now and 60 on the sandbar.

**4. The falls are four paper ribbons with a zigzag crown** (cam2 555–655, 260–465)
- **Fix the sheet:** return to R6's single streaked sheet at 0.95 m. Take the `sin(14x)` and `sin(23x)` terms out of the lip height.
- **Fix the mist:** the gorge above the falls averages 0.31 luma against 0.45 in the reference. Raise the `slit` and `rim` shaft strengths.
- **Save time:** move the mist march to North Shore's 640×360 `Air` pass, for roughly 0.5 ms off `finish_pass`.

### Can `gorge_pass` lose 0.8–1.0 ms and look sharper?
Probably yes:

| Change | Estimated saving |
|---|---:|
| Draw `botany_pass` **before** `gorge_pass`, so rock behind leaves is never shaded | about 1 ms net in cam0 |
| The 3×3 shadow filter from fix 3 | 0.3–0.5 ms |
| Read moss first and skip the rock texture where moss fully covers it | 0.1–0.3 ms |

- **Try the reorder first.** It swaps two blocks in `ravine_loft.loft`, and the image should match apart from depth ties.
- **These savings overlap,** so don't add them up.
- **Don't add a depth pre-pass.** Apple GPUs already remove hidden opaque surfaces within a pass.

## North Shore v7: 6.7/10
Cam0 is the best frame in either scene. The lantern glow, trunk scale and misty depth all work.

**1. Cam2 is underexposed**
- **Evidence:** 26% of pixels are below 3% luma, and 64% on the right trunk (880–1075, 0–480). Mean luma is 0.12, for a view labelled "sunlit corridor".
- **Fix:** lower the canopy opacity in `inject_cs` from `.295` to about `.20`, and open a sun gap over the riffle. Don't raise exposure.
- **Target:** cam2 at about 0.20 with under 6% black, and cam0 rising from 0.23 to about 0.27.

**2. Sparse, oversized leaves**
- **Evidence:** foliage covers 29% of cam0, against 54% in v6. Large flat diamond leaves dominate the foreground, and the overhead cedar reads as black bamboo.
- **Fix:** halve the near leaf size, triple the sprays, and hide the bare brown bank behind the shrine.
- **Cost:** `botany_pass` is only 0.90 ms. Memory is the tighter limit, so add placements, not unique leaves. 10,000 more cost 0.46 MiB of the 2.06 MiB left.

**3. Boulders look like crazy paving** (cam0 600–970, 400–560; cam1 420–870, 480–720)
- **Cause:** `hp_karst` draws white-veined polygons about 13 cm across. That is limestone, not granite, and it also shows on the shrine.
- **Fix:** remove the veins, keep about 20% of the joints, and add mineral speckle.
- **Shadows:** `shadow()` takes a single bilinear tap, which leaves square flakes of light on the moss. Use the same 3×3 filter.

**4. The creek looks like oil on flat teal**
- **Contour blobs** (cam0 500–760, 600–720): probably `transmit()` choosing one winner from five samples, so neighbouring pixels jump. Blend by `trust` instead.
- **Tan outline around the stones:** it is about twice as bright as the pixels on either side. I haven't confirmed the cause, so view `under` and `reflected` separately before changing anything.
- **Foam** (cam2 450–750, 470–560): hard white camouflage patches. Soften the coverage and stretch it along the flow.
- **Creek bed:** let more gravel show through, as v6 does.

## What to expect from Epoch 4B
- **Ravine:** 7.0–7.4.
- **North Shore:** 7.4–7.7.
- **I don't expect 8.0+ on either in one epoch.** After these fixes, the remaining gap is leaf shape and close-up material detail.

**Order:** do Ravine 1 and 3 and North Shore 1 first, then render all six cameras before touching plants. The moss and rock texture changes are in shared `stdlib`, so check both scenes after each one.

**Timing:** North Shore's 6.86 ms p95 came from a contended run. Re-profile it clean before spending the headroom.
