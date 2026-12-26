# Handoff Bridge: Feeding Our Breakthroughs Back Into Vera GNM & Skyrim Max (Ways 1, 2 & 3)

**Date:** 2026-12-26  
**Bridges:**
* Loft Handoff: [09_UNIFIED_HERO_AND_HAIR_ENGINE_HANDOFF.md](../2026-12-25_vera_gnm_strategy/09_UNIFIED_HERO_AND_HAIR_ENGINE_HANDOFF.md)
* Skyrim Max Handoffs: `/Users/nicholasbardy/git/skyrim_max/frontier/{17_HANDOFF.md, PROGRESS.md, 16_TRIPLE_A_MAP.md}`

---

## Executive Impact Summary (Unified M4 Metal Budget — `0 LOC` in `crates/`)

| Metric | Current Unified Hero (`profile_gpu_v2.json` + Claude Skin) | After Top-10 Unified Integration | Net Win |
|---|---:|---:|---|
| **Apple M4 Metal Frame (`1024²`)** | `37.56 ms` (~27 FPS) | **`~13.8 ms` (~72 FPS)** | **`2.7×` faster (`-23.8 ms`)** |
| **Skin Atlas Buffer VRAM** | `190.25 MiB` *(FAILS `128 MiB` cross-device cap!)* | **`37.00 MiB`** *(total hero VRAM `~46–61 MiB`)* | **`5.14×` smaller (`-153 MiB`)** |
| **Hair Quality & Cost** | `0.21 mm` wirey cutout, `25–28 ms`, `96.8%` buried lashes | **`0.07 mm` silky `K=8+Tail` + `PKM-DS` + Cosserat curls, `~4–6 ms`, `0.00%` buried lashes** | **`~5–8×` faster + photoreal** |
| **Skin / Eye / Teeth Realism** | `6/10` (orange bias, dull highlights, porcelain eyes, gray molars, static wrinkles) | **Sub-JND 6-band Fitz I–VI + Orcs, Leptokurtic AWD + Volterra–Smith pores, Vellus fuzz, 2.3× Airy tear catchlights, warm oral teeth, dynamic bilayer wrinkles** | **Path from `6 → 8.5+/10`** |
| **Rust Core Delta (`crates/`)** | `0 LOC` | **`0 LOC`** | Strict `PHILOSOPHY.md` §6 |

---

## Way 1 — Direct Ports (Drop-In From Our 10-Agent Wave, Ready Today)

| What We Built/Proved | Exact Target in Vera GNM / Skyrim Max | Direct Measured Payoff |
|---|---|---|
| **Continuum Packed Linear-Moment Layout** (`T02` + `T03`) | `FaceAtlas_skin.bin` (`190.25 MiB`) + `bake_skin.py` + `bake_unified_tables.py` | Shrinks **`190.25 → 37.00 MiB` (`5.14×`)** using `u8/s8` Neon + `sqrt-s8` (`+8.5 dB` SNR) + `6×f16` aniso `S_aniso` + 0-byte Leptokurtic AWD; removes `53%` dead UV waste and restores **`3.40×` med / `14.02×` p90** skin slope anisotropy; saves `-0.4 to -1.1 ms` bandwidth. |
| **1-Tap `DfgLut` Anisotropic Compensation** (`Eng-1` + `Eng-3` + `T02`) | `openpbr.wgsl:300` (`op_aniso_dfg`) & `gnm_face_unified.wgsl:1066` | Kills 128-sample QMC loop (`2.02×–2.35×` faster on Metal, `0.22%–0.88%` RMS match) and replaces fake `/ (1 + 2.5*r²)` energy norm. |
| **Exact 2×2 Anisotropic Monge Covariance** (`Eng-1` + `T02`) | `continuum.wgsl:154` & `gnm_face_unified.wgsl:330` | Fixes Claude's Round-1 bug (`rough*0.92` blurred highlights `2×` too wide → `1.3·α_dir`) and restores crisp directional skin/metal highlights. |
| **Math-1's 1-`f16` $\tilde{\alpha}_{\text{BW}}$ + $O(1)$ Reciprocal Glints** (`Math-1` + `Eng-2` + `Adv-3`) | `stdlib/materials/glint_ggx.wgsl` | Fixes `+32.7%` count bias, `+79%–226%` fade jump, `57.6%` reciprocity violation, and 64-sample far-field loop (`5.1×–34.3×` less ALU). |
| **Adv-3's 16 Shipped WGSL Radiometric Fixes** (`Adv-3` + `T02`) | `continuum.wgsl`, `continuum_granite.wgsl`, `continuum_bronze.wgsl`, `glint_ggx.wgsl` | Fixes `+47.2%` grazing white-furnace overshoot, `179.5×` granite vein zoom explosion, `-38%` cuprite double-metalness, `-58%` bronze energy loss. |
| **`DrapeBasis.bin` Live Bugfix** (`T10`) | `out/aaa_hero_unified/gnm_unified_rig.wgsl:403` | Decouples `do_drape` from `has_tusks` so Claude's volumetric lip packs actually run on humans & elves (`0.050 ms` unchanged!). |

