# Helium-H10 — GPU Silhouette Vellus (`ayvaUret`) & 3D Voronoi Tufts (`tutamKod`) Spec

> **Expedition:** 8-Hour Human Heads (`wave1_helium/10_vellus_tutamkod_spec.md`)  
> **Scope:** Read-only audit & Loft `stdlib/` pass spec (`0 LOC` in `crates/`).  
> **Sources verified:**  
> - `agent_notes/2026-12-28_nobody_deep_study/03_eyes_mouth_and_hair.md`  
> - `agent_notes/2026-12-28_nobody_deep_study/07_nobody_complete_technique_catalog.md`  
> - Direct source verification (read-only): `/tmp/ediz_nobody_repo/src/kil/{kil.wgsl,kil.ts,kok.ts,tutam.ts,deri.ts,kapsama.ts,yon.ts}`  
> - Loft baseline: [`stdlib/groom/tile.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/groom/tile.wgsl), [`stdlib/groom/tile.loft`](file:///Users/nicholasbardy/git/loft/stdlib/groom/tile.loft), [`stdlib/groom/curve.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/groom/curve.wgsl)

---

## Executive Summary

| Subsystem | Nobody (`src/kil/`) | Loft Baseline (`stdlib/groom/`) | Target Loft Fusion (`0 LOC` in `crates/`) |
| --- | --- | --- | --- |
| **Live GPU vellus (`ayvaUret`)** | `<= 24,000` live 3-pt curved strands (`<= 48,000` segs), `6.0–11.5 µm` radii, silhouette-gated for `fp > 0.11 mm`, `<= 440/cm²` face / `460/cm²` ear rims | None in `stdlib/groom/` (analytic sheen only in `openpbr.wgsl`) | New `stdlib/groom/vellus.wgsl` compute pass appending `<= 48,000` segs directly into `ScreenSegs` (10.2% of `MAX_SCREEN_SEGS = 472,000u`), **`<= 0.40 ms` on M4** |
| **16-bit 3D Voronoi tufts (`tutamKod`)** | 8-corner (`2×2×2`) jittered anisotropic 3D Voronoi (`UZAMA=0.5`, `D=1.6–3.0 mm`), `2 B/strand` (`u16`), scalp-only in Nobody (`tur==0u`) | None | Generalize to `stdlib/groom/tuft.wgsl` + offline baker helper for **both scalp AND beard/brow** clumps (`D`, `UZAMA`, `tip_gather` params) |
| **Root-to-skin coupling (`kok`/`tau`)** | `512²` `tau` (optical depth + avg albedo) + `1024²` `kok` (follicle mouth, dermal cold shadow, lash band, scalp desaturation) | None wired to `tile.wgsl` | `stdlib/groom/root_maps.wgsl` + offline/startup bake + `kilIsik`/`kilOrtam` hook inside OpenPBR skin shader with strain dilution (`1/J`) |
| **Tile slot-guard (`tuy`) & joint dedup** | `K=3` lock-free `atomicMax` with `tuy` flag bit preventing vellus from evicting dark hair in slots `i >= 1`; `ti == oncekiTel` additive joint sum | **`K=8` exact SoA sort + associative linear-gradient tail + Pass-B 8-bin histogram** (`5.0 KiB` shmem) — strictly beats Nobody's `K=3` | Keep `K=8`! Add **1-bit `TUY_FLAG`** in `Hit.id` (slot-guard for `i >= 1`) + **same-strand joint dedup** (`strand_id` compare) inside `tile_raster` |

---

## 1. Live `24k` GPU Silhouette-Culled Facial Peach-Fuzz Vellus (`ayvaUret`)

### 1.1 Exact Strand Counts, Budgets & Regional Exclusions

