# Final Epoch 4C verdict

I compared the final plates with the 4B plates and all six native 1280×720 renders. Treat the scores as ±0.3, because this is one reviewer's eye. The overall scores weight cam0 at 50% and cam1 and cam2 at 25% each.

| | cam0 | cam1 | cam2 | Overall | vs 4B | vs reference |
|---|---:|---:|---:|---:|---:|---|
| **Ravine Loft** | 6.7 | 5.9 | 6.5 | **6.5** | +0.1 | −2.0 vs Ravine baseline (8.5) |
| **North Shore v7** | 7.7 | 7.4 | 7.7 | **7.6** | +0.2 | **+1.1 vs Stock v6 (6.5)** |

## 1. Ravine Loft: 6.5
Progression: 6.3 → 3.9 → 6.0 → 6.4 → **6.5**. The gain is within scoring noise.

**Better than 4B**
- **Mist:** the brown, dusty beam over the falls is now a cool grey haze. This is the biggest gain.
- **Waterfall:** it has fine vertical strands and no dark shadow blotches.
- **cam2 boulder:** the hard-edged slab is now a rounded, mossy rock.
- **cam0 bank:** the uniform lime carpet is broken up by broadleaf plants, ferns and olive moss.

**Worse than 4B**
- **Darker, despite the planned shadow fill:** cam0 luma fell from 0.237 to 0.215 (baseline 0.267). In cam2, near-black pixels rose from 13.6% to 15.1%.
- **Colour moved away from the baseline:** in cam0, warm pixels fell from 32.3% to 20.6% (baseline 33.3%). Emerald rose from 7.5% to 13.4% (baseline 2.5%).

**Still holding it back**
- **cam0:** there is no glowing canopy gap or backlit foliage. The new broad leaves look like flat teal cutouts, and the upper-left rock is a blurry smear.
- **cam1 (weakest):** moss is a stretched, smeared texture with no real depth. A hard crease crosses the foreground rock, and a pale sliver shows at the waterline.
- **cam2:** the right third is nearly black, and the falls and their reflection look like pasted strips.

## 2. North Shore v7: 7.6
Progression: 6.0 → 5.2 → 6.7 → 7.4 → **7.6**. This just misses the 7.7–8.0 target.

**Better than 4B**
- **Boulders:** the stacked horizontal banding is mostly gone, so they read as solid granite.
- **Lantern:** the chalky, overexposed stone is now a believable mid-grey, and the flame stands out.
- **Water:** the riffle is softer and less streaky, and dark ripple noise is reduced.

**Still holding it back**
- **cam0:** bark is stretched, a bare tan slope shows through at upper right, and the creek is murky.
- **cam1:** the lantern roof is faceted, its pedestal is still pinkish, and dark speckle remains on the water.
- **cam2:** the diamond-shaped foreground leaves are obvious polygons. Some stems break into dots, and a dark swirl remains in the creek.

**Against Stock v6:** v7 clearly wins on depth, mist, water, lighting and lantern. v6 still has denser, more natural fern foliage. The two use different framing, and v6 is a 540p still, so the +1.1 is not a controlled comparison.

## 3. Engineering verdict
**North Shore v7 is ready to replace v6, subject to your own look at it. Ravine Loft proves the architecture but not visual parity.** It only ties Stock v6.

Some of the claims need tighter wording:

| Claim | What the evidence shows |
|---|---|
| North Shore 9.41 / 10.74 ms | Confirmed: 60 frames, uncontended. It fits 60 Hz, but every frame misses 120 Hz. |
| Ravine 8.02 / 10.17 ms | The numbers are right, but the receipt says **`contended: True`**. Don't call it clean, or claim a speedup over 4B. |
| 100% identical SHA-256 | Confirmed for **cam0 only** in each scene. The final renders have no cam1 or cam2 repeats. |
| 18/18 `det: true`, 0 B shmem | Confirmed for both scenes. |
| 0 LOC in `crates/` | No sign of `crates/` edits from this work. Uncommitted `loft-passes` changes from 21 December are in the tree, so keep them out of this commit. |
| 4,063 / 3,939 LOC | These come from the worker reports; I did not recount them. Against Ravine's 8,130, that is about **2.0×** smaller, not the scorecard's 2.37×, which counts only four shared modules. |

**Next steps**
1. Rerun the Ravine profile uncontended, and add cam1 and cam2 repeat renders.
2. Stop tuning Ravine's colours. The missing two points are mostly light and geometry: an open canopy gap, light through leaves, brighter shadows and real moss depth.
3. On North Shore, fix the cam2 leaf shapes first, then the bark.