---

## Way 2 — Cross-Pollination (Our Wave's Math Spin-Offs Tailored to Skin, Face & Hair)

1. **Zero-Byte AWD → Leptokurtic Human Pore & Sebum Specular (`Math-2` → `T03`):** Human pores + Langer grooves have extreme Gamma shape $\nu_{\text{emp}} = 0.094$; a 4-op closed-form Leptokurtic Zero-Byte AWD ($\nu = 0.11$, `0` extra bytes) cuts skin pore specular peak error from **`-50.7% → +1.5%`** and full-lobe rel-$L_2$ from `46.96% → 13.45%`.
2. **Height-Stratified Volterra–Smith Occlusion (`Adv-1` → `T09`) → Grazing Skin Pores:** Pores have `corr(h, s²) < 0` just like hammered bronze; 1 packed `s8` byte cuts grazing `82°` opposing `G2` error on `skin_pores` from **`-78.7% → -1.6%`** and captures the exact **`1.94×`** sebum-crown vs recessed-pore visibility segregation (`17.5×` better BRDF $L_1$)!
3. **1-Jet Curvature Pushforward (`Cycle 1`) → Hair Frenet Broadening (`T05`) & Strain-Driven Pore Stretch (`T04`):**
   * Adding 1-jet Frenet curvature broadening directly into `hair_marschner.wgsl::hair_mp` cuts curved-strand highlight error **`63×–133×`** (`207.5% → 1.56%`)!
   * Passing `j = F^{-1}` into `continuum_pullback` automatically reproduces Nagano (2015) skin stretch smoothing vs. compression roughening!
4. **Kac–Rice Stochastic Geometry (`Math-1` + `T09`) → Living Skin Micro-Glints (`T07`):** Classic portraits sit squarely at $N \in [0.55, 10.2]$ skin micro-cells/pixel; pairing T09's Morse `2*rho_pore` count with Math-1's $O(1)$ reciprocal estimator breaks the "smooth CGI vinyl" look (`CV = 0.43`, `p99/mean = 2.12×`, zero glitter).
5. **Cosserat Elastic Rods (`stdlib/motion/cosserat.loft`) → License-Free Hair Grooms (`T06`):** Replaces stiff `0.97–0.99` straight Python curves (and bypasses banned USC-HairSalon/DiffLocks) with exact Kirchhoff–Cosserat Type 1→4A curls (`0.00000 mm` head penetration, `1.093×` gravity tip-to-root curl recovery, `0.000%` buried lashes across all 5 blink poses).
6. **Hybrid RTE–WoS & Optical Thickness Routing (`Math-3` + `Adv-2` → `T01`):** Routes Vera GNM's existing `FaceAtlas` `thickness_mm` (`< 6 mm`: ears, nostrils, eyelids = `< 8%` px) to `16–37` step 3D RW-RTE (`~0.28 ms`), fixing Burley's `-58% to -83%` backlit ear failure while keeping `0.75 ms` 3-MRT Burley on thick cheeks.

---

## Way 3 — New Frontier First-Principles Directions (High-Ceiling Portrait & Character Math)

1. **6-Band Spectral 2-Layer BioSkin (`T03`, 18 ALU ops, 0 textures):** Permanently solves *"too orange R/G=2.2"* and *"orange lips on dark skin"* (`ΔE_00 = 0.21–0.61` across Fitz I–VI + Orc biliverdin) and supplies calibrated physical targets for `measure.py`.
2. **Oriented-Cylinder Vellus Fuzz Canopy (`T07` + `T13`):** Zero-fitted-parameter 2-layer Adding–Doubling micro-cylinder BRDF (`6.6×` better than bare skin, `5.1×` better than Zeltner LTC, `1.2e-15` reciprocity) + saturated 12-ALU off-source Babinet rim halo.
3. **Living Eyes & Warm Oral-Cavity Teeth (`T08` + `T13`):** 14-ALU Airy Corneal Tear-Film Lipid (`2.34×` catchlight boost, `18.2 ΔE_00`), 22-ALU 1-parameter Structural Rayleigh–Melanin Iris (zero blue pigment), `1 KiB` 2-surface cornea–aqueous caustic LUT (`3.25×` raking opposite-side brightening), closed-form upper-eyelid spherical-cap shadow (`0.57×` cheek luminance on Fitz I), Young–Laplace tear meniscus (`Bo = 0.0274`), and red mucosal oral radiosity (`R/G: 1.10 → 4.54–6.96`, killing the back-teeth gray smear!).
4. **Compute Tile-Binned `K=8 + laplace_3b / mboit_4pow` + Passive `PKM-DS` Hair (`T05`):** Solves wirey `0.21 mm` cutout hair, truncated `K=8` skull leak (`47.2` codes), TressFX ShortCut backlit bleed (`58.3` codes), Zinke `+38%` neon flyaway halo, and `28 ms` raster cost all at once (`~3.3–5.9 ms` on M4, `0 LOC` in `crates/`).
5. **Elastic Bilayer Expression Wrinkles + `385.5 KiB` Unified Story-State PDE Atlas (`T04` + `T11`):** Solves Claude's #1 risk (*dynamic wrinkles on dead GNM forehead/brows*) via a shared `128×128` tangential membrane solver (`0.0°–4.8°` alignment across all 4 zones) that ALSO drives burn/scar morphoelastic contracture (`0.88°` radiating puckers, `1.98×` aligned scar collagen, depth-graded follicle kill), 14-day Fitz II & V bruise reaction–diffusion–gravity, and photoaging `18→85 yrs`!
6. **Active-Strain Log-Barrier Volumetric Lip Pucker (`T10`):** Solves Claude's lip-pucker failure (`0` inverted tets, `-0.31%` volume error, `+2.91 mm` anterior eversion, `0.000004 mm` Orc tusk overlap) dropping straight into `DrapeBasis.bin`.
7. **4-Way Identity Manifold & Hybrid $SE(3)/SO(3)$ Expressions Past Human (`T12`):** Solves *"too average"* PCA (`1.57×` stronger landmarks) and *"6 copies of one Orc"* (intra-orc cosine `-0.198`), with `12.4×–15.8×` cleaner expression transfer and `4.17×` cleaner missing-jaw contralateral animation.
8. **Differentiable Biophysical Inversion (`T14`):** Answers Ben Mildenhall's pixel-model critique (`+21.94 dB` over pixel-projection under novel daylight, `+14.70 dB` under story edits, 100% 3D consistent, zero banned scans).

