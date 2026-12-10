# Key Learnings for Physical 3D Audio in Loft

**Date:** 2026-12-06  
**Branch:** `audio/meta-engine-v1` (`ee0920f3`)  
**Scope:** Core Loft multi-pass compute schedules (`crates/loft-passes`, `crates/loft-check`), 3D volumetric acoustic stdlib (`stdlib/audio/`), 96 kHz 3D FDTD runner (`tools/loft-verify/examples/audio_loft_3d.rs`), real-time CPU engine (`tools/loft-audio/`), pure-math audio critic (`tools/audio_qa/math_critic.py`), and the 6 current 3D FDTD renders in `/Users/nicholasbardy/git/loft/out/audio_3d_loft/`.

---

## 1. Current Architecture Snapshot

- **Loft Core (`crates/` — `+46` net LOC, zero audio hardcoding):**
  - `crates/loft-passes/src/authored_compute.rs` and `crates/loft-check/src/defaults.rs` now lower `for _ in 0..steps { dispatch(...) ... }` inside compute passes (and parameterized `pub schedule` functions) into a single `PassRun::PassLoop` with `N` sub-passes.
  - All 3 native multi-pass `.loft` 3D audio schedules (`stdlib/audio/bio/gorilla_roar_3d.loft`, `stdlib/audio/bio/human_singing_3d.loft`, `stdlib/audio/geo/volcano_caldera_3d.loft`) compile cleanly into 4-subpass `PassLoop`s (`iters = 4000`, `sub_passes = 4`), pass both Earley and `llguidance` grammar recognizers, and all 4 WGSL shader sets pass `naga` validation.
- **Tier-1 3D Volumetric FDTD (`tools/loft-verify/examples/audio_loft_3d.rs`):**
  - Runs a real 3D staggered-grid `(p, u_x, u_y, u_z)` acoustic FDTD solver at `96 kHz` on a `60×56×84` grid (`dx = 6.4 mm`, `S = 0.558 < 0.577` for biological skulls; `dx = 16 mm`, `S = 0.223` for the basalt volcanic caldera).
  - Extracts exact 3D multi-pose Green's functions (`h_l`, `h_r` binaural mics, `h_sac` internal paired laryngeal air-sac cavity pressure, and `z_port` 64-tap acoustic back-pressure impedance at the 3D glottis port) across 3 anatomical 3D SDF poses (`closed / mid / wide`), then couples a 96 kHz aerodynamic source to the smoothly morphed 3D Green's functions.
  - Note: Currently mirrors the WGSL SDFs and FDTD loops in Rust so we could iterate at ~7 s/scene on CPU while the M4 GPU is held by external 8-hour training jobs.
- **Tier-2 Real-Time Engine (`tools/loft-audio/`):**
  - Zero-alloc real-time (`<0.2 ms` p50 per 256-sample @ 48 kHz block) physical synthesis primitives (`Waveguide::Euler`, `Chamber`, `Body`, `Valve`, `Space`, `.loftir` pose IRs). Its `voices/volcano.rs` (3 Euler gas-slug detonations + crater modes + ballistic tephra + Poisson magma pops/snaps + 5 s decrescendo) is locked as our Gold volcanic eruption source and now drives `volcano_caldera` inside `audio_loft_3d.rs`.
- **Pure-Math Analytical Critic (`tools/audio_qa/math_critic.py`):**
  - Evaluates WAVs without subjective listening, outputting structured JSON (`math_score`, `defects[]`, `gradient_hints[]`, `speaker_safety`, `loudness`, `acoustics`, and signed 25-band 1/3-octave deltas).

---

## 2. Eight Hard-Won Physical & Acoustic Learnings

