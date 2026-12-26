# 06 — Owner Direction, Merge Manifest & Next Sprint: AAA Skin & Hair

**Date:** 2026-12-25  
**Owner Verdict after Wave 1 + Wave 2 (24 agents, 48 experiments):**
> *"I like the shape a lot — the skin texture and hair is now lacking. Make sure this is all recorded and we'll follow on what to use and how to merge for best stuff, but we need to get to the skin and making that AAA."*

---

## 1. Locked Shape & Engine Stack (Merge Manifest — Ready to Promote)

Geometry, expressions, contact, rigging, crowds, and creature wrapping are now **proven and verified** (all **0 LOC in `crates/`**). When promoting to `stdlib/` + `tools/loft-verify/`, pull these exact winners:

| Subsystem | Winning Source (Verified) | Key Metric |
|---|---|---|
| **Live 383-Mode GPU Morph + Compression** | `out/gnm_wave2/lane04_100_orc_crowd/` (`packed8_005`, `3.68 MB`) + `out/gnm_frontier_12/exp06_loft_gpu/` | `0.110 ms` hero / `3.45 ms` for **100 unique orcs** (`39.5 FPS` full frame, `5.79 MB` gz9 bundle) |
| **Skinning** | `out/gnm_wave2/lane11_cor_dqs_skinning/gnm_skinning_kernels.wgsl` (**DQS** default) | `-0.001 mm` collapse at `65°` neck twist (`100.1%` vol, `0 B/vert`, `32 B/bone`) |
| **Live 3-Pass GPU Contact & Rigid Stack** | `out/gnm_wave2/lane02_gpu_contact_stack/gnm_contact_rig.wgsl` | **`0.116 ms` p50** (`0.071 ms` min): `0.0000 mm` tooth bend, `1,666→0` cornea pokes (`0.11 mm` blink seal), `141→0` orc tusk pokes |
| **Lip-Tusk Collar Topology & Parting** | `out/gnm_wave2/lane09_adaptive_lip_subdiv/` (`+760` conformal tris + geodesic parting) | **`0` flips, `0` crumples (9/9 pairs), `-71.7%` dihedral bend (`52.3°→14.8°`), `0.008 mm` pen** |
| **Creature / Image→Mesh Wrapping** | `out/gnm_wave2/lane06_diffeo_flow_wrap/` (Diffeo RK4 LDDMM) + `lane05` (Stage-1 GNM invert + protected mouth/eyes) + `lane07` (anisotropic wavelet detail denoise, `hit_ndot < 0.20`) | **`0 / 35,324` flips** (`min det J ≥ +0.52`), `1.6e-8 mm` exact inverse `Φ⁻¹`, `-77%` AI spikes, `2.7×` sculpt CNR |
| **Direct 2D Concept → 3D Fit (No AI Mesh)** | `out/gnm_wave2/lane10_2d_guided_search/` (Hybrid Coarse → Analytical Gauss-Newton) | `0.024–0.045 mm` 3D RMSE (`0.9995+` unseen `-55°` IoU) in `4.3 s` |
| **V3/OpenXR → Raw 383 Bridge** | `out/gnm_frontier_12/exp07_v3_v4_bridge/v3_v4_bridge.py` | v3 decoder drops straight onto v4 (`||c||=3.5–4.4`); sequential residual ridge fixes `||c||=44` blowup |
| **Offline Story Physics & Chronology** | `out/gnm_frontier_12/exp05_physics_teacher/` + `exp09_scars_stories/` | `0.0000 mm` horn detach, `160.3 kPa` burn-vs-smile & `26.8 kPa` burn-vs-blink exact conflict attribution |
| **BioSkin Tissue-Space Inversion** | `out/gnm_wave2/lane08_bioskin_inversion/` + `out/gnm_frontier_12/exp11_materials/gnm_udim_tissue.wgsl` | `RMSE = 0.00671` Beer-Lambert fit; story edits beat naive RGB by **`1.6×–245×` ΔE2000** |
| **Clothed MHR Body + GNM Head Stitch** | `out/gnm_wave2/lane12_20lane_audit/` (40 mm C² collar under Bram’s scarf) | `4.6×` lower dynamic neck seam drift (`23.5→5.1 mm`) |
| **Visual QA & Falsification** | `out/gnm_frontier_12/exp10_blind_harness/` (Zebra stripes + Kink-Diff + blind sheets) | **`3.5–6.4×`** gradient sensitivity over gray clay |

