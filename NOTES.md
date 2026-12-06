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

*(Prior Wave 2 baseline material notes preserved in git history at `rollout/gorilla-face-walk-v4-base`.)*
