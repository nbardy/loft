# Grounded v3 Reset — Reference-Anchored Obsidian Golem, Real-Spectrogram Audio v4, Aligned Roar-Only Lava & Real Gorilla Knuckle-Stride

**Base Revision:** `hero/continuum-v1` (`0 LOC in crates/`)
**Mandatory Ground-Truth Reference Pack:** `/Users/nicholasbardy/git/loft/out/references/gorilla_study/`
- Read `/Users/nicholasbardy/git/loft/out/references/gorilla_study/REFERENCE_ANALYSIS.md` FIRST!
- Inspect `analysis/real_vs_failed_v3_spectrograms.webp`, `analysis/spectral_comparison.json`, `analysis/real_gorilla_slowmo_12f.webp`, and `analysis/real_gorilla_walk_12f.webp`.
- Raw ground-truth clips: `audio/gorilla_roar_FvpCY5DyLR0.wav`, `audio/rock_crumble_BhA_pHIUbPI.wav`, `audio/ground_crash_XsiCZCtYu_c.wav`, `audio/real_gorilla_chest_beat_MMe.wav`, `video/gorilla_walk_slowmo_Z59BtfSA3Eo.mp4`, `video/gorilla_knuckle_walk_1kL2QjmENz8.mp4`.

**Hard Media Rule:** ALL `.mp4` outputs MUST be QuickTime-safe `libx264 -pix_fmt yuv420p -crf 18 -movflags +faststart` (NEVER AV1!).

---

## Why Wave 2 Failed (`3.5/10` `fail_regression`) & Exact Required Fixes

1. **Body Material Drifted to 80% Pale Grey Granite → Restore MAINLY Dark Volcanic Obsidian:**
   - The Golem must read unmistakably as a **dark volcanic OBSIDIAN creature (`~75–85%` deep black glassy/matte volcanic obsidian)** with **dark weathered granite strictly in secondary geological seams, veins, and pockets** — NEVER a pale grey granite golem with black streaks.
2. **Lava Seams Leaked Constantly & Misaligned With Cracks → Strictly Aligned Inside Carved `B + H` Cracks & Cold Until Roar:**
   - **At rest, during the walk, and during the challenge stance (`rumble=0, roar_peak=0`):** ZERO glowing lava cracks on the face or body! Only quiet smoldering eyes inside dark obsidian sockets. **Remove ALL Tron-like glowing orange outlines flashing around limb/torso block seams!**
   - **On pre-roar look-up (`rumble_signal`) → roar (`roar_peak_signal`):** Lava grows outward **EXCLUSIVELY INSIDE the exact same carved `B + H` fracture SDF cavity on the head (`rock_cut(p, HEAD)` connected to the eye sockets)** so every glowing vein sits physically INSIDE a real carved dark crack — NEVER a disconnected procedural line painted across smooth rock!
3. **Audio v3 Sounded Like Tin Frying Pans + Kazoo Buzz → Match Real Reference Spectrograms:**
   - **Root cause proven in `real_vs_failed_v3_spectrograms.webp`:** High-Q modal sinusoids `>300 Hz` caused metallic tin-can clanks (`14.2%` energy `>1.8 kHz` vs. `0.8–2.0%` in real rock crash!), and 4 static horizontal buzz bars (`600/1100/1700/2500 Hz`) with only `4.2%` chest power (`120–400 Hz`) caused a synthetic kazoo roar (vs. `29.8%` chest power in `gorilla_roar_FvpCY5DyLR0.wav`).
   - **Required spectral match:**
     - **Stone impacts (knuckle plants & chest beats):** `65–85%` energy in `20–120 Hz` ultra-damped sub-bass slam + dry broadband crushed-rock crunch + cascading granular gravel/rock debris, `< 3%` energy above `1.8 kHz`, ZERO high-Q metallic ringing!
     - **Gorilla roar:** `25–38%` chest power in `120–400 Hz`, `< 6%` above `1.8 kHz`, driven by irregular wet guttural subharmonic vocal-fry pulse trains (`40–95 Hz` jittered pulses + breath turbulence) with dynamic UP-then-DOWN pitch/formant sweep — ZERO static horizontal buzz bars!
4. **Walk Hopped/Shuffled Awkwardly in Place → Match Real Gorilla Slow-Mo Knuckle-Stride (`real_gorilla_slowmo_12f.webp`):**
   - Implement the real **diagonal-sequence straight-arm knuckle-walking stride** (`Right Hind → Right Front → Left Hind → Left Front`): long, nearly straight vertical supporting arms, `25–35°` forward-pitched spine (shoulders higher than hips), **continuous confident forward translation (`~1.4–1.8 m/s`, `3.5–4.5 m` travel in `2.4 s`)**, smooth inverted-pendulum torso glide *over* the planted straight arm, and relaxed slightly-curved wrist swing-through!
