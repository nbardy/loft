# Hair Revolution · Cycle 4

**Offline checks passed. RTX 4080 SUPER certification and visual approval remain open.** The [Cycle 3 critique][critique] scored the groom 5.9/10. Its [receipt][c3] records an RTX 5080 and missing facial hair makes that run an incomplete workload. The expedition renders Cycle 4 after this commit.

## What changed

The [Astra review](02_ASTRA_MULTIMODAL_REVIEW.md) identified the missing scale between the hairstyle and a fiber. Each head uses 144 swept elliptical guides with transported frames, secondary locks and independent tips. Filtered flutes break up two shifted Kajiya–Kay reflection bands. Opaque cores own depth, translucent edges share weighted accumulation with the ribbons, and flyaways clear the opaque canopy. All five use the same 96 × 88 × 64 extinction field. The [Inés study](../2026-12-28_nobody_deep_study/06_ines_complete_technique_study.md) informed the near light samples and coverage conservation. Key and rim transmission, soft contact and opposing-wall attenuation keep deep gaps dark.

Cycle 3 could turn a failed jaw search into geometry on neck vertex zero. The [offline fit](../../scenes/head_hero_v2/fit_groom.py) now samples area-weighted skin triangles for each family and tier. Four bytes encode a triangle and two barycentric coordinates. The [shader](../../stdlib/groom/dual_groom_v2.wgsl) rechecks the live exclusions, rejects anchors beyond 12 mm in the yaw/height metric and suppresses both branches on failure. The cache requires complete family deposits and jaw counts. The original GPU failure mechanism remains unconfirmed.

| Subject | Cycle 4 treatment | Detail roots per tier | Jaw targets met per tier | Worst error across tiers |
|---|---|---:|---:|---:|
| s0 Fair | Asymmetric forelock, shorter temples, broken recession, salt-and-pepper chin | 10,400 | 24/24 | 2.213 mm |
| s1 Dark Male | Staggered lower curls, tighter orbit, warm return, follicle fade and stubble | 9,000 | — | — |
| s2 Silvan | Asymmetric three-layer fall, unequal cheek releases, retained chestnut and ear clearance | 2,850 | — | — |
| s3 Orc | Wider temples, six beard forks, retained gathered tail | 6,620 | 36/36 | 3.482 mm |
| s4 Elder | Selective thinning, 4.8–8.5 mm base half-widths, broader silver lobe at 65% peak, retained bun | 2,550 | — | — |

CPU decoding verified all 62,840 detail roots, including both brows on every face. The five existing rig, mesh, optical and GI tables matched their source hashes. The [eye lock](../2026-12-29_heads_8h_ines_nobody_expedition/audits/EYE_BREAKTHROUGH_LOCKIN.md), skin shaders and cheek geometry are unchanged. The largest combined gzip payload is 151,730 bytes including both fitted tiers and the shared header. No PNG assets or Rust changes.

## GPU frame times

**Historical RTX 4080 SUPER baseline only** from [the pre-macro-lock head study][base]. The old quarter and profile presets used 22° and 82°. Cells show p50 / p95 in ms from 60 uncontended Vulkan frames at 1024², using the receipt's sample ranks. Bold entries missed the 10 ms p95 limit.

| Subject | Front | Quarter preset | Profile preset | Low rim |
|---|---:|---:|---:|---:|
| s0 | 7.881 / 7.996 | 7.396 / 7.473 | 7.545 / 7.730 | 8.100 / 8.212 |
| s1 | 6.977 / 7.068 | 6.813 / 6.906 | 6.562 / 6.642 | 7.148 / 7.239 |
| s2 | 8.394 / 8.558 | 7.815 / 7.930 | 7.376 / 7.480 | 8.821 / 8.936 |
| s3 | 8.240 / 8.441 | 8.044 / 8.151 | **11.036 / 11.243** | 8.319 / 8.482 |
| s4 | 6.226 / 6.344 | 6.270 / 6.396 | **12.834 / 13.122** | 6.700 / 6.818 |

**Hair Cycle 3 · RTX 5080** under the same sampling protocol. All 60 image pairs matched. [Cycle 2][c2] used a standard RTX 4080 and peaked at 7.302 ms p95. Neither adapter certifies Cycle 4.

| Subject | Front | Three-quarter | Profile | Low rim |
|---|---:|---:|---:|---:|
| s0 | 6.021 / 6.058 | 5.822 / 5.879 | 5.581 / 5.611 | 6.161 / 6.197 |
| s1 | 5.462 / 5.497 | 5.333 / 5.384 | 5.130 / 5.160 | 5.627 / 5.680 |
| s2 | 5.524 / 5.566 | 5.384 / 5.430 | 5.181 / 5.227 | 5.670 / 5.726 |
| s3 | 6.198 / 6.263 | 5.963 / 6.019 | 5.555 / 5.594 | 6.315 / 6.386 |
| s4 | 5.357 / 5.403 | 5.231 / 5.285 | 4.953 / 5.007 | 5.484 / 5.536 |

## Checks and plates

The offline f32 scene has 64 deterministic passes, at most six storage buffers per stage and 5,132 B peak shared memory. All 34 portrait and fixture WGSL modules passed with zero holes and zero specialization declarations. A separate standalone scan of all 1,425 tracked shaders matched the starting revision file for file. Both had 643 legacy templates, 364 parse failures, two unresolved imports and a Naga writer panic outside the portrait graph.

The [default manifest](../../tests/heads_wave1_fixtures/generate_wave1_manifest.py) now includes five scored groom audits among 65 repeat pairs. The [scorer](../../tests/heads_wave1_fixtures/check_cycle1.py) checks individual family mass, requests, rejections, deposits, jaw validity and visible coverage. Certification requires the matching receipt and repeat hashes, 20 uncontended 4080 SUPER profiles including true 45° and 90° views, and visual inspection of the restored hair.

| Run | Plate evidence |
|---|---|
| hair_c1_masses | [Run log][events] records a failed render. No plate was produced. |
| hair_c2_cheat_shader | [Portraits][grid2] · [Macros][macro2] |
| hair_c3_silhouette_perf | [Portraits][grid3] · [Macros][macro3] |
| hair_c4_final_cert | Pending [portraits][grid4] · [macros][macro4] · [receipt][c4] |

[events]: file:///Users/nicholasbardy/.expedition/runs/hair-cheat-4h/events.jsonl
[critique]: file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/logs/hair_4h_vision_c3.md
[base]: file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/spurts/c4_pixel_polish_88/spurt_receipt.json
[c2]: file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/spurts/hair_c2_cheat_shader/spurt_receipt.json
[c3]: file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/spurts/hair_c3_silhouette_perf/spurt_receipt.json
[c4]: file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/spurts/hair_c4_final_cert/spurt_receipt.json
[grid2]: file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/plates/hair_c2_cheat_shader_5x4_grid.png
[macro2]: file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/plates/hair_c2_cheat_shader_1to1_macros.png
[grid3]: file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/plates/hair_c3_silhouette_perf_5x4_grid.png
[macro3]: file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/plates/hair_c3_silhouette_perf_1to1_macros.png
[grid4]: file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/plates/hair_c4_final_cert_5x4_grid.png
[macro4]: file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/plates/hair_c4_final_cert_1to1_macros.png
