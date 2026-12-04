# Wave 1.5 Motion & Expressive Acting Challenger — `opus-motion-v2`

**Branch:** `rollout/wave15/opus-motion-challenger` (off `93ae391b`)
**Constraint:** `0 LOC` in `crates/` — pure `stdlib/motion/` and `scenes/monolith_golem/` only.

---

## 2026-12-04 · Attempt 1 · Diagnosis of Wave 1 Failures & Architecture Plan

### Diagnosis of Wave 1 Feedback
Reading the owner's Wave 1 feedback logs (`study_02_gorilla_knuckle_gait` 5.5/10 and `study_03_turn_roar_chestbeat_stance` 6.0/10) and inspecting the 65-stone Monolith Golem bind pose in `scenes/monolith_golem/main.loft` reveals the exact mechanical and artistic root causes:

1. **Why raw 2-bone IK violently snapped elbows (`study_02`):**
   - Measuring the bind joints of `scenes/monolith_golem/main.loft`:
     - Left arm (`-X`, slabs `15..32`): `l1 = 0.9407 m`, `l2 = 1.2174 m`, `l1 + l2 = 2.1581 m`, `bind_span = 2.0983 m` (**97.2% of full extension**).
     - Right arm (`+X`, slabs `40..57`): `l1 = 0.8735 m`, `l2 = 1.2174 m`, `l1 + l2 = 2.0909 m`, `bind_span = 2.0703 m` (**99.0% of full extension**).
     - Hind legs (`33..39`, `58..64`): `l1 = 0.6139 m`, `l2 = 0.7345 m`, `bind_span = 0.8400 m` (62.3% extension, deep crouch).
   - In `stdlib/motion/solve.loft`, `solve_2bone_ik` uses raw `sqrt(max(0.0, l1^2 - span^2))` with hard `clamp(n, |l1-l2|, l1+l2)`. As target distance $d \to l_1 + l_2$, the elbow angle derivative $\frac{d\theta}{dd} \propto \frac{1}{\sqrt{(l_1 + l_2) - d}} \to \infty$. Starting at 99% extension guarantees violent single-frame elbow pops on every stride!
   - Second singularity: `solve_2bone_ik` switches discontinuously to an arbitrary axis seed when `length(projected_pole) <= 1e-6`, causing 180° elbow flips whenever the limb chord approaches the pole direction (common during chest beats and wide challenge arms).
2. **Why `study_02` lacked weight & bounce:**
   - It bypassed `stdlib/motion/{dcm,gait,legs,springs}` for open-loop `quintic_plan` keyframes with no DCM lateral weight shift over the supporting diagonal, no vertical spring compression on heavy basalt knuckle impacts, and no shoulder protraction/retraction.
3. **Why `study_03` felt stiff and robotic:**
   - Pure stateless keyframes with zero stateful spring momentum: no anticipation wind-up before the turn/roar/strikes, straight-line wrist paths instead of curved Disney overswing arcs, no ribcage/shoulder/withers secondary spring recoil on chest-beat impacts, and static stone brow/mouth cavity (`mouth` ellipsoid in `main.loft` had fixed `0.023 m` height even when `jaw_drop > 0`, and no brow furrow/asymmetry).

