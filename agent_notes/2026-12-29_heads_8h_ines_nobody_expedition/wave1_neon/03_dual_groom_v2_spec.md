# Dual-Groom Engine v2 Specification — `stdlib/groom/dual_groom_v2.wgsl`

**Author:** Neon-H3 — Chief Dual-Groom Engine Architect  
**Date:** 2026-12-29  
**Target Implementation Files (for Wave 2/3 Builders):**
- `stdlib/groom/dual_groom_v2.wgsl` (shared pure-WGSL library + compute/render entry suite)
- `stdlib/groom/dual_groom_v2.loft` (composable Loft v2.1 schedule macros for Path A & Path B)
- **Strict Constraints:** `0 LOC` in `crates/` · `<= 6` SSBOs per pass · `0` WGSL `override`s · `0` `fwidth`/`dpdx`/`dpdy` · `0` `f16` shader extensions (portable `fiber::pack_half2`) · `0` neural splats · `100% det: true` · M4 Metal `<= 2.5 ms` (`1024²`).

**Verified Source Baselines:**
- [stdlib/groom/tile.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/groom/tile.wgsl) (`K=8` SoA + associative `u32` linear-gradient tail + Pass-B 8-bin ordered tail, `5.0 KiB` / `2.5 KiB` shmem)
- [stdlib/groom/curve.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/groom/curve.wgsl) (`basis`, `coverage_gauss`, `longitudinal_gauss`, `curvature_var`, portable `pack_half2`/`unpack_half2`)
- [out/campaign_5h_hacky_stunning/round_4/R4_N06_male_hero_v4/r4_n06_male_hero_v4.wgsl](file:///Users/nicholasbardy/git/loft/out/campaign_5h_hacky_stunning/round_4/R4_N06_male_hero_v4/r4_n06_male_hero_v4.wgsl) (`0.749 ms` `coils_v4` + `96×88×64` `HairVol`)
- [out/campaign_5h_hacky_stunning/round_4/shared/coils_v4_man/coils_v4_meta.json](file:///Users/nicholasbardy/git/loft/out/campaign_5h_hacky_stunning/round_4/shared/coils_v4_man/coils_v4_meta.json)
- Nobody (`src/kil/{kil.wgsl,tutam.ts,kapsama.ts,deri.ts}`) & Inés (`web/{material.ts,volume.ts,auricle.ts}`) via [03_eyes_mouth_and_hair.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-28_nobody_deep_study/03_eyes_mouth_and_hair.md), [06_ines_complete_technique_study.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-28_nobody_deep_study/06_ines_complete_technique_study.md), and [08_INES_X_NOBODY_X_LOFT_ROADMAP.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-28_nobody_deep_study/08_INES_X_NOBODY_X_LOFT_ROADMAP.md).

---

## 1. Architectural Overview: Two Optical Regimes, One Unified ABI

Human hair spans two incompatible optical regimes:
1. **Path A (Straight / Wavy / Braided / Beard / Brow / Lash + `24k` Facial Vellus):** Long coherent strands with directional Kajiya–Kay / Chiang–Marschner specular ribbons, sharp depth ordering against skin, translucent peach-fuzz rim light, and crisp lock-to-lock tuft contrast. Solved by **compute tiled exact front-`K=8` + dedicated `2`-slot `tuy` vellus merge + Pass-B 8-bin ordered tail** (`0%` overflow, bit-for-bit deterministic).
2. **Path B (Coiled / Afro / Kinky-Curly + Baby-Hair Hairline + Optional `24k` Facial Vellus — ZERO Neural Splats):** Sub-millimeter high-curvature 3D helices (`1.3–2.2` turns over `4–11 mm`) where bulk density and volumetric self-shadow dominate over long-strand ordering. Solved by **`19,200` 8-seg vertex-shaded ribbons (`coils_v4` + `1,500` baby-hair micro-ribbons) + `96×88×64` `HairVol` + Inés min-width coverage AA + 10-step `scatterCurl` skin-volume raymarch** (`0` Gaussian splats, `< 1.2%` motion flicker, `<= 1.4 ms` on M4 Metal).

Both paths share:
- Identical **`//@import "../core/frame_uniform.wgsl" as sys`** + **`//@import "curve.wgsl" as fiber`** dependencies.
- Identical **head-skin coupling (`kok`/`tau` root maps + Jacobian strain dilution)** killing wig-like hairlines.
- Identical **deterministic `24k` live GPU silhouette-culled `ayvaUret` vellus generator** (catching warm/cool studio rim light across cheeks, jaw, forehead, and ear rims on *every* human ethnicity and hair type!).
- Strict **`<= 6` SSBOs per pass**, **`0` WGSL `override`s**, and **`100% det: true`** arrival-order invariance.

```mermaid
flowchart TD
    Boot["on dirty(groom/subject) · 0.00 ms steady<br/>dg_bake_np_lut (1024x64) + dg_bake_album_lut (32x32)<br/>dg_bake_root_maps (HairRootTau 512² + HairRootKok 1024²)"] --> Head

    Head["head_pass (Skin Integration)<br/>Path A: dg_skin_root_couple(tau, kok, J)<br/>Path B: + dg_coils_skin_undercoat + dg_scatter_curl_skin (10-step HairVol)"]

    Head --> PathA["Path A: Straight / Wavy / Braided / Beard<br/>1. dg_clear_bins -> dg_project_strands (Chiang+tutamKod)<br/>2. dg_vellus_count -> dg_vellus_scan -> dg_vellus_emit (<=24k det)<br/>3. dg_bin_count -> dg_tile_scan -> dg_bin_scatter<br/>4. dg_tile_raster (K=8 solid + K_v=2 tuy + grad tail)<br/>5. dg_tile_replay (Pass-B 8-bin, <4% tiles)<br/>M4 Metal: ~2.33 ms"]

    Head --> PathB["Path B: Coiled / Afro + Baby-Hair (0 Splats)<br/>1. dg_coil_hair (19.2k 8-seg coils + baby-hair,<br/>   Ines min-width AA + curv-var AA + HairVol 4-tap)<br/>2. Optional: dg_vellus_emit -> dg_vellus_wboit (24k rim fuzz)<br/>M4 Metal: ~1.10 ms (1.38 ms w/ 24k vellus)"]

    PathA --> Comp["finish_fs: Premultiplied Over / Beer-Lambert Resolve"]
    PathB --> Comp
```

---

## 2. Shared Constants, Data Contracts & Exact WGSL Struct ABI

> **Naga / Loft Compliance Rules:**
> - **Zero `override` declarations:** Every tunable is either a compile-time `const` (fixed tile/cache sizes) or a runtime field in `GroomCfg` (`@group(1) @binding(...)` read SSBO, `16 × vec4f = 256 B`).
> - **No trailing digits on table/target identifiers:** Prevents Naga's automatic `_` suffix mismatch (`HairVol`, `CoilsBuf`, `ScreenSegs`, `VellusTris`, `GroomCfg`, `HairNpLut`, `HairAlbumLut`, `HairRootTau`, `HairRootKok`).
> - **Portable f16 packing only:** Uses `fiber::pack_half2` / `fiber::unpack_half2` (`0` `enable f16;`).

### 2.1 Compile-Time Constants (`dual_groom_v2.wgsl`)

```wgsl
//@import "../core/frame_uniform.wgsl" as sys
//@import "curve.wgsl" as fiber

const DG_PI: f32               = 3.14159265359;
const DG_INV_PI: f32           = 0.31830988618;
const DG_ETA: f32              = 1.55;         // keratin IOR
const DG_ALPHA_CUTICLE: f32    = 0.04363323;   // 2.5 deg cuticle scale tilt
const DG_BETA_M: f32           = 0.18;         // Chiang longitudinal roughness
const DG_MEDULLA_OZ: f32       = 0.42;         // white/grey hair medullary scatter
const DG_INV_255: f32          = 0.00392156863;

// Path A Tile Sorter (matches stdlib/groom/tile.wgsl exact cache geometry)
const DG_TILE_SIZE: u32        = 8u;
const DG_MAX_TILES_X: u32      = 128u;
const DG_MAX_TILES_Y: u32      = 128u;
const DG_NUM_TILES: u32        = 16384u;
const DG_MAX_SCREEN_SEGS: u32  = 472000u;      // 22.66 MiB (424k hair + 48k vellus)
const DG_MAX_TILE_REFS: u32    = 6291456u;     // 24.00 MiB (0% overflow at 8x8 tiles)
const DG_MAX_REPLAY_PX: u32    = 1048576u;     // 1024x1024
const DG_CACHE_SIZE: u32       = 64u;          // 5.0 KiB SoA shmem (<= 16 KiB)
const DG_REPLAY_CACHE: u32     = 32u;          // 2.5 KiB SoA shmem
const DG_SIGMA_PX: f32         = 0.56;
const DG_INV_SIGMA_PX: f32     = 1.78571429;
const DG_PAD_EXTRA: f32        = 1.456;        // 2.6 * SIGMA_PX
const DG_LONG_FAST: f32        = 1.568;        // 2.8 * SIGMA_PX
const DG_REPLAY_NEG_TH: f32    = 0.15;
const DG_REPLAY_PEAK_TH: f32   = 0.22;
const DG_TAU_Q_SCALE: f32      = 32768.0;
const DG_RAD_Q_SCALE: f32      = 4096.0;
const DG_TZ_REL_SCALE: f32     = 65536.0;
const DG_TLZ_REL_SCALE: f32    = 32768.0;

// Deterministic Vellus Budget (ayvaUret)
const DG_VELLUS_MAX_TRIS: u32    = 16384u;     // reuses TileCounts/TileOffsets!
const DG_VELLUS_MAX_STRANDS: u32 = 24000u;     // 24k live 3-pt strands = 48k segs
const DG_VELLUS_SEG_BASE: u32    = 424000u;    // deterministic slot slice in ScreenSegs
const DG_TUY_BIT: u32            = 0x80000000u;// bit 31: vellus/peach-fuzz slot-guard tag
const DG_DETAIL_BIT: u32         = 0x40000000u;// bit 30: brow/lash/braid-edge flag
const DG_STRAND_MASK: u32        = 0x003fffffu;// bits 0..21: 4,194,304 unique strand IDs

// Path B Coils + 96x88x64 HairVol
const DG_COIL_SEGS: u32        = 8u;
const DG_COIL_STRIDE: u32      = 11u;          // 9 ctrl pts + meta0 + meta1 (176 B/coil)
const DG_VOL_NX: u32           = 96u;
const DG_VOL_NY: u32           = 88u;
const DG_VOL_NZ: u32           = 64u;
const DG_VOL_NXY: u32          = 8448u;        // 96 * 88
const DG_MIN_SPAN_PX: f32      = 2.03;         // Ines auricle.ts min-width Nyquist floor
const DG_SPAN_MULT: f32        = 1.58;
const DG_COV_CONSERVE: f32     = 1.11;         // matches integral of C1 cross-profile
const DG_SCATTER_STEPS: u32    = 10u;          // Ines volume.ts 10-step skin raymarch
const DG_SCATTER_DS_MM: f32    = 1.65;         // 16.5 mm total march
```

### 2.2 Runtime Configuration Buffer (`GroomCfg` — `16 × vec4f = 256 B`, Zero `override`s)

Packed as `array<vec4f>` (16 rows, read from `@group(1)`). Eliminates all WGSL `override`s and supports instant switching across ethnicities, ages (`8 → 90`), straight/wavy/braided/afro grooms, and studio lighting rigs:

```wgsl
struct GroomCfg {
    // [0] camera & framing: (half_mm, mm_per_px, zoom_t, yaw_rad)
    cam: vec4f,
    // [1] key light: (dir.xyz, intensity_scale)
    key_dir_i: vec4f,
    // [2] key color & softbox spread: (rgb, spread_var)
    key_col_sp: vec4f,
    // [3] rim light: (dir.xyz, rim_spec_boost)
    rim_dir_b: vec4f,
    // [4] rim color & alpha floor: (rgb, rim_alpha_floor)
    rim_col_fl: vec4f,
    // [5] fill/ambient sky + ground bounce: (sky_rgb, bounce_scale)
    sky_bounce: vec4f,
    // [6] backlit glow tint (rim) + age_norm (0=8yo, 0.58=58yo, 1=90yo)
    rim_glow_age: vec4f,
    // [7] backlit glow tint (key) + salt_pepper_amt
    key_glow_sp: vec4f,
    // [8] tutamli A: (gain, tuft_var, strand_var, edge_dark)
    tutam_a: vec4f,
    // [9] tutamli B: (root_floor, open_pow, start_t, axis_pull)
    tutam_b: vec4f,
    // [10] tutam warm deep tint + vellus_youth_gate (0..1)
    tutam_warm_vy: vec4f,
    // [11] HairVol bbox min (mm) + sigma_scale (Path B)
    vol_min_sig: vec4f,
    // [12] HairVol world_to_vox scale (1/mm) + scalp_undercoat_ao (e.g. 0.14)
    vol_scale_ao: vec4f,
    // [13] Hair ellipsoid center (mm) + bend_spring_x (mm)
    ellip_ctr_bx: vec4f,
    // [14] Hair ellipsoid inv_radii (1/mm) + bend_spring_y (mm)
    ellip_inv_by: vec4f,
    // [15] (bend_spring_z, groom_mode_f, vellus_enable_f, braid_part_strength)
    misc: vec4f,
}
```

### 2.3 Canonical Binary Table Layouts

| Table Name | Element Type | Stride / Packing | Role |
|---|---|---|---|
| `GroomCfg` | `vec4f` | `16` rows (`256 B`) | Runtime uniforms (lights, framing, tuft/age/coil/volume params; replaces all `override`s). |
| `ScreenSegs` | `vec4f` | `3 × vec4f` (`48 B`) / seg (`max 472,000` segs = `22.66 MiB`) | `w0=(a.x,a.y,a.z,a.w)`, `w1=(b.x,b.y,b.z,b.w)`, `w2=bitcast<vec4f>(vec4u(pack_half2(c0.rg), pack_half2(c0.b, c1.r), pack_half2(c1.gb), stable_id))`. `stable_id` packs `(is_tuy:1 \| is_detail:1 \| seg_idx:8 \| strand_id:22)`. |
| `HairStrands` | `vec4f` | `8 × vec4f` (`128 B`) / 5-CP strand (`6` CP/meta words: `[0..4]` local frame offsets `(dx,dy,dz,r_mm)`, `[5]` `(melanin, pheo_or_grey, length_mm, density_nL)`, `[6]` `(bitcast u32 tutam16_and_tur, root_u, root_v, braid_phase)`, `[7]` `(tangent_u, tangent_v, curl_freq, curl_amp)`). | Persistent Path A scalp/wavy/braided/beard/brow/lash strands (subject-independent). |
| `HairBind` | `u32` | `2 × u32` (`8 B`) / strand: `[0] = tri_id`, `[1] = pack_unorm16(bary_u, bary_v)` | Skin-triangle barycentric root attachment (`fiber::basis` orthonormal frame, stretch-invariant arc length). |
| `DeformedMesh` | `vec4f` | `2 × vec4f` (`32 B`) / vertex: `[2*v]=(pos_mm.xyz, jacobian_J)`, `[2*v+1]=(normal.xyz, pad)` | Current deformed skin vertices & normals + area stretch Jacobian `J = A_def / A_rest` (used for both strand seating & `kok`/`tau` strain dilution!). |
| `VellusTris` | `u32` | `4 × u32` (`16 B`) / eligible face-skin triangle (`<= 16,384` tris = `256 KiB`): `[0..2] = (ia, ib, ic)`, `[3] = packed_ayva` (`snorm8×2` tangent dir \| `unorm8` density `÷500 /cm²` \| `unorm8` length `÷3 mm`). | Excludes scalp, lips, eyelids, eye sockets, oral cavity, nostrils (`burunici`). Ear rim marked by `density_u8 >= 230u` (`>= 450 /cm²`). |
| `CoilsBuf` | `vec4f` | `11 × vec4f` (`176 B`) / 8-seg coil (`19,200` coils = `3.38 MiB`): `[0..8] = (x,y,z,r_mm)`, `[9] = (radial.xyz, tag_f)`, `[10] = (albedo.rgb, bend_amp_mm)` | `tag_f` encoding: `tag_f < -1.5` = `FAMILY_BABY_HAIR`; `-1.5 <= tag_f < 0.0` = `FAMILY_DETAIL` (brows/lashes); `tag_f == 0.0` = bulk Afro/beard coil; `tag_f > 0.0` = silver/pale guard-hair weight (`0..1`). |
| `HairVol` | `u32` | `96×88×64` = `540,672` `u32` (`2.06 MiB`), `idx = z*8448 + y*96 + x` | `R,G,B = unorm8(sqrt(linear_rgb))`; `A = unorm8(sqrt(sigma_norm))` (**squared on read** for high wispy-edge precision per Inés `volume.ts`). |
| `TileCounts`, `TileOffsets`, `TileCursors`, `TileSegIds`, `BinMeta`, `ReplayState` | `u32` / `vec4f` | Exact `stdlib/groom/tile.loft` capacities (`16384`, `16385`, `16384`, `6291456`, `16`, `2097152`) | `BinMeta[0..7]`: `[0]=active_segs`, `[1]=total_refs`, `[2]=peak_occ`, `[3]=overflow_tiles`, `[4]=replay_tiles`, `[5]=dropped_refs`, `[6]=vellus_strands_clamped`, `[7]=base_hair_segs`. |

### 2.4 Texture Targets (`@group(3)` — `0` SSBO Slots!)

| Target | Format & Size | Bake Frequency | Contents |
|---|---|---|---|
| `HairNpLut` | `rgba16f` `1024×64` | `on dirty(groom)` (`0.00 ms` steady) | Chiang/Marschner `64(phi) × 32(theta_o) × 32(sigma_a 16 \| ak 16)` packed as `16×2` tiles of `64×32`. Stores `(Np_R, Np_TT, Np_TRT, Np_res)`. |
| `HairAlbumLut` | `rgba16f` `32×32` | `on dirty(groom)` (`0.00 ms` steady) | Azimuthal scattering albedo `(A_total, A_forward, 0, 0)` over `(theta_o 32, sigma_a 16 \| ak 16)`. |
| `HairRootTau` | `rgba16f` `512×512` | `on dirty(subject)` (`0.00 ms` steady) | `(tau_scalp / 1.5, mean_fwd_albedo, braid_part_alley, undercoat_mask)`. |
| `HairRootKok` | `rgba16f` `1024×1024` | `on dirty(subject)` (`0.00 ms` steady) | `(kok_r, kok_g, kok_b, scalp_desat_weight)` — follicle darkening, beard/brow cold shadow, lash band, scalp neutralizer. |
| `HairResolved` | `rgba16f` `1024×1024` | Per-frame (Path A) | Premultiplied `(rgb, alpha)` output of `dg_tile_raster` / `dg_tile_replay`. |
| `HairAccum`, `HairTau` | `rgba16f` `1024×1024` | Per-frame (Path B) | Additive WBOIT `(sum(w * rgb), sum(w))` and `(sum(tau_eff), 0, 0, 0)`. |

---

## 3. Path A — Straight / Wavy / Braided / Beard + `24k` GPU Vellus

### 3.1 `16-bit` 3D Anisotropic Voronoi Tuft Clumping (`tutamKod` & `dg_tutam_shade`)

Ported from Nobody `tutam.ts` + `kil.wgsl:L87` and generalized from age-58 constants to `GroomCfg.tutam_a/b` so it works on dark, blonde, auburn, and elder hair, plus braided locks:

- **Bit layout (`tutam16: u32`, stored in upper 16 bits of `HairStrands[base+6].x`):**
  - `bit 15 == 1`: **Tuft Clump Mode (`tutamKod`)**
    - `bits 12..14`: blend weight `w ∈ [0..7]` (`pay = w / 7.0`)
    - `bits 8..11`: normalized cell boundary proximity `edge = round(15 * sqrt(F1 / F2)) / 15.0` (`0` = lock center, `1` = inter-tuft dark boundary)
    - `bits 4..7`: signed transverse axis offset `dv ∈ [-1.6, +1.6] mm` (`(dv_q - 7.5) / 7.5 * 1.6`)
    - `bits 0..3`: 4-bit stable tuft seed `zar ∈ [0..15]` (locks neighbor strands into coherent specular/brightness clumps!)
  - `bit 15 == 0`: **Frontal Hairline Comma Mode (`onKod`)**
    - `bits 12..14`: blend weight `w ∈ [0..7]`
    - `bits 10..11`: frontal depth tier `on ∈ [0..3]`
    - `bits 6..9`: shortened length `L_mm = 1.2 + 0.3 * len_q` (`len_q == 0` culls sparse hairline gaps cleanly!)
    - `bits 0..5`: yaw bend `don = (yaw_q / 64.0) * 2π`

```wgsl
// Evaluated offline in builder OR on-GPU on dirty(subject) for procedural/braided strands.
fn dg_tutam_encode(p0_mm: vec3f, h_dir: vec3f, n_dir: vec3f, len_t_mm: f32, cell_d_mm: f32, pay: f32) -> u32 {
    let w = u32(round(7.0 * saturate(pay)));
    if w == 0u { return 0u; }
    let p = p0_mm + 0.65 * len_t_mm * h_dir; // GORUNEN = 0.65 visible crown point
    let c = cross(n_dir, h_dir);
    let i0 = vec3i(floor(p / cell_d_mm - 0.5));
    var f1 = 1.0e9;
    var f2 = 1.0e9;
    var dv = 0.0;
    var zar = 0u;
    for (var k = 0; k < 8; k++) {
        let g = i0 + vec3i(k & 1, (k >> 1) & 1, k >> 2);
        let b = bitcast<vec3u>(g + 512);
        var z = (b.x * 73856093u) ^ (b.y * 19349663u) ^ (b.z * 83492791u);
        z = (z ^ (z >> 13u)) * 1274126177u;
        z ^= z >> 16u;
        let jitter = vec3f(vec3u(z, z >> 10u, z >> 20u) & vec3u(1023u)) * (0.7 / 1023.0);
        let m = (vec3f(g) + 0.15 + jitter) * cell_d_mm - p;
        let u = dot(m, h_dir);
        let l2 = dot(m, m) - 0.5 * u * u; // UZAMA = 0.5 elongation along growth flow
        if l2 < f1 {
            f2 = f1; f1 = l2;
            dv = dot(m, c);
            zar = (((z >> 5u) * 40503u) >> 8u) & 15u;
        } else if l2 < f2 {
            f2 = l2;
        }
    }
    let edge_q = u32(round(15.0 * sqrt(max(f1, 0.0) / max(f2, 1.0e-6))));
    let dv_q   = u32(round(7.5 + 7.5 * clamp(dv / 1.6, -1.0, 1.0)));
    return 0x8000u | (w << 12u) | (edge_q << 8u) | (dv_q << 4u) | zar;
}

// Runtime tuft luminance & deep-root warm-bounce modulation (evaluated per strand CP in dg_project_strands).
fn dg_tutam_shade(k16: u32, t: f32, strand_hash: f32, cfg_a: vec4f, cfg_b: vec4f, warm_tint: vec3f) -> vec3f {
    if (k16 & 0x8000u) == 0u { return vec3f(1.0); }
    let pay   = f32((k16 >> 12u) & 7u) * (1.0 / 7.0);
    let edge  = f32((k16 >> 8u) & 15u) * (1.0 / 15.0);
    let zar   = f32(k16 & 15u) * (1.0 / 15.0);
    let f_raw = (1.0 + cfg_a.y * (2.0 * zar - 1.0))
              * (1.0 + cfg_a.z * (1.2 * strand_hash - 0.6))
              * (1.0 - cfg_a.w * smoothstep(0.35, 1.0, edge))
              * mix(cfg_b.x, 1.0, pow(saturate((t - cfg_b.z) / max(1.0 - cfg_b.z, 1.0e-4)), cfg_b.y));
    let tuft_rgb = cfg_a.x * f_raw * mix(warm_tint, vec3f(1.0), smoothstep(0.0, 0.8, f_raw));
    // Soft highlight knee prevents lone sunlit tips from clipping to white dots (Nobody TUTAVAN).
    let lum = dot(tuft_rgb, vec3f(0.2126, 0.7152, 0.0722));
    let knee = select(1.0, (0.24 + 0.16 * (lum - 0.24) / (0.16 + lum - 0.24)) / max(lum, 1.0e-5), lum > 0.24);
    return mix(vec3f(1.0), tuft_rgb * knee, pay);
}
```

**Braided Groom Extension (Zero extra tables):**
For braided/cornrow strands (`braid_phase > 0.0` in `HairStrands[base+6].w`), `dg_project_strands` displaces each control point `k ∈ 0..4` along the local `(tangent_u, normal)` braid frame using a 3-strand figure-8 plait equation:
$$\Delta u(s) = A_b \sin(\omega_b s + \phi_b), \qquad \Delta n(s) = 0.45\,A_b \cos(2\omega_b s + 2\phi_b), \qquad \phi_b \in \left\{0, \tfrac{2\pi}{3}, \tfrac{4\pi}{3}\right\}$$
where `omega_b = curl_freq`, `A_b = curl_amp`, and `phi_b = braid_phase`. Inter-strand braid shadow is modulated directly via `edge = 0.5 - 0.5 * cos(2*omega_b*s + 2*phi_b)` (tucked under-crossover darkens by `0.55×`, raised crown catches specular). Between adjacent cornrows, `HairRootTau.b` (`braid_part_alley`) clears scalp darkening back to natural skin tone!

### 3.2 Chiang 2016 / Marschner Hair Shading with Pre-Baked `Np` + `Album` LUTs

Evaluated per control point inside `dg_project_strands` and `dg_vellus_emit` (`0` texture taps inside `dg_tile_raster`!).
- **Melanin & neutral grey absorption** (`dg_sigma_a`):
  $$\sigma_a(e_u, p_h) = e_u \cdot (0.419, 0.697, 1.37) + \max(p_h, 0)\cdot(0.187, 0.40, 1.05) + \max(-p_h, 0)\cdot(1.0, 1.04, 1.12)$$
  with longitudinal root-to-tip sun-bleach scale `mix(1.35, 0.64, t)` on scalp strands (`mix(1.15, 0.20, t)` on lashes).
- **Pre-baked `HairNpLut` (`1024×64` `rgba16f`, baked `on dirty(groom)`):**
  Integrates exact 64-point azimuthal `NpH` over `h ∈ (-1, 1)` for `phi ∈ [0, π]` (64 bins), `sin(theta_o) ∈ [0, sin(0.495π)]` (32 bins), `sigma_a = 8 * (z/15)²` (16 bins), and `ak ∈ {0, 1}` (pigmented vs. medullated grey/white `OZ = 0.42`).
  Manual bilinear fetch via `textureLoad(HairNpLut, ...)` (strictly deterministic, zero sampler-LOD drift).
- **Pre-baked `HairAlbumLut` (`32×32` `rgba16f`, baked `on dirty(groom)`):**
  Integrates `HairNpLut` over `phi ∈ [0, π]` using trapezoidal weights to store `(A_total, A_forward)` per `(theta_o, sigma_a, ak)`.
- **Chromatic Multi-Scatter Self-Shadow (`dg_shade_fiber`):**
  For each light `l` (key + rim):
  $$\tau_l = \frac{n_L (1 - t) \cos\theta_i}{\max(\mathbf{N}\cdot\boldsymbol{\omega}_l,\ \sqrt{H / 180})}, \qquad \mathbf{f}_1 = \mathbf{M}_3(\theta_i,\theta_o,v_0)\cdot\mathbf{N}_p, \qquad \mathbf{f}_2 = \mathbf{M}_3(\theta_i,\theta_o,v_0 + (0.1+\tau_l)v_m)\cdot\mathbf{N}_p$$
  $$\mathbf{L}_l = \mathbf{E}_l \Bigl(e^{-\tau_l}\mathbf{f}_1 + (1 - e^{-\tau_l})\,\mathbf{a}_f^{\tau_l}\,\mathbf{f}_2\Bigr)$$
  where $\mathbf{a}_f = \min(\mathbf{A}_{\text{forward}}, 0.98)$ produces warm, saturated deep-shadow transmission instead of dead black!
  Ambient sky + skin-under-hair dual-hemisphere bounce uses Nobody's $2 E_3(\tau_b) \approx e^{-1.55 \tau_b}$ ($\tau_b = 0.785\,n_L(1-t)$), splitting sky overhead and warm upward skin bounce beneath the fiber layer.

### 3.3 `24k` Live GPU Silhouette-Culled `ayvaUret` Facial Vellus (`100% det: true`)

Generates up to **`DG_VELLUS_MAX_STRANDS = 24,000`** live 3-point curved peach-fuzz strands (`<= 48,000` segments) across cheeks, jawline, temples, forehead, and ear rims with **ZERO non-deterministic `atomicAdd` races** and **ZERO extra VRAM** (reusing `TileCounts` & `TileOffsets` before `dg_bin_count`!).

#### Deterministic 3-Step Execution (`~0.30 ms` total on M4 Metal):
1. **`dg_vellus_count` (`@workgroup_size(64)`, up to `256` WGs for `<= 16,384` `VellusTris`):**
   - For each triangle `i < num_vellus_tris`:
     - Read `(ia, ib, ic, packed_ayva)` from `VellusTris[i]`.
     - Read deformed positions `p0, p1, p2` and normals `n0, n1, n2` from `DeformedMesh`.
     - Compute `N0 = normalize(n0 + n1 + n2)`, view vector `V = normalize(cam_pos - p0)`, `nv = dot(N0, V)`, `mm_px = cfg.cam.y`.
     - **Portrait Silhouette Gating (Nobody `kil.wgsl:L234`):**
       $$\text{near} = \text{smoothstep}(0.11,\ 0.05,\ \text{mm\_px}), \qquad \text{rim} = \bigl(1 - \text{smoothstep}(0.07,\ 0.095,\ nv)\bigr)\,\text{smoothstep}(0.20,\ 0.12,\ \text{mm\_px})$$
       $$\text{pay}_0 = \max(\text{near},\ \text{rim})$$
       If `nv < -0.05 || pay0 <= 0.0` or `p0` is outside expanded screen bounds `[-60, W+60] × [-60, H+60]`, store `TileCounts[i] = 0u` and return!
     - **Deterministic Area-Calibrated Count + LOD Thinning (`azal`):**
       Let `density_cm2 = s.z * 500.0` (`<= 440 /cm²` face, `460 /cm²` ear rim flagged by `is_ear = s.z > 0.9`).
       Expected strand count on triangle `i`:
       $$E_i = 0.5\,\|e_1 \times e_2\|_{\text{mm}^2} \cdot 10^{-2} \cdot \text{density\_cm2}$$
       $$\text{azal} = \max\Bigl(\text{mix}(0.16, 1.0, \text{smoothstep}(0.075, 0.024, \text{mm\_px})),\ 0.5\,\text{smoothstep}(0.10, 0.15, \text{mm\_px})\Bigr)$$
       Iterate `j = 0 .. min(u32(E_i + hash(i*13u + 5u)), 12u)` and count surviving deterministic strands where `hash(i*97u + j*11u + 10u) < azal`.
       Write exact surviving count `alive_i` to `TileCounts[i]`.
2. **`dg_vellus_scan` (`@workgroup_size(256)`, `1` WG, `1 KiB` shmem, `~0.02 ms`):**
   - Exact Blelloch exclusive prefix sum of `TileCounts[0..16383]` into `TileOffsets[0..16384]`.
   - Thread 0 stores `BinMeta[6] = min(total, DG_VELLUS_MAX_STRANDS)`.
   - **Determinism Proof:** Even if a macro close-up exceeds `24,000` candidates, `TileOffsets[i] + local_idx < 24000u` selects the **exact same triangle/strand subset bit-for-bit** on every GPU and every run!
3. **`dg_vellus_emit` (`@workgroup_size(64)`, up to `256` WGs):**
   - If `TileCounts[i] == 0u` or `TileOffsets[i] >= DG_VELLUS_MAX_STRANDS`, return immediately.
   - For each surviving strand `local_k` (`out_strand = TileOffsets[i] + local_k < 24000u`):
     - Barycentric sample `(a, b)` on triangle `(p0, p1, p2)` with `a+b > 1 => (1-a, 1-b)`, interpolated `P0`, `N`.
     - Tangent growth direction `h = cos(az)*h1 + sin(az)*cross(N, h1)` where `az` spreads `±0.8 rad` on face (`±1.5 rad` on ear rim for soft disordered ear fuzz).
     - Physical length & radius (in mm):
       - `L_mm = s.w * 3.0 * (0.55 + 0.9 * r4) * phase_mult * select(1.0, 0.78, is_ear)` where `phase_mult = 0.35` (`45%` resting phase), `1.8` (`6%` long), `1.0` (`49%`).
       - `r0_mm = 0.5e-3 * (12.0 + 11.0 * r7) * select(1.0, 0.66, is_ear)` (`6.0–11.5 µm` radius; `4.0–7.6 µm` on ear rims).
     - Quadratic 3-point curve (`k = 0, 1, 2`, `c = L_mm * 0.5 * f32(k)`):
       $$T_0 = \cos\theta_e\,h + \sin\theta_e\,N, \qquad \theta_e \in [0.35, 0.70]\text{ rad (face) or }[0.18, 0.80]\text{ rad (ear)}$$
       $$U = \text{normalize}\bigl(-\sin\theta_e\,h + \cos\theta_e\,N + (r_8 - 0.5)\,(N \times h)\bigr)\cdot -(0.06 + 0.24\,r_9)\ \text{mm}^{-1}$$
       $$\mathbf{P}_k = \mathbf{P}_0 + c\,\mathbf{T}_0 + \tfrac{1}{2}c^2\,\mathbf{U}, \qquad \mathbf{T}_k = \text{normalize}(\mathbf{T}_0 + c\,\mathbf{U})$$
     - Evaluate `dg_shade_fiber` with translucent low-melanin absorption `sigma_vellus = vec3f(0.01, 0.015, 0.025)` (catching strong forward/rim `TT` + `R` studio backlight on cheeks/jaw/ears!), attenuating ear rim back-light by `0.42×` so ears glow softly instead of sticking out as white needles!
     - Write both segments (`seg_k ∈ {0, 1}`) directly to **`ScreenSegs[3 * (base_hair_segs + 2*out_strand + seg_k) + 0..2]`** with:
       - Pixel radius `r_px = (r0_mm * (1.0 - 0.45 * f32(k)) * pay0 * pk_weight) / max(mm_px_at_z, 1e-4)`
       - Canonical `stable_id = DG_TUY_BIT | (seg_k << 22u) | ((0x300000u + out_strand) & DG_STRAND_MASK)` (`bit 31 = 1` activates the `tuy` slot-guard!).
4. **`dg_clear_tile_bins` (`@workgroup_size(64)`, `256` WGs, `~0.01 ms`):**
   - Resets `TileCounts[0..16383]` & `TileOffsets[0..16384]` to `0u` and sets `BinMeta[0] = BinMeta[7] + 2u * BinMeta[6]` so `dg_bin_count` bins both persistent strands and live vellus in one unified pass!

### 3.4 Exact `K=8` + `2`-Slot `tuy` Guard + Same-Strand Joint Merge (`dg_tile_raster` & `dg_tile_replay`)

Upgrades [stdlib/groom/tile.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/groom/tile.wgsl) (`5.0 KiB` main SoA cache, `2.5 KiB` replay SoA cache — **`0 B` shmem increase!**) with **three surgical upgrades**:

#### Upgrade A — Arrival-Order-Invariant `tuy` Slot-Guard (`f0..f7` Solid + `v0..v1` Vellus)
In Nobody's `K=3` atomic buffer (`kil.wgsl:L298`), evicting a `tuy` hit at slot `i >= 1` via `break` prevents white-dot peach-fuzz halos over dark scalp hair, but is mildly sensitive to arrival order when `>= 3` vellus hits overlap.
In `dg_tile_raster`, we partition register storage cleanly:
- **`f0..f7` (`8 × Hit`):** Strictly **solid** hits (`(hit.id & DG_TUY_BIT) == 0u`), exact depth-sorted by `(z, id)`. Evictions past `f7` enter the associative `u32` linear-gradient `tail` (`tail`, `tz_q`, `tlz_q`, `lum_min`, `lum_max`, `z_min`, `z_max`).
- **`v0, v1` (`2 × Hit`, 8 extra scalar `u32` regs):** Strictly **vellus** hits (`(hit.id & DG_TUY_BIT) != 0u`), exact depth-sorted by `(z, id)`. Evictions past `v1` accumulate into a dedicated associative `u32` vellus tail `v_tail: vec4u` (`RAD_Q_SCALE` / `TAU_Q_SCALE`).

**Exact Depth-Ordered Merge at Resolve Time:**
```wgsl
// Before resolving f0..f7, fetch skin_rgb = textureLoad(Plate, vec2i(gid.xy), 0).rgb (texture, 0 SSBO!).
// Clamp translucent vellus radiance >= 0.85 * skin_rgb so backlit/rim vellus never darkens ears/cheeks!
// Merge sorted arrays V = [v0, v1] and F = [f0..f7] in exact front-to-back (z, id) order:
var vi = 0u;
var fi = 0u;
var prev_strand = 0xffffffffu;
var prev_a = 0.0;
var c_front = vec3f(0.0);
var t_k = 1.0;

for (var step = 0u; step < 10u; step++) {
    let vh = select(select(empty, v1, vi == 1u), v0, vi == 0u);
    let fh = dg_pick_f(fi, f0, f1, f2, f3, f4, f5, f6, f7);
    if vh.z >= 1.5 && fh.z >= 1.5 { break; }

    let pick_v = (vh.z < 1.5) && (fh.z >= 1.5 || closer(vh, fh));
    var h = select(fh, vh, pick_v);
    if pick_v { vi += 1u; } else { fi += 1u; }

    var ce = rgba(h);
    if pick_v {
        ce = vec4f(max(ce.rgb, 0.85 * skin_rgb), ce.a);
    }
    let sid = h.id & DG_STRAND_MASK;
    // Upgrade B: Same-strand segment-joint deduplication (Nobody kil.wgsl:L356)!
    // Consecutive segments of the same strand sum coverage additively instead of double-darkening.
    if sid == prev_strand && prev_a < 0.999 {
        let a2 = min(prev_a + ce.a, 1.0);
        let t0 = t_k / max(1.0 - prev_a, 1.0e-4);
        c_front += t0 * ((a2 - prev_a) * ce.rgb);
        t_k = t0 * (1.0 - a2);
        prev_a = a2;
    } else {
        c_front += t_k * ce.a * ce.rgb;
        t_k *= 1.0 - ce.a;
        prev_strand = sid;
        prev_a = ce.a;
    }
}
// Fold vellus tail (if any vellus exceeded v0,v1) BEFORE solid tail using skin-floor clamp:
if v_tail.w > 0u {
    let vr = resolve_moments(v_tail);
    let v_col = max(vr.rgb, (1.0 - vr.w) * 0.85 * skin_rgb);
    c_front += t_k * v_col;
    t_k *= vr.w;
}
```
**Why this beats Nobody's `K=3` on every axis:**
1. **`100% det: true` mathematically:** The survivor sets `{f0..f7}` and `{v0, v1}` and the associative `u32` tails (`tail`, `v_tail`) are pure symmetric functions of the hit multiset — completely invariant to `bin_scatter` atomic order!
2. **Zero solid-hair eviction:** Even 12 overlapping backlit cheek/temple vellus strands can **never** evict a single one of the 8 solid scalp/beard slots `f0..f7`.
3. **Zero seam pinholes:** `sid == prev_strand` eliminates double-darkening at curved vertex joints!

#### Upgrade C — Unified Trapezoidal + Gaussian Coverage (`dg_sample_soa`)
- For subpixel strands (`radius <= 0.45 px`): retains `tile.wgsl`'s fast analytic Gaussian convolution `peak * exp(-0.5 * d_perp2 / s_eff2)` (`s_eff2 = 0.3136 + r^2/3`) with longitudinal symmetric CDF `c_hi - c_lo` (zero angle wobble `< 1.1%` across `0°..90°`).
- For resolved macro strands (`radius > 0.45 px`, e.g., close-up beard/brows/lashes): uses Nobody's **exact trapezoidal pixel-box strip intersection `kapsama`** (`kF(d + r, c, s) - kF(d - r, c, s)` where `c = max(|dir.x|, |dir.y|)`, `s = min(|dir.x|, |dir.y|)`) paired with `longitudinal_gauss` + `sid == prev_strand` joint merge — razor-sharp resolved fibers with zero macro shimmer!

#### Pass-B `dg_tile_replay` Compatibility
- Pass B (`dg_tile_replay`, `2.5 KiB` shmem) triggers on the exact same perceptual HDR criteria (`need_backlit` or `need_spike` on solid `tail`, `< 4%` of tiles) and filters strictly to solid tail hits `(hit.id & DG_TUY_BIT) == 0u && closer_zi(cut_z, cut_id, hit.z, hit.id)` — so vellus hits already composited in `st1` are never double-counted in Pass B!

### 3.5 Generalized `kok` / `tau` Scalp-Root Darkening (Killing Wig-Like Hairlines!)

Baked once `on dirty(subject)` (`0.00 ms` steady-state) into `HairRootTau` (`512×512`) and `HairRootKok` (`1024×1024`), evaluated in `head_fs` with **exact skin-stretch Jacobian dilution `J`** (`DeformedMesh[v].w`):

```wgsl
struct RootSkinMod {
    direct_vis: f32,     // multiply direct skin irradiance E_direct
    ambient_vis: f32,    // multiply ambient/SH/GI irradiance E_amb
    albedo_mul: vec3f,   // multiply skin diffuse albedo (follicle pits + cold beard/brow + lash band)
    scalp_desat: f32,    // 0..1 desaturate bare scalp chroma toward hair-matched neutral umber
}

fn dg_skin_root_couple(
    uv: vec2f,
    n_dot_l: f32,
    jacobian_j: f32,       // local triangle area stretch A_def / A_rest (1.0 at rest)
    braid_part_str: f32,   // cfg.misc.w (0 = normal, 1 = exposed cornrow parting alleys)
    hair_root_tau: vec4f,  // textureLoad/Sample(HairRootTau, uv): (tau/1.5, mean_alb, part_alley, undercoat)
    hair_root_kok: vec4f,  // textureLoad/Sample(HairRootKok, uv): (kok_r, kok_g, kok_b, scalp_desat)
) -> RootSkinMod {
    let inv_j = 1.0 / max(jacobian_j, 0.25);
    let part_clear = 1.0 - saturate(braid_part_str * hair_root_tau.b);
    let tau_eff = 1.5 * hair_root_tau.r * inv_j * part_clear;
    let fwd_alb = hair_root_tau.g;

    // Direct & ambient hair-canopy extinction (Nobody deri.ts KIL_DERI_WGSL + strain dilution!)
    let e_dir = exp(-tau_eff / max(n_dot_l, 0.15));
    let direct_vis = e_dir + (1.0 - e_dir) * fwd_alb;
    let e_amb = exp(-1.55 * 0.785 * tau_eff);
    let ambient_vis = e_amb + (1.0 - e_amb) * fwd_alb;

    // Follicle-mouth & sub-dermal cold beard/brow/lash root darkening diluted by stretch 1/J
    let kok_raw = mix(vec3f(1.0), clamp(hair_root_kok.rgb, vec3f(0.15), vec3f(1.0)), part_clear);
    let albedo_mul = pow(kok_raw, vec3f(inv_j));
    let scalp_desat = saturate(hair_root_kok.a * part_clear);

    return RootSkinMod(direct_vis, ambient_vis, albedo_mul, scalp_desat);
}
```
In `head_fs`, applying `albedo_scalp = mix(skin_albedo, dot(skin_albedo, luma_w) * vec3f(0.84, 0.79, 0.72), root.scalp_desat * 0.65) * root.albedo_mul` shifts exposed scalp between strands away from bright pink/orange toward realistic grey-brown/umber (proportional to the subject's own melanin luminance!), while `part_clear` restores clean natural scalp along braided cornrow part lines.

---

## 4. Path B — Coiled / Afro Groom (ZERO Neural Splats!)

Built directly on Loft's live-verified **`0.749 ms` `R4-N06` `coils_v4`** (`17,700` 8-seg coils + `96×88×64` `HairVol`), adding **`1,500` baby-hair micro-ribbons** (`19,200` coils total = `921,600` draw verts) and **three decisive perceptual & stability upgrades**.

### 4.1 Killing the `5.99%` Motion Flicker: Inés Min-Width Coverage AA + Curvature-Variance Specular AA

#### Root Cause of `R4-N06`'s `5.99%` Flicker at `0.5°/frame`
1. **Sub-Nyquist ribbon rasterization:** At portrait framing (`half_mm = 154`), `coils_v4` ribbons have physical diameter `2*r_px ∈ [0.88, 1.30] px` (`< 2.0 px` Nyquist) and use a sharp linear triangle edge `aa_lin = saturate(0.5 + r - |dx|)` — beating violently against pixel centers under `0.5°/frame` rotation.
2. **Unfiltered high-frequency helix specular:** Tight 8-segment coils have massive tangent curvature (`κ ≈ 0.8–1.5 rad/mm`), causing `pow(sin_th1_k, 58.0)` highlights to pop on/off between discrete vertices as the head turns.

#### Exact Dual Solution (Zero Extra Passes, `0` `fwidth`/`dpdx`/`dpdy`)
1. **Inés Min-Width Screen-Space Coverage Conservation (`auricle.ts:L46341–46414`):**
   In `dg_coil_vs`:
   ```wgsl
   let px_per_mm    = (0.5 * f32(sys::frame.size.y)) / max(cfg.cam.x, 1.0);
   let r_px         = radius_mm * px_per_mm * mix(1.0, 0.86, zoom_t);
   let w_phys_px    = 2.0 * r_px;
   // Enforce minimum 2.03 px full span (cleanly above 2.0 px Nyquist!)
   let span_px      = max(DG_MIN_SPAN_PX, DG_SPAN_MULT * w_phys_px);
   let half_span_px = 0.5 * span_px;
   // Analytic optical cross-section conservation (1.11 matches C1 profile integral 1.13)
   let cov_scale    = min(1.0, (DG_COV_CONSERVE * w_phys_px) / span_px);
   let edge_sgn     = select(-1.0, 1.0, corner == 1u || corner >= 4u);
   // Extrude clip vertex by edge_sgn * half_span_px along screen-perpendicular ribbon axis
   let clip_xy      = proj.xy + axis_2d * (edge_sgn * half_span_px * (2.0 / f32(sys::frame.size.y)));
   ```
   In `dg_coil_fs` (passed `edge ∈ [-1, 1]` and `cov_scale` in interpolants):
   ```wgsl
   // C1 smooth cross-strand falloff (zero sharp triangle ridge -> zero subpixel beating!)
   let profile = 1.0 - smoothstep(0.13, 1.0, abs(v.edge));
   let alpha   = min(0.95, v.alpha * v.cov_scale * profile);
   if alpha < 0.002 { discard; }
   // Cylindrical micro-shading without sharp discontinuities
   let cyl = mix(0.84, 0.78, zoom_t) + mix(0.16, 0.22, zoom_t) * sqrt(max(0.0, 1.0 - v.edge * v.edge));
   ```
2. **Analytic Curvature-Variance Specular AA (via `curve.wgsl::curvature_var`):**
   In `dg_coil_vs`, read the neighbor control point `p_prev` (if `seg_id > 0`) or `p_next` (if `seg_id + 1 < 8`) already resident in the same `CoilsBuf` L1 cache line (`base + seg_id ± 1`), compute discrete curvature `kappa_mm = length(t_next - t_prev) / max(2.0 * seg_len_mm, 0.15)`, and fold pixel-footprint tangent variance into every Kajiya–Kay exponent:
   $$\sigma_{\kappa}^2 = \min\Bigl(0.35,\ \bigl(0.56 \cdot \text{mm\_per\_px} \cdot \kappa_{\text{mm}}\bigr)^2\Bigr), \qquad p_{\text{eff}} = \frac{p_{\text{base}}}{1.0 + 0.5\,p_{\text{base}}\,\sigma_{\kappa}^2}$$
   And apply energy normalization `(p_eff + 2.0) / (p_base + 2.0)` so broadened highlights conserve integrated lobe brightness across zoom and rotation!
   - **Expected flicker reduction:** `5.99%` (`R4-N06`) → **`<= 1.1%`** at `0.5°/frame`!
3. **Ellipsoid Radial Grazing Silhouette Fade + Damped Harmonic Tip Spring + Silver Guard Glints:**
   - Ellipsoid radial normal `radial_ellip = normalize((pos_vol - cfg.ellip_ctr_bx.xyz) * cfg.ellip_inv_by.xyz)`, `facing = abs(dot(radial_ellip, v_dir))`.
   - Silhouette ring fade (Inés `material.ts:L46672`) blended with decoupled HDR backlit rim floor:
     `sil_base = 0.112 + 1.34 * smoothstep(0.113, 0.51, facing)` clamped to `[0.112, 1.0]`, raised to `max(sil_base, cfg.rim_col_fl.w)` strictly where `rim_lit` is active.
   - Deterministic quadratic tip-bend spring passed via `GroomCfg`: `bend_vec = vec3f(cfg.ellip_ctr_bx.w, cfg.ellip_inv_by.w, cfg.misc.x)` projected tangent to `radial` (`bend_tan = bend_vec - radial * min(0.0, dot(bend_vec, radial))`), applied as `p + (t * t) * bend_tan * (0.64 + 0.55 * seed) * meta1.w`.
   - Separated silver/pale guard-hair glints (`guard = max(0.0, meta0.w)`): sharp `pow(1 - (T·H)^2, p_eff_guard)` sparkle + `+32.5%` guard opacity boost (`min(0.98, ...)`).

### 4.2 `96×88×64` `HairVol` (`sqrt(sigma)` Precision) & 10-Step `scatterCurl` Skin Shadow / Bounce

Replaces Inés's `142,000` SPZ Gaussian splats cleanly with **zero splats**:

#### `HairVol` Sampling & 4-Tap Directional Self-Shadow (`dg_hair_vol_visibility`)
`HairVol` packs `R,G,B = sqrt(linear_rgb)` and `A = sqrt(sigma_norm)` in `u32` RGBA8 (`2.06 MiB`). Squaring `a` on read concentrates precision in wispy hairline/nape densities `[0.01..0.25]`:

```wgsl
fn dg_vol_vox_rgba(idx: u32) -> vec4f {
    let w = HairVol[idx];
    let r = f32(w & 255u) * DG_INV_255;
    let g = f32((w >> 8u) & 255u) * DG_INV_255;
    let b = f32((w >> 16u) & 255u) * DG_INV_255;
    let a = f32(w >> 24u) * DG_INV_255;
    return vec4f(r * r, g * g, b * b, a * a); // BOTH rgb AND density squared!
}

fn dg_vol_vox_sigma(idx: u32) -> f32 {
    let a = f32(HairVol[idx] >> 24u) * DG_INV_255;
    return a * a;
}

// 4-tap directional self-shadow matching Ines web/volume.ts visibilityAt:
// steps = [1.5, 4.5, 8.0, 12.0] mm; tau = 3*(d0+d1) + 4*(d2+d3); tr = exp(-tau).
fn dg_hair_vol_visibility(p_mm: vec3f, l_dir: vec3f, cfg: GroomCfg) -> f32 {
    let d0 = dg_sample_vol_sigma(p_mm + l_dir * 1.5,  cfg);
    let d1 = dg_sample_vol_sigma(p_mm + l_dir * 4.5,  cfg);
    let d2 = dg_sample_vol_sigma(p_mm + l_dir * 8.0,  cfg);
    let d3 = dg_sample_vol_sigma(p_mm + l_dir * 12.0, cfg);
    let tau = (3.0 * (d0 + d1) + 4.0 * (d2 + d3)) * cfg.vol_min_sig.w;
    return exp(-tau);
}
```

#### 10-Step `scatterCurl` Skin Raymarch (`dg_scatter_curl_skin` — `<= 0.26 ms` on M4 Metal!)
Invoked from `head_fs` **strictly inside the scalp/nape/beard volume gate** (`undercoat_mask > 0.01 && inside_vol_bbox(p_rest_mm)` — **0 voxel reads on bare face skin!**).

**Performance Engineering Breakthrough (2-Anchor Interpolated `visibilityAt`):**
Calling 4-tap `visibilityAt` inside all 10 march steps would issue `10 × (1 + 4) = 50` trilinear lookups (`400` SSBO loads/px = `~3 ms` on M4 Metal). Because directional transmittance `tr(q)` is smooth across a `16.5 mm` (`~7`-voxel) path, we evaluate 4-tap `visibilityAt` at **two anchor depths** (`k = 2` at `4.125 mm` and `k = 7` at `12.375 mm`) and linearly interpolate `tr` across the 10 steps (`10 + 8 = 18` taps total, with empty-voxel early skip -> **`~0.26 ms` M4 Metal**!):

```wgsl
struct ScatterCurlOut {
    skin_shadow: f32,     // cast hair-volume shadow on underlying skin [0..1]
    skin_bounce: vec3f,   // warm multi-scatter hair-to-skin bounce
    vol_rgb: vec3f,       // premultiplied volumetric hair veil over skin
    vol_trans: f32,       // residual transmittance through volumetric veil (1 - alpha)
}

fn dg_scatter_curl_skin(
    p_rest_mm: vec3f,     // pre-warp rest-space position (0.00 mm HairVol registration!)
    n_geo: vec3f,
    v_dir: vec3f,         // unit vector from skin toward camera
    undercoat_mask: f32,  // > 0.01 only on scalp/nape/beard/hairline zone
    cfg: GroomCfg,
) -> ScatterCurlOut {
    let no_hit = ScatterCurlOut(1.0, vec3f(0.0), vec3f(0.0), 1.0);
    if undercoat_mask <= 0.01 { return no_hit; }
    let q_chk = (p_rest_mm - cfg.vol_min_sig.xyz) * cfg.vol_scale_ao.xyz;
    if any(q_chk < vec3f(-6.0)) || any(q_chk > vec3f(101.0, 93.0, 69.0)) { return no_hit; }

    let l_key = cfg.key_dir_i.xyz;
    let l_rim = cfg.rim_dir_b.xyz;
    // Skin-anchored cast shadow & warm bounce (surface offset +1.5 mm along normal)
    let skin_shadow = mix(1.0, dg_hair_vol_visibility(p_rest_mm + 1.5 * n_geo, l_key, cfg), 0.86);
    let skin_bounce = (1.0 - skin_shadow) * cfg.sky_bounce.w * vec3f(0.065, 0.042, 0.028) * cfg.key_col_sp.rgb;

    // 2-anchor directional self-shadow interpolation along the 16.5 mm ray
    let tr_near = dg_hair_vol_visibility(p_rest_mm + 4.125  * v_dir, l_key, cfg);
    let tr_far  = dg_hair_vol_visibility(p_rest_mm + 12.375 * v_dir, l_key, cfg);
    let fwd     = pow(saturate(0.5 - 0.5 * dot(v_dir, l_key)), 3.0);
    let rim_fwd = pow(saturate(0.5 - 0.5 * dot(v_dir, l_rim)), 3.0);

    // 10-step back-to-front volumetric march from skin surface outward toward camera
    var vol_rgb = vec3f(0.0);
    var vol_trans = 1.0;
    let sig_k = DG_SCATTER_DS_MM * cfg.vol_min_sig.w;
    for (var k = 0u; k < DG_SCATTER_STEPS; k++) {
        let s_mm = (f32(k) + 0.5) * DG_SCATTER_DS_MM;
        let cell = dg_sample_vol_rgba(p_rest_mm + s_mm * v_dir, cfg);
        if cell.a < 0.0015 { continue; }
        let u_tr = clamp((f32(k) - 2.0) * 0.2, 0.0, 1.0);
        let tr   = mix(tr_near, tr_far, u_tr);
        let l_step = cell.rgb * (0.56 + 0.54 * tr) * cfg.key_col_sp.rgb
                   + vec3f(0.108, 0.091, 0.078) * fwd * tr * cfg.key_col_sp.rgb
                   + cfg.rim_glow_age.rgb * 0.14 * rim_fwd * tr
                   + cell.rgb * cfg.sky_bounce.rgb * (0.35 + 0.65 * tr);
        let a_step = 1.0 - exp(-sig_k * cell.a);
        // Back-to-front over (skin k=0 -> camera k=9)
        vol_rgb   = vol_rgb * (1.0 - a_step) + l_step * a_step;
        vol_trans *= (1.0 - a_step);
    }
    return ScatterCurlOut(skin_shadow, skin_bounce, vol_rgb * undercoat_mask, mix(1.0, vol_trans, undercoat_mask));
}
```
In `head_fs`, final scalp/nape skin radiance becomes:
`skin_out = (skin_shaded * sc.skin_shadow + sc.skin_bounce) * sc.vol_trans + sc.vol_rgb` — seamlessly fusing the skin mesh into the 3D coil canopy at the hairline, nape, temples, and beard border with **zero neural splats**!

### 4.3 Baby-Hair Hairline Transition (`FAMILY_BABY_HAIR`, Zero Splats!)

Eliminates hard "Lego-helmet" Afro hairlines by pairing **three coherent layers**:
1. **`FAMILY_BABY_HAIR` micro-ribbons (`1,500` 8-seg coils appended to `CoilsBuf` with `meta0.w = -2.0`):**
   - Placed along the `4–8 mm` anterior forehead, temple, sideburn, and nape hairline band.
   - Physical specs: `r0 = 0.045–0.075 mm`, length `L = 2.5–6.5 mm`, tight low-lift C-scroll sweep hugging `0.3–1.1 mm` above the scalp surface (curved tangentially along the hairline rather than sticking straight out!).
   - Dedicated shading & alpha envelope in `dg_coil_vs`:
     - Soft root emergence `smoothstep(0.0, 0.14, t)` + long wispy tip taper `1.0 - smoothstep(0.55, 1.0, t)`.
     - **Min-width AA (`DG_MIN_SPAN_PX = 2.03`)** automatically widens these ultra-fine `0.05 mm` (`~0.16 px`!) strands to `2.03 px` with exact `cov_scale = 1.11 * w_px / 2.03 ≈ 0.17`, producing soft feathery ink-wash baby hairs with **zero subpixel strobing**!
     - Specular damped `0.38×` with warm skin-bounce floor (`+0.12 * skin_bounce`) so baby hairs sit organically against dark or warm skin.
2. **Multi-Octave Irregular Scalp Undercoat Feathering (`dg_coils_skin_undercoat`):**
   - Matte obsidian-espresso scalp bed (`scalp_ao = cfg.vol_scale_ao.w` ≈ `0.14`, `spec_keep = 0.00`, `sss_keep = 0.02`) under dense crown coils, feathered to `1.0` bare skin over a `4–8 mm` 3-frequency organic border (`sin/cos` follicle bays at `3.5 / 9.0 / 21.0 mm` wavelengths) matching `FAMILY_BABY_HAIR` roots.
3. **Optional `24k` Facial Vellus on Afro Heroes (`dg_vellus_wboit`):**
   - Runs `dg_vellus_count` → `dg_vellus_scan` → `dg_vellus_emit` (`~0.22 ms`), then draws the `<= 48,000` vellus segments (`288,000` quad verts, `blend: additive`) directly into `HairAccum` / `HairTau` (`~0.08 ms`) using `DG_MIN_SPAN_PX` coverage AA — giving Afro heroes full backlit cheek/jaw/ear peach-fuzz rim light at **`+0.30 ms`** total!

---

## 5. Exact Per-Pass SSBO Audit (`<= 6` SSBOs Everywhere) & Loft v2.1 Schedule

### 5.1 Complete SSBO & Shared Memory Verification Matrix

| Pass Name | Path | `@group(1)` Read SSBOs | `@group(2)` RW SSBOs | Total SSBOs | Shmem | `@group(3)` Textures |
|---|---|---|---|:---:|:---:|---|
| `dg_bake_np_lut` | Shared (`on dirty`) | `0` | `0` | **`0`** | `0 B` | `W: HairNpLut` |
| `dg_bake_album_lut` | Shared (`on dirty`) | `0` | `0` | **`0`** | `0 B` | `R: HairNpLut`, `W: HairAlbumLut` |
| `dg_bake_root_maps` | Shared (`on dirty`) | `HairStrands`, `HairBind`, `DeformedMesh` (`3`) | `0` | **`3`** | `0 B` | `W: HairRootTau, HairRootKok` |
| `dg_clear_bins` | Path A | `0` | `TileCounts`, `TileOffsets`, `BinMeta` (`3`) | **`3`** | `0 B` | `0` |
| `dg_project_strands` | Path A | `GroomCfg`, `HairStrands`, `HairBind`, `DeformedMesh` (`4`) | `ScreenSegs`, `BinMeta` (`2`) | **`6`** | `0 B` | `R: KeyZ, Z, HairNpLut, HairAlbumLut` |
| `dg_vellus_count` | Path A / B+V | `GroomCfg`, `VellusTris`, `DeformedMesh` (`3`) | `TileCounts` (`1`) | **`4`** | `0 B` | `0` |
| `dg_vellus_scan` | Path A / B+V | `CountsIn` (`1`) | `TileOffsets`, `BinMeta` (`2`) | **`3`** | `1.0 KiB` | `0` |
| `dg_vellus_emit` | Path A / B+V | `GroomCfg`, `VellusTris`, `DeformedMesh`, `OffsetsIn`, `MetaIn` (`5`) | `ScreenSegs` (`1`) | **`6`** | `0 B` | `R: KeyZ, HairNpLut, HairAlbumLut` |
| `dg_clear_tile_bins` | Path A | `0` | `TileCounts`, `TileOffsets`, `BinMeta` (`3`) | **`3`** | `0 B` | `0` |
| `dg_bin_count` | Path A | `ScreenSegs`, `MetaIn` (`2`) | `TileCounts` (`1`) | **`3`** | `0 B` | `0` |
| `dg_tile_scan` | Path A | `CountsIn` (`1`) | `TileOffsets`, `TileCursors`, `BinMeta` (`3`) | **`4`** | `1.0 KiB` | `0` |
| `dg_bin_scatter` | Path A | `ScreenSegs`, `MetaIn`, `OffsetsIn` (`3`) | `TileCursors`, `TileSegIds` (`2`) | **`5`** | `0 B` | `0` |
| `dg_tile_raster` | Path A | `ScreenSegs`, `OffsetsIn`, `IdsIn` (`3`) | `TileCursors`, `BinMeta`, `ReplayStateOut` (`3`) | **`6`** | `5.0 KiB` | `R: Z, Plate`, `W: HairResolved` |
| `dg_tile_replay` | Path A | `ScreenSegs`, `MetaIn`, `OffsetsIn`, `IdsIn`, `ReplayFlagsIn`, `ReplayStateIn` (`6`) | `0` | **`6`** | `2.5 KiB` | `R: Z`, `W: HairResolved` |
| `dg_coil_hair` | Path B | `GroomCfg`, `CoilsBuf`, `HairVol` (`3`) | `0` | **`3`** | `0 B` | `R: Z` (`W: MRT HairAccum, HairTau`) |
| `dg_vellus_wboit` | Path B+V | `GroomCfg`, `ScreenSegs`, `MetaIn` (`3`) | `0` | **`3`** | `0 B` | `R: Z, Plate` (`W: MRT HairAccum, HairTau`) |

**Hard Gate Verification:** `max_ssbos_per_pass = 6 <= 6` · `max_shmem = 5.0 KiB <= 16 KiB` · `overrides = 0` · `fwidth/dpdx/dpdy = 0` · `det = 100%`.

### 5.2 Companion Loft v2.1 Schedule (`stdlib/groom/dual_groom_v2.loft`)

```loft
use wgsl "dual_groom_v2.wgsl" as dg

struct GroomWord { v: u }
struct GroomQuad { v: v4 }

# Shared one-time LUT bake (0.00 ms steady-state)
pub schedule dual_groom_bakes(cfg_tbl, strands_tbl, bind_tbl, mesh_tbl, np_tex, album_tex, tau_tex, kok_tex) {
  pass bake_np on dirty(groom) reads [FrameUniform] writes [np_tex as HairNpLut] {
    dispatch(dg::dg_bake_np_lut, v3(16, 8, 32))
  }
  pass bake_album on dirty(groom) reads [FrameUniform, np_tex as HairNpLut] writes [album_tex as HairAlbumLut] {
    dispatch(dg::dg_bake_album_lut, v3(4, 4, 1))
  }
  pass bake_roots on dirty(subject) reads [FrameUniform, strands_tbl as HairStrands, bind_tbl as HairBind, mesh_tbl as DeformedMesh] writes [tau_tex as HairRootTau, kok_tex as HairRootKok] {
    dispatch(dg::dg_bake_root_maps, v3(128, 128, 1))
  }
}

# Path A: Straight / Wavy / Braided / Beard K=8 + 2-slot tuy Vellus + Pass-B
pub schedule groom_path_a(cfg_tbl, strands_tbl, bind_tbl, mesh_tbl, vellus_tbl, key_z, depth_tex, plate_tex, np_tex, album_tex, result_tex) {
  table(ScreenSegs,  row: GroomQuad, capacity: 1416000)
  table(BinMeta,     row: GroomWord, capacity: 16)
  table(TileCounts,  row: GroomWord, capacity: 16384)
  table(TileOffsets, row: GroomWord, capacity: 16385)
  table(TileCursors, row: GroomWord, capacity: 16384)
  table(TileSegIds,  row: GroomWord, capacity: 6291456)
  table(ReplayState, row: GroomQuad, capacity: 2097152)

  pass clear_bins reads [FrameUniform] writes [TileCounts, TileOffsets, BinMeta] {
    dispatch(dg::dg_clear_bins, 256)
  }
  pass project_strands reads [FrameUniform, cfg_tbl as GroomCfg, strands_tbl as HairStrands, bind_tbl as HairBind, mesh_tbl as DeformedMesh, key_z as KeyZ, depth_tex as Z, np_tex as HairNpLut, album_tex as HairAlbumLut] writes [ScreenSegs, BinMeta] {
    dispatch(dg::dg_project_strands, 3125)
  }
  pass vellus_count reads [FrameUniform, cfg_tbl as GroomCfg, vellus_tbl as VellusTris, mesh_tbl as DeformedMesh] writes [TileCounts] {
    dispatch(dg::dg_vellus_count, 256)
  }
  pass vellus_scan reads [FrameUniform, TileCounts as CountsIn] writes [TileOffsets, BinMeta] {
    dispatch(dg::dg_vellus_scan, 1)
  }
  pass vellus_emit reads [FrameUniform, cfg_tbl as GroomCfg, vellus_tbl as VellusTris, mesh_tbl as DeformedMesh, TileOffsets as OffsetsIn, BinMeta as MetaIn, key_z as KeyZ, np_tex as HairNpLut, album_tex as HairAlbumLut] writes [ScreenSegs] {
    dispatch(dg::dg_vellus_emit, 256)
  }
  pass clear_tile_bins reads [FrameUniform] writes [TileCounts, TileOffsets, BinMeta] {
    dispatch(dg::dg_clear_tile_bins, 256)
  }
  pass bin_count reads [FrameUniform, ScreenSegs, BinMeta as MetaIn] writes [TileCounts] {
    dispatch(dg::dg_bin_count, 7375)
  }
  pass tile_scan reads [FrameUniform, TileCounts as CountsIn] writes [TileOffsets, TileCursors, BinMeta] {
    dispatch(dg::dg_tile_scan, 1)
  }
  pass bin_scatter reads [FrameUniform, ScreenSegs, BinMeta as MetaIn, TileOffsets as OffsetsIn] writes [TileCursors, TileSegIds] {
    dispatch(dg::dg_bin_scatter, 7375)
  }
  pass tile_raster reads [FrameUniform, ScreenSegs, TileOffsets as OffsetsIn, TileSegIds as IdsIn, depth_tex as Z, plate_tex as Plate] writes [TileCursors, BinMeta, ReplayState as ReplayStateOut, result_tex as HairResolved] {
    dispatch(dg::dg_tile_raster, v3(128, 128, 1))
  }
  pass tile_replay reads [FrameUniform, ScreenSegs, BinMeta as MetaIn, TileOffsets as OffsetsIn, TileSegIds as IdsIn, TileCursors as ReplayFlagsIn, ReplayState as ReplayStateIn, depth_tex as Z] writes [result_tex as HairResolved] {
    dispatch(dg::dg_tile_replay, v3(128, 128, 1))
  }
}

# Path B: Coiled / Afro + Baby-Hair (0 Splats) + Optional 24k Facial Vellus WBOIT
pub schedule groom_path_b(cfg_tbl, coils_tbl, vol_tbl, vellus_tbl, mesh_tbl, key_z, depth_tex, plate_tex, np_tex, album_tex, accum_tex, tau_tex) {
  pass coil_hair reads [FrameUniform, cfg_tbl as GroomCfg, coils_tbl as CoilsBuf, vol_tbl as HairVol, depth_tex as Z] writes [accum_tex as HairAccum, tau_tex as HairTau] {
    draw(dg::dg_coil_vs, dg::dg_coil_fs, vertices: 921600, cull: none, blend: additive)
  }
  # Optional 24k facial peach-fuzz vellus (reuses vellus_count/scan/emit -> ScreenSegs[0..48k] -> 288k quad verts)
  pass vellus_wboit reads [FrameUniform, cfg_tbl as GroomCfg, ScreenSegs, BinMeta as MetaIn, depth_tex as Z, plate_tex as Plate] writes [accum_tex as HairAccum, tau_tex as HairTau] {
    draw(dg::dg_vellus_quad_vs, dg::dg_vellus_quad_fs, vertices: 288000, cull: none, blend: additive)
  }
}
```

---

## 6. Frame-Time & VRAM Budgets (M4 Metal `<= 2.5 ms` & Desktop RTX)

All budgets are for **`1024×1024`**, `f32`, `100% det: true`, steady-state (`bake_* = 0.00 ms`):

### 6.1 Path A — Straight / Wavy / Braided / Beard (`K=8` + `24k` Vellus)

| Stage | Work Volume (`1024²`) | Apple M4 Metal (p50) | Desktop RTX 4060 Ti / 4080 |
|---|---:|---:|---:|
| `dg_clear_bins` + `dg_clear_tile_bins` | `16,384` tiles × 2 | `0.02 ms` | `0.01 ms` |
| `dg_project_strands` (backface + Z pre-cull + Chiang LUT + `tutamKod`) | `~80–120k` strands → `~180–240k` active segs | `0.48 ms` | `0.14 ms` |
| `dg_vellus_count` + `dg_vellus_scan` + `dg_vellus_emit` | `<= 16.4k` tris → `<= 24k` strands (`48k` segs) | `0.28 ms` | `0.08 ms` |
| `dg_bin_count` + `dg_tile_scan` + `dg_bin_scatter` | `~230–288k` segs → `~2.1M` tile refs | `0.32 ms` | `0.10 ms` |
| `dg_tile_raster` (`K=8` + 2-slot `tuy` + grad tail, `5.0 KiB` shmem) | `~4,200` active tiles (`~74%` empty early-exit) | `1.08 ms` | `0.31 ms` |
| `dg_tile_replay` (Pass-B 8-bin tail, `2.5 KiB` shmem) | `< 4%` active tiles (`< 170` tiles) | `0.15 ms` | `0.05 ms` |
| **Path A Total** | **Steady-state VRAM: `~55 MiB`** | **`2.33 ms` (`<= 2.5 ms` ✓)** | **`0.69 ms` (`<= 0.8 ms` ✓)** |

### 6.2 Path B — Coiled / Afro + Baby-Hair + `scatterCurl` (`0` Neural Splats)

| Stage | Work Volume (`1024²`) | Apple M4 Metal (p50) | Desktop RTX 4060 Ti / 4080 |
|---|---:|---:|---:|
| `dg_scatter_curl_skin` (inside `head_fs`, gated to scalp/nape/beard) | `~14%` screen px, 2-anchor 4-tap + 10-step march | `0.26 ms` | `0.08 ms` |
| `dg_coil_hair` (`17.7k` bulk + `1.5k` baby-hair = `921.6k` verts) | Whole-seg frustum cull + min-width AA + 4-tap `HairVol` | `0.84 ms` | `0.22 ms` |
| **Path B Core Subtotal (Coils + Baby-Hair + `scatterCurl`)** | **Steady-state VRAM: `~13.5 MiB`** | **`1.10 ms` (`<= 2.5 ms` ✓)** | **`0.30 ms`** |
| *Optional:* `24k` Facial Vellus (`count`/`scan`/`emit` + `dg_vellus_wboit`) | `<= 24k` rim-culled strands (`288k` quad verts) | `+0.28 ms` | `+0.08 ms` |
| **Path B + `24k` Vellus Total** | **Steady-state VRAM: `~18.0 MiB`** | **`1.38 ms` (`<= 2.5 ms` ✓)** | **`0.38 ms`** |

---

## 7. Falsifiable Acceptance Gates (Mandatory Before Wave 2 Sign-Off)

1. **Static & ABI Gate:** `target/lab/loft wgsl-check --forbid-holes` passes with `0` holes, `0` `override`s, `0` `fwidth`/`dpdx`/`dpdy`; `check --offline --json` confirms `max_storage_per_stage <= 6` and `100% det: true` on every pass.
2. **Bit-for-Bit Determinism Gate (Including Saturated `24k` Vellus):** Render 2× back-to-back at macro zoom (`closeup=1`, forcing `total_vellus > 24,000`) and verify **0-byte RGBA hash diff** across runs (proving `dg_vellus_scan` truncation + `(f0..f7, v0..v1)` merge are 100% atomic-order invariant).
3. **`tuy` Slot-Guard & Same-Strand Joint Gate:** On a sunlit temple silhouette with `>= 8` overlapping vellus strands in front of dense dark scalp hair, verify **0 white-dot halo pixels** and **0 segment-joint dark notches** (`L1` seam residual `< 0.5%` on curved macro strands).
4. **Path B Anti-Flicker Gate:** Rotate Afro hero at `0.5°/frame` across 30 frames (`anim=0..1`, `yaw ∈ [-30°, +30°]`): temporal frame-to-frame hair-mask flicker drops from `R4-N06`'s **`5.99%` → `<= 1.2%`** with `0` neural splats and `0` visible bare scalp gaps at `yaw = -30°`.
5. **Hairline & `scatterCurl` Transition Gate:** Macro hairline crops (`closeup=2`) show continuous follicle-to-skin blending on both Path A (`kok`/`tau` + Jacobian strain dilution + `tutamKod` tufts) and Path B (`scatterCurl` 10-step volumetric nape/hairline + `FAMILY_BABY_HAIR` C-scrolls) — zero pasted-on wig edges.
6. **Live Metal Timing Gate:** `tools/gpu_lock.sh` at `1024²` confirms Path A **`<= 2.50 ms` p50** and Path B (+ `24k` vellus) **`<= 1.50 ms` p50** on Apple M4 Metal.
