# M09 ship-gate audit: 6.4/10, HOLD

M09 is a real step up from 5.6, but it misses the 6.8–7.0 I forecast.

| | M08 v2 | M09 |
|---|---:|---:|
| Fair | 5.4 | **6.2** |
| Dark | 5.3 | **6.3** |
| Aged 70 | 4.6 | **5.4** |
| 1:1 macro | 6.4 | **7.0** |
| Weta Orc | 6.2 | **7.1** |
| **Overall** | **5.6** | **6.4** |

## Fixes, judged on pixels

| Defect | Status | What I see |
|---|---|---|
| Temple hair gaps | **FIXED** | Temples and parting are filled, but the left hairline is now a hard wig edge. |
| Orc shard | **FIXED** | Gone; the lip is clean. |
| Oral cavity/teeth | **PARTIAL** | Cavity luma fell from 53 to 13. Teeth edges are still faceted and the lower row is grey. |
| Rim specular | **FIXED** | Dark temple p99 luma fell from 115 to 54. Sparkles remain on the Aged shoulder and hairline. |
| Dark roughness | **PARTIAL** | Forehead p99 fell from 195 to 156; it still looks like embossed leather. |
| Lash seating | **PARTIAL** | Inner lashes sit on the lid; centre-to-outer roots still float up to about 1 mm. |
| Iris/sclera | **FIXED** | Fibres are radial and vein loops are gone. Each side now has one lonely squiggle. |
| Cheekbone whorl | **PARTIAL** | Faded on Dark. The Fair smile macro still has a bullseye near (105, 230), almost unchanged. |
| Nose-shadow stairs | **FIXED** | Smooth penumbra. |
| Fill-light glints | **OPEN** | Socket p99 is 69 in both; nose crease went from 76 to 75. |
| Orc mouth seam | **PARTIAL** | Much fainter, but the straight vertical edge remains near x≈408. |

**New in M09:** the brow on the right of frame has a squared-off inner end with a dark smudge near (627, 400), clearest on Fair and Dark. I haven't traced the cause.

## Top 3 to cross 8.0
1. **Hair:** locks still read as overlapping leaves, and the rim-lit side turns to straw-white chips. It needs strand breakup within locks and a feathered hairline of single hairs.
2. **Expression:** the mouth smiles while the eyes stay neutral. Add cheek raise, lid squint and crow's feet. Fix the brick-upper, pink-lower lips and the new lower-lip ripples.
3. **Skin and age:** replace the embossed relief with finer pores and varied roughness. Aged 70 still reads as a tanned 40-year-old with grey hair; it needs jowls, hollow temples, thinner lips and deep folds.

## Telemetry
- **Offline checks:** all pass (6/6 WGSL, 4/4 scenes, 76/76 deterministic passes). However, the eight "Opus invariants" only match source strings. The fill-light check passes while its target pixels barely move.
- **GPU:** Human is 19.8 ms p50 and 26.8 ms p95; Orc is 13.3 and 22.1 ms. Both runs are marked `contended: true`, so neither is a valid ship number.
- **Reference board:** its Loft column shows an older build. Regenerate it with M09.

## Verdict
**HOLD on final sign-off.** Put M09 on the timeline as a work-in-progress milestone, led by the Orc and the Fair eye macro. Keep Aged 70 out of hero placement. Before M10, fix the brow and fill light, then re-profile without contention. I expect 8.0 to take at least two more milestones.
