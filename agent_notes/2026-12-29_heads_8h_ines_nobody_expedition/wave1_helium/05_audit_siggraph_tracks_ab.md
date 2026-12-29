# Helium-H05 Audit: SIGGRAPH Tracks A & B WGSL Porting Specification

**Scope:** Read-only code/theory audit of **Cook #1** (Certified Recolorable Micro-Cavity Transport, `136 B` `f16`) and **Cook #3** (Narrow Anisotropic Gaussian Kac–Rice Glint Collapse) under [2026-12-26_frontier_theory_session](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-26_frontier_theory_session/), cross-checked against downstream validation in `out/astra_ultra_cook_6/`.

**Target WGSL modules (all `0 B` workgroup/shmem, `det: true`, `0` WGSL `override`s, `0` `enable f16;` required):**
- `stdlib/materials/micro_cavity_transport.wgsl` (Cook #1)
- `stdlib/materials/kac_rice_glints.wgsl` (Cook #3)

---

## Executive Status & Downstream Caveats

| Track | Source Proof | Status for WGSL Port | Critical Downstream Finding (`out/astra_ultra_cook_6/`) |
|---|---|---|---|
| **Track A · Cook #1** (`micro_cavity_transport.wgsl`) | [COOK_01_CAVITY_OPERATOR.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-26_frontier_theory_session/notes/COOK_01_CAVITY_OPERATOR.md), [cook_01_cavity_operator.py](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-26_frontier_theory_session/scripts/cook_01_cavity_operator.py), [cook_01_results.json](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-26_frontier_theory_session/scripts/cook_01_results.json) | **READY TO PORT (PASS)** | Lane 7 already produced a Naga-validated WGSL reference at [micro_cavity_136b.wgsl](file:///Users/nicholasbardy/git/loft/out/astra_ultra_cook_6/lane_7_bioskin_pt_and_cavity/micro_cavity_136b.wgsl) + fixed Cook #1's **212 → 0** negative `f16` diagonals via [cavity_136b_fix_and_wgsl.py](file:///Users/nicholasbardy/git/loft/out/astra_ultra_cook_6/lane_7_bioskin_pt_and_cavity/cavity_136b_fix_and_wgsl.py) (`6,400/6,400 < 0.05 pp` CPU Naga parity, bitwise deterministic; GPU run still pending). |
| **Track B · Cook #3** (`kac_rice_glints.wgsl`) | [COOK_03_KAC_RICE_CHECK.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-26_frontier_theory_session/notes/COOK_03_KAC_RICE_CHECK.md), [cook_03_kac_rice_check.py](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-26_frontier_theory_session/scripts/cook_03_kac_rice_check.py), [cook_03_results.json](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-26_frontier_theory_session/scripts/cook_03_results.json) | **MATH VALID — PAPER KILLED** | Lane 9 ([REPORT.md](file:///Users/nicholasbardy/git/loft/out/astra_ultra_cook_6/lane_9_kac_rice_nongaussian/REPORT.md)) found an **exact prior-art collision** with **Gardashov (2011)** (`doi:10.2478/s13533-011-0016-4`, numerical equivalence `5.55e-16`), plus only `1/20` non-Gaussian real-material probes within 5% (`0/20` rescued by kurtosis) and a `4×` finite-pixel variance discrepancy. Safe to port as a **deterministic Gaussian reference kernel**, NOT as a novel universal glint law. |

> **Do NOT re-introduce killed claims into WGSL comments or APIs:**
> - **Cook #3:** universal `4/(3y³)` glint intensity tail (refuted by separable `K_0(1/y)/y³`), universal Poisson glint counts, per-realization furnace conservation, blind 2-component linear-mip inversion, and T09 Volterra visibility (`∂/∂β ≡ 0`).
> - **Cook #1:** claiming `≥ 3×` mean reduction in *every* family (Grooves achieved `2.749×` mean; pooled is `4.238×` mean / `5.051×` p95), or claiming the oracle-assisted scalar power baseline is beaten by `3×` (`2.444×` mean / `2.662×` p95, **KILLED**).

---

## Part 1 — Cook #1: Certified Recolorable Micro-Cavity Transport

**Target:** `stdlib/materials/micro_cavity_transport.wgsl`

### 1.1 Verified Benchmark Summary (`cook_01_results.json`)

- **Suite:** 100 cavities (`76` 2D planar, `35–64` facets; `24` finite 3D extruded prisms, `44–72` facets, `L ∈ [0.52, 1.73]`, 2 axial bands/wall, 2 depth bands/end plate cut at `0.37 · max_depth`), 4 families × 25 profiles × 64 pigment edits = **6,400** cases, `k = 8` groups, `p = 4` equal-weight spatial ports.
- **Seed:** `261226` (per-geometry seed `261226 + 25*c + j`).
- **Limits:** `limit_pp = 2.5`, `minimum_fraction = 0.95`, `min_reduction = 3`, `certificate_tol = 1e-10`, `white_tol = 1e-11`.
- **Headline Results:**
  - Pooled accuracy: **6,400 / 6,400** (`100%`) `≤ 2.5 pp`; median `0.142718 pp`, mean `0.224572 pp`, p95 `0.757918 pp`, max `2.267427 pp` (`Connected` case `j=1`, 2D).
  - Gain vs better connectivity-blind closure per edit: **3.327×** median, **4.238×** mean, **5.051×** p95, **7.083×** max.
  - Per-family mean / p95 gains: Grooves `2.749× / 3.284×` (**< 3× mean**), Bowls `3.694× / 4.414×`, Necks `16.485× / 19.256×`, Connected `3.153× / 4.225×`.
  - 2D only (`n=4,864`): mean `0.208004 pp`, p95 `0.642506 pp`, max `2.267427 pp`.
  - 3D only (`n=1,536`): mean `0.277038 pp`, p95 `1.029572 pp`, max `1.904366 pp`.
  - Certificate: **6,339 / 6,400** certified `≤ 2.5 pp`, **0 false accepts**, **0 violations** (`min_delta = -5.590e-16`, `min_slack = -4.336e-16`, `entry_excess = 1.479e-16`, `residual_factor = 1.806e-16`, `identity = 1.465e-16`, `gram = 1.908e-16`). Tightness (`bound/error`): median `2.304×`, p95 `15.057×`, max `87.657×`.
  - White-furnace residuals: full `2.041e-13`, coarse `2.040e-13`, `f16` vs decoded weights `1.110e-16`, `f16` vs original weights `8.377e-5`.
  - `f16` incremental drift vs `f64` coarse: median `0.002101 pp`, mean `0.002736 pp`, p95 `0.007636 pp`, max `0.015618 pp`. Total `f16` vs fine oracle: p95 `0.758663 pp`, max `2.260914 pp`.
  - **Cook #1 raw `quantize()` defect:** **212 / 800** negative reconstructed diagonals across 84 cavities (`2D: 171`, `3D: 41`), minimum `-0.0003509521484375`. **Fixed to 0 / 800 by Lane 7 `project()`** (see §1.3).
  - **Within-group variation stress (`n=800`):** Exact Galerkin (area-harmonic albedo) passed `584/800` (p95 `6.484 pp`, max `16.465 pp`); area-arithmetic repainting passed `791/800` (p95 `1.485 pp`, max `3.690 pp`, no fixed-group certificate in Cook #1; Lane 7 adds a `0/800`-violation continuous certificate).

### 1.2 Exact Mathematical Equations

#### Fine Radiosity Reference (Bake / Verify Side)
Given $n$ Lambertian internal facets with areas $a \in \mathbb{R}^n_{>0}$, symmetric zero-diagonal exchange matrix $G \in \mathbb{R}^{n\times n}_{\ge 0}$, and facet-to-port exchange matrix $B \in \mathbb{R}^{n\times 4}_{\ge 0}$ satisfying conservation $G\mathbf{1} + B\mathbf{1} = a$:
- Port areas (incoming weights): $w = B^\top \mathbf{1} \in \mathbb{R}^4_{>0}$.
- For facet reflectances $\rho \in (0, 1]^n$:
  $$H_\rho = \operatorname{diag}\!\left(\frac{a_i}{\rho_i}\right) - G, \qquad S_\rho = B^\top H_\rho^{-1} B \in \mathbb{R}^{4\times 4}.$$
- Incoming-normalized transfer error (percentage points):
  $$E_{\mathrm{pp}}(\Delta S, w) = 100 \max_{a,b} \frac{|\Delta S_{ab}|}{w_a}.$$
  *(Note: for equal ports, incoming normalization and symmetric $W^{-1/2}\Delta S W^{-1/2}$ agree to roundoff; total-area normalization $\Delta S / \sum w$ divides errors by 4.)*

#### Compressed 8-Group Operator (Runtime WGSL)
Given binary group partition $P \in \{0,1\}^{n\times 8}$ (computed offline via area-weighted Ward clustering of $[B/a, H_{0.7}^{-1}B, H_1^{-1}B] W^{-1/2}$ followed by up to 16 best single-facet moves on constant probes $\rho \in \{0.52, 0.86, 1.0\}$):
$$A = P^\top a \in \mathbb{R}^8, \qquad Q = P^\top G P \in \mathbb{R}^{8\times 8}, \qquad Z = P^\top B \in \mathbb{R}^{8\times 4}.$$
For group reflectances $r \in (0, 1]^8$ (one wavelength per call):
$$H_c(r) = \operatorname{diag}\!\left(\frac{A_i}{r_i}\right) - Q, \qquad Y = H_c(r)^{-1} Z, \qquad S_c(r) = Z^\top Y = Z^\top H_c(r)^{-1} Z.$$

**Cancellation-free diagonal formulation (MANDATORY for WGSL):**
Because row conservation gives $Q_{ii} = A_i - \sum_{j \neq i} Q_{ij} - \sum_{a=0}^3 Z_{ia}$, substituting into $H_{c,ii} = A_i/r_i - Q_{ii}$ yields:
$$H_{c,ii} = A_i \frac{1 - r_i}{r_i} + \sum_{a=0}^3 Z_{ia} + \sum_{j \neq i} Q_{ij}, \qquad H_{c,ij} = -Q_{ij}\ (i \neq j).$$
This **never stores or subtracts $Q_{ii}$**, guarantees exact row sums for the decoded weights, and eliminates catastrophic cancellation when $Q_{ii} \ll A_i$ or $r_i \approx 1$.

**One-pass Cholesky solve (no backward solve!):**
Since $H_c(r)$ is SPD when every connected component reaches a port and $Q_{ij}, Z_{ia} \ge 0$, $A_i > 0$, $0 < r_i \le 1$:
1. Factor $H_c = L L^\top$ (lower-triangular $L$), simultaneously forward-solving $L U = Z$ ($U \in \mathbb{R}^{8\times 4}$).
2. Form symmetric $S_c = U^\top U \in \mathbb{R}^{4\times 4}$:
   $$S_{c,ab} = S_{c,ba} = \sum_{i=0}^{7} U_{ia} U_{ib} \qquad (0 \le a \le b < 4).$$
   No backward substitution needed because $Z^\top (L L^\top)^{-1} Z = (L^{-1} Z)^\top (L^{-1} Z) = U^\top U$.

#### Bake-Side Recoloring Certificate (NOT in the 136 B Runtime Payload)
With $H_1 = \operatorname{diag}(a) - G$, residual $R = B - H_\rho P Y$, and baked geometry-only matrix $D = [B,\ H_1 P,\ \operatorname{diag}(a) P] \in \mathbb{R}^{n\times 20}$, $K = D^\top H_1^{-1} D \in \mathbb{R}^{20\times 20}$:
$$C = \begin{bmatrix} I_4 \\ -Y \\ -\operatorname{diag}(r^{-1} - 1) Y \end{bmatrix} \in \mathbb{R}^{20\times 4}, \qquad R = D C, \qquad M = C^\top K C \in \mathbb{R}^{4\times 4}.$$
By Galerkin orthogonality $P^\top R = 0$ and $H_\rho \succeq H_1$:
$$0 \preceq \Delta S = S_\rho - S_c = R^\top H_\rho^{-1} R \preceq R^\top H_1^{-1} R = M, \qquad |\Delta S_{ab}| \le \sqrt{\max(0, M_{aa})\max(0, M_{bb})}.$$

#### Connectivity-Blind Baselines (for Regression Unit Tests)
With $b = B\mathbf{1}$, $f = 1 - b/a$, $q = B^\top f$, $d = B^\top(\rho f)$, $S_1 = B^\top \operatorname{diag}(\rho/a) B$:
- **Well-mixed (Sherman–Morrison):** $S_{\mathrm{wm}} = S_1 + \dfrac{d d^\top}{\sum_i a_i f_i (1 - \rho_i f_i)}$.
- **Diffuse Kulla–Conty:** $\bar\rho = \frac{a^\top \rho}{\sum a}$, $e = \frac{\sum w}{\sum a}$, $S_{\mathrm{kc}} = S_1 + \dfrac{q q^\top}{\sum q} \cdot \dfrac{\bar\rho^2 e}{1 - \bar\rho(1 - e)}$.

### 1.3 Exact `136 B` `f16` Packing Layout

Store each cavity template as `array<u32, 34>` (**136 bytes**, little-endian IEEE 754 binary16, low half in bits `[0..15]`, high half in bits `[16..31]`). Decode in portable WGSL using `unpack2x16float(word)` — **no `enable f16;` extension required**.

| Half Indices | Count | Byte Offset | `u32` Words | Content | Indexing Formula |
|---|---:|---:|---|---|---|
| `[0, 28)` | 28 | `0 .. 55` | `p[0..14]` | Strict upper triangle $Q_{ij}$, $i < j$ lexicographic: `(0,1),(0,2),...,(0,7),(1,2),...,(6,7)` | `edge = 0..27`; `unpack2x16float(p[edge / 2u])[edge % 2u]` |
| `[28, 60)` | 32 | `56 .. 119` | `p[14..30]` | Port couplings $Z_{ia}$, row-major ($i \in 0..7$, $a \in 0..3$) | `z2 = unpack2x16float(p[14u + 2u * i + (a / 2u)])` (`z2.x` even `a`, `z2.y` odd `a`) |
| `[60, 68)` | 8 | `120 .. 135` | `p[30..34]` | Group areas $A_i$ ($i \in 0..7$) | `unpack2x16float(p[30u + i / 2u])[i % 2u]` |

**Explicitly excluded from the `136 B` payload:** `20×20` certificate Gram $K$, facet-to-group map $P$, header/indices, and any alignment padding.

#### Fixing Cook #1's `212/800` Negative `f16` Diagonals (Bake-Side Projection)
- **Raw Cook #1 `quantize()`:** converts `[Q_upper, Z, A]` directly to `<f2`, decodes to `f64`, sets $G_{gg} = A_g - \sum_{h\neq g} Q_{gh} - \sum_a Z_{ga}$. Because rounding $A_g$ down or off-diagonals up shrinks the slack, **212 / 800** diagonals go negative (min `-3.509521484375e-4`).
- **Lane 7 `project()` fix ([cavity_136b_fix_and_wgsl.py:34-63](file:///Users/nicholasbardy/git/loft/out/astra_ultra_cook_6/lane_7_bioskin_pt_and_cavity/cavity_136b_fix_and_wgsl.py#L34-L63)):**
  1. Round `Q_upper`, `Z`, `A` to nearest `<f2`; assert all finite and `>= 0`.
  2. Compute exact `f64` sum `degree[i] = sum_{j!=i} Q_f16[i,j] + sum_a Z_f16[i,a]` (exact because every binary16 is an integer multiple of $2^{-24}$).
  3. Set `floor[i] = f16(degree[i])`; if `f64(floor[i]) < degree[i]`, advance `floor[i] = nextafter(floor[i], +inf)`.
  4. Replace `raw_A[i] = max(raw_A[i], floor[i])`; assert `raw_A` finite and `> 0`.
  5. Verify in `f16`-decoded graph that every group `0..7` can reach a port via positive edges and every port `0..3` has `sum_i Z[i,a] > 0`.
  - Result: **0 / 800 negative diagonals**, exact decoded row conservation **0**, white-furnace residual `8.38e-5` vs original (`2.98e-8` in `f32` vs decoded `w_q`).

### 1.4 Numerical Stability Guards & WGSL Compliance

- **Zero shared memory / zero overrides / deterministic:** `0 B` `var<workgroup>`, `0` `override`, `0` atomics, `0` dynamic loop bounds (all loops are fixed `8u`, `4u`, `2u`).
- **Bake-time preconditions (must hold per template):**
  1. All 68 packed `f16` values finite and `>= 0`; all 8 `A[i] > 0`.
  2. Connected-to-port graph preserved after `f16` underflow; all 4 decoded port weights $w_q[a] = \sum_i Z_{ia} > 0$.
  3. Reflectance inputs finite and `0 < rho[i] <= 1` (tested range `[0.02, 1.0]`).
- **Runtime precision notes:**
  - Use **cancellation-free diagonal accumulation** (§1.2); never store/subtract `Q[i][i]`.
  - Normalize transfer fractions by **decoded port areas** $w_q[a] = \sum_i Z_{ia}$, NOT stale unquantized `w[a]`.
  - *Optional defensive guard* (not needed when bake preconditions hold; prevents NaN/div-by-zero on corrupted data): `let r = clamp(rho[i], 1e-4, 1.0);` and `l[i][i] = sqrt(max(d, 1e-30));`. **Do not** clamp `d` silently in verification builds — assert `d > 0` on CPU/bake tests so disconnected cavities are caught.
  - **Existing verified implementation:** [micro_cavity_136b.wgsl](file:///Users/nicholasbardy/git/loft/out/astra_ultra_cook_6/lane_7_bioskin_pt_and_cavity/micro_cavity_136b.wgsl) (`69` lines, signature `fn micro_cavity_136b(p: array<u32, 34>, rho: array<f32, 8>) -> array<f32, 16>`, Naga check PASS with `abi_hash = 3abfcacf...`, `required_features = []`).
  - **Register footprint:** `l[8][8]` (64 `f32`) + `u[8][4]` (32 `f32`) + `s[16]` (16 `f32`) = 112 `f32` thread-private locals before compiler reuse (`0 B` shmem). Note: for RGB evaluation, invoke 3× per cavity (one wavelength at a time) or share unpacked `q`/`z`/`a` to avoid triple `unpack2x16float`.

### 1.5 Exact `f64` / `f16` / `f32` Reference Test Vectors

#### Test Vector 0 — 4-Patch Pilot (Exact Analytic Connectivity Separation)
- `B = 0.2 * repeat(I_2, 2, axis=0)`, `rho = [0.9, 0.9, 0.9, 0.9]`, `w = [0.4, 0.4]`.
- `same_side` wiring `[1,0,3,2]` (`G = 0.8 * I_4[wiring]`): `S = [[0.2571428571428571, 0.0], [0.0, 0.2571428571428571]]`, normalized `S[0,1]/w[0] = 0.0`.
- `opposite` wiring `[2,3,0,1]`: `S = [[0.14950166112956806, 0.10764119601328902], [0.10764119601328902, 0.1495016611295681]]`, normalized `S[0,1]/w[0] = 0.18*0.72/(1-0.72²) = 0.2691029900332225` (**26.910299 pp** split).

#### Test Vector 1 — `Grooves_0_2D` (`c=0, j=0`, 36 facets, 2D, seed `261226`)
- **`w` (`f64`):** `[0.24999999999999856, 0.24999999999999853, 0.2499999999999985, 0.24999999999999858]`
- **Unprojected Cook #1 raw `quantize()` bug on group 7:** `A[7] f64 = 0.16238209559722558`, raw `f16 = 0.162353515625` (`0x3132`), `gq_raw[7,7] = -3.24249267578125e-5` (**negative**).
- **Lane 7 `project()` fix on group 7:** `A[7] project f16 = 0.1624755859375` (`0x3133`), `gq_prj[7,7] = +8.96453857421875e-5` (**nonnegative**).
- **Exact `array<u32, 34>` projected `136 B` payload (pass directly to `micro_cavity_136b`):**
  ```wgsl
  array<u32, 34>(
    0x00000000u, 0x00000000u, 0x196c1923u, 0x00001cd6u, 0x00000000u, 0x18a2189au, 0x00001bd0u,
    0x1a0d0000u, 0x1c8f19c2u, 0x1ed10000u, 0x20131dc5u, 0x1d161f44u, 0x2b4d1e25u, 0x1ef21e22u,
    0x14b01015u, 0x2fbc1d49u, 0x1ab21500u, 0x2b6b255du, 0x2001192au, 0x2702299au, 0x270e2031u,
    0x23042c58u, 0x2793213eu, 0x1b9927b5u, 0x2dab29a5u, 0x24a72a78u, 0x2d022d21u, 0x1e8a2717u,
    0x23132e99u, 0x17761c09u,
    0x2ddf3067u, 0x30672ddfu, 0x34ee2ddfu, 0x313334abu
  )
  ```
- **Exact `f64` reference arrays (pre-quantization):**
  - `A_8`: `[0.13755933827107691, 0.0917062255140513, 0.09170622551405125, 0.13755933827107694, 0.09170622551405122, 0.30821568631035207, 0.2916671814262529, 0.16238209559722558]`
  - `Q_upper_28`: `[0.0, 0.0, 0.0, 0.0, 0.002507607919191105, 0.00264655481572998, 0.004724246214411774, 0.0, 0.0, 0.0, 0.002247176431758686, 0.0022628841537505884, 0.00381557865728613, 0.0, 0.0, 0.002955050933023744, 0.002812043335325893, 0.0044501427116423, 0.0, 0.006656559663612102, 0.005635939834378565, 0.007958860022945559, 0.0070955597545350555, 0.004965717931611765, 0.006001124927692831, 0.057043247899156865, 0.005990129479021624, 0.006781672301678799]`
  - `Z_32`: `[0.0004983770722989411, 0.0011446029771884894, 0.005162372827903728, 0.1208755764443519, 0.0012203741244479196, 0.003268919980464598, 0.020944840364009128, 0.05794645180233359, 0.0025224536424094867, 0.007820026350707634, 0.043766339616468516, 0.02738016892447303, 0.008188212930061448, 0.02755145930624721, 0.06786358266918928, 0.013704723844641806, 0.010236150168802225, 0.029593805860788584, 0.03010350386350457, 0.0037103630071155308, 0.0440965043760827, 0.08854467950515169, 0.050531048313319976, 0.01817506863180178, 0.08015649091607277, 0.0782592129359852, 0.027687754756851004, 0.006386593504775758, 0.10308143676982306, 0.013817293083465156, 0.003940557588752353, 0.001821053840505179]`
- **Expected Outputs for `Grooves_0_2D` (projected `f32` Cholesky vs `f64` `project()` vs `f64` raw `quantize()` vs `f64` coarse):**

| Edit | `rho[0..8]` | `Sc` `row[0]` (`f64` coarse) | `S_q` `row[0]` (raw `f16` in `f64`) | `s32` `row[0]` (projected `f32` Cholesky) | `f32` vs proj `f64` (pp) | `err_pp` / `bound_pp` |
|---|---|---|---|---|---:|---|
| `0` (white) | `[1.0]*8` | `[0.1137913044, 0.0705745679, 0.0448905069, 0.0207436209]` | `[0.1137888772, 0.0705691541, 0.0448925812, 0.0207403276]` | `[0.11378887, 0.07056914, 0.04489258, 0.02074033]` | `6.79e-6` | `0.873327 / 0.873327` |
| `4` (`0.65`) | `[0.65]*8` | `[0.0687196286, 0.0396195163, 0.0241447383, 0.0103242932]` | `[0.0687203855, 0.0396159929, 0.0241457210, 0.0103225725]` | `[0.06870837, 0.03961378, 0.02414443, 0.01032165]` | `1.96e-6` | `0.662188 / 1.025552` |
| `8` (`0.02`) | `[0.02]*8` | `[0.0019147959, 0.0009695365, 0.0005305881, 0.0001779950]` | `[0.0019149365, 0.0009694156, 0.0005306014, 0.0001779717]` | `[0.00191397, 0.00096928, 0.00053056, 0.00017795]` | `2.85e-7` | `0.025633 / 1.315643` |
| `9` (ramp) | `[0.03, 0.134368, 0.217862, 0.322229, 0.426597, 0.701896, 0.725997, 0.96]` | `[0.0921410172, 0.0444337848, 0.0223792167, 0.0071325847]` | `[0.0921407881, 0.0444295502, 0.0223802534, 0.0071315868]` | `[0.09213877, 0.04442919, 0.02238010, 0.00713152]` | `2.13e-6` | `0.821421 / 0.972130` |

- `Grooves_0_2D` white-furnace residual of `s32` vs decoded `w_q`: `2.980e-8`.
- `Grooves_0_2D` `M_diag` (`edit[0]`): `[0.002183318651, 0.001759800073, 0.001254296482, 0.001909660974]`.

#### Cross-Family Smoke Vectors (White Edit `r = [1.0]*8`, `f64` coarse)
| Case | Dim / Facets / `L` | Raw `neg_half_diag` | `w[0]` | `Sc` `row[0]` | `err_pp` | `f16_inc_pp` |
|---|---|---:|---:|---|---:|---:|
| `Bowls_0_2D` (`c=1, j=0`) | 2D / 64 / 0 | `1` (`-2.927e-5`) | `0.250000` | `[0.0962417487, 0.0673914886, 0.0522278992, 0.0341388635]` | `0.426337` | `0.013361` |
| `Necks_0_2D` (`c=2, j=0`) | 2D / 36 / 0 | `0` (`+1.359e-5`) | `0.027500` | `[0.0072266431, 0.0069732268, 0.0067514605, 0.0065486696]` | `0.030970` | `0.006261` |
| `Grooves_3_3D` (`c=0, j=3`) | 3D / 44 / `1.57875` | `4` (`-1.030e-4`) | `0.3946875` | `[0.1524052199, 0.1073445075, 0.0712964137, 0.0636413589]` | `1.216280` | `0.012198` |
| `Connected_1_2D` (`c=3, j=1`, worst) | 2D / 48 / 0 | `2` (`-6.104e-5`) | `0.160000` | `[0.0625285026, 0.0524415230, 0.0234827946, 0.0215471797]` | `1.431931` (`2.267427` worst edit) | `0.010311` |

---

## Part 2 — Cook #3: Narrow Anisotropic Gaussian Kac–Rice Glint Collapse

**Target:** `stdlib/materials/kac_rice_glints.wgsl`

*(Note: [glint_ggx.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/glint_ggx.wgsl) already contains the repaired Deliot & Belcour `glint_count` exact `1-(1-pc)^n` factorization and mean-preserving bounded jitter. `kac_rice_glints.wgsl` should provide the pure analytic anisotropic Gaussian Kac–Rice slope-hit density $\rho(s)$, invariants $(H_4, \Delta_4, \eta)$, curve $c(\eta)$, and exact separable/isotropic Palm reference densities.)*

### 2.1 Verified Benchmark Summary (`cook_03_results.json`)

- **Seed:** `2026122603`; `N_direct = 2,000,000` draws/spectrum; `N_tail = 5,000,000` draws/law/`y`; `block = 100,000`.
- **Results (`passed: true`):**
  - `31` spectra (`24` random 3-component Gaussian mixtures): `max_abs_trace = 0.0`, `max_det_relative_error = 3.920353e-13`, `max_cf_absolute_error = 2.433385e-14`, `max_direct_abs_z = 3.1119` (`< 5` SE).
  - Quadrature curve: `105` nodes, both endpoint errors `1.11e-16`, `103/103` interior nodes strictly monotone (`min_derivative = 0.018519418783881258`, `min_finite_difference = 0.018519418784614758`, `max_derivative_difference = 5.163084e-10`).
  - Density mass integrals (`separable` and `isotropic`): `D_mass = 1.0`, `Y_mass = 1.0`, `D_abs_mean = 2/π` (`0.6366197723675814`) / `2/3` (`0.6666666666666666`), all quad error estimates `< 2e-14`.
  - Tail MC (`y ∈ [1, 1e6]`): `max_tail_abs_z = 1.3945` (`< 5` SE).

### 2.2 Exact Mathematical Equations

#### 4th Spectral Moments, Invariants & Shape Parameter
For a real stationary 2D Gaussian heightfield with even power spectrum $dS(k)$ and angular-frequency moments $m_{ij} = \int k_x^i k_y^j\,dS(k)$, let $(a, b, c, d, e) = (m_{40}, m_{31}, m_{22}, m_{13}, m_{04})$:
$$\Sigma_H = \begin{pmatrix} a & b & c \\ b & c & d \\ c & d & e \end{pmatrix}, \qquad Q = \begin{pmatrix} 0 & 0 & 1/2 \\ 0 & -1 & 0 \\ 1/2 & 0 & 0 \end{pmatrix}, \qquad D = h_{xx} h_{yy} - h_{xy}^2 = v^\top Q v.$$
By evenness of $dS(k)$, $\nabla h \perp\!\!\!\perp \nabla^2 h$. Moreover $\operatorname{tr}(\Sigma_H Q) = c/2 - c + c/2 = 0$ identically, yielding the two invariants and single dimensionless shape parameter:
$$H_4 = a e - 4 b d + 3 c^2 = \mathbb{E}[D^2] > 0,$$
$$\Delta_4 = a c e + 2 b c d - a d^2 - b^2 e - c^3 = \det\Sigma_H \ge 0,$$
$$\eta = \frac{27 \Delta_4^2}{H_4^3} \in [0, 1].$$
*(Invariance: any invertible spatial linear map $B$ scales $D$ by $(\det B)^2$, preserving $\eta$.)*

#### Characteristic Function & Expected Glint Count Density
$$\phi_D(t) = \det(I - 2it\Sigma_H Q)^{-1/2} = (1 + H_4 t^2 + 2i \Delta_4 t^3)^{-1/2}$$
(branch continuous from $1$ at $t=0$). The expected number of points per unit area attaining regular target slope $s \in \mathbb{R}^2$ is:
$$\rho(s) = p_{\nabla h}(s)\,\mathbb{E}|D| = p_{\nabla h}(s)\sqrt{H_4}\,c(\eta),$$
where $p_{\nabla h}(s) = \dfrac{1}{2\pi\sqrt{\det\Sigma_g}} \exp\!\left(-\tfrac12 s^\top \Sigma_g^{-1} s\right)$ with gradient covariance $\Sigma_g = \begin{pmatrix} m_{20} & m_{11} \\ m_{11} & m_{02} \end{pmatrix}$, and:
$$c(\eta) = \frac{2}{\pi} \int_0^\infty \frac{1 - \Re\,z^{-1/2}}{u^2}\,du, \qquad z(u) = 1 + u^2 + 2i\sqrt{\eta/27}\,u^3.$$
**Sharp universal bounds & monotonicity:**
$$\frac{2}{\pi} \approx 0.6366197724 \le c(\eta) \le \frac{2}{3} \approx 0.6666666667, \qquad c'(\eta) > 0\quad \forall\,\eta \in (0, 1).$$
Total span is `(2/3)/(2/π) - 1 = +4.7198%` (equivalently `1 - 3/π = 4.5070%` below the isotropic endpoint `2/3`).

**Exact derivative ($0 < \eta < 1$, $\theta = \arg z \in (0, \pi/2)$):**
$$c'(\eta) = \frac{1}{\pi\sqrt{27\eta}} \int_0^\infty \frac{u \sin(3\theta/2)}{|z|^{3/2}}\,du > 0.$$

#### Rationalized Cancellation-Free Integrand (for CPU Verify / Fixed-Node WGSL)
Factor out $u^2$ algebraically before taking the real part:
$$\frac{1 - z^{-1/2}}{u^2} = \frac{1 + 2i\sqrt{\eta/27}\,u}{\sqrt{z}\,(1 + \sqrt{z})}.$$
*(Verify: $z - 1 = u^2(1 + i b u)$ with $b = 2\sqrt{\eta/27}$, so $(1 - z^{-1/2})/u^2 = (z-1)/(u^2 \sqrt{z}(1+\sqrt{z})) = (1 + ibu)/(\sqrt{z}(1+\sqrt{z}))$ — finite and exact at $u = 0$!)*

#### Gaussian-Mixture Moment Accumulation (from `cook_03_kac_rice_check.py:101-116`)
For symmetric spectral pairs $(w_k, C_k, \pm\mu_k)$ with $C_k = \begin{pmatrix} a & b \\ b & c \end{pmatrix}$ and $\mu_k = (x, y)$:
$$\Sigma_g += w_k(C_k + \mu_k \mu_k^\top), \qquad m += w_k\begin{pmatrix} x^4 + 6 x^2 a + 3 a^2 \\ x^3 y + 3 x y a + 3(x^2 + a) b \\ x^2 y^2 + x^2 c + y^2 a + 4 x y b + a c + 2 b^2 \\ x y^3 + 3 x y c + 3(y^2 + c) b \\ y^4 + 6 y^2 c + 3 c^2 \end{pmatrix}.$$

#### Palm-Weighted Inverse-Determinant Tail Laws ($Y = 1/|D|$, $M = \mathbb{E}|D|$)
$$R(y) := y^3 f_Y(y) = \frac{f_D(1/y) + f_D(-1/y)}{M}, \qquad \mathbb{E}_{\mathrm{Palm}}[Y] = \frac{1}{M}.$$
- **Separable ($\eta = 0$, $H_4 = 1$, $M = 2/\pi$):**
  $$f_D(d) = \frac{K_0(|d|)}{\pi}, \qquad f_Y(y) = \frac{K_0(1/y)}{y^3} = \frac{\ln(2y) - \gamma + O(y^{-2}\ln y)}{y^3}, \qquad \gamma \approx 0.5772156649015329.$$
  *(Logarithmically divergent $R(y)$ — refutes universal $4/(3y^3)$.)*
- **Isotropic ($\eta = 1$, $q = m_{22} = 1/\sqrt{12}$ for $H_4 = 1$, $M = (2/3)\sqrt{H_4}$):**
  $$f_D(d) = \frac{e^{d/(2q)}}{2q\sqrt{3}}\,\operatorname{erfc}\!\left(\sqrt{\frac{3\max(d, 0)}{4q}}\right), \qquad R(\infty) = \frac{3}{H_4}.$$
  For unit-mean $W = MY$, $w^3 f_W(w) = M^2 R(w/M) \to 4/3$ (isotropic) vs $(4/\pi^2)[\ln(\pi w) - \gamma]$ (separable).

### 2.3 Numerical Stability Guards & WGSL Porting Contract

- **Zero shared memory / zero overrides / deterministic:** Pure ALU functions, `0 B` shmem, `0` `override`, `0` dynamic loops, `0` atomics.
- **Invariant guards (`f32` WGSL):**
  1. `let h4 = max(a * e - 4.0 * b * d + 3.0 * c * c, 0.0);` — require `h4 > 0.0` (and `det(Sigma_g) > 0.0`) before computing `eta` or `inv(Sigma_g)`; return `0.0` density on degenerate 1D/rank-1 spectra.
  2. `let delta4 = a * c * e + 2.0 * b * c * d - a * d * d - b * b * e - c * c * c;` — clamp `delta4 = max(delta4, 0.0)` and `let eta = clamp((27.0 * delta4 * delta4) / max(h4 * h4 * h4, 1e-30), 0.0, 1.0);` (guards against `f32`/`f64` overshoot such as `1 + 1e-12`).
  3. **Evaluating `c(eta)` in WGSL:** Do **not** run adaptive quadrature on GPU. `c(eta)` is smooth, strictly monotone, bounded in `[2/π, 2/3]`, with steeper slope near `η = 0` (`c'(1e-4) ≈ 0.1641` vs `c'(0.9999) ≈ 0.0185`). Either:
     - Store a tiny `const` table (e.g., 16–32 nodes spaced in `t = sqrt(eta)`) and linearly/Hermite interpolate — `0` loops, `0` branches, `< 1e-5` error (exact endpoints `2/π` at `0` and `2/3` at `1`); **or**
     - Use a fitted polynomial in `sqrt(eta)` verified offline in `f64` against the 105-node `cook_03_results.json` curve.
     *(The endpoints alone already bound any error to `≤ 4.72%`, so even a 17-entry `const` table gives sub-`1e-4` accuracy in ~5 ALU ops.)*
  4. **Overflow-free `iso_pdf(d, q)` guard:** Define `x = d / q`.
     - If `x <= 0.0`: `factor = exp(0.5 * x)`.
     - If `x > 0.0`: `factor = exp(-0.25 * x) * erfcx(sqrt(0.75 * x))` (prevents `exp(0.5 * x)` overflow; exact identity $e^{x/2}\operatorname{erfc}(\sqrt{3x/4}) = e^{-x/4}\operatorname{erfcx}(\sqrt{3x/4})$).
     - Return `factor / (2.0 * q * sqrt(3.0))`.
     - Note: WGSL has no builtin `erfcx`; use a standard rational approximation (e.g., Abramowitz & Stegun / Chebyshev) tested against the §2.4 table.
  5. **`K_0(d)` guard for `sep_pdf_D(d)`:** Clamp `d = max(abs(d), 1e-30)`. Use standard small-$d$ (`d <= 2.0`, log term `-ln(0.5 * d)`) and large-$d$ (`d > 2.0`, `exp(-d) / sqrt(d)` polynomial) piecewise series; verify against §2.4.
  6. **Gradient Gaussian exponent guard:** Require `det_g = m20 * m02 - m11 * m11 > 1e-30`; clamp exponent `>= -80.0` before `exp()`.
  7. **Note on `f32` precision for `H_4` and `Delta_4`:** Computing `a*e - 4*b*d + 3*c*c` and `ace + 2bcd - ad² - b²e - c³` suffers catastrophic cancellation for near-separable or strongly rotated high-aspect spectra (e.g., `stretched_isotropic` has `m40 = 221.70` vs `m04 = 0.00338`). **Normalize frequency coordinates offline** (whiten or scale $k_x, k_y$ by $m_{20}^{-1/2}, m_{02}^{-1/2}$) before packing spectral moments for `f32` shaders, since $\eta$ is affine-invariant!

### 2.4 Exact `f64` Reference Test Vectors (`cook_03_results.json`)

#### Named Spectra Verification Table
| Spectrum | `H_4` | `Delta_4` | `eta` | `c` (exact quad) | `c` (2M MC) | `z` (SE) |
|---|---:|---:|---:|---:|---:|---:|
| `isotropic` | `1.0000000000000004` | `0.19245008972987535` | `0.9999999999999996` | `0.6666666666666667` | `0.6663518895914278` | `-0.598` |
| `separable` | `1.0` | `0.0` | `0.0` | `0.6366197723675815` | `0.637180712651131` | `+1.029` |
| `near_separable` | `1.0060119999999997` | `0.001006008` | `2.6838432634261223e-05` | `0.6366252750855372` | `0.637859960093045` | `+2.255` |
| `stretched_isotropic` | `1.0000000000000004` | `0.19245008972987535` | `0.9999999999999996` | `0.6666666666666667` | `0.6661771050456214` | `-0.929` |
| `strongly_anisotropic` | `75.17942099999999` | `97.80765686999999` | `0.607872566470574` | `0.6585576973874994` | `0.6583704633266749` | `-0.352` |
| `rotated` (0.61 rad) | `75.17942099999891` | `97.80765686996165` | `0.6078725664701236` | `0.6585576973874895` | `0.6592276876518915` | `+1.260` |
| `bimodal` | `22.14844799999996` | `15.61019686399996` | `0.6055508609548556` | `0.6585034177803953` | `0.6586125089147744` | `+0.205` |

#### `c(eta)` & `c'(eta)` Reference Curve (21 Exact `f64` Nodes)
| `eta` | `c(eta)` | `c'(eta)` |
|---:|---:|---:|
| `0` | `0.636619772367581` | `—` (`2/π` endpoint) |
| `1e-4` | `0.636637950052355` | `0.164100463595550` |
| `1e-3` | `0.636760886031138` | `0.123485038035496` |
| `0.01` | `0.637627510992463` | `0.083448959118459` |
| `0.05` | `0.640291106769566` | `0.056905901500321` |
| `0.10` | `0.642839122980194` | `0.046344266718815` |
| `0.20` | `0.646923672262460` | `0.036620278440689` |
| `0.25` | `0.648678691913250` | `0.033707997730642` |
| `0.30` | `0.650304731237309` | `0.031416760443074` |
| `0.40` | `0.653264165896707` | `0.027972584543591` |
| `0.50` | `0.655929609557211` | `0.025452507223121` |
| `0.60` | `0.658373265164322` | `0.023495559359672` |
| `0.70` | `0.660641165356961` | `0.021914354625908` |
| `0.75` | `0.661719488144628` | `0.021228725700725` |
| `0.80` | `0.662764982069034` | `0.020599804250535` |
| `0.90` | `0.664767698912025` | `0.019483165473184` |
| `0.95` | `0.665729232655193` | `0.018984100843402` |
| `0.99` | `0.666481029380824` | `0.018609139556066` |
| `0.999` | `0.666648143645132` | `0.018527526540287` |
| `0.9999` | `0.666664814769802` | `0.018519418783881` |
| `1` | `0.666666666666667` | `—` (`2/3` endpoint) |

#### Exact Palm Tail Reference Table (`H_4 = 1`, `d = 1/y`)
| `y` | `sep_pdf_D(d)` | `sep_pdf_Y(y)` | `iso_pdf_D(+d)` | `iso_pdf_D(-d)` | `iso_pdf_Y(y)` | `sep R(y)` | `ln(2y)-γ` | `iso R(y)` | `iso unit-mean` |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `1` | `1.340162410169942e-01` | `4.210244382407082e-01` | `1.279492799381043e-01` | `1.769212063177643e-01` | `4.573057293838028e-01` | `0.421024438241` | `0.115931515658` | `0.457305729384` | `0.203246990837` |
| `3` | `4.063494245299019e-01` | `4.728090247753999e-02` | `3.351524645204831e-01` | `5.613839137989283e-01` | `4.980757657330064e-02` | `1.276584366894` | `1.214543804327` | `1.344804567479` | `0.597690918880` |
| `10` | `7.725600650131028e-01` | `2.427069024702017e-03` | `5.600777454980351e-01` | `8.409651313930471e-01` | `2.101564315336624e-03` | `2.427069024702` | `2.418516608652` | `2.101564315337` | `0.934028584594` |
| `100` | `1.502818872703400e+00` | `4.721244730161095e-06` | `8.340055815032182e-01` | `9.828286296359545e-01` | `2.725251316708759e-06` | `4.721244730161` | `4.721101701647` | `2.725251316709` | `1.211222807426` |
| `1e3` | `2.235709582697377e+00` | `7.023688800562383e-09` | `9.441687195001032e-01` | `9.982694483267806e-01` | `2.913657251740326e-09` | `7.023688800562` | `7.023686794641` | `2.913657251740` | `1.294958778551` |
| `1e4` | `2.968644551289440e+00` | `9.326271913450272e-12` | `9.819838099762914e-01` | `9.998268099183771e-01` | `2.972715929842003e-12` | `9.326271913450` | `9.326271887635` | `2.972715929842` | `1.321207079930` |
| `1e5` | `3.701580142051979e+00` | `1.162885698094436e-14` | `9.942657724586739e-01` | `9.999826796419234e-01` | `2.991372678150896e-15` | `11.628856980944` | `11.628856980629` | `2.991372678151` | `1.329498968067` |
| `1e6` | `4.434515740832095e+00` | `1.393144207362641e-17` | `9.981829469902082e-01` | `9.999982679506925e-01` | `2.997271822411351e-18` | `13.931442073626` | `13.931442073623` | `2.997271822411` | `1.332120809961` |

---

## Part 3 — WGSL Porting Checklist

1. **Zero `var<workgroup>` (`0 B` shmem)**, **zero `override`**, **zero `enable f16;`**, **zero atomics**, **zero dynamic loops** (`det: true` by construction).
2. **`stdlib/materials/micro_cavity_transport.wgsl`:**
   - Port directly from Lane 7's Naga-validated [micro_cavity_136b.wgsl](file:///Users/nicholasbardy/git/loft/out/astra_ultra_cook_6/lane_7_bioskin_pt_and_cavity/micro_cavity_136b.wgsl) (`array<u32, 34>` via `unpack2x16float`, cancellation-free diagonal, Cholesky `L U = Z`, `S = U^T U`).
   - Require Lane 7's `project()` on all baked templates so `0` negative `f16` diagonals exist.
   - Verify against §1.5 `Grooves_0_2D` `u32[34]` test vector (`f32` vs `f64` `project()` error `< 1e-5 pp`, decoded white-furnace residual `< 1e-7`).
   - Keep `20×20` Gram certificate $K$ strictly offline in baker/verify tools.
3. **`stdlib/materials/kac_rice_glints.wgsl`:**
   - Implement `kac_rice_invariants(m4: array<f32, 5>)`, `kac_rice_c(eta: f32)` (fixed `const` table + exact endpoints `2/π`, `2/3`), `kac_rice_density(slope: vec2f, cov_g: vec3f, m4: array<f32, 5>)`, `kac_rice_iso_pdf(d: f32, q: f32)` (with `erfcx` guard), and `kac_rice_sep_pdf(d: f32)` (with `K_0` small/large guards).
   - Pre-normalize frequencies offline to protect `f32` `H_4` / `Delta_4` against cancellation.
   - Document Gardashov (2011) attribution and non-Gaussian / finite-pixel caveats in the module header.
   - Verify against §2.4 7-spectrum table, 21-point `c(eta)` table, and 8-point `tail_H4_one` table.
4. **No Rust core changes:** `0 LOC` added to `crates/`.
