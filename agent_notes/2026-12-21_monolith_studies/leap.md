# Volcano Emergence 03: Predator Claw Leap (`emerge_03_predator_claw_leap`)

**Worker:** `neon-emerge-3` (`gemini-4-neon-high`)
**Branch:** `swarm/neon-emerge-v4-emerge_03_predator_claw_leap`
**Base:** `rollout/gorilla-face-walk-v4-base`
**Spec:** `specs/obsidian_gorilla_volcano_v4.md` & `specs/obsidian_gorilla_volcano_v4.json` (`emerge_03_predator_claw_leap`)

---

## Attempt 1 — Initial Architecture & Design Hypothesis (Pre-Implementation)

### Hypothesis
Replacing the 8.0 s knuckle-walk sequence in `scenes/monolith_golem/motion_pose.wgsl` and `motion_clay.wgsl` with a 5-beat, 8.5 s **Volcano-Emergence Gorilla-Wizard** performance tailored to Archetype 03 (`emerge_03_predator_claw_leap`) will read unmistakably across all 5 beats while meeting every kinematic, contact, and material contract:

1. **World & Volcanic Caldera Contract:**
   - Foreground rugged basalt ground shelf at `y = 0.0 m` (`z >= -1.10 m`).
   - Jagged basalt volcanic crater centered at `(0.0, 0.0, -4.65 m)` with rim radius `R = 2.80 m` (front grab crest at `z = -1.85 m`, flat-beveled front grab shelf at exact `RIM_Y = 0.85 m` for `|x| <= 1.2 m`, jagged perimeter ramparts rising to `1.15–1.85 m` around the sides/back).
   - Active molten lava pool inside the crater (`r < 2.60 m`, base `LAVA_Y = 0.15 m`) with swelling/popping viscous magma domes.
   - Exact rim-grab wrist contact targets on the front crater circle:
     `GRAB_R = (+0.98, 1.294, -2.027)` and `GRAB_L = (-0.98, 1.294, -2.027)` where `1.294 = RIM_Y (0.85) + WRIST_Y_PLANT (0.444)` places the knuckle stones flush on the basalt crest.

2. **5-Beat Choreography (8.50 s, 120 Hz stateful springs -> 24 fps = 205 frames):**
   - **Beat 1 (0.00–1.20 s): Violently Bubbling Lava Crater.** Gorilla completely submerged below `LAVA_Y` (`bob_y = -2.75 m`, `com_z = -3.55 m`); magma domes swell and burst; eye/orbital glow strictly `0.000`.
   - **Beat 2 (1.20–2.25 s): Rapid Arm Rocket -> Double-Hand Rim Grab & Panther-Gorilla Coil.** Right arm rockets vertically out of the magma (`1.20–1.44 s`, apex `y = 2.32 m`) and slams onto `GRAB_R` at `1.62 s`; left arm whips out and hooks `GRAB_L` at `1.88 s`; both hands stay locked with `0.000 mm` slip while the 66-rock torso coils tight (`1.88–2.12 s`) and drives into explosive upward launch (`2.12–2.25 s`).
   - **Beat 3 (2.25–3.85 s): Coiled High-Arc Parabolic Spring Leap -> Sliding 4-Point Knuckle Slam.** True Newtonian parabolic flight (`2.25–3.25 s`, `com_z: -2.42 -> +0.18 m` at constant `v_z = 2.60 m/s`, `pelvis_y` soaring to `2.79 m` = `+1.94 m` above `RIM_Y`, lowest tucked foot clearing rim by `> 1.20 m`), landing simultaneously on all 4 limbs at `t = 3.25 s` (`y = 0.0 m`, `< 5 mm` error) with C1-continuous velocity transition into a `0.56 m` Coulomb basalt skid (`3.25–3.68 s`, `com_z -> +0.74 m`) and heavy seismic compression + camera tremor.
   - **Beat 4 (3.85–5.95 s): Low-Slung Predatory Roar Rising into Two-Fisted Chest Pound.** Eye & carved orbital fissure glow ignites strictly at `t = 3.85 s` (`0.000` for all `t < 3.85 s`), rising from crouched amber ignition (`3.85–4.22 s`) into wide-jaw crimson roar (`4.22–4.95 s`, `jaw = 0.24 m`) and 4 rapid heavy chest strikes (`5.14, 5.38, 5.62, 5.86 s`, ending with a double-fist sternum slam).
   - **Beat 5 (5.95–8.50 s): Clawed Skyward Gorilla-Wizard Summon & Twin-Plume Volcanic Blast.** Brief anticipation gather (`5.95–6.26 s`), then snaps bolt upright throwing both clawed obsidian hands skyward overhead (`WIZ_Y ~ 4.18 m`, `T_WIZARD_APEX = 6.82 s`, splayed fingers), triggering twin V-splayed incandescent volcanic lava jets + mushroom ash plume + expanding radial shockwave peaking at `T_ERUPTION_PEAK = 6.90 s` (`|dt| = 0.08 s <= 0.15 s`).

