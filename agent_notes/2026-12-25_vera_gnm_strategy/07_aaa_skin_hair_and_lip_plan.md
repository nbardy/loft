# 07 — Complete Master Execution Plan: AAA Face Shader, Skin Patterns, Hair & Volumetric Lips

**Date:** 2026-12-25  
**Architectural Invariant:** **0 LOC in `crates/`** — every shader, deformer, groom, and packer lives cleanly in `stdlib/` and `tools/loft-verify/`.  
**Performance Target:** `< 8.0 ms` p50 (`≥ 125 FPS`) @ `1024×1024` on Apple M4 Metal for a full **AAA Hero Head** (live 383-mode GNM morph + DQS + `0.116 ms` contact stack + AAA face shader + 48k groom + shadows + Burley SSS + ACES).

---

## 1. Plain-English Explainer: What Does “BioSkin Inversion” Do?

Normally, if you get a skin texture from a photo or an AI texture model (`MoSAR`, `Relightify`, `LumiTex`), it’s just **frozen RGB paint** (`[0.72, 0.48, 0.39]`). If a story later gives that character a **cheek burn, anger blush, cold blue lips, or aging**, multiplying frozen RGB looks fake—especially on dark skin or green orcs (our `lane08` benchmark measured up to `15.7 ΔE` errors!).

**BioSkin Inversion** runs a fast physics equation **backwards** on every pixel of that RGB texture to ask:
> *"What amount of **melanin (brown/red pigment)** and **hemoglobin (blood)** in real human tissue would produce this exact RGB color?"*

It turns a flat RGB picture into editable **biological tissue layers (`melanin(uv)`, `blood(uv)`, `orc_chromo(uv)`)**. Now you get the real organic freckles, cheek blush, and skin mottling from a photo/generator, **and** every story event edits real biology instead of smearing paint on top (`1.6×–245×` more accurate across fair, dark, elder, and orc skin in `lane08`).

---

## 2. Why We Need a Dedicated AAA Face Shader (Not Just Generic PBR / Cycles Burley)

Generic PBR (or a single Cycles Burley diffuse lobe) makes faces look like **painted wax dolls**, because a human/orc face is **6 completely different optical materials** sitting millimeters apart.

### What Loft ALREADY Has vs. What Must Be Added in `stdlib/materials/gnm_face_aaa.wgsl`

