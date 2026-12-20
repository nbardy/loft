# VIR Continuum Materials & Outdoor PBR Handoff (from `car_self_driving`)

**Date:** 2026-12-10
**Source Conversation ID:** `3f8a01d9-156d-432f-97be-495779e84009` ([conversation://3f8a01d9-156d-432f-97be-495779e84009](conversation://3f8a01d9-156d-432f-97be-495779e84009))
**Source Transcript:** `/Users/nicholasbardy/.gemini/antigravity-cli/brain/3f8a01d9-156d-432f-97be-495779e84009/.system_generated/logs/transcript.jsonl`
**Companion Physics Audit Subagent:** `e4403425-faf5-4a0c-a1d8-5179c092ccbb` (`/Users/nicholasbardy/.gemini/antigravity-cli/brain/e4403425-faf5-4a0c-a1d8-5179c092ccbb/.system_generated/logs/transcript.jsonl`)
**`car_self_driving` Merged Commit:** `3949b088` (`main`, includes Build 13 physics merge `98ed4ec7` + forked `RacePbr` multi-bounce GI/GTAO/bump-map engine & barrier-free VIR curbs `dcd70dc9` + Astra 6.2 photoreal sparse 3D volumetric woodland `e0c021b6` + blind-discovered analytic bandlimiting `70e239cb` + dual-scale 3D VIR grass/verge, weathered yellow/blue curbs & 3.82 m cast pit-wall panels `3949b088`)

---

## 1. What Was Built & Generated Using Loft

All VIR Continuum lookdev scenes were rendered through `/Users/nicholasbardy/git/loft/target/lab/loft-tools serve` using Loft's 9-mip linear-moment `ContinuumBank` + `continuum_reduce.wgsl` (`classify_dirty`, `publish_ready`) + equilateral-triangle stochastic untiling (`continuum_tri_sample_meso`, `continuum_pullback`, `continuum_reconstruct_moments`) from `/Users/nicholasbardy/git/loft/stdlib/materials/continuum.wgsl`.

### Files on Disk (`car_self_driving`)
| Role | Path |
|---|---|
| 3-material Continuum donor + macro WGSL | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/lookdev/vir_continuum/vir_continuum_mat.wgsl` |
| Studio 2-bank deposit shader | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/lookdev/vir_continuum/vir_continuum_deposit.wgsl` |
| Studio zoom + material ball view shader | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/lookdev/vir_continuum/vir_continuum_view.wgsl` |
| Studio `.loft` scene (3 materials × 8 shots) | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/lookdev/vir_continuum/vir_continuum.loft` |
| 6-bank simultaneous outdoor PBR deposit shader | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/lookdev/vir_continuum/vir_pbr_road_deposit.wgsl` |
| Outdoor in-game PBR road + 4 spheres + curbs + turf + Armco shader | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/lookdev/vir_continuum/vir_pbr_road.wgsl` |
| Outdoor in-game PBR `.loft` scene | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/lookdev/vir_continuum/vir_pbr_road.loft` |
| Automated `loft-tools serve` render + contact-sheet + grayscale gate script | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/lookdev/vir_continuum/capture_vir_materials.py` |
| VIR photographic reference set (5 photos) | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/lookdev/vir_references/` (`vir_ref_01_imsa.jpg` .. `vir_ref_05_flat6.jpg`) |
| Rendered contact sheets + live-game captures | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/lookdev/vir_continuum/out/` (`sheet_pbr_road.png`, `sheet_asphalt.png`, `sheet_curb_concrete.png`, `sheet_turf_grass.png`, `*_grayscale.png`, `baseline_game_vir.png`, `upgraded_game_vir_v2_summer.png`, `upgraded_game_vir_v2_midday.png`) |
| Live game VIR atmosphere / palette / curb shader | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/src/vir_atmosphere.rs` |
| Live game LiDAR forest renderer (`MAX_VISIBLE_TREES = 4096`, lush Virginia Summer default) | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/src/iq_forest.rs` |
| Ecological forest-region + 3D crown-shyness + phototropic-lean generator | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/tools/densify_vir_forest.py` |
| Upgraded 2,859-tree 3-tier Piedmont forest catalog (1,362 pinned LiDAR anchors) | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/assets/vir_lidar_trees.json` |
| Forked live racing PBR meta-engine (`RacePbr`: Continuum-grade G-buffer + half-res GTAO/SSGI + 5×5 denoiser + Lagarde rough-Fresnel resolve) | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/shaders/` (`race_pbr.loft`, `race_pbr_gbuffer.wgsl`, `race_pbr_gi_ao.wgsl`, `race_pbr_gi_denoise.wgsl`, `race_pbr_resolve.wgsl`) |
| Sparse 3D voxel-brick volumetric Piedmont woodland (`~336³` 144 MiB atlas + `R32Uint` empty-space skip grid + compute-baked `168³` 3D inter-tree irradiance + resize-safe `Depth32Float` snapshot + frustum-culled near attached leaf sprays + terrain crown-contact shadow) | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/src/raymarched_forest.rs` |
| Verified live `--quality ultra` Astra 6.2 photoreal forest captures (5 VIR spots, `2.10 ms` woodland, `10.20–12.65 ms` full frame on Apple M4 Air) | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/lookdev/vir_continuum/out/` (`astra_forest_straight_golden.png`, `astra_forest_straight_midday.png`, `astra_forest_t1_golden.png`, `astra_forest_esses_golden.png`, `astra_forest_oaktree_midday.png`, `astra_forest_verification.md`, `astra_forest_gpu.csv`) |
| Verified live `--quality ultra` blind-discovered analytic bandlimiting captures (5 VIR spots, `9.70–11.30 ms` full frame on Apple M4 Air, −6.1× road shadow noise, −2.3× canopy noise, moiré-free fence & rails) | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/lookdev/vir_continuum/out/` (`bandlimit_comparison.png`, `bandlimit_straight_golden.png`, `bandlimit_straight_midday.png`, `bandlimit_t1_golden.png`, `bandlimit_esses_golden.png`, `bandlimit_oaktree_midday.png`, `bandlimit_verification.md`, `bandlimit_gpu.csv`) |
| Dual-scale 3D folded fescue grass/verge + 9-mip 13,200-leaf anisotropic turf + weathered VIR curbs & 3.82 m cast concrete pit-wall panels (`9.79–10.93 ms` full frame on Apple M4 Air) | `/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/src/vir_ground.rs`, `shaders/vir_grass.wgsl`, and `lookdev/vir_continuum/out/` (`ground_curbs_comparison.png`, `ground_curbs_*.png`, `ground_curbs_verification.md`, `ground_curbs_gpu.csv`) |

---

## 2. Candidate Generic Upgrades to Upstream into `loft`

### A. Generic Continuum Materials for `stdlib/materials/`
Keep VIR-specific branding (Virginia Racing Yellow/Blue paint, Piedmont red-clay verge ramp, dark forest-green Armco, VIR `(s, d)` rubber groove) in `car_self_driving`. Upstream the three **generic, reusable** Continuum materials into `/Users/nicholasbardy/git/loft/stdlib/materials/`:

1. **`continuum_asphalt.wgsl` (generic open-graded asphalt):**
   - 2-bank Continuum donor: Bank 0 = clean chip-seal/granite aggregate + bitumen binder + rare quartz micro-glints; Bank 1 = rubbered/polished wear track.
   - Macro controls: `wear` / `groove`, non-periodic world-space crack/patch breakup, paver lane offset.
2. **`continuum_concrete.wgsl` (generic broom-finished concrete):**
   - 2-bank Continuum donor: Bank 0 = directional broom-brushed concrete + micro air pockets; Bank 1 = scuffed/weathered concrete.
   - Macro controls: expansion joints, optional paint tint ratio + edge scuffing.
3. **`continuum_turf.wgsl` (generic mowed turf + soil/clay verge):**
   - 2-bank Continuum donor: Bank 0 = fine high-frequency crossing grass blades over dark warm thatch; Bank 1 = clodded earth/gravel verge.
   - Macro controls: mower striping wavelength/phase, world-space Voronoi meadow variation, verge blend scalar.

### B. Core `continuum.wgsl` & Meta-Engine Notes
- **Anti-repetition already built into `loft`:** `continuum_tri_sample_meso` already performs 3-tap equilateral-triangle stochastic untiling with raw slope & second-moment covariance pullback (`continuum_pullback` + `continuum_reconstruct_moments`).
- **Optional pigment-variance preservation:** Adding optional `1 / sqrt(dot(w, w))` residual contrast preservation (clamped) on the 3-tap triangle blend prevents mid-cell pigment desaturation on high-contrast stone/turf donors.
- **Rough-Fresnel calibration for grazing outdoor roads:** Outdoor flat roads seen at `nv = 0.06..0.22` wash out to silvery gray under raw mirror Schlick Fresnel; use Lagarde rough-Fresnel `f0 + (max(vec3f(1.0 - rough), f0) - f0) * pow(1.0 - nv, 5.0)` for environment specular on matte Continuum surfaces.
- **Recommended Meta-Engine for high-FPS racing (`loft_race_app`):** Hybrid `RasterPbr` (`pbr_cached_shadow`) + selective `realtime_aaa` passes (`xegtao`, quarter-res `svgf` 1-bounce diffuse GI, half-res `RtReflectColor` glossy reflections, `froxel_fog`) masked strictly to **cars + near road (`< 80 m`)**, with **0 GI bounces on background forest** (using `stdlib/botany/` + `continuum_bark` + octahedral impostors for 8k–15k dense trees).

---

## 3. Look-Gate Iteration Log (Continuing in `car_self_driving`)
- **v1:** Failed look-gate (milky ambient washout, heavy `0.0045` fog, glossy dry asphalt, floating spheres).
- **v2:** Grounded spheres, sharp shadows, crisp VIR yellow/blue curbs & broom concrete, forest-green Armco, zero tiling at `9 m` and `100 m` chase-cam. Remaining defects noted: flat road slightly bright vs dark tarmac sphere, `lat = 0` paver seam causing sunset centerline glint, close-up turf too blobby (`2 cm` Voronoi bumps).
- **v4 + Forked Live `RacePbr` Engine (completed & visually verified):** Forked `projects/loft_race_app/shaders/race_pbr.loft` (+ 4 WGSL passes) directly into `loft_race_app`: Continuum-grade multi-scale Voronoi granite chip-seal asphalt bump normals + Toksvig roughness-AA + tar cracks + broom-brushed VIR curbs (`flag 32`) + 3-angle rotated Piedmont fescue grass clumps/blades + red-clay wear patches (`flag 8`) + poured concrete (`flag 64`), half-res multi-radius GTAO + selective `< 90 m` 1-bounce SSGI (0 bounces on background forest, wired to `GraphicsQualityPreset::multi_bounce_car_road()`) + 5×5 bilateral denoiser, Lagarde rough-Fresnel + Jimenez multi-bounce GTAO + calibrated Midday + 75 m Rayleigh perspective, stripped all 4 close highway-hugging Armco rails (`< 8 m` from asphalt) and split `vir_track_v2.glb` curbs cleanly into VIR Gold Yellow, VIR Racing Blue, and white Start/Finish timing line. Verified across Straight Golden (`6.3 ms`), Straight Midday (`7.1 ms`), Turn 1 Golden/Midday (`7.5–10.0 ms`), and Climbing Esses Golden (`10.7 ms`) on Apple M4 Ultra.