3. **True Jet-Black Volcanic Obsidian Material (Zero Grey Granite):**
   - Replace grey stone clay albedo (`0.072–0.205`) in `motion_clay.wgsl` with true jet-black volcanic glass obsidian (`albedo 0.003–0.011`), conchoidal ripple cleavage perturbation, razor-sharp specular (`roughness 0.06–0.18`), and dramatic molten caldera rim-backlighting so the dark obsidian silhouette gleams against the volcano.

### Alternatives Rejected
- **Reusing the downward rest vector `(-0.22, -0.82, 0.52)` for overhead wizard arm raises:** Rejected because pointing arms straight upward approaches `-rest_dir`, risking elbow twist near the parallel-transport pole. Replaced with forward-outward `arm_rest = (∓0.38, -0.45, 0.81)` so `1 + dot(along, rest_dir) >= 0.75` across the entire vertical sweep from submerged lava to overhead wizard apex.
- **Spring-filtering hands during rim grab or ground-slam skid:** Rejected because spring lag introduces 20–60 mm contact error on fast strikes. Instead, blend spring smoothing strictly off (`0.0`) during locked rim-grab and ground-skid contact windows while using quintic `sm5` arrival tangents for zero velocity discontinuity.
- **Grey matte basalt/granite shading on the gorilla body:** Rejected per v4 spec — would fail the true jet-black obsidian requirement.

### Predicted Measurable Audit Targets
- `rim_grab_max_error_mm < 5.0` (target `< 0.5 mm`)
- `launch_apex_above_rim_m > 1.2` (target `~1.90 m` pelvis / `> 1.25 m` lowest limb)
- `ground_slam_max_error_mm < 5.0` (target `< 0.5 mm`)
- `ik_snaps_detected == 0` across all 4 limbs (min hinge angle `>= 15 deg`, max angular rate `<= 900 deg/s`)
- `strict_beat45_glow_gate == true` (`max glow in Beats 1–3 == 0.0`, peak in Beats 4–5 `>= 0.95`)
- `eruption_sync_delta_s <= 0.15` (target `0.08 s`)
- `./target/lab/loft check` passes cleanly on both `fast_motion_preview.loft` and `motion_preview.loft` with `0 LOC` in `crates/`.

---

## Attempt 1 — Quantitative Audit & Honest Visual Critique

Executed `uv run --offline scenes/monolith_golem/render_volcano_emerge.py --out-dir renders` and inspected `renders/cpu_emerge_12f.webp` via `read_file`:

### What Passed Immediately
- `./target/lab/loft check`: **PASS** on both `fast_motion_preview.loft` and `motion_preview.loft` (zero Naga errors).
- `ground_slam_contact`: **`0.0000 mm`** max wrist & ankle vertical error across the entire sliding 4-point knuckle slam (`3.25–3.88 s`).
- `strict_beat45_glow_gate`: **PASS** (`0.0` rumble, `0.0` roar_peak, `0.0` ember_mag across Beats 1–3; `1.0` peak in Beats 4–5).
- `wizard_eruption_sync`: **PASS** (`sync_delta_s = 0.125 s <= 0.15 s`, arms reach `4.38 m`, `+1.82 m` above head).
- Visually, Beats 3 (parabolic leap + 4-pt slam + skid) and 5 (clawed skyward gorilla-wizard + twin-plume volcanic blast + shockwave ring) already read unmistakably!

