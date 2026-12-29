# Epoch 4B visual review

**North Shore v7 is a strong finish at 7.4 and beats Stock v6 by 0.9. Ravine is not there yet at 6.4: its hero shot is good, but cam1 and cam2 hold it back.** I scored from the native 1280×720 renders and zoomed crops as well as the plates. The R6 and E3 scores are yours; I only re-viewed the E4A plates.

## 1. Ravine Loft: 6.4/10

| cam0 | cam1 | cam2 | Mean |
|---:|---:|---:|---:|
| 7.0 | 6.3 | 5.8 | **6.4** |

**Progression:** R6 6.3 → E3 3.9 → E4A 6.0 → **E4B 6.4**, against the reference at 8.5. That is +0.4 on E4A, only +0.1 on R6, and 2.1 short of the reference. It also misses the lane's own 7.4–8.2 target.

**What improved dramatically**
- **Rock:** the white cracked-paving veins are gone, and it now reads as stone.
- **Light:** cam0 mean luma fell from 0.38 to 0.24 (reference 0.27), so the gorge finally has depth and dappled sun.
- **Foreground:** cam0's blurry moss slab now has real ground cover.
- **Waterfall:** three separate ribbons became one sheet.

**Top remaining flaws**
1. **Falls and shaft, the focal point of every camera:**
   - The waterfall is a near-rectangular slab with clipped top corners and hard-edged shadow bands across it.
   - The shaft is an opaque brown column that looks like dust. The reference has cool, humid mist.
2. **Close-range rock and moss (cam1, cam2):**
   - Moss looks like airbrushed fur, and the cam2 boulder has a faceted outline with stretched texture.
   - A smeared hedge sits on cam2's right bank.
   - Measured sharpness is 0.067 and 0.054, against 0.154 for the reference.
3. **Crushed shadows and uniform greens:**
   - In cam2, 13.6% of pixels are near black (reference 4.8%).
   - The cam0 ground cover is one lime carpet of tiny jagged chips. The reference has varied fern shapes and olive-gold moss.

## 2. North Shore v7: 7.4/10

| cam0 | cam1 | cam2 | Mean |
|---:|---:|---:|---:|
| 7.5 | 7.2 | 7.4 | **7.4** |

**Progression:** R6 6.0 → E3 5.2 → E4A 6.7 → **E4B 7.4**. That is +0.7 on E4A and +1.4 on R6.

**Head-to-head with Stock v6 (6.5): v7 wins by 0.9 overall, and by 1.0 on cam0 alone.** The v7 images are 1280×720 shrunk to 960×540, while v6 is native 960×540. That supersampling may account for 0.1–0.2 of the lead. The framing also differs.

- **v7 wins on:** light, depth, mist, water clarity and lantern glow.
- **v6 still wins on:** natural olive moss, weathered lantern stone and convincing fern shapes.

**What improved dramatically**
- **cam2:** it went from nearly unreadable (luma 0.12) to the best composition of the set (0.25), with a misty sunlit corridor.
- **Boulders:** the cracked-tile pattern is gone.
- **Creek:** the bed and pebbles are now visible.

**Top remaining flaws**
1. **Water:** broken black squiggles appear in the reflections in cam0 and cam2. The cascade is translucent white streaks with no volume.
2. **Foliage up close:** cam2's overhanging leaves are flat diamond polygons, and thin stems break into dotted lines.
3. **Materials:** the lantern is chalky and too clean, the boulders look like smooth stacked tyres, and the bark is smeared vertically.

## 3. Is this a strong finish?

**Performance: yes, but not certified.** Both scenes fit a 60 fps budget with about 6 ms spare at p95.
- Both runs are flagged contended and cover only 45 frames.
- The profile files don't record resolution or camera.
- You need one clean exclusive run before quoting these numbers.

**Code economy: good, but the published figures disagree.**
- **Ravine:** 4,063 against 8,130 is **2.0×** smaller. The scorecard says 2.37× because it counts only four shared modules. It is also 2 lines under its 4,065 cap.
- **North Shore:** the 1.51× saving covers scene files only. v7's full 3,916 is larger than v6's 2,253 unique scene lines, and v6's full dependency total isn't in the scorecard.
- **`crates/`:** the 0 LOC claim looks right. The uncommitted `loft-passes` changes date from 21 December and concern caching.
- **VRAM:** the scorecard says 2.5 and 4.4 MiB, while the lane reports estimate about 73–74 MiB for each scene.

**Recommendation:** close North Shore, and give Ravine one more short pass in this order:
1. Taper and fray the waterfall edges, and soften the shadows falling on it.
2. Make the shaft cooler, thinner and less opaque.
3. Lift the shadow fill in cam2 and on cam0's right bank.
4. Vary the ground cover's hue and scale, and shift the moss towards olive.

I estimate that brings Ravine to 6.8–7.0. Going further needs better rock shapes and close-range moss, which is more than polish. For North Shore, the only quick fixes I'd still make are the reflection squiggles and a darker lantern.

Both scene folders and the new shared modules are still untracked in git, so commit them before any further work.
