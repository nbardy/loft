# Stage 1 Brief — Upstream Loft Audio Audit & Metric-Based Characterization Suite (`tools/audio_qa/`)

## Owner Goal
Build a reusable, upstream Loft **Audio Audit & Metric-Based Characterization Suite** (`0 LOC` in `crates/`), run it on BOTH **synthetic ground-truth calibration signals** AND **real Loft audio assets** (`Serenity`, `Volcano`, `Gorilla`, `Car`), so we can empirically evaluate which metrics are accurate, broken, misleading, or genuinely useful — and then reflect & iterate into v2 with Helium subagents and Astra as a co-partner!

---

## Existing Foundations to Inspect & Unify (Do NOT Break Legacy Entrypoints!)
- `tools/audio_qa/audit_audio.py` (starter Layer-1 speaker-safety & ringing auditor copied into this worktree)
- `tools/audio_qa/{spectral_metrics.py,math_critic.py,qa_gates.py,roar_compare.py,fit_params.py,test_math_critic.py,README.md}`
- `/Users/nicholasbardy/git/car_self_driving/projects/loft_audio_core/examples/support/audit.rs` (ITU-R BS.1770-5 Annex 2 4-phase FIR true peak, slew forensics, flat-tops, subnormals, windowed L/R correlation)
- `.agents/skills/{audio-sound-direction,volcanic-acoustics,physical-3d-audio-craft}/SKILL.md`

---

## v1 Architecture (`0 LOC` in `crates/`)