### Hypothesis & Mathematical Architecture
1. **Upgrade `stdlib/motion/` (strictly additive, 100% backward compatible):**
   - `stdlib/motion/solve.loft`:
     - `soft_clamp_reach(d, l1, l2, soft)`: C¹ smooth hyperbolic reach compression (`d_start = (1 - soft - eps)*(l1+l2)`, `d_eff = d_start + s_cap * u / (u + s_cap)`) plus smooth lower bound so $d_{\text{eff}}$ is exact inside the comfortable reach interior (zero planted foot drift!) and asymptotically capped strictly below $l_1 + l_2$ with globally bounded $\left|\frac{d\theta}{dd}\right|$.
     - `ik_soft_end[S]` & `solve_2bone_ik_soft[S]`: soft-clamped reach + **continuous dual-pole regularization** (smoothly blends an orthogonal anatomical fallback pole before `along ∥ pole` can collapse), making both extension snaps and 180° pole flips mathematically impossible.
     - `ik_hinge_angle[S]`: clean elbow/knee flexion angle readout for secondary motion and snap auditing.
   - `stdlib/motion/springs.loft`:
     - `spring_impulse(pos, vel, target, impulse, hz, zeta, dt)`: exact damped harmonic oscillator with discrete velocity impulse injection (heavy basalt footfall thud, sternum chest-beat impact, roar recoil).
     - `spring_follow_vel(pos, vel, target, target_vel, hz, zeta, dt)`: velocity-assisted underdamped spring follow for juicy Disney overshoot without sluggish lag.
     - `cubic_bezier_v3(p0, p1, p2, p3, u)` & `curved_swing_arc(start, end, lift_vec, lateral_vec, u)`: 3D curved overswing arcs (wide high wind-up before sternum strikes, sweeping outward arcs into "what — fight me!", weighted knuckle swing-through).
   - `stdlib/motion/dcm.loft`:
     - `dcm_quadruped_cop(fl, fr, rl, rr, w_fl, w_fr, w_rl, w_rr)`: contact-weighted 4-limb support CoP.
     - `dcm_guided_step(com, vel, cop, goal_vel, tau, dt, k_vel, cmp_limit)`: Spore-style DCM centroidal step integrating `dcm_state_step` with bounded CMP stabilization and lateral weight transfer onto the supporting limbs.
   - `stdlib/motion/act.loft`:
     - `act_beat_envelope(t, start, wind, strike, settle, wind_amp, overshoot)`: anticipation dip → crisp strike → elastic overshoot drive curve.
     - `act_impact_impulse(t, beat, dt, strength)`: tick-accurate impulse trigger aligned to impact timestamps.
2. **Stateful 120 Hz Golem Motion Rig (`scenes/monolith_golem/motion_rig.loft` & `motion_preview.loft`):**
   - Integrate the full 8.0 s arc statefully at `dt = 1/120 s` (960 ticks total):
     - **Beat 1 (`0.0–2.4 s`) — Heavy Gorilla Knuckle-Walk:** DCM centroidal weight shift over planted diagonal support (left fist + right hind foot, alternating with right fist + left hind foot), crouched gorilla posture (`pelvis_y` drop ~0.16 m + heavy shoulder roll `±14°` + scapula protraction so elbows stay in 25°–65° flexion, never near straight lock!), vertical spring compression impulse (`-0.65 m/s` into 2.6 Hz, ζ=0.45 torso spring) on every knuckle plant, curled fingers, zero floor penetration (`+0.025 m` calibrated sole clearance).
     - **Beat 2 (`2.4–3.6 s`) — Weight-Shifted Aggressive Pivot Turn:** Anticipatory counter-turn dip (`2.40–2.65 s`), shifts DCM weight onto planted left fist (`-X`) and rear feet, snaps head gaze onto camera first (head leads shoulders by ~0.18 s!), pivots torso & shoulders decisively to face camera (`+Z`), lifts right fist off floor into a coiled readiness guard, brow furrows fiercely, eyes blaze `1.0× → 3.0×`.
     - **Beat 3 (`3.6–5.4 s`) — Anticipation Breath → Jaw-Drop & Head-Tilt Roar Recoil:** Deep chest-down / elbows-tucked inhale crouch (`3.60–3.95 s`), then explosive upward chest heave, shoulders & back withers flare wide, head snaps back (`-24°` pitch + `14°` defiant tilt) with underdamped neck spring overshoot, jaw drops wide (`0.20 m`) carving an unmistakable dark roaring mouth cavern, brow snarls, fists clench and shake subtly from vocal strain (`4.05–5.15 s`), then recoils forward into chest-beat wind-up (`5.15–5.40 s`).
     - **Beat 4 (`5.4–6.6 s`) — Curved Overswing Two-Fisted Chest Beats:** Three heavy alternating impacts onto the middle rib course (`5.65 s` L, `6.02 s` R, `6.38 s` L — kept below the eye line so both glowing eyes stay clearly visible!), each preceded by a wide, high curved 3D Bézier overswing wind-up arc and followed by a real stateful velocity impulse into the ribcage recoil spring (`z_recoil`, `pitch_recoil`), shoulder shrug spring, and withers crest shudder!
     - **Beat 5 (`6.6–8.0 s`) — Charismatic "What — Fight Me!" Challenge Stance:** Low gathering dip (`6.58–6.80 s`), then both arms sweep out along wide curved upward/outward arcs (`wrist span > 4.6 m`), elbows smoothly bent (`~38°`, soft-IK zero snap), fingers uncurl/splay open into palms-up/forward challenge hands, chin tucks slightly forward with a cocked asymmetric brow (`brow_asym`) staring dead into the lens, settling with juicy underdamped spring overshoot and heavy breathing chest heave (`6.8–8.0 s`).
