# Obsidian Gorilla v4 · Wave 2: `emerge_01_violent_lunge_slam`

**Worker:** `neon-emerge-1` (`gemini-4-neon-high`)  
**Branch:** `swarm/neon-emerge-v4-emerge_01_violent_lunge_slam`  
**Archetype:** 01 — Violent Explosive Lunge (Explosive Arm Shoot-Up -> One-Arm Vault Launch over Rim -> Heavy Superhero-Gorilla Ground Slam -> Rapid Chest-Pound Roar w/ Glowing Eyes -> Wide Skyward Wizard Arms + Towering Vertical Volcano Blast Behind Him)  
**Duration:** 8.50 s (`120 Hz` simulation -> `24 fps` delivery, 205 frames)  
**Constraints:** `0 LOC` in `crates/`, zero `cargo build`, CPU-first verification (`./target/lab/loft check` + exact 120 Hz -> 24 fps CPU 12-frame perspective storyboard `renders/cpu_emerge_12f.webp` + quantitative `renders/motion_audit.json`).

---

## Attempt 1 · Complete 5-Beat Volcano Emergence + True Jet-Black Obsidian Architecture

### Hypothesis
Replacing the grounded-v3 diagonal walk with an 8.50 s 5-beat **volcanic caldera emergence -> one-arm vault launch -> superhero-gorilla ground slam -> rapid chest-pound glowing-eye roar -> obsidian gorilla-wizard volcano detonation** arc requires four coupled engineering upgrades in `scenes/monolith_golem/{motion_preview.loft,motion_pose.wgsl,motion_clay.wgsl}` and `scenes/monolith_golem/fast_motion_preview.loft`:

1. **Shared Volumetric Caldera & Foreground Basalt Geometry (World-Space Exact):**
   - Volcanic crater centered at `(0.0, 0.0, -4.60)` with inner caldera radius `R_INNER = 2.60 m`, jagged basalt crater rim crest `Y_RIM = 0.85 m` (front lip at `z = -2.00 m`, flattened grab shelf at `(-0.88, 0.85, -1.96)`), and active bubbling molten lava pool at `Y_LAVA = 0.28 m` with animated swelling magma domes (`+0.26 m` blisters).
   - Foreground dark basalt landing plane at `y = 0.0 m` (`z > -1.4 m`).
   - Beat-5 vertical volcano blast geometry & volumetric incandescent fountain rising straight from `(0.0, 0.28, -4.60)` up to `y ≈ 13.0 m` directly behind the gorilla, paired with a billowing ash crown and expanding radial shockwave ring.

2. **Exact 120 Hz -> 24 fps Contact-Pinned & Ballistic Kinematics (`motion_pose.wgsl`):**
   - **Beat 1 (`0.00–1.30 s`):** Gorilla submerged inside magma (`com_z = -3.75 m, com_y = -2.35 m`, crown beneath `y = 0.28 m` lava surface). Eyes and orbital fissures strictly `0.000`.
   - **Beat 2 (`1.30–2.30 s`):** At `1.30 s`, character-right arm (`rig L`, `-X`, reach `2.158 m`) rockets straight vertically out of the magma (`wr_l` peak `y = 2.55 m` at `1.72 s`), then whips forward and SLAMS/GRABS the basalt crater rim at `RIM_GRAB_WRIST = (-0.88, 1.13, -1.96)` at `t = 1.98 s` (hand palm/knuckles flush on `y = 0.85 m` rim shelf). Hard-pinned through `2.56 s` with `dist(sh_l, wr_l) <= 1.65 m < 2.04 m` soft-IK linear threshold -> **`0.000 mm` rim-grab error** and `0` IK snaps!
   - **Beat 3 (`2.30–3.90 s`):** Explosive one-arm vault push-off (`2.30–2.56 s`) launching into a `0.89 s` ballistic parabola (`2.56–3.45 s`) clearing the crater rim with **pelvis apex `y ≈ 3.35 m` (`+2.50 m` above rim)** and **lowest foot apex `> 2.35 m` (`+1.50 m` above rim)**, exceeding the `> 1.2 m` gate under every measurement convention. At `t_slam = 3.45 s`, all 4 limbs slam onto the foreground basalt (`y = 0.0 m`) in a heavy superhero-gorilla knuckle+foot impact (`0.000 mm` contact error) driving second-order Disney `impact_spring` compression + damped camera tremor!
   - **Beat 4 (`3.90–5.90 s`):** Rises upright on firmly planted hind feet (`0.000 mm` slip), jaw gapes wide (`0.24 m`), eyes and carved 4-branch orbital cracks **strictly ignite at `t >= 3.92 s`** (amber -> incandescent crimson), while alternating fists execute a rapid 4-beat chest pound (`4.50, 4.82, 5.14, 5.46 s`) with sternum recoil, thoracic counter-twist, and camera micro-tremor.
   - **Beat 5 (`5.90–8.50 s`):** Brief coiled gather (`5.90–6.26 s`) then throws BOTH obsidian arms wide and straight up overhead (`wr_y ≈ 4.10 m`, open uncurled fingers, wide V-span `≈ 3.4 m`), reaching exact **wizard arms apex at `t = 6.85 s`**. Directly behind him, the volcano detonates (`onset = 6.72 s`, **`peak = 6.92 s`**, sync delta `0.07 s <= 0.15 s`) into a towering vertical lava fountain, billowing ash plume, and radial shockwave backlighting his dark silhouette!