### L1. Coarse Voxels + Unscaled `wall_sigma` Stuff a 3D Vocal Tract with Wet Cotton
- **Failure:** Our first 3D FDTD run (`40×40×56 @ 48 kHz`, `dx = 12.8 mm`) had a 2-voxel-wide gorilla larynx/pharynx where every interior air cell touched 3–4 solid walls. With `wall_sigma = 4200 * wall_count`, every throat cell had `sigma ≈ 16,800`, damping all acoustic resonances above ~300 Hz into underwater mud (`core_400_1800 = 15.3%`, `centroid = 272 Hz`).
- **Fix:** Raising grid resolution to `60×56×84 @ 96 kHz` (`dx = 6.4 mm`, 8× more voxels in the airway, bandwidth up to `5.3 kHz`) and calibrating mucosa wall loss to `wall_sigma = 260–320` restored real 3D F1/F2/F3 formants (`core = 49–72%`).

### L2. Static `sin(phase)` Oscillators Sound Like Electronic Kazoos — Caught Linearly by `spectral_flux`
- **Failure:** Driving the glottis with `sin(phase)` + static harmonics produced a frozen frame-to-frame comb spectrum that sounded like an electronic foghorn/kazoo.
- **Measurement:** Every real primate field recording and strong physical synth had median normalized STFT **spectral flux `0.49–0.58`** (`VLUheDzteo0 = 0.491`, `FvpCY5DyLR0 = 0.509`, `LEYTXYRxYZc = 0.501`, `FMR9fXSI4sM = 0.559`, `opus = 0.579`). Our sine-driven 3D renders fell cleanly below at **`0.322` and `0.401`**.
- **Fix:** Replacing the sine oscillator with pressure-driven self-oscillating 2-mass vocal folds + heavy chaotic false (ventricular) folds + Reynolds-gated aerodynamic turbulence injected directly into the 3D FDTD skull lifted `spectral_flux` to `0.45–0.57` and produced living, wet, ragged animal throats.

### L3. Binary Dynamic Re-Voxelization Injects Periodic Step-Impulse Clicks
- **Failure:** Re-voxelizing the moving jaw every `1600` samples (`33 ms`) flipped cells discretely between solid (`-1.0`) and air (`>= 0.0`) adjacent to pressurized air cells, launching 1-sample step impulses (`d2_kurtosis = 119.6`, `91` clicks > 10σ).
- **Fix:** Solving 96 kHz 3D FDTD across 3 static anatomical poses and smoothly interpolating their Green's functions (`w0*h0 + w1*h1 + w2*h2`) eliminated voxel-flip clicks completely (`clicks = 0–1`, `d2K = 1.3–7.4` on all vocal scenes).

### L4. Internal Closed Air-Sac Pressure Is ~20× Exterior Radiated Pressure
- **Failure:** Measuring pressure `psac` inside the closed 3D laryngeal air sac and adding `sk_gain * sac_lp2` with `sk_gain = 0.55–0.95` overwhelmed the exterior 3D lip radiation `pl`, collapsing `gorilla_titan` `core_400_1800` from `62% → 11.7%` and `gorilla_growl` to `94.6%` sub-mud.
- **Fix:** High-passing fleshy chest-skin radiation at `~110 Hz` (radiating the real `150–320 Hz` Helmholtz chest-drum band instead of DC/sub thump) and scaling `sk_gain = 0.20–0.22` snapped `gorilla_titan` to `12.8% sub / 32.3% chest / 49.2% core / 5.6% pres` (vs real `FvpCY5DyLR0`: `10.6 / 29.2 / 56.0 / 3.5%`).

### L5. Overdriven `tanh` Clipping Destroys Speakers; Downward-Only `linked_knee` Preserves Decrescendos
- **Failure (1D Pass 6–11):** Feeding `±300–500 Pa` into `2.6 * tanh(y/2.6)` created flat-topped square-wave fuzz (`d2K = 135–148`, `169–417` clicks) that sounded like speaker damage.
- **Failure (3D Pass 3 Volcano):** Using a slow upward-and-downward RMS auto-leveler (`target_rms = 0.34`, `4.5×` max gain) lifted the quiet tail after explosions and erased the volcano's natural 5.0 s decrescendo.
- **Fix:** Linear headroom for voices + downward-only `linked_knee(0.26, 0.56)` for impulsive eruptions (`gain = 1.0` strictly below knee → zero upward tail pumping, `0.0%` flat-top clipping).

