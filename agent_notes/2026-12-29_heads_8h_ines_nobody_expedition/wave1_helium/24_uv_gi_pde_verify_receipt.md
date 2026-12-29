# Helium-H24 — UV Multi-Bounce GI & Perfusion PDE Numerical Verification Receipt

> **Date:** 2026-12-29 · **Lane:** Helium-H24 (`0 LOC` in `crates/`, `stdlib/`, `scenes/`)  
> **Spec Audited:** `agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/09_uv_gi_pde_strain_spec.md`  
> **Verifier Script:** [`out/expedition_8h_heads/verify_uv_gi_and_pde.py`](../../../out/expedition_8h_heads/verify_uv_gi_and_pde.py)  
> **Command:** `uv run --offline --with numpy python out/expedition_8h_heads/verify_uv_gi_and_pde.py --json`  
> **Result:** **PASS** — all 3 numerical suites (plus bonus `kivrim` `sinirla` check) passed in **15.45 s** CPU.

---

## Summary Table

| Suite | Verdict | Key Verified Metric |
|---|---|---|
| **1. UV Multi-Bounce GI (`sekme`/`topla`/`cikis`)** | **PASS** | `max R_eff = 1.0000` (err `1.11e-16`), skin cavity `ρ ≤ 0.4089`, all 6 concavities red-enriched (`R/G ×1.54–×2.79`), `0` NaN/Inf leaked via `sonlu4`, bit-exact `det: true` |
| **2. `512²` Perfusion PDE (`kanH`)** | **PASS** | `dt_sub_crit = 0.3052 s`, hitch `cfl=0.41` damped (`19404× → 0.032×`), `enAz=0.001` eliminates `f16` stall (`gap 0.4219 → 0.0000` at age `90`, `240 Hz`), `512²` poison-safe |
| **3. `8→90` Variance-Preserving Morph (`1/√Σw²`)** | **PASS** | Constant micro-contrast RMS `1.0000, 1.0000, 1.0000, 1.0000, 0.9998, 1.0000` across ages `8, 24, 46, 58, 74, 90` (`max dev = 0.00068`; naive linear dips to `0.7069`) |
| **Bonus: `kivrim` `sinirla` Soft Cap** | **PASS (with note)** | Tension exact, uniaxial `[-0.8116, 0.0616] → [-0.1297, 0.0616]` strictly `> -0.13`; biaxial secondary-axis edge noted below |

---

## 1. UV Multi-Bounce GI Energy Conservation, Concavity Warmth & `sonlu4`

### 1.1 `sonlu4` IEEE-754 Guard & `unorm16×2` Hit Packing
- **`sonlu4` bitmask parity:** Exact match with `np.isfinite` across **14/14** float32 patterns (`±0.0`, smallest/largest subnormal, smallest normal, `±1.0`, `±FLT_MAX`, `±Inf`, quiet/signaling/negative `NaN`; 9 finite, 5 caught).
- **Hit packing (`unorm16×2`):**
  - Quantization step: `1.5259e-5` UV (`max err = 7.6294e-6` UV = **`3.05 µm`** on a `400 mm` atlas).
  - Interior sentinel collisions (`uv < 0.9999`): **`0`**.
  - **Edge note caught:** exact `UV = (1.0, 1.0)` packs to `0xFFFFFFFF` (the room-miss sentinel). Clamp skin hit UVs away from `0xFFFFFFFE..0xFFFFFFFF` when writing `gi_hits`.

### 1.2 Passive Energy Conservation & Cavity Transmittance Bounds
- **Symmetric `√(A·root)` exitant operator:** `max R_eff = 1.0000` across `A ∈ [0.06, 1.00]`, `hair_root ∈ [0.3, 1.0]`, exact match to `A·root` (`max err = 1.11e-16`).
- **Multi-bounce spectral radius `ρ(F · diag(R))`:**
  - Closed white furnace (`A = 1`, zero escape): **`ρ = 1.000000000000000`**.
  - 3-wall physical skin cavity (`A = [0.58, 0.34, 0.26]`): **`R = 0.4089`, `G = 0.2397`, `B = 0.1833`** (`<< 1.0`, unconditional geometric convergence).
  - Eyeball fallback (`0.45 * B`): strictly passive (`0.45 < 1.0`).