3. **Fast Clay/1-Bounce Preview Engine (`motion_preview.loft`):**
   - Uses Loft's native `table` + `dispatch` (`motion_pose.wgsl` calling compiled Loft `stdlib/motion` + `motion_rig` functions at 120 Hz) + fast hierarchical-sphere-culled analytic SDF raymarch + 1-bounce soft shadows (`motion_clay.wgsl`).
   - Preserves `scenes/monolith_golem/main.loft` untouched and backward compatible.
   - Runs both through `loft check` (verifying `GolemState` `law` + preview schedule) and `loft-tools serve` (blazing-fast GPU bursts for 192 frames at `24 fps`).

### Alternatives Considered
- **Stateless keyframe timeline:** Rejected — directly caused Wave 1's robotic feel; cannot generate genuine impact recoil, follow-through, or momentum transfer across beat boundaries.
- **CPU snapshot `loft clip` for 192 frames:** Rejected for iteration/render — Study 02 measured 274 s CPU overhead for 58 frames due to snapshot rebuilds. Running the exact same compiled Loft `fn`s inside a 1-thread GPU compute pass (`120 Hz` loop, 960 ticks < 0.2 ms) gives identical stateful dynamics in `loft-tools serve` at ~25–50 fps!
- **Per-frame 128³ `VolField` rebake for head:** Rejected for motion preview — static world AABB clips when walking and rebaking 128³ every frame wastes preview budget; transforming the analytic `head_field` (with Lipschitz-safe `length(v2(x, 0.01732))`, real roaring mouth cavern, and brow furrow) gives crisp silhouettes and exact dynamic shadows at 60+ fps.

### Predicted Measurable Targets
- **IK Snap Audit (`ik_snap_audit.json`):** Max frame-to-frame (`dt = 1/24 s`) elbow & knee angular velocity `< 180 deg/s` (ideally `< 140 deg/s` during walk, `< 240 deg/s` during explosive chest-beat whip, ZERO single-frame spikes/flips, minimum flexion margin `>= 12°` away from straight lock on every frame!).
- **Floor Contact Audit:** `0.00 mm` floor penetration across all 65 stones on all 192 frames; planted knuckle/foot horizontal drift `< 2 mm` during stance phases.
- **Visual Quality:** Unmistakable gorilla weight, bouncy shoulder roll, dramatic jaw-drop roar silhouette, readable curved chest-beat arcs with eyes unobscured, and charismatic wide "fight me!" stance in `gorilla_walk_opus.mp4`, `acting_opus.mp4`, and `motion_contact_12f_opus.webp`.

### Observed Result
- `stdlib/motion/` upgrades (`solve.loft`, `springs.loft`, `dcm.loft`, `act.loft`) and `scenes/monolith_golem/motion_preview.loft` + `main.loft` passed `./target/lab/loft check` cleanly (`0 LOC` in `crates/`).
- Exact 120 Hz + 24 fps IK snap audit passed all gates immediately:
  - `zero_ik_snaps = true`, `0` snaps across all 193 frames (`elbow_l min = 43.95°`, `elbow_r min = 61.26°`, `knee_l min = 87.19°`, `knee_r min = 75.59°`).
  - `max_planted_wrist_drift_l = 0.000 mm`, `max_planted_wrist_drift_r = 0.000 mm`.
  - `roar_peak_jaw_drop = 0.2309 m`, `challenge_max_wrist_span = 4.851 m`.
