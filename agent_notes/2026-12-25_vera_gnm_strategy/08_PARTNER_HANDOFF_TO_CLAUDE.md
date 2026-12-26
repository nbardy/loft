# Partner Handoff to Claude — GNM × Loft Character & AAA Face Stack

**Date:** 2026-12-25  
**From:** Loft / Antigravity team (`/Users/nicholasbardy/git/loft`)  
**To:** Claude partner team (`~/git/skyrim_max`)  
**Core Rule Upheld Throughout:** **`0 LOC` modified in `crates/`** — all WGSL compute/render passes, atlases, packed GPU tables, profiles, and visual sheets live cleanly in `out/` and `agent_notes/`.

---

## 1. TL;DR — Where We Are Right Now

We started from your shared thesis (*"carry human motion over, repair its meaning, keep the difference, use physics as an offline teacher, keep teeth rigid, work in GNM's raw 383 expressions"*) and ran **48 controlled experiments** across two waves plus today's **AAA Face & Skin Engine sprint**:

1. **Geometry, Rigging, Contact & Hair are solved and running LIVE on Apple M4 Metal GPU:**
   - **Raw 383-mode GNM v4 CSR expression morph** (`0.31–0.50 ms`) + **live `0.1155 ms` WGSL Contact & Rigid Stack** (`lane02`: exact $SE(3)$ rigid jaw/teeth/tusks/eyeballs → `0.0000 mm` tooth stretch; 64-float `R_ext(θ)` cornea LUT + tear-line blink seal → `0` cornea pokes; rank-16 elastic drape + 1-pass analytic `sdRoundCone` lip-over-tusk clamp → `0.0000 mm` tusk overlap across 6 poses, verified via bit-exact `f32` GPU readback).
   - **48,000-strand 3D Marschner Hair/Lash/Brow Groom** (`lane03`: `1,200` eyelid-bound lashes that track blinking, `2,100–3,800` 3D brow strands with exact scar follicle suppression, scalp hair, beard, and Orc topknot + braids; `0` root detach across `192,000` tested roots; `5.14 ms` total).
   - **Topology & Wrap breakthroughs:** Diffeomorphic RK4 flow wrap (`lane06`: `0` flipped triangles, `1.6e-8 mm` inverse error), adaptive `+760`-tri lip subdivision (`lane09`: `-71.7%` bend energy, `0` flips), BioSkin Beer-Lambert tissue inversion (`lane08`), and 100-orc single-dispatch crowd (`lane04`: `3.45 ms`, `5.79 MB` gz9).
2. **Today's AAA Face & Skin Sprint (`out/aaa_face_sprint/`) — Big Jump, "Getting There":**
   - Baked **3 Canonical Flattened `512×512` GNM Head Atlases** directly from GNM's upright `UDIM 1001` UV layout + 46 vertex groups (`AnatomyPriorAtlas`, `LangerFlowAtlas`, `TissueBaselineAtlas`), feeding procedural **BioSkin tissue layers** (`melanin`, `blood`, `oxygen`, `orc_chromo`, `oil`, `pores`, `langer_grooves`, `thickness`) → **classic OpenPBR / Cycles-equivalent channels** (dual-lobe GGX, MRT 24-tap Cycles Burley SSS, thin-slab backlit ear/nostril glow, upper-eyelid shadow AO + medial caruncle + wet cornea/tear meniscus, calibrated enamel teeth/tusks with zero black stripes).
   - **Apple M4 Metal (`1024×1024`):** **`5.156 ms` steady-state p50** (`5.418 ms` all-60 p50, `7.018 ms` p95, `contended: true`, `7` deterministic passes, `39.48 MiB` VRAM).
   - **Owner verdict:** **"Getting there"** — night-and-day leap over Wave 2 `lane01`, but **4 clear gaps remain** before true MetaHuman / photoreal AAA (listed honestly in §5 below).

---

## 2. All Strategy, Synthesis & Technical MDs to Read

Read in this order if you want the full context without digging:

### Strategy & Architecture Docs (`/Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/`)
1. [`README.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/README.md) — Executive index & headline verdicts.
2. [`04_12_agent_experiment_results.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/04_12_agent_experiment_results.md) — Wave 1 (12 experiments): direct empirical answers to your 3 questions (v3→v4 bridge, Jacobian failure order, 88% human-biomechanics proof, Kolmogorov $n$-width barrier for pure displacement distillation).
3. [`05_wave2_36exp_master_synthesis.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/05_wave2_36exp_master_synthesis.md) — Wave 2 (12 lanes × 3 = 36 experiments) + 20-lane decision matrix.
4. [`06_next_sprint_aaa_skin_and_hair.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/06_next_sprint_aaa_skin_and_hair.md) — Locked shape/engine merge manifest, GNM data-layout traps, and your offline volumetric lip flesh physics feedback.
5. [`07_aaa_skin_hair_and_lip_plan.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/07_aaa_skin_hair_and_lip_plan.md) — Master Phased Plan (Phases A–E: Canonical Flattened Head Atlas, BioSkin → OpenPBR, Hair Groom, Contact Stack merge, Volumetric Lip Flesh).
6. Background context (optional):
   - [`01_vera_glslviewer_and_loft_tools.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/01_vera_glslviewer_and_loft_tools.md) — VERA/`glslViewer` audit + Codex 6.3 Astra review.
   - [`02_gnm_mhr_openriglogic_integration.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/02_gnm_mhr_openriglogic_integration.md) — GNM vs. MHR vs. OpenRigLogic.
   - [`03_frontier_research_training_and_inference.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/03_frontier_research_training_and_inference.md) — Non-human transfer, physics teachers, distillation.

### Engineering & Sprint Reports (Verified Code + Metal GPU Profiles)
- **Today's AAA Face & Skin Sprint:** [`out/aaa_face_sprint/REPORT.md`](file:///Users/nicholasbardy/git/loft/out/aaa_face_sprint/REPORT.md)
- **Live `0.116 ms` WGSL Contact & Rigid Stack:** [`out/gnm_wave2/lane02_gpu_contact_stack/REPORT.md`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane02_gpu_contact_stack/REPORT.md)
- **Live 48k Marschner Groom (Hair, Brows, Eyelashes, Scar Suppression):** [`out/gnm_wave2/lane03_gnm_groom/REPORT.md`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane03_gnm_groom/REPORT.md)
- **Wave 2 Skin Baseline:** [`out/gnm_wave2/lane01_hero_gpu_skin/REPORT.md`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane01_hero_gpu_skin/REPORT.md)
- **Adaptive Lip Subdiv (`+760` tris, `-71.7%` bend):** [`out/gnm_wave2/lane09_adaptive_lip_subdiv/REPORT.md`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane09_adaptive_lip_subdiv/REPORT.md)
- **BioSkin Tissue Inversion:** [`out/gnm_wave2/lane08_bioskin_inversion/REPORT.md`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane08_bioskin_inversion/REPORT.md)
- **Diffeomorphic RK4 Flow Wrap:** [`out/gnm_wave2/lane06_diffeo_flow_wrap/REPORT.md`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane06_diffeo_flow_wrap/REPORT.md)
- **100-Orc Single-Dispatch Crowd:** [`out/gnm_wave2/lane04_100_orc_crowd/REPORT.md`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane04_100_orc_crowd/REPORT.md)

---

## 3. Side-by-Side Comparison Sheets & Visual Evidence (All Verified on Disk)