- **Persistent hair reference (Nobody age 58):** `197,162` strands total (`TUR` 0–5: scalp, beard/moustache/stubble, `1,957` active brows, `93/95` upper lashes, `41/37` lower lashes, `3` visible / `110` candidate ear-canal hairs).
- **Hard cap on live vellus strands:** **`AYVA_SON = 24,000`** dynamic strands per frame (`kil.wgsl:37`, `kil.ts:23`).
- **Primitive topology:** **3 vertices / 2 segments per strand** (`<= 72,000` points, **`<= 48,000` segments** max).
- **Per-triangle emission cap:** **`min(u32(E + rast(i * 13u + 5u)), 12u)`** (`kil.wgsl:236`) so a single huge cheek/neck triangle cannot starve the budget.
- **Explicit anatomical exclusions (`kok.ts:33`, `kil.wgsl:237`):**
  - **Hard-excluded in `ayvaTablo` (zero vellus emitted):** `'dudak'` (vermilion lip), `'kapakici'` (inner lid), `'agizici'` (inner mouth), `'burunici'` (inside nostril — **zero nostril hairs in Nobody!**), `'kapak'` (eyelid), and any triangle with mean scalp mask `s > 0.9`.
  - **Upper lip / cheeks / jaw / ears (Nobody `yon.ts:AYVA`):**
    - Forehead / temples / sideburn front: `260–440 /cm²`, length `0.7–3.4 mm` (`3.4 mm` ahead of sideburns/temples).
    - **Cheeks & jaw (`|x|=30..70, y=-45..+4`):** `300–420 /cm²`, length `0.6–2.0 mm` (peaking at `2.0 mm` on lower lateral jaw/cheek rim).
    - **Upper lip / chin (`|x|=0..30, y=-42..-8`):** `340–420 /cm²`, length `0.6–1.1 mm` *(note: in Nobody, youth mask `bur` at `kil.wgsl:237` suppresses nose+upper-lip vellus for ages 8/24; adult `gy == 0` keeps upper-lip peach-fuzz active at `1.0`!)*.
    - **Ear rims (`B[a] === KUL`, `kok.ts:34`):** forced to **`460 /cm²`**, length **`max(len, 2.0 mm)`** (`0.78×` length, `0.66×` radius, wider azimuth spread `1.5 rad`, `0.42×` flashlight attenuation `go[3]` so back-rim ears glow softly instead of reading like white needles!).
    - **Nape / back of neck:** `330–430 /cm²`, length `1.7–2.3 mm` (continuous silhouette fringe).

> **Loft Generalization:** Do **not** hardcode Nobody's `yon.ts:AYVA` coordinate table in `stdlib/`. Supply the per-triangle `ayvaT` `u32` buffer from any character's region masks & tangent flow field (human, elf, child, creature), with optional parameter `lip_nose_suppress: f32` replacing the hardcoded `gy` age check.

### 1.2 Per-Triangle Packed Table (`ayvaTablo`, `4 B/tri`)

Precomputed once on CPU (or startup compute pass) from resting mesh (`kok.ts:32–36`). For triangle `(a, b, d)` with edges `e1 = P[b] - P[a]`, `e2 = P[d] - P[a]`, desired tangent flow vector `c`:

```text
Gram solve in edge basis (e1, e2):
  q = dot(e1, e1),  r = dot(e1, e2),  w = dot(e2, e2)
  x = dot(c, e1),   z = dot(c, e2)
  u = w*x - r*z,    v = q*z - r*x
  m = max(|u|, |v|, 1e-12)

u32 bit layout (4 bytes per triangle):
  bits [ 7: 0] = snorm8(u / m)                         // flow coeff along e1
  bits [15: 8] = snorm8(v / m)                         // flow coeff along e2
  bits [23:16] = unorm8(density_per_cm2 * (1 - s) / 500.0)  // max 500 /cm²; >0.9 flags ear
  bits [31:24] = unorm8(length_mm / 3.0)               // max 3.0 mm base (x1.8 long phase = 5.4 mm)
```

*(Note for Loft: reserve an explicit 1-bit `is_ear_rim` flag in a separate param or quantize density to 7 bits if you want exact ear-rim behavior without overloading `s.z > 0.9` at `> 450/cm²`!)*

### 1.3 Exact Silhouette-Cull, LOD Fade & Area-Conserving Thinning Formulas

Given pixel footprint **`fp_mm`** (`K.mm`, world mm per pixel at camera distance), globe/head eye vector `V_tri = normalize(cam_pos - p0)`, and triangle normal `N0 = normalize(n_a + n_b + n_c)`:

```wgsl
// Log-space ramp helper (kil.wgsl:159): 1 when mm <= a, 0 when mm >= b
fn gecis(mm: f32, a: f32, b: f32) -> f32 {
    return 1.0 - smoothstep(log(a), log(b), log(max(mm, 1e-4)));
}

// 1. Cheap early vertex-normal silhouette gate (far/portrait distance)
//    Drops all front-facing interior triangles before computing cross products or projection!
if (fp_mm > 0.11 && abs(dot(n3(ia), V_tri) - 0.05) > 0.4) { return; }

// 2. Smooth distance x grazing fade (kil.wgsl:234-235)
let nv    = dot(N0, V_tri);
let yakin = gecis(fp_mm, 0.05, 0.11);                                 // macro: full face fuzz
let kenar = (1.0 - smoothstep(0.07, 0.095, nv)) * gecis(fp_mm, 0.12, 0.20); // portrait: silhouette rim ONLY
let pay0  = max(yakin, kenar);
if (nv < -0.05 || pay0 <= 0.0) { return; }

// 3. Screen-space frustum guard with 60 px margin (covers max 5.4 mm strand)
let q0 = project_px(p0);
if (q0.x < -60.0 || q0.y < -60.0 || q0.x > viewport.x + 60.0 || q0.y > viewport.y + 60.0) { return; }
```

**Expected raw count & anti-popping budget throttle (`kil.wgsl:236, 161`):**

```wgsl
// Area in cm² = 0.5 * |e1 × e2| * 1e4  (positions in meters)
let E_raw = 0.5 * length(cross(e1, e2)) * 1e4 * (s.z * 500.0);

// Deterministic density throttle prevents AYVA_SON overflow frame-to-frame flicker:
let azal = max(mix(0.16, 1.0, gecis(fp_mm, 0.024, 0.075)),
               0.5 * smoothstep(0.10, 0.15, fp_mm));

let n_emit = min(u32(E_raw + hash01(tri_id * 13u + 5u)), 12u);

// Energy-conserving thinning factor (surviving hairs thicken smoothly to keep mean coverage constant):
fn seyrelt(ro: f32, f: f32) -> f32 {
    let v = clamp((1.0 / f - 1.0) / 0.6, 0.0, 1.0);
    return (1.0 - smoothstep(1.0, 1.6, ro / f))
         / (f * (1.0 + 0.6 * (v - v * v * v + 0.5 * v * v * v * v)));
}
```

### 1.4 Exact 3-Point Curved Vellus Geometry & Radii (`kil.wgsl:238–242`)

For surviving hair `j` on triangle `i` with seed `t = i * 97u + j * 11u` and `r(k) = rast(t + k)`:

- **Uniform barycentric root** (folded triangle trick): `a = r(0), b = r(1); if (a + b > 1) { a = 1 - a; b = 1 - b; }` → `P0 = p0 + a*e1 + b*e2`, `N = normalize((1-a-b)*na + a*nb + b*nc)`.
- **Flow tangent & azimuth jitter:** `h0 = normalize(y.x*e1 + y.y*e2 - dot(..., N0)*N0)`, `h1 = normalize(h0 - dot(h0, N)*N)`, `az = (r(2) + r(3) - 1.0) * select(0.8, 1.5, is_ear)` (triangular distribution), `h = cos(az)*h1 + sin(az)*cross(N, h1)`.
- **Length (m) with biological growth phases:**
  - `phase_mul = select(select(1.0, 0.35, r(5) < 0.45), 1.8, r(5) > 0.94)` (45% short resting, 49% normal, 6% long catch-light outliers).
  - `L = (s.w * 3e-3) * (0.55 + 0.90 * r(4)) * phase_mul * select(1.0, 0.78, is_ear)`.
- **Elevation angle (rad) from skin tangent:** `te = select(0.35 + 0.35*r(6), 0.18 + 0.62*r(6), is_ear)` (`20°–40°` face; `10°–46°` ear).
- **Physical radius (m):** **`r0 = 0.5e-6 * (12.0 + 11.0 * r(7))`** → **`6.0–11.5 µm`** (`12–23 µm` diameter), scaled by `0.66×` on ears (`4.0–7.6 µm`).
- **Curvature & 3-point parabola (`k = 0, 1, 2`, `c = L * k * 0.5`):**
  - `T0 = cos(te)*h + sin(te)*N`
  - `U = normalize(-sin(te)*h + cos(te)*N + (r(8) - 0.5)*cross(N, h)) * -(60.0 + 240.0*r(9))` (`m⁻¹`, gently drooping back toward skin)
  - `P(k) = P0 + c*T0 + 0.5*c*c*U`, `T(k) = normalize(T0 + c*U)`
  - **Tapered projected radius:** `r_px(k) = r0 * (1.0 - 0.45 * f32(k)) * pk * focal_px / e.z` (note: `r_px` goes `1.0 → 0.55 → 0.10` from root to tip!).