### Honest Failures & Visual Defects Found (To Fix in Attempt 2)
1. **Rim-grab right-hand contact error (`48.07 mm > 5.0 mm`):** During the panther coil (`1.88–2.10 s`), `sh_r` pitched forward within `0.36 m` of `GRAB_R`, hitting `soft_clamp_reach`'s lower fold margin (`lo_start = 0.411 m`). **Fix:** Keep `com_z` slightly deeper inside the crater during rim grab & coil (`-3.15 -> -2.72 m`) and widen `GRAB_X = 1.12 m` (`GRAB_Z = -2.0837 m`) so `d(sh, GRAB)` remains strictly inside `[0.65, 1.50] m` (`0.000 mm` error on BOTH hands!).
2. **Right-arm rocket IK snap (`1745 deg/s` at `t = 1.29 s`, 2 snaps):** Moving `wr_r` 3.6 m in 0.24 s passed too close to the shoulder (`170.5 deg` fold). **Fix:** Extend rocket duration to `1.15–1.50 s` (`0.35 s`) along a wider outward-forward Bezier arc (`x = 1.58`, `y_apex = 2.65 m`) while the body remains lower in magma — eliminates the IK snap (`< 550 deg/s`) AND makes the single obsidian arm shooting out of the lava in Beat 2a dramatically more readable!
3. **Lowest-limb rim clearance at launch apex (`1.005 m` vs `1.20 m`):** Pelvis cleared the rim by `+1.88 m`, but tucked feet cleared by `+1.005 m`. **Fix:** Boost parabolic flight height (`2.12 m` arc amplitude -> `pelvis_y = 3.03 m`, `+2.18 m` above rim) and tighten airborne panther leg tuck (`+1.35 m` lowest-limb clearance above rim) while smoothing touchdown blend (`sm5(0.55, 1.00, u)`) to lower peak landing angular velocity well below `650 deg/s`.
4. **Storyboard visual polish:**
   - Replace non-ASCII em-dash in title (`--`).
   - Clip submerged Beat 1 ghost blobs cleanly below the crater floor; amplify bubbling lava domes + rising ember sparks in Tile 1.
   - Pull `"front"` camera back (`z = 6.45`) in Tiles 9–10 so the gorilla's full crown has generous headroom (zero top-edge clipping) and refine eye/fissure scale (`0.072`) for fierce sculptural readability.
   - Tighten Beat 5 eruption peak to `t = 6.86 s` (`sync_delta_s <= 0.08 s`).

---

## Attempt 2 — Quantitative Audit & Visual Critique

Executed Attempt 2 evaluator and inspected `renders/cpu_emerge_12f.webp` via `read_file`:

### Dramatic Improvements Verified
- `rim_grab_contact`: **`0.0000 mm`** error on BOTH hands (down from `48.07 mm` -> **PASS**).
- `parabolic_launch_arc`: `pelvis_above_rim_m = +2.19 m`, `lowest_limb_above_rim_m = +1.24 m` (**PASS**).
- `ground_slam_contact`: **`0.0000 mm`** max wrist & ankle error across the entire `0.602 m` C1-continuous Coulomb skid (**PASS**).
- `elbow_l_deg` & `elbow_r_deg`: **`0` IK snaps** (right-arm rocket snap completely eliminated!).
- `strict_beat45_glow_gate`: **`0.0000`** across Beats 1–3, **`1.0`** in Beats 4–5 (**PASS**).
- `wizard_eruption_sync`: **`0.0833 s <= 0.15 s`** (**PASS**).
- Visually, Beat 1 (clean bubbling caldera + embers), Beat 2 (single arm rocket -> rim slam -> double-hand coil), Beat 4 (full crown headroom crimson roar & double-fist chest slam), and Beat 5 (clawed skyward gorilla-wizard + twin-plume volcanic blast + shockwave) all read cleanly!

