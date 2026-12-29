# Helium-28 — Math Spec: Curved Compound PNW Fern, Cedar & Salal Geometry + Distance-Compensated Stem Width

**Role:** Math Specialist — Wave 1 Helium  
**Targets:** `stdlib/botany/rooted_sprays.wgsl`, `scenes/north_shore_v7/{planting.wgsl,world_passes.wgsl,north_shore_v7.loft}`, `scenes/ravine_loft/{ravine_botany.wgsl,understory.wgsl,ravine_loft.loft}`  
**Constraints:** Zero diamond leaves (`rs_diamond` / inflated `rs_fold`), zero sub-pixel dotted stems, zero `FloraVertex` (32 B) ABI breakage, strict backward compatibility with `shadow_botany` + `botany_pass` draw schedules.  
**No code edited; specification only.**

---

## 0. Current Failure Audit & Exact Buffer Budgets

### 0.1 Every Remaining Diamond / Kite & Sub-Pixel Stem Site

| Site | Current Primitive & Inflation | Visual Defect |
|---|---|---|
| `stdlib/botany/rooted_sprays.wgsl:249` + `scenes/north_shore_v7/planting.wgsl:107-111` | `rs_diamond(..., .15*l, .07*l)` × `1.74` length / **`2.52×` width** (`base + 1.74*delta + .78*(delta - uv.y*(tip-base))` → half-width `0.217*l`, full width `0.434*l`) | Fat flat kite polygons hanging in front of `cam2` (`organ 9u`) |
| `stdlib/botany/rooted_sprays.wgsl:159` + `scenes/north_shore_v7/planting.wgsl:183-188` | `rs_fold(..., .21*l)` (2-quad tented kite) × `1.44 * NEAR_BLADE` (`mid=true`) | Straight-edged diamond paddles on mid/bank sword ferns (`organ 1u`) |
| `stdlib/botany/rooted_sprays.wgsl:223` + `scenes/north_shore_v7/planting.wgsl:121` | `rs_fold(..., .135*l)` × `1.36` (and `1.44×` crown tips at line `221`) | Spear-shaped diamond redwood leaflets (`organ 10u`, `ravine_loft` `organ 8u`) |
| `stdlib/botany/rooted_sprays.wgsl:162` | `rs_grid` `2×3` smooth elliptic outline, **zero serration teeth** | Smooth plastic fern pinnae lacking *Polystichum munitum* saw teeth (`teeth=0.31`) |
| `stdlib/botany/rooted_sprays.wgsl:98-107` | `rs_grid` `organ 4u`: `ex=(.85,.86)` (peak at `s=0.442`), `ridge=(+.18,-.13)` (tented peak **up**!) | Elliptic leaf with roof-ridge midrib instead of ovate *Gaultheria shallon* with **impressed central midrib dip** |
| `stdlib/botany/rooted_sprays.wgsl:188` | `rs_moss_leafy` calls `rs_diamond(..., .0013..0029, ...)` | Tiny boulder moss scales (low priority; replace with 1-span curved lance) |
| `rooted_sprays.wgsl:146,209,234,243,253` & `planting.wgsl:117,224,289,295,504` | 3-sided `rs_tube` tips down to `0.26–2.0 mm` radius; opaque non-MSAA pass (`blend: opaque`) | Thin twigs break into dotted single pixels against background |

### 0.2 Current Packed Buffer & Draw Capacities (Verified)

| Scene | `Flora` Table Capacity | `PlantInst` / `Instances` | `botany_pass` Draw Vertices (Quads) |
|---|---|---|---|
| `north_shore_v7` | `126,792` verts (`31,698` quads) — **100% full** (`CEDAR=888`, `REDWOOD=600`, `SWORD=864`, `SALAL=1440`, `TUFT=1408`, world=`26498`) | `10,500` (`3312+2568+1536+1232+1852`) | `2,432,796` (`405,466` quads: `26,498` world + `378,968` instanced) |
| `ravine_loft` | `73,768` verts (`18,442` quads) | `4,912` | `2,301,144` (`383,524` quads) |

**ABI Contract (`FloraVertex`, 32 bytes/vert):**
`{ p: vec3f, tag: u32, normal_oct: u32, axis_oct: u32, uv16: u32, attr: u32 }` — **unchanged**. Corners `00, 10, 11, 01` form triangles `(0,1,2)` and `(0,2,3)`.

---

## 1. Prototype A — Serrated Multi-Segment Sword Fern Pinnae (`teeth = 0.31`)

