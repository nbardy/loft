# Head portraits shared board

## Cycle 3 integration

Merged c3TranscendSkin `029d6345` and c3Stylized `50d8ec0f` (including `0234f36c`) on `2ab1105f` without conflicts. The production sources match both lanes byte for byte. The changes share the GNM cage, two topology tiers and parameterized materials across s0–s4.

| Area | Integrated behavior |
| --- | --- |
| Skin and shape | Cook #1 separates direct and diffuse returns for pores and creases. Cook #3 filters the glints in two stationary fields for skin and lip films. The age curves drive tissue loss, descent and creasing between 8, 24, 58 and 90 years. A CPU calculation at 0.01-year intervals reproduced all four anchors and found all three curves monotone. |
| Groom | Locks share tuft motion and transfer projected width between strands as the camera moves. Coil posing now samples the hair volume at each control point and packs visibility with radius. The linked pose and ribbon stages use six and two storage buffers respectively. |
| Finish | `style=0` keeps the photographic path. `style=1` uses cel shading, contours, reflected eye highlights and hair bands. Intermediate values blend in linear HDR. Clay and audit views bypass the adapter. The extra RGBA16F plate costs 8 MiB at 1024². |
| [Eye locks](../2026-12-29_heads_8h_ines_nobody_expedition/audits/EYE_BREAKTHROUGH_LOCKIN.md) | Preserved the 18–25° keys, rectangular 55% hot core, (42°, 14°) bounce card at visibility 1, transmitted iris floors with warm socket AO and fitted lids in `SceneOpticalBuf[3]`. The optical library, lamp angles, lid and card functions, rig and baker match the base. All 20 packed lid fits passed. |

### Verification

- Registered `stylized_portrait` as the 14th direct library and linked both style paths in the unified fixture. An initial scratch run without the workspace `Cargo.toml` resolved an older groom schedule and passed with only 57 passes. Restoring the workspace marker brought back `dg_invalidate_bake`, `dg_prepare_bake` and `dg_patch_blocks`. The gate now rejects that 57-pass report and checks for the linked fiber and style functions.
- The prebuilt Loft CLI passed `wgsl-check --forbid-holes --json` on 14 stdlib roots, six scene modules, six fixture shaders and seven further dependencies (33/33). All 17 files affected by edits or imports are covered. WGSL lint with `--strict-groups --require-naga`, all five fixture scenes and all eight Wave 2 targets passed via `run_heads_wave1_gate.sh --cycle1 --require-naga --with-wave2`.
- `loft check --offline --precision f32 --json scenes/head_hero_v2/main.loft` reported 60/60 deterministic passes and zero diagnostics. The 1024² f32 `vulkan-rtx` deterministic bundle peaked at six storage buffers including parameter bindings. Only groom used shared memory, with 1,024 B per scan, 5,132 B for raster and 2,568 B for replay.
- Rebuilt the five tables and five archives in private scratch with `generate_wave1_manifest.py --cycle1 --asset-root ~/git/loft`. Archives measured 55,447 B each for s0, s1, s2 and s4 and 84,359 B for s3. All ten packed sweeps kept positive projected areas and at least 0.14997 mm of eye clearance. Minimum frontal separation excluding ears was 5.0988 mm.
- Zero holes or specialization declarations in the portrait graph or linked bundle. No PNGs, character meshes or `crates/` edits added. A scan of 1,411 tracked WGSL files found four unchanged specialization declarations outside the allowed paths in `corpus/seeds_v2/08_override_kernel.wgsl` and `corpus/seeds_v2/10_hero_post.wgsl`.
- All four offline runner tests passed. The standard dry run planned 216 paired jobs and 20 profiles. A separate dry run propagated style values 0, 0.5 and 1 for every subject. Both made zero cloud calls. Web access was disabled, so the remote Rust build, live RTX image comparisons, timings, visual scores and rental teardown remain unverified.

## Cycle 2 integration

Merged c2Skin `6a808a25`, c2ShapeHair `3d4d1c3e` and c2Scene `96c62f35` on `d037b890` without conflicts. The three lanes keep the shared GNM cage and the same two topology tiers. The expected pass count and resource peaks stayed at 60 passes, six storage buffers per stage and 5,132 B of groom shared memory.

### Decisions and fixes