### L6. Biological Vocal Fry (`~29 Hz`, `cv ≈ 0.14`) vs Mechanical Engine LFO (`cv < 0.06`)
- **Finding:** Real silverback chest growl (`FMR9fXSI4sM 0:39`) is **not** a low `f0` sine tone or a periodic LFO — it is pulse-register vocal fry at `29.2 Hz` (`median = 34.2 ms`) with **`14%` organic cycle-to-cycle period jitter (`cv = 0.14`)** exciting a `152 Hz` throat/sac resonance. Periodic LFOs (`cv < 0.06`, `mod_tonality > 8.5`) immediately read as a car engine or motorcycle revving.

### L7. Open-Air 3D FDTD Monopole Radiation Differentiates Low Frequencies (`p ∝ dQ/dt`)
- **Finding:** Injecting exterior handoff pressure `p_src(t)` directly as volume velocity `Q(t)` into a `1.34 m` 3D FDTD crater differentiates low frequencies at `+6 dB/oct` below `120 Hz`, starving volcanic seismic sub-bass (`25–95 Hz`).
- **Fix:** Converting exterior handoff pressure to equivalent monopole volume velocity via leaky acoustic admittance (`τ = 1 / (2π·22 Hz)`) before 3D FDTD convolution restored `sub_20_120 = 63.4%` (matching real Stromboli's `62.6%`) while imprinting 3D crater-rim diffraction and basalt cliff reflections.

### L8. Wild Phone References Measure Character, Not Studio Loudness or Sub-Bass Floor
- **Finding:** YouTube wildlife clips have phone-mic high-pass roll-off (`<100 Hz`), jungle crickets (`4 kHz`), and mic clipping (`d2K = 33.3` on `FvpCY5DyLR0`). Our target is their **vocal character (`125–3150 Hz` formant/modulation/HNR/flux structure)** elevated to clean, unclipped cinematic weight (`-15 to -12 dBFS`, `0%` >8k hiss, `0%` flat-top clip).

---

## 3. Current Benchmark Table (All 6 Real 3D FDTD WAVs — `math_critic_report.json`)

| Scene (`out/audio_3d_loft/*_3d.wav`) | Score | `d2K` | Clicks | `max\|dx\|` | RMS dBFS | Flux | HNR dB | 1/3-Oct MAE | Sub / Chest / Core / Pres / >8k (%) | Remaining Defects Flagged |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|---|
| `gorilla_titan_3d.wav` | **83.6** | `1.3` | `0` | `0.111` | `-16.7` | `0.549` | `-3.0` | `9.11` | `12.8 / 32.3 / 49.2 / 5.6 / 0.00` | `SPECTRAL_CHARACTER_DRIFT(9.1dB)` |
| `gorilla_screech_3d.wav` | **77.0** | `7.4` | `1` | `0.119` | `-19.8` | `0.572` | `-2.6` | `8.26` | `2.0 / 23.6 / 69.9 / 4.4 / 0.00` | `QUIET_MIX`, `SPECTRAL_CHARACTER_DRIFT(8.3dB)` |
| `gorilla_hoot_3d.wav` | **73.0** | `3.3` | `0` | `0.106` | `-18.2` | `0.451` | `-1.9` | `9.24` | `19.2 / 28.9 / 49.3 / 2.6 / 0.00` | `QUIET_MIX`, `SPECTRAL_CHARACTER_DRIFT(9.2dB)` |
| `gorilla_growl_3d.wav` | **70.0** | `19.0` | `23` | `0.047` | `-18.9` | `0.461` | `+1.0` | `6.20` | `82.7 / 13.8 / 2.8 / 0.6 / 0.00` | `QUIET_MIX`, `WEAK_GROWL_TIMBRE(chest=13.8%,core=2.8%)` |
| `human_singing_3d.wav` | **100.0** | `3.0` | `0` | `0.125` | `-12.0` | `0.070` | `+9.6` | `—` | `0.0 / 26.8 / 72.2 / 0.9 / 0.00` | *(none — needs vowel formant audit!)* |
| `volcano_caldera_3d.wav` | **65.3** | `32.5` | `103` | `0.454` | `-15.2` | `0.572` | `-0.9` | `8.68` | `63.4 / 29.3 / 2.9 / 1.4 / 0.15` | `SPEAKER_SCRATCH_CLICKS(32.5)`, `HARSH_SLEW(0.454)`, `SPECTRAL_CHARACTER_DRIFT(8.7dB)` |

---

## 4. Open Questions & Challenges for Skeptical Review (`gpt-6.2-astra`)

We explicitly want the following assumptions, hacks, rules, and sound defects challenged and falsified:

1. **Engine Architecture & Duplication (`audio_loft_3d.rs` vs `stdlib/audio/*.wgsl` + `.loft`):**
   - `audio_loft_3d.rs` currently duplicates the 3D SDFs and FDTD loop in Rust instead of executing the compiled `.loft` `PassLoop` (or baking `.loftir` pose IRs directly into `loft-audio`). What is the cleanest zero-bloat architecture (respecting the `~10k LOC` `crates/` red line) so `.loft` + `stdlib/audio/*.wgsl` is the single source of truth for both GPU and CPU parity AND feeds real-time `loft-audio --pose-ir`?
2. **Physics Validity of Multi-Pose 3D Green's Functions (`16 ms` IR + `64`-tap `z_port`):**
   - Are `1536` 96 kHz steps (`16 ms`) long enough to capture 3D air-sac Helmholtz ringing (`Q ≈ 6–10` at `150–250 Hz` → `τ ≈ 15–25 ms`) and caldera reflections without truncation artifacts?
   - Does linear crossfading of 3 static impulse responses (`w0*h0 + w1*h1 + w2*h2`) cause comb-filtering phase cancellation when `F1/F2` shift across jaw poses (compared to minimum-phase / all-pole / pole-interpolated / common-P realization in `loft-audio::tier2`)?
3. **Source Model Purity (Self-Oscillating 2-Mass vs LF/Fry Fallbacks):**
   - `human_singing` and the opening pant-hoots of `gorilla_hoot` fell back to parametric Liljencrants–Fant (`modal_phase`), and `gorilla_growl` uses parametric `fry_phase`. Is that physically defensible, or can a clean self-oscillating biomechanical model handle all 4 regimes (modal singing, hollow hoots, chaotic roar, and pulse-register fry) without parametric shortcuts?
4. **Specific Acoustic Defects in the 6 WAVs (Audit the Actual Audio Files Directly!):**
   - **`gorilla_growl_3d.wav`:** Why is `sub_20_120 = 82.7%` and `chest_120_400 = 13.8%` vs real `FMR9fXSI4sM 0:39` (`12.5% sub / 78.5% chest / 6.7% core`)? Is the 3D paired `5.8 L` sac tuned too low, or is the 29 Hz glottal pulse itself leaking DC/low-frequency flow directly through the oral cavity?
   - **`gorilla_titan_3d.wav`, `gorilla_screech_3d.wav`, `gorilla_hoot_3d.wav`:** Why do all three still show `8.3–9.2 dB` 1/3-octave MAE against their YouTube references despite matching broad 5-band percentages? Inspect the exact 25-band deltas in `math_critic_report.json` and the WAV spectrograms!
   - **`human_singing_3d.wav`:** Check actual `F1/F2/F3` tracks over time — does our 3D human SDF (`jaw` only, without tongue constriction!) actually produce distinct `/a/ → /i/ → /o/` vowels, or is it just opening/closing a single uniform tube?
   - **`volcano_caldera_3d.wav`:** Blending `0.48 * vol_direct` alongside the 3D FDTD output preserved crisp crust snaps, but is that cheating pure 3D wave propagation (because `dx = 16 mm` cuts off `4–7 kHz` snaps)? And why are `2–8 kHz` bands `+20 to +48 dB` hotter than `stromboli_eruption_48k.wav`?
5. **Challenging `math_critic.py` Rules & Blind Spots:**
   - Which rules in `math_critic.py` are **wrong or miscalibrated** (e.g., flagging legitimate `0.35 ms` volcanic shock fronts as `SPEAKER_SCRATCH_CLICKS` / `HARSH_SLEW`; comparing wide-band cinematic audio directly to phone-bandlimited YouTube refs at `2–8 kHz`; giving `human_singing` `100.0` without checking formant trajectories)?
   - What **new pure-math signals** should `math_critic.py` compute (e.g., cepstral/LPC formant trajectories, binaural ITD/ILD coherence, transient-vs-clipping separation via crest/skewness vs flat-top, dynamic envelope/decrescendo curve check, phase-cancellation comb detector)?

---

## 7. Locked GOLD Exemplar — 3D Flared-Nostril Gorilla Grunts & Snort (`11f9edac`)

- **Asset:** `out/audio_3d_loft/gorilla_nostril_grunt_3d.wav` (git commit `11f9edac`, tag `audio-gold-gorilla-nostril-grunt`)
- **User Verdict:** **Approved / GOLD Exemplar** (*"stunning realistic well dialed in result"*, `training_eligible: true`, tags: `stunning`, `realistic`, `well_dialed_in`, `gold_exemplar`, `3d_fdtd_nostril_flare`).
- **Why It Nailed Realism (3D Wave Physics):**
  1. **True 3D Oral Side-Branch Antiformant:** Setting `jaw = -1.0..-0.2` physically seals the mouth behind `60 mm` of solid muzzle tissue while keeping the enclosed `oral` ellipsoid open internally — producing authentic closed-mouth nasal zeros without a single hand-tuned EQ notch.
  2. **Paired Flared 3D Nostrils (`30 mm` exit at `z = 0.194 m`):** Wavefronts exit exclusively out the paired nostrils above the muzzle (`53–54` sample arrival vs `48` open-mouth), naturally coupling `72.9%` chest (`120–400 Hz`) + `17.0%` sub with `2.8 L` laryngeal air-sac skin radiation (`skin_gain = 0.34`).
  3. **Organic Irregular Fry + Aerodynamic Snort Jet:** `27.6 Hz` pulse-register vocal fry (`CV = 0.201`, zero periodic LFO) paired with a band-limited `380–1950 Hz` flared-nostril alar air-blast snort (`gain = 0.044`), yielding **`math_score = 100.0 PASS`** (`-15.25 dBFS`, `-2.21 dBTP`, `0.0%` flat-top clip, `slew = 0.167`, `0.58 dB` mono-fold notch).

---

## 8. Architecture Accounting & The "Physics Substrate → One-Shot Variation" Proof

- **Pure Meta-Engine (`crates/`):** **`+60` net LOC** (`d4ebed7b`: generic multi-pass `for _ in 0..steps { dispatch(...) }` in `authored_compute.rs` + `defaults.rs` + `repeat_and_readback.rs`). **ZERO audio concepts or hardcoding in `crates/`.**
- **Native Loft Stdlib (`stdlib/audio/`):** **`804` LOC** (`580` LOC core WGSL solver/voxelizer/source + `224` LOC authored `.loft`/`.wgsl` anatomies). All 3 `.loft` schedules compile cleanly to 4-sub-pass `PassLoop`s and validate via `naga`.
- **CPU Bake & Gesture Runner (`tools/loft-verify/examples/audio_loft_3d.rs`):** Mirrors `stdlib/audio/` on CPU for fast (~5 s/scene) Green's-function baking + FFT convolution + scene gestures, verified by `tools/audio_qa/math_critic.py` (`638` LOC). Next downstream milestone once GPU is free: drive the compiled `stdlib/audio/*_3d.loft` GPU `PassLoop` directly through `loft-runner` so the CPU mirror shrinks away.
- **Compound Payoff:** After Astra + Neon's forensic review (`766d0565`) and Sol's P0 refactor (`386f268d`), spinning up all 4 new gorilla variations (`gorilla_nostril_grunt`, `gorilla_belch_grunt`, `gorilla_huff_bark`, `gorilla_chest_grunt` — **all 4 user-approved GOLD, 4/4 `100.0 PASS`**) took only ~12 lines of SDF (`jaw < 0`) + ~15 lines of gesture choreography per variation and worked on render #1 (with only 1–2 `math_critic.py` gain trims). Downstream agents should start with `.agents/skills/physical-3d-audio-craft/SKILL.md`.