- **Peak transmittance (`s ∈ [0, 50] mm`):** `ear_pinna = 0.1361`, `ear_concha = 0.0336`, `alar_wing = 0.1930`, `nostril_deep = 0.0462`, `lip_parting = 0.0687` (all finite, `≥ 0`, `≤ 1.0`).

### 1.3 Concavity Red-Warmth Enrichment (16-Slot Deterministic Reservoir, 96 Frames)
Open studio room baseline `π · oda(z=+1)`: `E = [0.40376, 0.39386, 0.38001]`, **`R/G = 1.0251`**, **`R/B = 1.0625`**.

| Concavity Test Case | `f_skin` / `f_eye` | `s` (mm) | `E_ind` MC (`rgb`) | `R/G` (`× room`) | `R/B` (`× room`) | `open` (MC / exact) | `det` bit-exact |
|---|---:|---:|---|---:|---:|---:|---|
| `nostril_alar` | `0.72 / 0.00` | `2.5` | `[0.5368, 0.1879, 0.1462]` | `2.8566` (**`×2.79`**) | `3.6717` (**`×3.46`**) | `0.2131 / 0.2800` | Yes |
| `nostril_deep` | `0.80 / 0.00` | `6.0` | `[0.3053, 0.1719, 0.1446]` | `1.7760` (**`×1.73`**) | `2.1112` (**`×1.99`**) | `0.2588 / 0.2000` | Yes |
| `lip_parting` | `0.76 / 0.00` | `3.5` | `[0.5900, 0.2409, 0.1980]` | `2.4496` (**`×2.39`**) | `2.9798` (**`×2.80`**) | `0.2602 / 0.2400` | Yes |
| `eyelid_sulcus` | `0.62 / 0.08` | `0.0` | `[0.3466, 0.2199, 0.1838]` | `1.5764` (**`×1.54`**) | `1.8864` (**`×1.78`**) | `0.2984 / 0.3000` | Yes |
| `ear_pinna` | `0.45 / 0.00` | `3.0` | `[0.5757, 0.3223, 0.2826]` | `1.7862` (**`×1.74`**) | `2.0369` (**`×1.92`**) | `0.5588 / 0.5500` | Yes |
| `ear_concha` | `0.68 / 0.00` | `5.0` | `[0.4270, 0.2405, 0.2045]` | `1.7755` (**`×1.73`**) | `2.0878` (**`×1.97`**) | `0.3671 / 0.3200` | Yes |

- **Poison recovery:** Injecting `[NaN, +Inf, -Inf]` at frame 20 yielded **`poison_leaked = 0`** and recovered to finite positive `[0.4634, 0.1920, 0.1561]` by frame 64.
- *(Note: per-pixel 16-slot Monte Carlo variance at a single texel with `gi_blend = 1/8` gives `2–17%` instantaneous relative error vs analytical fixed point, which is cleanly averaged spatially in skin shading / temporally in warmup.)*

---

## 2. `512²` Capillary Perfusion PDE (`kanH`) — CFL Stability & `f16` `enAz = 0.001` Proof

### 2.1 CFL Stability (`512×512`, `atlas = 400 mm`, `dx = 0.78125 mm`, `D = 0.5 mm²/s`)
- **Von Neumann critical substep:** `dt_sub_crit = 0.25 · dx² / D =` **`0.305176 s`** (`full-frame = 0.6104 s` with 2 substeps).
- **Spec clamp (`cfl ≤ 0.20`):** max unclamped substep `= 0.244141 s`.
- **Standard frame rates (all `<< 0.25`):** `30 Hz → 0.01365`, `60 Hz → 0.00683`, `120 Hz → 0.00341`, `240 Hz → 0.00171`.
- **Hitch stability test (`dt_sub = 0.5 s`, raw `cfl = 0.4096 > 0.25`):** 12 substeps of a checkerboard mode amplify **`19,404.31×`** unclamped vs damping to **`0.03219×`** with `min(0.2, cfl)`.

