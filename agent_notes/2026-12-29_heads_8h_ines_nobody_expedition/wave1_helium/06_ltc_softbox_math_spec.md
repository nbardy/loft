# 06 — Nobody LTC Two-Zone Softbox & `2×5` Rim Math Specification + CPU Verification Receipt

> **Lane:** Helium-H06 (8-Hour Human Heads Expedition, Wave 1)  
> **Mode:** Read-only on source code. Spec + standalone CPU Python verification script.  
> **Sources audited:** `/tmp/ediz_nobody_repo` @ `285b40c7970913da2d9d978711de83ea645ffe45`  
> - `src/cizici/ltc.ts` (lines 1–59)  
> - `src/cizici/ltc_tablo.ts` (lines 1–2, `1024 × float32` base64)  
> - `src/cizici/temel.wgsl` (lines 1–61)  
> - `src/cizici/yuzey.wgsl` (lines 19, 119–120, 142–156, 195–197)  
> - `src/cizici/studyo.ts` (lines 1–56)  
> - `src/cizici/cizici.ts` (line 101, `ltcT` upload; lines 257–262, `I.alan` packing)  
> **Cross-checked against:** `agent_notes/2026-12-28_nobody_deep_study/{02,05,07}*.md`  
> **Verification script:** [`out/expedition_8h_heads/verify_ltc_math.py`](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/verify_ltc_math.py)  
> **JSON receipt:** [`out/expedition_8h_heads/verify_ltc_math.json`](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/verify_ltc_math.json)  
> **Run command:** `uv run --offline --with numpy python out/expedition_8h_heads/verify_ltc_math.py` (24.13 s, exit 0)

---

## Executive Summary