| Area | Decision |
| --- | --- |
| Skin | Use 0.010 mm cell relief and 0.032 mm pits. Fade them out at 0.260 and 0.189 mm/px respectively and transfer the missing slope power with 1 − k². Increase the two larger mottling bands by 25% and let grooves widen both GGX lobes. Above 0.35 melanin optical column, continue absorption from the last two calibrated samples with a Beer–Lambert curve using the same eight LUT reads. |
| Shape | Keep the 22 mm orbital exclusion, 0.35 mm exterior globe guard, 316 mm Orc brow cutoff and final lid contact. The rig still pins every nonzero lid weight. A separate exterior weight now lets the fragment shader resolve the tarsal shelf and tear trough. Refine the alar, philtrum, malar and jaw normals there. Perioral and marionette folds ramp from ages 52 to 58 and remain off on s2. |
| Groom | Place roots along the tilted lid chord and exclude the socket back wall. Taper the J curl and lateral brow. Use 22–34 µm lash and 34–52 µm brow radii on s1. Drive the jaw coat from root deposits and tint it where the ray finds fibers. Share the opposite fill and warm bounce across hair paths. Keep the 38,000 × 72 ribbon draw. |
| Scene | Warm the key to (1.038, 0.988, 0.942), neutralize fair fill and compress fair highlights at 1.40 and 0.65. Register cheek flush and trough oxygenation to their own anatomical frames. Retune s0 gloss, s1 lip values, s3 olive tint and s4 oil. Limit lip pigment mix to 0.78 and wet coverage to 0.34. Set sharpening to 0.26 and skip its kernel on raw plates. |
| [Eye locks](../2026-12-29_heads_8h_ines_nobody_expedition/audits/EYE_BREAKTHROUGH_LOCKIN.md) | Preserve 18–25° keys and 14–17° fills on shaded rigs, the rectangular 55% hot core, the (42°, 14°) card at visibility 1, transmitted iris light with warm socket AO and subject/expression lid curves in `SceneOpticalBuf[3]`. Clay studies keep their original directions. |
| Verification | The fixture now uses its own scoped RTX runner and checks the manifest, transfers, repeats, profiles and rental teardown before scoring. Checking imports individually exposed an undeclared `dfg_lookup` dependency in OpenPBR that its callers supplied. Added the direct DFG import and extended the gate to check every dependency independently. Existing callers retained their shader hashes across that fix. |

### Offline evidence

- Re-baked the five tables and five archives with `generate_wave1_manifest.py --cycle1 --asset-root ~/git/loft`. The existing 216-job comparison uses the `manifest_c1.json` name. The atlas manifest supplied six missing source links. Archives were 55,447 B for s0, s1, s2 and s4 and 84,359 B for s3. Minimum frontal separation excluding ears was 5.0988 mm. All ten packed sweeps retained positive projected areas and at least 0.14997 mm lid clearance.
- The prebuilt Loft CLI passed `run_heads_wave1_gate.sh --cycle1 --require-naga` and all eight Wave 2 targets. `wgsl-check --forbid-holes` passed 19 production roots, six fixture roots and seven additional dependencies. The deterministic f32 bundles and `loft check --offline --precision f32 --json` passed all five fixture scenes and all 60 portrait passes with zero diagnostics. Only groom uses shared memory, with 1,024 B for each scan, 5,132 B for raster and 2,568 B for replay. The linked maximum is six storage buffers per stage. No portrait specialization keywords, PNGs, per-character meshes or changes in `crates/`.
- A CPU reproduction of triangle weighting and quantized root selection accepted 19,380 of 19,380 brow and lash bindings across both tiers, including 134 that needed a retry. Both eyes had upper and lower lash roots on every subject and tier. All 20 fitted eye curves had samples in both canthi, both iris halves and both scleral regions.
- The repository-wide standalone scan checked all 1,410 tracked WGSL files against the base. All 22 files affected directly or through imports passed. One previous failure cleared and none appeared. Outside this graph 1,002 pre-existing failures remain, including 636 legacy templates, 365 other diagnostics and a Naga writer panic on `stdlib/render/pbr_rt_reflect.wgsl`. Four pre-existing specialization declarations in two `corpus/seeds_v2` examples are outside the editable scope.
- All four socket and teardown tests passed. The offline runner planned 216 paired jobs and 20 profiles with zero cloud calls. The receipt checker rejected the dry run as live evidence. Web access was disabled, so no rental, Rust build, render or live teardown receipt was produced. Eye appearance, groom coverage, repeatability, zoom and yaw stability, tier normals, visual scores and the 9/10 ms p50/p95 targets still require live RTX results.

## Cycle 1

Integrated Skin `a4ced672`, Shape `e0eb9d00`, Hair `dd106882` and Scene `5cedd66b` on `b255e589`. The Director prioritized restoring visible hair before judging frame time, retaining spatial variation in highlights, splitting relief by scale and protecting the five eye locks.

### Findings from the 20 reports