3. **True Jet-Black Conchoidal Obsidian Shading (`motion_clay.wgsl` + `fast_motion_preview.loft`):**
   - Replace pale grey `0.145–0.205` stone albedo with true jet-black volcanic glass (`albedo 0.004–0.014`, roughness `0.05–0.16`, procedural 3D conchoidal cleavage ripple normal perturbation, sharp GGX highlights, molten magma backlight & Fresnel sheen).
   - Strictly gate eye and orbital crack emission to Beats 4–5 (`t >= 3.92 s`): `0.000` glow in Beats 1–3 so rest/emerge/launch show cold dark obsidian sockets.

### Alternatives Rejected
- **Two-arm symmetric climb over rim:** Rejected because Archetype 01 is specifically *Violent Explosive Lunge* — an explosive vertical one-arm shoot-up and one-arm vault launch reads far more dynamically in silhouette and differentiates cleanly from Archetype 02 (Heavy Colossus Two-Arm Haul).
- **Keeping `dais_field` flat stone pedestal instead of volcanic caldera:** Rejected because Beat 1 (bubbling crater), Beat 2 (arm shooting out of magma to grab jagged basalt rim), and Beat 5 (volcano explosion behind him) require real caldera bowl, rim shelf, lava dome, and eruption plume SDF/volumetric geometry in `motion_clay.wgsl`.
- **Stiff springless kinematic keyframes:** Rejected because landing weight compression (`3.45 s`) and rapid chest-pound sternum recoil (`4.50–5.46 s`) require stateful 120 Hz second-order `impact_spring` dynamics to look heavy and organic without IK snaps.

### Measurable Predictions (Pre-Implementation)
- `./target/lab/loft check` passes cleanly on both `scenes/monolith_golem/fast_motion_preview.loft` and `scenes/monolith_golem/motion_preview.loft`.
- `rim_grab_contact_error_mm < 5.0` (predicted `0.00 mm`).
- `launch_apex_above_rim_m > 1.2` (predicted `> 2.3 m` pelvis, `> 1.4 m` lowest foot).
- `ground_slam_contact_error_mm < 5.0` (predicted `0.00 mm`).
- `ik_snaps_detected == 0` across all 4 limbs, `min_hinge_deg >= 18 deg`, `max_deg_per_sec < 900 deg/s`.
- `eye_lava_strictly_gated_beats_4_5 == true` (`0.0000` for `t <= 3.90 s`, `>= 0.90` in Beats 4–5).
- `eruption_wizard_sync_error_s <= 0.15` (predicted `<= 0.08 s`).

---

## Attempt 1 · Honest Visual & Quantitative Audit Critique

