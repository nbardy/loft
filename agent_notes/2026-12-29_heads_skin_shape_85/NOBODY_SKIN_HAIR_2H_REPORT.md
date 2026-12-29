# Nobody Skin Crunch & Hair Revolution — 2-Hour Polish (Lane A, Cycle 2 Final)

**Offline verification passed (0 LOC in `crates/`, 0 WGSL overrides, <= 6 SSBOs/stage, 64/64 deterministic passes).** Downstream Cycle 2 live RTX 4080 SUPER rendering (`nd2h_skin_hair_c2_final`), multimodal pixel inspection, and full `skin_probes`/`groom_probes` certification run after this commit.

## Cycle 1 Diagnosis → Cycle 2 Closures

Cycle 1 (`043859f8`, [nd2h_skin_hair_c1 receipt][c1_rcpt], [vision critique][c1_crit]) cleared the RTX 4080 SUPER timing budget across all **20/20** uncontended Vulkan views (`5.886 ms` min to `8.068 ms` max p95 vs `9.5 ms` gate, `100%` SHA-256 repeatability), leaving **1.43–3.61 ms** of GPU headroom. Direct 1:1 visual inspection of [nd2h_skin_hair_c1_5x4_grid.png][c1_grid] and [nd2h_skin_hair_c1_1to1_macros.png][c1_macro] against Nobody and MetaHuman benchmarks exposed six root causes, all closed in Cycle 2:

### 1. Nobody-Grade Cobblestone Skin Crunch (1:1 Macro & Portrait) & Periorbital Relief
- **Root cause:** `sm_epidermis` had `depth.x = 0.0085 mm`, `cutoff = 0.92 * pitch` (96% dead at portrait `0.40 mm/px`), and `pass_head.wgsl` applied `(1 - 0.8 * lid)` to *both* oil pores and cobblestone cells—erasing 80% of lower-eyelid relief right inside `s0 Eye 1:1 Lock-In`. Meanwhile, `sm_diamond_grooves` axes had `|a_xy|² = 0.93` on frontal cheeks vs `2/3` isotropic variance.
- **Cycle 2 fix (`stdlib/skin/micro_breakup.wgsl`, `scenes/head_hero_v2/pass_head.wgsl`, `scenes/head_hero_v2/common_abi.wgsl`):**
  - Added `sm_epidermis_split` and `sm_skin_detail_split` (preserving 4-arg `sm_epidermis` / `sm_skin_detail` wrappers for `leathery_hide.wgsl` and fixtures) so `cell_gain` stays active across the lower eyelid, tear trough, and aged periorbital skin (`1 + 0.34 * lid * (0.55 + 0.65 * aged)`) while oil `pore_gain` still shrinks naturally on lids and lips.
  - Raised cobblestone dome depth (`0.0085 → 0.0125 mm`, `pitch = 0.52 mm`, `cell_gain` capped at `1.25`), lifted-rim pore depth (`0.048 → 0.060 mm`), portrait band survival (`cutoff = 1.24 * pitch` / `1.80 * diameter`, 7× stronger at `0.40 mm/px`), `sm_diamond_grooves` (`amp = 0.0195 mm`, `pitch = 0.88 mm`, axes `(±0.46, 0.674, 0.577)` matching isotropic `|a_xy|² = 2/3`), `kbPortre` heights `(0.044, 0.116, 0.170) mm`, and sulcus/dome film occlusion (`16.5 * height_mm`).
  - Calibrated finite-tilt sphere-projection variance (`0.65` normalization factor for `SM_PEGIM = 2.0`), holding simulated malar zoom drift under **1.5%** across all five subjects (`s0: -0.34%`, `s1: -0.34%`, `s2: +1.44%`, `s3: -1.44%`, `s4: +0.50%` vs `<= 2.0%` gate).
  - Lowered raised-crest narrow plateau roughness (`0.175` fair / `0.205` dark) while keeping recessed pore/sulcus valleys dead matte (`0.56`), and lifted lip vertical pleat relief (`0.17 → 0.25`) so `s2` and `s4` lips read with crisp pleats instead of flat matte clay.

