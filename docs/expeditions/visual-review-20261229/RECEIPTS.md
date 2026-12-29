# What survived the review

Loft, 29 December 2026. Source frozen at `aee3fe733840dc089c3be75b5881054b556b0ffc`. The saved RTX evidence accompanied the [handoff](../../../agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/FINAL_NATURE_HANDOFF.md). Local experiments used source snapshots in [the study directory](../../../out/studies/expedition-review-20261229/) and the existing primary checkout's `target/lab/loft`. No production scene, shader or Rust edits.

## 01 · Masked selection

Two fresh image-only model reviewers split 25 full-sized captures by subject. A third independently looked at nine of the same images and all ten masked bark tiles. A fourth reviewed the bark alone. A fifth saw the eight enclosure trials. Their briefs omitted score claims, version names, costs and implementation details. They are related models and have no human votes. This screens hypotheses. The samples cannot support a population estimate, a comparison with a published benchmark or claims about motion. Our explicit judgments below are editorial.

| Group | Image-only order | Visible issue still unresolved |
| --- | --- | --- |
| Gorge approach | G0A Fern Bank, G0B Wave 3, G0C Stage A | Fern Bank frames the falls with shaded banks. Its foreground sparkles. Both others compete with a blank sky. |
| Gorge bank | G1A Wave 3 over G1B Stage A | The warmer shore conveys depth. Repeated pink flowers and tuft rows expose the generator. |
| Gorge waterline | G2B Wave 3 over G2A Stage A | Spray and rock light improve. Pole-like bamboo, a barren sand mound and a reflection cutoff remain. |
| North Shore approach | N0A Wave 3 over N0B Stage A | Good lantern and mist. The left trunk loses on material plausibility. |
| North Shore lantern | N1A Wave 3 over N1B Stage A | Carved eaves work. Flame symmetry and the pedestal rock weaken the close shot. |
| North Shore stream | N2B Wave 3 narrowly over N2A Stage A | Creek depth improves. Ring foam, repeated rounded rocks and an abrupt reflection boundary remain. |
| Two portraits | P0B and P1B over their A controls | Visible age and hair variation. Dry eyes and regular bright hair wires remain. |
| Two eyes | E0A and E1A over B | The iris improves. Wet margins and lid contact fail, especially in shadow. |
| Two smiles | S0A and S1A over B | More plausible cheek motion implied by the stills. Dark teeth and slit-like mouth openings remain. |

The third reviewer agreed on the approach and portrait winners. All six winning head files are t1. Those comparisons change multiple systems together. The other judge's earlier [Stage A assessment](../../../out/expedition_4h_nature/eval_stageA/opus_stageA_audit.md) admits seeing prior ratings. Its 8.5 applied to Fern Bank. No result here establishes an 8.5–9.0 score for the new work.

## 02 · Four bark treatments

North Shore, 1280 × 720, Metal, f32, det-only, tier 1, animation and time zero. Each treatment has cam 0 and cam 2. Only the bake and the exposed-rind mask vary. All local timings were excluded. The cam 0 repeat has the same decoded pixels and PNG SHA-256 prefix `21db420039b5`. The [prediction](../../../out/studies/expedition-review-20261229/predictions.txt) fixed the camera, sample box and thresholds before rendering.

| Treatment | W0 / W2 hidden IDs | Gray proxy in left crop | Mean absolute RGB change from control, 8-bit |
| --- | --- | ---: | ---: |
| Current | C and E / D and E | 23.36% | 0 |
| Weather plus palette | A / A | 25.78% | 4.09 |
| Narrow exposed lip | D / C | 4.30% | 8.15 |
| Both | B / B | 5.65% | 11.34 |