Build cleanly inside `tools/audio_qa/`:
1. **`tools/audio_qa/characterize.py`** (pure NumPy + SciPy library, offline-runnable via `uv run --offline --with numpy --with scipy`):
   - **Timbre & Spectral Shape:**
     - Spectral centroid (Hz), 85% & 95% spectral roll-off (Hz), log-frequency spectral slope (`dB/oct` over `60–6000 Hz`), Wiener spectral flatness (`0` pure tone → `1` white noise), 7-band energy profile (`<25`, `25–50`, `50–120`, `120–400`, `400–1800`, `1800–8000`, `8000+` Hz).
   - **Impact, Envelope & Rocket-Crackle Physics:**
     - `10→90%` attack rise time (ms) on active onset, effective decay `T60` (s) or `T30`-extrapolated decay (explicitly reporting `fit_r2` so non-exponential envelopes don't lie!),
     - **Band-split pressure skewness & excess kurtosis** (fullband vs `>300 Hz` crackle band, quantifying Ffowcs-Williams asymmetric shocklets vs Gaussian noise!),
     - Discrete transient / burst event rate (`events/s`) and burst crest.
   - **Tonal, Harmonic & Modulation Character:**
     - Harmonic-to-Noise Ratio (`HNR dB`), dominant F0 track median + jitter CV% (only reported when voiced/tonal confidence clears threshold — avoid hallucinating F0 on pure noise!),
     - Top narrowband modal/ringing peaks with **estimated `-3 dB` bandwidth & Q-factor** (`hz, prominence_db, q_est`),
     - Hilbert-envelope modulation energy across `4–20 Hz` (eddy surge/flutter) and `20–120 Hz` (psychoacoustic roughness/growl).
   - **3D Spatial & Motion Character:**
     - Band-split stereo L/R correlation (`<120 Hz` sub mono-lock vs `120–1800 Hz` mid vs `>1800 Hz` HF width), ILD (dB), mono-fold worst cancellation notch (dB),
     - Temporal spectral centroid drift (`Hz/s` over active window — captures real Doppler / distance darkening as a rocket recedes!).
   - **Reference Comparison (`compare_to_reference(cand, ref)`):**
     - Multi-resolution log-STFT spectral distance (time-invariant marginal + onset-aligned envelope correlation),
     - Per-band dB delta table (`cand - ref` in dB for all 7 bands),
     - Actionable diagnostic summary deltas (e.g., `"-5.4 dB short in 1.8-8 kHz crackle; +8.1 dB excess <25 Hz infrasound"`).
2. **`tools/audio_qa/audit_audio.py`** (unified CLI entrypoint):
   - Default mode: Layer-1 Safety & Integrity gates (BS.1770-5 true peak, slew, flat-tops, DC, subnormals, `<25 Hz` infrasound, ringing, mono notch, WAV & post-AAC MP4).
   - `--characterize`: Adds full Layer-2 acoustic fingerprint.
   - `--ref <path.wav>`: Adds Layer-3 reference comparison & actionable deltas.
   - `--sections a:b,c:d`: Section-by-section audit + cross-section LUFS jump check (`> 8 LU` warning).
   - `--json`: Clean machine-readable schema for agents & optimizers.
3. **`tools/audio_qa/validate_audit_corpus.py`** (Empirical Ground-Truth Calibration & Real Corpus Benchmark):
   - Generates **8 synthetic ground-truth calibration signals** (with known exact analytical answers!):
     1. Pure `440 Hz` sine (expected: `flatness ≈ 0`, `centroid = 440`, `HNR > 25 dB`, `ringing FAIL`, `skew ≈ 0`)
     2. Gaussian pink noise `-3 dB/oct` (expected: `slope ≈ -3 dB/oct`, `skew ≈ 0`, `kurtosis ≈ 0`, `0` ringing peaks)
     3. Synthetic positive-skewed asymmetric N-wave crackle train (`>300 Hz`, expected: `skew > +0.5`, high kurtosis, burst rate matches exact Poisson lambda!)
     4. `18 Hz` infrasound overload + `80 Hz` sub (expected: `<25 Hz` infrasound gate **FAIL**)
     5. Hard-clipped sine (`flat_top_runs > 0`, expected: flat-top & true-peak **FAIL**)
     6. Single-sample click / step discontinuity (`step = 0.5`, expected: `slew FAIL` at exact timestamp!)
     7. Exponentially decaying `500 Hz` resonator (`T60 = 1.20 s`, `Q = 40`, expected: `T60 ≈ 1.20 s`, `Q ≈ 40`)
     8. Receding lowpass/Doppler broadband sweep (`4000 Hz → 400 Hz` over `3 s`, expected: strongly negative centroid drift `Hz/s`!)
   - Runs `--characterize` (and `--ref` where appropriate) on the **REAL Loft audio corpus** in `/Users/nicholasbardy/git/loft/out/`:
     - Serenity takeoff takes (`out/serenity-studies/takeoff-audio/`: `before-whirr`, `rocket-saturn`, `rocket-deep-seismic`, `3d-fdtd-seismic`, plus `3d-fdtd-seismic-full18s.wav` with `--sections 0:5,5:12.5,12.8:17.8` AND decoded AAC `3d-fdtd-seismic-volumetric.mp4`)
     - Real field Volcano recordings (`out/references/volcano_study/stromboli_eruption_48k.wav`, `lava_pops_48k.wav`) — also test `3d-fdtd-seismic` `--ref stromboli_eruption_48k.wav`!
     - Real Gorilla recordings (`out/references/gorilla_study/audio/*.wav`) + any 3D Loft audio stems in `out/audio_3d_loft/` if present
     - Car audio demos in `/Users/nicholasbardy/git/car_self_driving/vehicles/gallery_assets/demos/*.wav` if present!
   - Writes structured outputs to `/Users/nicholasbardy/git/loft/out/audio_audit_validation/`:
     - `v1_calibration.json` (predicted vs measured on all 8 synthetic ground-truth signals — explicitly highlighting ANY inaccurate metric!)
     - `v1_corpus.json` & `v1_report.md` (clean side-by-side tables + honest first-pass notes on what looked spot-on vs noisy/suspicious!).
4. Commit v1 cleanly on `feat/loft-audio-audit-utils` (`0 LOC` in `crates/`, never commit `out/`).
