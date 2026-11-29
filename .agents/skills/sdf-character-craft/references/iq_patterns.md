# IQ Character & Lighting Math Recipes (Loft / WGSL Reference)

Concrete mathematical patterns distilled from Inigo Quilez's *"Painting a Character with Maths"* (`WsSBzh` / `8--5LwHRhjk`) adapted for Loft `.loft` and `.wgsl`.

---

## 1. C² Smooth Symmetry & Tapered Head Mass

```loft
# Smooth absolute value — zero vertical seam down nose/forehead/chin!
# NOTE for Loft `Traced` shapes: interval Lipschitz analysis bounds
# `sqrt(x*x + k)` conservatively near `x = 0` (`|x|/sqrt(k)`).
# Use `sabs` freely in materials & `VolField` `f_base` GPU-baked fields;
# inside `Traced` geometry `shape()`, prefer bilateral `smin(left_prim, right_prim, k)`
# to get BOTH a C² seam-free midline AND exact interval-proved `L = 1.0000`.
fn sabs(x: f, k: f) -> f = sqrt(x * x + k)

# Tapered-Y jaw/cranium ellipsoid (radii vary linearly with y)
fn tapered_ellipsoid(p: rgb, r_bot: rgb, r_top: rgb, y0: f, y1: f) -> f {
  let u = clamp((p.y - y0) / (y1 - y0), 0.0, 1.0)
  let r = mix(r_bot, r_top, u)
  let k0 = length(p / r)
  let k1 = length(p / (r * r))
  k0 * (k0 - 1.0) / max(k1, 1e-5)
}

# Smooth head-only rotation keeping torso locked (cubic smoothstep transition in y)
# Apply to point `p` before evaluating head SDF:
#   let w = smoothstep(y_neck_bot, y_neck_top, p.y)
#   rotate p around neck pivot by (yaw * w, pitch * w, roll * w)
```

---

## 2. Two-Stage Eye Socket + Wrapped Eyelids + Blink

1. Carve broad orbital hollow with `smax(head, -ellipsoid(p_sym - sock_outer_c, sock_outer_r), k_broad)`.
2. Carve tighter eyeball pocket with `smax(head, -ellipsoid(p_sym - sock_inner_c, sock_inner_r), k_tight)`.
3. Form eyelids that wrap eyeball curvature cleanly:
   - `lid_shell = abs(sphere(p_sym - eye_c, eye_r + 0.0025)) - 0.0022`
   - Slice open with upper/lower angled planes rotated by blink amount `bl`:
     - Upper lid opens when `dot(p_eye, n_upper(bl)) < 0`
     - Lower lid opens when `dot(p_eye, n_lower(bl)) < 0`
   - `smin(head, lid_shell_cut, 0.003)` + subtle lower eye-bag torus.
4. **Real-Time 2-Layer Parallax Cornea Eye (`stdlib::lighting::pixar_eye::pixar_eye_bsdf`):**
   ```loft
   use stdlib::lighting::pixar_eye::pixar_eye_bsdf
   # `ed`: normalized eye-local direction (+Z forward out of pupil)
   # `eye_sign`: -1.0 for left eye (p.x < 0), +1.0 for right eye (p.x > 0)
   # `lid_shadow_y`: vertical eye-local threshold where upper lid shadow begins (e.g. 0.26)
   # Includes corneal parallax pull, dark limbal ring, radial stroma + golden collarette,
   # opposite caustic crescent, upper-lid shadow, pink inner caruncle, wet coat(0.95, 0.032).
   let eye_bsdf = pixar_eye_bsdf(
     ed,
     [0.14, 0.40, 0.54],   # iris_col
     [0.64, 0.48, 0.22],   # collarette_col
     0.18, 0.44,           # pupil_r, iris_r
     0.26, eye_sign,       # lid_shadow_y, eye_sign
     [0.35, 0.42],         # hl_dir (catchlight direction in XY)
   )
   ```
   *(Lightweight fallback: `stdlib::lighting::lookdev::corneal_iris(ed, base_iris)`.)*

---

## 3. Volumetric Hair Locks (3 Curves → 24 Locks → 72 Braided Tubes)

Instead of 1-bit ribbons:
1. Evaluate a base quadratic Bezier curve distance `(d_curve, t_param, local_u, local_v)`.
2. Apply **bounded domain repetition** in `x` (3 periods) and `z` (2 periods) with cosine wave distortion along `y`:
   - `id = clamp(round(p.x / cell), -1.0, 1.0)`
   - `p_rep.x = p.x - cell * id`
3. In the curve's `(local_u, local_v)` perpendicular plane, spin 3 sub-circles as `t_param` advances:
   ```wgsl
   let spin = t_param * 18.0 + hash(id) * 6.2831;
   var d_braid = 1e5;
   for (var k = 0; k < 3; k++) {
     let a = spin + f32(k) * 2.0943951;
     let off = vec2<f32>(cos(a), sin(a)) * (tube_r * 0.55);
     d_braid = min(d_braid, length(local_uv - off) - tube_r * 0.52);
   }
   ```
4. Modulate `tube_r` with gentle high-frequency ridge noise along `t_param` to suggest fine strands without aliasing.

---

## 4. Plush Shelled Hoodie + Art-Directed Interior Occlusion