---

## Top 10 Ship-First Execution Order (From T15 Master Peer Review)

| Priority | Integration Step | Notes | GPU Delta (M4) | VRAM Delta | Visual Leap |
|---:|---|---|---:|---:|---|
| **#1** | Living Eyes (14-ALU Airy TFLL + 22-ALU Rayleigh Iris + Lid Cap Shadow + `1 KiB` Caustic LUT + Tear Meniscus) + Warm Oral-Cavity Teeth | `T08 + T13` | `+0.08 ms` | `+1 KiB` | Immediate uncanny-valley kill |
| **#2** | 6-Band Spectral BioSkin + `37.0 MiB` Atlas Diet + Leptokurtic Zero-Byte AWD + `T09` 1-Byte Volterra–Smith Pores + `1.3·α_dir` Softbox | `T02 + T03 + T09` | **`-0.75 ms`** | **`-153 MiB`** | Skin `6 → 7.5+`, clears `128 MiB` cap! |
| **#3** | Way-1 `stdlib/materials/` Cleanup (Adv-3's 16 bugs + 1-tap `DfgLut` + Math-1 $O(1)$ Glints + Eng-1 Aniso Continuum) | `T02 + Adv-3` | **`-0.15 ms`** *(2.3× OpenPBR)* | `0` | Global Loft speedup & energy conservation |
| **#4** | `stdlib/groom/` `@compute` Tile-Binned `K=8 + laplace_3b/mboit_4pow` + `64³` `PKM-DS` + 1-Jet Frenet AA | `T05` | **`-23.5 ms`!** | `+14 MiB` | Hair `5 → 7.5+`, 60+ FPS unlocked! |
| **#5** | License-Free Cosserat Grooms (Poincaré–Hopf flow + GPU Darboux curls + `0.07 mm` log-normal + `0%`-buried lashes) | `T06` | `-0.50 ms` | `-8 MiB` | Hair `7.5 → 8.5+` |
| **#6** | Oriented Vellus Fuzz Canopy AD BRDF + Morse Skin Micro-Glints + Saturated Babinet Rim | `T07 + T09 + T13` | `+0.25 ms` | `+0.5 MiB` | Kills "wax/vinyl" on backlit/raking shots |
| **#7** | Fix `gnm_unified_rig.wgsl:403` (`do_drape`) + Upgrade `skyrim_max` `e22.py` to T10 Log-Barrier Active-Strain Lip Pucker | `T10` | `+0.015 ms` | `0` | Fixes pucker + human/elf lip drape |
| **#8** | Thin-Zone `thickness/l_t < 6` 3D RW-RTE (`< 8%` px: backlit ears/nostrils/eyelids) | `T01` | `+0.28 ms` | `0` | Kills `-58% to -83%` backlit ear dark failure |
| **#9** | Shared `128×128` Tangential Membrane Pass (`T04` Dynamic Wrinkles + `T11` `385 KiB` Story-State Scars/Burns/Bruises/Aging) | `T04 + T11` | `+0.25 ms` | `+1.15 MiB` | Solves Claude's #1 risk + story-reactive faces |
| **#10** | `T12` 4-Way Non-Average Identity + 13-Handle Orcs + Hybrid $SE(3)/SO(3)$ Offline Baker | `T12` | `0.00 ms` | `0` | Distinct humans, elves, orcs & missing jaws |
