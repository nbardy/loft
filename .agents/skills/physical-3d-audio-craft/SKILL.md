---
name: physical-3d-audio-craft
description: Author, fork, and verify movie-grade 3D Volumetric FDTD bio-acoustic, creature, elemental monster, and singing voices in Loft Audio (stdlib/audio/ + audio_loft_3d.rs + math_critic.py) without synth buzz, clipping, or EQ hacks.
---

# Physical 3D Volumetric Audio Craft (Loft Meta-Engine)

Use this skill whenever designing, forking, or auditing 3D FDTD vocal tracts, creatures (gorillas, monsters, obsidian/elemental beasts), human singing/opera, or physical resonant chambers in Loft (`stdlib/audio/` + `tools/loft-verify/examples/audio_loft_3d.rs`).

## Architecture Boundaries (What Lives Where)

- **`crates/` (Pure Meta-Engine — NEVER add audio hardcoding here):** Only generic multi-pass compute loops (`for _ in 0..steps { dispatch(...) }`, `+60` net LOC in `d4ebed7b`). Zero species, larynx, or renderer names.
- **`stdlib/audio/` (804 LOC — Native `.loft` + `.wgsl` stdlib):**
  - `core/`: `fdtd3d.wgsl` (staggered 3D pressure/flow FDTD with Bilbao discrete energy passivity), `sdf_voxelizer.wgsl`, `larynx_2mass.wgsl`, `primate_source_3d.wgsl`.
  - `bio/` & `geo/`: `gorilla_anatomy_3d.wgsl`, `human_anatomy_3d.wgsl`, `volcano_caldera_3d.wgsl`, `serenity_bell_air.wgsl` (rocket/engine bell 3D FDTD IR), plus native 4-pass `.loft` schedules (`*_3d.loft`).
  - All anatomies implement the generic contract `scene_air(p: vec3f, p0: f32, p1: f32) -> vec2f` returning `(air_sdf, -hard_bone_sdf)`.