### 1.5 Studio Rim-Light Shading & Analytic Fallback Coupling

Vellus hair is nearly colorless keratin catching **strong forward/grazing TT + R scattering** from studio rim lamps:
- **Nobody `telIsik` call (`kil.wgsl:241`):**
  - `sa = vec3f(0.01, 0.015, 0.025)` (ultra-low absorption — warm pale ivory/blond transmission)
  - `ak = 0.0`, `nL = 0.08` (very low optical density / sparse single-scattering regime), `H = 0.4` mm, `h = -2.0` (azimuthal LUT average via `64×32×32` `Np` table)
  - Youth tint option (parameterized in Loft as `vellus_tint`): `vec3f(1.38, 1.20, 0.93)` (warm honey/peach).
- **Anti-dark-ear-crease safety clamp (`kil.wgsl:356`):**
  - In shadowed ear/jaw folds, transparent peach-fuzz cannot darken skin behind it: `col = max(col, 0.85 * skin_rgb)` (or flag-gated via `TUY_FLAG` inside `tile_raster` / post-resolve!).
- **Seamless analytic-vellus cross-fade (`02_renderer_antiwax_lighting_and_cells.md:254-255`):**
  - When `fp_mm >= 0.20 mm` (full-body / wide shot), `ayvaUret` emits **zero** strands; OpenPBR sheen / analytic `tuyIsik` takes over using Henyey–Greenstein `g = 0.4`, grazing path bound `v = sqrt(nv² + 0.03)` (prevents chalky white outline), suppressed `75%` on oily zones and `80%` on wet skin.
  - Between `fp_mm = 0.12..0.20 mm`, `kenar` smoothly hands silhouette energy off to the analytic sheen with zero pop.

### 1.6 Loft `stdlib/groom/` Pass Design & `<= 0.40 ms` M4 Budget