```loft
# 1. Shell FIRST (`abs(d) - thickness`), THEN slice the front opening (`smax`) so the hood stays open!
#    (Slicing before shelling shells the flat cut plane too, creating a solid shield across the face!)
let hood_wall = abs(ellipsoid(p_warp - hc, hr)) - 0.012 # 2.4 cm plush double-layer hood wall
let hood_open = smax(hood_wall, plane_cut_front, 0.015)

# 2. Low-freq macro drape warp (before SDF eval):
#    p_warp = p + [0.014 * sin(p.y * 9.0 + p.z * 5.0), 0.008 * sin(p.x * 11.0), 0.012 * cos(p.y * 7.0)]

# 3. Hand-painted interior & face-frame occlusion (layered ON TOP of physical AO!):
#    Interior darkening where surface normal faces inward toward hood center `hc`:
let inward = smoothstep(-0.1, 0.7, dot(n, normalize(hc - p)))
let depth_z = smoothstep(z_front, z_back, p.z)
let hood_interior_ao = mix(1.0, 0.12, inward * depth_z)
#    Face-frame AO cast onto forehead/cheeks near hood opening:
let face_frame_ao = 1.0 - 0.65 * smoothstep(0.08, -0.02, hood_outer)
```

---

## 5. Living Skin Lighting (Normalized AO + Terminator SSS + Bounce + Grade)

```loft
# 1. Normalized multi-scale AO (NEVER clamp mild creases to 0.0!)
#    Use micro taps for portraits: [0.006, 0.016, 0.038, 0.085, 0.18]
#    occ_norm = occ / w_sum;  ao = clamp(1.0 - 0.82 * occ_norm, 0.12, 1.0)
#    Warm-tinted skin AO (hemoglobin bounce in crevices, never black soot):
let skin_ao = mix([ao * ao * 0.55, ao * ao * 0.30, ao * ao * 0.25], [ao, ao, ao], ao)

# 2. Subsurface warm red right at slightly negative N·L terminator:
#    NOTE: NEVER write `pow(x, 2.0)` in WGSL/Loft if `x` can be negative (Metal returns NaN -> pitch black!).
#    Always compute `let u = ...; exp(-(u * u))` and guard `pow(max(base, 1e-5), exp)`!
let nl_raw = dot(n, sun)
let diff = clamp(nl_raw, 0.0, 1.0) * shadow
let su = (nl_raw + 0.12) / 0.34
let sss_term = exp(-(su * su)) * (0.35 + 0.65 * shadow)
let sss_rim  = pow(max(1.0 - max(dot(n, v), 0.0), 1e-5), 3.0) * ao

# 3. Three-point + directional environment bounce:
let sky_fill = clamp(0.5 + 0.5 * n.y, 0.0, 1.0) * ao * [0.22, 0.32, 0.48]
let env_bounce = clamp(dot(n, bounce_dir), 0.0, 1.0) * ao * bounce_col
let col = albedo * (diff * key_col + sky_fill + env_bounce)
        + albedo * [0.55, 0.14, 0.08] * (sss_term * 0.42 + sss_rim * 0.25)

# 4. Warm-highlight / cool-shadow grade + parabolic vignette (in post/present):
#    col = col * [1.04, 1.01, 0.94] + [0.004, 0.008, 0.016]
#    vig = pow(clamp(16.0 * uv.x * uv.y * (1.0 - uv.x) * (1.0 - uv.y), 0.0, 1.0), 0.18)
```

---

## 6. Coordinated Non-Robotic Motion Curves

- **Natural blinking (non-periodic feel):** `max(blink_pulse(t, 3.7), blink_pulse(t + 1.3, 5.3))` using coprime periods + sharp `smoothstep` attack/release, wired to eyelids + brow drop + cheek/nose lift + eye-bag thicken.
- **Snappy organic head motion:** `let c = cos(t * w); c * c * c` (spikier hold-and-turn than plain sine — and Metal NaN-safe!).
- **Periodic glance away:** `smoothstep(0.0, 0.18, u) * exp(-4.5 * max(u - 0.18, 0.0))` (fast saccadic look-away, gentle exponential settle back).

---

## 7. Zero-Recompile Live 4-View Sculpt Server (`loft-tools serve`)

```bash
# 1. Start persistent GPU render server once (~1.5s warm compile, 180s auto-idle release):
target/lab/loft-tools serve scenes/pixar_hero.loft --port 7742 --size 512x512 --out-dir out/sculpt

# 2. Nudge live `param` scalars & render a 4-view Sculpt Sheet (Front | 3/4 | 90° Profile | Clay 3/4) in ~60 ms total!
curl -s http://127.0.0.1:7742/render -H 'content-type: application/json' -d '{
  "out": "round_01.png", "size": "512x512",
  "live": { "nose_proj": 0.028, "lip_proj": 0.018, "jaw_w": 0.068 },
  "sheet": [
    { "live": { "cam_yaw": 0.0 } },
    { "live": { "cam_yaw": 0.58 } },
    { "live": { "cam_yaw": 1.57 } },
    { "live": { "cam_yaw": -0.58 }, "clay": true }
  ]
}'

# 3. After structural `.loft` edits (new primitives/expressions), hot-reload without restarting:
curl -s -X POST http://127.0.0.1:7742/reload

# 4. Shut down cleanly and free GPU:
curl -s -X POST http://127.0.0.1:7742/quit
```
