# `exact_car` → `loft-vir` Live Telemetry & Kinematics Bridge Specification

> Read-only audit of `/Users/nicholasbardy/git/car_self_driving/projects/exact_car/` mapped to Loft's `tools/loft-vir/` PBR racing host (`v3a_vir_host.md`, `v3a_raster_pbr_and_vir.md`).
> Companion converter: [`tools/vir/convert_trace.py`](../../tools/vir/convert_trace.py).

---

## 1. Source Anatomy (`exact_car` Ground Truth)

All `exact_car` physics run in **right-handed Z-up meters/radians/seconds** (gravity `[0, 0, -9.81]`):

| Source File | Key Types / Symbols | Meaning |
|---|---|---|
| `src/road.rs` | `Road`, `stations: Vec<[f64; 6]>` | `road-ribbon-v1`: `[x, y, z, w_left, w_right, banking]`. Forward `fwd = normalize(Δxy)`, left `left = [-fwd.y, fwd.x]`. Height `z(t, d) = z_c(t) + d * bank(t) + kerb_h`. Start heading `atan2(fwd[0].y, fwd[0].x)`. VIR Grand (`vir_grand_v2.json`) is NAD83/UTM 17N minus `(660400, 4047600)` m, `z` = NAVD88 minus `114.41` m. |
| `src/dynamics.rs` | `State<T>` (`NU = 19`) | `p: V3` (chassis COM world pos), `r: M3` (row-major 3×3 rotation relative to design orientation; world chassis axes = `st.r * car.rb0[0]`), `psi` (yoke angle, rad), `th[4]` (lower-arm angles), `rho[4]` (tie-rod roll), `phi[4]` (wheel spin angles, rad), `u[19]` (`[v(3), ω(3), ψ̇, (θ̇, ρ̇, φ̇)×4]`), `temp[4]` (brake K), `gear`, `shaft[2]`. |
| `src/model.rs` | `Car<T>`, `CornerGeo<T>` | Canonical corners: **`0=FL, 1=FR, 2=RL, 3=RR`**. Chassis design frame (`car.rb0[0]` columns): `+x` Forward, `+y` Left, `+z` Up. `car.c0` = chassis design COM (e.g., `[0, 0, 0.55]` m in `sedan_case.json`; design ground plane is `z = 0`). Wheel axle `g.axle` is oriented toward chassis `+y` (Left), so **positive `phi` = forward rolling** (`u[9+3c] = +v / R`). |
| `src/kinematics.rs` | `corner_pose()`, `CornerPose<S>` | Closed-form 3-sphere intersection double-wishbone chart in chassis design frame: `hub: V3`, `axle: V3` (`ur * g.axle`), `rot[UPRIGHT]` (`ur`, index `2`: steer + camber + caster), `rot[WHEEL]` (`wr = ur * M3::rot(g.axle, phi)`, index `4`). |
| `src/dynamics.rs` | `poses()`, `hubs()`, `travel()` | World wheel center: `hub_world[c] = st.p + st.r * (pose[c].hub - car.c0)` (algebraically identical to `st.p + st.r*(com[4]-c0) + rw*wheel_offset`). Wheel travel (bump > 0): `heave[c] = (pose[c].hub - geo[c].hub) · up_design`. |
| `src/session.rs` | `drive()`, `decide()`, `initial_state()` | Rolling start at station 0 (`p = [x0, y0, c0.z + z0]`, `r = R_z(heading)`). Steering ratio: road-wheel steer `δ ≈ spec.gain * psi` (from `decide()`: `rack = atan(2*L*lat/d²) / spec.gain`; e.g., `gain ≈ 1.7455` in `sedan_case.json`). |
| `gpu/probes/road_trace.rs` | `examples/road_trace` | Writes 32 little-endian `f64` per step (`256 B/row`): `[t(1), p(3), r_row_major(9), hubs_FL_FR_RL_RR(12), load(4), station(1), v_fwd(1), psi(1)]`. GPU probe `road_gap.py` uses identical 32-float layout in `f32`. |
| `rl/replay_telemetry.rs` | `Trace::replay()` | JSON `trials[k].telemetry.samples[i] = [step, state49, station, clearance4, gate, out_lap_s, status, best]`, where `state49 = [p(3), r(9), psi(1), th(4), rho(4), phi(4), u(19), temp(4), gear(1)]`. |

---

## 2. Exact Coordinate Transform: `exact_car` Z-up → Loft Y-up

Given `vir_meta.json`'s track origin offset `origin = [ox, oy, oz]` (in Z-up VIR meters; `[0, 0, 0]` if uncentered):

### 2.1 Position & Proper $SO(3)$ Change-of-Basis Matrix $C$

