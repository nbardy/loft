# Helium-27 — `64³` M5 Carbonate Solid Volume Packing & Exact Analytic Trilinear Gradient

**Target module:** `stdlib/materials/karst_solid_bake.wgsl` (wrapping [`stdlib/materials/karst.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/karst.wgsl) + [`stdlib/noise/bcc_field.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/noise/bcc_field.wgsl) + Ravine M5 equations from [`docs/ravine/materials.md`](file:///Users/nicholasbardy/git/loft/docs/ravine/materials.md#L121-L148))  
**Constraints:** `0 B` shmem · `100% det: true` · `0 LOC` in `crates/` · `~2.29 MiB` packed `vec2u` pyramid (or `2.31 MiB` `rgba16f` 2D-tiled fallback) · **`< 0.25 ms` per frame** at `1280×720` · **zero finite-diff marching**.

---

## 1. Memory Layout Decision: Exact `2.2857 MiB` Packed `vec2u` Pyramid vs `rgba16f` 2D-Tiled

Full 7-level `64³` 3D mip pyramid ($L = 6$, dims `64, 32, 16, 8, 4, 2, 1`):

$$V_{\text{pyr}} = \sum_{m=0}^{6} (2^{6-m})^3 = \frac{8^7 - 1}{7} = 262{,}144 + 32{,}768 + 4{,}096 + 512 + 64 + 8 + 1 = \mathbf{299{,}593\text{ voxels}}$$

| Layout | Backing Resource in Loft (`0 LOC` in `crates/`) | Exact Size | Channels / Voxel | `R` (Height) Quant. Step | Cross-Slice Bleed | Analytic Trilinear Grad |
|---|---|---|---|---|---|---|
| **A. Packed `vec2u` table (Recommended)** | `table(KarstSolid, row: KarstVoxel, capacity: 299593)` (`w0: u, w1: u`) | **`2,396,744 B` (`2.2857 MiB`)** | **7** (`R, G, B, I, D, ochre, lost`) | **`unorm12`** (`4.15e-4` over `[-0.50, 1.20]`) | **None** (exact `& M_m` wrap) | **8 loads = 64 B** (1 mip) |
| **B. `rgba16f` 2D-tiled pyramid (Fallback)** | `target KarstVol: rgba16f 512x592` (`STORAGE_BINDING` supported in [`storage.rs:123`](file:///Users/nicholasbardy/git/loft/crates/loft-runner/src/storage.rs#L123)) | **`2,424,832 B` (`2.3125 MiB`, 1.17% pad)** | **4** (`R, G, B, I` only) | `f16` (`~4.88e-4` near `0.5`) | **Breaks `textureSampleLevel` / `textureGather`** at slice borders (`63→0`); requires `textureLoad` | **8 `textureLoad`s = 64 B** (1 mip) |
| C. `rgba16f` 2D-tiled level-0 only | `target KarstVol: rgba16f 512x512` (`8×8` slices of `64×64`) | `2,097,152 B` (`2.0000 MiB`) | 4 (`R, G, B, I`) | `f16` | Same border hazard | No mips → shimmer on `cam0`/`cam2` cliffs |

**Why Option A (`vec2u` storage table) strictly wins:**
1. **No hardware-filter advantage lost:** On a borderless 2D-tiled `rgba16f` atlas, `textureSampleLevel` and `textureGather` both bleed across adjacent Z-slice edges (`x = 63` reads `x = 0` of slice `z+1`). Avoiding seams already forces integer-wrapped `textureLoad`, so `table<vec2u>` matches its exact 8-fetch bandwidth while remaining **100% bit-identical** across Metal/Vulkan/DX12.
2. **Eliminates `unorm8` specular stair-stepping:** At `cam1` relief amplitude $A = 55\text{ mm}$ and voxel pitch $h_0 = 8\text{ mm}$ ($A/h_0 = 6.875$), `unorm8` ($\Delta_q = 1/255$) causes RMS slope noise $\frac{\Delta_q}{\sqrt{6}} \cdot \frac{A}{h_0} \approx 0.011\text{ rad}$ ($0.63^\circ$, worst-case **`±1.55°`**) — visible banding in wet raking highlights. `unorm12` cuts that **9.5×** to **`0.066°` RMS (`±0.16°` worst-case)** with zero extra bytes.
3. **Carries 3 extra carbonate channels for free:** Dissolution propensity `D`, iron/ochre stain `ochre`, and exact Haar-tracked sub-voxel slope variance `lost_0` all fit inside the same `8 B/voxel` (`2.2857 MiB`).

### 1.1 Exact `vec2u` Bit-Packing (64 bits/voxel)

```text
w0 (32 bits): [ 31..22: B (10b) | 21..12: G (10b) | 11..0: R_norm (12b) ]
w1 (32 bits): [ 31..26: lost_q (6b) | 25..18: ochre (8b) | 17..10: D (8b) | 9..0: I (10b) ]
```

| Field | Bits | Domain → Stored `[0..max]` | Linear Decode | Physical Meaning |
|---|---|---|---|---|
| `R_norm` | 12 | `R ∈ [-0.50, 1.20]` → `[0, 4095]` | `R = f32(b) * (1.70 / 4095.0) - 0.50` | Coupled M5 relief height (fabric − joint − cement·D − pore + 0.159·I) |
| `G` | 10 | `[0, 1]` → `[0, 1023]` | `f32(b) * (1.0 / 1023.0)` | Cavity visibility / micro-AO (`1 − 0.79·pore − 0.64·joint − 0.39·cement·D`) |
| `B` | 10 | `[0, 1]` → `[0, 1023]` | `f32(b) * (1.0 / 1023.0)` | Mineral grain / tonal fabric |
| `I` | 10 | `[0, 1]` → `[0, 1023]` | `f32(b) * (1.0 / 1023.0)` | Pale inclusion (`0.56·quartz + 0.59·fill`; calcite/quartz veins) |
| `D` | 8 | `[0, 1]` → `[0, 255]` | `f32(b) * (1.0 / 255.0)` | Dissolution propensity / porosity (drives wetting & moss habitat) |
| `ochre` | 8 | `[0, 1]` → `[0, 255]` | `f32(b) * (1.0 / 255.0)` | Iron / rust / joint-edge stain (`karst.wgsl:257-258`) |
| `lost_q` | 6 | `sqrt(lost_0) ∈ [0, 1.5]` → `[0, 63]` | `s = f32(b) * (1.5 / 63.0); lost_0 = s * s` | Base-voxel-normalized unresolved slope variance trace (for `km_rough`) |

**Zero-ambiguity open-joint ↔ filled-vein decoding:** `(I, G, D)` uniquely separate all three carbonate states without extra bits:
- High `I` + high `G` → **raised calcite/quartz vein** (`fill` / `quartz`)
- Low `I` + low `G` + low `D` → **open dark fracture** (`joint`)
- Low `I` + low `G` + high `D` → **dissolution pit** (`pore`)

### 1.2 Closed-Form 3D Pyramid Addressing

$$\text{offset}(m) = \frac{8^7 - 8^{7-m}}{7} = \frac{2{,}097{,}152 - (1 \ll (3(7-m)))}{7}, \qquad s_m = 6 - m, \qquad M_m = (1 \ll s_m) - 1$$

| Mip `m` | Dim $N_m$ | Shift $s_m$ | Mask $M_m$ | Voxel Count | Start `offset(m)` | End (excl.) |
|---:|---:|---:|---:|---:|---:|---:|
| 0 | `64³` | 6 | `63` | `262,144` | `0` | `262,144` |
| 1 | `32³` | 5 | `31` | `32,768` | `262,144` | `294,912` |
| 2 | `16³` | 4 | `15` | `4,096` | `294,912` | `299,008` |
| 3 | `8³` | 3 | `7` | `512` | `299,008` | `299,520` |
| 4 | `4³` | 2 | `3` | `64` | `299,520` | `299,584` |
| 5 | `2³` | 1 | `1` | `8` | `299,584` | `299,592` |
| 6 | `1³` | 0 | `0` | `1` | `299,592` | **`299,593`** |

```wgsl
fn ks_offset(m: u32) -> u32 {
    return (2097152u - (1u << (3u * (7u - m)))) / 7u;
}
fn ks_idx(c: vec3u, m: u32) -> u32 {
    let s = 6u - m;
    return ks_offset(m) + c.x + (c.y << s) + (c.z << (2u * s));
}
```

> Consecutive `x` corners (`x0` and `x1`) are adjacent 8 B words in memory → optimal 16 B cache-line coalescing.

#### Fallback `rgba16f` `512×592` 2D-Tile Table (Option B)
- Mip 0 (`64³`): `8×8` slices of `64×64` at `(0..512, 0..512)`
- Mip 1 (`32³`): `16×2` slices of `32×32` at `(0..512, 512..576)`
- Mip 2 (`16³`): `16×1` slices of `16×16` at `(0..256, 576..592)`
- Mip 3 (`8³`): `8×1` slices of `8×8` at `(256..320, 576..584)`
- Mip 4 (`4³`): `4×1` slices of `4×4` at `(320..336, 576..580)`
- Mip 5 (`2³`): `2×1` slices of `2×2` at `(336..340, 576..578)`
- Mip 6 (`1³`): `1×1` slice at `(340, 576)`

---

## 2. Exact Periodic M5 + `karst.wgsl` Bake Equations (`0 B` shmem, `100% det: true`)

`karst.wgsl`'s `km_noise` and `bcc_noise` are aperiodic (infinite-domain). To bake a **seam-free periodic `64³` tile** while wrapping `karst.wgsl` cleanly:
- **Reuse directly** from `stdlib/materials/karst.wgsl`: `km_random` (deterministic integer mixer), `km_tangent`, `km_rough`, and `bcc_noise` (for the live `< 8 mm` micro-octave only!).
- **Periodic wrapping** (exact two's-complement-safe modulo for negative offsets):
  ```wgsl
  fn ks_wrap(i: vec3i, period: i32) -> vec3u {
      return vec3u(((i % period) + period) % period);
  }
  fn ks_hash3(cell: vec3u, seed: u32) -> vec3f {
      let k = cell.x * 0x8da6b343u + cell.y * 0xd8163841u + cell.z * 0xcb1ab31fu + seed;
      return km_random(vec4u(k, k + 0x9e3779b9u, k + 0x85ebca6bu, 0u)).xyz * 0.5 + 0.5;
  }
  ```
- **Periodic quintic $C^2$ vector noise `ks_vec_noise(p, period, seed)`:** uses `karst.wgsl`'s exact quintic fade `t = f*f*f*(10. + f*(6.*f - 15.))` instead of cubic smoothstep, preventing second-derivative creases in the warped Worley domain.

### 2.1 Nyquist-Safe Period Scaling (`128³` M5 → `64³` Solid)

On a `64³` grid, Nyquist is `32` cycles/tile. Ravine M5's raw `S = 69` aliases into Moiré on `64³` and `A = 31` sits right at Nyquist (`2.06` voxels/cell). We preserve exact M5 character with Nyquist-safe periods and pre-widened thresholds:

| Field | Ravine M5 (`128³`) | Our `64³` Bake | Voxels / Cell | Rationale |
|---|---:|---:|---:|---|
| `B` (broad warp/fabric) | `4` | **`4`** | `16.0` | Exact M5 match |
| `F` (mid warp, `+0.572` offset) | `21` | **`21`** | `3.05` | Well below Nyquist (`32`), exact M5 warp |
| `S` (fine vector noise) | `69` | **`29`** | `2.21` | Prevents aliasing; live `bcc_noise` supplies `32–250` cpm |
| `V` (3D Worley crystals/joints) | `9` | **`9`** | `7.11` | Exact M5 match; `fault` ramp widened `0.062 → 0.145` (`~1.03` vox) |
| `A` (3D Worley shards/pores) | `31` | **`23`** | `2.78` | Clean shard silhouette; `cement` ramp widened `0.279 → 0.340` |

### 2.2 Coupled Bake Kernel (`ks_bake_l0`, `64³` = `262,144` threads)

```wgsl
// p = (vec3f(id) + 0.5) / 64.0 in [0, 1)^3
let B = ks_vec_noise(p, 4, seed + 31u);
let F = ks_vec_noise(p + 0.572, 21, seed + 83u);
let S = ks_vec_noise(p, 29, seed + 193u);
// Centered warp (zero mean drift), exact M5 amplitudes:
let u = fract(p + 0.054 * (B - 0.5) + 0.012 * (F - 0.5) + 0.0038 * (S - 0.5));

// 27-neighbor periodic 3D Worley; sites in [0.135, 0.865]^3 guarantee 3x3x3 exactness.
let V = ks_worley3(u, 9, seed + 1071u);                      // (f1, f2-f1, attr_z, attr_w)
let A = ks_worley3(fract(u + 0.006 * (F.zyx - 0.5)), 23, seed + 641u);

// Exact M5 open-joint <-> filled-vein duality (area-attenuated 0.86 for widened fault ramp):
let fault  = 0.86 * (1.0 - smoothstep(0.004, 0.145, V.y));
let split  = fault * smoothstep(0.142, 0.790, V.w);
let fill   = split * smoothstep(0.438, 0.611, B.z);
let joint  = split - fill;
let cement = 1.0 - smoothstep(0.055, 0.340, A.y);
let D      = smoothstep(0.348, 0.620, 0.56 * B.y + 0.29 * F.y + 0.15 * S.y);
let pore   = (1.0 - smoothstep(0.140, 0.493, A.x)) * smoothstep(0.680, 0.931, A.w) * D;
let quartz = smoothstep(0.671, 0.923, A.z) * (1.0 - cement);

let ev     = km_random(vec4u(ks_idx(id, 0u) + seed + 569u)) * 0.5 + 0.5;
let fabric = 0.272 * B.x + 0.203 * V.z + 0.146 * F.x + 0.194 * A.z + 0.113 * S.z + 0.072 * ev.x;
let I      = 0.56 * quartz + 0.59 * fill;
let R      = fabric - 0.35 * joint - 0.12 * cement * D - 0.54 * pore + 0.159 * I;
let G      = saturate(1.0 - 0.79 * pore - 0.64 * joint - 0.39 * cement * D);
let B_ch   = saturate(0.374 * A.z + 0.219 * V.z + 0.165 * B.x + 0.161 * F.z + 0.081 * ev.y);
let A_ch   = saturate(I);

// karst.wgsl:257-258 iron/ochre stain hook:
let iron   = smoothstep(0.18, 0.73, 1.16 * (B.x - 0.5) - 1.58 * (F.x - 0.5) + 0.46 * (V.z - 0.5));
let ochre  = saturate(0.64 * iron + 0.54 * joint * (1.0 - D));

// Pack with R mapped linearly from [-0.50, 1.20] -> [0, 1], initial lost_0 = 0.
let vox = ks_pack((R + 0.50) / 1.70, G, B_ch, A_ch, D, ochre, 0.0);
```

**Preserved M5 duality invariant (before saturation):** flipping one unit of `joint` to `fill` shifts relief by $0.35 + 0.159 \times 0.59 = \mathbf{+0.44381}$ and cavity visibility `G` by $\mathbf{+0.64}$.

*Determinism:* zero atomics, zero workgroup shared memory, pure `u32` integer hashes and deterministic `floor`/`smoothstep`/`sqrt`. `100% det: true`.

---

## 3. 3D Haar-Variance Mip Reduction (`ks_reduce_m1..m6`, `37,449` threads total)

When reducing a `2×2×2` block of fine voxels at level $m$ into one coarse voxel at level $m+1$:
- Linear attributes `(R_norm, G, B, I, D, ochre)` take the exact `0.125` box mean.
- Sub-voxel slope variance **`lost_0`** (in base-voxel units, $\Delta_0 = 1/64$) updates by the **exact 3D Haar / law-of-total-variance identity** with zero extra reads:

Let $r_{ijk} = R(2c + (i,j,k))$ for $i,j,k \in \{0,1\}$. Define the 4 unit-step fine differences per axis:
$$\Delta_x(j,k) = r_{1jk} - r_{0jk}, \quad \bar{\Delta}_x = \tfrac{1}{4}\sum_{j,k}\Delta_x(j,k), \quad \mathrm{Var}_x = \tfrac{1}{4}\sum_{j,k}\Delta_x(j,k)^2 - \bar{\Delta}_x^2$$
and symmetrically for $\mathrm{Var}_y, \mathrm{Var}_z$. Using the isotropic 3D→2D tangent-plane projection factor $\frac{2}{3}$ (matching `karst.wgsl:77`) and level spacing $2^m$ base voxels:

$$\text{lost}_0^{(m+1)} = \frac{1}{8}\sum_{i,j,k}\text{lost}_0^{(m)}(i,j,k) + \frac{2}{3 \cdot 4^m}\big(\mathrm{Var}_x + \mathrm{Var}_y + \mathrm{Var}_z\big)$$

- **Pure linear ramp test:** $r_{ijk} = a i + b j + c k \implies \mathrm{Var}_x = \mathrm{Var}_y = \mathrm{Var}_z = 0$ (zero spurious roughness on flat tilted faces).
- **Checkerboard test:** $(-1)^{i+j+k}$ transfers 100% of collapsed high-frequency relief energy into `lost_0` for `km_rough`.
- **At shading time (scale-invariant):** convert once to physical m/m slope variance:
  $$\text{lost}_{\text{phys}} = \left(\frac{64 \cdot A_{\text{relief}}}{S_{\text{tile}}}\right)^2 \cdot \text{lost}_0$$
  where $A_{\text{relief}} \in [0.021, 0.055]\text{ m}$ and $S_{\text{tile}} = 0.512\text{ m}$ ($8\text{ mm/voxel}$ at mip 0).

---

## 4. Exact Analytic Trilinear Gradient (`ks_sample_grad`, 8 Loads, Zero Marching)

Given normalized periodic volume coord $u \in \mathbb{R}^3$ and mip $m$ ($N_m = 64 \gg m$, $M_m = N_m - 1$):

```wgsl
let p  = u * f32(1u << (6u - m)) - 0.5;
let ip = vec3i(floor(p));
let f  = p - floor(p);
let c0 = vec3u(ip) & vec3u(M_m);          // two's-complement exact wrap (negative-safe)
let c1 = (c0 + 1u) & vec3u(M_m);

// 8 corners (8 x 8 B = 64 B, X-pairs contiguous in memory):
let v000 = ks_load(vec3u(c0.x, c0.y, c0.z), m);  let v100 = ks_load(vec3u(c1.x, c0.y, c0.z), m);
let v010 = ks_load(vec3u(c0.x, c1.y, c0.z), m);  let v110 = ks_load(vec3u(c1.x, c1.y, c0.z), m);
let v001 = ks_load(vec3u(c0.x, c0.y, c1.z), m);  let v101 = ks_load(vec3u(c1.x, c0.y, c1.z), m);
let v011 = ks_load(vec3u(c0.x, c1.y, c1.z), m);  let v111 = ks_load(vec3u(c1.x, c1.y, c1.z), m);
```

### 4.1 Factored Horner Value + Analytic Gradient (Reuses Every Difference)

```wgsl
// X differences & interpolation on height R (decoded in [-0.50, 1.20]):
let dx00 = v100.r - v000.r;  let r00 = v000.r + f.x * dx00;
let dx10 = v110.r - v010.r;  let r10 = v010.r + f.x * dx10;
let dx01 = v101.r - v001.r;  let r01 = v001.r + f.x * dx01;
let dx11 = v111.r - v011.r;  let r11 = v011.r + f.x * dx11;

// Y differences & interpolation:
let dy0 = r10 - r00;  let r0 = r00 + f.y * dy0;
let dy1 = r11 - r01;  let r1 = r01 + f.y * dy1;
let dx0 = dx00 + f.y * (dx10 - dx00);
let dx1 = dx01 + f.y * (dx11 - dx01);

// Z interpolation + exact analytic gradient in voxel units:
let dz     = r1 - r0;
let R      = r0 + f.z * dz;
let grad_u = vec3f(dx0 + f.z * (dx1 - dx0), dy0 + f.z * (dy1 - dy0), dz);
```

**Chain rule to world space** (for per-boulder orthonormal basis `basis: mat3x3f` where `u = transpose(basis) * (p_ws - origin) / S_tile`):
$$\nabla_{p_{\text{ws}}} R = \frac{1.70 \cdot N_m}{S_{\text{tile}}} \cdot (\text{basis} \cdot \text{grad\_u})$$
where `1.70` cancels the `R_norm` packing span (or omit `1.70` if `v.r` is already decoded via `ks_unpack`).

### 4.2 Handling `C⁰` Voxel-Face Gradient Jumps Under `6×` Magnification (`cam1` `rock[2]`)

At `cam1` `rock[2]` (`1.16 m`, `fp = 1.34 mm/px`, `8 mm` voxel = **`6×` magnification**), pure trilinear gradients are piecewise-linear and can show subtle `8 mm` square facets under grazing sun. Rather than paying 64 taps for tricubic or suffering Hermite smoothstep grid pillowing (`t'(0)=t'(1)=0`):
1. **Use exact linear trilinear gradient** for the baked volume (zero pillowing, zero grid-aligned flat spots).
2. **Add 1 live `bcc_noise` micro-relief octave** (reusing [`stdlib/noise/bcc_field.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/noise/bcc_field.wgsl), exact $C^2$ isotropic analytic gradient!) gated by `micro_fade = 1.0 - smoothstep(0.002, 0.008, fp)`:
   ```wgsl
   let micro_fade = 1.0 - smoothstep(0.002, 0.008, fp);
   var g_ws = (f32(N_m) / S_tile) * (basis * grad_u);
   var lost_micro = 0.0;
   if micro_fade > 0.0 {
       let m1 = bcc_noise(q_local * 96.0 + vec3f(0.317, 0.626, 0.193), seed + 923u);
       g_ws += (micro_fade * 0.011 * 96.0) * (basis * m1.yzw);
       albedo_mod *= 1.0 + micro_fade * 0.14 * m1.x;
       // Energy-conserving fade (matches karst.wgsl:77 exact variance constant):
       let rem = max(0.0, 1.0 - micro_fade * micro_fade);
       lost_micro = (0.011 * 96.0) * (0.011 * 96.0) * 0.58471454 * (2.0 / 3.0) * rem;
   }
   ```
   *(Optional 2nd `bcc_noise` octave at `210.0` only when `fp < 0.0035`, hitting `cam1` `rock[2]` and front of `rock[3]` only.)*
3. **Single-pass LOD selection** (matching `hp_lookup`'s `0.30..0.70` crossfade deadzone so **60% of pixels read only 1 mip**):
   ```wgsl
   let width = 64.0 * fp / S_tile;
   let lod   = clamp(log2(max(1.0, width)) - 0.55, 0.0, 6.0);
   let t     = smoothstep(0.30, 0.70, fract(lod));
   let m0    = u32(lod) + select(0u, 1u, t == 1.0);
   // Load m1 = m0 + 1u only when (t > 0.0 && t < 1.0) -> avg 1.4x = 11.2 loads/px!
   ```
4. **Normal & energy-conserving roughness** (matching `karst.wgsl:328-329`):
   ```wgsl
   let g_tan    = km_tangent(g_ws, n_geo);
   let n_shaded = normalize(n_geo - amp_m * g_tan);
   let lost_tot = amp_m * amp_m * ((64.0 / S_tile) * (64.0 / S_tile) * lost_0) + lost_micro;
   let rough    = km_rough(base_rough, lost_tot);
   ```

### 4.3 Zero-Marching Micro-Horizon Occlusion (Replaces 9-Step `rockHorizon`)

- **0-extra-load fast path (default):**
  `hor_vis = mix(1.0, saturate(0.35 + 0.95 * G - 0.35 * max(0.0, -dot(g_ws * amp_m, SUN))), 0.65);`
- **Optional 2-tap overhang micro-shadow (`fp < 0.01 && dot(n_geo, SUN) > 0`, `~+0.04 ms`):**
  Sample scalar `R` at mip 1 (`32³`) at `u + SUN_u * 0.05` and `u + SUN_u * 0.14` (only comparing height against ray rise `dz`).

---

## 5. Performance & Verification Budget (`1280×720`, `cam1`)

| Stage | Frequency | Work / Pixel | Memory | Estimated Time |
|---|---|---:|---:|---:|
| `ks_bake_l0` (`64³`, 27-nbr × 2 Worley) | `on load` once | 54 hashes/vox | `2.00 MiB` write | `~1.5–3.0 ms` (one-time) |
| `ks_reduce_m1..m6` (`32³..1³` Haar) | `on load` once | 8 loads/vox | `0.29 MiB` write | `< 0.05 ms` (one-time) |
| **`ks_sample_grad` (`~400k` rock px)** | **Every frame** | **11.2 loads/px avg (89.6 B)** | **`35.8 MB` L2 hit** | **`~0.04–0.08 ms`** |
| **Live `bcc_noise` (`fp < 0.008`, ~25% `cam1` px)** | **Every frame** | 1× `bcc_noise` (~100k px) | `0 B` | **`~0.03–0.06 ms`** |
| `g_tan` + `km_rough` + `hor_vis` | Every frame | ~25 FLOPs | `0 B` | `< 0.02 ms` |
| **Total per-frame incremental cost** | **Every frame** | **~28× fewer reads than M20's 39-tap raymarch** | **`2.2857 MiB` resident** | **`~0.09–0.16 ms` (`< 0.25 ms` ✅)** |

**Ravine `cam1` acceptance checks for Wave 2:**
1. **Zero seams:** tile wrap across `u = 0 ↔ 1` verified analytically (0 discontinuity in `R` and `grad_u`).
2. **M5 duality:** test unit transition `joint → fill` gives `ΔR = +0.4438 ± 0.001` and `ΔG = +0.64 ± 0.001`.
3. **Ramp test:** linear ramp `R = a·i + b·j + c·k` produces `lost_0 = 0.0` at every mip `1..6`.
4. **Visual (`cam1`):** `rock[2]` (`1.16 m`) and `rock[3]` (`2.82 m`) show crisp 3D crystalline micro-relief and continuous rounded veins with zero `8 mm` facet banding and zero biplanar smearing.
5. **Determinism:** two back-to-back runs yield bit-identical `KarstSolid` bytes and `out/meta/gate.json` RGBA hashes.
6. **Integration note:** in `ravine_gorge.wgsl`, assign each boulder/cobble (`id >= 5u`) a deterministic orthogonal `basis` keyed on `id` (matching Ravine `terrain.md` §3.2) so veins end cleanly at each stone's rim with zero world-aligned repetition.
