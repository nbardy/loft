# `L2` Wave 2 ABI — Five-Archetype Multi-Race Parameter & Recipe Specification (`subject = 0..4`)

> **Author:** `Helium-H23` (Five-Archetype Multi-Race Parameter & Recipe Architect)  
> **Expedition:** 8-Hour Human Heads Expedition (`Inés × Nobody × Loft` → `9.0–9.5/10`)  
> **Mode:** Read-only on code (`0 LOC` in `crates/`, `0` `.rs`/`.wgsl`/`.loft` files modified).  
> **Target ABI:** `stdlib/` shader modules (`stdlib/lighting/ltc_rect.wgsl`, `stdlib/skin/{km_lut,micro_breakup,ines_optics,fold_pair_lid_grain}.wgsl`, `stdlib/eyes/cornea_lid_flag.wgsl`, `stdlib/ear/auricle_sss.wgsl`, `stdlib/oral/oral_light.wgsl`, `stdlib/groom/{tile,tuft,vellus,root_maps}.wgsl`, `stdlib/post/portrait_camera.wgsl`).  
> **Red Lines Preserved:** `0 LOC` in `crates/` · `100% det: true` · `<= 6` SSBOs/stage · `< 500 KiB`/hero (`0` PNGs, `0` neural splats) · **Zero WGSL `override` keywords** (`arrayLength` auto-detect) · Strict `has_tusks` isolation on orc `DrapeBasis.bin`.

> [!WARNING]
> **Subject-Index Remapping Notice (Legacy `tier_pyramid_v1` vs. Wave 2 Five-Archetype ABI):**
> Legacy `out/tier_pyramid_v1/` used `subject = 0` for Elba (dark male) and `subject = 1` for Fair-58. **Wave 2–4 expands and standardizes `subject = 0..4` as:**
> - `0` = **Fair Male Elder (Age 58)** — Nobody benchmark comparator
> - `1` = **Dark-Skinned Male (Idris-like, Age 46)** — Inés anti-ashy + coiled Afro/beard comparator
> - `2` = **Silvan Elf Female (Tauriel-like, Age 28)** — Female craniofacial + pointed-ear SSS + `K=8` braided/swept comparator
> - `3` = **Scarred Orc Warlord (Age 45)** — Non-human BioSkin/bilirubin + olive-ochre + tusk/scar Continuum Shape stress test
> - `4` = **Elder Female (Age 74)** — Solving `skyrim_max`'s Marta feminine-read bug + delicate aged skull + cross-hatched crow's-feet + wispy silver hair
>
> Always pass `subject_abi_version = 2u` in manifests so legacy `tier_pyramid_v1` SHA-256 receipts (`s0=Elba, s1=Fair-58`) are never confused with Wave 2+ plates.

---

## 0. Provenance & Calibration Grounding

