# Helium-H33 — Living `huy` Micro-Behaviors & `DrapeBasis` Lip-Contact Integrator Spec

> **Status:** Wave 3 Motion & Lip-Contact ABI Specification (**READ-ONLY on code**)  
> **Target Module:** `stdlib/character/living_huy.wgsl` (zero-binding, zero-`override`, zero-shmem WGSL library) + `DrapeBasis.bin` lip-contact plug-in hook for `scenes/head_hero_v2/` (`pass_rig.wgsl`)  
> **Red Lines Verified:** **`0 B` workgroup shmem** · **`100% det: true`** (`0` `fwidth`/`dpdx`/`dpdy`, stateless closed-form `t`) · **`0` WGSL `override`** · **`<= 6` SSBOs/stage** · **`0 LOC` in `crates/`** · **Strict `has_tusks` isolation**  
> **Sources Verified Directly:**
> - `agent_notes/2026-12-28_nobody_deep_study/04_geometry_aging_physics_and_life.md` (§4.1, §6.4)
> - `agent_notes/2026-12-28_nobody_deep_study/07_nobody_complete_technique_catalog.md` (§8 `goz`, §13 `huy`)
> - `agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/13_skyrim_max_handoff_lessons.md` (§1.6, §1.8, §2.2)
> - `agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/08_ines_optics_oral_ear_spec.md` (§2)
> - `/tmp/ediz_nobody_repo/src/huy/{kanal,govde,canli,huy,mizac,isler}.ts` and `/tmp/ediz_nobody_repo/src/goz/bakis.ts`
> - `/Users/nicholasbardy/git/skyrim_max/frontier/14_LIP_FLESH.md`
> - `scenes/vera_hero/gnm_unified_rig.wgsl` & `out/aaa_hero_unified/tables/{DrapeBasis,DrapeMeta,Pose_*,Rest_human}.bin` (verified via Python)

---

## 0. Architectural Guarantees & Coordinate Convention

| Property | Contract | Notes |
|---|---|---|
| **Module Path** | `stdlib/character/living_huy.wgsl` (`//@import ... as huy`) | Pure helper library: `0` `@group`/`@binding`, `0` entry points, `0` `override` |
| **Workgroup Shmem** | **`0 B`** | Scalar/vec ALU only; safe alongside `stdlib/groom/tile.wgsl` (`5,132 B`) |
| **Determinism** | **`100% det: true`** | Stateless closed-form evaluation at `(t, seed, age, lux, target_dir)` via `pcg3` + quintic `gecis`; `60/120/144 Hz`, frame-skipping, and random-access seek `t = 42.37 s` are **bit-identical** |
| **Units (Rig Boundary)** | Internal math in **mm / degrees / seconds**; outputs converted **once** to **cm** (`× 0.1`) and **radians** (`× π/180`) at rig writeback | Matches GNM `Rest_human.bin` bbox `(-12.556, 6.417, -9.216) .. (12.572, 40.624, 14.767) cm` (`+X` subject left, `+Y` up, `+Z` forward) |
| **GPU Cost Target** | `living_huy` eval: **`< 0.005 ms`** (1 thread/rig uniform or inline in rig pass); `drape_tusk` lip-contact pass: **`0.050 ms` budget** (M4 Metal `profile_combined.json` measured `min 0.014 / p50 0.022 / p95 0.093 ms` contended) | `0` extra render passes required when folded into `pass_rig.wgsl` |
| **SSBO Limit** | **`<= 6` SSBOs/stage** (including `loft_params`) | Fixes legacy `gnm_unified_rig.wgsl`'s 7-SSBO `drape_tusk` pass (see §2.4) |

### Why Stateless `t`-Driven Beats Stateful `1/120 s` Filters in Loft
`Nobody` runs a stateful `Suzgec` 2nd-order filter + `0.05 s` head-lag ring buffer + `0.23 s` pupil-reflex delay queue at `1/120 s`. In Loft's `det: true` frame-clock pipeline (parallel frame captures, arbitrary `t` seeks), mutable ring buffers break reproducibility. `living_huy.wgsl` replaces every stateful element with an **exact stateless equivalent**:
1. `Gez` random walks → **hash-indexed slot rails** interpolated by quintic `gecis(u) = u³(10 - 15u + 6u²)` (`v = a = 0` at every knot, matching `kanal.ts:gecis`).
2. `0.05 s` head lag (`this.gec`) → **exact time-shifted call** `huy_gaze_raw(t - 0.050, ...)` blended smoothly with target change.
3. `0.23 s` pupil reflex delay (`this.akis`) → **exact time-shifted luminance query** `F_lux(t - τ_delay)` where `τ_delay = 0.23 + 0.04 * clamp((age - 58.0)/32.0, 0.0, 1.0) s`.
4. `Suzgec` smoothing for external inputs (dynamic cursor/light) → optional bounded **8-tap causal critically-damped impulse response** $h(\tau) = \omega^2 \tau e^{-\omega \tau}$ over `[t - 4/ω, t]`.

---