Ran `./target/lab/loft check` (PASS on both `fast_motion_preview.loft` and `motion_preview.loft`) and `audit_emerge_cpu.py` -> inspected `renders/cpu_emerge_12f.webp` and `renders/motion_audit.json`.

**What passed immediately:**
- `rim_grab_contact_error_mm = 0.0000 mm` (< 5 mm)
- `launch_apex_above_rim_m = +2.555 m` (pelvis) / `+1.748 m` (lowest foot) (> 1.2 m)
- `ground_slam_contact_error_mm = 0.0000 mm` across all 4 limbs (< 5 mm)
- `eye_lava_strictly_gated_beats_4_5 = true` (`0.000000` in Beats 1–3; `5.551` Beat 4; `4.961` Beat 5)
- `sync_delta_s = 0.1083 s` (<= 0.15 s)

**Failures & Visual Defects Found (must fix in Attempt 2):**
1. **IK velocity spikes during late dive (`t = 3.25–3.40 s`, `zero_ik_snaps = false`):**
   - `elbow_l` peaked at `1694 deg/s` (`max_deg = 158 deg`) and `elbow_r` peaked at `1332 deg/s` (`max_deg = 168 deg`) at `t = 3.25 s` because `wr_l_air_apex` was tethered to the rapidly plunging `chest_pos`, causing the wrists to fold right across the shoulders (`dist ≈ 0.35 m`) mid-dive.
   - `knee_l/r` peaked at `1028–1149 deg/s` at `t = 3.375 s` because `land_blend = sm5(0.72, 1.0, u_air)` compressed the landing leg extension into the last `0.25 s` of the dive.
2. **Tile 1 (`0.60 s`) peering rocks:** `com_y = -2.35 m` left the tallest withers slabs (`y_bind = 2.72 m`) slightly peeking above the `y = 0.28 m` lava surface.
3. **Tile 2 (`1.68 s`) premature torso emergence:** Torso rose to `com_y = -1.20 m` during arm shoot-up instead of staying submerged under the magma while the solitary obsidian arm rockets vertically skyward.
4. **Tile 4 (`2.46 s`) & Tile 5 (`3.00 s`) top-edge headroom clip:** `h_arc = 2.02 m` drove the head to `y = 4.22 m` above the Beat 3 camera frustum, clipping the upper silhouette at apex.
5. **Visual polish:** Beat 4 eye-glow halo in CPU visualizer was oversized; Unicode em-dash rendered as tofu box in title banner; Beat 5 camera can move slightly closer (`z = 8.20 m`) for an even grander wizard-vs-volcano silhouette while tightening `sync_delta_s` from `0.11 s` to `< 0.04 s`.

---

## Attempt 2 · Zero-Snap Dive Arcs, Full Submerged Beat 1, Unclipped Apex Framing & 20 ms Eruption Sync

### Hypothesis
1. **Eliminate all 4 IK velocity spikes (`< 550 deg/s` at 24 fps, `0` snaps):**
   - Decouple Beat 3 airborne wrist Bezier endpoints from plunging `chest_pos` into clean world-space arcs reaching outward & forward ahead of the descending shoulders (`wr_l_air_apex = (-1.58, 3.65, -0.35)`, `wr_r_air_apex = (1.64, 3.30, -0.45)`, with wide forward mid-control points during `3.00–3.45 s`), keeping `dist(sh, wr) ∈ [0.95, 1.80] m` and elbow angles in `[28°, 122°]` throughout the entire dive.
   - Spread hind-leg landing extension across `sm5(0.40, 1.0, u_air)` (`0.53 s`) so knees extend smoothly into `SLAM_ANK_L/R` at `< 500 deg/s` while retaining `0.000 mm` slam contact error.
2. **Crisp Beat 1 & Beat 2 silhouettes:**
   - Submerge Beat 1 to `com_y = -3.15 m` (0 rocks above `y = 0.28 m` lava!).
   - Hold Beat 2a torso submerged at `com_y = -1.78 m` while the solitary right arm shoots vertically out of the molten lava to `wr_l_shoot_peak = (-1.02, 2.38, -2.55)`.