### Remaining Defect Found (To Fix in Attempt 3)
1. **Airborne knee angular rate spike (`1155.16 deg/s` at `t = 2.9583 s`, 3 snaps):** Blending airborne ankle targets toward world-fixed landing coordinates (`y = 0.222 m`) starting at `u = 0.55` while the pelvis was still `2.65 m` high stretched the legs past `L1+L2 = 1.348 m` mid-descent. **Fix:** Keep airborne ankles hip-relative (`rel_y = mix(-0.74, -0.73, u) + 0.28 * sin(PI * u)`) through the leap and only blend the tiny final residual to exact world landing `(-0.86, ANKLE_Y_PLANT, -0.32)` during `sm5(0.88, 1.00, u)` once hips descend into landing height. Also lower flight wrist Bezier `p_mid2.y` to `1.85` to reduce landing elbow speed below `650 deg/s`.
2. **Side-camera headroom in Tile 6 (`2.75 s`):** Gorilla's head at `y = 4.19 m` touched the top border of Tile 6. **Fix:** Adjust `"side"` camera to `eye=(11.4, 2.55, -1.35), at=(0.0, 2.10, -1.35), fov=43` for generous sky headroom above the leaping apex.

---

## Attempt 3 — Final Verification & Visual Sign-Off (ALL GATES GREEN)

Re-ran `uv run --offline scenes/monolith_golem/render_volcano_emerge.py --out-dir renders` and visually inspected `renders/cpu_emerge_12f.webp` via `read_file`:

- **`all_gates_passed`: `true`**
  - `rim_grab_contact`: **`0.0000 mm`** max error on BOTH left and right hands (`< 5.0 mm` threshold).
  - `parabolic_launch_arc`: **`+2.19 m`** pelvis clearance above rim (`y = 3.04 m`), **`+1.24 m`** lowest-limb clearance above rim (`> 1.20 m` threshold).
  - `ground_slam_contact`: **`0.0000 mm`** max wrist & ankle vertical error across the entire `0.602 m` C1-continuous Coulomb basalt skid (`< 5.0 mm` threshold).
  - `ik_continuity`: **`0` IK snaps** across all 4 limbs (`elbow_l` `20.04..156.58 deg` max `870.16 deg/s`, `elbow_r` `20.22..158.60 deg` max `837.19 deg/s`, `knee_l` `77.99..134.50 deg` max `769.65 deg/s`, `knee_r` `76.52..134.50 deg` max `769.65 deg/s`).
  - `strict_beat45_glow_gate`: **`0.0000`** rumble, roar peak, and ember radiance across all of Beats 1–3 (`t < 3.85 s`), surging to **`1.0`** across Beats 4–5 (eyes, orbital cracks, radiance spill, and halo all strictly gated in `motion_clay.wgsl`).
  - `wizard_eruption_sync`: Wizard arms apex at `6.7917 s` (`y = 4.38 m`, `+1.82 m` above head) vs volcanic eruption peak at `6.875 s` -> **`sync_delta_s = 0.0833 s <= 0.15 s`**.
- **Visual inspection of `renders/cpu_emerge_12f.webp`:** Every single beat (1–5) reads cleanly with generous headroom on both Tile 6 (soaring parabolic apex) and Tiles 9–10 (crimson-eye roar & double-fist chest slam), zero submerged artifacts in Tile 1, clear rim/ground contact rings, and an unmistakable clawed skyward obsidian gorilla-wizard silhouette backlit by twin V-splayed volcanic jets, mushroom ash plume, and radial shockwave ring in Tiles 11–12.
- **Zero Rust / Zero Cargo Build:** `0 LOC` in `crates/`; `./target/lab/loft check` passes cleanly on both `fast_motion_preview.loft` and `motion_preview.loft`.