1. **Exact `16×16` `rgba16float` LTC LUT parity:** Our Python port of `ltc.ts:ltcTablo()` reproduces Nobody's shipped binary `LTC_TABLO` (`ltc_tablo.ts`) with **`0.000e+00` max error** across all 512 `m` and 512 `b` floats. `f16` texture packing introduces at most `4.222e-04` (`m`) and `2.413e-04` (`b`), causing `< 0.1%` shading difference vs `f32`.
2. **Loop-free `dortgen()` & `kenarK()` exactness:** `dortgen()` matches a Sutherland–Hodgman array clipper to **`1.110e-16`** across 500 random quads (all vertex-count cases `{0,1,2,3,4}`) and **`0.000e+00`** on 5 exact `z == 0` horizon edge cases. Heitz's rational fit `kenarK(x)` has max abs error **`2.262e-07`** (max rel `1.421e-06`) on `[-0.9999, 0.9999]`. `π · kareler(acos)` matches closed-form `cepheE` to **`≤ 2.22e-16`** on all 3 `HEYKEL` lights.
3. **Two genuine findings on Nobody's `l == 2u` Rim override & `2×5` quadrature:**
   - **Finding A (`+13.78%` constant flux bias in `2×5` `kutuPay`):** The `2×5` midpoint grid places all 10 points at `c.x = ±0.50`, which lies *strictly inside* the inner core's `|c.x| < 0.55` threshold. Therefore **6/10 points receive weight `1.0`** and **4/10 receive `0.65`**, giving mean weight **`0.860000`** vs the exact continuous nested-box mean `0.65 + 0.35 × 0.55² =` **`0.755875`** (**`+13.78%`** systematic bias across the entire rim sweep).
   - **Finding B (Why LTC fails on the narrow rim strip light — both under- and over-prediction):** On forward-of-silhouette rim angles (`az=55°`, `N·V=0.57`), LTC **under-predicts by `−40.5%` to `−51.9%`** (confirming Nobody's *"40–60% short"* comment). At extreme grazing silhouettes (`az=75°..88°`, `N·V=0.26..0.03`, and back-edge), LTC **over-predicts by `+44%` to `+215%`**. Isolating `F0 = 1.0` vs `F0 = 0.028` proves the primary culprit is the **decoupled directional Fresnel approximation** `F0·alb + (1 − F0)·S5`, which cannot track the correlation between `F_Schlick(V·H)` and a narrow strip box at grazing phase angles.
4. **Key & Fill softboxes are highly accurate under LTC:** On representative forehead/cheek normals at skin roughnesses `α ∈ [0.20, 0.52]`, LTC `f16` matches 128² stratified / 100k MC ground truth within **`+0.2%` to `+5.4%`** (worst `+11.4%` at `α=0.52` cheek).

---

## 1. Exact `16×16` LTC `rgba16float` LUT Specification (`ltc.ts`, `cizici.ts`, `yuzey.wgsl`)

### 1.1 Table Dimensions, Domain & Texture Packing

| Constant | Value | Meaning |
|---|---:|---|
| `na` | `8` | Roughness rows per half-table |
| `nt` | `16` | View-angle columns |
| `a0`, `a1` | `0.05`, `0.7` | Direct GGX roughness `α` range (log-spaced; `a1/a0 = 14.0`) |
| Texture size | `16 × 16` | `rgba16float` (`2,048 B` on GPU; `4,096 B` raw `float32` in `ltc_tablo.ts`) |
| Rows `0..7` (`k=0`) | `m` | Normalized inverse LTC matrix `[T00, T02, T20, T22] / T11` |
| Rows `8..15` (`k=1`) | `b` | Directional GGX albedo `[alb, S5, 0.0, 1.0]` |

**Grid parameterization (`ltc.ts:43–45`):**
- Row `j ∈ {0, …, 7}` (fitted in reverse order `j = 7 → 0`, warm-starting from the rougher neighbor):
  $$\alpha_j = 0.05 \cdot 14^{\,j / 7}$$
- Column `i ∈ {0, …, 15}`:
  $$x_i = \frac{i}{15}, \qquad c_i = \max(1 - x_i^2,\, 0.02), \qquad \mathbf{v}_i = \big(\sqrt{1 - c_i^2},\; 0,\; c_i\big)$$

> **Note:** Corneal/wet-film lobes with `α < 0.05` clamp to row `0`; broad lobes with `α > 0.70` clamp to row `7`.

### 1.2 Target BRDF (`ltc.ts:10–14`)

Height-correlated Smith G2 × GGX NDF × projected cosine (`l.z > 0`, unit Fresnel):
$$\Lambda_a(\mu) = \sqrt{\alpha^2 + (1 - \alpha^2)\mu^2}, \qquad G(\mathbf{v}, \mathbf{l}) = \frac{0.5}{l_z \Lambda_a(v_z) + v_z \Lambda_a(l_z)}$$
$$D(\mathbf{h}) = \frac{\alpha^2}{\pi \big(h_z^2(\alpha^2 - 1) + 1\big)^2}, \qquad f_0(\mathbf{v}, \mathbf{l}) = D(\mathbf{h})\, G(\mathbf{v}, \mathbf{l})\, l_z$$
$$p_{\text{NDF}}(\mathbf{l}) = \frac{D(\mathbf{h})\, h_z}{4 (\mathbf{v} \cdot \mathbf{h})}$$

*(Note: `G(v, l)` already folds the `1/(4 v_z l_z)` microfacet denominator into `0.5 / (l_z Λ_v + v_z Λ_l)` — standard Heitz 2014 identity: `G2/(4 v_z l_z) = 0.5 / (l_z Λ_v + v_z Λ_l)`.)*

### 1.3 Directional Albedo & Mean Lobe Direction (`K = 40`, `1,600` samples)

For midpoint grid $u_1 = (g + 0.5)/40$, $u_2 = (h + 0.5)/40$, sample $\mathbf{l}$ by reflecting $\mathbf{v}$ across GGX NDF half-vector $\mathbf{h}$ ($\tan\theta_h = \alpha\sqrt{u_1/(1-u_1)}$, $\phi = 2\pi u_2$). With $w = \frac{f_0(\mathbf{v}, \mathbf{l})}{p_{\text{NDF}}(\mathbf{l}) \cdot 40^2}$ for $p_{\text{NDF}} > 0$ and $f_0 > 0$:
$$\text{alb} = \sum w, \qquad S_5 = \sum w (1 - \mathbf{v}\cdot\mathbf{h})^5, \qquad \mathbf{z} = \begin{cases} (0, 0, 1) & i = 0 \\ \text{normalize}\!\left(\sum w l_x,\; 0,\; \sum w l_z\right) & i > 0 \end{cases}$$

### 1.4 Transformed Clamped Cosine `Lob` & Inverse Matrix Packing

In the view plane ($xz$), with $\mathbf{Y} = (0, 1, 0)$ and $\mathbf{X} = (z_z, 0, -z_x)$ (right-handed orthonormal basis, $\det[\mathbf{X}\,\mathbf{Y}\,\mathbf{Z}] = 1$):
$$M = [\mathbf{X}\;\mathbf{Y}\;\mathbf{Z}] \begin{bmatrix} a & 0 & c \\ 0 & b & 0 \\ 0 & 0 & 1 \end{bmatrix}, \qquad T = M^{-1} = \begin{bmatrix} T_{00} & 0 & T_{02} \\ 0 & 1/b & 0 \\ T_{20} & 0 & T_{22} \end{bmatrix}$$
$$g_{\text{LTC}}(\mathbf{l}) = \frac{\max(0,\, (T\mathbf{l})_z)}{\pi |\det M|\, \|T\mathbf{l}\|^4}$$

Stored texel in row `j`, col `i`:
- `m[j, i]` = `(T00 / T11, T02 / T11, T20 / T11, T22 / T11)` = `(t.x, t.y, t.z, t.w)` where `T11 = 1 / b`.
- `b[j, i]` = `(alb, S5, 0.0, 1.0)`.

### 1.5 Fitting Objective & Optimizer (`ltc.ts:26–39`)

- **Multiple-importance objective (`N = 14`, `2 × 196` midpoint samples):** draw $\mathbf{l}$ from both `q.orn(u1, u2)` (transformed cosine importance sample) and `orn(v, a, u1, u2)` (GGX NDF sample). With $g = \text{alb} \cdot g_{\text{LTC}}(\mathbf{l})$ and $t = g_{\text{LTC}}(\mathbf{l}) + p_{\text{NDF}}(\mathbf{l})$:
  $$E(a, b, c) = \frac{1}{14^2} \sum \mathbf{1}_{t>0} \frac{|f_0(\mathbf{v}, \mathbf{l}) - g|^3}{t}$$
- **Optimizer:** Nelder–Mead simplex (`max_iter = 90`, initial simplex offset `d = 0.05`, stop when `E_worst - E_best < 1e-6 * E_best`). Constraints: `a, b >= 1e-3`; at `i = 0`, `b = a` and `c = 0`. Warm start: `[1, 1, 0]` at `(j=7, i=0)`, previous `p` across `i`, and `p0 = [a, a, 0]` across `j`.

### 1.6 Runtime Lookup & Matrix Reconstruction (`yuzey.wgsl:19, 156`)

```wgsl
fn ltcOku(k: f32, nv: f32, a: f32) -> vec4f {
  return textureSampleLevel(
    ltcT, orn,
    (vec2f(sqrt(max(0.0, 1.0 - nv)) * 15.0,
           8.0 * k + clamp(log(a / 0.05) / log(14.0), 0.0, 1.0) * 7.0) + 0.5) / 16.0,
    0.0
  );
}
// Build tangent-to-local basis (rows: tx, cross(N, tx), N) with nv = max(dot(N, V), 0.02)
let tx = normalize(V - N * dot(V, N) + vec3f(1e-6, 0.0, 0.0));
let cw = transpose(mat3x3f(tx, cross(N, tx), N));
let t = ltcOku(0.0, nv, a);
let b = ltcOku(1.0, nv, a);
// WGSL column-major => rows are (t.x, 0, t.y), (0, 1, 0), (t.z, 0, t.w) — matches T / T11 exactly.
let M = mat3x3f(vec3f(t.x, 0.0, t.z), vec3f(0.0, 1.0, 0.0), vec3f(t.y, 0.0, t.w));
let spec = (F0 * b.x + (1.0 - F0) * b.y) * karelerD(I, P, M * cw);
```

> **Implementation note for Loft:** Row `7` (`k=0, a=0.7`) and Row `8` (`k=1, a=0.05`) are sampled at exact texel centers (`v = 7.5/16` and `v = 8.5/16`), so linear filtering **never** bleeds across the `m`/`b` seam. Always clamp `a` into `[0.05, 0.7]` inside `ltcOku` (Nobody does this via `clamp(..., 0.0, 1.0)`). Also guard `tx` when `N ≈ ±(1, 0, 0)` (rare in portrait, trivial to guard with a Duff 2017 fallback in `stdlib/`).

---

## 2. Exact Loop-Free Clipped Spherical Quad Integral `dortgen` (`temel.wgsl:13–21`)

### 2.1 Edge Integral Kernel `kenarK(x)`

Approximates $\frac{\arccos(x)}{2\pi\sqrt{1 - x^2}}$ (Heitz et al. 2016 rational fit):
$$p(y) = \frac{0.8543985 + (0.4965155 + 0.0145206\,y)\,y}{3.4175940 + (4.1616724 + y)\,y}, \qquad y = |x|$$
$$K(x) = \begin{cases} p(y) & x > 0 \\ \dfrac{0.5}{\sqrt{\max(1 - x^2,\, 10^{-7})}} - p(y) & x \le 0 \end{cases}$$

For two unit corner vectors $\mathbf{a}, \mathbf{b}$ and hemisphere normal $\mathbf{n}$:
$$\operatorname{kenarN}(\mathbf{a}, \mathbf{b}, \mathbf{n}) = \big((\mathbf{a} \times \mathbf{b}) \cdot \mathbf{n}\big)\, K(\mathbf{a} \cdot \mathbf{b})$$

### 2.2 Loop-Free Horizon Clipping (`dortgen`)

Given unit quad vertices $(\mathbf{a}, \mathbf{b}, \mathbf{c}, \mathbf{d})$ in CCW order viewed from `P` (`cross(a, b) · n > 0`), let $z = (\mathbf{n}\cdot\mathbf{a}, \mathbf{n}\cdot\mathbf{b}, \mathbf{n}\cdot\mathbf{c}, \mathbf{n}\cdot\mathbf{d})$:
1. If all $z_i \le 0$: return `0.0`.
2. If all $z_i > 0$: return $\max(0,\; \text{kenarN}(a,b) + \text{kenarN}(b,c) + \text{kenarN}(c,d) + \text{kenarN}(d,a))$.
3. Otherwise, track a scalar sum `t = 0` and the two horizon crossing points `gir` (entry, `≤0 → >0`) and `cik` (exit, `>0 → ≤0`). For each directed edge $(\mathbf{v}_a, z_a) \to (\mathbf{v}_b, z_b)$:
   - If $z_a \le 0 \land z_b \le 0$: skip.
   - If exactly one is $\le 0$, compute the exact plane intersection:
     $$\mathbf{h} = \operatorname{normalize}\big(\mathbf{v}_a |z_b| + \mathbf{v}_b |z_a|\big) \qquad (\mathbf{n}\cdot\mathbf{h} \equiv 0)$$
     - If $z_a \le 0$: `p = h; gir = h;`
     - Else: `q = h; cik = h;`
   - Accumulate `t += kenarN(p, q, n)`.
4. Close the clipped spherical polygon along the horizon arc: return $\max(0,\; t + \operatorname{kenarN}(\text{cik}, \text{gir}, \mathbf{n}))$.

**Return value:** normalized cosine-weighted solid angle $\frac{E}{\pi L} \in [0, 1]$. For Lambertian irradiance, multiply by $\pi$. Notice the WGSL comment: keeping the 4 calls unrolled (no dynamic array indexing) cuts register pressure in half on GPU, and `karelerD` uses a `for (i = 0..1)` loop around `dortgen` to halve WGSL compile time (except in `agizZar`).

---

## 3. Two-Zone Nested Softbox Weights & Normalization (`studyo.ts`, `temel.wgsl`)

A softbox is modeled as two concentric emitters sharing center $\mathbf{m}$ and half-edge vectors $\mathbf{u}$ (`width / 2`), $\mathbf{v}$ (`height / 2`), full area `I.alan = 4 |u| |v| = width · height`:
- **Outer box:** weight **`0.65`**, corners $\mathbf{m} \pm \mathbf{u} \pm \mathbf{v}$.
- **Inner hot core:** weight **`0.35`**, half-edges $0.55\,\mathbf{u},\; 0.55\,\mathbf{v}$ (area fraction **`0.55² = 0.3025`**).
- **Pointwise radiance multiplier** (`temel.wgsl:34`):
  $$\operatorname{kutuPay}(\mathbf{q}) = \begin{cases} 1.0 & |q_x| < 0.55 \;\land\; |q_y| < 0.55 \\ 0.65 & \text{otherwise} \end{cases}$$
- **Exact mean weight across the outer rectangle:**
  $$\bar{w}_{\text{exact}} = 0.65 \cdot 1.0 + 0.35 \cdot 0.55^2 = 0.65 + 0.105875 = \mathbf{0.755875}$$
- **Closed-form frontal normalization (`studyo.ts:13–15`):**
  For $x = w/(2d)$, $y = h/(2d)$, $p = \sqrt{1+x^2}$, $q = \sqrt{1+y^2}$:
  $$F_{\text{rect}}(w, h, d) = 2\!\left[\frac{x}{p}\arctan\!\frac{y}{p} + \frac{y}{q}\arctan\!\frac{x}{q}\right]$$
  $$F_{\text{nested}} = 0.65\,F_{\text{rect}}(w, h, d) + 0.35\,F_{\text{rect}}(0.55w, 0.55h, d), \qquad L = \frac{E_{\text{target}}}{F_{\text{nested}}}$$

**Default `HEYKEL` rig (`studyo.ts:24`, neutral camera `[0, 0]`, `HEDEF = [0, -0.01, 0.05]` m):**

| Light | `w × h` (m) | `dist` (m) | `az, el` | `E / π` | `T` (K) | `F_nested` | Area `I.alan` (m²) | Shadow views | Flag `siper` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **Key (`l=0`)** | `1.25 × 2.10` | `1.30` | `−44°, +43°` | `1.00` | `5600` | `0.786754` | `2.625` | `4×4` (`1024²`) | `0` |
| **Fill (`l=1`)** | `3.60 × 2.40` | `1.70` | `+87°, +15°` | `0.13` | `5600` | `1.201213` | `8.640` | `4×2` (`512²`) | `0` |
| **Rim (`l=2`)** | `0.30 × 1.40` | `1.40` | `+129°, +27°` | `0.14` | `5450` | `0.141009` | `0.420` | `2×4` (`512²`) | `0.052 m` |

Light normal: $\mathbf{n}_L = \operatorname{normalize}(\mathbf{v} \times \mathbf{u}) = -\mathbf{d}$ (points from light toward `HEDEF`).

---

## 4. Fixed `2×5` GGX Grazing Rim Quadrature (`yuzey.wgsl:154–156`)

For `l == 2u` (the narrow `0.30 × 1.40 m` rim strip box), Nobody skips LTC and evaluates 10 fixed midpoint samples:
```wgsl
var t = 0.0;
for (var j = 0; j < 10; j++) {
  let c = vec2f(f32(j % 2) - 0.5, 0.4 * f32(j / 2) - 0.8);
  let q = I.m + c.x * I.u + c.y * I.v - P;
  let r2 = dot(q, q);
  let L = q / sqrt(r2);
  let k = kutuPay(c) * max(dot(-L, nL), 0.0) / r2;
  // Evaluates dual-lobe GGX * Schlick Fresnel * k
  ...
}
par += arkaP(l, uv) * I.L * sqrt(ki) * t * I.alan / 10.0 * Vh[l];
```
- **Sample coordinates:** `c.x ∈ {-0.5, +0.5}`, `c.y ∈ {-0.8, -0.4, 0.0, +0.4, +0.8}` (exact 2×5 uniform midpoints on `[-1, +1]²`).
- **Measured `+13.78%` core-weight bug:** Because `|c.x| = 0.50 < 0.55`, **zero** samples fall in the outer `x`-margin!
  - `6` samples (`c.y ∈ {-0.4, 0.0, +0.4}`) get `kutuPay = 1.0`.
  - `4` samples (`c.y ∈ {-0.8, +0.8}`) get `kutuPay = 0.65`.
  - Mean weight = `(6×1.0 + 4×0.65)/10 = 0.860000` vs exact `0.755875` → **`+13.78%` constant flux overestimate**.
- **Clean Loft fix:** Replace `kutuPay(c)` inside the fixed `2×5` strip integrator with the **exact area-normalized weight** (multiply `kutuPay(c)` by `0.755875 / 0.860000 = 0.878924`), OR integrate the two nested quads directly (`0.65` × 2×5 outer + `0.35 × 0.55²` × 2×3 inner) — or better yet, evaluate OpenPBR/GGX with a `2×5` quadrature on the **outer** zone and `1×3` on the **inner** zone (`0.65/10` and `0.35*0.3025/3`), giving exact flux conservation (`0.00%` mean bias).

---

## 5. CPU Verification Receipt (`verify_ltc_math.py`)

### 5.1 Core Math Checks

| Verification Test | Metric | Measured Result | Status |
|---|---|---:|---|
| `ltcTablo()` port vs shipped `LTC_TABLO` (`m`, rows `0..7`) | Max / mean abs err | **`0.000e+00` / `0.000e+00`** | EXACT |
| `ltcTablo()` port vs shipped `LTC_TABLO` (`b`, rows `8..15`) | Max / mean abs err | **`0.000e+00` / `0.000e+00`** | EXACT |
| `rgba16float` quantization (`m` / `b`) | Max abs err | `4.222e-04` / `2.413e-04` | PASS |
| `kenarK(x)` vs exact $\arccos(x)/(2\pi\sqrt{1-x^2})$ on `[-0.9999, 0.9999]` | Max abs / max rel | `2.262e-07` / `1.421e-06` | PASS |
| `dortgen(acos)` vs Sutherland–Hodgman (500 random quads) | Max abs err | **`1.110e-16`** | EXACT |
| `dortgen(kenarK)` vs Sutherland–Hodgman (500 random quads) | Max abs err | `2.290e-07` | PASS |
| `dortgen(acos)` on 5 exact `z == 0` horizon edge cases | Max abs err | **`0.000e+00`** | EXACT |
| `π·kareler(acos)` vs `cepheE` (Key / Fill / Rim) | Max abs err | `1.11e-16` / `2.22e-16` / `0.00e+00` | EXACT |
| Random 100k MC vs 128² stratified grid (3 tough cases) | `z`-score | `−1.46`, `−1.31`, `−1.63` | PASS |
| `2×5` rim midpoint mean weight vs exact `0.755875` | Bias | `0.860000` (**`+13.78%`**) | BUG FOUND |

### 5.2 Key, Fill & Rim: LTC (`f16`) & `2×5` vs 128² Ground Truth (`F0 = 0.028`)

| Case | `α` | `N·V` | `N·L_m` | MC/Grid ref | LTC `f16` | LTC err | `2×5` rim | `2×5` err |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Key forehead | `0.20` | `0.86` | `0.88` | `0.01754` | `0.01778` | **`+1.4%`** | — | — |
| Key forehead | `0.32` | `0.86` | `0.88` | `0.01161` | `0.01200` | **`+3.4%`** | — | — |
| Key forehead | `0.52` | `0.86` | `0.88` | `0.00612` | `0.00639` | **`+4.4%`** | — | — |
| Key cheek | `0.20` | `0.79` | `0.79` | `0.00448` | `0.00458` | **`+2.3%`** | — | — |
| Key cheek | `0.32` | `0.79` | `0.79` | `0.00460` | `0.00485` | **`+5.4%`** | — | — |
| Key cheek | `0.52` | `0.79` | `0.79` | `0.00378` | `0.00421` | `+11.4%` | — | — |
| Fill cheek | `0.20` | `0.64` | `0.80` | `0.02729` | `0.02758` | **`+1.0%`** | — | — |
| Fill cheek | `0.32` | `0.64` | `0.80` | `0.02029` | `0.02054` | **`+1.2%`** | — | — |
| Fill cheek | `0.52` | `0.64` | `0.80` | `0.01179` | `0.01181` | **`+0.2%`** | — | — |
| Rim temple | `0.20` | `0.37` | `0.54` | `0.01386` | `0.01683` | `+21.4%` | `0.01697` | `+22.4%` |
| Rim temple | `0.32` | `0.37` | `0.54` | `0.00816` | `0.00861` | `+5.6%` | `0.00960` | `+17.7%` |
| Rim temple | `0.52` | `0.37` | `0.54` | `0.00375` | `0.00278` | **`−26.0%`** | `0.00437` | `+16.5%` |
| Rim jawline | `0.20` | `0.32` | `0.43` | `0.00289` | `0.00371` | `+28.4%` | `0.00284` | `−1.7%` |
| Rim jawline | `0.32` | `0.32` | `0.43` | `0.00286` | `0.00367` | `+28.3%` | `0.00306` | `+7.1%` |
| Rim grazing (`nv=.2`) | `0.20` | `0.20` | `0.64` | `0.00585` | `0.00983` | **`+67.9%`** | `0.00659` | `+12.6%` |
| Rim grazing (`nv=.2`) | `0.32` | `0.20` | `0.64` | `0.00575` | `0.00966` | **`+68.0%`** | `0.00657` | `+14.3%` |
| Rim back-edge | `0.32` | `−0.51` | `0.97` | `0.00078` | `0.00247` | **`+215.0%`** | `0.00090` | `+15.2%` |

*(Note: when `N·L_m < 0` on Key/Fill grazing 70–75°, the residual true integral is tiny `~1e-5` from the near edge of the softbox; LTC under-predicts that tiny tail by `87–100%`.)*

### 5.3 Grazing Rim Tail Sweep & Diagnostic (`Rim 0.3×1.4 m @ 1.4 m`)

| Normal az | `N·V` | `α=0.20` LTC% / `2×5`% | `α=0.32` LTC% / `2×5`% | `α=0.52` LTC% / `2×5`% |
|---:|---:|---:|---:|---:|
| `55°` | `0.57` | **`−40.5%`** / `+13.8%` | **`−45.5%`** / `+15.3%` | **`−51.9%`** / `+15.9%` |
| `65°` | `0.42` | `−1.8%` / `+11.7%` | `−14.0%` / `+14.0%` | `−34.8%` / `+15.2%` |
| `70°` | `0.34` | `+29.9%` / `+11.5%` | `+13.8%` / `+13.5%` | `−18.6%` / `+14.9%` |
| `75°` | `0.26` | `+52.9%` / `+11.3%` | `+44.0%` / `+13.3%` | `+2.7%` / `+14.8%` |
| `80°` | `0.17` | `+68.1%` / `+11.8%` | `+75.1%` / `+13.3%` | `+31.6%` / `+14.6%` |
| `84°` | `0.10` | `+67.0%` / `+12.4%` | `+90.9%` / `+13.5%` | `+54.5%` / `+14.6%` |
| `88°` | `0.03` | `+64.6%` / `+12.9%` | **`+102.7%`** / `+13.7%` | `+77.0%` / `+14.6%` |

**Fresnel isolation diagnostic (`N_graz = normalize(0.96, 0.20, 0.20)`, `N·V = 0.20`):**

| `α` | LTC err (`F0 = 0.028`) | LTC err (`F0 = 1.0`, zero Fresnel bias) | `2×5` err (`F0 = 0.028`) |
|---:|---:|---:|---:|
| `0.10` | `+55.7%` | **`−49.2%`** | `+9.7%` |
| `0.20` | `+67.9%` | **`−19.1%`** | `+12.6%` |
| `0.32` | `+68.0%` | `+15.0%` | `+14.3%` |
| `0.52` | `+21.9%` | `+17.4%` | `+15.1%` |

- `LTC f16` vs `LTC f32` differs by `≤ 0.1%` across all rows — quantization is **not** the error source.
- On the wide Key forehead at smooth oil roughnesses (`α = 0.055 / 0.090`), `2×5` quadrature collapses to **`−65.0%` / `−34.7%`**, while LTC stays **`+0.6%` / `+0.7%`**. Keep LTC for Key/Fill and fixed strip quadrature **only** for the narrow Rim box.

### 5.4 Directional Albedo `[alb, S5]` & Doc 05 §2.3B Cross-Check

- **`[alb, S5]` (`α = 0.32, F0 = 0.028` vs 128² NDF IS):** `F_int` error is `−0.15%` (`nv=1.0`), `+0.27%` (`0.7`), `+2.10%` (`0.4`), `+2.25%` (`0.2`), `−1.90%` (`0.05`).
- **Doc 05 §2.3B (`r=0.30 ⇒ α=0.09, F0=0.028`, on-axis Key `1.25×2.10 m @ 1.30 m`):** Point peak **`0.190442`** (matches Doc 05 to 6 digits); nested box center `0.030881` (MC) / `0.031068` (LTC, `+0.6%`), `15°` short tilt `0.007499` / `0.007676`, `15°` long tilt `0.020240` / `0.020373` (**`2.70×`** anisotropy ratio verified).

---

## 6. Transfer Guidance for Loft (`stdlib/`)

1. **Port `ltc.ts` + `dortgen` + `kareler` verbatim to `stdlib/`** (`0 LOC` in `crates/`), keeping the `16×16` `rgba16float` LUT (`2 KiB`) — **or** upgrade to a `32×32` LUT only if testing very smooth cornea/wet film (`α < 0.05`, which clamps in Nobody).
2. **Use LTC for Key & Fill softboxes** (`< 5.4%` error on skin, `~6×` peak fix vs point lights).
3. **For the narrow Rim strip box (`0.3×1.4 m`), use exact-normalized `2×5` quadrature** (multiply `kutuPay` by `0.755875 / 0.860000 = 0.878924` to fix Nobody's **`+13.78%`** core-weight bias, or integrate outer/inner zones separately). This removes both the `−40..−52%` under-prediction and the `+44..+215%` grazing over-prediction of LTC on narrow rear strip lights!
4. **Add a Duff 2017 / `abs(N.x) > 0.9` guard** on the tangent basis `tx` before calling `ltcOku` + `karelerD`.