| Optical Feature | Already Built? | Exact Status & Upgrade Needed |
|---|---|---|
| **1. Two-layer BioSkinRGB albedo + 46-region zoning** | **YES** (`exp11` + `lane01`) | `RMSE = 0.00671` Beer-Lambert fit + 46 anatomical masks (`nose`, `infraorbital`, `cheek`, `lips`, `ears`). **Upgrade:** add organic macro variation (sun-exposure freckles, asymmetric capillary mottle, jaw stubble tint, lip fissures). |
| **2. MRT Diffuse/Specular Burley SSS split** | **YES** (`lane01` + `dermis.wgsl`) | Scatters diffuse subsurface while keeping specular micro-pores sharp (`5.92 ms` / `169 FPS`). **Upgrade:** spatially vary Burley radius by region (shorter on thin eyelids/scars, warmer/deeper on cheeks/nose). |
| **3. Thin-slab back-translucency (ears, nasal wings, eyelids)** | **NO (Missing!)** | **CRITICAL ADDITION:** Screen-space Burley blur misses light passing *through* thin cartilage/skin. Precompute per-vertex/UV local thickness `t(v)` on GNM (from inverse ray-cast) and add direct Beer-Lambert backlit transmission `T(t) = exp(-t / d_rgb)` so backlit ears & nostrils glow warm red (or olive-amber on orcs)! |
| **4. Dual-lobe skin specular + directional Langer-line micro-relief + vellus peach fuzz** | **PARTIAL** (`lane01`, `skin_eyes.wgsl`) | `lane01` has cellular pores + Gabor furrows; `skin_eyes.wgsl` has dual-lobe GGX + Zeltner peach fuzz. **Upgrade:** upgrade isotropic dots to **directional Langer-line rhomboid micro-facets** (intersecting pores along tension lines) + lip vertical creases + grazing vellus peach-fuzz halo on cheeks/jaw/ears. |
| **5. Eye realism: Upper-eyelid AO/cast shadow + wet tear meniscus + caruncle** | **PARTIAL** (`exp06` + `lane01` + `cornea.wgsl`) | Already have dedicated 1,536-tri wet refractive cornea (`0.019 ms`, `IOR 1.376`) over procedural iris crypts + sclera capillaries. **CRITICAL ADDITION:** analytical **upper-eyelid soft shadow + AO gradient** across the top of the eyeball (kills the #1 "staring CG doll" look!), subtle **lower-lid wet tear-line meniscus**, and pink inner-corner **caruncle** tint. |
| **6. Calibrated teeth, tusks, gums & wet tongue** | **PARTIAL** (`lane01`, `continuum_enamel.wgsl`, `continuum_mucosa.wgsl`) | **Upgrade:** dial back `lane01`’s overly dark vertical tooth craze stripes by **60–70%**, add soft translucent enamel tip tint + wet saliva clearcoat + smooth gingival root-collar AO + subtle wet papillae on `UDIM 1007`. |
| **7. Face-specific lighting rig (Raking HDR + Backlight Rim)** | **PARTIAL** (`exp06` / `lane01`) | Build a calibrated **3-rig Look-Dev Suite** in Loft: (a) Soft Studio Key+Fill+Backlight (reveals ear SSS, cornea catchlights, peach fuzz), (b) Raking 75° Side Light (ruthlessly exposes pore/Langer micro-relief & scar depth), (c) Outdoor Overcast + Sun (verifies daylight skin without studio tricks). |

---

## 3. Complete Skin Texture & Pattern Plan (Two-Stage Architecture)

### Stage 1 — Canonical Flattened GNM Face Atlas + Pure Procedural Tissue Layers (Zero External Data)
**GNM UDIM `1001` (`skin`, 12,466 verts, 86.1% fill) is ALREADY a clean, upright, symmetric, front-centered flattened head UV map** (verified visually in [gnm_udim_layout.png](../../out/gnm_frontier_12/exp11_materials/gnm_udim_layout.png), with `mouth_sock` tucked cleanly into the top-right corner `[0.87..0.99, 0.92..0.99]`).

Bake **one canonical flattened GNM Face Atlas** (shared across EVERY human, elf, goblin, and Diffeomorphic-wrapped orc because they all share GNM’s UDIM 1001 UV coordinates!):
- **`RegionMaskAtlas`:** Antialiased 2D UV masks of GNM’s **46 anatomical regions** (`nose`, `upper_lip`, `lower_lip`, `infraorbital`, `cheek`, `brow`, `forehead`, `ears`, `chin`, etc.).
- **`LangerFlowAtlas`:** 2D tangent-space **Langer tension-line orientation field** `(cos 2θ, sin 2θ)` flattened onto the head (concentric around eyes & mouth, horizontal across forehead, vertical across lips, radial on cheeks/nose) so procedural wrinkles & diamond micro-facets automatically align with real skin anatomy.
- **`AnatomyPriorAtlas`:** Precomputed **local thickness `t(u,v)`** (for backlit ear/nostril/eyelid translucency), **UV-to-mm metric scale `px/mm`** (keeps procedural pores an exact physical `0.25 mm` everywhere despite UV stretch!), **sun-facing exposure `n.y`**, and **rest cavity**.

**Working procedurally straight inside the BioSkin tissue layers:**  
Every procedural shader and story function writes directly into **editable biological layers**—`melanin(u,v)`, `blood(u,v)`, `oxygen(u,v)`, `orc_chromo(u,v)`, `oil(u,v)`, `pores(u,v)`, `groove(u,v)`—and `gnm_bioskin_reflectance()` converts those layers into linear RGB albedo + Burley SSS radius + roughness automatically! (If you ever import a photo/AI texture later in Stage 2, BioSkin Inversion simply fills those **exact same layers**, so procedural patterns, story edits, and imported maps compose in one unified tissue stack.)

1. **Macro Zoning (`1–15 cm`):** Read directly from `RegionMaskAtlas` + `AnatomyPriorAtlas` (`blood`, `oil`, `melanin`, `oxygen`, `thickness`, `pore_scale`, `langer_angle`).
2. **Causal Meso Patterns (`2–25 mm`):**
   - **Sun-exposure freckles & lentigines:** Poisson-clustered multi-scale lognormal melanin spots weighted by `smoothstep(0.15, 0.85, n.y)` on nose bridge, upper cheeks, and brow (never uniform noise!).
   - **Vascular mottle:** Low-frequency anisotropic dermal hemoglobin variation + fine capillary blush around nasal wings (`nose_region` boundary) and cheeks.
   - **Expression-driven dynamic crease maps:** Derive transient micro-wrinkle darkening/roughness directly from **local triangle compression strain** `1 - L/L_rest` (crow’s feet deepen automatically when smiling; glabella furrows appear automatically when snarling!).
   - **Orc / Creature Hide Mode:** Biliverdin/ash chromophore shift, coarse leathery crease networks, scar collagen/erythema rings, grime/ash accumulated in Hessian `cavity`.
3. **Continuum Micro-Surface (`0.1–2 mm`):** Bandlimited directional Langer-line rhomboid micro-facets (driven by `LangerFlowAtlas` + `px/mm` metric compensation!) + dual-scale sebaceous pores (`4.85×` nose→forehead gradient) + vertical lip vermilion creases + sub-pixel slope variance folded into GGX roughness (`continuum_fold_residual_variance`) so zero motion sparkle.

### Stage 2 — Optional Photo→PBR → BioSkin Inversion (Final 10% Photorealism Booster)
When an exact photographic human likeness or painted orc concept is desired:
1. Generate or capture UV PBR maps via `MoSAR` / `FFHQ-UV-Intrinsics` / `Relightify` (humans, resampled via one-time FLAME↔GNM UV map) or `LumiTex` / `UniTEX` (painted orc concepts directly on GNM UDIM `1001`).
2. Run `lane08`’s **`BioSkin` Gauss-Newton inverter** (`<2 ms` WGSL / `0.5 s` CPU) to convert frozen RGB into editable `(melanin_prior(uv), blood_prior(uv), orc_chromo_prior(uv))`.
3. Feed those maps as the **macro/meso baseline** beneath Stage 1’s Continuum micro-pores and chronological story edits (`burn`, `scar`, `blush`, `aging`).

---

## 4. Complete AAA Hair Plan (Upgrading `lane03`)

Built on `lane03`’s verified 48k-strand GPU pipeline (**192k/192k roots locked, `0` hairs in scars**):

1. **Feathered Multi-Tier Hairline & Transitions:** Replace abrupt cap borders with 3-tier staggered baby hairs along front hairline, temples, sideburns, beard cheek edges, and inner brows (finer `0.03–0.05 mm` diameter, shorter length, gentler curl, lower melanin).
2. **Hierarchical Clumping + Flyaways:** Organize child strands into multi-scale parent clumps (tight near roots, soft separation near tips) + **5–8% stray backlit flyaways** catching studio rim light; replace stiff orc temple braid tubes and eliminate the dark circular braid-root dot.
3. **True Hair Optics & Deep Self-Shadowing:**
   - Wire `stdlib/materials/hair_marschner.wgsl` (R + TT + TRT lobes driven by the **exact same `brown`/`red` pigment** as skin so scalp, brows, lashes, and beard always harmonize!).
   - Add smooth optical-thickness **deep self-shadowing** both inside the hair volume and cast softly onto the forehead/cheeks/neck.
4. **Ceiling Benchmark:** Import one real artist-crafted Blender hair-node / Alembic groom via `tools/loft-verify/mhr/curves.py` bound to GNM UDIM `1001` and compare blind against our procedural groom at 1024².

---

## 5. Offline Volumetric Lip Flesh Physics Plan (Claude’s 4 Laws)

Implemented strictly **offline** (pre-baked into expression/contact tables → **0.00 ms added GPU runtime**):

1. **3D Fleshy Lip Slab (~300–500 tets):** Bridge GNM’s outer `upper_lip` / `lower_lip` vertices to the inner `mouth_sock` mucosal wall into a clean 3D prism/tetrahedral lip ring (extending `lane09`’s `+760`-tri subdivided lip collar).
2. **Volume-Preserving Neo-Hookean Elasticity ($\det F \approx 1$):** Compressing a lip 20% thinner against an orc tusk automatically forces a **~25% lateral fleshy bulge** beside the tusk (killing the "thin rubber membrane" look!).
3. **Orbicularis Oris Sphincter Ring:** Add circumferential contractile fibers along the lip loop pulling the mouth closed and wrapping firmly around teeth/tusks.
4. **3-Way Unilateral Contact:** Simultaneous frictionless sliding contact against **(a)** rigid upper/lower teeth, **(b)** rigid orc tusks, and **(c)** upper-vs-lower lip self-compression (with zero tooth bend and zero triangle flips!).
5. **Bake & Distill:** Extract `(volumetric_repaired - transferred)` into our existing rank-16 warm-start + `0.116 ms` WGSL runtime (`lane02`).

---

## 6. Phased Promotion & Execution Roadmap (Strict Gates)

| Phase | Scope | Files (0 LOC in `crates/`) | Hard Exit Gate |
|---|---|---|---|
| **Phase A — Promote Proven Engine Core** | Merge `packed8` 383-mode morph (`lane04`) + DQS skinning (`lane11`) + `0.116 ms` WGSL contact stack (`lane02`) + `+760`-tri lip subdiv (`lane09`) + v3→v4 bridge (`exp07`) + `loft-tools` `changed_bbox`/`compare` polish | `stdlib/motion/gnm.*`, `tools/loft-verify/gnm/`, `tools/loft-tools/src/{diff,render}.rs` | `loft check` + `wgsl-check` pass; `<0.001 mm` parity; `0` tooth bend / `0` cornea & tusk pokes; `<0.40 ms` geometry passes on M4 Metal |
| **Phase B — AAA Face Shader & Skin Sprint (Priority #1)** | Build `gnm_face_aaa.wgsl` (6 missing optics: thin-slab ear/nostril SSS, upper-lid eye AO + tear meniscus, directional Langer micro-relief, sun-exposure freckles + dynamic strain creases, calibrated translucent teeth, vellus peach fuzz) + 3-rig studio look-dev + BioSkin-inverted spatial prior test | `stdlib/materials/gnm_face_aaa.wgsl`, `out/aaa_skin_sprint/` | Blind side-by-side pass against real studio portrait reference photos at both portrait & 1:1 eye/cheek/lip crops; `< 6.5 ms` bald / `< 8.0 ms` groomed @ 1024² |
| **Phase C — AAA Hair Groom Sprint (Priority #2)** | Feathered baby-hair hairline, hierarchical clumping + flyaways, Marschner R/TT/TRT + deep self-shadowing + 1 Blender/Alembic ceiling test on GNM UDIM `1001` | `stdlib/groom/`, `tools/loft-verify/gnm/groom.py` | 192k roots locked (`<0.05 mm`), `0` hairs in scars, zero wig-edge/braid-tube tells in portrait & backlight profile, `< 3.5 ms` groom pass |
| **Phase D — Offline Volumetric Lip Physics (Priority #3, with Claude)** | 300–500-tet outer-to-`mouth_sock` Neo-Hookean lip slab + orbicularis oris + 3-way teeth/tusk/lip contact; compare blind against membrane-only `lane09` | `tools/loft-verify/gnm/lip_flesh.py` | Measured `~25%` lateral bulge under `20%` tusk compression, `0` flips, `0.000 mm` tooth bend, wins blind clay + lit studio A/B over membrane repair |
| **Phase E — Wrap & Concept Pipeline** | Diffeomorphic RK4 wrap (`lane06`) + protected oral/eye mask (`lane05`) + tuned wavelet detail projection (`lane07`, `hit_ndot < 0.20`) + direct 2D-concept Hybrid GN search (`lane10`) + DINOv2 auto-landmarks (`<10 mm` on heavy orcs) | `tools/loft-verify/gnm/wrap.py` | Turn 1 concept image / messy AI orc statue into a live 125+ FPS AAA Loft hero with `0` flipped tris & `0` manual rigging |