- **`tools/loft-verify/examples/audio_loft_3d.rs` (CPU Green's-Function Bake & Gesture Runner):**
  - Bakes `3–6` anatomical poses on CPU (`5–15 s` total), extracts 256-tap reflected glottal port impedance (`z_port`), runs coupled aerodynamic self-oscillation (`AeroLarynx`), FFT-convolves across poses with fractional arrival-time alignment, and verifies all `.loft` schedules + `naga` WGSL shaders via `--mode verify-loft`.
- **`tools/audio_qa/audit_audio.py` + `characterize.py` (General v2 Speaker-Safety, Acoustic Characterization & Batch Resonance Suite — [README](../../../tools/audio_qa/README.md)):**
  - Separates hard Layer-1 speaker/delivery safety (BS.1770 4-phase true peak `<= -1.0 dBTP`, `0` flat-tops, `0` stored float32 subnormals, `|DC| < 0.002`, isolated clicks, `1/12`-oct mono notch `<= 6 dB`, `< 25 Hz` infrasound `<= 2.5%`) from profile-aware Layer-2 warnings (`--profile voice|blast|engine|ambient|general`) and metric characterization (`--characterize`: Hilbert decay `Q`, Schroeder `T60`, 7-band shares, HF flux bursts, `20–120 Hz` roughness, parabolic HNR, local RAP jitter, Drone Index, `--ref-mode codec|style`).
  - Pass a family of 3D stems together (`audit_audio.py --profile voice --json out/audio_3d_loft/*_3d.wav`) to run blind cross-file `shared_cavity_mode` clustering (detects shared room/source/grid eigenmodes across `>= 3` stems within `±1.5%`).
- **`tools/audio_qa/math_critic.py` (Domain-Specific Formant / Fry / Decrescendo Oracle):**
  - Enforces 0% per-channel flat-top clipping, 4× oversampled true peak `<= -0.72 dBTP`, `|DC| < 0.002 FS`, `hf_click_groups <= 1`, `max_slew_dx <= 0.24`, stereo correlation `<= 0.992`, coherent mono-fold notch `<= 10 dB`, plus domain-specific formant / fry / decrescendo gates.

## Core Lesson: Build the Physical Substrate Once → One-Shot Infinite Variations

Once the 3D FDTD substrate is physically honest, spinning up brand-new creature behaviors or elemental species takes **~15 lines of gesture choreography + 3 pose knots** — realism emerges from the 3D wave equation instead of fragile EQ hacks:

1. **Resolution & CFL Stability (`S = c / (dx * fs) < 1 / sqrt(3) ≈ 0.577`):**
   - Human voice / lyrics: `dx = 5.0 mm @ 120 kHz` (`64×56×84`, crisp vowel formants up to `5 kHz`).
   - Gorilla / large mammal: `dx = 6.4 mm @ 96 kHz` (`60×56×84`, `155–185 Hz` air sacs + skull).
   - Colossal / Kaiju / Obsidian beast: scale `dx` up (e.g., `8.0 mm @ 76.8 kHz`, exact `8:5` ratio to `48 kHz`) to enlarge EVERY cavity & formant naturally by `1.25×` with zero pitch-shifter artifacts!
   - **Never** coarsen below ~8–10 voxels per wavelength at your highest target formant; if the grid forces a low cutoff (e.g. `12 cm @ 16 kHz` caldera), use a **complementary crossover** (`<= 550 Hz` through 3D FDTD + `> 550 Hz` time-aligned to `poses[0].arrival[0]`).

2. **Material Physics via Wall Loss (`wall_sigma`) & Cavity Geometry:**
   - **Soft biological tissue:** `wall_sigma = 190–320` (`0.35×` on hard skull bone) → natural ~50–80 Hz formant bandwidths.
   - **Hard vitreous stone / obsidian / cavern skull:** drop `wall_sigma = 48–65` → authentic hard-walled internal modal stone ringing directly from the 3D FDTD solver!
   - **Sealed-Mouth Flared-Nostril Trick (`jaw < 0`, proven GOLD in `audio-gold-gorilla-nostril-grunt` / `11f9edac`):**
     - Seal `mouth` solid behind `60 mm` of muzzle/lip tissue while keeping `oral` open internally (creating a **real 3D side-branch antiformant resonator**) and flare paired 3D `nasal`/`nostril` ducts past the exterior boundary.
     - Always verify `connected_air` passes from glottal port → pharynx → nostrils → exterior mics!

3. **Source Physics (Zero Chainsaw LFOs, Zero Static Buzz):**
   - **Growls & Grunts:** Irregular pulse-register vocal fry (`26–33 Hz` with `15–30%` organic cycle-to-cycle `CV` jitter, sharp `0.09 ms` opening/closing pulse) + `28–62%` internal laryngeal air-sac chest skin radiator (`skin_gain`).
   - **Roars & Barks:** Coupled 2-mass true folds + irrational-ratio (`0.41 * f0`) false ventricular folds for deterministic chaos & period-doubling.
   - **Clear Sung Lyrics:** Sing in dense middle register (`150–250 Hz` so harmonics densely sample F1/F2/F3!), use **true 65–75 ms silent stop closures + plosive release bursts + VOT aspiration through the 3D tract + continuous pose transitions** (never jump pose indices instantaneously while voiced — causes 1-sample `slew` spikes!), and keep hall wet mix `<= 15%`.

4. **Mandatory Verification Loop (Never Skip!):**
   1. **Write all code first, compile rarely** (`CARGO_BUILD_JOBS=1 ~/.local/bin/agent-build --cpu-cores 1`).
   2. Run `audio_loft_3d --mode verify-loft` whenever touching `.wgsl` or `.loft`.
   3. Run `uv run --offline --script tools/audio_qa/audit_audio.py --profile voice --characterize <wav>` (or `--profile blast` for eruptions/rockets, plus `--ref <field.wav> --ref-mode style` / `--ref <mix.wav> --ref-mode codec <mp4>`) AND `tools/audio_qa/math_critic.py <wav> <domain>` — fix EVERY Layer-1 safety defect (`0.0%` flat-top clip, `<= -1.0 dBTP`, `< 25 Hz <= 2.5%`, `0` clicks, `1/12`-oct mono notch `<= 6 dB`) and inspect Layer-2 stationary rings / `shared_cavity_mode` clusters before presenting.
   4. **Directly listen to every `.wav` AND view every spectrogram/slice PNG via `read_file`** — never claim a render sounds good from JSON metrics alone!

## Authoring New Sounds in Pure `.loft` (Zero `cargo build`!)

Create a ~35-line `.loft` file in `stdlib/audio/scenes/<name>.loft` importing `stdlib::audio::core::gestures::{smooth01, pulse}`:
- `pub fn audio_grid() -> v4` — `[dx_m, fdtd_rate_hz, wall_sigma, duration_s]`
- `pub fn audio_mix() -> v4` — `[scene_gain, skin_gain, hp_hz, radiation_hz]`
- `pub fn audio_mode() -> v4` — `[anatomy_id (0=gorilla,1=human,2=volcano), source_id (0=fry,1=two_mass,2=modal), room_id (0=room,1=obsidian_cavern,2=opera_hall), room_wet]`
- `pub fn pose_knot(i: f) -> v2` — `(jaw_or_vowel, aux_or_sacs)` for `i = 0, 1, 2`
- `pub fn voice_a(p: f) -> v4` — `[jaw, lung_pa, f0_hz, vf_engage]`
- `pub fn voice_b(p: f) -> v4` — `[turb_gain, adduct, air_puff, magma_drive]`
- Optional `pub fn thud_hit(i: f) -> v4` — `[t0_s, f_base_hz, amp, active]` for seismic basalt footsteps/chest slams (185 Hz LP, pure THUD, zero clack).

Render & hot-iterate with **30 ms `.loft` compile + 5 s `--cpu` 3D FDTD bake (no Cargo rebuild!)**:
```bash
target/release/examples/audio_loft_3d --mode render-loft --file stdlib/audio/scenes/<name>.loft --cpu \
  --out-wav out/audio_3d_loft/<name>_3d.wav --out-slice out/audio_3d_loft/<name>_3d_slice.png
```

## Locked GOLD Reference Exemplars (`out/audio_ratings_ledger.json`)

- `gorilla_nostril_grunt_3d.wav` (`tag: audio-gold-gorilla-nostril-grunt`, `11f9edac`) — `100.0 PASS`, sealed-mouth 3D flared-nostril grunts & warning snort.
- `gorilla_belch_grunt_3d.wav`, `gorilla_huff_bark_3d.wav`, `gorilla_chest_grunt_3d.wav` (`11f9edac`) — all `100.0 PASS`, 0% clip, 0 clicks.
- `human_singing_3d.wav` (`386f268d`) — `100.0 PASS`, strict LPC `/a/ → /i/ → /o/` 3D tongue + lip vowels.
