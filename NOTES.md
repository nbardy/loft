# Wave 1.6 Director's Cut — Obsidian Monolith Golem (`rollout/epic-v2/neon-director-cut`)

**Base commit:** `335af142` (`hero/continuum-v1`, containing merged Wave 1.5 winners)
**Constraint:** `0 LOC` in `crates/` — pure `stdlib/motion/` and `scenes/monolith_golem/` only. All `.mp4` encoded with `libx264 -pix_fmt yuv420p -crf 18 -movflags +faststart`.

---

## 2026-12-04 · Attempt 1 · Gorilla Knuckle-Vault Arm-Hoist Run + Dual-Signal Lava + Cinematic Camera

### Diagnosis of Wave 1.5 Feedback
- **Strengths to preserve & elevate:** Expressive roar jaw-drop cavern, facial acting, asymmetrically cocked stone brow in the "what, fight me!" stance, curved Bézier overswing chest beats with opposite counterbalance arm & sternum recoil, and zero-snap soft-IK (`0` snaps, `0.0 mm` planted drift).
- **Primary defect to replace:** Both Wave 1.5 walks were *"a little too waddly — he should run on his knuckles and lift his trunk via his arms like a real gorilla."* Wave 1.5 used a slow diagonal 1-limb-at-a-time walk (`0.77 m/s`) with `±11°` lateral roll sway.

### Hypothesis & Biomechanical / Visual Architecture
1. **True Gorilla Knuckle-Vault Arm-Hoist Run (`0.0–2.4 s`):**
   - Replace the slow alternating waddle with an explosive **3-cycle charging silverback rotary knuckle-vault run** (`T_cycle = 0.80 s`, covering `3.30 m` along `yaw = 0.56 rad` at `~1.38 m/s`!).
   - In each `0.80 s` arm-vault bound (`arm_vault_hoist` in `stdlib/motion/springs.loft`):
     - **Reach & Knuckle Plant:** Both long front arms plant far ahead of the shoulders with a natural rotary lead-lag (`~0.08 s` between L and R fists) and stay **rock-solid pinned on the floor (`0.000 mm` drift!)**.
     - **Pendulum Arm-Hoist Vault:** While both knuckles bear the load, the shoulders & lats **dynamically hoist the ribcage and hips UPWARD (`+0.25–0.30 m` vertical excursion!) and SURGE FORWARD through the planted arms** like a charging silverback vaulting on twin basalt crutches!
     - **Tucked Rear-Leg Gather:** While the arms hoist the trunk high, both hind legs lift off (`0.20 m` clearance, `0.06 s` lead-lag) and **tuck forward underneath the vaulted hips**, slamming down forward to catch the weight with a heavy downward spring compression (`-1.05 m/s` impulse) as the front arms whip high and far forward (`0.26 m` lift arc) into the next vault!
     - **Zero Waddle:** Lateral body roll drops from `±11°` to `<= 4.5°` asymmetric rotary tilt; energy drives unmistakably UP and FORWARD through the shoulders!
     - On Vault #3 (`1.90–2.40 s`), hard knuckle-plant braking arrests the charge cleanly at the center Dais (`[0, 0]`)!
2. **Dual-Signal Sound-Driven Lava Glow (`rumble_signal` + `roar_peak_signal`):**
   - Port the canonical `orbital_fissures` 4-branch forked fracture network from `scenes/monolith_golem/obsidian_part.wgsl` directly onto the animated expressive `head_field_expr` in `motion_clay.wgsl`!
   - **`rumble_signal(t) ∈ [0, 1]`** (rises through `2.4–3.9 s` pivot & **look-up inhale anticipation**): physically expands the **spatial reach/scope** of glowing molten fracture seams outward from both eye sockets across the brow, nasal ridge, and cheek fractures (`0.00 m → 0.46 m`), plus subtle seismic footfall throb!
   - **`roar_peak_signal(t) ∈ [0, 1]`** (erupts `3.9–5.3 s` jaw-drop roar): surges eye & fracture-seam **HDR light magnitude (`1.0× → 4.5×`)** while shifting blackbody emission continuously from **warm molten amber-orange (`[1.0, 0.46, 0.07]`) → fierce incandescent volcanic crimson-red (`[1.0, 0.08, 0.015]`)** with live crimson-orange bounce radiance across brow, cheeks, and shoulders!
   - **Pre-roar Look-Up Anticipation (`3.15–3.92 s`):** Before erupting into the roar, the Golem hunches his chest down slightly while **tilting his head & blazing eyes UPWARD** as glowing lava fissures spider outward across his brow and cheeks!
3. **Cinematic Camera Choreography (`motion_clay.wgsl` + `act_camera_tremor` in `stdlib/motion/act.loft`):**
   - `0.0–2.4 s`: Low-angle dynamic 3/4 tracking dolly running alongside the charging arm-vault run (keeping the full arm-hoist silhouette + stationary floor scale marks crystal clear!).
   - `2.4–3.9 s`: Crane-down & slow push-in as he plants his left fist, pivots to lock gaze, and tilts his head up while lava seams spider outward (`rumble_signal`).
   - `3.9–5.3 s`: Tight visceral low-angle hero push-in on the jaw-drop roar as glow surges orange → crimson-red (`roar_peak_signal`).
   - `5.3–6.6 s`: Dynamic slight-3/4 chest-beat framing + **damped shockwave camera micro-tremor** (`act_camera_tremor`) on every dense-stone sternum impact (`5.66 s`, `6.02 s`, `6.38 s`)!
   - `6.6–8.0 s`: Heroic low-angle pull-back & slow lateral drift framing the full `4.8 m` splayed-finger "what, fight me!" challenge stance + asymmetrically cocked brow!

### Alternatives Considered
- **Alternating 1-arm-at-a-time fast walk:** Rejected — still produces alternating lateral hip/shoulder sway (waddle) instead of the unmistakable dual-knuckle arm-hoist vault of a charging gorilla.
- **Static camera during arm-vault run:** Rejected for the Director's Cut — a `3.3 m` charging run would start too small or exit frame; a low-angle dynamic tracking dolly keeps the Golem heroic throughout the charge while the crisp meter-scale floor grid proves zero foot/knuckle sliding! (We also provide a close side/3/4 tracking audit camera for `gorilla_arm_vault_run_neon_h264.mp4`!)

### Predicted Measurable Targets
- `zero_ik_snaps = true`, `0` snaps across all 193 frames (`min_elbow >= 30°`, `min_knee >= 55°`).
- `max_planted_wrist_drift < 1.0 mm` (target `0.000 mm`) during every arm-vault stance!
- Arm-vault vertical trunk hoist excursion `>= 0.24 m` during `0.0–2.4 s`; lateral roll `<= 5.5°` (zero waddle!).
- `0` non-finite HDR pixels across all 5 beats including blazing crimson-red roar peak.

### Observed Result
Pending kinematics prototype & preview inspection.