## 1. `stdlib/character/living_huy.wgsl` — Complete Bio-Mechanical Spec

### 1.1 Exact Parameters & Channel Inventory

Matches `Nobody`'s `src/huy/kanal.ts`, `mizac.ts`, `canli.ts`, `huy.ts`, and `src/goz/bakis.ts` constants, parameterized for **any** Loft archetype (`0` actor-specific hacks):

```wgsl
struct HuyParams {
    time_s: f32,           // deterministic scene clock t (seconds)
    seed: u32,             // per-character PCG3 seed
    age_years: f32,        // continuous age in [8.0, 90.0]
    temperament_id: u32,   // 0=calm/adult, 1=curious/female, 2=child, 3=youth, 4=elder
    lux_F: f32,            // retinal flux F = cd/m^2 * deg^2 (studio SAHNE_F = 60000.0)
    lux_F_delayed: f32,    // F evaluated at t - (0.23 + 0.04 * elder_01) for pupil reflex
    head_yaw_deg: f32,     // commanded/base head yaw (+ left)
    head_pitch_deg: f32,   // commanded/base head pitch (+ up)
    head_roll_deg: f32,    // commanded/base head roll (+ left shoulder)
    target_dir: vec3f,     // desired world gaze unit dir (head space)
    cam_dir: vec3f,        // camera unit dir (head space, default (0,0,1))
    dist_m: f32,           // convergence distance (>= 0.40 m)
    excitement: f32,       // [0..1] sympathetic arousal (scales breath/pulse/blink)
    squint_cmd: f32,       // [0..1] external smile/sun squint
    smile_cmd: f32,        // [0..1] suppresses blink peaks & lifts lower lid
    blink_suppress: f32,   // [0..1] laugh-peak blink cut (huy.ts/canli.ts)
    cold_neck_01: f32,     // [0..1] optional ambient cold neck tension (boyunGer)
    expr_scale: f32,       // per-identity anatomical amplitude scale (fixes Tobias grin-shut!)
}

struct HuyEyeState {
    yaw_deg: f32,          // optical axis yaw incl. kappa & Bell's roll
    pitch_deg: f32,        // optical axis pitch incl. kappa & Bell's roll
    upper_drop_mm: f32,    // upper lid drop from rest (+ = closed, 9.3 = sealed)
    lower_lift_mm: f32,    // lower lid lift from rest (+ = raised)
    lower_lat_mm: f32,     // lower lid lateral shift (+ = toward outer corner)
    blink_w: f32,          // [0..1] blink phase weight for lid_sweep + lidContact
}

struct HuyState {
    eye_L: HuyEyeState,
    eye_R: HuyEyeState,
    pupil_radius_mm: f32,  // clamped [0.9, 3.9] mm (diameter [1.8, 7.8] mm)
    head_delta_deg: vec3f, // (yaw, pitch, roll) micro-motion + breath + laugh
    head_delta_cm: vec3f,  // (x, y, z) head translation (cm; converted from mm)
    torso_delta_cm: vec3f, // (x, y, z) lagged torso shift (cm)
    torso_rot_deg: vec2f,  // (yaw, roll) lagged torso rotation (deg)
    shoulder_lift_cm: vec2f, // (L, R) clavicle/shoulder rise (cm)
    chest_expand_cm: f32,  // anterior sternum expansion (cm)
    neck_tendon_w: f32,    // [0..1] SCM / platysma tension (breath + pulse + cold + turn)
    pulse_mm: f32,         // carotid/neck pulse envelope (0..0.20 mm; head 0.05 mm)
    nostril_flare: f32,    // [0..0.6] kanat_acan drive from breath velocity
    orbicularis_blink: f32,// coupled blink AU06/AU43 (0.30*blink_L/R)
    orbicularis_outer: f32,// coupled crow's-feet outer ring (0.07*blink)
    brow_gaze_mm: f32,     // vertical-gaze coupled brow follow (kapakBakis.kas)
    brow_twitch: vec2f,    // (L, R) subtle asymmetric brow micro-twitch [0..0.15]
    lip_twitch: vec2f,     // (L, R) subtle asymmetric lip-corner / mentalis twitch [0..0.12]
    drift_bilateral: vec4f,// slow 0.5-1.3 s +-6.5% alive hold drift (brows, cheeks, lips, jaw)
    tongue_floor_pull: f32,// <= 0.0 ONLY (huy.ts:93: tongue never protrudes past incisors!)
    is_saccade: f32,       // [0..1] active main-sequence saccade flag
}
```

### 1.2 Seven Verified Bio-Mechanical Subsystems (Exact Math)