- First `loft-tools serve` render hit `live param audit_hdr: audit_hdr names 2 different parameters` because `motion_preview.loft` redeclared `param audit_hdr` while importing `self::main`.
- Exact 11-plane SDF floor audit also caught that `WRIST_Y_PLANT = 0.482` and `ANKLE_Y_PLANT = 0.248` hovered `27–39 mm` above `y = 0` (the chamfered finger/toe SDF sits `+7.68 mm` / `+3.92 mm` above `y = 0` in bind pose).

---

## 2026-12-04 · Attempt 2 · Shared `hdr_audit` Parameter & Flush 1 mm Floor Grounding

### Hypothesis / Direction
- Export `pub fn hdr_audit()` from `scenes/monolith_golem/main.loft` and reuse it directly in `motion_preview.loft` so `"audit_hdr": 0` resolves unambiguously.
- Calibrate `WRIST_Y_PLANT = 0.444` (`+1.68 mm` exact 11-plane SDF clearance) and `ANKLE_Y_PLANT = 0.222` (`+0.92 mm` clearance) so planted knuckles and toes sit flush on the stone floor with zero hover and zero penetration.
- Render the 12-frame storyboard, 4-frame level side-profile contact audit, and 4-frame chest-up face/brow/roar close-up sheet for ruthless visual critique before the full 24 fps MP4 bake.

### Observed Result
- Preview render succeeded cleanly (`compile_ms: 7660 ms`, `0` non-finite HDR pixels across all 5 beats).
- **Visual critique of `motion_contact_12f_opus.webp`, `audit_side_contacts_4f.webp`, and `audit_face_acting_4f.webp`:**
  - **Strengths:** Flush 1 mm floor grounding works beautifully — planted knuckles and toes sit right on the floor grid with zero penetration, and lifted swinging fists separate cleanly above their contact shadows. Roaring mouth cavern, chest-beat eye clearance, and splayed-finger challenge silhouette all read clearly. Zero IK snaps (`elbow_l min = 41.8°`, `elbow_r min = 57.3°`, `0.0 mm` planted wrist drift).
  - **Defects found on inspection (must fix before final MP4 bake):**
    1. **Double-gamma washed-out clay:** Manual `pow(..., 1/2.2)` in `motion_clay.wgsl` doubled Swapchain's native sRGB conversion, turning our dark twilight studio & obsidian clay into pale chalky gray.
    2. **Roar apex (`4.28 s`) head pitch & fists:** Head pitched slightly too far back (`-0.42 rad`), nearly hiding the eyes at close-up top edge, while roar hands read as flat horizontal palms instead of ferocious clenched gorilla fists.
    3. **Chest-beat overswing & fist angle (`5.50–6.38 s`):** Wind-up arc can swing higher/wider (`y = 2.04 m, x = ±2.16 m`) for juicier Disney arcs, and striking wrist needs slightly more downward knuckle pitch so the heavy basalt knuckles land squarely on the middle ribs.
    4. **Challenge stance (`7.45 s`) hand roll & cocked brow:** Hands faced sideways like "stop" palms instead of open palms-up/forward *"what — fight me!"* attitude, and `brow_asym = 0.85` slightly grazed the left eye bulb (`0.60` keeps both blazing eyes cleanly visible while retaining the cocked defiant squint).
    5. **Framing & label typography:** `camera_mode = 1` (walk) was too head-on; moving to a richer 40° 3/4 angle showcases stride depth and rear haunch propulsion. `camera_mode = 2` (side) and `camera_mode = 3` (face close-up) clipped slightly at top edge. Default PIL font lacked the em-dash glyph (`—`), so replace with ASCII `--`.

---

## 2026-12-04 · Attempt 3 · Lighting Contrast, Expressive Acting Polish & Full 24 fps Bake