### 2.2 `f16` `enAz = 0.001` Stall-Prevention Proof
In `rgba16float`, `ULP(1⁻) = 2⁻¹¹ = 0.00048828125` and `ULP(1⁺) = 2⁻¹⁰ = 0.0009765625`. Thus `enAz = 0.001` strictly clears **both** ULPs.

| `refill_age` (`τ_b`) | Rate | Naive `f16` Final | Naive Stall Gap | Theory Gap | `f16` + `enAz=0.001` | `f32` Ref Gap |
|---|---:|---:|---:|---:|---:|---:|
| `1.0` (`0.6 s`) | `60 Hz` | `0.98242` | `0.01758` | `0.01770` | **`1.00000` (gap `0.0`)** | `2.1e-6` |
| `1.0` (`0.6 s`) | `120 Hz` | `0.96484` | `0.03516` | `0.03528` | **`1.00000` (gap `0.0`)** | `4.3e-6` |
| `1.0` (`0.6 s`) | `240 Hz` | `0.92969` | `0.07031` | `0.07043` | **`1.00000` (gap `0.0`)** | `8.6e-6` |
| `6.0` (`3.6 s`) | `60 Hz` | `0.89453` | `0.10547` | `0.10559` | **`1.00000` (gap `0.0`)** | `0.00309` |
| `6.0` (`3.6 s`) | `120 Hz` | `0.78906` | `0.21094` | `0.21106` | **`1.00000` (gap `0.0`)** | `0.00309` |
| `6.0` (`3.6 s`) | `240 Hz` | `0.57813` | **`0.42188`** | `0.42201` | **`1.00000` (gap `0.0`)** | `0.00309` |

- **Small-gradient reaction + diffusion (`+0.05` Gaussian bump, `120 Hz`, `10 s`):** naive `f16` stalls at max error **`0.04980`**; **both** `enAz`-after-diffusion (`isikan.ts` exact order) and `enAz`-before-diffusion (spec §2.2 pseudocode) converge to exact **`0.0`**.
- **Pure-diffusion caveat caught (zero reaction, `D=0.5`, `40 s`):** `f16` stalls at peak excess **`0.04004`** vs `f32` **`0.01729`**. `enAz` solves reaction-driven refill/decay; if Loft wants exact small-gradient pure diffusion without a reaction anchor, use `rgba32float` (`12 MiB`, `step_min = 0.0`).

### 2.3 Full `512×512` Ping-Pong Simulation (`180` Frames / `360` Substeps, `14.74 s` CPU)
- **Poison injection:** `NaN`/`+Inf` in `gerinimH` and `NaN`/`-Inf` in `kanH` → **`all_finite = true`**; poisoned texels recovered to `b = 1.0`, `s = 0.7798`.
- **Physiology checks:** `15 kPa` fingertip blanch `b = 0.2202`, dent `0.3142 mm`, `O₂` debt `q = 0.7666`; release hyperemia peak **`b = 1.0879`**; thermal nose flush **`b = 1.2715`**; stretched cheek (`ε_uu = 0.15, ε_vv = 0.05`, `A = 1.1958`) gives `b = 0.9146`, confirming **`A⁻⁰·⁵ = 0.9145` > `1/A = 0.8362`**.
- **Final global bounds:** `b ∈ [0.9141, 1.3418]`, `s ∈ [0.7798, 0.8955]`.

---

## 3. `8 → 90` Variance-Preserving Patch Morph (`1/√Σw²`)