The [bake](../../../stdlib/materials/continuum_nature_bake.wgsl) uses 41 × 92 and 14 × 47 mm weather and flake cells. Change the horizontal spacing by ÷3 and vertical by ×2.5. Use the two proposed bast endpoints (0.11, 0.052, 0.028) and (0.17, 0.082, 0.044). This tests frequency and palette as one package. The handoff also calls for narrowing the exposed mask. The separate [shoulder experiment](../../../stdlib/materials/continuum_bark.wgsl) changes the cedar branch from `max(.64 lip, flank)` to `max(.85 lip, .12 flank)` while keeping the underlying cut geometry. These two weights are our trial values. Cleft depth stayed fixed. The mask also feeds material roughness and later tint.

Count pixels in x 8…189, y 12…231 inclusive with R ≤ 1.14G, G ≤ 1.40B, B > 0 and mean RGB ≥ 32. This counts groups of displayed colors only. A dark brown smear can pass it. The combined intervention reduces the count by 76% relative to control. Narrowing the mask alone reduces it by 82%. Both image-only reviewers preferred the combined treatment, one only marginally on cam 2. Both tied the hidden duplicates within each row. Both objected to the circular knot and lack of broken structure. The treatment with the lowest gray count did not win. Preserve both as controls.

The [previous resolution comparison](../../../out/studies/bark-20261229/index.html) used a different snapshot with specialized shader constants. Moving from 512² to 1024² added 80 MiB for four materials and changed the left crop by 0.415/255. Do not mix that control with this one.

## 03 · Donor configuration and portability

The [closeout shader](../../../stdlib/lighting/canopy_bake.wgsl) removed per-scene GI overrides when fixing material specialization. Compare `git diff c8f6259b aee3fe73 -- stdlib/lighting/canopy_bake.wgsl scenes/north_shore_v7/north_shore_v7.loft scenes/ravine_loft/ravine_loft.loft`. Both use a 50/50 blend of the same two donor directions. North Shore originally used 72/28 and still gets 0.42 rear transmission through a dedicated entry point. Ravine originally used 78/22 and 0.35 rear transmission, now zero. Direct sun is a separate path.

Replacing just the eight GI constants with their scene values moved full-frame mean absolute RGB by **4.91** in North Shore cam 0, **2.06** in cam 2 and **1.80** in Ravine cam 0. This confirms impact, with no claim that the old values are better. Current [canopy gather](../../../stdlib/lighting/canopy_bake.wgsl) stores one RGB bounce plus directional sky opening. Fern Bank projects 48 samples into nine coefficients. Those are different light representations.

The stock North Shore loaded on this Mac. Stock Ravine exited 6 with [Metal rejecting global constructors](../../../out/studies/expedition-review-20261229/ravine.log). Recreating the identical Plunge values locally and using their literal members in constant bounds allowed rendering. Both sides of every local Ravine comparison use this workaround. [Nature fixture](../../../out/studies/expedition-review-20261229/fixture-nature.log) and [GI fixture](../../../out/studies/expedition-review-20261229/fixture-gi.log) were absent from a clean checkout. Primary-only copies failed E520 on removed CN_SLOTS and CG_BACKLIT_TRANS. During this review, commit `877be0f8` added corrected fixtures to main and removed those stale override requests. The earlier E520 results apply only to the old copies. Neither offline validation nor the fixture commit addresses the device-specific constructor failure.

## 04 · Keep the performance claim narrow

The [RTX files](../../../out/expedition_4h_nature/eval_w3_leap/) identify a 4080 Super and mark contention false. T1/T2 medians from 60 GPU samples are 7.072/7.078 ms for North Shore and 8.155/8.185 ms for Ravine Loft. Fern Bank's fast profile has 30 samples and a 21.595 ms median. The handoff's slightly different p50s use upper middle samples. The two RTX repeat pairs have identical PNG hashes with prefixes ffb9d47f1249 and 8e01b3e93dd4 respectively. That is a same-configuration check. It cannot establish equality between devices, speed superiority over WebGPU, or an uncontended M4 budget. 1024² is an atlas side. The frames are 1280 × 720.

## 05 · The portrait and paper claims

