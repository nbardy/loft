# Grounded v3 Challenger — Real Reference-Matched Gorilla Diagonal Knuckle-Stride (`rollout/grounded-v3/neon-gorilla-stride`)

**Base commit:** `25f1aa22` (`hero/continuum-v1`)
**Constraint:** `0 LOC` in `crates/` — pure `stdlib/motion/` and `scenes/monolith_golem/` only. All `.mp4` encoded with `libx264 -pix_fmt yuv420p -crf 18 -movflags +faststart`.

---

## 2026-12-05 · Attempt 1 · Reference Ground-Truth Analysis & Real Gorilla Diagonal Knuckle-Stride Design

### Direct Visual Inspection of Real Gorilla References
Inspected `/Users/nicholasbardy/git/loft/out/references/gorilla_study/REFERENCE_ANALYSIS.md`, `analysis/real_gorilla_slowmo_12f.webp`, and `analysis/real_gorilla_walk_12f.webp`:
1. **Why previous waves failed:**
   - Wave 1.5 crouched too low (`bob_y = -0.22 m`) and swayed side-to-side (`±11°` roll waddle) at slow `0.77 m/s`.
   - Wave 1.6 / Wave 2 coupled both arms and both legs in symmetric vaults (`arm_vault_hoist`), which read as awkward frog-hopping in place rather than real quadrupedal gorilla striding, AND leaked glowing lava seams during the walk and challenge stance (`rumble_signal = 0.05..0.68`).
2. **Real Gorilla Biomechanics Observed Frame-by-Frame (`real_gorilla_slowmo_12f.webp` & `real_gorilla_walk_12f.webp`):**
   - **Exact footfall sequence (primate diagonal-sequence gait):** **`Right Hind (RH) → Right Front (RF) → Left Hind (LH) → Left Front (LF)`** (`φ = 0.00, 0.25, 0.50, 0.75`), duty factor `~0.65` (`65%` stance, `35%` swing) so 2–3 limbs ALWAYS support the body continuously — ZERO hopping, ZERO shuffling!
   - **Long straight-column supporting arms & tall sloping backline:** Shoulders ride high (`y ≈ 2.26–2.34 m`, spine pitched `~25–30°` down toward hips at `y ≈ 0.94–1.02 m`). Supporting arms act as long, nearly straight vertical pendulum columns (`~22°–40°` flexion — NEVER crouched 90°!).
   - **Confident continuous forward translation (`3.84 m` in `2.40 s` = `1.60 m/s`):** Two full `1.20 s` cycles with smooth inverted-pendulum torso glide *over* each planted straight arm (`+0.07 m` gentle double-frequency rise as shoulders pass over the supporting column) while the swinging arm lifts cleanly with a **relaxed, gently flexed wrist** and reaches far ahead of the nose before planting flat on the knuckles.
   - **Scissor-stride hind legs:** Shorter rear legs sweep cleanly beneath the hips (`+0.55 m` forward reach under ribs → `-0.65 m` straight push-off behind the hip, zero frog-hop!).

### Lava Seam Strict Gating & Roar Headroom Fix
1. **Strict Zero-Leak Lava Gating:**
   - Walk (`0.0–2.4 s`) & Challenge stance (`6.6–8.0 s`): **`rumble_signal = 0.0`, `roar_peak_signal = 0.0` STRICTLY** — cold dark obsidian face cracks and quiet calm amber eyes ONLY!
   - Facial orbital fracture seams ignite **ONLY** during pre-roar look-up (`2.65–3.95 s`, `rumble_signal: 0 → 0.90`) → jaw-drop roar apex (`3.95–5.30 s`, `rumble_signal = 1.0`, `roar_peak_signal = 1.0`, surging molten orange → incandescent crimson-red), then extinguish cleanly back to `0.0` before the challenge stance (`6.45 s`).
2. **Roar Close-Up Headroom:**
   - Pull tight roar camera (`e3`) back `+0.55 m` (`z: 4.70 → 4.55`, `at.y = 1.98`, `fov = 36°`) so the full obsidian skull crown has generous headroom while keeping the roaring crimson maw and blazing eyes commanding.

### Predicted Measurable Targets
- Forward travel `0.0–2.4 s`: **`3.84 m`** (`1.60 m/s`), `T_cycle = 1.20 s` (2 full `RH → RF → LH → LF` cycles).
- `zero_ik_snaps = true`, `0` snaps across all 193 frames (`min_elbow >= 18°`, `min_knee >= 40°`), `max_planted_knuckle_drift < 1.0 mm` (target `0.000 mm` with `soft = 0.05` reach cushion!).
- Lateral roll during stride `<= 4.5°` (zero waddle!).
- Lava crack emission during walk (`0.0–2.4 s`) and challenge (`6.6–8.0 s`): **strictly `0.000`**!
- `0` non-finite HDR pixels across all 6 beats.

### Observed Result
Pending kinematics prototype & visual comparison against `real_gorilla_slowmo_12f.webp`.