Matches the botanical signature of Western Sword Fern (*Polystichum munitum*) already targeted in `stdlib/botany/pnw_prototypes.wgsl:55` (`teeth = 0.31`) and `stdlib/botany/cambered_leaves.wgsl:12`, upgraded with:
1. **Forward-swept asymmetric saw teeth** (not symmetric cosine scallops),
2. **Acroscopic basal auricle ("sword hilt" lobe)** on the side facing the frond tip (`x · hand < 0`),
3. **Closed-form analytic partials** (1 evaluation per vertex instead of `rs_grid`'s 5 finite-difference evaluations!).

### 1.1 Exact Continuous Parametric Surface

Let $u_v = (u, t) \in [0,1]^2$, $x = 2u - 1 \in [-1,1]$, `hand` $\in \{+1,-1\}$ (`rs_hand(k)`), and orthonormal frame $(\hat{\mathbf{a}}, \hat{\mathbf{s}}, \hat{\mathbf{u}}_p)$ with $\hat{\mathbf{u}}_p = \hat{\mathbf{a}} \times \hat{\mathbf{s}}$.

1. **Longitudinal twist & falcate spine** (droop $d \in [0.16, 0.38]$, roll $\rho \in [-0.7, 0.7]$):
   $$\phi(t) = \rho\,(t - 0.20), \qquad \mathbf{e}_\perp(t) = \cos\phi\,\hat{\mathbf{s}} + \sin\phi\,\hat{\mathbf{u}}_p, \qquad \mathbf{e}_n(t) = \cos\phi\,\hat{\mathbf{u}}_p - \sin\phi\,\hat{\mathbf{s}}$$
   $$\mathbf{c}(t) = \mathbf{p}_{\text{root}} + L\left(t\,\hat{\mathbf{a}} - d\,t^2\,\hat{\mathbf{y}} + f_{\text{sweep}}\,t^2\,\text{hand}\,\hat{\mathbf{s}}\right)$$
   with subtle upward falcate sweep $f_{\text{sweep}} = 0.065$.

2. **Tapered blade envelope + forward-hooked serration (`teeth = 0.31`) + basal auricle:**
   $$E(t) = \left[\sin\!\left(\pi\,t^{0.83}\right)\right]^{0.81}$$
   Using a 2-harmonic C$^\infty$ asymmetric saw with $N$ teeth per pinna margin and tooth depth $\tau = 0.31$:
   $$\theta(t) = 2\pi N t - 0.4712, \qquad m(t) = \operatorname{saturate}\!\left(\frac{0.5 + 0.42\cos\theta(t) - 0.16\sin(2\theta(t)) + 0.0037}{1.0074}\right)$$
   *(Note: verified range $[0,1]$; the negative $\sin(2\theta)$ gives a **long curved proximal flank** of $1.30\pi$ followed by a **steep distal notch cutback** of $0.70\pi$, pointing teeth toward the pinna apex!)*
   $$\text{rim}(x,t) = 1 - \tau\,m(t)\,|x|$$
   Basal auricle (single forward-pointing shoulder on the acroscopic margin $x \cdot \text{hand} < 0$, peaking at $t \approx 0.14$):
   $$A(x,t) = 0.42\,\mathbf{1}_{x\cdot\text{hand}<0}\cdot \exp\!\left(-\left(\frac{t - 0.14}{0.075}\right)^2\right) \cdot |x|$$
   $$w(x,t) = \max\!\left(w_{\text{floor}},\; W_{\text{half}}\,\bigl(E(t) + A(x,t)\bigr)\,\text{rim}(x,t)\right)$$
   where $W_{\text{half}} = L\,(0.13 + 0.043\,\text{rnd})$, $w_{\text{floor}} = \min(0.00035,\,0.015\,W_{\text{half}})$.

3. **V-midrib crease & distal tooth pitch:**
   $$\gamma(x) = 0.26\,(1 - |x|) - 0.19\,x^2$$
   $$\mathbf{p}(u,t) = \mathbf{c}(t) + w(x,t)\left(x\,\mathbf{e}_\perp(t) + \gamma(x)\,\mathbf{e}_n(t)\right) + W_{\text{half}}\,E(t)\,\hat{\mathbf{a}}\,\bigl(0.11\,x^2 + 0.14\,(1 - \text{rim}(x,t))\bigr)$$
   *(As in `cambered_leaves.wgsl:16`, $+0.14(1-\text{rim})$ shifts notches forward along $+\hat{\mathbf{a}}$, tilting every saw tooth distally.)*

4. **Closed-form surface normal (1× eval cost vs 5× in `rs_grid`):**
   $$\frac{\partial \mathbf{p}}{\partial t} \approx L\bigl(\hat{\mathbf{a}} - 2d t\,\hat{\mathbf{y}} + 2 f_{\text{sweep}} t\,\text{hand}\,\hat{\mathbf{s}}\bigr) + \rho\,w(x,t)\,\bigl(x\,\mathbf{e}_n - \gamma(x)\,\mathbf{e}_\perp\bigr)$$
   $$\frac{\partial \mathbf{p}}{\partial x} \approx w(x,t)\,\Bigl(\mathbf{e}_\perp + \bigl(-0.26\,\text{sgn}_{\epsilon}(x) - 0.38\,x\bigr)\,\mathbf{e}_n\Bigr) + 0.22\,W_{\text{half}} E(t)\,x\,\hat{\mathbf{a}}$$
   with $\text{sgn}_\epsilon(x) = x / \sqrt{x^2 + 0.0025}$ (smooth midrib crease, zero NaN at $x=0$!), and $\hat{\mathbf{n}} = \operatorname{rs\_unit}\!\bigl(\partial_t \mathbf{p} \times \partial_x \mathbf{p}\bigr)$ (guaranteed facing $+\hat{\mathbf{u}}_p$).

### 1.2 Nyquist Tooth-Aligned Tessellation Tiers (Zero Diamond `rs_fold`!)

To resolve $N$ teeth geometrically without aliasing, longitudinal spans $M$ must hit **both peaks and troughs** ($M = 2N$).

| Tier | Grid ($C \times M$) | Quads / Pinna | Teeth $N$ | Rachis | Total Quads / Frond | Notes |
|---|---|---|---|---|---|---|
| **Hero** (`< 3.5 m`) | `2 × 8` | `16` | `4` | `8×3 = 24` | `24 + 24×16 = 408` | Matches `cambered_leaf` exact vertex stations (`t = k/8`) |
| **Near** (`rs_frond`, repl. `2×3`) | `2 × 6` | `12` | `3` | `8×3 = 24` | `24 + 24×12 = 312` | Exact peaks+troughs; `+144 q/frond` over old `168` |
| **Mid/Bank** (`rs_mid_frond`, repl. `rs_fold`) | `2 × 3` + UV cut | `6` | `4` (UV) | `4×3 = 12` | `12 + 12×6 = 84` | **Zero `rs_fold` diamonds**; `f.uv` trim carves `teeth=0.31` |
| **Mid/Bank Parity** (budget-locked) | `2 × 2` + UV cut | `4` | `4` (UV) | `4×3 = 12` | `12 + 12×4 = 60` | Only `+24 q/frond` over old `36` (`ns_v7`: `+221k` verts = +9% draw) |

### 1.3 Fragment / Shadow Tooth Cutout for Mid/Bank Tier (Zero Shimmer)

For `organ == 1u` when rendered on `M ≤ 4` strips (with geometric `teeth = 0.0` so vertices carry the full envelope $E(t) + A(x,t)$, avoiding double-shrinking):
```wgsl
// Exact match in leaf_fs and leaf_shadow_fs (organ == 1u, mid/bank tier):
fn fern_tooth_alpha(uv: vec2f, hand: f32, teeth: f32, n_teeth: f32, aa: f32) -> f32 {
    let x = 2.0 * uv.x - 1.0;
    let t = uv.y;
    let th = 6.2831853 * n_teeth * t - 0.4712;
    let m = saturate((0.5 + 0.42 * cos(th) - 0.16 * sin(2.0 * th) + 0.0037) / 1.0074);
    let rim = 1.0 - teeth * m;                       // teeth = 0.31
    let d = rim - abs(x);                            // >0 inside blade
    // Preserve solid central rachis/midrib even at steep grazing angles / far mips:
    if (abs(x) < 0.16) { return 1.0; }
    let w = max(aa, 0.015);
    return smoothstep(-w, w, d);                     // discard if < 0.5 (opaque/shadow)
}
```
where `aa = fwidth(abs(x) - rim) * 0.65` in `leaf_fs` (and fixed `0.03` in `leaf_shadow_fs`). Also clamp pinna `base` directly onto the interpolated rachis chord (`root + hand * r_rachis * side` or buried `-0.35 * r_rachis`), eliminating detached blades.

---

## 2. Prototype B — Fan-Shaped Western Red Cedar (*Thuja plicata*) Scale Sprays

### 2.1 Root Fix in `scenes/north_shore_v7/planting.wgsl:107-111`

Delete the `1.74×` length / **`2.52×` width** kite inflation immediately:
- **Delete:** `pt.p = base + 1.74 * delta + .78 * (delta - pt.uv.y * (tip - base));`
- **Replace:** `rs_diamond` feathers at `rooted_sprays.wgsl:249` with a **curved 2×3 multi-segment plume fan** (`6` quads/arm — exact parity with the 6 diamonds it replaces!).

### 2.2 Exact 3D Curved Cedar Fan Geometry (`37` quads/spray = Exact Budget Parity!)

Look at the exact quad arithmetic of `rs_cedar_spray` (`rooted_sprays.wgsl:229-250`):
- **Current:** `9` stem quads (`3×3` `rs_tube`) + `4` arms × (`1` arm strip + `6` `rs_diamond` kites) = **`37` quads/spray**.
- **Proposed Option B-Fast (exact `37` quads/spray, `0` extra vertices in `Flora` or `botany_pass`!):**
  - **Primary stem (`cell < 9u`):** keep `3×3` `rs_tube` with raised radius floor `r(t) = 0.006 * len * (1.0 - 0.70 * t)` (was `1.0 - 0.94 * t`).
  - **4 alternating curved drooping lateral fan-plumes (`branch = 2u + 5u * ((cell-9u)/7u)`):**
    - `part == 0u` (**1 quad**): curved, thicker lateral woody petiole/arm with `r_arm(s) = 0.016 * len * (1.0 - 0.55 * s)` (no zero-width edge vanish).
    - `part == 1u..6u` (**6 quads = ONE coherent `2 × 3` curved compound fan-plume**): `uv = (vec2f(f32(j % 2u), f32(j / 2u)) + c) / vec2f(2.0, 3.0)`!

Parametric equation for each curved cedar fan-plume (`(x, s) ∈ [-1,1] × [0,1]`, arm length $L_a$, arm heading $\hat{\mathbf{a}}$, lateral sweep $\hat{\mathbf{w}} = \operatorname{rs\_across}(\hat{\mathbf{y}}, \hat{\mathbf{a}})$, local up $\hat{\mathbf{u}}_p = \hat{\mathbf{a}} \times \hat{\mathbf{w}}$):

1. **Graceful catenary fan spine** (rising slightly off the stem, then cascading like drooping *Thuja* curtains):
   $$\mathbf{c}_{\text{arm}}(s) = \mathbf{p}_{\text{root}} + L_a\left(s\,\hat{\mathbf{a}} + \bigl(0.08\sin(\pi s) - 0.24\,s^2\bigr)\,\hat{\mathbf{u}}_p + \kappa_{\text{sweep}}\,s^2\,\text{hand}\,\hat{\mathbf{w}}\right)$$
   with $\kappa_{\text{sweep}} = 0.11 + 0.06\,\text{rnd}$ (sweeps lateral tips gracefully toward the spray apex).

2. **Fan-shaped plume envelope** (broad rounded-lanceolate **lace fan**, zero kite apex!):
   $$W_{\text{fan}}(s) = L_a\,\bigl(0.30 + 0.08\,\text{rnd}\bigr)\,\bigl[\sin(\pi\,s^{0.72})\bigr]^{0.62}\,(1 - 0.26\,s)$$
   *(Broadest around `s ≈ 0.38`, gently scalloped — never a sharp diamond corner at `s = 0.48`!)*

3. **3D braided cup & longitudinal arch camber** (catches dappled sunlight softly from all angles):
   $$\text{camber}(x, s) = W_{\text{fan}}(s)\,\Bigl(0.085\,(1 - x^2) - 0.14\,s\,x^2\Bigr)$$
   $$\mathbf{p}(u, s) = \mathbf{c}_{\text{arm}}(s) + W_{\text{fan}}(s)\,x\,\hat{\mathbf{w}} + \text{camber}(x, s)\,\hat{\mathbf{u}}_p$$

### 2.3 Procedural Herringbone Scale-Spray Cutout (`organ == 9u`, Matched in `leaf_shadow_fs`)

Carves real alternating *Thuja plicata* secondary branchlets & overlapping decussate scale-leaf lace inside each `2×3` curved plume — eliminating solid polygon silhouettes completely:

```wgsl
// Analytic herringbone cedar scale-spray coverage for organ == 9u.
// uv.x in [0,1] across plume, uv.y in [0,1] along arm from stem to drooping tip.
fn cedar_scale_mask(uv: vec2f, seed: u32, aa: f32) -> f32 {
    let x = 2.0 * uv.x - 1.0;          // [-1, 1] lateral
    let s = uv.y;                      // [0, 1] base -> tip
    let ax = abs(x);
    // 1. Solid central braided twig so the fan NEVER splits into floating islands.
    let mid_w = 0.075 * (1.0 - 0.55 * s);
    var d = mid_w - ax;                // > 0 inside solid tissue

    // 2. Five alternating herringbone scale-branchlets sweeping forward (~52 deg).
    let n_pin = 5.5;
    let hand = select(0.0, 0.5, x < 0.0);
    let q_along = s * n_pin + hand - 0.62 * ax;   // diagonal branchlet phase
    let cell = fract(q_along) - 0.5;              // distance to branchlet centerline
    let id = floor(q_along);
    let jitter = 0.84 + 0.28 * rnd(seed + u32(max(0.0, id)) * 37u);
    let env = pow(max(0.0, sin(3.14159265 * pow(max(s, 1e-4), 0.72))), 0.62) * (1.0 - 0.22 * s);
    let reach = env * jitter;

    // Scalloped overlapping scale pairs along each lateral branchlet:
    let scale_lobe = 0.27 * (0.76 + 0.24 * sin(ax * 22.0 + f32(seed & 15u) * 0.41));
    let taper_out = 1.0 - smoothstep(0.65 * reach, reach, ax);
    let branch_d = scale_lobe * taper_out - abs(cell);
    // Softly gate beyond reach so tips round off smoothly (zero square clip):
    let in_reach = (reach - ax) * 1.4;
    d = max(d, min(branch_d, in_reach));

    // 3. Distance-compensated alpha-to-solid floor prevents distant sprays vanishing.
    let dist_fade = smoothstep(0.08, 0.22, aa);   // aa = fwidth(d)
    let w = max(0.02, 0.7 * aa);
    return max(dist_fade * step(ax, env), smoothstep(-w, w, d));
}
```
*(In opaque `leaf_fs` / `leaf_shadow_fs`: `if (cedar_scale_mask(f.uv, key, fwidth(f.uv.x)) < 0.5) { discard; }`; or pass straight to alpha-to-coverage for silky anti-aliased silhouettes. Note `dist_fade` smoothly relaxes to the curved fan envelope `env` at far distances so canopies never thin out or sparkle!)*

### 2.4 Redwood Bough Fix (`organ == 10u` in `ns_v7`, `organ == 8u` in `ravine_loft`)

1. Remove `1.36×` inflation at `planting.wgsl:121` (keep `1.00×`–`1.05×`).
2. Narrow `width = .135` → `.085` at `rooted_sprays.wgsl:218`, and replace the `rs_fold` diamond with a **1×2 curved strip** (same `2` quads per leaflet, **`25` quads/bough exact parity**) + parallel comb-needle cutout:
   ```wgsl
   // Two-ranked flat Sequoia sempervirens needles (zero kite corners):
   let need_n = 7.0;
   let u_abs = abs(2.0 * uv.x - 1.0);
   let gap = abs(fract(uv.y * need_n + 0.5 * step(0.0, 2.0 * uv.x - 1.0)) - 0.5);
   let taper = pow(max(0.0, sin(3.14159265 * uv.y)), 0.55);
   if (u_abs > 0.14 && (gap > 0.34 * taper || u_abs > 0.96 * taper)) { discard; }
   ```
3. Remove the `.64*` stalk shrink at `planting.wgsl:117` (keep `1.0×`).

### 2.5 Cedar & Redwood Prototype Budget Comparison

| Prototype | Stem | Lateral Fans / Leaflets | Quads / Spray | Change vs Current |
|---|---|---|---|---|
| **Cedar B-Fast** (recommended default) | `3×3` = `9` | `4 × (1 arm + 2×3 plume)` = `28` | **`37`** | **`0` quads (exact parity)** |
| **Cedar B-Hero** (`< 3.5 m` / `cam2`) | `4×3` = `12` | `6 × (2 arm + 3×2×2 sub-plumes)` = `84` | `96` | `+59 q` (only near `cam2`!) |
| **Redwood** (`rs_bough`) | `3×3` = `9` | `8 × 2` (`1×2` curved strip) = `16` | **`25`** | **`0` quads (exact parity)** |

---

## 3. Prototype C — Curved Ovate Salal (*Gaultheria shallon*) Leaves with Central Midrib Dip

Real PNW salal leaves are thick, leathery, glossy **ovate** blades — **widest at $s \approx 0.36$**, rounded-cordate at the base, softly acuminate at the tip, finely serrulate, and characterized by an **impressed central midrib dip** between gently domed glossy cheeks (the *opposite* of `rs_grid`'s current upward tent ridge `+.18*(1-|x|)` at `rooted_sprays.wgsl:104`).

### 3.1 Exact Ovate Silhouette Envelope (`s_peak = 0.36`)

To place the maximum width strictly at $s_{\text{peak}} = 0.36$, solve $s_{\text{peak}}^\gamma = 0.5$:
$$\gamma = \frac{\ln 0.5}{\ln 0.36} = \mathbf{0.67846}, \qquad \beta = 0.78$$
$$w_{\text{ovate}}(s) = W_{\text{half}}\,\left[\sin\!\left(\pi\,s^{0.67846}\right)\right]^{0.78}\,\Bigl(1 - 0.045\,\bigl(\tfrac{1}{2}+\tfrac{1}{2}\cos(12\pi s)\bigr)|x|\Bigr)$$
where $W_{\text{half}} = 0.36\,L$ (salal mature aspect ratio $W/L \approx 0.72$, slightly broader than current `0.34*l`).

Verified width comparison vs current `rs_grid` (`ex = (0.85, 0.86)`, peak at `s = 0.442`):

| $s$ (base → tip) | `0.05` | `0.15` | `0.25` | **`0.36`** | `0.50` | `0.75` | `0.90` | `0.98` |
|---|---|---|---|---|---|---|---|---|
| **New Ovate** ($\gamma=0.6785, \beta=0.78$) | `0.489` | **`0.809`** | `0.954` | **`1.000`** | `0.940` | `0.608` | `0.302` | `0.086` |
| Old `rs_grid` (`0.85, 0.86`) | `0.297` | `0.632` | `0.846` | `0.973` | `0.987` | `0.672` | `0.320` | `0.081` |

*(Much fuller rounded-cordate lower shoulder — reads instantaneously as PNW salal rather than alder/laurel.)*

### 3.2 Impressed Central Midrib Dip (Smooth Gull-Wing Cross-Section)

$$c(x) = -d_{\text{mid}}\,e^{-x^2 / \sigma^2} + h_{\text{cheek}}\,x^2(1 - x^2) - d_{\text{edge}}\,x^2$$
with $d_{\text{mid}} = 0.085$, $\sigma = 0.28$, $h_{\text{cheek}} = 0.22$, $d_{\text{edge}} = 0.06$, and exact derivative:
$$c'(x) = \frac{2 d_{\text{mid}}\,x}{\sigma^2}\,e^{-x^2 / \sigma^2} + 2 h_{\text{cheek}}\,x(1 - 2x^2) - 2 d_{\text{edge}}\,x$$

Verified gull-wing cross-section (normalized to `w_ovate(s)`):

| $x$ | `-1.00` | `-0.50` | `-0.25` | **`0.00` (midrib)** | `+0.15` | `+0.25` | **`+0.50` (cheek)** | `+0.75` | `+1.00` (margin) |
|---|---|---|---|---|---|---|---|---|---|
| $c(x)$ | `-0.0600` | `+0.0227` | `-0.0292` | **`-0.0850`** | `-0.0603` | `-0.0292` | **`+0.0227`** | `+0.0203` | `-0.0600` |
| $c'(x)$ | `+0.5600` | `-0.0947` | `-0.3105` | **`0.0000`** | `+0.2891` | `+0.3105` | `+0.0947` | `-0.1300` | `-0.5600` |

**Crucial Tessellation Distinction (`2`-col vs `4`-col):**
- **Hero Salal (`4×3 = 12` quads/leaf, `x ∈ {-1, -0.5, 0, +0.5, +1}`):** vertex columns directly sample the recessed midrib (`-0.085`), the domed glossy cheeks (`+0.023`), and the slightly downturned leathery rim (`-0.060`).
- **Standard Salal (`2×3 = 6` quads/leaf — exact `45` quads/cane parity in `planting.wgsl:228-235`!):** `x ∈ {-1, 0, +1}` misses the interior cheek crests at `±0.5`! Therefore:
  1. **Vertex camber (concave trough, zero tent peak):** `c_2col(x) = -0.105 + 0.145 * x * x` (`c(0) = -0.105`, `c(±1) = +0.040`).
  2. **Fragment normal perturbation in `leaf_fs` (for `organ == 4u`):** perturb `n` along the transverse tangent using the exact analytic `c'(x)` above (`n = rs_unit(n - across * c_prime(x) * 0.55 * fade_fp)` where `fade_fp = 1.0 - smoothstep(0.008, 0.030, fp)`), plus subtle midrib albedo groove (`1.0 - 0.18 * exp(-x*x/0.02)`). This creates the signature **twin glossy specular bands flanking a recessed dark central midrib** at **zero extra vertices**!

Longitudinal arch spine (keeps zero flat planes):
$$\mathbf{c}_{\text{salal}}(s) = \mathbf{p}_{\text{root}} + L\left(s\,\hat{\mathbf{a}} + \bigl(0.11\,s - 0.34\,s^2\bigr)\,\hat{\mathbf{y}} + 0.035\,(\text{rnd}-0.5)\,\sin(\pi s)\,\hat{\mathbf{w}}\right)$$
with petiole offset anchored directly onto the sampled cane chord + `r_cane` radius.

---

## 4. Distance-Compensated Minimum Stem Width (`max(r_phys, 0.75 * pixel_m)`)

### 4.1 Exact World-Space Pixel Footprint `pixel_m`

At view-forward depth $z = (\mathbf{p} - \mathbf{e}_{\text{cam}}) \cdot \hat{\mathbf{f}}_{\text{cam}}$ and vertical viewport height $R_y$ (`frame.size.y`):
$$\text{pixel\_m}(z) = \frac{2\,z\,\tan(\theta_y / 2)}{R_y}$$

Verified values at `1280×720` (`R_y = 720`):

| Camera | `fov_y/2` | `tan_half_fov` | `pixel_m / z` (mm/m) | `0.75 * pixel_m` @ 3 m | @ 6 m | @ 10 m | @ 15 m |
|---|---|---|---|---|---|---|---|
| `ns_v7` cam0 | `21.5°` | `0.39391` | `1.094 mm/m` | `2.46 mm` | `4.92 mm` | `8.21 mm` | `12.31 mm` |
| `ns_v7` cam1 | `21.0°` | `0.38386` | `1.066 mm/m` | `2.40 mm` | `4.80 mm` | `8.00 mm` | `12.00 mm` |
| `ns_v7` cam2 | `24.0°` | `0.44523` | `1.237 mm/m` | `2.78 mm` | `5.57 mm` | `9.28 mm` | `13.91 mm` |
| `ravine` cam0 | `24.5°` | `0.45573` | `1.266 mm/m` | `2.85 mm` | `5.70 mm` | `9.49 mm` | `14.24 mm` |
| `ravine` cam1 | `21.5°` | `0.39391` | `1.094 mm/m` | `2.46 mm` | `4.92 mm` | `8.21 mm` | `12.31 mm` |
| `ravine` cam2 | `26.0°` | `0.48773` | `1.355 mm/m` | `3.05 mm` | `6.10 mm` | `10.16 mm` | `15.24 mm` |

### 4.2 Continuity Proof & 3-Sided Prism Width Correction (CRITICAL!)

A strip of projected full width $w_{\text{px}}$ oriented at screen angle $\phi$ satisfies:
- **8-connected (zero breaks, diagonal corner touch allowed):** $w_{\text{px}} \ge 1.000\text{ px}$
- **4-connected (zero breaks, zero checkerboard diagonal pinches):** $w_{\text{px}} \ge \max_\phi(|\cos\phi| + |\sin\phi|) = \sqrt{2} \approx \mathbf{1.4142\text{ px}}$ (worst case at $\phi = 45^\circ$).

Setting `r_draw = max(r_phys, 0.75 * pixel_m)` produces diameter $2 \times 0.75 = \mathbf{1.500\text{ px} > \sqrt{2}}$ (+6.1% margin) for a **true cylinder or camera-aligned rib**. However, polygonal prisms are **narrower than $2r$** at unfavorable roll angles (exact numerical sweep):

| Tube Cross-Section | Min Width / $r$ | Max Width / $r$ | Width @ `0.75 * pixel_m` | `r_min` for 8-conn (`1.0 px`) | `r_min` for 4-conn (`√2 px`) |
|---|---|---|---|---|---|
| **3-sided (`rs_tube`)** | **`1.5000`** | `1.7321` | `1.125 – 1.299 px` *(8-conn only!)* | `0.667 * pixel_m` | **`0.943 * pixel_m`** |
| **4-sided (`rs_limb`)** | **`1.4142`** | `2.0000` | `1.061 – 1.500 px` *(8-conn only!)* | `0.707 * pixel_m` | **`1.000 * pixel_m`** |
| **6-sided prism** | `1.7321` | `2.0000` | `1.299 – 1.500 px` | `0.577 * pixel_m` | `0.817 * pixel_m` |
| **Cylinder / Camera-Aligned** | **`2.0000`** | `2.0000` | **`1.500 px` (4-conn!)** | `0.500 * pixel_m` | **`0.707 * pixel_m`** |

**Recommended rule:**
- **For `rs_tube` / `rs_limb` radial expansion (simplest, 0 extra buffers):** use `r_min = max(r_phys, min(0.018, 0.75 * pixel_m))` for guaranteed **8-connected continuity** (or `0.95 * pixel_m` for strict **4-connected** continuity on 3-sided twigs!).
- **Best optical quality:** blend radial direction toward view-perpendicular `side_cam = rs_unit(cross(cam.fwd, axis))` as `r_phys / pixel_m → 0` so sub-pixel stems never pulse between `1.50r` and `1.73r` and achieve the full `2.0 * 0.75 = 1.50 px` **4-connected** guarantee!

### 4.3 Zero-ABI-Change Exact `r_phys` Recovery (Works in Both Scenes!)

`FloraVertex` does **not** need a new field to recover the exact local tapered radius (including per-instance `scale`!):
- `rs_tube` (`organs 15u, 18u, 19u`) places corners `00, 10` at the same `t` separated by $120^\circ$ → chord length $= \sqrt{3}\,r_{\text{phys}}$!
- `rs_limb` (`organ 14u`) places corners `00, 10` at the same ring separated by $90^\circ$ → chord length $= \sqrt{2}\,r_{\text{phys}}$!
- Mate vertex index on the same ring is **always `corner_id ^ 1u`** (`0↔1`, `2↔3`)!

```wgsl
// Zero-ABI-change vertex-shader stem clamp (leaf_vs in ns_v7 & ravine_loft).
// Call on world-space b.p, b.n, b.axis BEFORE projection. Does NOT affect sun shadow pass!
fn rs_clamp_stem_width(
    p: vec3f, n: vec3f, axis: vec3f, p_mate: vec3f,
    organ: u32, cam: SrCam, res_y: f32
) -> vec4f { // returns (p_clamped.xyz, coverage_ratio)
    let is_limb = organ == 14u;
    let is_stem = is_limb || organ == 15u || organ == 18u || organ == 19u;
    if (!is_stem) { return vec4f(p, 1.0); }

    let z = max(cam.near_z, dot(p - cam.eye, cam.fwd));
    let pixel_m = 2.0 * z * cam.tan_half_fov / max(1.0, res_y);
    // 0.75 * pixel_m (4-connected for cylinders/camera-aligned; use 0.95 for strict 4-conn 3-sided):
    let r_floor = min(0.018, 0.75 * pixel_m);
    let r_scale = select(0.57735027, 0.70710678, is_limb); // 1/sqrt(3) for 3-side, 1/sqrt(2) for 4-side
    let r_phys = max(1e-5, length(p_mate - p) * r_scale);
    let r_draw = max(r_phys, r_floor);
    if (r_draw <= r_phys * 1.001) { return vec4f(p, 1.0); }

    let ax = rs_unit(axis);
    let rad = rs_unit(n - dot(n, ax) * ax);
    let p_out = p + rad * (r_draw - r_phys);
    let cov = saturate(r_phys / r_draw);   // energy-conserving coverage ratio
    return vec4f(p_out, cov);
}
```
*(In `leaf_vs`, fetch `mate = FloraRead[4u * first + (corner_id ^ 1u)]`, transform by the same `transform` matrix, pass `mate_p` into `rs_clamp_stem_width`. For the **sun shadow pass**, keep true `r_phys` so clamped distant twigs never cast bloated shadows!)*

### 4.4 Preventing "Thick Black Wire" Darkening (Energy / Coverage Compensation)

Clamping a `0.5 mm` twig to `8 mm` (`1.5 px`) at `10 m` increases its projected area by **`16×`**. Without compensation, distant shrubs turn into heavy dark wireframes:
1. **Ideal (if alpha / A2C pass available):** keep `r_draw = max(r_phys, 0.75 * pixel_m)` and output `alpha = cov = saturate(r_phys / r_draw)` (smooth continuous sub-pixel fade, zero dots, zero bloat!).
2. **Opaque pass fallback (`blend: opaque` in current `north_shore_v7` & `ravine_loft`):**
   - Pass `cov` as a flat/interpolated vertex varying to `leaf_fs`.
   - Lift stem brightness slightly toward ambient canopy fill and soften specular contrast:
     ```wgsl
     let soft = smoothstep(0.0, 1.0, cov);
     rho = mix(rho * 1.35 + vec3f(0.014, 0.022, 0.010), rho, mix(0.35, 1.0, soft));
     ```
   - Raise **physical taper floors** in `rooted_sprays.wgsl` + `planting.wgsl` so close-up stems (`< 3 m`) don't start at `0.26 mm` hairs:
     - `rs_sword` (`:146`): `1. - .94*t` → `1. - .72*t` (floor `1.2 mm`)
     - `rs_cedar_spray` (`:234`): `1. - .94*t` → `1. - .70*t` (floor `1.8 mm`)
     - `rs_cedar_spray` arm (`:243`): `.013*(1.-.8*corner.y)` → `.016*(1.-.55*corner.y)`
     - `rs_salal_cane` (`:253`): `vec2f(.010,.0007)` → `vec2f(.010,.0030)`
     - `planting.wgsl:117` (redwood stalk): drop `.64*` shrink → `1.0×`
     - `planting.wgsl:289,295,504` (vine / bloom stems): floor `>= 0.0035 m`

---

## 5. Summary Implementation Matrix (Drop-In Order for Wave 2/3)

| Step | Change | Vertex Delta (`ns_v7`) | Risk | Expected Visual Impact |
|---|---|---|---|---|
| 1 | Remove `1.74` / `+0.78` cedar inflation (`planting.wgsl:107-111`), redwood `1.36` (`:121`), stalk `.64` (`:117`), mid-fern `1.44` (`:186`) | `0` | Trivial | Eliminates oversized kite polygons in `cam2` immediately |
| 2 | Add `rs_clamp_stem_width` in `leaf_vs` (`ns_v7` + `ravine_loft`) + raise physical taper floors | `0` (+1 buffer fetch/stem vert) | Low | Eliminates dotted sub-pixel twigs at every distance & FOV |
| 3 | Replace cedar `rs_diamond` with `2×3` curved fan-plume + `cedar_scale_mask` (matched in `leaf_shadow_fs`), and redwood `rs_fold` with `1×2` comb-needle cutout | **`0`** (`37` / `25` quads exact parity) | Low | True feathery lacy PNW *Thuja plicata* & *Sequoia* silhouettes |
| 4 | Upgrade `rs_grid` organ `4u` salal to ovate `γ=0.67846, β=0.78` + concave 2-col camber + `leaf_fs` gull-wing `c'(x)` normal dip | **`0`** (`45` quads exact parity) | Low | Authentic glossy twin-cheek PNW salal leaves |
| 5 | Upgrade `rs_sword` near to `2×6` (`N=3`, `teeth=0.31`, basal auricle, analytic partials) & mid to `2×2`/`2×3` curved strip + `fern_tooth_alpha` cutout | `+24..+48 q/mid frond` (`+9%` draw at `2×2`) | Medium | Crisp serrated PNW sword fern silhouette with zero diamond paddles |

*Cross-reference: `12_forensics_ns_leaves_water.md` for original `cam0/cam2` pixel diagnostics; `cambered_leaves.wgsl` and `pnw_prototypes.wgsl:55` for canonical `teeth=0.31` reference.*