The [Tier shader](../../../out/tier_pyramid_v1/tier3_optics/tier3_voronoi_skin.wgsl) computes GGX width squared as r⁴ + 0.0036. If perceptual roughness r maps to α = r², α² = r⁴ is consistent. Trace the input and compare highlight width before changing it. The portrait footprint floor is 0.309 mm against a 0.225 mm dome cutoff. A slope variance term can conserve unresolved energy. It cannot repair a distorted surface chart. The [schedule](../../../out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.loft) names twelve input binaries missing from this checkout. The saved images support an appearance review. Live portrait ablations require reconstructing or recovering those inputs.

[Glint research](../../../agent_notes/2026-12-26_frontier_theory_session/07_SPRINT_STATUS_AND_PENDING_ROADMAP.md) tests expected hit density under Gaussian assumptions. Finite-pixel glint variance on skin remains an open problem. The [cavity study](../../../agent_notes/2026-12-26_frontier_theory_session/notes/COOK_01_CAVITY_OPERATOR.md) is a grouped diffuse approximation. The compact encoding excludes its certificate and quantization can produce negative diagonal entries. Keep both studies isolated until a reference test and a live scene justify them. Neither currently creates missing bark structure or a tear film.

## 06 · A second round after the first criticism

The gorge reviewer initially blamed the cutout sky. We challenged that by comparing two small changes against a more aggressive alternative. All eight stills retain the local Metal workaround. Cam 0 control reproduced the prior local image exactly. Cam 2 was withheld from intervention design. The [sky proxy](../../../out/studies/expedition-review-20261229/sky.py) counts the largest four-connected patch in x 440…809, y 0…324 with minimum channel ≥ 105, range ≤ 28, G ≥ R and B ≥ R−9. It is a screen-space color test, not a semantic sky mask. Foliage can split a hole into two without closing it.

| Variant | Hidden cam 0 / 2 | Largest patch in pixels | Center x | Interpretation |
| --- | --- | ---: | ---: | --- |
| Control | V0A / V2C | 9,061 | 634.7 | Retains the explicit clearance around the falls. |
| A1 two branch tips | V0B / V2B | 9,095 | 634.8 | Missed the half-area target. The reviewer could not tell these views from control. |
| A2 shift saddle | V0D / V2D | 8,049 | 642.0 | Shifted 7.3 px against a 40 px target. Narrowly preferred near the water. |
| Lower the framing canopy | V0C / V2A | 3,764 | 666.1 | Narrow approach win. Hanging leaves distract at water level. |

The challenger replaces lateral clearance with a 0.30 m inward bias times the gap weight, and lowers the tips by 1.80 m times that weight relative to control. Its largest patch shrank 58.5% while total candidate sky pixels fell just 21.5%, from 15,143 to 11,886. The reviewer looked first at the bright left bank on approach, then the falls. At water level the waterfall won attention immediately. Stop using patch area to choose a winner. Test a distant irregular layer under depth-dependent haze, or move the camera. Preserve a clean silhouette over the lip.

## Evidence and scope

The [local reader](../../../out/studies/expedition-review-20261229/index.html) contains the images, controls and alternative interpretations. The [first probe](../../../out/studies/expedition-review-20261229/probe.py) and [second probe](../../../out/studies/expedition-review-20261229/space.py) define the scratch inputs. [First captures](../../../out/studies/expedition-review-20261229/shots.json), [second captures](../../../out/studies/expedition-review-20261229/space.json), [color measurements](../../../out/studies/expedition-review-20261229/metrics.json) and [enclosure measurements](../../../out/studies/expedition-review-20261229/sky.json) live in ignored out/. Run copies of the scripts in order in a fresh study directory with the Loft executable as sole argument, from the pinned checkout under tools/gpu_lock.sh using shared GPU allocation. Neither script may overwrite an input tree. Retain the original control, log errors and compare only same-device pairs.

All 21 successful local captures used one still per command under shared GPU admission. The failed native gorge command is included separately. Do not compare those run times with RTX profiles. The experiment did not access cloud resources, audit the cloud bill or alter user assets.