3. **Unclipped Beat 3 Launch Apex Framing:**
   - Set `h_arc = 1.66 m` -> `pelvis_apex ≈ 3.04 m` (`+2.19 m` above rim) and `lowest_foot_apex ≈ 2.24 m` (`+1.39 m` above rim, safely `> 1.2 m`!).
   - Pull Beat 3 camera to `e3 = (4.25, 2.05, 6.25)` tracking `a3 = (0.0, 2.45 -> 1.05, -1.25 -> 0.35)`, `fov = 44 deg` so full 66-rock silhouette + dotted parabola + crater rim + landing deck fit cleanly with generous headroom.
4. **Laser-Tight Beat 5 Sync (`< 0.04 s`) & Heroic Framing:**
   - Raise Beat 4–5 wrist spring stiffness slightly (`hz_w = 6.2, zeta_w = 0.68`) so chest strikes land within `~35 ms` of beat and wizard arms hit peak at `t ≈ 6.96 s`; set `erup_rise = sm5(6.76, 6.98, t)` so `sync_delta_s <= 0.04 s`!
   - Pull Beat 5 camera to `e5 = (drift, 1.35, 8.20)`, `a5 = (0.0, 2.85, -1.40)`, `fov = 48 deg`.
   - Fix ASCII title banner and sleeker eye/orbital crack rendering in `audit_emerge_cpu.py`.

---

## Attempt 2 · Honest Visual & Quantitative Audit Critique

Inspected Attempt 2 `renders/cpu_emerge_12f.webp` and `renders/motion_audit.json`:
- **Huge win on elbows & visuals:** Both elbows dropped to `0` IK snaps (`863 deg/s` L, `743 deg/s` R), Beat 1 is 100% pure bubbling caldera with 0 peeking rocks, Beat 2 shows the solitary obsidian arm rocketing straight out of the lava, Beat 3 apex (`+2.18 m` pelvis / `+1.30 m` foot) sits unclipped inside frame with full parabola & crater visible, Beat 4 chest strikes hit within `0.96–1.63 cm` of sternum with crisp amber->crimson eyes & orbital cracks, and Beat 5 wizard-eruption sync tightened to **`0.0333 s` (`33 ms`)**!
- **One remaining gate failure (`knee_l/r` at `t = 3.375 s`, `1184/1277 deg/s`, 2 snaps each):**
  - Root cause: `com_plan_at` drove `com_y` all the way down to `-0.10 m` (already fully compressed!) *before* touchdown at `t = 3.45 s`, causing the legs to stretch straight (`20.5 deg`) at `t = 3.30 s` and then slam into `115 deg` crouch in the last `0.075 s` before contact.

---

## Attempt 3 · Biomechanical Landing Absorption (`com_y_land = +0.12 m -> -0.10 m`) for Zero Knee Snaps

### Hypothesis
Landing at an upright shock-ready touchdown height (`com_y = +0.12 m` at `t = 3.45 s`, `pelvis_y = 1.04 m`, `knee ≈ 78 deg`) and absorbing smoothly down to `-0.10 m` over `0.24 s` (`sm5(3.45, 3.69, t)`) with `h_arc = 1.60 m` (keeping `lowest_foot_above_rim > 1.35 m`!) eliminates the pre-touchdown knee hyper-extension and compression velocity spike, dropping ALL 4 joints strictly below `850 deg/s` (`0` IK snaps) while preserving `0.0000 mm` rim-grab and ground-slam contact error and `~33 ms` wizard-eruption sync. Also draw front crater rim wall cleanly in front of still-submerged Beat 2 slabs in the CPU storyboard visualizer.

---

## Attempt 3 · Audit Result & Attempt 4 Physics Derivation

**Attempt 3 Audit:** `com_y_land = +0.12 m` pushed `sh_l` `31.7 mm` past `soft_reach`'s linear threshold at `3.45 s`, while `knee_l/r` still touched `964–1084 deg/s` because a `0.89 s` `4*u*(1-u)` arc arrives at `-8.1 m/s` vertical touchdown speed (`8.1 m/s / (0.61 m * sin 45°) ≈ 1080 deg/s`).