#### (A) Micro-Saccades, Gaze Triangle & Main-Sequence Saccades (`goz/bakis.ts`)
- **Kappa angle (visual → optical axis):** `KAPPA = (+5.5°, -1.5°)` for Left (`s = +1`), `(-5.5°, -1.5°)` for Right (`s = -1`).
- **Eyes–Eyes–Mouth fixation triangle (`UCGEN`):** Every slot of duration `T_dwell = (0.22 + 0.50*u² + 0.10*v) * gozDur` (`~250–600 ms`, never static `> 700 ms`), pick vertex `q ∈ {(-1.5, +0.6), (+1.5, +0.6), (0.0, -1.6)} deg` + `±0.2°` Gaussian jitter.
- **Micro-saccades:** Every `0.45–0.95 s * gozDur`, inject an involuntary `0.2°–0.6°` (up to `1.0°` when tracking) dart with elliptical vertical scaling `0.6×`.
- **Main-sequence saccade profile:**
  - Duration: $T(A) = \min(80,\, 30 + 2.4 A)\text{ ms}$ (≥30 ms prevents single-frame popping at 60 Hz).
  - Peak-asymmetric Beta-like path $k(u)$ for $u \in [0, 1]$: peak time $p = 0.45 - 0.25\,\operatorname{clamp}((A - 10)/40, 0, 1)$, shape exponents $a = 2.6p,\; b = 2.6 - a$. For `0 B` LUT cost in WGSL, approximate the normalized CDF via a **6-segment Simpson quadrature** (or exact cubic-Hermite fit to `(p, 0.5)` matching `sicramaYol` within `< 0.8%`).
- **Soft gaze clamp (`GOZ_SINIR`):** Prevents pinning irises into eye corners!
  $$\operatorname{sinirla}(v, k, L) = \begin{cases} v & |v| \le k \\ \operatorname{sign}(v)\left(k + (L - k)\tanh\!\frac{|v|-k}{L-k}\right) & |v| > k \end{cases}$$
  With `k = (10°, 9°)` comfortable (`- (1.5°, 2.5°) * child_01`), `L = (18°, 16°)` hard limit (`- 2.5°` yaw for child). Any excess `(bx, by)` rolls back out of eye rotation so gaze stays portrait-natural.