- **Piecewise `C¹` ramp (`ANAHTAR = [8, 24, 58, 90]`, `YATIR = [0.12, 0.0, 0.28]`, `RAMPA = 0.16`):**
  - Max partition-of-unity error: **`0.0`**.
  - One-sided keyframe slopes (`Δ = 1e-3`): `8: 1.8e-5`, `24: 1.1e-5`, `58: 6e-6`, `90: 2e-6` (`C¹` flat).
  - Exact 50/50 transition ages: `41.000` (`24→58`), **`71.802`** (`58→90`, skewed by `YATIR[2]=0.28`).
- **`512×512` uncorrelated zero-mean unit-RMS micro-detail (`6 mm` patch scale, `YKYUM = 0.45`, zero-`sin()` integer gradient noise):**

| Age | `w_global` `[8, 24, 58, 90]` | Naive Linear RMS | Patch (No Gain) RMS | **Patch + `1/√Σw²` RMS** | Gain (mean / max) |
|---:|---|---:|---:|---:|---:|
| **8** | `[1.000, 0, 0, 0]` | `1.0000` | `1.0000` | **`1.0000`** | `1.0000 / 1.0000` |
| **24** | `[0, 1.000, 0, 0]` | `1.0000` | `1.0000` | **`1.0000`** | `1.0000 / 1.0000` |
| **46** | `[0, 0.325, 0.675, 0]` | `0.7493` | `0.9206` | **`1.0000`** | `1.1071 / 1.4142` |
| **58** | `[0, 0, 1.000, 0]` | `1.0000` | `1.0000` | **`1.0000`** | `1.0000 / 1.0000` |
| **74** | `[0, 0, 0.417, 0.583]` | `0.7166` | `0.8449` | **`0.9998`** | `1.2103 / 1.4142` |
| **90** | `[0, 0, 0, 1.000]` | `1.0000` | `1.0000` | **`1.0000`** | `1.0000 / 1.0000` |
| *41.00 (50/50)* | `[0, 0.500, 0.500, 0]` | `0.7072` | `0.8112` | **`0.9993`** | `1.2546 / 1.4142` |
| *71.80 (50/50)* | `[0, 0, 0.500, 0.500]` | `0.7069` | `0.8116` | **`0.9998`** | `1.2546 / 1.4142` |

- Theoretical expected RMS across all pixels and ages: **`1.00000000`**. Max empirical deviation across all 8 tested ages: **`0.00068`**. Determinism check on age `46`: **bit-identical**.

---

## Bonus: `kivrim` `sinirla` Soft-Cap Note (`L = 0.13`)
- Pure tension (`[0.12, 0.04, 0.01]`): **unchanged**.
- Uniaxial extreme compression (`eigs = [-0.8116, +0.0616]`): capped to **`[-0.1297, +0.0616]`** (strictly `> -0.13`, orthogonal axis preserved).
- **Edge note caught:** under extreme *biaxial* compression (`eigs = [-0.8162, -0.1838]`), `sinirla` caps only the most-compressive axis (`-0.8162 → -0.1298`), leaving the secondary axis (`-0.1838 < -0.13`) uncapped. If Loft needs strict biaxial bounding, apply the cap independently to both eigenvalues.

---

## Actionable Recommendations for Loft Port
1. **Clamp packed UV hit coords** in `sekme` away from `0xFFFFFFFE..0xFFFFFFFF` so `UV = (1, 1)` cannot collide with miss/eye sentinels.
2. **Keep `enAz = 0.001`** if `kanH/kanB` uses `rgba16float` (`6 MiB`) — or switch to `rgba32float` (`12 MiB`, `step_min = 0.0`) to eliminate both the reaction stall and the pure-diffusion floor.
3. **Keep `1/√(dot(w_loc, w_loc))`** strictly coupled to the high-pass patch weights in `doku/deri.wgsl` port; verify unit RMS holds in WGSL unit tests at midpoints `41` and `71.8`.