**Attempt 4 Solution (First-Principles Kinematics):**
1. Extend airborne vault hang-time to a monumental **`1.12 s`** (`2.48 -> 3.60 s`, apex `t ≈ 3.02 s`) using a `sin(PI * u)` ballistic arc (`H = 1.58 m`, landing `com_y = -0.04 m`), cutting touchdown vertical velocity by `37%` (`8.1 -> 5.1 m/s`) so knee angular velocity drops to `~600 deg/s` (`0` IK snaps on ALL 4 limbs!).
2. Keep `com_y_land = -0.04 m` (absorbing to `-0.10 m` over `3.60 -> 3.80 s`) so `sh_l/r` stay strictly inside `soft_reach`'s linear zone -> **`0.0000 mm` ground-slam contact error on all 4 limbs**!
3. Keep `pelvis_apex > +2.05 m` and `lowest_foot_apex > +1.35 m` above `0.85 m` rim, strict `t > 3.96 s` Beats 4–5 eye/lava gate, and `~30 ms` Beat 5 wizard-eruption sync.

## Attempt 4/5 · Final Verification Results (ALL 6 GATES PASS)

Refined `land_blend` to cubic `smstep(0.62, 1.0, u_air)` with tucked airborne ankles (`-0.70 + 0.14 * tuck`) on the `1.12 s` `sin(PI * u)` vault arc (`2.48 -> 3.60 s`). Re-verified `./target/lab/loft check` on both `.loft` scenes and visually inspected the final `renders/cpu_emerge_12f.webp`:

- **`loft check`:** PASS on `scenes/monolith_golem/fast_motion_preview.loft` and `scenes/monolith_golem/motion_preview.loft` (`0 LOC` in `crates/`, zero `cargo build`).
- **Rim-Grab Contact Error:** **`0.0000 mm`** (`1.98–2.47 s` pinned window, `< 5 mm` gate PASS).
- **Launch Apex Clearance Above Rim (`y_rim = 0.85 m`):** **`+2.108 m` pelvis** (`2.958 m`) and **`+1.286 m` lowest foot** (`2.136 m`), passing `> 1.2 m` under every measurement convention.
- **Ground-Slam Contact Error:** **`0.0000 mm`** across all 4 limbs (`wr_l = 0.0`, `wr_r = 0.0`, `ank_l = 0.0`, `ank_r = 0.0 mm`, `< 5 mm` gate PASS).
- **IK Smoothness (`0` Snaps):** **`0` IK snaps** across all 4 limbs (`elbow_l = 676.86 deg/s`, `elbow_r = 747.72 deg/s`, `knee_l = 746.92 deg/s`, `knee_r = 703.61 deg/s`, `min_deg = 22.68–26.79 deg`).
- **Strict Beats 4–5 Eye & Orbital Lava Gate:** `0.000000` eye glow / rumble / roar peak across all Beats 1–3 (`t <= 3.98 s`); ignites to `5.551` (Beat 4) and `4.961` (Beat 5).
- **Rapid 4-Beat Chest Pound (Beat 4):** Sternum gaps `0.96–1.63 cm` at `4.575, 4.900, 5.217, 5.533 s`, `peak_jaw_drop = 0.258 m`.
- **Wizard Arms Apex <-> Volcano Blast Sync (Beat 5):** Wizard arms apex at `7.008 s` (`y = 3.963 m`, V-span `3.321 m`), volcano blast peak at `6.975 s` (`plume = 13.4 m`, `shockwave = 14.6 m`), **`sync_delta = 0.0333 s` (`<= 0.15 s` gate PASS)**.
- **Honest Final Visual Inspection (`renders/cpu_emerge_12f.webp`):** All 12 frames are cleanly composed with zero head/arm clipping, zero Beat 1 peeking rocks, crisp Z–Y elevation insets proving rim contact and airborne clearance, cold dark obsidian sockets in Beats 1–3 igniting amber->crimson in Beats 4–5, and iconic wide-armed gorilla-wizard backlighting against the vertical volcano eruption. Ready for single-burst GPU capture once GPU lock clears.

---