#### (B) Vestibulo-Ocular Reflex (VOR) & Lagged Head/Torso Follow (`huy/canli.ts`, `govde.ts`)
- **Head gaze share (`basPay`):** Soft ramp taking little on small shifts (`< 2°` stays eye-only so head doesn't bob constantly), increasing past `5°` (`~0.32` share at `18°`, `0.64` beyond comfortable limit). Evaluated at `t - 0.050 s` (50 ms lag after eyes).
- **Immediate VOR counter-rotation (~10 ms physiological → zero-lag):**
  $$\Delta\text{eye}_{\text{VOR}} = -(\theta_{\text{head}}(t) - \theta_{\text{head,base}}(t))$$
  Applied to both `(yaw, pitch)` before the soft `GOZ_SINIR` clamp, keeping retinal fixation locked through breathing pitch (`0.18°`), slow idle sway (`0.2–0.3 Hz`), and posture shifts.
- **Torso lag (`govde.ts`):** Torso pivot sits at `BEL = (0, -35.0, 0) cm` below head space, tracking head with `ω ≈ 3.7 rad/s` (`0.4 s` effective lag, gains: `x = 0.4*hx + 0.6*hroll`, `z = 0.35*hz - 0.35*hpitch`, `roll = 0.15*hroll`, `yaw = 0.18*hyaw`).

#### (C) Pupil Light Reflex, Age Law & Hippus (`goz/bakis.ts:36, 128–137`)
- **Watson–Yellott (2012) luminance + age equilibrium diameter (mm):**
  $$p = \left(\frac{F}{846}\right)^{0.41}, \quad D_0 = 7.75 - 5.75\frac{p}{p + 2}$$
  $$D_{\text{eq}}(F, \text{age}) = D_0 + (\text{age} - 28.58)(0.02132 - 0.009562 D_0) + 0.0025\max(0, \text{age} - 58) - 0.0068\,\operatorname{clamp}(58 - \text{age}, 0, 40)$$
  *(Matches `Nobody`'s calibrated portrait diameters: `4.0 mm` at 8, `3.9 mm` at 24, `3.7 mm` at 90; studio `F = 60,000` → `~3.2 mm`.)*
- **Latency & asymmetric dynamics:** Use `lux_F_delayed` (`t - (0.23 + 0.04*y)` s, `y = clamp((age-58)/32, 0, 1)`). Constriction `τ = 0.25 s`, dilation `τ = 1.2 s` (`4.0 s` final 30%), max rate capped by `tavan = 1.0 - 0.15*clamp((age-24)/34, 0, 1) - 0.20*y`.
- **Autonomic hippus micro-oscillation:** 3 incommensurate smooth hash bands (`T = 0.60, 1.68, 5.40 s`, i.e., `6 × [0.10, 0.28, 0.90] s`), amplitude `±0.10 mm * max(0.3, clamp((D - 1.8)/2.0, 0, 1))`, final radius clamped **`r_p ∈ [0.9, 3.9] mm`**.

#### (D) Asymmetric Blink, Bell's Roll, `lid_sweep` & Inés `lidContact` `+0.14 mm` Corneal Push (`bakis.ts`, `canli.ts`, `08_ines_optics_oral_ear_spec.md`)
- **Schedule:** Log-normal mean interval `exp(ln(7.4) - 0.18 + 0.6*gauss) * kirpAra` (`kirpAra = 2.16` at age 90 → ~10–15 blinks/min combined). Double-blink probability **`0.13`** (`0.56..0.74 s * agir` gap). Suppressed when `blink_suppress > 0.5` or `squint_cmd > 0.4`.
- **Asymmetric close/open curve (`KIRPMA`):** Let `t_loc = t_since_blink / agir` (`agir = 1.0` at 8–58, `1.15` at 90):
  - **Closing (`0 < t_loc < 0.134 s`):** $u = t_{\text{loc}}/0.134,\; w = u^2(1.95 - 0.95 u)$ (zero initial velocity; lid doesn't snap).
  - **Contact dwell (`0.134 ≤ t_loc < 0.138 s`):** $w = 1.0$.
  - **Reopening (`t_loc ≥ 0.138 s`):** $s = (t_{\text{loc}} - 0.138)/0.064,\; w = (1 + 0.5 s)e^{-s}$ (zero past `0.48 s`), with age-90 heavy reopen lag (`kapakSon = 0.18 s`, `exp(-dt / (0.42 * kapakSon))`).
- **Inter-eye micro-asymmetry:** Right eye lags Left by `8–16 ms` (`pcg3`-jittered per blink event) and varies peak depth `g ∈ [0.96, 1.00]` (with rare `0.62–0.82` partial blink only when `blink_w < 1`).
- **Bell's blink roll & coupled anatomy:**
  - Eyeball rotates downward & inward: `yaw += -s * 1.0 * kp`, `pitch += -1.1 * kp` (deg; `s = +1 L, -1 R`).
  - Upper lid full closure = `9.3 mm`; lower lid rises `+1.5 * kp mm` and slides laterally `+2.4 * kp mm`.
  - Gaze-lid coupling (`kapakBakis(y)`): `ust = -y * 0.209 * (y<0 ? 0.9 : 0.8) mm`, `alt = y * 0.209 * (y<0 ? 0.45 : 0.12) mm`, `kas = y * (y<0 ? 0.075 : 0.11) mm`.
  - Smile guard (`gulKis`): cuts upper-lid squint drop to ~1/3 during grins so pupils & catchlights stay lively (`altGul` raises lower lid instead).
  - Coupled brow/cheek ring: `goz_kapak += 0.30 * kp`, `goz_dis += 0.07 * kp`.
- **Forward-blink quadratic-Z sweep (`ines_lid_sweep_offset_mm`, `web/sweep.ts`):**
  $$\Delta p_{\text{sweep}}(w) = w \cdot \left(\Delta x,\; \Delta y,\; \Delta z + 4(1 - w)\,b_z\right)$$
  Peaks cleanly at mid-blink ($w = 0.5 \Rightarrow 1.0 \cdot b_z$ forward arc over the cornea).
- **Mandatory Inés `lidContact` `+0.14 mm` corneal push (`web/eyes.ts:L73486–73534`):**
  In eye-local **mm** (convert `× 0.1` for cm GNM rig!), applied strictly to pre-filtered lid-margin vertices within `4.0 mm` of lid arcs (`r² = x² + y²`):
  ```wgsl
  const INES_CORNEA_Z_MM: f32 = 7.27;
  const INES_R_CORNEA_SQ_MM: f32 = 64.0;      // R = 8.0 mm
  const INES_LID_CONTACT_CLEAR_MM: f32 = 0.14;
  const INES_LID_CONTACT_MAX_PUSH_MM: f32 = 0.86;
  const INES_LID_CONTACT_R2_MAX_MM: f32 = 42.0; // r < 6.4807 mm

  fn huy_lid_contact_push_mm(p_eye_mm: vec3f) -> vec3f {
      let r2 = dot(p_eye_mm.xy, p_eye_mm.xy);
      if (r2 >= INES_LID_CONTACT_R2_MAX_MM || p_eye_mm.z < 0.0) { return p_eye_mm; }
      let z_tgt = INES_CORNEA_Z_MM + sqrt(INES_R_CORNEA_SQ_MM - r2) + INES_LID_CONTACT_CLEAR_MM;
      let push = clamp(z_tgt - p_eye_mm.z, 0.0, INES_LID_CONTACT_MAX_PUSH_MM);
      return vec3f(p_eye_mm.xy, p_eye_mm.z + push);
  }
  ```
  *Integration order in `pass_rig.wgsl`:* `morph` → `rigid_pose` → `lid_sweep` → `eyelid_cornea` (`CorneaLUT` `0.046 cm` base seal + **`huy_lid_contact_push_mm` `+0.14 mm` safety cap**) → `drape_tusk` → `normals_strain`. Note: Loft's `eyelid_cornea` `0.046 cm` (`0.46 mm`) clearance is slightly looser than Inés's `0.14 mm` corneal push — keep `huy_lid_contact_push_mm` strictly as the **eye-local corneal dome floor (`>= 0.14 mm`, push `<= 0.86 mm`)** when using Inés's `14.15 mm / 8.0 mm` eye rig or blended eyelid-sweep targets!

#### (E) 4-Phase Breathing, Chest, Neck Tendon & Carotid Pulse (`huy/huy.ts:93, 125, 176–177, 323`)
- **Cycle timings `[inhale, exhale, pause]` (s) by temperament (`mizac.ts`):**
  - `0` Adult male: `[1.60, 2.20, 0.50]`, `64 bpm`
  - `1` Adult female: `[1.50, 1.90, 0.40]`, `70 bpm`
  - `2` Child: `[1.15, 1.50, 0.30]`, `90 bpm`
  - `3` Youth: `[1.50, 2.00, 0.45]`, `66 bpm`
  - `4` Elder: `[1.80, 2.50, 0.80]`, `70 bpm`
  - Hold phase: `0.04 + 0.10 * h` s; rate scales by `(1 + 0.42 * excitement)`.
- **Asymmetric waveform (`huy.ts:177`):** Quintic `gecis(u)` on inhale, **`gecis(pow(u, 0.72))`** on exhale (fast initial drop, elongated tail).
- **Coupled skeletal displacements:**
  - Shoulders: `+4.4 * v * nefesGor` mm (`+0.44 * v * nefesGor` cm)
  - Chest (sternum): `+3.5 * v * nefesGor` mm (`+0.35 * v * nefesGor` cm)
  - Head lift: `+0.6 * v * nefesGor` mm (`+0.06 * v` cm); Head pitch: `+0.18 * v * nefesGor` deg (VOR cancels gaze slip!)
  - Nostril flare (`kanat_acan`): `clamp(dv_dt * 0.18, 0.0, 0.60)`
- **Neck tendon motion (SCM / platysma / suprasternal hollow):**
  $$w_{\text{tendon}} = \operatorname{clamp}\!\left(0.32\,v_{\text{inhale}} + 0.28\,\frac{|\psi_{\text{head}}|}{20^\circ} + 0.55\,c_{\text{cold}} + 0.15\,\frac{p_{\text{pulse}}}{0.20}, \;0,\; 1\right)$$
  Drives bilateral sternocleidomastoid ridge normal lift (up to `+0.08 cm` = `0.8 mm`, opposite side weighted higher during head yaw!) and mild suprasternal hollow deepening (`-0.05 cm`), zero mesh seam because it multiplies smoothly by neck anatomical region mask.
- **Cardiac pulse (`huy.ts:323`):** Phase $f = \operatorname{fract}(t \cdot \text{bpm}/60)$, single-beat envelope:
  $$\text{vuru}(f) = \frac{f}{0.14}\exp\!\left(1 - \frac{f}{0.14}\right)\left(1 - \operatorname{gecis}\!\left(\frac{f - 0.75}{0.25}\right)\right)$$
  Head vertical micro-bob: **`+0.05 * vuru(f) mm`**; lateral carotid neck skin pulse: **`+0.20 * vuru(f) mm`** along the anterolateral SCM mask.

#### (F) Brow/Lip Micro-Twitches, Stagger & Alive-Hold Drift (`huy/huy.ts:45, 78, kanal.ts`)
- **Zero dead holds (`dalga`):** Every held expression/neutral muscle modulates by `±6.5%` (bilateral) or `±5.0%` (unilateral) across hash-seeded `0.5–1.3 s` quintic slots (`~0.3–1 Hz`).
- **Bilateral asymmetry:** Left/right channels carry **`20–40 ms` onset offset** and **`8–18%` amplitude difference** (never robotically mirrored!).
- **3-layer emotional stagger (`BIRAK`):**
  - Onset: **eyes (`+0 ms`) → brows (`+45 ms`) → mouth (`+95 ms`)** *(surprise flips: brows lead by `-200 ms`)*.
  - Offset release windows `[delay, release_dur]` (s): eyes `[0.00, 0.85]`, brows `[0.03, 1.00]`, mouth `[0.07, 1.20]`, jaw/pressure `[0.10, 1.45]`, head `[0.05, 2.10]`.
- **Subtle brow/lip micro-twitches:** Sparse PCG3-gated quintic pulses (`1–2` per `10 s`, peak `0.06–0.14` normalized AU, duration `0.18–0.42 s`, strictly unilateral or `25 ms`-staggered): inner/outer brow flick (`alin_dis` / `inen`), subtle orbicularis/lip-corner twitch (`elmacik_buyuk` / `gamze` / `cene_ucu` / `agiz_ic`). **Hard ceiling:** total idle twitch amplitude scaled by `expr_scale` (so big-jawed or deep-set identities never crease or half-shut their eyes!).

#### (G) Reference WGSL Kernel Skeleton (`stdlib/character/living_huy.wgsl`)

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Zero-binding, zero-shmem, zero-override, 100% det:true stateless micro-life module.
// All internal lengths in mm, angles in deg; exported spatial deltas in cm (x 0.1).

const HUY_PI: f32 = 3.14159265359;
const HUY_KAPPA_DEG: vec2f = vec2f(5.5, -1.5);
const HUY_LID_CLOSED_MM: f32 = 9.3;

fn huy_pcg3(v_in: vec3u) -> vec3u {
    var v = v_in * 1664525u + 1013904223u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    v ^= v >> vec3u(16u);
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    return v;
}

fn huy_hash01(slot: i32, channel: u32, seed: u32) -> f32 {
    return f32(huy_pcg3(vec3u(bitcast<u32>(slot), channel, seed)).x >> 8u) * (1.0 / 16777216.0);
}

fn huy_gecis(u_in: f32) -> f32 {
    let u = clamp(u_in, 0.0, 1.0);
    return u * u * u * (10.0 - 15.0 * u + 6.0 * u * u);
}

fn huy_rail(t: f32, period_s: f32, ch: u32, seed: u32) -> f32 {
    let scaled = t / max(period_s, 1e-4);
    let slot = i32(floor(scaled));
    let u = scaled - f32(slot);
    let a = huy_hash01(slot, ch, seed) * 2.0 - 1.0;
    let b = huy_hash01(slot + 1, ch, seed) * 2.0 - 1.0;
    return mix(a, b, huy_gecis(u));
}

fn huy_soft_clamp(v: f32, k: f32, L: f32) -> f32 {
    let av = abs(v);
    if (av <= k) { return v; }
    return sign(v) * (k + (L - k) * tanh((av - k) / max(L - k, 1e-4)));
}

fn huy_pupil_radius_mm(F: f32, age: f32) -> f32 {
    let p = pow(max(F, 1e-3) / 846.0, 0.41);
    let d0 = 7.75 - 5.75 * (p / (p + 2.0));
    let d_age = d0
        + (age - 28.58) * (0.02132 - 0.009562 * d0)
        + 0.0025 * max(0.0, age - 58.0)
        - 0.0068 * clamp(58.0 - age, 0.0, 40.0);
    return clamp(d_age * 0.5, 0.9, 3.9);
}

fn huy_blink_curve(t_loc: f32, agir: f32) -> f32 {
    let t = t_loc / max(agir, 0.5);
    if (t <= 0.0) { return 0.0; }
    if (t < 0.134) {
        let u = t / 0.134;
        return u * u * (1.95 - 0.95 * u);
    }
    if (t < 0.138) { return 1.0; }
    let s = (t - 0.138) / 0.064;
    if (s * 0.064 >= 0.48) { return 0.0; }
    return (1.0 + 0.5 * s) * exp(-s);
}

fn huy_pulse_env(t: f32, bpm: f32) -> f32 {
    let f = fract(t * (bpm / 60.0));
    let x = f / 0.14;
    return x * exp(1.0 - x) * (1.0 - huy_gecis((f - 0.75) / 0.25));
}

// Evaluates 4-phase breath (value v in [0,1], approximate velocity dv/dt for nostril flare).
fn huy_breath_eval(t: f32, timing: vec3f, excite: f32) -> vec2f {
    let rate_mul = 1.0 + 0.42 * clamp(excite, 0.0, 1.0);
    let t_in = timing.x / rate_mul;
    let t_hold = 0.07;
    let t_ex = timing.y / rate_mul;
    let t_pa = timing.z / rate_mul;
    let cyc = t_in + t_hold + t_ex + t_pa;
    let tau = fract(t / cyc) * cyc;
    if (tau < t_in) {
        let u = tau / t_in;
        let v = huy_gecis(u);
        let dv = (30.0 * u * u * (1.0 - u) * (1.0 - u)) / t_in;
        return vec2f(v, dv);
    }
    if (tau < t_in + t_hold) { return vec2f(1.0, 0.0); }
    if (tau < t_in + t_hold + t_ex) {
        let u = (tau - t_in - t_hold) / t_ex;
        let v = 1.0 - huy_gecis(pow(max(u, 1e-6), 0.72));
        return vec2f(v, 0.0);
    }
    return vec2f(0.0, 0.0);
}
```
*(In `huy_eval(params: HuyParams) -> HuyState`, compose the helpers above with `huy_rail` for saccade triangle, micro-saccades, hippus, drift, and brow/lip micro-twitches, apply `huy_blink_curve` with `8–16 ms` L/R lag, apply `huy_lid_contact_push_mm` after `lid_sweep` in the vertex pass, and scale output deltas `× 0.1` to `cm`.)*

---

## 2. `DrapeBasis.bin` Incompressible Lip-Contact ABI Hook (Verified!)

### 2.1 Ground-Truth Binary Verification (Measured Directly on Disk)

Verified `out/aaa_hero_unified/tables/` (symlinked from `skyrim_max` intact tables) via Python `array("f")`:

| File | Bytes | `f32` Count | Exact Structure | Measured Values / Guards |
|---|---:|---:|---|---|
| **`DrapeBasis.bin`** | `491,504 B` | `122,876` | `30,719` `vec4f` = **`1,807 × 17`** (`rem = 0`, 100% finite) | Row `0`: mean residual; rows `1..16`: rank-16 modes (all `.w = 0.0`). Mean norm: med **`0.00033 cm`**, p99 **`0.08122 cm`**, max **`0.19122 cm` (`1.9122 mm`)**; mode 0 max **`0.28495 cm`**. |
| **`DrapeMeta.bin`** | `285,136 B` | `71,284` | **`17,821` `vec4f`** (100% finite) | `.x = drape_idx ∈ [-1, 1806]` (`1,807` active — **exact bijection!**); `.y = tusk_mask` (`12,466`); `.z = skin_ext_flag` (`11,460`). |
| **`Pose_human_smile_after.bin`** | `384 B` | `96` | `24` `vec4f` | `rA_L = rA_R = 0.00000`, `‖c‖ = 0.00000` → **`has_tusks == false` (safely gated off!)** |
| **`Pose_orc_snarl_after.bin`** | `384 B` | `96` | `24` `vec4f` | `rA_L = rA_R = 0.48000 cm`, `‖c‖ = 0.70853`, `[17]=(1,1,1,1)`, `[18]=(0.004, 0.055, 1.0, 0.78)` |
| **`Rest_human.bin`** | `855,408 B` | `213,852` | `17,821 × 3` `vec4f` | Bbox `(-12.556, 6.417, -9.216) .. (12.572, 40.624, 14.767)` **cm** |

### 2.2 Exact `mm` (Claude `lip_pairs.npz`) → `cm` Tangent-Frame Conversion (Verified)

Claude's `~/git/skyrim_max/output/human-plan/experiments/frontier/lip_pairs.npz` (`12.08 MB`) provides `rest`, `copied`, `surface`, `flesh`, `flesh_minus_copied` (`17,821 × 3`, `float32`) in **world XYZ, millimeters**.  
Loft's `DrapeBasis.bin` and `gnm_unified_rig.wgsl` operate in **local orthonormal tangent frame $F_v = [T_v, B_v, N_v]$, centimeters**:

1. **Unit conversion (exact):**
   $$\Delta p_{\text{world,cm}}[v] = 0.1 \times (\text{flesh\_mm}[v] - \text{copied\_mm}[v])$$
   *(Check: `1.9122 mm` orc max residual × `0.1` = `0.19122 cm`, matching `DrapeBasis.bin` directly!)*
2. **Orthonormal frame $F_v = [T_v, B_v, N_v]$ at vertex $v$ (computed on pre-drape `copied_cm` = `BodyEye`):**
   - Area-weighted 1-ring normal: $N_v = \operatorname{unit}\!\left(\sum_{(a,b)\in\text{Ring}[v]} (p_a - p_v)\times(p_b - p_v)\right)$
   - Reference axis: $r = (1,0,0)$ if $|N_v.x| \le 0.9$, else $(0,0,1)$ *(see continuity note below!)*
   - $T_v = \operatorname{unit}(r - (r\cdot N_v)\,N_v)$, $\quad B_v = \operatorname{unit}(N_v \times T_v)$
   - **Handedness check:** $T_v \times B_v = T_v \times (N_v \times T_v) = N_v \implies \det([T_v, B_v, N_v]) = +1$ (right-handed orthonormal!).
3. **Pack (inverse, offline Python packer):**
   $$d_{\text{loc}} = F_v^T \,\Delta p_{\text{world,cm}} = \bigl(\Delta p_{\text{world,cm}}\cdot T_v,\; \Delta p_{\text{world,cm}}\cdot B_v,\; \Delta p_{\text{world,cm}}\cdot N_v\bigr)$$
   Write `DrapeBasis[drape_idx * 17u + 0u] = vec4f(mean_d_loc, 0.0)` and `1..16` = top-16 SVD modes in `d_loc` (`0.0` in `.w`).
4. **Apply (runtime WGSL, `gnm_unified_rig.wgsl:L386–423`):**
   $$p' = p + s_{\text{drape}} \cdot \bigl(T_v\,d_{\text{loc}}.x + B_v\,d_{\text{loc}}.y + N_v\,d_{\text{loc}}.z\bigr)$$
   **Round-trip exactness:** $F_v (F_v^T \Delta p_{\text{world,cm}}) = \Delta p_{\text{world,cm}}$ to `< 1e-6 cm` (`f32` precision).

> [!WARNING]
> **Subtle Discontinuity Found in Legacy `gnm_unified_rig.wgsl:L389–392`:** The hard branch `if abs(N_v.x) > 0.9 { ref_vec = vec3f(0.0, 0.0, 1.0); }` flips `(T_v, B_v)` discontinuously by ~90° if a lip-corner vertex normal ever crosses `|N_v.x| = 0.9` during a big snarl/grin! **Wave 3 fix:** replace with **Duff et al. (2017) branchless orthonormal basis** on the **rest-frame** normal $N_v^{\text{rest}}$ (or smoothly rotate $(T_v, B_v)$ via `gnm` 1-ring tangent `e_0` if `DrapeBasis` is re-packed with the matching frame!). **Do NOT swap the runtime tangent builder without re-packing `DrapeBasis.bin` with the identical rule!**

### 2.3 Closing Claude's Explicit `14_LIP_FLESH.md` Gaps (Zero Cost Increase)

From `~/git/skyrim_max/frontier/14_LIP_FLESH.md` and `13_skyrim_max_handoff_lessons.md`:
1. **Strict `has_tusks` isolation (MANDATORY):** Gate **both** `DrapeBasis` and `sdRoundCone` tusk clamp on `let has_tusks = PoseParams[13].w > 0.001;` (or explicit `ARCHETYPE_EAR_GROOM[subject].has_tusks`). Prevents the `1.9122 mm` orc residual from leaking onto humans or elves (`subject ∈ {0, 1, 2, 4}`).
2. **Closed-mouth live lip-on-lip contact rule (MISSING in legacy `lane02`!):** `14_LIP_FLESH.md` explicitly flagged that closed mouths have no live lip-on-lip separation rule (`sdRoundCone` only guards tusks). Add a **0-buffer analytical mid-plane unilateral clamp** inside `drape_tusk` (runs only when `lip_close_w > 0.3` and `!has_tusks` or between tusks):
   - Given live upper-margin partner `p_opp` (paired via existing `upper/lower` lip ring ID or `y_lip_seam(x)` cubic evaluated in `PoseParams`), prevent crossing the wet contact plane with **`0.020 cm` (`0.20 mm`)** half-thickness separation (`0.5 * (p_up + p_lo) ± 0.010 cm * up_vec`) and soft forward bulge `0.35 * overlap * fwd_dir` (preserving pressed-lip volume — matching `14_LIP_FLESH.md`'s finding that real pressed lips bulge mostly **forward**, not sideways!).
3. **15-pair validation caveat:** `lip_pairs.npz` (`5` faces × `3` expressions = `15` cases) has `0/15` inverted-tet-free solves (`5–55` of `~64k` inverted) and misses pucker volume on `5/5` faces (`worst -1.74%`). Use `lip_pairs.npz` **strictly as an ABI / round-trip integration smoke test**, NOT to train a production rank-16 basis.
4. **Do NOT use retracted target:** Partner retracted *"20% squeeze bulges 25% beside the tusk"* — never enforce it as a CI gate.

### 2.4 Packing `drape_tusk` Under Wave 3's `<= 6` SSBOs/Stage Red Line

Legacy `gnm_unified_rig.wgsl::drape_tusk` bound **`7` storage buffers** (`6R + 1W`: `PoseParams`, `BodyInC`, `Stars`, `Ring`, `DrapeMeta`, `DrapeBasis`, `Body`). In `scenes/head_hero_v2/`, pack cleanly into **`6 / 6` SSBOs/stage** (including `loft_params`):

| Slot | Role | Buffer | Notes |
|---:|---|---|---|
| `@group(0) @binding(2)` | Read | `loft_params` | Built-in uniform/storage slot (counts as 1 of 6) |
| `1` | Read | `BodyEye` | Post-`eyelid_cornea` + `lid_sweep` + `huy_lid_contact_push_mm` positions (`cm`) |
| `2` | Read | `HeadTopo` | Packed `Stars` + `Ring` (`FacetTier0`) behind 64 B header (0 `override` via header offset!) |
| `3` | Read | `MacroAgeExprBuf` | Packed `PoseParams[24]` + `DrapeMeta[17821]` + `DrapeBasis[1807×17]` behind 64 B header (gated by `has_tusks` + `enable_drape`) |
| `4` | Read | `SceneOpticalBuf` | Optional `lip_close_w` / `y_lip_seam` / `LivingHuyState` (if not in `MacroAgeExprBuf`) |
| `5` | Write | `BodyFinal` | Post-drape, post-tusk, post-lip-seam positions (`cm`) |

*(Peak = `6 / 6` SSBOs/stage, `0 B` shmem, `0` `override`, `0` new Rust LOC, **`<= 0.050 ms`** target budget.)*

---

## 3. Acceptance Gates (When Implemented in Wave 3)

| Gate | Pass Criterion |
|---|---|
| Static check | `loft check --offline --json` → `det: true`, `0 B` shmem on rig/living-huy passes, `<= 6` SSBOs/stage, `0` `override` |
| Temporal determinism | Rendering `t = 12.345 s` directly vs after 300 stepped frames produces **bit-identical RGBA hashes** |
| Corneal clearance | `0` eyelid vertices inside `R = 8.0 mm` cornea (`min z >= z_cornea + 0.14 mm`) across full blink `w ∈ [0, 1]` and `±18°` gaze |
| `DrapeBasis` round-trip | `lip_pairs.npz` (`flesh - copied`) packed in `cm` `[T_v, B_v, N_v]` reconstructs world `XYZ` with **max error `< 1e-5 cm`** (`< 1e-4 mm`) |
| `has_tusks` isolation | Switching `subject = 0/1/2/4` produces **exact `0.0000 mm`** delta from `DrapeBasis.bin` (`1.9122 mm` orc residual never leaks) |
| Closed-mouth lip seal | `0` lip-in-lip crossings under pressed-lip `expr = 1` (forward bulge, zero pinching spikes) |
| GPU cost | `drape_tusk` + `living_huy` combined **`<= 0.050 ms`** uncontended on Apple M4 Metal |
