# Epoch 3 visual audit: Ravine Loft and North Shore v7

**Epoch 3 is a visual regression on both scenes.** The renderer underneath is better and about 3× faster on Ravine. But the lighting is broken, and most of the foliage that carried R6 is gone.

| Scene | Epoch 3 | vs R6 | vs reference |
|---|---:|---:|---:|
| Ravine Loft | **3.9/10** | **−2.4** (6.3) | −4.6 (Ravine 8.5) |
| North Shore v7 | **5.2/10** | **−0.8** (6.0) | −1.3 (Stock v6 6.5) |

I compared against the R6 plates and the full-resolution renders. Coordinates below are native 1280×720 pixels in `epoch_3/renders/*.png`. Causes marked "likely" are inferred; the rest I confirmed in the shader code.

## 1. Ravine Loft: 3.9/10
The arch, sandbar and pool layout are good. Most of the frame is unreadable.

| # | Defect | Where |
|---|---|---|
| 1 | **Crushed to black.** 85% of the left wall is below 3% luma, and 98% in cam1. Mean luma is 0.11, against 0.30 in R6 and 0.27 in the reference. | cam0 (0–560, 0–560); cam1 (0–860, 0–400); cam2 (0–440, 0–500) |
| 2 | **Bare walls.** Smooth melted lumps with moss like icing, where the reference has wall-to-wall ferns and creepers. | cam0 (860–1280, 0–420) |
| 3 | **Waterfall is a flat rectangle.** It has a ruler-straight top, razor-sharp sides, and no plunge mist or foam. One splash sprite shows as a disc. | cam0 (567–622, 345–465); cam2 (558–655, 265–460), disc at (668, 450) |
| 4 | **Moss looks like snakeskin up close and flat green paint at range.** | cam1 (0–620, 500–720); cam2 (885–1085, 293–443) |
| 5 | **Mist shows a screen-door dither pattern.** | cam0 (545–640, 170–330) and (705–800, 365–430); cam2 (540–700, 60–250) |
| 6 | **Reflections break up.** Hard cut-off, orphan blobs, black dashes, and a detached ragged green island. | cam2 (555–660, 465–675) and (912–1105, 598–678) |

Also visible: blocky shadow edges on the sand at cam0 (1180–1280, 660–720).

## 2. North Shore v7: 5.2/10
Trunk shape, composition and depth beat R6. It no longer reads as a rainforest.

| # | Defect | Where |
|---|---|---|
| 1 | **The forest is missing.** Bare poles stand on smooth, lawn-like hills with pink-brown blotches. Foliage covers 30% of the frame, against 54% in v6. | cam0 (690–1190, 0–400); cam2 (200–450, 40–400) |
| 2 | **Black trunks and shadows.** | cam0 (0–250, 0–500); cam2 (0–165, 0–510) and (930–1080, 40–520) |
| 3 | **Fake waterfalls.** White paint drips out of the middle of mossy domes, with no water feeding them. | cam2 (580–667, 500–590) and (628–670, 388–408); cam0 (458–505, 345–375); cam1 (143–214, 457–495) |
| 4 | **Boulders look like green leather buns.** One moss colour and an even orange-peel bump. | cam1 (415–1035, 470–690); cam0 (0–340, 495–720) and (950–1280, 450–600) |
| 5 | **The creek looks like camouflage print.** Hard-edged blobs, contour rings, a rock that reads as a crater, and pale bands around boulder bases. | cam0 (400–600, 440–640), rings (625–800, 525–560), crater (505–640, 622–680); cam2 band (733–770, 640–720) |
| 6 | **The shrine is soft clay.** Drooping roof, near-black posts, a flat lens-shaped flame, and almost no warm light on the rock. | cam1 (580–885, 85–470), flame (713–735, 250–312) |

Also visible: loose square leaves at cam1 (765–910, 85–190), and mist dither at cam0 (380–600, 60–270).

## 3. Epoch 4 fixes, in order of leverage

### Do first: lighting and colour (almost no frame cost)
1. **North Shore ambient is π too dim.**
   - `hp_lit` and `gf_leaf_light` divide by π. Ravine multiplies its ambient by `RS_PI` to match, but North Shore's `indirect()` in `world_passes.wgsl` does not.
   - Multiply only the `cg_indirect_irradiance` term, not the lantern. The cam0 left trunk should go from about 0.034 to 0.12 display luma.
2. **Sunlight never bounces, in either scene.**
   - `cg_return` lights the voxels from the sky only, so sunlit sand and moss give nothing back to the walls.
   - Trace the grid toward the sun, add `SOLAR/π · N·L · visibility`, then run a second bounce. These passes run on load, so they add no per-frame cost.
3. **Ravine's left wall faces away from the sun.**
   - Flip `SUN.x` to `+.29` and thin the crown overhead, not in the camera's view.
   - **Don't fix this with exposure.** The wall needs about 5× more light to reach 0.12, and 5× exposure would blow out the sandbar.
4. **Delete `gf_display_hue_lock` from both finish passes.**
   - It forces every leaf and moss pixel to a hue of 80° or 84°, which causes much of the plastic look.
   - In Ravine cam0, 86% of green pixels fall within 78–86°, against 25% in the reference. Drop the hue target that prompted it, and vary colour by species, age and wetness.

### Then spend the headroom: foliage
5. **Restore R6's plant density using Epoch 3's 3D leaves.**
   - **Ravine:** about 4× the sprays, on the walls, arch and foreground.
   - **North Shore:** layered conifer boughs, sword fern and shrubs that hide the hills completely.
   - **Cost:** Ravine's plants take about 0.37 ms now, so 4× should add roughly 1.1 ms.
   - **Memory is the real limit.** 4× the Flora table adds about 18 MiB, and you are at 74.3 of 75. Store a few spray templates plus placements instead of unique vertices.

### Then the surfaces
6. **Moss:** replace the cell pattern with clumps at several scales, add short tufts along silhouettes, and let bare rock and litter break it up.
7. **Falls:** narrow Ravine's to about 0.95 m, split it into 3 uneven strands, and add a mist column and foam apron. Delete North Shore's `riffle_lip` sheets and use broken foam between stones.
8. **Water:**
   - Fade reflections out where the trace is uncertain.
   - Soften the creek-bed stone edges.
   - Break up the 18 cm wet band in `ri_wet_shelf`; its 1.5 cm cut-off draws the pale skirts.
9. **Mist:** go from 12 to 24 steps and add a depth-aware 3×3 blur. Budget about 1 ms.
10. **Shrine:** crisp roof edges, lighter stone, a softer flame, and visible warm spill on the moss.

## Check the timings before spending
- **The scorecard's pass labels are wrong.** It pairs the 9 every-frame timings with the first 9 of 17 pass names. "seed_pages 15.14 ms" is really North Shore's `waves`, and Ravine's "reduce 1.87 ms" is really `gorge_pass`.
- **Your budget holds for Ravine:** about 9.4 ms remains under the 15 ms p95 limit.
- **North Shore's 4.3 ms is only a subtraction** (19.43 − 15.14) from a contended run. Re-profile it once `waves` is fixed. The likely cause is `ns_boulder()` rebuilding an 18-entry array inside a per-texel loop.

## What to expect
My estimate is that fixes 1–4 get Ravine to about 5.5 and North Shore to about 6. Adding foliage could bring both to 7.0–7.5. **I don't expect 8+ from one epoch.**

Render all three cameras after fixes 1–4, before adding any plants. Epoch 3 shipped without anyone looking at a rendered frame, which is how a mostly black scene passed every check.