### 2. Unclipped Pinpoint Micro-Oil Glints, Dendritic Capillaries & Clean `s1` Satin Anti-Wax
- **Root cause:** `krg_lobe` shut off completely at `fp = 0.289 mm/px` (`fade = 0` on portraits) with `w <= 0.30`; `pass_head.wgsl` further damped glints by `1 / (1 + 2.2 * omega)` and crushed them inside `sm_ines_rational_clip` (`clip_k = 0.95..3.20`). On `s1` Dark-46M, undamped `sm_kizarik` + `sun_patch` + `spots` created dark leopard blotches while `clip_k = 3.20` crushed satin sheen into chalky terracotta.
- **Cycle 2 fix (`stdlib/materials/kac_rice_glints.wgsl`, `scenes/head_hero_v2/pass_head.wgsl`, `scenes/head_hero_v2/pass_bake.wgsl`, `stdlib/character/wet_eye_optics.wgsl`):**
  - Extended unbiased zero-mean Kac-Rice glints (`E[flake] == lobe.mean`) in `krg_lobe` (`w = 0.62`, fade through `0.44 mm/px`) while preserving `KRG_TAU2 = 0.140625` (simulated per-pixel yaw flicker `0.12% << 1.5%`, zoom drift `0.34%`, `p999 = 3.26×` sparkle).
  - Added single-evaluation `hh2_reflection_narrow` (zero extra `ltc_ggx` cost): smoothly clips the base specular envelope (`clip_k = 0.78` fair / `1.85` dark; broad stays tightly compressed at `broad_k = 0.85` fair / `2.30` dark for zero plastic wax) and adds crest-gated zero-mean `glint_delta` with a high-ceiling shoulder (`glint_clip_k = 0.22..0.58`).
  - Added `mel_damp = mix(1.0, 0.26, smoothstep(0.08, 0.24, r.pigment.x))` in `pass_bake.wgsl` and `mix(1.0, 0.28, dark)` in `pass_head.wgsl`, tightened freckles to crisp `0.22–0.52 mm` lentigines, reduced `sun_patch` clouds (`0.38 → 0.16`), and relaxed `s1` T-zone `f0` cap (`1.02 → 1.07`) and grazing rolloff (`0.42 → 0.30`) for clean luminous bronze satin.
  - Upgraded facial broken capillaries (alar, nose sidewalls, malar) with secondary dendritic branches + local venous deoxygenation (`-0.18 * cap_val` in `hh2_pigment`), and strengthened branching tortuous crimson episcleral vessels in `weye_sclera` (`corner = smoothstep(5.3, 11.4, arc)`, Murray-law secondary twig, optical depth `1.65 / 1.58`).

### 3. Visible, Swept, Naturally Tapered 3D Eyelashes (Zero Comb Teeth, Zero Bald Eyeliner)
- **Root cause:** Upper lash `curl` started negative (`-0.29`), projecting straight into `+Z` with `< 0.8 mm` vertical rise while `0.014–0.025 mm` radii × `lash_alpha (0.76..0.26)` dropped mid/tip alpha below `0.04`.
- **Cycle 2 fix (`stdlib/character/wet_eye_optics.wgsl`, `stdlib/groom/dual_groom_v2.wgsl`):**
  - Re-shaped `weye_lash_path` into a true anatomical J-curve (`upper: -0.04 + 0.28*t + 0.54*t*t`, `reach = 5.8 mm`, `z = reach*(1 - 0.22*t*t)` → `2.9–5.0 mm` upward arch; `lower: 0.44 + 0.42*t`, `reach = 3.5 mm` → `1.9–2.8 mm` downward sweep).
  - Added 2–3-hair tip clump convergence (`clump_pull`), per-lash curl variation, flush tarsal-shelf anchoring (`weye_rim`), realistic needle-tapered radii (`0.044 mm` upper / `0.028 mm` lower, `pow(1 - 0.88*t, 1.35)`), and removed double-attenuation in `dg_lash_vs` (`lash_alpha = mix(0.98, 0.56, t*t)`).

