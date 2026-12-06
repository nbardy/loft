# Obsidian Gorilla Volcano v4 — Study `emerge_04_shaman_obsidian_wizard`

## Attempt 1 — Initial Architecture & Kinematics Design Brief (2026-12-06)

### Study Archetype
`emerge_04_shaman_obsidian_wizard`: **Rim Burst -> Deliberate Climb & Gaze Lock -> Authoritative Stomp Ground Slam -> Defiant Glowing-Eye Roar & Chest Beats -> Grand Theatrical Shaman Arm-Sweep Overhead Detonation** (8.5 s, 120 Hz internal simulation -> 24 fps delivery, 0 LOC in `crates/`).

### Hypotheses & Quantitative Predictions
1. **Volcanic Crater & Foreground Arena Spatial Layout**:
   - Crater centered at `(0.0, 0.0, -5.20)`, inner caldera radius `2.80 m`, jagged basalt rim crest at `r = 3.05 m` (`z_front_rim = -2.15 m`, `y_rim = 1.32 m`), outer volcanic apron sloping smoothly down to the flat foreground basalt arena (`y = 0.0`) by `z = +0.55 m`.
   - Active molten lava pool inside the caldera at `y = 0.30 m` with animated swelling/popping viscous magma domes.
   - Prediction: Gorilla starts fully submerged below magma (`pelvis_y = -1.48 m`) in Beat 1 (0.0–1.3 s), then shoots right obsidian arm straight through the crust at `1.30–1.60 s` before grabbing the basalt rim lip at `1.78 s`.

2. **Exact Contact-Locked Kinematics & Zero IK Snaps**:
   - Rim grip targets: `RIM_GRAB_R = (+1.18, 1.68, -2.18)` (locked `1.78–2.65 s`) and `RIM_GRAB_L = (-1.18, 1.68, -2.18)` (locked `2.02–2.65 s`), placing curled fingers flush onto the `y = 1.32 m` basalt lip (`WRIST_RIM_OFFSET = 0.36 m`). Shoulder-to-wrist spans stay within `[1.00 m, 1.75 m]`, strictly below `soft_reach` onset `hs >= 2.00 m`, yielding **< 1 mm rim-grab contact error** (gate `< 5 mm`).
   - Parabolic vault launch (`2.70–3.55 s`): CoM launches from `z = -2.75 m` to `z = +0.55 m` with ballistic arc height `H_arc = 1.95 m`, carrying pelvis apex to `y ~ 2.91 m` (**~1.59 m above the `1.32 m` rim**, gate `> 1.2 m`).
   - Authoritative stomp ground slam (`3.55 s`): Both ankles (`y = 0.222 m`) and both wrists (`y = 0.444 m`) land flush on the `y = 0.0` foreground basalt with **< 1 mm ground-slam contact error** (gate `< 5 mm`), followed by damped vertical/pitch compression springs and seismic camera tremor.
   - Overhead shaman wizard sweep (`5.80–8.50 s`): Smoothly rotate arm `rest_dir` and `pole` upward with arm elevation (`wiz_elev`) so `dot(along, rest_dir) > 0.55` everywhere, eliminating the antipodal 2-bone IK pole singularity during the outward-to-overhead arm sweep. Predict **0 IK snaps** (`max hinge vel < 600 deg/s`, `min hinge angle > 20 deg`) across all 4 limbs.

3. **Strict Beat 4–5 Lava Gating & Eruption Synchronization**:
   - `rumble_signal` and `roar_peak_signal` remain strictly `0.0000` throughout Beats 1–3 (`t <= 4.00 s`).
   - Eyes & 4-branch carved orbital fissures ignite amber -> incandescent crimson at `t = 4.02–4.40 s` during the defiant roar & 3 chest beats (`4.74 s, 5.10 s, 5.46 s`), remaining ablaze through the shamanic arm-sweep conjuring in Beat 5.
   - Wizard arms hit overhead apex at `t = 7.05 s`; behind-him volcano detonation peaks at `t = 7.12 s` (**0.07 s sync offset**, gate `<= 0.15 s`), firing a 10+ m incandescent lava fountain, ash mushroom plume, ballistic magma bombs, and radial shockwave ring.

4. **True Jet-Black Volcanic Obsidian Shading**:
   - Replace pale grey clay albedo (`0.145–0.205`) in `motion_clay.wgsl` and `fast_motion_preview.loft` with true jet-black volcanic glass (`albedo 0.003–0.011`), conchoidal fracture normal ripples, sharp specular cleavage (`roughness 0.06–0.16`), and dynamic fiery caldera backlight reflections.

### Alternatives Rejected
- **Fixed downward `rest_dir` for 2-bone soft IK**: Would approach `dot(along, rest_dir) -> -1` when arms sweep high overhead in Beat 5, risking a sudden elbow pole flip. Smoothly elevating `rest_dir` and `pole` with arm raise phase prevents any discontinuity.
- **Animating the crater rim grab via chest-relative offsets**: Would drift relative to the world-space basalt rim as the torso hauls upward. Using world-space locked rim coordinates (`RIM_GRAB_L/R`) with `soft_arm = 0.03` guarantees sub-millimeter rock-to-hand contact throughout the climb.
- **Darkening the old grey granite shader by a flat scalar**: Would stay matte and muddy instead of reading as specular fractured volcanic obsidian glass. Adding conchoidal cleavage ripples + low roughness (`0.06–0.16`) + strong caldera rim Fresnel makes the jet-black silhouette pop clearly against the glowing volcano.

### Verification Plan (CPU-First while GPU slot is held externally)
1. `./target/lab/loft check` on both `scenes/monolith_golem/motion_preview.loft` and `scenes/monolith_golem/fast_motion_preview.loft`.
2. Exact 120 Hz -> 24 fps Python mirror of `motion_pose.wgsl` (`scenes/monolith_golem/cpu_emerge_audit.py`) computing all 65 posed rock slabs + head + 4-limb IK + volcano geometry -> outputting `renders/motion_audit.json` and `renders/cpu_emerge_12f.webp`.
3. Visual inspection of `renders/cpu_emerge_12f.webp` via `read_file` and iterative tuning until every beat, silhouette, contact, and eruption peak reads unmistakably.