$$
\mathbf{p}_{\text{loft}} = C\,(\mathbf{p}_{\text{zup}} - \mathbf{o}) =
\begin{bmatrix} x - o_x \\ z - o_z \\ -(y - o_y) \end{bmatrix},
\qquad
C = \begin{bmatrix} 1 & 0 & 0 \\ 0 & 0 & 1 \\ 0 & -1 & 0 \end{bmatrix},
\qquad
\det(C) = +1.
$$

Because $C = R_x(-\pi/2) \in SO(3)$ is a **proper right-handed rotation** (not a reflection), handedness and cross products are preserved. Under $C$, the chassis design basis maps to:
- `+X_local` = **Forward** (`C * [+1, 0, 0] = [+1, 0, 0]`)
- `+Y_local` = **Up** (`C * [0, 0, +1] = [0, +1, 0]`)
- `+Z_local` = **Right** (`C * [0, -1, 0] = [0, 0, +1]`)

### 2.2 Rotation Matrix Conjugacy & Euler Angles (`yaw, pitch, roll`)

For any row-major `exact_car` world rotation $R_{\text{zup}} = \text{st.r} \cdot \text{car.rb0}[0] = [r_{ij}]$:

$$
R_{\text{loft}} = C \, R_{\text{zup}} \, C^T =
\begin{bmatrix}
 r_{00} &  r_{02} & -r_{01} \\
 r_{20} &  r_{22} & -r_{21} \\
-r_{10} & -r_{12} &  r_{11}
\end{bmatrix}
\in SO(3).
$$

Its exact intrinsic **Y-Z-X Tait-Bryan** factorization in Loft Y-up (`+X` fwd, `+Y` up, `+Z` right) is:

$$
R_{\text{loft}} = R_y(\text{yaw}) \; R_z(\text{pitch}) \; R_x(\text{roll})
$$

with closed-form extraction (directly from $R_{\text{zup}}$):

```text
yaw   = atan2(r[1][0], r[0][0])            // CCW about +Y_up (turn left > 0)
pitch = asin(clamp(r[2][0], -1.0, 1.0))    // nose UP > 0 (climb / accel squat), nose DOWN < 0 (brake dive)
roll  = atan2(r[2][1], r[2][2])            // right-side DOWN > 0 (body roll in left turn)
```

> **CRITICAL — Ground Reference vs. Physics COM (`car.c0`):**
> `st.p` is the chassis **center of mass** (`c0.z ≈ 0.55 m` above road surface), whereas `gt_car.glb` places tire bottoms at local `Y = 0`. To prevent the car from floating by `c0.z`, convert the **design-origin reference point**:
> $$\mathbf{p}_{\text{ref, zup}} = \mathbf{p} - R_{\text{zup}} \, \mathbf{c}_0, \qquad \mathbf{p}_{\text{ref, loft}} = C (\mathbf{p}_{\text{ref, zup}} - \mathbf{o}).$$
> Wheel hub positions `hub_world[c]` already sit at physical wheel-center height (`Y ≈ tire_radius`), so they transform directly via `C * (hub_world[c] - o)` without subtracting `c0`.

> **CRITICAL — Local Mesh Forward-Axis Alignment:**
> If `gt_car.glb` is authored with `+X` forward, `+Y` up, `+Z` right: `A = I`.
> If `gt_car.glb` uses glTF §3.4 `+Z` forward, `+Y` up, `+X` left: right-multiply the rotation by `A = R_y(+π/2)`.
> If `gt_car.glb` uses `-Z` forward, `+Y` up, `+X` right: right-multiply by `A = R_y(-π/2)`.
> **Never double-apply `C` or subtract `origin` twice** — JSONL emitted by `convert_trace.py` is already in centered Loft Y-up space (`coord_space = "loft_yup"`).

### 2.3 Exact 4-Wheel Poses, Steering, Spin & Suspension Kinematics

For each corner $c \in \{0:\text{wheel\_fl},\; 1:\text{wheel\_fr},\; 2:\text{wheel\_rl},\; 3:\text{wheel\_rr}\}$:

1. **World hub position (Loft Y-up):**
   $$\mathbf{h}_{c,\text{loft}} = C\,(\mathbf{p} + R_{\text{zup}}(\text{pose}[c].\text{hub} - \mathbf{c}_0) - \mathbf{o})$$
2. **World wheel rotation (Loft Y-up, includes exact Ackermann steer + dynamic camber + caster + wheel spin $\phi_c$):**
   $$R_{c,\text{wheel,loft}} = C\,(R_{\text{zup}}\,\text{pose}[c].\text{rot}[\text{WHEEL}])\,C^T$$
   *(Non-spinning brake caliper / upright orientation uses `pose[c].rot[UPRIGHT]` instead.)*