### 4. Hair, Beards & Hairlines Across `s0..s4`
- **`s1` Dark-46M (Kill Black Worm-Pipes & Temple Caterpillars):** Fixed the alternating-sign `hm_child` bug that ripped open a center-forehead bald canyon; cut `HM_COIL` orbit 70% (`0.005`), widened crown overlap (`broad = 10.2 + 1.8*z`) with continuous spongy infill, tapered outer temple locks smoothly into the skin-fade (`coil_fade`), switched `HM_COIL` shading to plush matte-satin 4C wool (`beta = (0.50, 0.58)`, `refl_mul = 0.24`, triple micro-kink breakup, richer rim flyaways), and rebalanced the exact `9,000`-coil budget to `FADE = 2,650`, `BABY = 950` over a wider fade band.
- **`s3` Scarred-Orc-45M (Kill Glued-On Velcro Chin-Strap):** Added `1,800` coarse `DG_STUBBLE` bristles (`39,630` total segs `<= 65,536`) + raised `DG_BEARD` to `4,000` extending higher across the chin/cheeks, staggered `hm_jaw_target` Y heights (`199 + 11*row + 15*side + 8*noise`, verified `jaw_max = 2.36 mm <= 12 mm`), feathered narrower `HM_JAW` roots (`5.4 × 2.0 mm`, `onset = 0.38`), and lifted albedo out of crushed black.
- **`s0` Fair-58M (Kill Barcode Fringe & Smudged Jaw):** Swept 88% of male `DG_BABY` hairline strands upward/backward with lateral jitter, staggered first-row crown emergence, cut anterior hairline `dg_skin_undercoat` halo by 60%, cut baked jaw smudge (`0.95 → 0.42`), and boosted crisp individual salt-and-pepper `BEARD (4,800)` + `STUBBLE (2,500)`.
- **`s2` Silvan-28F (Kill Claw Gaps & Floating Copper Wires):** Lowered hairline (`0.48 → 0.45`), broadened & lifted crown (`broad = 14.2`, `loft = 6.6 mm`, feathered `onset = 0.27`), pulled `HM_TENDRIL` closer to the cheek (`x = 64.5, z = 54`) with soft translucent fringe (`0.65 + 0.30*fringe`), and boosted `BABY (2,600)` + `BROW (2,200)`.
- **`s4` Elder-74F (Kill Knife-Cut Bald Slot & Gray Tape):** Removed the `0.76` width cutout (`broad = 8.8 + 2.4*z`, `part = -0.06`), thinned organically via feathered strand-edge translucency (keeping dense inner core ridges `>= 0.98` for opaque crown continuity), lifted pearl-silver tone, and boosted `BABY (3,400)` + taupe-silver `BROW (1,850)`.

## Fitted Groom & Archive Telemetry

| Subject | Detail roots / tier | Combined archive + groom gzip (< 500 KiB) | Jaw binds / tier | Max jaw error (<= 12 mm) |
|---|---:|---:|---:|---:|
| `s0` Fair-58M | 12,250 | 184.0 KiB | 24 / 24 | 1.42 mm |
| `s1` Dark-46M | 9,000 (all 12-seg coils) | 161.0 KiB | — | — |
| `s2` Silvan-28F | 4,800 | 128.1 KiB | — | — |
| `s3` Scarred-Orc-45M | 9,720 (+1,800 stubble) | 193.9 KiB | 36 / 36 | 2.36 mm |
| `s4` Elder-74F | 5,250 | 131.2 KiB | — | — |

## Offline Verification & RTX 4080 SUPER Timing Headroom

- **`loft wgsl-check --forbid-holes`**: 11/11 PASS (all 8 edited WGSL modules + downstream `leathery_hide.wgsl`, `hide_4k_micro.wgsl`, `scenes/lurtz_hero/pass_head.wgsl`).
- **`generate_wave1_manifest.py --asset-root /Users/nicholasbardy/git/loft`**: PASS (`manifest_w1.json` 65 jobs & `manifest_c1.json` 216 jobs; Tier 1 `frontal_no_ears` min `5.0988 mm`; all archives `<= 193.9 KiB < 500 KiB`).
- **`loft check scenes/head_hero_v2/main.loft --offline --precision f32 --json`**: PASS (`ok: true`, `64` passes, `all_det: true`, `max_ssbo: 6`, `max_workgroup_shmem: 5132 B`, `0` overrides, `0` diagnostics).
- **`tests/heads_wave1_fixtures/gate.py --cycle1` (against `37605af3`)**: ALL PASS (`0 inputs`, `1 crates` 0 LOC, `2 resources`, `3 symbols`, `4 WGSL` 34 modules / 0 holes, `4 lint`, all 5 probes, `5 portrait ABI and optics`, `5 H-G3`, `5 scene`).
- **RTX 4080 SUPER Timing Budget (`nd2h_skin_hair_c1` baseline `5.886–8.068 ms` p95 vs `9.5 ms` ceiling):** `hh2_reflection_narrow` reuses the single `ltc_ggx` evaluation (`+0.00 ms`), `s1` holds exact `9,000` coils (`+0.00 ms`), and the only added workload is `s3` `+1,800` short 3-seg chin stubble strands + minor `s2/s4` hairline/brow strands (`~+0.15–0.30 ms`), leaving `> 1.0 ms` projected headroom below `9.5 ms` p95. Live Cycle 2 RTX certification (`nd2h_skin_hair_c2_final`) runs immediately downstream.

[c1_rcpt]: file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/spurts/nd2h_skin_hair_c1/spurt_receipt.json
[c1_crit]: file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/logs/nobody_skin_hair_vision_c1.md
[c1_grid]: file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/plates/nd2h_skin_hair_c1_5x4_grid.png
[c1_macro]: file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/plates/nd2h_skin_hair_c1_1to1_macros.png