**Known traps permanently documented (never re-introduce):**
- `gnm_head.npz` vs `gnm_openxr_head.npz` have **13 shifted identity indices** (`exp12`).
- All 7 GNM UDIMs are stored normalized in `[0,1]^2` (`91.55%` overlap) — always route by topological shell / 46 vertex groups (`exp11`, `exp12`).
- The 5 raw v4 expression blocks overlap on vertices — always project sequentially (`exp07`).

---

## 2. Priority #1 Next Sprint — Making Skin AAA

### Honest Diagnosis: Why `lane01` Still Reads as CG (Despite Good Plumbing)
Even with 46-region zoning, BioSkinRGB, and MRT diffuse/specular Burley SSS (`5.92 ms` / 169 FPS), inspecting `lane01`’s 1:1 crops and hero portraits reveals **5 specific gaps** separating it from AAA photorealism:

1. **Macro Skin Uniformity (the #1 CG tell):** Faces still look too smooth and evenly colored at portrait distance. Real human (and believable weathered orc) skin has **multi-scale organic spatial variation**: asymmetric vascular mottling, clustered freckles/lentigines, sun-weathered forehead/cheekbones, subtle stubble shadow / bluish-cool beard zone on male jaws, darker translucent tear troughs, warm subsurface blush on nasal wings/ear helices, and age/grime accumulation in creases.
2. **Isotropic Pores Instead of Directional Skin Micro-Architecture:** Real skin is NOT uniform dots—it has **directional Langer-line diamond micro-facets** (rhomboid skin micro-relief intersecting pores), fine vertical **lip vermilion fissures**, delicate horizontal forehead creases, radial crow’s-feet micro-lines, and distinct **5–8× pore morphology change** (open sebaceous pits on nose/inner-cheeks vs. tight stretched skin on cheekbones vs. smooth glassy skin on scars/eyelids).
3. **Missing Thin-Slab Translucency & Eye Occlusion ("Staring CG Doll" Tell):**
   - **Eyes:** Missing **upper-eyelid ambient occlusion & soft cast shadow** across the top of the eyeball/sclera/iris + missing wet pink **caruncle** / lower-lid tear meniscus strip. Adding just soft upper-lid AO + tear meniscus immediately cuts 50% of the "CG doll stare"!
   - **Thin structures:** Ears, nasal wings (alae), and eyelids need **thickness-driven warm red back-scattering** (not just planar screen-space blur—per `02_SKIN_AND_LIGHT_MATH.md` §2!).
4. **Teeth / Gums Calibration:** `lane01`’s procedural vertical craze-cracks on teeth/tusks are **~60% too dark/high-contrast** (reading as dark stripes up close). Real enamel has soft ivory/blue-edge translucency, smooth specular wetness, and warm subsurface darkening only at the gingival root collar.
5. **Vellus Hair (Peach Fuzz) Catch-Light:** Needs subtle grazing backlit rim softness on cheeks, jawline, upper lip, and ear rims (Zeltner LTC peach-fuzz lobe driven by cheek/jaw masks) to break the "wax/plastic" silhouette edge.

### Concrete AAA Skin Sprint Plan (Pull Real Spatial Priors into Editable BioSkin Space!)
1. **Stage A — Real Anatomical Spatial Priors in Tissue Space (Not Frozen RGB!):**
   - Acquire / generate high-resolution facial PBR maps via **image→PBR (`MoSAR` / `FFHQ-UV-Intrinsics` / `Relightify` / `LumiTex` / `CoRA` or clean CC0/permissive portrait scans)** aligned to GNM UDIM `1001`.
   - Invert diffuse albedo through `lane08`’s **`BioSkin` Gauss-Newton inverter** into editable **`(melanin_map, blood_map, oil_map, pore_scale_map, langer_dir_map)`** textures!
   - Keep **100% story editability** (burns, scars, blushing, aging, orc biliverdin shift all still operate in physical tissue space on top of real human spatial variation!).
2. **Stage B — AAA Multi-Scale Continuum Micro-Surface (`0.2 mm → 2 m`):**
   - Replace simple cellular dots with **anisotropic Langer-line rhomboid micro-relief + pore-funnel normals + lip vermilion fissures + wrinkle-length conservation roughness** (`02_SKIN_AND_LIGHT_MATH.md` §10.3), properly bandlimited via Loft’s Continuum linear-moment pyramid (`stdlib/materials/continuum.*`).
   - Add **thickness-driven ear/nostril/eyelid back-translucency** using the precomputed mesh thickness table + **upper-eyelid soft shadow/AO onto eyeballs** + subtle tear meniscus + calibrated translucent enamel teeth/tusks.
3. **Stage C — Orc & Creature AAA Hide:**
   - Apply the exact same biological architecture to weathered orcs: asymmetric pigment mottle, scar-core collagen/erythema transitions, coarse directional hide wrinkles, weathered ivory tusks (subtle yellow-brown root staining + fine enamel spec, zero black stripes!), grime/ash settled strictly into Hessian `cavity` crevices.
4. **Stage D — Strict Reference-Photo Visual Gate:**
   - Judge every pass under **raking + backlit multi-bounce HDR studio lighting** (never flat diffuse!) side-by-side against real studio portrait reference photos at both full-portrait and 1:1 eye/cheek/lip crops (`meta_engine.md` Mistake #9).

---

## 3. Priority #2 Next Sprint — Making Hair AAA

### Honest Diagnosis: Why `lane03` Groom Still Looks Early
`lane03` proved the hard systems plumbing (**192k/192k roots locked, `0` hairs in scar, `136 FPS` on M4 Metal**), **but visually:**
1. **Hard hairline / uniform density:** Reads slightly like a wig/cap because roots start too abruptly at uniform thickness and color.
2. **Stiff orc braids & dark root dot:** The temple braids hang as rigid uniform tubes from an abrupt dark circular root patch.
3. **Prickly / thin beard & brows:** Needs multi-layer under-coat + realistic directional growth flow + tapered fine transitional hairs along cheeks and jawline.

### Concrete AAA Hair Sprint Plan
1. **Multi-Tier Hairline & Follicle Transition:** Add staggered **baby hairs / vellus transition hairs** (finer diameter, shorter length, higher curl/softness, lower melanin) along the front hairline, temples, sideburns, cheek beard border, and inner eyebrows.
2. **Hierarchical Guide Clumping + Flyaways:** Cluster child strands around organic curved guide clumps (tight at root/mid, softening/splitting at tips) + **5–8% stray flyaway strands** catching studio rim light + remove stiff braid cylinders/dark root patches.
3. **True Hair Optics & Self-Shadowing:** Wire `stdlib/materials/hair_marschner.wgsl` (R + TT + TRT dual-scattering lobes driven by shared `brown`/`red` eumelanin/pheomelanin so hair, brows, lashes, and beard automatically match skin!) + smooth **deep opacity / transmittance self-shadowing** onto both hair interior and the underlying scalp/forehead skin!
4. **Real Groom Source Test:** Test importing one real artist-crafted Blender hair-node / Alembic groom via `tools/loft-verify/mhr/curves.py` bound directly onto GNM UDIM `1001` as a visual quality ceiling benchmark against our procedural groom!

---

## 4. Priority #3 — Offline Volumetric Lip Flesh Physics (Claude Feedback — Adopted!)

Claude’s key geometric critique after Wave 2:
> *"Bring physics back, only for the lips and only offline. Real lips are thick, soft flesh, not a thin membrane:*
> *1. Join outer lip (`upper_lip`/`lower_lip`) and inner lip (`mouth_sock`) into a 3D fleshy slab.*
> *2. Preserve volume ($\det F \approx 1$): squeeze a lip 20% thinner against a tusk → it bulges ~25% wider beside it (what actually reads as pressing!).*
> *3. Add the orbicularis oris muscle ring pulling the mouth closed.*
> *4. Unilateral contact against everything: teeth, tusks, AND upper-vs-lower lip self-contact."*

**Why this fits cleanly:** GNM already has both outer vermilion skin and inner `mouth_sock` mucosal wall, so the lip slab is only ~300–500 tetrahedra (runs offline in ~0.5–2 s). The resulting volume-preserving fleshy bulge bakes cleanly into our existing `< 0.12 ms` live WGSL runtime (zero runtime cost!).