**Critical Loft Compatibility Rules:**
1. **`0 LOC` in `crates/`** — pure `.wgsl` + `.loft` in `stdlib/groom/`.
2. **NO `SHADER_FLOAT16_IN_FLOAT32`:** Use `fiber::pack_half2` / `fiber::unpack_half2` from [`stdlib/groom/curve.wgsl:71-84`](file:///Users/nicholasbardy/git/loft/stdlib/groom/curve.wgsl#L71-L84) instead of Nobody's `pack2x16float` / `unpack2x16float`.
3. **Fits inside existing `tile.wgsl` buffer:** `24,000 × 2 segs = 48,000` segments = **`10.2%`** of `MAX_SCREEN_SEGS = 472,000u` (leaving `424,000` segs for scalp/beard/brows/lashes).
4. **Packed `TileSeg` (`3 × vec4f = 48 B`) emitted by `vellus_emit`:**
   - `w0 = (a.x, a.y, a.z, a.w)` (`a.w = r_px` at vertex `k`)
   - `w1 = (b.x, b.y, b.z, b.w)` (`b.w = r_px` at vertex `k+1`)
   - `w2 = bitcast<vec4f>(vec4u(pack_half2(c0.rg), pack_half2(vec2f(c0.b, c1.r)), pack_half2(c1.gb), seg_id | TUY_FLAG))`
   - Reserve **`bit 31` (`0x80000000u`)** of `w2.w` as `TUY_FLAG` (vellus/peach-fuzz marker), and encode `(strand_id = (i * 12 + j) & 0x7ffffffeu)` in bits `[30:1]` + segment parity `k` in bit `0` (so `id >> 1` gives exact same-strand identity for joint deduplication!).
5. **Schedule wiring in `stdlib/groom/tile.loft`:**
   - Inside `project(depth_tex)`, dispatch `vellus::vellus_emit` (`@workgroup_size(64)`, `ceil(num_face_tris / 64)`) *after* `clear_bins` and *before* `bin_count`.
   - It appends directly to `ScreenSegs` via `atomicAdd(&BinMeta[0], 2u)` (clamped `< MAX_SCREEN_SEGS`!) and increments a separate vellus counter `BinMeta[6]` clamped `< 48000u`.
   - `bin_count` → `tile_scan` → `bin_scatter` → `tile_raster` (`K=8`) → `tile_replay` automatically consume the vellus segments with **zero extra render passes**.

**M4 GPU Time Budget Estimate (`1024×1024`, ~70k L1 face tris, ~10% silhouette-surviving = ~7k tris):**

| Stage | Work | Est. M4 Time | Notes |
| --- | --- | ---: | --- |
| `vellus_emit` early-cull | 70k tris × (1 `u32` load + 1 `dot(N,V)`) | `~0.03 ms` | ~90% exit before cross-product at portrait distance |
| `vellus_emit` emit + shade | `<= 24k` strands (48k segs), 3 LUT reads + `atomicAdd` | `~0.14–0.19 ms` | Precomputed `64×32×32` `Np` LUT + 3 studio lights |
| Incremental `bin_count` + `bin_scatter` | +48k tiny 2–6 px segments | `~0.05 ms` | Exact line-to-tile box test skips corner tiles |
| Incremental `tile_raster` (`K=8`) | Silhouette ring tiles only (~8–12% of screen) | `~0.08–0.12 ms` | Most interior tiles untouched; empty tiles exit pre-barrier |
| **Total incremental vellus cost on M4** | **`24k` live strands, `<= 48k` segs** | **`~0.30–0.39 ms`** | **Meets `<= 0.40 ms` target** (0.00 ms when `fp_mm >= 0.20`) |

> **Macro-shot safeguard (`fp_mm < 0.08 mm`):** `azal` drops density toward `0.16×` at extreme close-up (`fp_mm = 0.024 mm`) while `seyrelt` thickens surviving fuzz slightly so `AYVA_SON = 24,000` is never exceeded and the M4 budget holds across *all* camera distances.

---

## 2. `16-bit` 3D Voronoi `tutamKod` Clumping, `kok`/`tau` Root Maps & `tuy` Slot-Guard

### 2.1 Exact 16-Bit 3D Anisotropic Voronoi Encoding (`tutam.ts:12–30`)

Evaluated **once at rest** (immutable across skin deformation & expressions — zero sliding!). Packed into **2 bytes per strand** (upper 16 bits of strand header word `q.sira >> 16u` in Nobody):

```text
Bit 15     [15]    = 1 (0x8000) -> Voronoi tuft mode (0 = legacy sparse-comma override, skip in Loft)
Bits 14:12 [14:12] = w ∈ [0..7] -> round(7.0 * pay)  (regional blend weight 0.0..1.0)
Bits 11: 8 [11: 8] = e ∈ [0..15]-> round(15.0 * sqrt(max(F1, 0) / max(F2, 1e-6)))  // edge proximity 0=center, 1=seam
Bits  7: 4 [ 7: 4] = d ∈ [0..15]-> round(7.5 + 7.5 * clamp(dv / 1.6, -1.0, 1.0))   // signed lateral offset ±1.6 mm
Bits  3: 0 [ 3: 0] = zar ∈ [0..15] -> 4-bit deterministic per-tuft seed
```

**Exact 8-corner (`2×2×2`) jittered anisotropic Voronoi kernel (note: 8 corners, NOT 27!):**

```wgsl
const GORUNEN: f32 = 0.65;  // sample at 65% of surface-projected strand length
const UZAMA:   f32 = 0.50;  // elongation along growth axis h (subtracts 0.5 * (m·h)²)
// Default spacing D (mm): TUTAMARA = [1.6, 3.0] mm (fine short hair 1.6 mm, coarser aged locks 3.0 mm)

fn tutam_kod(p0_mm: vec3f, h: vec3f, n: vec3f, lt_mm: f32, D_mm: f32, pay: f32) -> u32 {
    let w = u32(round(7.0 * saturate(pay)));
    if (w == 0u) { return 0u; }
    let p = p0_mm + GORUNEN * lt_mm * h;
    let c = cross(n, h);
    let i0 = vec3i(floor(p / D_mm - 0.5));
    var f1 = 1e9; var f2 = 1e9; var dv = 0.0; var zar = 0u;
    for (var k = 0; k < 8; k++) {
        let g = i0 + vec3i(k & 1, (k >> 1) & 1, k >> 2);
        let b = bitcast<vec3u>(g + 512);
        var z = (b.x * 73856093u) ^ (b.y * 19349663u) ^ (b.z * 83492791u);
        z = (z ^ (z >> 13u)) * 1274126177u;
        z ^= z >> 16u;
        let jitter = 0.15 + (0.7 / 1023.0) * vec3f(vec3u(z, z >> 10u, z >> 20u) & vec3u(1023u));
        let m = (vec3f(g) + jitter) * D_mm - p;
        let u = dot(m, h);
        let l = dot(m, m) - UZAMA * u * u;   // anisotropic squared distance
        if (l < f1) {
            f2 = f1; f1 = l;
            dv = dot(m, c);                  // signed lateral distance to clump axis (mm)
            zar = (((z >> 5u) * 40503u) >> 8u) & 15u;
        } else if (l < f2) {
            f2 = l;
        }
    }
    let edge = u32(round(15.0 * sqrt(max(f1, 0.0) / max(f2, 1e-6))));
    let lat  = u32(round(7.5 + 7.5 * clamp(dv / 1.6, -1.0, 1.0)));
    return 0x8000u | (w << 12u) | (edge << 8u) | (lat << 4u) | zar;
}
```

**Runtime geometric tip-gather + lock shading (`kil.wgsl:87, 199`):**
1. **Tip gather along clump axis** (zero extra mesh ribbons!):
   ```wgsl
   let lat_mm = f32((code >> 4u) & 15u) / 7.5 - 1.0; // [-1, +1] -> ±1.6 mm
   h = normalize(h + tw * gather * 1.6 * lat_mm / max(len_mm * cos(elev), 1.0) * cross(N, h));
   ```
2. **Per-lock contrast, dark crease & root-to-tip gradient (`tutamli`):**
   ```wgsl
   // A = (gain, tuft_var, strand_var, edge_dark), B = (root_floor, exp_pow, root_start, tip_gather)
   // Generic Loft presets (replace Nobody's age-hacked TUT58/TUT90/ARKA90):
   //   short_scalp: A=(2.4, 0.65, 0.10, 0.60), B=(0.07, 0.70, 0.10, 0.50), warm_root=(1.05, 1.00, 0.94)
   //   soft_waves:  A=(2.1, 0.45, 0.90, 0.28), B=(0.35, 1.10, 0.10, 0.80), warm_root=(1.18, 0.97, 0.82)
   //   beard_clump: A=(1.6, 0.40, 0.55, 0.42), B=(0.25, 0.85, 0.08, 0.65), warm_root=(1.08, 0.96, 0.88)
   fn tutam_shade(code: u32, t: f32, seed: u32, A: vec4f, B: vec4f, warm_root: vec3f) -> vec3f {
       let tuft_r = 2.0 * f32(code & 15u) / 15.0 - 1.0;
       let edge_r = f32((code >> 8u) & 15u) / 15.0;
       let f = (1.0 + A.y * tuft_r)
             * (1.0 + A.z * (1.2 * hash01(seed + 12u) - 0.6))
             * (1.0 - A.w * smoothstep(0.35, 1.0, edge_r))
             * mix(B.x, 1.0, pow(saturate((t - B.z) / (1.0 - B.z)), B.y));
       return A.x * f * mix(warm_root, vec3f(1.0), smoothstep(0.0, 0.8, f));
   }
   ```
3. **Soft highlight shoulder (`TUTAVAN = vec2f(0.24, 0.16)`):** prevents single clump tips aimed at the key lamp from blowing out to white speckles (`s + y*(1 - exp(-(q - s)/y))`).
4. **Generalizing to Beard/Stubble (`tur == 1u`):** Nobody restricts `ust16` to `tur == 0u` (`kil.wgsl:196`). In Loft, enable `tutam_kod` for **beard, moustache, and brows** as well by passing per-groom `(D_mm, UZAMA, gather)`: e.g. beard `D = 2.4 mm`, `UZAMA = 0.65`, `gather = 0.45`; brow `D = 1.8 mm`, `UZAMA = 0.70`, `gather = 0.35`.

> **Reject from Nobody (`[1-ACTOR HACK]`):** Do **not** port `ONSAC` bit-15=0 sparse frontal comma overrides, `ARKA90`, `ISIK90A`, `KIRTEL`, `SAG58`, `ARA66`, or `TUT58`/`TUT90` portrait-azimuth overrides into `stdlib/groom/`.

### 2.2 `kok` (`1024²`) & `tau` (`512²`) Root Scalp-Darkening Coupling (`deri.ts:6–38`)

Two UV-space maps baked once from the groom strand set (and blurred with a separable 2-pass triangle filter `yay(r)` — radius `r=2` ≈ `2.5 mm` for `tau`, `r=1` for crisp follicle pores, `r=2` for dermal beard shadow/lash band):

| Texture | Res | Channel | Formula / Meaning |
| --- | :---: | --- | --- |
| **`tau`** | `512×512` `rgba8unorm` | `R` | `sat(tau_raw / 1.5)` — scalp optical depth, `w = L * 2r * coverage_weight / (4 * mm²_per_texel)` |
| | | `G` | `avg_forward_albedo` (`0.10` dark hair, `0.42` grey/white hair; default `0.60` where `tau==0`) |
| **`kok`** | `1024×1024` `rgba8unorm` | `RGB` | Multiplicative skin albedo factor combining: **(a)** follicle-mouth pit `p` (`π r² × 8 / texel_mm²`, `1.3×` beard, `0.5×` brow, `7/tx` white beard pit), **(b)** cold dermal root scatter `p2` (`w/4` beard, `w/24` brow), **(c)** upper-lash soft brown band `kp` (`1.1 / texel_mm²`, `r=2` blur ~`3 mm` fading over `4 mm`), and **(d)** **scalp desaturation** (`sd`: shifts pink scalp `a*≈20` toward grey-brown `a*≈4–6` via `(1 - 0.28·sd, 1 - 0.23·sd, 1 - 0.34·sd)`) so gaps between hairs never glow pink! |
| | | `A` | Subtle post-shave/follicle redness `kiz` (`0.35 / tx` on 15% of beard roots) |

**Runtime skin-shader equations (`deri.ts:6-8`, `07_catalog` §7 `ten.wgsl`):**

```wgsl
// Direct irradiance attenuation through scalp canopy (specular gets sqrt(kil_direct)):
fn kil_direct(tau_rg: vec2f, ndotl: f32) -> f32 {
    let t = 1.5 * tau_rg.x;
    let e = exp(-t / max(ndotl, 0.15));
    return e + (1.0 - e) * tau_rg.y;
}
// Ambient/GI attenuation (2 * E3(τ) ≈ exp(-1.55 * 0.785 * τ)):
fn kil_ambient(tau_rg: vec2f) -> f32 {
    let k = exp(-1.55 * 0.785 * 1.5 * tau_rg.x);
    return k + (1.0 - k) * tau_rg.y;
}
// Expression stretch dilution (skin Jacobian J ∈ [1, 4]):
//   tau_eff = tau_rg.x / J;  root_eff = pow(kok.rgb, vec3f(1.0 / J));
// Per-pixel dynamic shadow + follicle-mouth composite from hair tile pass (kil.wgsl:358):
//   skin.rgb *= (1.0 - 0.75 * (1.0 - exp(-shadow_od))) * exp(-min(root_od, 1.6) * vec3f(1.0, 0.95, 0.88));
```

### 2.3 `tuy` Tile Slot-Guard & Same-Strand Joint Dedup Inside Loft's `K=8` `tile.wgsl`

Nobody's `K=3` atomic sorter (`kil.wgsl:297-298`) introduces a **critical anti-halo guard** that prevents bright backlit vellus strands from evicting dark solid hair behind them:

```wgsl
// Nobody K=3 (reference only — DO NOT downgrade Loft from K=8 to K=3!):
let ters = ~((dz << ab) | select(0u, 1u << kb, tuy && ab > kb) | kid);
// Inside insertion loop i = 0..2:
if (ab > kb && ((~v >> kb) & 1u) == 1u) { break; }  // vellus cannot push out solid hair in i >= 1
```

**Exact Port into Loft's Superior `K=8` Sorter ([`stdlib/groom/tile.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/groom/tile.wgsl#L202-L386)):**
1. **Reserve `const TUY_FLAG: u32 = 0x80000000u;`** in `Hit.id` (zero extra memory — `tile.wgsl` SoA cache stays **`5.0 KiB`**!).
2. **Slot-guard on insertion (`tile.wgsl:358–377`):**
   - Allow a `TUY_FLAG` vellus hit into slot **`f0`** (true front-most rim fuzz right in front of skin or hair) **and** allow it to accumulate into the tail if occluded behind solid hair — **OR** better yet for `K=8`:
     - If `(hit.id & TUY_FLAG) != 0u` and **slot `f0` is already occupied by a `TUY_FLAG` hit** OR the hit would only enter slots `f1..f7` (evicting a solid hair strand), **do NOT evict solid hair `f1..f7` into the tail**! Instead, clamp vellus contribution in `f0` to `col = max(col, 0.85 * skin_rgb)` and fold surplus vellus into a tiny additive backlit-rim accumulator `c_vellus` (or drop from `f1..f7` replacement and preserve exact dark-hair ordering behind it).
   - Effect: **zero white-dot silhouette halos** along the temple/cheek/ear hairline while retaining full `K=8` exact depth sorting for solid hair!
3. **Same-strand segment-joint deduplication (`kil.wgsl:356`):**
   - Strip `TUY_FLAG` and parity bit (`strand_id = (hit.id & 0x7fffffffu) >> 1u`).
   - During the `f0..f7` front-to-back composite loop (`tile.wgsl:392–400`), if `strand_id == prev_strand_id`, **merge alphas additively instead of multiplicatively** so curved hair segment joints never double-darken:
     ```wgsl
     if (sid == prev_sid && sid != 0x3fffffffu) {
         let a2 = min(a_prev + c.a, 1.0);
         let t0 = t_k / max(1.0 - a_prev, 1e-4);
         c_front += t0 * ((a2 - a_prev) * c.rgb);
         t_k = t0 * (1.0 - a2);
         a_prev = a2;
     } else {
         c_front += t_k * c.a * c.rgb;
         t_k *= 1.0 - c.a;
         prev_sid = sid;
         a_prev = c.a;
     }
     ```
4. **Coverage comparison:** Nobody uses exact trapezoidal pixel-box coverage (`kapsama.ts: kaplama(d, r, y)`), whereas Loft `tile.wgsl` uses `coverage_gauss` + `longitudinal_gauss` (`SIGMA_PX = 0.56`). Keep Loft's `curve.wgsl` Gaussian CDF by default (zero joint pinholes) and optionally expose `kapsama` as a sharp macro-distance toggle (`fp_mm < 0.08 mm`).

---

## 3. Classification & Next Implementation Steps (Wave 2 Handoff)

| Item | Tag | Target File (`0 LOC` in `crates/`) |
| --- | --- | --- |
| `ayvaTablo` + `ayvaUret` silhouette-culled 24k vellus + `seyrelt` | **`[GENERALIZABLE -> Loft stdlib]`** | `stdlib/groom/vellus.wgsl` (wired into `stdlib/groom/tile.loft`) |
| `tutamKod` 8-corner 16-bit 3D Voronoi clumping (scalp + beard + brow) | **`[GENERALIZABLE -> Loft stdlib]`** | `stdlib/groom/tuft.wgsl` + offline baker helper |
| `TUY_FLAG` slot-guard + `strand_id` joint dedup in `K=8` sorter | **`[GENERALIZABLE -> Loft stdlib]`** | [`stdlib/groom/tile.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/groom/tile.wgsl) |
| `kok`/`tau` root maps + `kil_direct`/`kil_ambient` + `1/J` stretch dilution | **`[ADAPT -> hybrid with GNM/Loft]`** | `stdlib/groom/root_maps.wgsl` + OpenPBR skin consumer |
| `kapsama` exact trapezoidal pixel-box coverage | **`[GENERALIZABLE -> Loft stdlib]`** | Optional macro mode in [`stdlib/groom/curve.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/groom/curve.wgsl) |
| `yon.ts:AYVA` coords, `ONSAC`, `TUT58`/`TUT90`/`ARKA90`, `KULAKKIL` | **`[1-ACTOR HACK -> reject]`** | Never port into `stdlib/` |