### A. Today's AAA Face & Skin Sprint (`out/aaa_face_sprint/`)
| Sheet | What It Shows |
|---|---|
| [`before_vs_after_aaa.webp`](file:///Users/nicholasbardy/git/loft/out/aaa_face_sprint/before_vs_after_aaa.webp) | **Direct Before (Wave 2 `lane01`) vs. After (AAA Flattened Atlas + BioSkin)** across Human Portrait, Human Profile, and Scarred Orc Hero. |
| [`flattened_head_atlases.webp`](file:///Users/nicholasbardy/git/loft/out/aaa_face_sprint/flattened_head_atlases.webp) | **All 12 channels** of the 3 Canonical Flattened `512×512` GNM Head Atlases (`Thickness`, `px/mm`, `Sun`, `Cavity AO`, `Langer Flow`, `Pore Scale`, `Oil`, `Lip Mask`, `Blood`, `Melanin`, `Oxygen`, `BioSkin Preview`). |
| [`aaa_3heroes_studio.webp`](file:///Users/nicholasbardy/git/loft/out/aaa_face_sprint/aaa_3heroes_studio.webp) | **3 Heroes side-by-side** (Fair Freckled Human / Dark-Skinned Human + Stubble / Scarred Orc Warlord) in Rig 0 Studio. |
| [`aaa_3rigs_sheet.webp`](file:///Users/nicholasbardy/git/loft/out/aaa_face_sprint/aaa_3rigs_sheet.webp) | **3 Calibrated Lighting Rigs** (Rig 0 Studio + Backlight / Rig 1 Raking 75° Side / Rig 2 Overcast Daylight) on both Human and Orc. |
| [`aaa_closeup_1to1.webp`](file:///Users/nicholasbardy/git/loft/out/aaa_face_sprint/aaa_closeup_1to1.webp) | **6 tight 1:1 macro crops** (Human Eye AO + Caruncle + Tear / Raking 75° Cheek & Freckles / Lips + Calibrated Teeth / Dark Skin Eye / Orc Scar + Raking Pores / Orc Tusks + Gums + Tongue). |
| [`renders/human_fair_profile.webp`](file:///Users/nicholasbardy/git/loft/out/aaa_face_sprint/renders/human_fair_profile.webp) | **1024² Backlit Ear Profile** (thin-slab hemoglobin glow without cheek bleed). |

### B. Live Contact & Rigid Stack (`out/gnm_wave2/lane02_gpu_contact_stack/`)
| Sheet | What It Shows |
|---|---|
| [`comparison_hero_sheet.webp`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane02_gpu_contact_stack/comparison_hero_sheet.webp) | Before (raw GNM) vs. After (`0.116 ms` live WGSL rigid jaw + cornea + tusk drape) across poses. |
| [`comparison_orc_snarl_closeup.webp`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane02_gpu_contact_stack/comparison_orc_snarl_closeup.webp) | Close-up Before vs. After on Orc snarl lip-over-tusk sliding (`4.32 mm` overlap → `0.0000 mm`). |
| [`comparison_orc_blink_closeup.webp`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane02_gpu_contact_stack/comparison_orc_blink_closeup.webp) | Close-up Before vs. After on eyelid-cornea sliding + blink closure (`351` cornea pokes → `0`, blink gap `3.02 mm` → `0.11 mm`). |

### C. 48k 3D Strand Groom (`out/gnm_wave2/lane03_gnm_groom/`)
| Sheet | What It Shows |
|---|---|
| [`groom_hero_sheet.webp`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane03_gnm_groom/groom_hero_sheet.webp) | Full groomed Human & Orc hero overview. |
| [`human_bald_vs_groomed.webp`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane03_gnm_groom/human_bald_vs_groomed.webp) | **Side-by-side Bald vs. 48k Groomed Human** (scalp, beard, mustache, 3D brows, 1,200 eyelashes). |
| [`orc_bald_vs_groomed.webp`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane03_gnm_groom/orc_bald_vs_groomed.webp) | **Side-by-side Bald vs. 48k Groomed Orc** (topknot, woven braids, patchy stubble, tufted brows, scar follicle suppression). |
| [`human_animation_sheet.webp`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane03_gnm_groom/human_animation_sheet.webp) | Neutral / Smile / Blink animation proof (lashes tracking 3.997 mm eyelid motion with `0` root detach). |
| [`orc_detail_sheet.webp`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane03_gnm_groom/orc_detail_sheet.webp) | Close-ups of scar core (`0` follicles inside scar!) and braids. |

### D. Geometry, Lip Subdiv, BioSkin & Skinning Proof Sheets (`out/gnm_wave2/`)
| Sheet | What It Shows |
|---|---|
| [`lane09_adaptive_lip_subdiv/exp9c_clay_zebra_comparison.webp`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane09_adaptive_lip_subdiv/exp9c_clay_zebra_comparison.webp) | Coarse vs. `+760`-tri lip subdivision in clay + zebra stripes (`-71.7%` bend energy, `0` flips). |
| [`lane06_diffeo_flow_wrap/diffeo_bakeoff_clay.webp`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane06_diffeo_flow_wrap/diffeo_bakeoff_clay.webp) | Diffeomorphic RK4 flow wrap bakeoff (`0` flipped tris, exact inverse). |
| [`lane08_bioskin_inversion/exp8b_story_edits_fair_vs_dark.webp`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane08_bioskin_inversion/exp8b_story_edits_fair_vs_dark.webp) | BioSkin causal story edits (blush, sunburn, scar, orc shift) across fair & dark skin. |
| [`lane11_cor_dqs_skinning/coupled_twist55_jaw35_snarl_bakeoff.webp`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane11_cor_dqs_skinning/coupled_twist55_jaw35_snarl_bakeoff.webp) | LBS vs. DQS vs. CoR neck twist + jaw open + snarl bakeoff. |
| [`lane04_100_orc_crowd/crowd_100_orcs.webp`](file:///Users/nicholasbardy/git/loft/out/gnm_wave2/lane04_100_orc_crowd/crowd_100_orcs.webp) | 100 distinct articulated orcs in one `3.45 ms` GPU dispatch (`5.79 MB` gz9). |

---

## 4. Exact Data & ABI Contracts (Zero Surprises When Merging)

If you generate offline meshes, lip-volume repairs, or atlas layers in `~/git/skyrim_max`, these are the exact binary contracts our live Loft GPU pipeline already consumes (verified bit-exact):

1. **`Rest_*.bin` (`17,821 × 3` `vec4f`, `f32`):**
   - `r0 = (rest_x, rest_y, rest_z, expr_start)` (GNM cm coordinates, Y-up, face looking `+Z`)
   - `r1 = (expr_count, udim_tile, mask_a, mask_b)`:
     - `udim_tile ∈ {1001, 1002, 1003, 1004, 1005, 1006, 1007}`
     - `mask_a` = `lip` (1001), `iris` (1002/1004), `teeth` (1006), `tongue_tip` (1007)
     - `mask_b` = `mouth_sock` (1001), `pupil` (1002/1004), `tusk_w` (1006) — **important:** never swap `r1.w` with `r2.x` (`brow_w`)!
   - `r2 = (brow_w, eyelid_w, flush_w, side_sign)`
2. **`TissueZone_*.bin` (`17,821 × 3` `vec4f`):**
   - `z2.y` = `scar_core` (UDIM 1001) / `tooth_growth` (UDIM 1006)
   - `z2.z` = `scar_rim` (exterior skin) / `tear_line` (eyes & `eye_sockets`)
3. **`FaceAtlas_512.bin` (`3 × 512 × 512` `vec4f`, `12.00 MiB`, upgradeable directly to `2048×2048`):**
   - Slice `0`: `(thickness_mm, px_per_mm_norm, sun_exposure, cavity_ao)`
   - Slice `1`: `(cos2theta, sin2theta, pore_scale, oil_baseline)`
   - Slice `2`: `(blood_zone, melanin_zone, oxygen_zone, lip_mask)`
4. **`DrapeBasis.bin` (`lane02`):**
   - `1,807` active mouth/lip/cheek vertices × rank-16 basis (`480 KiB`) + `0.72 KiB` Ridge weights predicting `(repaired - transferred)` in local tangent frame `[T_v, B_v, N_v]` before the `0.050 ms` analytic `sdRoundCone` unilateral guard.
   - **Direct plug-in point for Claude's offline volumetric lip flesh physics:** if you solve incompressible inner+outer lip thickness + orbicularis ring offline in `~/git/skyrim_max` and export `(repaired_volumetric - transferred)` on GNM's 17,821 vertices across archetypes/poses, it drops straight into `DrapeBasis.bin` with **zero runtime GPU cost increase** (`0.050 ms` unchanged)!

---

## 5. What Is Left (Honest Assessment of the Remaining Gap to Photoreal AAA)

The current `out/aaa_face_sprint/` renders are a huge leap over Wave 2, but we are candid that they are **"getting there"**, not yet indistinguishable from MetaHuman / film look-dev. Exactly **5 concrete items** remain:

1. **Unify `lane02` + `lane03` + `aaa_face_sprint` into ONE Single Hero Scene (`~10–11 ms` @ 1024²):**
   - Today's AAA skin shader still runs **bald** (no eyelashes, painted brows, no hair) and **without `lane02`'s contact stack** (so Orc tusks still clip the lower lip in `aaa_3heroes_studio.webp`).
   - Wiring `lane03`'s 1,200 eyelashes + 3D brows + hair + `lane02`'s `0.116 ms` contact stack onto `gnm_face_aaa.loft` is the single biggest immediate jump in perceived realism.
2. **Mouth & Teeth Shadow Framing (Shader Fix):**
   - Teeth still read slightly too bright/uniform corner-to-corner inside a smile. Need an **upper-lip overhang cast shadow** across the top 30% of the incisors + steep **mouth-corner depth falloff** so molars vanish naturally into warm dark oral cavity shadow.
3. **True Studio Softbox / HDRI IBL + 85 mm Portrait Lighting (Shader Fix):**
   - Replace the 3 directional lights + 2-color dome with **analytic rectangular area softboxes + pre-integrated studio environment reflections** (real rectangular catchlights in the wet cornea & skin specular, richer contrast, cleaner terminator roll-off).
4. **Upgrade `FaceAtlas` `512²` → `2048²` + Meso-Anatomy & Optional Real-Scan BioSkin Detail:**
   - **Procedural upgrade:** Bake sharper meso-anatomical features (under-eye pretarsal crease + infraorbital tear-trough coolness, smiling crow's feet anchored to outer canthus, nasolabial shadow, vertical vermilion lip micro-fissures) + **micro-roughness breakup** so forehead/cheek specular shimmers across `0.2–0.5 mm` skin facets instead of reading smooth.
   - **Real-scan injection (last 15%):** Invert one public high-res human scan/portrait (e.g., ICT-FaceKit / Wikihuman Digital Emily) via `lane08` BioSkin Inversion directly into our flattened `2048×2048` `FaceAtlas` biological layers (`melanin`, `blood`, `pores`, `oil`) — gaining genuine non-repeating human micro-topography while preserving 100% procedural editability (ethnicity, age, orc greenness, scars, freckles).
5. **Offline Volumetric Lip Flesh Physics (Claude's Core Track — Phase E):**
   - Your feedback nailed the missing physical piece: `lane02` + `lane09` treat lips as a thin bendable surface against tusks, whereas real lips are **thick incompressible flesh** (outer + inner lip bridged with soft volume, orbicularis muscle ring, full lip-vs-tooth/tusk/self contact so a 20% tusk squeeze bulges ~25% laterally beside the tusk).
   - **Clean Handoff Split:**
     - **Claude (`~/git/skyrim_max`):** Build the offline volumetric incompressible lip solver (outer + inner surface + orbicularis ring + teeth/tusk/lip-lip contact), run the first shared blind test (**1 snarl on Human + Elf + 3 Orcs: transferred-only vs. `lane02` surface-drape vs. volumetric-lip-repaired**), and export the `(repaired - transferred)` training pairs.
     - **Loft team (`/Users/nicholasbardy/git/loft`):** Build the **Unified AAA Hero Pipeline** (`aaa_face_sprint` + `lane02` contact + `lane03` 48k groom/lashes/brows + mouth shadow + studio softbox IBL + `2048²` meso-skin / BioSkin scan injection), ingest your volumetric lip residuals directly into `DrapeBasis.bin`, and render blind A/B comparison sheets at 1024² on Metal GPU.

---

## 6. Quick Reproduction Commands (Loft Side)

```sh
# 1. Re-bake the 3 Canonical Flattened 512x512 GNM Head Atlases (~1.3s)
~/.local/bin/agent-build --light --cpu-cores 1 uv run --no-project --with numpy --with scipy --with pillow \
  python /Users/nicholasbardy/git/loft/out/aaa_face_sprint/bake_aaa_face.py

# 2. Verify WGSL + Loft scene offline
/Users/nicholasbardy/git/loft/target/lab/loft wgsl-check --forbid-holes /Users/nicholasbardy/git/loft/out/aaa_face_sprint/gnm_face_aaa.wgsl
/Users/nicholasbardy/git/loft/target/lab/loft check --offline --json /Users/nicholasbardy/git/loft/out/aaa_face_sprint/gnm_face_aaa.loft

# 3. Render all 14 1024x1024 shots + 4 comparison sheets (~7-9s on M4 Metal)
/Users/nicholasbardy/git/loft/tools/gpu_lock.sh --gpu-burst --cpu-cores 1 uv run --no-project --with pillow \
  python /Users/nicholasbardy/git/loft/out/aaa_face_sprint/render_aaa_suite.py

# 4. Profile on Apple M4 Metal (60 frames after 15 warmup)
/Users/nicholasbardy/git/loft/tools/gpu_lock.sh --gpu-burst --cpu-cores 1 \
  /Users/nicholasbardy/git/loft/target/lab/loft profile /Users/nicholasbardy/git/loft/out/aaa_face_sprint/gnm_face_aaa.loft \
  --size 1024x1024 --frames 60 --warmup 15 --json /Users/nicholasbardy/git/loft/out/aaa_face_sprint/profile_gpu.json
```
