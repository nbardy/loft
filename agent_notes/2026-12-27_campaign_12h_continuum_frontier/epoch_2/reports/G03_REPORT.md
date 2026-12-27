# G03 · What survives a change of light?

**Hold library changes.** The clearest shape discrepancy is the Orc’s viewer-right cheek and jaw. The most repeatable surface discrepancy is 2–10 mm color variation, but its direction reverses on Elba. Only fine log contrast passes the amplitude screen. **None of the five gains reduces registered spatial error on held-out subjects.**

[Residual atlas · 3289 × 2558](g03_photo_residual_atlas.webp) · [Masks and matches](support_g03.webp) · [Measurements](metrics_g03.json) · [Five hypotheses and all folds](missing_primitives_top5.json) · [Methods and replay](METHODS.md)

## Where the mismatch lives

Each pair uses one local reference and one archived 1024² Apple M4 Metal image. A02 E01 supplies the two humans and C02 supplies the three creatures. The last reference is mirrored to align yaw. There are **323 reciprocal DINOv2 pairs** and **87,527 common pixels**. Pixel counts describe coverage only. The experiment has five subjects.

| Reference | DINO pairs | Common px | Shortest Y / chroma, mm | Meso chroma RMS, ref / Metal | Spatial residual / floor |
|---|---:|---:|---:|---:|---:|
| Elba | 69 | 19,721 | 1.67 / 2.61 | .053 / .073 | .085 / .034 |
| Hemsworth | 97 | 26,944 | 1.63 / 1.77 | .049 / .030 | .056 / .039 |
| LOTR Orc | 125 | 37,026 | 2.08 / 4.16 | .091 / .048 | .103 / .062 |
| Uruk-hai | 11 | 854 | 1.66 / 3.32 | .173 / .089 | .160 / .102 |
| Cave Troll | 21 | 2,982 | 2.51 / 4.39 | .132 / .020 | .135 / .099 |

Chroma is the pair of log R/G and B/G differences after fitting illumination. The last column compares the **registered chroma fields**. Their difference can exceed the difference of their RMS magnitudes. The atlas bars combine five channels on a separate normalized scale. All wavelengths use the projected Metal carrier. No photo supplies independent physical scale.

* **Elba and Hemsworth.** The lateral midface accounts for 32% and 35% of within-mask macro energy on 20% and 23% of the area. Increasing color variation for both would move Elba farther from the reference. Neither human’s large-scale diffuse amplitude gap clears its floor.
* **Orc.** The orbital strip carries 25% of macro energy on 15% of the area. The carrier extends **6.35 mm farther outward at the right cheek hollow and 17.32 mm at the right jaw**. The respective projected excess ranges are 2.08–11.02 and 13.07–21.57 mm under the camera, scale and registration checks. Verify the contour in an independent pose before sculpting. The macro normal residual also clears its floor, .190 versus .122 in unit-normal chord length. Its overall amplitude difference is only .020. A uniform normal gain misses the location of the discrepancy.
* **Uruk-hai.** The two small patches of exposed hide have only 359 effective pixels after weighting. Paint, deposits and a 41.6° fitted yaw mismatch prevent a whole-face inference. Shape stays **OPEN**.
* **Cave Troll.** The lateral region contributes 93% of macro energy on 80% of support. The single-view contour fit misses by 33.2 chart px RMS. Shape stays **OPEN**. The blue cast and tiny visible area limit pigment interpretation.

## Which operators deserve a test?

Rank is the signed reduction of **band-amplitude loss** above nuisance variation, among families with residual support. Share is a fraction of the surviving normalized amplitude budget across eight disjoint channel/band groups. Net is the worst-case credited reduction as a percentage of that same budget. Spatial is the independent nominal loss reduction for the exact registered field under the same linear gains. Negative means worse. The equations and individual falsifiers are in the [ranking](missing_primitives_top5.json).

| Rank | Mathematical operation | Band | Share | Net | Spatial | G04 decision |
|---:|---|---|---:|---:|---:|---|
| 1 | Redistribute a positive lobe at fixed mean | All resolved | 51.87% | +3.86% | −59.14% | OPEN. Isolate specular energy first |
| 2 | Scale band-limited log contrast | Micro subset | 7.81% | +1.65% | −27.43% | Provisional for power only |
| 3 | Modulate diffuse luminance at fixed ratios | Meso | 0.56% | −0.29% | −55.43% | OPEN. Only Uruk clears the amplitude floor |
| 4 | Redistribute low-frequency diffuse energy | Macro | 1.34% | −0.91% | −62.77% | OPEN. Only Orc clears it |
| 5 | Scale log-chromatic covariance at fixed Y | Meso | 18.66% | −12.68% | −60.85% | OPEN. Opposite signs rule out a shared gain |

The omitted macro color operation accounts for 19.75% and loses 13.87% of the budget. Neither geometric gain has qualifying amplitude evidence. The large positive-lobe share includes bright diffuse edges. Its unfiltered nominal amplitude loss **rose 14.50%**, so a blanket gloss increase fails.

**Test fine contrast first under matched optics.** In the three resolvable cases a 2× gain cut nominal amplitude loss by 53.54%. Only Hemsworth and Uruk retained positive credit after stress. Blurring Elba by 0.6 chart px reduced reference RMS from .0268 to .0178 against Metal .0138, making 2× too strong. All three spatial micro fields fail their noise floors. The observable interval is roughly 1.63–2 mm at best. Individual pores, vermilion lines, flaking paint and real roughness remain **OPEN**. Orc and Troll have no jointly resolved micro interval.

G04 should freeze gains, use lossless pairs with matched blur and independent lamps, and require **≥15% improvement on each of two new subjects** above the floor. Score direct band fields alongside power and reject regressions in the untargeted channels. No new primitive is approved by this atlas.

## Why the uncertainty matters

The same GNM and shading inversion on Metal frames missed known geometric normals by median 11.17°, 5.73°, 5.43°, 2.31° and 6.37° in row order. The two-key neutral solve worsened the three creature medians from 5.92° to 6.54°, 1.22° to 5.61° and 5.43° to 7.88°. The known-albedo Lambertian control had .027–.034 linear RGB RMS error. A single photo cannot supply photometric stereo or unique albedo.

BioSkin.pt ran only on the human pairs. Of the common pixels, 18,938 and 26,894 passed both D65 reconstruction masks. On 243 known synthetic parameter tuples the linear RGB MAE was .0243, yet melanin and blood fraction RMS errors were .0676 and .0764. Physiological inference remains **OPEN**. No creature or paint pixels entered BioSkin.

The 27 cases include scale, ±2 px shifts, ±15° SH rotations and independent blur. Nominal mutual-match errors after registration are 6.6–9.7 chart px RMS. The translations probe local sensitivity and cannot certify true correspondence. Human VP8 captures and JPEG references retain codec uncertainty. A [fresh readback](readback.log) was unavailable in the sandbox. No GPU timing or independent likeness claim is made.

[Protocol and corrections](PROTOCOL.md) · [Field archives](evidence/) · [Verification](verification.log). All outputs are offline. No runtime shaders, scenes, model weights or tracked sources were changed.

