# Helium-H34 — Five Artist-Quality Multi-Race Hair & Beard Groom Spec

> **Expedition:** 8-Hour Human Heads (`Inés × Nobody × Loft` → `9.0–9.5/10`)  
> **Scope:** Read-only on code (`0 LOC` in `crates/`, `0` baked 1-actor hair scans, `0` SPZ splats, `0` banned datasets).  
> **Grounding:** [04_audit_groom_engines.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/04_audit_groom_engines.md), [10_vellus_tutamkod_spec.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/10_vellus_tutamkod_spec.md), [02_five_archetype_recipes.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave2_abi/02_five_archetype_recipes.md), [`stdlib/groom/tile.loft`](file:///Users/nicholasbardy/git/loft/stdlib/groom/tile.loft), [`stdlib/groom/curve.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/groom/curve.wgsl).  
> **ABI Compatibility:** `subject_abi_version = 2u` (`0=Fair-58M`, `1=Dark-46M`, `2=Silvan-28F`, `3=Orc-45M`, `4=Elder-74F`). Zero WGSL `override` keywords. Portable `fiber::pack_half2`/`unpack_half2` (no `SHADER_FLOAT16_IN_FLOAT32`). Viewport read dynamically from `sys::frame.size.xy`.

---

## 1. Executive Matrix — All Five Artist Grooms (`< 2.50 ms` M4 Target)

| Subject | Archetype | Engine Path | Total Segs | % of `tile.wgsl` Cap (`472k`) | `tutamKod` `(D, UZAMA, gather)` | `kok`/`tau` `scalp_tau_scale` | `ayvaUret` Cap (`/cm²`, segs) | Hairline / Beard Signature | Est. M4 Time (`1024²`) |
|---:|---|---|---:|---:|---|---:|---|---|---:|
| **`0`** | Fair-58M (Nobody ref) | `GROOM_PATH_TILE_K8` | **`338,610`** | `71.7%` | `(2.60, 0.52, 0.55)` | `0.92` | `360/cm²`, `<= 48k` | Swept silver-streaked + feathered salt-and-pepper beard + brow tufts | `~1.88 ms` |
| **`1`** | Dark-46M (Inés/R4 ref) | `GROOM_PATH_COILS_HAIRVOL` *(+ K=8 opt)* | **`156,000`** coils *(+`28k` vellus)* | `39.0%` *(if K=8 unified)* | `(1.75, 0.38, 0.32)` | `1.25` | `280/cm²`, `<= 28k` | Tight coiled Afro fade + lined/feathered beard + `2.03 px` AA + `scatterCurl` | **`~1.25 ms`** *(K=8 opt `~1.72 ms`)* |
| **`2`** | Silvan-28F (Tauriel ref) | `GROOM_PATH_TILE_K8` | **`365,450`** | `77.4%` | `(2.35, 0.68, 0.78)` | `1.05` | `380/cm²`, `<= 48k` | Long copper flow + twin 3-strand framing braids + delicate brow taper | `~2.18 ms` |
| **`3`** | Orc-45M (BioSkin ref) | `GROOM_PATH_TILE_K8` | **`221,320`** | `46.9%` | `(3.00, 0.50, 0.72)` | `0.85` | `220/cm²`, `<= 32k` | Coarse topknot + jagged wind-clumped brows + sparse chin bristles + scar cutout | `~1.34 ms` |
| **`4`** | Elder-74F (Marta-fix) | `GROOM_PATH_TILE_K8` | **`318,100`** | `67.4%` | `(2.10, 0.60, 0.42)` | **`0.46`** | `420/cm²`, `<= 48k` | Wispy silver bun + pale scalp breathe-through + rim-lit stray baby hairs | `~1.82 ms` |

> **Timing provenance:** `subject=1` coil pass is anchored to the **measured** Round 4 M4 Metal baseline (`0.749 ms` Neon / `0.737 ms` Studio / `0.394 ms` Macro for `141,600` segs in `round4_metal_summary.json`, `contended: true`). `ayvaUret` (`0.30–0.39 ms` for `48k` segs) and `tile.wgsl` compute passes are analytical estimates anchored to H04/H10 until Wave 4 live GPU profiling records hardware `p50/p95`. Every archetype maintains **`>= 22.6%` segment headroom** below `MAX_SCREEN_SEGS = 472,000u` and **`<= 2.18 ms`** total groom cost (`< 2.50 ms` ceiling).

---

## 2. Shared Procedural Anti-Artifact Primitives (`stdlib/groom/artist_guides.wgsl`)

Three universal failure modes ruin procedural CG grooms regardless of shader quality. Every archetype in §3 eliminates them structurally via four shared, `100% det: true`, zero-scan WGSL primitives:

### 2.1 Anti-Wig Hairline Generator (Kills Ruler-Straight Hairlines)

Instead of clipping hair roots at a single `y > y_line` plane or UV step:
1. **3-Octave Scalloped Boundary (`d_line_mm`):** Signed distance inward from the anatomical hairline curve (widow's peak / temporal recession / pre-auricular sideburn curve) perturbed by multi-scale low-discrepancy flow noise:
   - Macro scallop (`λ = 26–38 mm`, amp `±3.8 mm`): breaks bilateral mirror symmetry and encodes temporal recession (`s0` M-peak, `s2` oval arch, `s4` high soft recess).
   - Meso lock-break (`λ = 7–11 mm`, amp `±1.9 mm`): clusters front tufts into organic peaks.
   - Micro jitter (`λ = 1.8–3.0 mm`, amp `±0.9 mm`): breaks straight pixel alignment even at `0.42 m` macro.
2. **4-Band Root Transition Zone (`w_trans_mm ∈ [4.0, 14.0]` mm):**
   - `d < -w_trans`: `0` terminal hairs (hands off cleanly to `ayvaUret` peach-fuzz vellus).
   - `-w_trans <= d < 0` (**baby-hair band**): sparse density `smoothstep(-w_trans, 0.0, d)^1.8`, length `0.18–0.48×` main hairline length, physical radius `0.55–0.75×`, softer curl/elev angle (`te ∈ [8°, 22°]`), desaturated pigment (`-25%` mel / `+0.18` translucency), and `TUY_FLAG` eligible when radius `< 12 µm` so translucent baby hairs never punch black dots onto forehead skin.
   - `0 <= d < 1.5 * w_trans` (**feather band**): ramps `tau` optical depth smoothly (`pow(smoothstep(0, 1, u), 1.4)`), mixes `root_alpha` from `0.42 → 1.0`, and bends tangent elevation gradually from scalp-hugging `14°` toward natural sweep.
   - `d >= 1.5 * w_trans`: full terminal density + `kok` follicle pits + `tau` canopy attenuation.
3. **Scalp Undercoat Desaturation (`kok`):** Pink scalp (`a* ≈ 20`) shining between strands screams "cheap doll plugs." Every archetype applies H10's `kok` formula `(1 - 0.28·sd, 1 - 0.23·sd, 1 - 0.34·sd)` scaled by its `scalp_tau_scale` and matched to `ARCHETYPE_PIGMENT[s].undercoat_rgb` (`s4` uses pale warm-silver `(0.148, 0.142, 0.136)` — zero dark helmet gap!).

### 2.2 Anti-Toothbrush Bristle Physics (Kills Uniform Rigid Spikes)

Uniform-spacing, uniform-length, straight cylindrical strands look like toothbrush bristles on brows, lashes, beards, and bangs:
1. **Non-Uniform Root Packing (Stratified Jittered Poisson):** Root UV/barycentric offsets use blue-noise/R2 jitter (`±0.45` cell) with explicit regional clump gaps (`15–25%` micro-dropout modulated by `tutamKod` `edge_r`).
2. **Double-Tapered Cross-Section + Root Narrowing:** Strands are **not** blunt tubes at the follicle. `r(t) = r0 * (0.72 + 0.28 * smoothstep(0.0, 0.14, t)) * (1.0 - taper * pow(t, taper_exp))`, where `taper ∈ [0.68, 0.90]` (brows/baby hairs taper to `0.10–0.22 * r0` tips!).
3. **Continuous Flow-Field Asymmetry & Clump Tip-Gather:** Every strand evaluates `tutamKod` (8-corner `2×2×2` anisotropic 3D Voronoi, `GORUNEN = 0.65`, `UZAMA`, `D_mm`) **once at rest** (`0` sliding under expressions) for:
   - Tip-gather deflection toward the lock centroid (`gather * 1.6 * lat_mm / max(len * cos(elev), 1.0)`).
   - Inter-clump darkening (`1 - A.w * smoothstep(0.35, 1.0, edge_r)`) and per-tuft seed brightness (`A.y * tuft_r`).
   - Longitudinal roughness & curvature variance (`curve.wgsl::curvature_var`) suppressing specular glitter along sharp curves.
4. **Biological Phase Distribution (`45/49/6` Split):** Mirroring `ayvaUret`, brows/beards/hairlines mix `20–45%` short emerging growth hairs (`0.35–0.60×` len), `49–70%` mature hairs (`0.85–1.15×`), and `5–10%` wild catch-light guard hairs (`1.30–1.80×` len, subtle angular spread).
5. **Same-Strand Joint Dedup (`strand_id = (hit.id & 0x7fffffffu) >> 1u`):** Eliminates double-darkened knuckles where curved brow/lash/braid segments overlap inside `tile_raster`.

### 2.3 Anti-Stencil Beard Border (Kills Painted-On Sharp Beards)

1. **Anatomical Sub-Zone Mask (`cheek_line`, `neckline`, `philtrum`, `soul_patch`):** Never use a single binary cheek mask. Perturb the upper cheek line and Adam's-apple neckline with the same 3-octave scallop (`λ_macro = 22 mm`, `λ_micro = 2.4 mm`).
2. **Staged 3-Tier Transition (`w_beard_edge_mm ∈ [6.0, 16.0]` mm):**
   - Outer halo (`0..0.4w`): isolated short emerging stubble (`len = 0.6–1.4 mm`, `0.25–0.45×` density, `1.3×` follicle pit `kok.rgb`, cold dermal root scatter `p2 = w/4`, `15%` faint follicular redness `kiz`).
   - Mid feather (`0.4w..0.85w`): overlapping transitional hairs (`len = 1.6–4.5 mm`, `0.55–0.85×` density, steeper downward lie angle).
   - Core beard (`> 0.85w`): full terminal length/density with `tutamKod` clumping (`D = 2.0–2.6 mm, UZAMA = 0.62–0.65`) and **age-coupled salt-and-pepper clustering** (grey hairs cluster preferentially at chin/moustache borders first, never white-noise confetti).
3. **Hard Exclusion + Scar Cutout:** Zero terminal beard roots inside vermilion lip (`d_lip < 1.2 mm` feather guard), nostril rims, or active **scar mask** (`s3` Orc: `scar_weight > 0.35 → density = 0.0`, `kok` suppresses follicle pits inside fibrotic callus).
4. **Skin Expression Stretch Dilution (`1/J`):** `tau_eff = tau_rg.x / J`, `root_eff = pow(kok.rgb, vec3f(1.0 / J))` keeps cheek/jaw shadow realistic when smiling or roaring (`expr=1`).

### 2.4 Copy-Pasteable Shared WGSL Helper (`artist_guides.wgsl` Contract)

```wgsl
// Pure procedural hairline/beard feather + double-taper + age-coupled grey cluster.
// Zero bindings, zero `override`, 100% deterministic.

fn hash01(x: u32) -> f32 {
    var z = x * 747796405u + 2891336453u;
    z = ((z >> ((z >> 28u) + 4u)) ^ z) * 277803737u;
    return f32((z ^ (z >> 22u)) & 0x00ffffffu) / 16777216.0;
}

fn scallop_line_mm(u_mm: f32, seed: u32, amp_macro: f32, amp_meso: f32, amp_micro: f32) -> f32 {
    let p = f32(seed & 1023u) * 0.137;
    return amp_macro * (0.62 * sin(u_mm * 0.19 + p) + 0.38 * cos(u_mm * 0.11 - p * 0.7))
         + amp_meso  * (0.58 * sin(u_mm * 0.64 + p * 1.9) + 0.42 * sin(u_mm * 0.93 - p * 1.3))
         + amp_micro * (0.65 * sin(u_mm * 2.45 + p * 3.1) + 0.35 * cos(u_mm * 3.10 + p * 0.4));
}

// Returns (density_mul, length_mul, radius_mul, is_baby_hair_01)
fn hairline_feather(d_inward_mm: f32, w_trans_mm: f32, r_phase: f32) -> vec4f {
    if (d_inward_mm < -w_trans_mm) { return vec4f(0.0); }
    let baby_t = saturate((d_inward_mm + w_trans_mm) / max(w_trans_mm, 0.5));
    let core_t = saturate(d_inward_mm / max(1.5 * w_trans_mm, 0.5));
    let dens   = select(pow(baby_t, 1.8) * 0.58, mix(0.58, 1.0, smoothstep(0.0, 1.0, core_t)), d_inward_mm >= 0.0);
    let len_m  = select(mix(0.18, 0.48, baby_t), mix(0.48, 1.0, pow(core_t, 0.85)), d_inward_mm >= 0.0);
    let rad_m  = select(mix(0.52, 0.76, baby_t), mix(0.76, 1.0, core_t), d_inward_mm >= 0.0);
    let phase  = select(select(1.0, 0.40, r_phase < 0.25), 1.45, r_phase > 0.92);
    let is_baby = 1.0 - smoothstep(-0.15 * w_trans_mm, 0.35 * w_trans_mm, d_inward_mm);
    return vec4f(dens, len_m * phase, rad_m, is_baby);
}

// Tapered natural strand profile (narrowed slightly at follicle entry, fine tip).
fn strand_radius_mm(r0_mm: f32, t: f32, taper: f32, taper_exp: f32) -> f32 {
    let root_pinch = 0.72 + 0.28 * smoothstep(0.0, 0.14, t);
    return r0_mm * root_pinch * max(0.08, 1.0 - taper * pow(saturate(t), taper_exp));
}

// Correlated salt-and-pepper greying (tuft-seeded + regional chin/temple bias).
fn is_grey_strand(tuft_seed4: u32, strand_seed: u32, base_grey: f32, regional_bias: f32) -> f32 {
    let tuft_u = f32(tuft_seed4) / 15.0;
    let mixed  = 0.55 * tuft_u + 0.45 * hash01(strand_seed ^ 0x9e3779b9u);
    let thresh = clamp(base_grey + regional_bias, 0.0, 1.0);
    return smoothstep(1.0 - thresh - 0.12, 1.0 - thresh + 0.12, mixed);
}
```

**Global Min-Width AA & Dynamic Viewport Contract (both `tile.wgsl` `project()` & `coil_vs`/`coil_fs`):**
```wgsl
let half_vp_y = 0.5 * f32(sys::frame.size.y); // Replaces hardcoded 512.0 / 1024.0!
let w_raw_px  = max(2.0 * radius_mm * (half_vp_y / half_mm) * mix(1.0, 0.86, zoom_t), 1e-4);
let w_span_px = max(min_span_px, w_raw_px * 1.58); // 2.03 px on s1/s4; 1.50-1.75 px on s0/s2/s3
let aa_cov    = clamp(1.11 * w_raw_px / w_span_px, 0.0, 1.0); // Energy-conserving coverage!
```
*(In `tile.wgsl`, `coverage_gauss` with `SIGMA_PX = 0.56` handles subpixel anti-aliasing natively; `project()` enforces `w_raw_px` and passes `TUY_FLAG` + `strand_id` inside `TileSeg.w2.w`, keeping the `48 B` `TileSeg` ABI intact.)*

---

## 3. Exact Per-Archetype Dual-Groom Recipes (`subject = 0..4`)

### 3.1 `subject = 0` — Fair-58M (Swept Silver-Streaked + Feathered Salt-and-Pepper Beard + Brow Tufts)

- **Engine:** `GROOM_PATH_TILE_K8` (`tile.wgsl` exact front `K=8` + tail + selective Pass-B 8-bin histogram).
- **Color & Optical Params (`ARCHETYPE_EAR_GROOM[0]`):**
  - `hair_root_rgb = (0.088, 0.078, 0.068)`, `hair_tip_rgb = (0.215, 0.202, 0.188)`, `hair_melanin = 0.34`, `hair_pheomelanin = 0.18`, `hair_grey_frac = 0.58`.
  - Marschner roughness: `beta_M = 0.30`, `beta_N = 0.34`; silver strands drop absorption `sigma_a * 0.18`, raise TRT transmission tint slightly warm-ivory `(1.05, 1.03, 0.99)` so silver streaks gleam instead of reading plastic grey.
  - Scalp coupling: `scalp_tau_scale = 0.92`, `undercoat_rgb = (0.082, 0.068, 0.056)` (kills pink scalp flash through swept parts!).
- **Strand Families & Segment Budget (`338,610 / 472,000 = 71.7%`):**

| Family | Strands | Segs/Strand | Total Segs | Physical `r0` (µm) | Length (mm) | Flow / Curl / Clump Spec |
|---|---:|---:|---:|---|---|---|
| Swept scalp canopy & temples | `30,000` | `6` | `180,000` | `32–44` | `32–95` | Off-center left part (`x=-24 mm`), swept back-right + gentle S-wave (`κ = 0.015–0.04 mm⁻¹`); `tutamKod`: `D=2.60, UZAMA=0.52, gather=0.55`, `A=(2.4,0.65,0.18,0.58), B=(0.08,0.72,0.10,0.55)`. Temple grey bias **`+0.26`** (authentic silver wings!). |
| Hairline baby-hair feather | `5,000` | `4` | `20,000` | `14–26` | `4–18` | `w_trans_mm = 11.0`, scallop amps `(3.6, 1.8, 0.85) mm`, soft recession at lateral temples (`±36 mm`). Low elev `10°–22°`, `taper=0.84`. |
| Feathered jaw/chin beard | `14,000` | `4` | `56,000` | `42–58` | `5–18` | Down-and-inward growth converging subtly at mental crease; `tutamKod`: `D=2.40, UZAMA=0.65, gather=0.48`, `A=(1.65,0.42,0.58,0.44)`. Chin/jaw grey bias **`+0.18`**, `14%` bright silver guard bristles. |
| Moustache (philtrum-parted) | `3,500` | `4` | `14,000` | `36–50` | `6–14` | Bilateral sweep off subtle center philtrum dip; `1.4 mm` vermilion exclusion feather; chin-aligned grey bias `+0.10`. |
| Cheek/neck border taper | `4,500` | `3` | `13,500` | `24–38` | `1.2–5.5` | `w_beard_edge_mm = 14.0 mm` cheek / `16.0 mm` neck; `kok` follicle pit `1.3×`, dermal scatter `p2 = w/4`, `15%` faint `kiz` redness. **Zero stenciled cheek line.** |
| Brow tufts (aged unruly) | `2,100` | `3` | `6,300` | `22–36` | `4.5–13.5` | Medial up-sweep (`68°`→`12°`), lateral downward feather + **8% wiry silver/dark outlier guard tufts** (`1.5×` len, `±18°` pitch lift); `tutamKod`: `D=1.80, UZAMA=0.70, gather=0.38`. |
| Lashes (upper + lower) | `270` | `3` | `810` | `16–24` | `5.5–9.5` | `94/94` upper (upward arc, outer flare), `41/41` lower (short sparse, downward); `kp` soft upper-lash band `3 mm` in `kok`. |
| Live `ayvaUret` GPU vellus | `<= 24,000` | `2` | `<= 48,000` | `6.0–11.5` *(ear `4.0–7.6`)* | `0.6–3.4` | `360/cm²` cheeks/temples/nape, `460/cm²` ear rims (`0.42×` rim clamp), `vellus_tint=(1.24,1.16,1.02)`, `lip_suppress=0.00`. `TUY_FLAG` active. |
| **Total (`subject=0`)** | **`<= 83,370`** | — | **`<= 338,610`** | — | — | **`133,390` segs free (`28.3%` headroom)** |

- **Anti-Artifact Checklist (`s0`):** Scalloped M-temple recession + `5k` baby hairs kills wig line; `tutamKod` locks + `8%` unruly brow outliers kills toothbrush brows; `14 mm` cheek + `16 mm` neck taper + `kok` pits/scatter kills stenciled beard.
- **Estimated M4 Metal Time:** `clear/scan 0.04` + `project + vellus_emit 0.68` + `bin_count/scatter 0.28` + `tile_raster (K=8) 0.70` + `tile_replay 0.18` = **`~1.88 ms`**.

---

### 3.2 `subject = 1` — Dark-46M (Tight Coiled Afro Fade + Lined/Feathered Natural Beard, Zero Splats)

- **Engine:** **`GROOM_PATH_COILS_HAIRVOL`** (`coil_hair` + `HairVol 96×88×64` + 10-step `scatterCurl` — **0 SPZ splats!**). Also fully compatible with unified `K=8` routing (`184,000` segs = `39.0%` of `472k`).
- **Color & Optical Params (`ARCHETYPE_EAR_GROOM[1]`):**
  - `hair_root_rgb = (0.012, 0.010, 0.009)`, `hair_tip_rgb = (0.022, 0.018, 0.016)`, `hair_melanin = 0.94`, `hair_pheomelanin = 0.08`, `hair_grey_frac = 0.08` (charismatic 8% silver guard coils!).
  - Marschner roughness: `beta_M = 0.36`, `beta_N = 0.42` (rich specular roll-off on dark helical curls without chalky cyan/white blowouts).
  - Scalp coupling: `scalp_tau_scale = 1.25`, `undercoat_rgb = (0.016, 0.011, 0.009)` (**softened vs R4's crushed `(0.0038, 0.0028, 0.0022)`** so coiled transitions breathe naturally and motion contrast drops!).
- **Mandatory R4-N06 Flicker-Fix Upgrades (`5.991% → <= 1.5%` at `0.5°/frame`):**
  1. **Inés Min-Width AA (`coil_min_span_px = 2.03`):** `w_span_px = max(2.03, w_raw_px * 1.58)`, `aa_cov = clamp(1.11 * w_raw_px / w_span_px, 0, 1)`, smoothstep edge `u_edge ∈ [0.13, 1.0]` replacing linear tent at `zoom_t=0`.
  2. **Dynamic Viewport Fix:** Read `sys::frame.size.xy` (fixes broken `2× SSAA` where `Plate/HairAccum/HairTau` were locked to `1024²`).
  3. **Curvature AA & Soft Rim:** Wire `fiber::curvature_var` into `spec_pow1` along tight `1.29–2.23`-turn helices (`58–100°/seg`!). Replace `pow(1-facing, 2.25) * smoothstep(0.56, 0.10, facing)` with C1 grazing falloff + HDR clamp before WBOIT divide (tames Neon's `5.84×` rim spike).
  4. **Tighter Clump Coherence:** Raise crown `clump_pull` from R4's `0.290 → 0.52` and trim bridging coils `40.9% → 22%` (`tutamKod` packed into `Coils[base+9].w` via `bitcast<u32>` — **zero** extra `vec4f` rows, keeping `stride = 11`!).
  5. **10-Step `scatterCurl` Skin-Volume Fusion:** In `head_fs` on pixels with `z < -8 mm` (nape/crown fade) or cheek-border beard transition, raymarch `10` short steps into the existing `96×88×64` `HairVol` (`2.16 MiB`, bounds `[-96, 158, -106]..[96, 444, 166]` mm) for seamless soft shadow & curl-to-skin bounce without splats.
- **Coil Families & Budget (`19,500` coils × `8` segs = `156,000` segs, `3.43 MiB` `Coils` + `2.16 MiB` `HairVol`):**

| Family | Coils | Segs (`×8`) | `r0` (µm) | `turns` (p50) | Length / Taper Spec |
|---|---:|---:|---:|---:|---|
| Crown tight Afro coils | `7,900` | `63,200` | `180–210` | `1.82` | High-volume tight Z/O-helix clusters (`520` clumps, `22%` bridging), `8%` silver guard flag. |
| Tapered temple/nape fade | `1,600` | `12,800` | `125–165` | `1.45` | Smooth 24 mm skin-fade gradient: coil height drops `9.0 → 1.4 mm`, radius `0.165 → 0.095 mm`, `HairVol` density tapers smoothly to `0`. |
| **Baby-hair hairline taper *(NEW)*** | **`1,000`** | **`8,000`** | **`75–115`** | **`0.85`** | `w_trans_mm = 7.5 mm`, gentle scalloped line (`amp = 2.1, 1.0, 0.5 mm`) — **lined-up silhouette shape with natural micro-feathered baby curls (zero sharpie ruler edge!)**. |
| Natural jaw/chin beard | `5,650` | `45,200` | `145–175` | `1.57` | Dense structured curl beard (`256` clumps), `tutamKod` `D=1.95, UZAMA=0.42`, subtle silver chin flecks (`+0.06`). |
| Moustache | `1,200` | `9,600` | `120–145` | `1.27` | Crisp natural upper-lip arc, `1.2 mm` vermilion guard, `vermilion_lip_guard_v4` evaluated in warped coil space. |
| **Cheek/neck beard taper *(NEW)*** | **`800`** | **`6,400`** | **`85–125`** | **`0.90`** | `w_beard_edge_mm = 9.0 mm` feathered natural barber border + `kok` dark follicle pits (`1.3×`, `undercoat = 0.016,0.011,0.009`). |
| Brows (natural dense dark) | `900` | `7,200` | `90–128` | `0.25` | Slight gentle arc + micro-curl; tapered inner/outer tails (`taper = 0.78`). |
| Lashes (upper + lower) | `450` | `3,600` | `66–99` | `0.15` | Tight upward lash curl, `is_detail` skips `HairVol` RGBA read. |
| Live `ayvaUret` rim vellus | `<= 14,000` | `<= 28,000` | `6.0–10.5` | — | `280/cm²` short fine warm-bronze rim fuzz (`vellus_tint=(0.72,0.64,0.58)` — avoids chalky white halo on dark skin!), `lip_suppress=0.25`. |
| **Total (`subject=1`)** | **`19,500` + `14k` vellus** | **`156,000` + `28,000`** | — | — | **Coils `3.43 MiB` + `HairVol 2.16 MiB` (`5.59 MiB` VRAM, 0 splats)** |

- **Estimated M4 Metal Time:**
  - **Default Fast Path (`coil_hair` + `HairVol` + `scatterCurl` + `ayvaUret` rim ribbon):** `0.83` (`19.5k` coils, scaled from `0.749 ms` R4) + `0.18` (`10`-step `scatterCurl`) + `0.24` (`28k` vellus) = **`~1.25 ms`**.
  - **Unified `K=8` Upgrade Path (`184k` segs = `39.0%` of `tile.wgsl` cap):** `0.04 + 0.62 + 0.22 + 0.68 + 0.16` = **`~1.72 ms`** (eliminates WBOIT `16 MiB` targets + depth mixing entirely).

---

### 3.3 `subject = 2` — Silvan-28F (Long Flowing Copper Hair + Twin Braided Framing Strands + Delicate Brow Taper)

- **Engine:** `GROOM_PATH_TILE_K8` (`tile.wgsl` — essential for clean translucency through long backlit copper sheets & overlapping 3-strand helix braids!).
- **Color & Optical Params (`ARCHETYPE_EAR_GROOM[2]`):**
  - `hair_root_rgb = (0.165, 0.052, 0.024)` (deep chestnut-copper root AO), `hair_tip_rgb = (0.345, 0.128, 0.058)` (sun-lit golden copper tips), `hair_melanin = 0.18`, `hair_pheomelanin = 0.82`, `hair_grey_frac = 0.00`.
  - Marschner roughness: **`beta_M = 0.24`, `beta_N = 0.28`** (silky aligned longitudinal sheen + radiant orange-gold TT backlit glow).
  - Scalp coupling: `scalp_tau_scale = 1.05`, `undercoat_rgb = (0.096, 0.062, 0.040)` (warm auburn scalp shadow).
- **Procedural 3-Strand Helix Braid Math (Twin Framing Strands, Zero Scans):**
  - Left & right temporal anchor curves follow the temple-to-clavicle drape (`arc len L_b ≈ 260 mm`), with 3 braided strand bundles parameterized by phase `φ_k = 2πk/3` (`k = 0, 1, 2`):
    ```wgsl
    // Local braid frame (T, N_b, B_b) along spine S(u), u ∈ [0, 1]
    let theta = braid_turns * 6.2831853 * u + f32(k) * 2.0943951; // 11.5 turns / 260 mm
    let r_env = braid_r0_mm * mix(1.0, 0.58, pow(u, 1.3));        // gentle taper toward end-wrap
    let offset = r_env * (cos(theta) * N_b + 0.62 * sin(theta) * B_b); // slight ribbon flattening
    // Individual strand twist inside bundle k adds silky internal specular separation:
    let sub = 0.36 * r_env * (cos(sub_ang + 1.8 * theta) * N_b + sin(sub_ang + 1.8 * theta) * B_b);
    ```
  - **Key anti-rope trick:** emit `1,200` loose wispy flyaway strands (`4–10%` radial break-out with lower `gather = 0.35`, catching backlit gold rims!) and slightly loosen pitch for the first `28 mm` from the temple root so braids blend organically out of flowing hair instead of emerging like plastic ropes.
- **Strand Families & Segment Budget (`365,450 / 472,000 = 77.4%`):**

| Family | Strands | Segs/Strand | Total Segs | Physical `r0` (µm) | Length (mm) | Flow / Curl / Clump Spec |
|---|---:|---:|---:|---|---|---|
| Flowing copper canopy | `20,000` | `10` | `200,000` | `26–38` | `180–420` | Soft center-left oval part (`x=-6 mm`), swept slightly behind pointed ears (`ear_point_ext_mm = +22.0`) so thin glowing pinnae read cleanly! Gentle long waves (`λ = 95 mm`); `tutamKod`: `D=2.35, UZAMA=0.68, gather=0.78`, `A=(2.15,0.44,0.72,0.30), B=(0.30,1.05,0.10,0.78)`. |
| Twin 3-strand framing braids | `7,200` *(3.6k/side)* | `12` | `86,400` | `26–36` | `240–275` | `11.5` helical turns, loose temple root transition (`28 mm`), wrapped silk-tie cinch at `u=0.90` fanning softly into feathered tips (`u=0.90..1.0`). |
| Braid flyaways & wisps | `1,200` *(600/side)* | `8` | `9,600` | `14–22` | `35–145` | Escaped backlit copper threads catching key/rim TT; eliminates CG plastic-rope look. |
| Hairline baby-hair feather | `4,200` | `4` | `16,800` | `11–20` | `5–22` | `w_trans_mm = 10.5 mm`, delicate arch scallop `(2.6, 1.3, 0.7) mm`, curving gracefully past temples/pre-auricular edge. `TUY_FLAG` eligible on `< 12 µm` wisps. |
| Delicate eyebrow taper | `1,250` | `3` | `3,750` | `16–24` | `3.5–9.0` | Sleek arched feminine curve (`+4.8°` outer tilt matching eye canthus!), **ultra-fine lateral taper (`3–4` hairs wide at tail, `taper = 0.88`)**, slightly deeper auburn-brown (`mel=0.28, pheo=0.64`) to frame emerald eyes. |
| Lashes (upper + lower) | `300` | `3` | `900` | `14–22` | `6.5–11.5` | `105/105` graceful winged upper sweep, `45/45` fine feathery lower. |
| Live `ayvaUret` GPU vellus | `<= 24,000` | `2` | `<= 48,000` | `6.0–11.0` *(ear `4.0–7.0`)* | `0.6–2.6` | `380/cm²` ivory-gold backlit peach fuzz (`vellus_tint=(1.38,1.20,0.93)`), `460/cm²` pointed-ear rim down (`0.42×` clamp), **`lip_suppress = 0.85`** (clean youthful upper lip). |
| **Total (`subject=2`)** | **`<= 58,150`** | — | **`<= 365,450`** | — | — | **`106,550` segs free (`22.6%` headroom)** |

- **Estimated M4 Metal Time:** `clear/scan 0.04` + `project + vellus_emit 0.75` + `bin_count/scatter 0.32` + `tile_raster (K=8) 0.81` + `tile_replay 0.26` = **`~2.18 ms`** (highest of all 5 due to long backlit hair + Pass-B depth-sorted copper highlights; still **`0.32 ms` under `2.50 ms`!**).

---

### 3.4 `subject = 3` — Orc-45M (Coarse Topknot + Jagged Wind-Clumped Brows + Sparse Chin Bristles)

- **Engine:** `GROOM_PATH_TILE_K8` (`tile.wgsl`).
- **Mandatory Isolation Guard:** `has_tusks = true` (`ARCHETYPE_EAR_GROOM[3]`) isolates `DrapeBasis.bin`. **Scar cutout invariant:** any hair, beard, brow, or vellus root sampling `scar_weight > 0.35` returns **`density = 0.0`** (zero hair sprouting through fibrotic battle-scar bevel!).
- **Color & Optical Params (`ARCHETYPE_EAR_GROOM[3]`):**
  - `hair_root_rgb = (0.028, 0.024, 0.018)`, `hair_tip_rgb = (0.072, 0.062, 0.044)` (sun-weathered dusty charcoal-umber), `hair_melanin = 0.72`, `hair_pheomelanin = 0.24`, `hair_grey_frac = 0.18`.
  - Marschner roughness: **`beta_M = 0.42`, `beta_N = 0.46`** (coarse, dusty, matte battle-worn hide/hair — zero shampoo shine!).
  - Scalp coupling: `scalp_tau_scale = 0.85`, `undercoat_rgb = (0.024, 0.025, 0.018)` (olive-charcoal hide match).
- **Strand Families & Segment Budget (`221,320 / 472,000 = 46.9%`):**

| Family | Strands | Segs/Strand | Total Segs | Physical `r0` (µm) | Length (mm) | Flow / Curl / Clump Spec |
|---|---:|---:|---:|---|---|---|
| Coarse pulled-back topknot | `14,000` | `8` | `112,000` | `48–74` | `85–210` | Pulled tightly toward high occipital vertex knot (`z=-68, y=386 mm`) with wind-swept loose temple locks; heavy `tutamKod`: **`D=3.00, UZAMA=0.50, gather=0.72`** (distinct thick dread-like tuft bundles!), `A=(2.2,0.72,0.35,0.68)`. |
| Topknot tail & frayed tie | `2,400` | `8` | `19,200` | `46–70` | `95–190` | Cascading jagged thick tail behind cinch band with cracked, wind-blown split tips (`taper=0.76`, high curl jitter). |
| Shaved side/nape stubble | `9,000` | `3` | `27,000` | `42–60` | `1.5–6.5` | Ragged high-fade band around shaved sides (`w_trans_mm = 13.0 mm`, aggressive scallop `(4.8, 2.4, 1.1) mm`); **hard zeroed over battle scar path**. |
| Jagged wind-clumped brows | `2,400` | `4` | `9,600` | `40–62` | `7.5–22.0` | Heavy projecting supraorbital torus (`brow_ridge_z_mm = +10.6`); **chaotic lateral wind-clump bias + `20%` upward spiky tuft clusters (`D=2.10, gather=0.68`)**, **split cleanly by 3D scar bevel (`0` scar-strand hits!)**. Zero symmetry, zero toothbrush comb! |
| Sparse coarse chin bristles | `5,200` | `4` | `20,800` | `52–82` | `8.0–28.0` | `beard_density_scale = 0.65`, **deliberately patchy & asymmetric** (heavy lower mental tuft, sparse stray jaw whiskers, broken narrow moustache clearing **`has_tusks=true`** lower canines cleanly!). `tutamKod`: `D=2.80, UZAMA=0.58, gather=0.62`. |
| Lashes (coarse short) | `240` | `3` | `720` | `24–36` | `4.5–7.5` | Thick, low-curl, dusty dark-umber framing deep recessed socket (`orbital_recess_mm = -6.8`). |
| Live `ayvaUret` GPU vellus | `<= 16,000` | `2` | `<= 32,000` | `7.5–11.5` | `0.8–2.8` | `220/cm²` sparse coarse olive-ochre rim fuzz (`vellus_tint=(0.68,0.65,0.48)`), scar-masked, `lip_suppress=0.10`. |
| **Total (`subject=3`)** | **`<= 49,240`** | — | **`<= 221,320`** | — | — | **`250,680` segs free (`53.1%` headroom)** |

- **Estimated M4 Metal Time:** `clear/scan 0.04` + `project + vellus_emit 0.45` + `bin_count/scatter 0.19` + `tile_raster (K=8) 0.54` + `tile_replay 0.12` = **`~1.34 ms`**.

---

### 3.5 `subject = 4` — Elder-74F (Marta-Fix: Soft Wispy Silver Bun + Rim-Lit Translucent Baby Hairs)

- **Engine:** `GROOM_PATH_TILE_K8` (`tile.wgsl` — critical for layered translucent silver wisps & `TUY_FLAG` anti-halo protection!).
- **Marta Feminine-Read Fix (Hair/Scalp Contribution):** `skyrim_max`'s Marta read as male partly from heavy low-tau dark massing and thick brows. `subject=4` flips **every** silhouette cue to authentic 74-year-old feminine lightness:
  - **`scalp_tau_scale = 0.46`** + pale warm-silver **`undercoat_rgb = (0.148, 0.142, 0.136)`** so delicate aged thinning lets pale scalp breathe softly at the part and temples (no heavy dark helmet cap!).
  - **`hair_grey_frac = 0.88`** (`12%` soft dove/pewter-ash variation streaks prevent flat white cotton-ball look!).
  - **High soft swept hairline + low/mid nape chignon bun** exposes the gracile neck (`neck_taper_mul = 0.76`), narrow jaw (`bigonial_mul = 0.83`), and thin warm-lit ears (`ear_min_thick_mm = 1.50 mm`).
- **Color & Optical Params (`ARCHETYPE_EAR_GROOM[4]`):**
  - `hair_root_rgb = (0.465, 0.452, 0.436)`, `hair_tip_rgb = (0.615, 0.602, 0.585)`, `hair_melanin = 0.08`, `hair_pheomelanin = 0.06`, `hair_grey_frac = 0.88`.
  - Marschner roughness: `beta_M = 0.33`, `beta_N = 0.38`; **`coil_min_span_px = 2.03`** (eliminates subpixel shimmer on bright silver hair!).
  - High TT translucency (`sigma_a * 0.10`) with warm-silver rim boost (`(1.03, 1.01, 0.98)`) — prevents clipping to dead `#FFFFFF` while making stray temple/nape halos glow softly.
- **Strand Families & Segment Budget (`318,100 / 472,000 = 67.4%`):**

| Family | Strands | Segs/Strand | Total Segs | Physical `r0` (µm) | Length (mm) | Flow / Curl / Clump Spec |
|---|---:|---:|---:|---|---|---|
| Swept-back airy silver canopy | `18,000` | `8` | `144,000` | `20–32` | `120–240` | Soft off-center swept lift (gentle crown volume, zero tight plastered cap); `tutamKod`: `D=2.10, UZAMA=0.60, gather=0.42`, `A=(1.95,0.38,0.65,0.22), B=(0.45,0.95,0.08,0.42)` — soft low-contrast inter-clump creases! |
| Soft coiled French bun | `10,000` | `9` | `90,000` | `20–32` | `90–185` | 3-lobe spiral torus centered low-mid occiput (`y=342, z=-84 mm`), loosely pinned with `15%` tucked-out loops and feathered soft silhouette (`taper=0.78`). |
| **Translucent rim-lit baby hairs** | **`6,500`** | **`5`** | **`32,500`** | **`9–18`** | **`8–42`** | **`w_trans_mm = 13.5 mm`** forehead/temple/pre-auricular/nape wisps curving freely into rim light! **`TUY_FLAG` active** on `< 12 µm` strays + `alpha` attenuation `0.38–0.65` + **`col = max(col, 0.85 * skin_rgb)`** safety clamp (glowing silver halo, **zero** dark crease ringing or white dot halos!). |
| Soft sparse feminine brows | `980` | `3` | `2,940` | `14–22` | `3.5–8.0` | Gentle aged arch (`+1.8°` canthus cue), natural lateral thinning (denser medial third, airy wispy tail), `72%` silver-pewter mix. **Zero thick male caterpillar brow!** |
| Delicate lashes | `220` | `3` | `660` | `13–19` | `4.5–8.0` | Sparse short fine lashes (`76/76` upper, `34/34` lower), warm slate-taupe tint. |
| Live `ayvaUret` silver down | `<= 24,000` | `2` | `<= 48,000` | `6.0–11.0` *(ear `4.0–7.2`)* | `0.6–3.2` | **`420/cm²`** fine silky silver cheek/jaw/nape down (`vellus_tint=(1.36,1.32,1.24)`), `460/cm²` ear rim (`0.42×` clamp), `lip_suppress=0.40` (subtle authentic elder upper-lip down). |
| **Total (`subject=4`)** | **`<= 59,700`** | — | **`<= 318,100`** | — | — | **`153,900` segs free (`32.6%` headroom)** |

- **Estimated M4 Metal Time:** `clear/scan 0.04` + `project + vellus_emit 0.64` + `bin_count/scatter 0.27` + `tile_raster (K=8) 0.68` + `tile_replay 0.19` = **`~1.82 ms`**.

---

## 4. `tile.wgsl` & `coil_hair` Integration Hooks (Zero `crates/` LOC)

| Hook | File | Exact Change | ABI / VRAM Cost |
|---|---|---|---|
| **`TUY_FLAG` slot-guard + `strand_id` joint dedup** | [`stdlib/groom/tile.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/groom/tile.wgsl) | Reserve bit 31 (`0x80000000u`) of `TileSeg.w2.w` as `TUY_FLAG`; `strand_id = (hit.id & 0x7fffffffu) >> 1u`. Prevent `TUY_FLAG` hits from evicting solid hair in `f1..f7`; merge same-strand alphas additively in front-to-back resolve. | **`0 B` extra VRAM** (`TileSeg` stays `48 B`, `tile_raster` shmem stays `5,132 B`) |
| **`ayvaUret` silhouette vellus** | `stdlib/groom/vellus.wgsl` *(wired in `tile.loft`)* | Dispatch `@workgroup_size(64)` inside `project(depth_tex)` before `bin_count`. Appends `<= 48k` segs (`<= 24k` 3-pt strands) via `atomicAdd(&BinMeta[0], 2u)`, `BinMeta[6]` vellus cap, `gecis`/`seyrelt` LOD throttle, analytic sheen handoff at `fp_mm ∈ [0.12, 0.20]`. | `4 B/tri` `ayvaTablo` (`~280 KiB` @ 70k tris), **`0` extra render passes** |
| **`tutamKod` 3D Voronoi clumping** | `stdlib/groom/tuft.wgsl` | Run 8-corner `2×2×2` anisotropic Voronoi once at rest for scalp **and** beard/brow. On `K=8`: apply pre-pack inside `project()`. On `coils`: pack `u16` + guard flag into `Coils[base+9].w`. | **`0 B`** on `TileSeg`, **`0` extra rows** on `Coils` (`stride=11`) |
| **`kok`/`tau` root maps + `1/J` stretch** | `stdlib/groom/root_maps.wgsl` | Bake `512²` `tau` + `1024²` `kok` per archetype; wire `kil_direct`/`kil_ambient` + `pow(kok.rgb, 1/J)` into OpenPBR skin shader. | `~5 MiB` shared resident per active subject |
| **Inés `2.03 px` AA + `curvature_var` + `scatterCurl`** | `r4_n06` / `clump_and_coil_shade.wgsl` | Replace linear tent + hardcoded `512/1024` with `w_span_px = max(2.03, w_raw*1.58)`, `aa_cov`, `sys::frame.size.xy`, `fiber::curvature_var`, C1 grazing rim, and 10-step `HairVol` `scatterCurl` on `z < -8 mm` skin pixels. | **`0 B` extra VRAM** (reuses existing `2.16 MiB` `HairVol`) |

---

## 5. Binary Acceptance Gates & Explicit Exclusions

### 5.1 Per-Archetype Visual & Numeric Pass Gates (`1024²` + `0.42 m` Macro + `0.5°/f` Flicker)

| `subject` | Hairline / Silhouette Gate | Beard / Brow / Stray Gate | Flicker / Perf / Safety Gate |
|---:|---|---|---|
| **`0` Fair-58M** | Zero ruler-straight edge at `0.55 m`; temple grey wings visible; pale pink scalp flash absent. | Cheek/neck beard feathers across `14–16 mm` with `kok` pits; brow tufts show `8%` unruly guard outliers. | `<= 338,610` segs; `0` tile overflows; `< 2.50 ms` M4; `0.5°/f` flicker `<= 2.0%`. |
| **`1` Dark-46M** | Scalloped baby curls feather fade line; zero hard black helmet gap (`undercoat = 0.016,0.011,0.009`). | Beard transitions cleanly over `9 mm` with zero painted stencil border; `scatterCurl` fuses nape softly. | **`0` SPZ splats**; `0.5°/f` flicker **`5.991% → <= 1.5%`**; real `2× SSAA` responds to `sys::frame.size.xy`. |
| **`2` Silvan-28F** | Copper hairline arches softly; pointed backlit ears (`+22 mm`) stay unobstructed. | Twin 3-strand braids show internal twist + `1.2k` backlit flyaways (zero plastic ropes); sleek `3–4`-hair brow tail. | `<= 365,450` segs; Pass-B clean on backlit copper highlights; `< 2.50 ms` M4. |
| **`3` Orc-45M** | Ragged topknot clumps read thick (`D=3.0 mm`), shaved sides fade smoothly with **0 scar-strand hits**. | Jagged wind-clumped brows bisected cleanly by 3D scar bevel; sparse asymmetric chin bristles clear tusks. | **`has_tusks == true` isolated** from `s0,1,2,4`; `<= 221,320` segs; `< 2.50 ms` M4. |
| **`4` Elder-74F** | **Reads unmistakably female, 70+**; pale scalp breathes gently through `tau=0.46`; silver bun silhouette light & airy. | Translucent rim-lit temple/nape baby hairs glow softly with zero white-dot halos (`TUY_FLAG` active); sparse delicate brows. | `<= 318,100` segs; `coil_min_span_px=2.03` keeps silver shimmer `<= 1.8%`; `< 2.50 ms` M4. |

### 5.2 Explicit Exclusions (`0` 1-Actor Hacks, Clean-Room IP)
- **Banned / rejected:** `track4_hair.spz` (any neural splat), USC-HairSalon, DiffLocks, CT2Hair, Digital Emily, Nobody's `yon.ts:AYVA` coordinate table, `ONSAC`, `TUT58`/`TUT90`/`ARKA90`, `ARKA90`/`ISIK90A`/`KIRTEL`/`SAG58`/`ARA66`, `KULAKKIL`.
- **No `crates/` changes:** 100% pure `stdlib/groom/` + archetype parameter tables + scene shaders (`0 LOC` in `crates/`).