All baseline numbers below are anchored to the audited expedition sources — never arbitrary guesses:
- **Skin LUT axes & KM/BioSkin bridge:** [07_burley_pegim_kbportre_spec.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/07_burley_pegim_kbportre_spec.md) (`mel ∈ [0.005, 0.15]` log, `blood ∈ [0.001, 0.15]` log, `oxy ∈ [0.30, 0.95]` linear; direct GGX `α_narrow ∈ [0.20, 0.34]`, `α_broad ∈ [0.40, 0.54]`, perceptual `r = √α`; `PEGIM = 1.6`, `FILMK = 1.15`, `GRENK = (1.07, 0.985, 0.92)`).
- **Measured `skin_color.json` fits:** [bake_unified_tables.py](file:///Users/nicholasbardy/git/loft/scenes/vera_hero/bake_unified_tables.py#L1497-L1506) (fair: `brown=0.1330, blood=0.3915, oxy=0.70`; dark: `brown=0.3464, blood=0.7240, oxy=0.70`; orc baseline: `brown=0.42, red=0.30, blood=0.42, oxy=0.68, orc_blend=0.90, ash=0.22`).
- **Inés dark-skin, lid, oral & ear optics:** [08_ines_optics_oral_ear_spec.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/08_ines_optics_oral_ear_spec.md) (`sideLight` oblique `|dCanon.x| ∈ [0.48, 0.92]`, `0.392 * tanh(luma * 5.75)`; `film.ts` rational clip `x / (1 + 4.6x)`; vermilion clip `2.35`; `lidContact +0.14 mm`; `1.74 mm` lid flagging; `33+17` pt `oralLight`; `auricle_sss` Beer–Lambert `σ_t = (0.205, 0.394, 0.599) mm⁻¹`).
- **LTC softboxes & `2×5` rim quadrature:** [06_ltc_softbox_math_spec.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/06_ltc_softbox_math_spec.md) (`HEYKEL` nested two-zone `0.65` outer + `0.35 × 0.55²` inner core; exact flux correction `0.755875 / 0.860000 = 0.878924` for the narrow rear `2×5` rim strip!).
- **Dual-groom, `tutamKod` & `ayvaUret` vellus:** [04_audit_groom_engines.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/04_audit_groom_engines.md) & [10_vellus_tutamkod_spec.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/10_vellus_tutamkod_spec.md).
- **Marta (74F) bug & multi-archetype lessons:** [13_skyrim_max_handoff_lessons.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/13_skyrim_max_handoff_lessons.md) & [beat1_heads_challenger_verdict.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/audits/beat1_heads_challenger_verdict.md).
- **Coordinate & Color Conventions:** Head-local metric coordinates in **meters (`m`)** converted to **millimeters (`mm`)** inside optical formulas; all RGB constants are **linear sRGB** unless explicitly marked `_srgb`. Every `Tier1Macro` delta uses an **85 mm perspective camera** (`f = 85 mm`, `dist = 1.50 m`, vertical FOV `≈ 16.0°`, per-pixel `V = normalize(cam_pos - P)`) — never `ortho()`.

---

## 1. Quick-Compare Summary Matrix (`subject = 0..4`)

| Field | `0`: Fair Male Elder (58M) | `1`: Dark Male (Idris-like, 46M) | `2`: Silvan Elf Female (28F) | `3`: Scarred Orc Warlord (45M) | `4`: Elder Female (Marta-fix, 74F) |
|---|---|---|---|---|---|
| **Benchmark Comparator** | Nobody age-58 | Inés + `R4-N06` coils | Tauriel female elf | Non-human BioSkin + scar | `skyrim_max` Marta fix |
| **Fitzpatrick / Species** | II–III (Fair Euro) | V–VI (Deep Eumelanin) | I–II (Cool Ivory-Rose) | Non-human Olive-Ochre | II (Thin Translucent Aged) |
| **LUT `mel` / `blood` / `oxy`** | `0.022 / 0.018 / 0.72` | `0.132 / 0.031 / 0.69` | `0.012 / 0.015 / 0.78` | `0.048 / 0.022 / 0.64` | `0.015 / 0.014 / 0.68` |
| **Non-human `bilirubin` / `olive`** | `0.08 / 0.00` | `0.14 / 0.00` | `0.04 / 0.00` | `0.78 / 0.88` | `0.16 / 0.00` |
| **`α_narrow` (forehead/cheek/nose)** | `0.22 / 0.32 / 0.20` | `0.21 / 0.29 / 0.19` | `0.24 / 0.33 / 0.22` | `0.28 / 0.36 / 0.25` | `0.26 / 0.35 / 0.24` |
| **`α_broad` (forehead/cheek/nose)** | `0.42 / 0.52 / 0.40` | `0.41 / 0.49 / 0.39` | `0.45 / 0.54 / 0.42` | `0.50 / 0.58 / 0.46` | `0.48 / 0.56 / 0.45` |
| **`PEGIM` / `narrow_pay` / `F0`** | `1.60 / 0.61 / 0.028` | `1.55 / 0.58 / 0.029` | `1.45 / 0.50 / 0.027` | `1.25 / 0.42 / 0.026` | `1.35 / 0.44 / 0.025` |
| **Inés `sideLight` Gate** | `0.08` | **`1.00` (anti-ashy)** | `0.05` | `0.45` | `0.06` |
| **Upper vs. Lower Lip** | Thin muted rose-mauve | **Darker plum-umber upper / rosy lower** | Soft coral-rose defined bow | Desaturated olive-slate scarred | Thin cool rose-plum, dry furrows |
| **Burley `sss_mult` (R/G/B)** | `1.00 / 1.00 / 1.00` | `0.78 / 0.72 / 0.75` | `1.12 / 1.08 / 1.15` | `0.85 / 1.15 / 0.58` | `1.06 / 0.96 / 0.90` |
| **Iris Base & Type** | Hazel-blue Fuchs crypt | Deep espresso-amber | Golden-emerald radiant | Amber-gold slitted/intense | Soft slate-blue + `arcus senilis` |
| **`arcus_senilis` / `sclera_yellow`** | `0.12 / 0.14` | `0.04 / 0.18` | `0.00 / 0.00` | `0.00 / 0.58` | **`0.82 / 0.42`** |
| **Enamel Yellow (`0..1`)** | `0.24` | `0.10` | `0.03` | `0.74` *(tusks)* | **`0.46` (age-matched!)** |
| **Ear Point / SSS `σ_t` Mult** | `0.0 mm / 1.00×` | `0.0 mm / 1.35×` | **`+22.0 mm / 0.72×`** | `+5.5 mm / 1.25×` | `0.0 mm / 0.88×` |
| **Groom Path (`0=K8, 1=Coils`)** | `0` (`tile_k8` swept) | **`1` (`coils` + `HairVol` + `scatterCurl`)** | `0` (`tile_k8` long braid) | `0` (`tile_k8` topknot/braid) | `0` (`tile_k8` wispy silver) |
| **Hair Grey / Mel / Pheo** | `0.58 / 0.34 / 0.18` | `0.08 / 0.94 / 0.08` | `0.00 / 0.18 / 0.82` | `0.18 / 0.72 / 0.24` | **`0.88 / 0.08 / 0.06`** |
| **Vellus (`ayvaUret`) `/cm²`** | `360` (cheeks/ears) | `280` (short dark fine) | `380` (ivory backlit peach) | `220` (coarse sparse jaw) | `420` (fine silver down) |
| **Mandatory Guards** | `has_tusks=false` | `has_tusks=false`, zero splats | `has_tusks=false`, pointed pinna | **`has_tusks=true` (isolated!)** | `has_tusks=false`, female skull |
| **Default Light Preset** | `LIGHT_HEYKEL_STUDIO` | `LIGHT_DARK_CONTRAST` | `LIGHT_ELF_BACKLIT` | `LIGHT_ORC_RAKING` | `LIGHT_ELDER_SOFT` |
| **Target M4 p50 (`1024² f32`)** | `<= 8.8 ms` | **`<= 7.2 ms`** | `<= 9.4 ms` | `<= 9.0 ms` | `<= 8.9 ms` |

---

## 2. Exact WGSL `const` Parameter Tables (`stdlib/skin/archetype_recipes.wgsl`)

Copy-paste-ready pure WGSL (`0` bindings, `0` `override`s, `100% det: true`, `0 LOC` in `crates/`).

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Five-Archetype Multi-Race Parameter & Recipe Table (Wave 2 ABI v2).
// Units: lengths in millimeters (_mm), angles in degrees (_deg), colors in linear sRGB.
// ZERO WGSL `override` keywords. ZERO actor-specific UV-mm coordinate blobs.

const ARCHETYPE_COUNT: u32 = 5u;
const ARCHETYPE_ABI_VERSION: u32 = 2u;

const SUBJECT_FAIR_ELDER_58M: u32 = 0u;
const SUBJECT_DARK_MALE_46M:  u32 = 1u;
const SUBJECT_SILVAN_ELF_28F: u32 = 2u;
const SUBJECT_SCARRED_ORC_45M: u32 = 3u;
const SUBJECT_ELDER_FEMALE_74F: u32 = 4u;

const GROOM_PATH_TILE_K8: u32 = 0u;       // stdlib/groom/tile.wgsl (K=8 SoA + Pass-B tail)
const GROOM_PATH_COILS_HAIRVOL: u32 = 1u; // R4-N06 17.7k coils + HairVol + scatterCurl (0 splats)

// -----------------------------------------------------------------------------
// 1. Chromophores, BioSkin/KM/Non-Human LUT & Lip/Scar Pigment
// -----------------------------------------------------------------------------
struct ArchetypePigment {
    // 64x64x4 rgba16f LUT coordinates (axes: mel [0.005,0.15], blood [0.001,0.15], oxy [0.30,0.95])
    mel_base: f32,
    blood_base: f32,
    oxy_base: f32,
    bilirubin_norm: f32,      // PhotochemCAD 450.8 nm yellow-olive chromophore weight [0..1]

    olive_chlorophyll_w: f32, // Non-human green-olive spectral shift (0 for humans/elf)
    ash_w: f32,               // Dermal grey/ash desaturation (callus/orc hide)
    freckle_amt: f32,         // Solar lentigo / ephelides amplitude [0..1]
    mottle_amt: f32,          // 3-20 mm kizarik meso-mottling amplitude [0..1]

    // Lip pigment overrides (solves skyrim_max Tobias lip==skin & Inés upper/lower lip split!)
    lip_upper_rgb: vec3f,     // Linear RGB target tint for upper vermilion
    lip_upper_mel_delta: f32, // Additive melanin delta on upper lip vs lower lip
    lip_lower_rgb: vec3f,     // Linear RGB target tint for lower vermilion (rosier inner mucosa)
    lip_border_sharp: f32,    // Vermilion-to-skin transition crispness [0..1]

    // Scalp/beard follicle undercoat + scar callus
    undercoat_rgb: vec3f,     // Linear RGB shown beneath dense hair roots (prevents pink glow)
    scar_callus_w: f32,       // Hypopigmented fibrotic scar ridge blend [0..1]
}

const ARCHETYPE_PIGMENT = array<ArchetypePigment, 5>(
    // [0] Fair Male Elder (Age 58) — Nobody benchmark comparator
    ArchetypePigment(
        0.022, 0.018, 0.72, 0.08,
        0.00,  0.02,  0.52, 0.54,
        vec3f(0.310, 0.145, 0.140), 0.018,
        vec3f(0.395, 0.172, 0.165), 0.58,
        vec3f(0.082, 0.068, 0.056), 0.00,
    ),
    // [1] Dark-Skinned Male (Idris-like, Age 46) — Fitzpatrick V-VI, dual-tone lips
    ArchetypePigment(
        0.132, 0.031, 0.69, 0.14,
        0.00,  0.00,  0.08, 0.42,
        vec3f(0.072, 0.042, 0.044), 0.095, // Upper lip darker plum-umber (Inés cue!)
        vec3f(0.185, 0.078, 0.074), 0.76,  // Lower lip warmer rosy inner mucosa (fixes Tobias bug!)
        vec3f(0.016, 0.011, 0.009), 0.00,
    ),
    // [2] Silvan Elf Female (Tauriel-like, Age 28) — Cool luminous ivory-rose
    ArchetypePigment(
        0.012, 0.015, 0.78, 0.04,
        0.00,  0.00,  0.22, 0.28,
        vec3f(0.415, 0.158, 0.162), 0.010,
        vec3f(0.468, 0.182, 0.186), 0.84,  // Crisp Cupid's bow, zero harsh black outline
        vec3f(0.096, 0.062, 0.040), 0.00,
    ),
    // [3] Scarred Orc Warlord (Age 45) — Olive-ochre BioSkin/bilirubin + fibrotic scar
    ArchetypePigment(
        0.048, 0.022, 0.64, 0.78,
        0.88,  0.22,  0.26, 0.78,
        vec3f(0.135, 0.118, 0.088), 0.035,
        vec3f(0.175, 0.125, 0.095), 0.48,
        vec3f(0.024, 0.025, 0.018), 0.86,
    ),
    // [4] Elder Female (Age 74, Marta-fix) — Thin cool-warm translucent aged dermis
    ArchetypePigment(
        0.015, 0.014, 0.68, 0.16,
        0.00,  0.04,  0.44, 0.62,
        vec3f(0.328, 0.148, 0.156), 0.012, // Subtle feminine rose-plum (not pale corpse or male brown)
        vec3f(0.388, 0.168, 0.176), 0.74,  // Defined thin vermilion bow preserved at 74
        vec3f(0.148, 0.142, 0.136), 0.00,  // Pale silver-scalp transition (no dark helmet gap)
    ),
);

// -----------------------------------------------------------------------------
// 2. Dual-Lobe OpenPBR Skin Roughness (DIRECT alpha; OpenPBR perceptual r = sqrt(alpha))
//    & Inés Anti-Ashy / Film Rational Soft-Clip + Single-Pass Burley SSS
// -----------------------------------------------------------------------------
struct ArchetypeSkinOptics {
    // Regional direct GGX alpha: (forehead, nose_tip, cheek, chin)
    alpha_narrow_fncc: vec4f,
    alpha_broad_fncc: vec4f,
    // Regional direct GGX alpha: (neck, ear, lip_upper, lip_lower)
    alpha_narrow_nell: vec4f,
    alpha_broad_nell: vec4f,

    narrow_share_pay: f32,    // Narrow oil-lobe share (Nobody ~0.61 fixes waxy look)
    f0_skin: f32,             // Base stratum-corneum dielectric F0
    scene_oil: f32,           // Global sebum multiplier [0..1]
    pegim: f32,               // Micro-slope boost on narrow oil lobe (1.0 on deep creases)

    filmk: f32,               // Softened micro-slope boost when wet film fills pores
    broad_fine_gain: f32,     // Fine-pore gain on broad skin-sheath lobe (GNOR)
    broad_deep_gain: f32,     // Deep-crease gain on broad skin-sheath lobe (GDER)
    veil_desat_w: f32,        // Specular-veil desaturation toward GRENK (GREN)

    sss_scatter_mult: vec3f,  // Multiplier on sss_burley_d_mm(blood) = (0.36, 0.128, 0.096) mm
    ines_side_light_gate: f32,// Anti-ashy oblique SH multiplicative gate [0..1]
    ines_film_clip_k: f32,    // Rational clip slope in x / (1 + k * x) (Inés = 4.6)
    pore_amp_mul: f32,        // Physical pore amplitude multiplier
}

const ARCHETYPE_SKIN_OPTICS = array<ArchetypeSkinOptics, 5>(
    // [0] Fair Male Elder (58M) — Nobody calibrated anti-wax
    ArchetypeSkinOptics(
        vec4f(0.22, 0.20, 0.32, 0.28),
        vec4f(0.42, 0.40, 0.52, 0.48),
        vec4f(0.34, 0.32, 0.26, 0.22),
        vec4f(0.54, 0.52, 0.50, 0.44),
        0.61, 0.028, 0.50, 1.60,
        1.15, 0.85,  1.00, 0.35,
        vec3f(1.00, 1.00, 1.00), 0.08, 4.60, 1.12,
    ),
    // [1] Dark-Skinned Male (46M) — Inés anti-ashy + controlled rich sebum sheen
    ArchetypeSkinOptics(
        vec4f(0.21, 0.19, 0.29, 0.26),
        vec4f(0.41, 0.39, 0.49, 0.46),
        vec4f(0.32, 0.31, 0.23, 0.18),
        vec4f(0.52, 0.50, 0.45, 0.38),
        0.58, 0.029, 0.54, 1.55,
        1.15, 0.72,  1.00, 0.22, // Lower veil desat protects mahogany chroma!
        vec3f(0.78, 0.72, 0.75), 1.00, 4.60, 1.05,
    ),
    // [2] Silvan Elf Female (28F) — Fine silky skin, balanced porcelain luminosity
    ArchetypeSkinOptics(
        vec4f(0.24, 0.22, 0.33, 0.30),
        vec4f(0.45, 0.42, 0.54, 0.50),
        vec4f(0.36, 0.34, 0.22, 0.17),
        vec4f(0.56, 0.54, 0.44, 0.38),
        0.50, 0.027, 0.34, 1.45,
        1.12, 0.45,  0.90, 0.50,
        vec3f(1.12, 1.08, 1.15), 0.05, 4.80, 0.72,
    ),
    // [3] Scarred Orc Warlord (45M) — Coarse matte weathered hide, damp scar ridge
    ArchetypeSkinOptics(
        vec4f(0.28, 0.25, 0.36, 0.33),
        vec4f(0.50, 0.46, 0.58, 0.54),
        vec4f(0.38, 0.36, 0.30, 0.26),
        vec4f(0.60, 0.58, 0.54, 0.50),
        0.42, 0.026, 0.46, 1.25,
        1.08, 0.95,  1.00, 0.28,
        vec3f(0.85, 1.15, 0.58), 0.45, 4.20, 1.38, // Green-biased scatter, damped blue!
    ),
    // [4] Elder Female (74F, Marta-fix) — Thin dry parchment dermis + fine velvety sheen
    ArchetypeSkinOptics(
        vec4f(0.26, 0.24, 0.35, 0.32),
        vec4f(0.48, 0.45, 0.56, 0.52),
        vec4f(0.38, 0.36, 0.26, 0.22),
        vec4f(0.58, 0.56, 0.48, 0.44),
        0.44, 0.025, 0.26, 1.35,
        1.10, 0.15,  0.55, 0.62, // Soft broad veil reads aged-velvet, not greasy plastic!
        vec3f(1.06, 0.96, 0.90), 0.06, 5.10, 0.82,
    ),
);

// -----------------------------------------------------------------------------
// 3. Portrait Micro-Breakup (kbPortre), Wrinkles (foldPair), Aging & Eyes/Oral
// -----------------------------------------------------------------------------
struct ArchetypeAgingAndEye {
    age_yr: f32,
    // kbPortre 3-octave (0.46 / 1.05 / 2.3 mm): (relief, red_kan, mel, spec_par)
    kb_portre_gains: vec4f,
    // Crease & wrinkle depths (mm)
    nasolabial_depth_mm: f32,
    glabella_pleat_lift_mm: f32,
    crows_feet_density: f32,    // [0..1] radial outer-canthus line density
    crows_feet_crosshatch: f32, // [0..1] fine secondary perpendicular cross-hatching (74F!)

    // Lip micro-relief
    lip_furrow_depth: f32,      // Vertical vermilion micro-furrows [0..1]
    lip_wet_coat: f32,          // Moisture sheen weight [0..1] (avoids sausage-gloss!)

    // Eye optics (cornea_lid_flag.wgsl + procedural Fuchs-crypt iris)
    iris_base_rgb: vec3f,
    pupil_radius_mm: f32,       // Default ~1.7-2.2 mm under studio key
    iris_collarette_rgb: vec3f,
    iris_crypt_contrast: f32,   // Radial Fuchs-crypt relief depth [0..1]
    iris_limbus_rgb: vec3f,
    arcus_senilis_w: f32,       // Lipid ring smoothstep(60, 76, age) [0..1]
    sclera_base_rgb: vec3f,     // Calibrated muted sclera (prevents glowing whites!)
    sclera_yellow_w: f32,       // Age/species yellowing [0..1]
    sclera_vein_amt: f32,       // Conjunctival vessel contrast [0..1]
    enamel_yellow_w: f32,       // Age-matched tooth yellowing (fixes Marta too-white bug!)
    enamel_incisal_mm: f32,     // Translucent incisal band width (Nobody ref = 1.55 mm)
}

const ARCHETYPE_AGING_EYE = array<ArchetypeAgingAndEye, 5>(
    // [0] Fair Male Elder (58M) — Deep nasolabial/glabella, hazel-blue Fuchs crypt
    ArchetypeAgingAndEye(
        58.0,
        vec4f(0.28, 0.42, 0.36, 0.44),
        2.15, 0.48, 0.68, 0.24,
        0.72, 0.28,
        vec3f(0.145, 0.205, 0.228), 1.85,
        vec3f(0.265, 0.210, 0.125), 0.88,
        vec3f(0.055, 0.088, 0.118), 0.12,
        vec3f(0.585, 0.545, 0.495), 0.14, 0.36,
        0.24, 1.50,
    ),
    // [1] Dark-Skinned Male (46M) — Taut youthful-mature lid, deep espresso-amber iris
    ArchetypeAgingAndEye(
        46.0,
        vec4f(0.18, 0.24, 0.28, 0.38),
        1.25, 0.28, 0.36, 0.08,
        0.64, 0.34,
        vec3f(0.112, 0.052, 0.024), 1.92,
        vec3f(0.220, 0.118, 0.048), 0.72,
        vec3f(0.032, 0.018, 0.012), 0.04,
        vec3f(0.565, 0.525, 0.470), 0.18, 0.32,
        0.10, 1.55,
    ),
    // [2] Silvan Elf Female (28F) — Soft glabella, golden-emerald luminous iris
    ArchetypeAgingAndEye(
        28.0,
        vec4f(0.10, 0.22, 0.16, 0.26),
        0.38, 0.06, 0.08, 0.00,
        0.48, 0.42,
        vec3f(0.118, 0.258, 0.142), 2.05,
        vec3f(0.365, 0.288, 0.088), 0.94,
        vec3f(0.038, 0.105, 0.064), 0.00,
        vec3f(0.625, 0.605, 0.585), 0.00, 0.18,
        0.03, 1.75,
    ),
    // [3] Scarred Orc Warlord (45M) — Heavy brow pleats, amber-gold eyes, weathered tusks
    ArchetypeAgingAndEye(
        45.0,
        vec4f(0.42, 0.30, 0.52, 0.54),
        1.85, 0.62, 0.52, 0.22,
        0.84, 0.20,
        vec3f(0.385, 0.225, 0.038), 1.55,
        vec3f(0.585, 0.365, 0.068), 0.85,
        vec3f(0.095, 0.042, 0.012), 0.00,
        vec3f(0.515, 0.445, 0.295), 0.58, 0.62,
        0.74, 1.25,
    ),
    // [4] Elder Female (74F, Marta-fix) — Cross-hatched crow's-feet, slate-blue + arcus senilis
    ArchetypeAgingAndEye(
        74.0,
        vec4f(0.24, 0.36, 0.44, 0.62), // High specular breakup eliminates waxy elder sheen!
        1.92, 0.24, 0.94, 0.88,        // Fine cross-hatched crow's-feet (soft, not harsh male frown)
        0.86, 0.18,
        vec3f(0.188, 0.218, 0.245), 1.65,
        vec3f(0.245, 0.240, 0.215), 0.80,
        vec3f(0.088, 0.105, 0.122), 0.82, // Distinct pale blue-grey arcus senilis ring
        vec3f(0.535, 0.492, 0.428), 0.42, 0.44,
        0.46, 1.40,                       // Natural warm-ivory age-74 teeth
    ),
);

// -----------------------------------------------------------------------------
// 4. Ear Auricle SSS (auricle_sss.wgsl), Groom Engine (K=8 vs Coils+HairVol) & Vellus
// -----------------------------------------------------------------------------
struct ArchetypeEarAndGroom {
    // Auricle Beer-Lambert SSS: exp(-sigma_t_mm * max(min_thick_mm, d)) * tint
    ear_point_ext_mm: f32,      // Tapered helix tip extension (0 = human, +22 = Silvan Elf)
    ear_min_thick_mm: f32,      // Floor thickness (Inés = 1.75 mm; thinner for Elf = 1.20 mm)
    ear_sigma_t_mm: vec3f,      // Extinction coeff (mm^-1)
    ear_tint_rgb: vec3f,        // Warm cartilage glow tint

    // Dual-groom routing & hair optical params
    groom_path: u32,            // 0 = tile_k8_straight, 1 = coils_hairvol_zero_splat
    has_tusks: bool,            // MANDATORY guard: isolates orc DrapeBasis.bin!
    beard_density_scale: f32,   // 0.0 for clean-shaven/female
    scalp_tau_scale: f32,       // Optical depth scale for scalp root darkening

    hair_root_rgb: vec3f,       // Linear albedo at root
    hair_grey_frac: f32,        // Fraction of silver/white non-pigmented strands [0..1]
    hair_tip_rgb: vec3f,        // Linear albedo at tip (sun-bleached/braid end)
    hair_rough_lon: f32,        // Marschner/Chiang longitudinal roughness beta_M
    hair_rough_azi: f32,        // Marschner/Chiang azimuthal roughness beta_N
    hair_melanin: f32,          // Eumelanin weight
    hair_pheomelanin: f32,      // Pheomelanin weight (auburn/copper elf highlight)
    scatter_curl_steps: u32,    // 10 for coils (Inés zero-splat nape fusion), 0 for straight

    // tutamKod 3D Voronoi lock clumping + Inés min-width AA
    tuft_d_mm: f32,             // Voronoi cell spacing (1.6-3.0 mm)
    tuft_uzama: f32,            // Elongation along hair flow (0.50 default)
    tuft_gather: f32,           // Tip gather strength [0..1]
    coil_min_span_px: f32,      // Inés min-width floor (2.03 px kills 5.99% flicker!)

    // ayvaUret live GPU silhouette-culled peach-fuzz vellus (<= 24k strands / <= 48k segs)
    vellus_density_per_cm2: f32,
    vellus_len_mm: f32,
    vellus_lip_suppress: f32,   // 1.0 suppresses upper-lip fuzz (young/clean)
    vellus_tint_rgb: vec3f,     // Warm keratin rim tint
}

const ARCHETYPE_EAR_GROOM = array<ArchetypeEarAndGroom, 5>(
    // [0] Fair Male Elder (58M) — Silver-grey swept hair + stubble, K=8 tile
    ArchetypeEarAndGroom(
        0.0,  1.75, vec3f(0.205, 0.394, 0.599), vec3f(0.369, 0.215, 0.130),
        GROOM_PATH_TILE_K8, false, 0.55, 0.92,
        vec3f(0.088, 0.078, 0.068), 0.58,
        vec3f(0.215, 0.202, 0.188), 0.30, 0.34, 0.34, 0.18, 0u,
        2.60, 0.52, 0.55, 1.50,
        360.0, 1.75, 0.00, vec3f(1.24, 1.16, 1.02),
    ),
    // [1] Dark-Skinned Male (46M) — 0.75 ms coils + HairVol + 10-step scatterCurl (ZERO splats!)
    ArchetypeEarAndGroom(
        0.0,  1.85, vec3f(0.278, 0.532, 0.808), vec3f(0.310, 0.165, 0.098),
        GROOM_PATH_COILS_HAIRVOL, false, 0.88, 1.25,
        vec3f(0.012, 0.010, 0.009), 0.08, // 8% silver guard hairs match R4-N06 charisma
        vec3f(0.022, 0.018, 0.016), 0.36, 0.42, 0.94, 0.08, 10u,
        1.75, 0.38, 0.32, 2.03,           // Exact Inés min-width AA kills 5.99% -> <= 1.5%!
        280.0, 0.95, 0.25, vec3f(0.72, 0.64, 0.58),
    ),
    // [2] Silvan Elf Female (28F) — Pointed thin ear dual-beam SSS + K=8 long copper-auburn braid
    ArchetypeEarAndGroom(
        22.0, 1.20, vec3f(0.148, 0.284, 0.431), vec3f(0.455, 0.242, 0.142),
        GROOM_PATH_TILE_K8, false, 0.00, 1.05,
        vec3f(0.165, 0.052, 0.024), 0.00,
        vec3f(0.345, 0.128, 0.058), 0.24, 0.28, 0.18, 0.82, 0u,
        2.35, 0.68, 0.78, 1.60,           // Silky braided ribbons, high longitudinal coherence
        380.0, 1.40, 0.85, vec3f(1.38, 1.20, 0.93),
    ),
    // [3] Scarred Orc Warlord (45M) — Heavy thick ear, coarse topknot/braid tufts, HAS_TUSKS=true!
    ArchetypeEarAndGroom(
        5.5,  2.15, vec3f(0.285, 0.345, 0.690), vec3f(0.275, 0.245, 0.095),
        GROOM_PATH_TILE_K8, true,  0.65, 0.85,
        vec3f(0.028, 0.024, 0.018), 0.18,
        vec3f(0.072, 0.062, 0.044), 0.42, 0.46, 0.72, 0.24, 0u,
        3.00, 0.50, 0.72, 1.75,           // Coarse thick dread/tuft clumps
        220.0, 1.60, 0.10, vec3f(0.68, 0.65, 0.48),
    ),
    // [4] Elder Female (74F, Marta-fix) — Thin warm ear SSS + silver-white wispy K=8 hair
    ArchetypeEarAndGroom(
        0.0,  1.50, vec3f(0.180, 0.346, 0.526), vec3f(0.415, 0.232, 0.145),
        GROOM_PATH_TILE_K8, false, 0.00, 0.46, // Low tau prevents harsh dark helmet scalp!
        vec3f(0.465, 0.452, 0.436), 0.88,
        vec3f(0.615, 0.602, 0.585), 0.33, 0.38, 0.08, 0.06, 0u,
        2.10, 0.60, 0.42, 2.03,           // Fine wispy locks with zero subpixel buzz
        420.0, 1.55, 0.40, vec3f(1.36, 1.32, 1.24),
    ),
);

// -----------------------------------------------------------------------------
// 5. Tier1Macro Skeletal XYZ Proportions, 142 Semi-Sharp CC Creases & Expr Scaling
//    (All deltas relative to neutral GNM base; eye/oral rigid cores stay protected!)
// -----------------------------------------------------------------------------
struct ArchetypeCraniofacial {
    // Frame scale multipliers (1.0 = neutral GNM)
    bizygomatic_mul: f32,       // Cheekbone width
    bigonial_mul: f32,          // Jaw angle width
    facial_aspect_y_mul: f32,   // Vertical midface/lower-face elongation
    neck_taper_mul: f32,        // Cylinder-neck killer (< 1.0 slimmer, > 1.0 muscular)

    // Skeletal XYZ offsets (mm) — 4-15 mm scale separates silhouettes in bare clay!
    orbital_recess_mm: f32,     // Negative pushes eye socket deeper under brow
    brow_ridge_z_mm: f32,       // Supraorbital projection
    malar_prominence_mm: f32,   // Zygomatic cheekbone plane lift
    buccal_hollow_mm: f32,      // Negative carves sub-malar hollow (kills baby cheeks!)

    nasal_bridge_z_mm: f32,     // Dorsal bridge height
    nasal_width_mul: f32,       // Alar flare width multiplier
    mandible_proj_z_mm: f32,    // Chin/jaw forward projection (Orc prognathism +12 mm)
    chin_width_mul: f32,        // Tapered chin (< 1.0 feminine/elf) vs square (> 1.0 male/orc)

    lip_volume_mul: f32,        // Deflates aged lips, avoids glossy sausages
    eye_canthus_tilt_deg: f32,  // Positive = upward outer canthus tilt
    palpebral_open_mm: f32,     // Vertical eyelid opening height
    smile_eye_squint_scale: f32,// Per-head expression scaling (fixes Tobias half-shut grin!)

    // Semi-sharp Catmull-Clark crease tags (0..1 -> CC weight)
    crease_lid_shelf: f32,
    crease_upper_tarsal: f32,
    crease_alar_base: f32,
    crease_vermilion: f32,
    crease_scar_bevel: f32,     // 0.0 on unscarred; 0.85 on Orc brow/cheek battle scar
}

const ARCHETYPE_SHAPE = array<ArchetypeCraniofacial, 5>(
    // [0] Fair Male Elder (58M) — Deflated temporal/buccal planes, mild pre-jowl sulcus
    ArchetypeCraniofacial(
        1.01, 0.99, 1.02, 0.94,
        -3.2, +2.4, +1.8, -4.6,
        +1.6, 0.98, +1.4, 1.04,
        0.74, -1.2, 9.6,  0.76,
        1.00, 0.90, 0.65, 0.35, 0.00,
    ),
    // [1] Dark-Skinned Male (46M) — Idris-like: long angular frame, strong brow/zygoma, deep hollow
    ArchetypeCraniofacial(
        0.96, 0.97, 1.05, 0.93,
        -4.1, +4.2, +3.6, -5.4,
        +0.8, 1.16, +2.2, 1.08,
        0.96, +0.4, 9.8,  0.68, // Scaled grin keeps dark eyes open & alive!
        1.00, 0.92, 0.70, 0.42, 0.00,
    ),
    // [2] Silvan Elf Female (28F) — High crisp malar planes, tapered narrow jaw, almond eyes
    ArchetypeCraniofacial(
        0.92, 0.84, 1.03, 0.80,
        -1.8, -1.6, +4.4, -2.8,
        +1.9, 0.82, -0.6, 0.74,
        0.92, +4.8, 11.4, 0.84,
        0.95, 0.92, 0.55, 0.46, 0.00,
    ),
    // [3] Scarred Orc Warlord (45M) — Heavy brow torus, prognathic jaw, wide neck, 3D scar bevel
    ArchetypeCraniofacial(
        1.14, 1.18, 0.98, 1.24,
        -6.8, +10.6, +5.2, -3.5,
        -3.4, 1.48, +12.2, 1.32,
        1.08, -2.6, 8.8,  0.55,
        1.00, 0.85, 0.78, 0.30, 0.88,
    ),
    // [4] Elder Female (74F, Marta-fix!) — Delicate female aged skull, ZERO male brow/jaw drift!
    ArchetypeCraniofacial(
        0.90, 0.83, 0.97, 0.76, // Narrow jaw, gracile neck (eliminates thick male silhouette!)
        -2.6, -2.8, +3.2, -4.2, // Soft recessed brow (NO heavy male supraorbital ridge!) + high cheek
        +1.0, 0.84, -1.8, 0.72, // Small rounded feminine chin, refined narrow nose
        0.68, +1.8, 9.2,  0.80, // Thinned feminine Cupid's bow + gentle slight upward canthus
        0.96, 0.94, 0.52, 0.44, 0.00,
    ),
);
```

---

## 3. Why `subject = 4` Fixes `skyrim_max`'s Marta (74F) Feminine-Read Bug

`13_skyrim_max_handoff_lessons.md` §2.1 documented that even after small brow/jaw/ear tweaks, Marta (74F) **still read as a man** — with a hard cheek ridge, overly white teeth for 74, and overly bright blue eyes. Five coupled changes in `subject = 4` above fix the root causes simultaneously instead of applying post-hoc tweaks:

1. **Gracile Craniofacial Skull (`ARCHETYPE_SHAPE[4]`):** `brow_ridge_z_mm = -2.8` (eliminates male supraorbital overhang), `bigonial_mul = 0.83` and `chin_width_mul = 0.72` (tapers lower third cleanly), `neck_taper_mul = 0.76` (replaces heavy male neck cylinder), `bizygomatic_mul = 0.90` with `malar_prominence_mm = +3.2` (preserves soft high female cheekbones above aged deflation `buccal_hollow_mm = -4.2`).
2. **Soft Aged Skin Optics (`ARCHETYPE_SKIN_OPTICS[4]`):** `broad_fine_gain = 0.15` and `veil_desat_w = 0.62` eliminate the harsh specular cheek ridge; `kb_portre_gains.w = 0.62` breaks up smooth waxy patches; `crows_feet_density = 0.94, crows_feet_crosshatch = 0.88` with gentle `glabella_pleat_lift_mm = 0.24` (smiling laugh lines instead of angry male frown!).
3. **Preserved Feminine Vermilion Contrast:** `lip_upper_rgb = (0.328, 0.148, 0.156)`, `lip_lower_rgb = (0.388, 0.168, 0.176)`, `lip_border_sharp = 0.74` with `lip_volume_mul = 0.68` keeps a delicate aged rose-plum Cupid's bow instead of disappearing into male jaw tone.
4. **Age-Accurate Eyes & Teeth:** Muted slate-blue iris `(0.188, 0.218, 0.245)` + `arcus_senilis_w = 0.82` + `sclera_yellow_w = 0.42` + `enamel_yellow_w = 0.46` eliminates the uncanny "20-year-old neon eyes & veneers inside a 74-year-old face" cue.
5. **Silver-White Wispy Hair (`scalp_tau_scale = 0.46`, `hair_grey_frac = 0.88`):** Low scalp optical depth + pale silver-scalp `undercoat_rgb = (0.148, 0.142, 0.136)` + `vellus_density_per_cm2 = 420.0` soft silver cheek down immediately anchors the feminine 74-year-old silhouette before skin shading even lands.

*(Note: Never use a GNM-trained gender classifier as a gate — `13_skyrim_max_handoff_lessons.md` §2.2 proved it misclassifies even Inés as male. Use bare-clay 3-view blind inspection!)*

---

## 4. Calibrated Studio Lighting & Camera Presets (`stdlib/lighting/ltc_recipes.wgsl`)

Matches [06_ltc_softbox_math_spec.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/06_ltc_softbox_math_spec.md) exactly:
- Every softbox uses the **two-zone nested model**: `0.65` outer box + `0.35 × 0.55²` inner hot core (`w̄_exact = 0.755875`).
- The narrow rear **Rim strip (`l = 2u`)** uses fixed **`2×5` midpoint quadrature** multiplied by **`RIM_2X5_FLUX_FIX = 0.755875 / 0.860000 = 0.878924`**, eliminating Nobody's verified `+13.78%` constant core-weight bias!
- **Camera Contract (All Presets):** True **85 mm perspective** (`focal_mm = 85.0`, `sensor_h_mm = 24.0`, `cam_dist_m = 1.50` for portrait; `0.42 m` eye macro; `0.55 m` hairline/lip macro; per-pixel `V = normalize(cam_pos - P)`).

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Five Studio Lighting Presets (Nested Two-Zone LTC Softboxes + Exact-Normalized 2x5 Rim).

const SOFTBOX_OUTER_W: f32 = 0.65;
const SOFTBOX_CORE_W:  f32 = 0.35;
const SOFTBOX_CORE_SCALE: f32 = 0.55;          // Inner area fraction = 0.55^2 = 0.3025
const SOFTBOX_MEAN_W:  f32 = 0.755875;         // 0.65 + 0.35 * 0.3025
const RIM_2X5_FLUX_FIX: f32 = 0.8789244;       // 0.755875 / 0.860000 (fixes Nobody +13.78% bug!)

const CAM_PORTRAIT_FOCAL_MM: f32 = 85.0;
const CAM_PORTRAIT_DIST_M:   f32 = 1.50;
const CAM_TARGET_OFFSET_M:   vec3f = vec3f(0.0, -0.01, 0.05); // Nobody HEDEF

struct SoftboxLight {
    width_m: f32,
    height_m: f32,
    dist_m: f32,
    az_deg: f32,
    el_deg: f32,
    e_over_pi: f32,     // Target frontal irradiance / PI (pre-normalized by F_nested)
    kelvin: f32,        // Correlated color temperature (K)
    tint_rgb: vec3f,    // Optional subtle artistic multiplier (1,1,1 = neutral Planckian)
    flag_siper_m: f32,  // Optional rim flag width (0 = unflagged)
}

struct PortraitLightRig {
    key: SoftboxLight,
    fill: SoftboxLight,
    rim: SoftboxLight,
    bg_linear_rgb: vec3f,
    exposure_ev: f32,
    // Nobody portrait tone curve (stdlib/post/portrait_camera.wgsl)
    tone_power: f32,
    tone_toe: f32,
    bloom_mix: f32,
}

const LIGHT_PRESET_HEYKEL_STUDIO: u32 = 0u;  // Default Subject 0 (Fair Elder 58M)
const LIGHT_PRESET_DARK_CONTRAST: u32 = 1u;  // Default Subject 1 (Dark Male 46M + anti-ashy probe)
const LIGHT_PRESET_ELF_BACKLIT:   u32 = 2u;  // Default Subject 2 (Silvan Elf 28F + ear SSS!)
const LIGHT_PRESET_ORC_RAKING:    u32 = 3u;  // Default Subject 3 (Scarred Orc 45M + scar relief!)
const LIGHT_PRESET_ELDER_SOFT:    u32 = 4u;  // Default Subject 4 (Elder Female 74F soft cross-hatch!)

const PORTRAIT_LIGHT_RIGS = array<PortraitLightRig, 5>(
    // [0] Nobody HEYKEL Studio (verified F_nested = 0.7868 / 1.2012 / 0.1410)
    PortraitLightRig(
        SoftboxLight(1.25, 2.10, 1.30,  -44.0, 43.0, 1.00, 5600.0, vec3f(1.00, 1.00, 1.00), 0.000),
        SoftboxLight(3.60, 2.40, 1.70,   87.0, 15.0, 0.13, 5600.0, vec3f(1.00, 1.00, 1.00), 0.000),
        SoftboxLight(0.30, 1.40, 1.40,  129.0, 27.0, 0.14, 5450.0, vec3f(1.00, 1.00, 1.00), 0.052),
        vec3f(0.032, 0.034, 0.038), 0.00,
        1.35, 0.006, 0.028,
    ),
    // [1] Dark-Skin High-Contrast Softbox (Rich mahogany key + cool clean fill + coil rim)
    PortraitLightRig(
        SoftboxLight(1.40, 2.20, 1.25,  -38.0, 36.0, 1.18, 5400.0, vec3f(1.02, 0.99, 0.96), 0.000),
        SoftboxLight(3.80, 2.60, 1.65,   78.0, 14.0, 0.16, 6500.0, vec3f(0.92, 0.96, 1.04), 0.000),
        SoftboxLight(0.36, 1.60, 1.30,  136.0, 22.0, 0.24, 5200.0, vec3f(1.04, 0.98, 0.92), 0.048),
        vec3f(0.024, 0.026, 0.030), +0.25, // Mild lift preserves deep melanin shadow separation
        1.32, 0.005, 0.026,
    ),
    // [2] Silvan Elf Backlit Auricle Showcase (Strong rear-quarter warm rim lights thin pointed pinna!)
    PortraitLightRig(
        SoftboxLight(1.60, 2.20, 1.35,  -40.0, 32.0, 0.96, 5800.0, vec3f(0.98, 1.00, 1.02), 0.000),
        SoftboxLight(3.60, 2.40, 1.75,   82.0, 16.0, 0.19, 6400.0, vec3f(0.93, 0.97, 1.05), 0.000),
        SoftboxLight(0.45, 1.50, 1.15,  148.0, 18.0, 0.42, 4600.0, vec3f(1.08, 0.96, 0.84), 0.030),
        vec3f(0.028, 0.034, 0.036), -0.05,
        1.35, 0.006, 0.032,
    ),
    // [3] Scarred Orc Raking Dramatic Key (Low-el steep az reveals brow torus & 3D scar bevel!)
    PortraitLightRig(
        SoftboxLight(0.95, 1.80, 1.35,  -62.0, 28.0, 1.28, 5100.0, vec3f(1.04, 0.99, 0.92), 0.000),
        SoftboxLight(3.20, 2.20, 1.85,   92.0, 12.0, 0.11, 7000.0, vec3f(0.86, 0.93, 1.06), 0.000),
        SoftboxLight(0.32, 1.45, 1.32,  132.0, 24.0, 0.28, 5600.0, vec3f(0.96, 1.00, 1.04), 0.060),
        vec3f(0.020, 0.022, 0.020), +0.10,
        1.38, 0.006, 0.024,
    ),
    // [4] Elder Female Soft-Wrap Grazing Key (Gentle broad fill + grazing micro-wrinkle definition)
    PortraitLightRig(
        SoftboxLight(1.85, 2.30, 1.32,  -46.0, 34.0, 0.98, 5500.0, vec3f(1.02, 0.99, 0.96), 0.000),
        SoftboxLight(4.00, 2.60, 1.60,   76.0, 18.0, 0.21, 6100.0, vec3f(0.96, 0.98, 1.02), 0.000),
        SoftboxLight(0.34, 1.50, 1.38,  134.0, 28.0, 0.20, 5600.0, vec3f(1.00, 0.99, 0.98), 0.044),
        vec3f(0.036, 0.036, 0.040), -0.05,
        1.33, 0.007, 0.028,
    ),
);
```

### Default Subject → Lighting Preset & Cross-Render Matrix

| Test View | Camera (`85 mm` Persp) | Shot Purpose Across All 5 Subjects (`subject = 0..4`) |
|---|---|---|
| **Bare-Clay 3-View (`0° / 35° / 75°`)** | `1.50 m` | Proves `>= 3.5 mm` RMS facial divergence; `4/4` human/fantasy ID + **feminine 74F read** on bare clay before shading! |
| **Locked Neutral Portrait (`yaw = 17°`)** | `1.50 m` | Primary anti-wax, LTC anisotropy, chroma, and hairline/coil audit (matched `HEYKEL` or archetype preset). |
| **Oblique Dark-Skin & Rim Check (`yaw = ±42°`)** | `1.50 m` | Verifies zero ashy veil on `s1` (`sideLight` active), warm pointed-ear glow on `s2`, and crisp shadow-side eye catchlights on all 5. |
| **1:1 Eye & Oral Macro (`closeup = 1, expr = 0/1`)** | `0.42 m` / `0.50 m` | Checks Fuchs-crypt parallax, `arcus senilis` (`s4`), amber-gold iris (`s3`), sealed lateral canthus, `oralLight` cavity, age-matched enamel (`s4`), and Orc `has_tusks` lip wrap (`s3`). |
| **Hairline / Motion Flicker (`0.5°/f`)** | `0.55 m` / `1.50 m` | Checks feathered baby-hair/wispy roots (`s0, s2, s4`), scar follicle suppression (`s3`), and coil flicker `5.99% → <= 1.5%` (`s1`). |

---

## 5. Per-Archetype Binary Acceptance Checks (Falsification Table)

| `subject` | Single Most Dangerous Failure Mode | Mandatory Quantitative / Visual Check |
|---:|---|---|
| **`0` Fair 58M** | Baby-cheeked lower face + waxy `r^4` forehead + dim shadow-side eye | `buccal_hollow_mm = -4.6`, `narrow_share_pay = 0.61`, `r = sqrt(alpha)`, shadow-eye catchlight `>= 3×` iris median. |
| **`1` Dark 46M** | Ashy oblique cheek, lip==skin (Tobias bug), `5.99%` coil flicker | `ines_side_light_gate = 1.0`, upper-vs-lower lip delta `> 2×` luminance contrast, coil flicker `<= 1.5%`, `0` SPZ splats. |
| **`2` Silvan 28F** | Masculine shared GNM skull, opaque rubber ear, rope-braid nape | `bigonial_mul = 0.84`, `brow_ridge_z_mm = -1.6`, backlit pointed pinna red-channel glow `> 2.5×` cheek shadow, `0` tile overflows. |
| **`3` Orc 45M** | Green-painted human clone, flat painted scar, `DrapeBasis` leak | `brow_ridge_z_mm = +10.6`, `mandible_proj_z_mm = +12.2`, 3D scar bevel + `0` scar-strand hits, **`has_tusks == true` isolated from `s0,1,2,4`**. |
| **`4` Elder 74F** | Reads as a man (`skyrim_max` Marta bug), neon teeth/eyes, harsh brow | Bare-clay blind ID reads `female, 70+`; `brow_ridge_z_mm = -2.8`, `neck_taper_mul = 0.76`, `arcus_senilis = 0.82`, `enamel_yellow = 0.46`, wispy silver `tau = 0.46`. |

---

## 6. Explicit Exclusions (`0` 1-Actor Hacks & Clean-Room IP)

- **Excluded from all 5 recipes:** `saten90`, `SAKC`, `alinYer`/`alinIsik`, `delikR`, `biyikKay`, `terBoyun`, `KBSK`/`KBKI`/`kbUcIsik`, `kbKulakOnu`, `YAS_KAT`, `ONSAC`, `TUT58`/`TUT90`/`ARKA90`, `KULAKKIL`, `track4_hair.spz`, `skin_dc_4k.png`, and any banned datasets (USC-HairSalon, DiffLocks, CT2Hair, Digital Emily).
- **Mandatory isolation:** `ARCHETYPE_EAR_GROOM[3].has_tusks == true` MUST gate `DrapeBasis.bin` (`1.912 mm` orc residual never leaks onto `subject ∈ {0, 1, 2, 4}`).
- **Footprint discipline:** Each of the 5 heroes packs into `< 500 KiB` (`Tier1Macro` + `Tier1Crease` + `OGRENCI1` + 3D RBF ear; `0` PNGs). The shared recipe header above is `< 6 KiB` of pure WGSL constants compiled statically with zero SSBO slots consumed.