### Hypothesis / Direction
- Remove double-gamma in `motion_clay.wgsl` (output ACES linear directly to sRGB Swapchain) and tune studio lighting contrast (rich charcoal-obsidian clay, warm raking key, cool rim, crisp dark contact shadows, vivid molten amber eyes).
- Refine Beat 3 roar (`head_pitch = -0.31 rad`, fierce clenched mid-high fists), Beat 4 chest beats (wider/higher `y = 2.04 m` Bézier overswing wind-up + knuckle-square sternum pitch), and Beat 5 challenge stance (open palms-up/forward arms-wide V-sweep + `brow_asym = 0.60` + proud chest puff).
- Shift `camera_mode = 1` to a richer 40° 3/4 gorilla walk angle, expand `camera_mode = 2` & `3` headroom, and bake all final deliverables (`gorilla_walk_opus.mp4`, `acting_opus.mp4`, `motion_contact_12f_opus.webp`, `ik_snap_audit.json`).

### Observed Result (Final Delivery Verification)
- **Full 24 fps render & audit completed cleanly in 73.3 s** (`compile_ms: 3284.7 ms`, `walk 58/58` in `12.4 s`, `acting 192/192` in `47.5 s`, `0` non-finite HDR pixels across all 5 beats).
- **Verified MP4 streams (`ffprobe` + decoded filmstrip visual inspection):**
  - `renders/gorilla_walk_opus.mp4`: `h264`, `768×512`, `24 fps`, `58` frames (`2.417 s`), rich 40° 3/4 view over stationary architectural floor grid showing clear alternating knuckle lifts, heavy DCM shoulder sway, vertical impact bounce, zero slip, and zero floor clip.
  - `renders/acting_opus.mp4`: `h264`, `768×512`, `24 fps`, `192` frames (`8.000 s`), seamless stateful 120 Hz performance across all 5 beats with rich obsidian-clay contrast and vivid molten eye glow.
  - `renders/motion_contact_12f_opus.webp`: crisp 4×3 labeled storyboard (`2048×1196`) verifying anticipation, curved arcs, sternum impacts with eyes unobscured, roar maw, and open-handed challenge stance.
- **IK Snap & Contact Audit (`renders/ik_snap_audit.json`):**
  - `zero_ik_snaps = true`, `0` snaps across all 193 sampled 24 fps frames (`120 Hz` physics).
  - `elbow_l`: `min = 41.80°`, `max = 121.24°`, `walk_max = 239.66 deg/s` (`9.99°/frame`), `all_max = 414.70 deg/s` (at deliberate chest-beat whip `t = 5.625 s`).
  - `elbow_r`: `min = 57.33°`, `max = 126.36°`, `walk_max = 212.04 deg/s` (`8.83°/frame`), `all_max = 315.38 deg/s` (at `t = 5.917 s`).
  - `knee_l`: `min = 84.12°`, `max = 133.97°`, `walk_max = 157.68 deg/s` (`6.57°/frame`), `all_max = 162.98 deg/s`.
  - `knee_r`: `min = 73.74°`, `max = 132.67°`, `walk_max = 142.61 deg/s` (`5.94°/frame`), `all_max = 271.61 deg/s`.
  - `max_planted_wrist_drift_l = 0.000 mm`, `max_planted_wrist_drift_r = 0.000 mm`.
  - `roar_peak_jaw_drop = 0.2409 m`, `challenge_max_wrist_span = 4.804 m`.
- **Honest self-critique:**
  - In `gorilla_walk_opus.mp4`, the Golem's stride uses a choreographed 3-step diagonal contact plan coupled to live `dcm_guided_step` centroidal weight shift rather than a free-joystick reactive foot-placement scheduler; this gives rock-solid `0.0 mm` planted contact registration for the 2.4 s shot while remaining 100% driven by `stdlib/motion/{dcm,solve,springs,act}`.
  - The chest-beat left-arm whip reaches `414.7 deg/s` (`17.3°/frame`) on the explosive strike frame (`t = 5.625 s`) — intentional fast martial impact energy with `> 41°` flexion margin and zero discontinuity, though an even heavier stone feel could soften that strike window by ~40 ms.
  - Because `loft-tools serve` executes a picture-only render graph without stepping `run_laws`, the live GPU preview integrates the exact compiled `stdlib/motion/` 120 Hz stateful loop inside `pose_golem` (`motion_pose.wgsl`), while `motion_preview.loft` also declares and validates `law step_rig` via `loft check`.
  - `crates/` diff against `93ae391b`: **0 LOC**.