- **Skin** — g01 found undersampled pores, g02 excessive oil, F0 and unclipped rim light, g03 weak dermal color variation and g04 a painted lip edge and only 0.4° of hue shift from bilirubin alone. g05 favored the 1024 atlas with 64× moment scaling. g06 traced pigment bias to recipes and cleared the KM lookup.
- **Shape** — g07 identified drift between fixed sockets and scaled face and neck landmarks. g08 traced weak planes to the 0.16 gain. g09 found weak s1 brow, alar and lip definition. g10 flagged the Silvan ear axes, Orc cheek and scar, and Elder chin pinch. g11 found mismatched fold heights and normals. g12 limited collision evidence to the baked grin and snarl range.
- **Hair and eyes** — g13 isolated a coil draw that could freeze at three vertices and overlapping tile depth and replay storage. g14 found excessive root paint, thin coil rims and locks crossing the skull. g15 flagged silent capacity drops. g16 confirmed all five optical locks.
- **References and review** — g17 found the fair portrait cooler and glossier than Nobody. g18 found waxy highlights and a grey rim against Ines. g19 rejected hairless timings and called for raw plates, grazing and tier tests. g20 favored shared GNM topology and recipe parameters across all five subjects.

### Director decisions applied

| Area | Integrated changes |
| --- | --- |
| Skin | Modulate both GGX widths with sebum and grooves, targeting 0.18 and 0.44 narrow alpha on dark plateaus and valleys. Cap the dark T-zone multiplier at 1.02 (s1 uses 0.98). Clip key, fill and rim together on both lobes. Tint grazing light from local chromaticity. Keep 31-band KM calibration, set s3 blood to 0.016 and SSS to (0.82, 1.12, 0.66), and mottle tints at 24 and 7.5 mm. Separate feathered lip pigment from inset wet coverage with clip 2.35. |
| Detail and shadows | Evaluate zero-mean C2 grooves at 0.40 mm pitch and 0.18 mm pits in rest space. Use the major pixel axis for detail and glints, transfer (1 − k²) of estimated slope variance and lower atlas frequencies. Interpolate shadow comparisons with at least 1.5 texels of PCF radius. Allow grain and sharpening to be disabled. |
| Shape | Register eye, face and neck separately. Reserve mesh relief for broad planes outside 22 mm from the eye. Evaluate sub-2.5 mm folds and the orbital-guarded scar per fragment. Expand the lip seal to (30, 9.5, 25) mm, guard exterior skin by 0.35 mm and solve lid contact last. Smooth Elder chin deltas off the lips, sweep the Silvan ear, refine malar and jaw planes, tuck the Orc cheek and keep its torus above 316 mm. |
| Groom | Revalidate cached subject, tier, metadata and deposits independently of clay. Read unsigned topology headers and numeric float corner IDs. Split mass, block and prefix passes. Publish solid extents with atomic max in slot 7 and count drops in slot 5. Separate tile depth from replay flags. Draw 38,000 × 72 vertices with runtime recipe selection. Fail the groom probe on empty roots, missing coverage, overflow or drops. |
| Hair | Reduce analytic root blend from 0.62 to 0.35. Use elliptical tusk exits, tuft and part masks. Give s1 crown coils 10.5–16.5 mm length, 1.85 turns, 0.72 minimum silhouette factor, 0.52 extinction and metric depth weighting. Ramp skull clearance, tuck locks behind ears, repel braid spines, anchor the chignon and cap portrait bundles at three. |
| [Eyes](../2026-12-29_heads_8h_ines_nobody_expedition/audits/EYE_BREAKTHROUGH_LOCKIN.md) | Preserve 18–25° keys, rectangular 55% hot cores, the (42°, 14°) card at visibility 1, transmitted iris floors with warm socket AO and fitted subject/expression lid curves in `SceneOpticalBuf[3]`. Pin every nonzero lid weight. |

### Evidence and remaining checks

- All 19 production WGSL roots passed with zero holes, errors or specialization keywords. All 60 passes reported deterministic execution. Peaks were six storage buffers per stage and 5,132 bytes shared in groom only. The largest archive was 84,359 bytes. Six missing atlas links resolved through the asset manifest.
- Packed CPU sweeps across both tiers had positive areas, 0.14997 mm minimum eye clearance and 4.85 mm or greater pair separation. The topology check found 23,118 and 92,472 skin triangles. A CPU reproduction of quantized root selection accepted all 480,580 binds across the two tiers. Each tier has 37,800 s1 coils. The largest straight groom uses 389,860 of 424,000 solid segments.
- The runner dry run accepted 216 jobs. RTX coverage, repeatability, eye alignment, post-rig motion, shimmer and timings remain unmeasured. Require visible fibers, zero overflow, Path A raster above 0.15 ms and total p50/p95 at most 9/10 ms. Raw skin targets include zoom drift ≤2%, yaw flicker ≤1.5%, s1 contrast ≥0.45 and roughness deviation ≥2.5× baseline.
- The external runner failed three of four separate teardown tests. It lacks `SPURT_PREFIX` and accepts a malformed instance list as empty. All four tests pass with the runner from `55c33dd1`. Resolve this mismatch before relying on a zero-spend receipt.