3. **Wheel spin sign:** Positive `phi` rotates around `+y_left` in Z-up, which maps to `-Z_right` in Loft Y-up. Therefore, in scalar form, forward rolling is **`R_z(-wheel_spin)`** about `+Z_right` (already baked into `R_{c,wheel,loft}`).
4. **Scalar road-wheel steer & camber (chassis body frame, `a = rb0[0]^T * pose[c].axle`):**
   - `steer_c = atan2(-a.x, a.y)` (rad, positive = turn left / CCW from above)
   - `camber_c = -side_c * asin(clamp(a.z, -1, 1))` (`side = +1` left, `-1` right; negative = top leans inboard)
5. **Suspension heave, roll, pitch (chassis-relative, separate from road grade/banking):**
   - Per-corner wheel travel (positive = bump compression into wheel arch):
     `heave_c = (pose[c].hub - geo[c].hub) · up_design`
     *(From `road_trace.bin` without `CornerPose`: `hub_loc = c0 + R_zup^T (hb[c] - p)`, `heave_c = (hub_loc - geo[c].hub) · up_design`.)*
   - Aggregate suspension deflection:
     - `susp_heave = 0.25 * (h_fl + h_fr + h_rl + h_rr)` (m, positive = springs compressed)
     - `susp_roll  = atan2(0.5 * ((h_fr - h_fl) + (h_rr - h_rl)), track_width)` (rad, right compression > 0)
     - `susp_pitch = atan2(0.5 * ((h_rl + h_rr) - (h_fl + h_fr)), wheelbase)` (rad, squat > 0, brake dive < 0)

---

## 3. `loft-vir --trace` JSONL Telemetry Schema

One JSON object per line (no header line, so `BufReader::lines()` deserializes every line uniformly).
All spatial coordinates are **Loft Y-up meters centered at `vir_meta.origin`** (`[X, Y, Z]_loft`). All 4×4 matrices are **column-major `f32[16]`** (ready for `wgpu` / WGSL `mat4x4<f32>`).

```json
{
  "t": 0.025,
  "x": 12.345,
  "y": 0.012,
  "z": -45.678,
  "yaw": 0.1152,
  "pitch": -0.0136,
  "roll": 0.0241,
  "steer": 0.0823,
  "wheel_spin": 4.215,
  "heave": -0.0082,
  "susp_roll": 0.0195,
  "susp_pitch": -0.0074,
  "station_m": 15.20,
  "speed_m_s": 32.40,
  "chassis_matrix": [1,0,0,0, 0,1,0,0, 0,0,1,0, 12.345,0.012,-45.678,1],
  "wheels": {
    "wheel_fl": {
      "pos": [13.68, 0.312, -46.46],
      "matrix": [1,0,0,0, 0,1,0,0, 0,0,1,0, 13.68,0.312,-46.46,1],
      "steer": 0.0864,
      "camber": -0.0291,
      "spin": 4.208,
      "heave": 0.0142,
      "load_n": 4120.5
    },
    "wheel_fr": { "...": "..." },
    "wheel_rl": { "...": "..." },
    "wheel_rr": { "...": "..." }
  },
  "controls": {
    "rack_rad": 0.0471,
    "throttle": 0.85,
    "brake": 0.0
  }
}
```

### Backward-Compatible Rust Consumer Contract (`tools/loft-vir/src/track.rs`)

Minimal 8-field lines (`x, y, z, yaw, pitch, roll, steer, wheel_spin`) AND full 4-wheel exact-kinematics lines deserialize into the exact same struct (zero `unsafe`, `#[serde(default)]` on rich fields):

```rust
use serde::Deserialize;

#[derive(Clone, Debug, Deserialize)]
pub struct TraceWheel {
    pub pos: [f32; 3],
    #[serde(default)]
    pub matrix: Option<[f32; 16]>, // column-major Loft Y-up world matrix
    #[serde(default)]
    pub steer: f32,               // rad, CCW about +Y_up
    #[serde(default)]
    pub camber: f32,              // rad, negative = top inboard
    #[serde(default)]
    pub spin: f32,                // rad, forward roll > 0 (apply R_z(-spin))
    #[serde(default)]
    pub heave: f32,               // m, bump compression > 0
    #[serde(default)]
    pub load_n: f32,
}

#[derive(Clone, Debug, Default, Deserialize)]
pub struct TraceWheels {
    pub wheel_fl: Option<TraceWheel>,
    pub wheel_fr: Option<TraceWheel>,
    pub wheel_rl: Option<TraceWheel>,
    pub wheel_rr: Option<TraceWheel>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct TraceSample {
    #[serde(default)]
    pub t: f64,
    pub x: f32,
    pub y: f32,
    pub z: f32,
    pub yaw: f32,
    pub pitch: f32,
    pub roll: f32,
    #[serde(default)]
    pub steer: f32,
    #[serde(default)]
    pub wheel_spin: f32,
    #[serde(default)]
    pub heave: f32,
    #[serde(default)]
    pub susp_roll: f32,
    #[serde(default)]
    pub susp_pitch: f32,
    #[serde(default)]
    pub station_m: f32,
    #[serde(default)]
    pub speed_m_s: f32,
    #[serde(default)]
    pub chassis_matrix: Option<[f32; 16]>,
    #[serde(default)]
    pub wheels: TraceWheels,
}
```

**Wheel Mesh Composition Rule in `loft-vir`:**
- **If `wheel.matrix` is `Some(m)`:**
  - Wheel sub-mesh centered at local `(0,0,0)` (node transform holds design hub): `M_world = m`.
  - Wheel sub-mesh vertices baked at chassis-local design hub `h0`: `M_world = m * T(-h0)`.
- **Fallback (8-field minimal trace, `wheel.matrix == None`):**
  - `M_chassis = chassis_matrix.unwrap_or_else(|| T([x, y, z]) * R_y(yaw) * R_z(pitch) * R_x(roll))`.
  - `M_wheel = M_chassis * T(h0 + [0, heave_c, 0]) * R_y(steer_if_front) * R_z(-wheel_spin)`.
- **Interpolation between samples `i` and `i+1` at query time `t`:**
  - Linearly interpolate `pos`, `heave`, `steer`, `spin`, `camber`, `load_n`.
  - SLERP rotation quaternions extracted from `chassis_matrix` / `wheel.matrix` (or unwrap `yaw` mod `2π` before lerping Euler angles).

---

## 4. Direct Live Rust Exporter Hook for `exact_car` (Reference Snippet)

For zero-overhead direct export from `exact_car` without an intermediate `.bin`, add a small example in `exact_car` (not modified here; `car_self_driving/` is read-only) calling `dynamics::poses(&car, st)` inside `session::drive`'s `watch` closure:

```rust
// Inside exact_car::session::drive(..., |st, _hints| { ... }):
let ps = exact_car::dynamics::poses(&car, st).unwrap();
let r_ch = st.r * car.rb0[0]; // world Z-up chassis basis
let p_ref = st.p - r_ch.mv(car.c0); // ground-plane chassis design origin
let map_pt = |v: V3<f64>| -> [f32; 3] {
    [(v.0[0] - ox) as f32, (v.0[2] - oz) as f32, -(v.0[1] - oy) as f32]
};
let map_rot = |m: M3<f64>| -> [[f32; 3]; 3] {
    let a = m.0;
    [
        [ a[0][0] as f32,  a[0][2] as f32, -a[0][1] as f32],
        [ a[2][0] as f32,  a[2][2] as f32, -a[2][1] as f32],
        [-a[1][0] as f32, -a[1][2] as f32,  a[1][1] as f32],
    ]
};
// For each corner c in 0..4 (["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]):
//   let hub_w = st.p + st.r.mv(ps[c].hub - car.c0);
//   let r_wheel_w = st.r * ps[c].rot[exact_car::model::WHEEL];
//   let heave = (ps[c].hub - car.geo[c].hub).dot(car.rb0[0].col(2));
//   let axle_b = car.rb0[0].transpose().mv(ps[c].axle);
//   let steer = (-axle_b.0[0]).atan2(axle_b.0[1]);
//   let spin  = st.phi[c];
```

---

## 5. Offline Conversion CLI (`tools/vir/convert_trace.py`)

Pure Python 3 standard-library converter supporting all existing `exact_car` trajectory outputs:

```bash
# 1. Convert `exact_car` road_trace binary (32 × f64/row) + case + vir_meta.json:
python3 tools/vir/convert_trace.py \
  --input /path/to/vir_lap.bin --format road_trace \
  --case /path/to/vir_case.json \
  --vir-meta /path/to/vir_meta.json \
  --out /tmp/vir_trace.jsonl

# 2. Convert `actor_replay` JSON (full 49-element State -> exact 3-sphere wishbone kinematics!):
python3 tools/vir/convert_trace.py \
  --input /path/to/replay.json --format actor_replay \
  --case /path/to/vir_case.json \
  --vir-meta /path/to/vir_meta.json \
  --out /tmp/vir_trace.jsonl

# 3. Convert GPU `road_gap.py` f32 telemetry dump, downsampled to 60 Hz:
python3 tools/vir/convert_trace.py \
  --input /path/to/gpu_trace.bin --format road_trace --dtype f32 \
  --vir-meta /path/to/vir_meta.json --fps 60 \
  --out /tmp/vir_trace.jsonl

# 4. Run built-in math/kinematics self-test:
python3 tools/vir/convert_trace.py --self-test
```

Then render with `loft-vir`:

```bash
loft-vir --assets <vir_assets_dir> --trace /tmp/vir_trace.jsonl --camera chase --out /tmp/vir_chase.png
```
