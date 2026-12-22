# Helium Usefulness Critique — Loft Audio Audit Suite v1

Audited [v1_report.md](file:///Users/nicholasbardy/git/loft/out/audio_audit_validation/v1_report.md), [v1_corpus.json](file:///Users/nicholasbardy/git/loft/out/audio_audit_validation/v1_corpus.json) (32 files, 35 rows, 169.6 KB), [audit_audio.py](file:///Users/nicholasbardy/git/_wt/loft-audio-audit-utils/tools/audio_qa/audit_audio.py), and [characterize.py](file:///Users/nicholasbardy/git/_wt/loft-audio-audit-utils/tools/audio_qa/characterize.py).

**Verdict:** Layer 1 safety forensics (`TP`, `flat_tops`, `<25 Hz`, slew timestamp, section `Δ LU`, AAC regression) are already trustworthy and sharp. Layer 2 diagnostics suffer from **cry-wolf gating (5/35 pass)**, **contradictory units/definitions**, **reference leakage below 25 Hz**, and **unbounded curve fits** that actively mislead an AI sound designer.

---

## 1. What Actually Worked (Keep!)

- **True peak + flat-top runs (`true_peak_bs1770`, `flat_top_runs`)**: Caught every clipped field reference (`stromboli +0.02 dBTP / 2`, `lava_pops +0.08 / 623`, `rock_crumble +0.47 / 284`, `ground_crash -0.51 / 0`) with **0 false positives** across all 16 Loft 3D stems (`-2.06` to `-3.17 dBTP`) and all 5 takeoff renders (`-1.45` to `-2.16 dBTP`).
- **Speaker-safety infrasound gate (`<25 Hz`)**: Cleanly separated `before-whirr` (`7.63%`), `volcano_caldera_3d` (`5.64%`), `stromboli` (`29.45%`), `ground_crash` (`13.57%`), and `rock_crumble` (`13.63%`) from clean masters (`3d-fdtd-seismic` `0.20%`, `gorilla_nostril_grunt_3d` `0.16%`, `drift_monster` `1.56%`).
- **Section loudness jump (`lufs_delta_lu`)**: Nailed the jarring **`+13.2 LU`** jump in `3d-fdtd-seismic-full18s.wav[12.8-17.8s]`. Promote this to automatic short-term loudness checking even without manual `--sections`.
- **Sample-exact slew forensics (`max_slew_frame`)**: Hit the calibration click on exact frame `48037`, caught `rock_crumble` (`1.0188`, `1240` frames), and cleared `3d-fdtd-seismic` (`0.1031`), `gorilla_nostril_grunt_3d` (`0.167`), and `drift_monster` (`0.146`).
- **Active-RMS codec regression (`--ref` on same-source MP4)**: `3d-fdtd-seismic-volumetric.mp4` vs `takeoff-clip.wav` scored **`0.85 dB` log-STFT, `r = 0.99998`, zero `≥3 dB` band deltas**. Rock-solid AAC gate.
- **Spectral centroid + band share + sub/mid/high stereo correlation**: Cleanly contrasted `3d-fdtd-seismic` (`182 Hz`, `0.38%` presence, sub corr `0.98`) against `rocket-ignition-crack` (`1181 Hz`, `12.9%` presence) and `before-whirr` (`547 Hz`, `8.1%` presence, `7.63% <25 Hz`).
- **`ringing_peaks` as a diagnostic**: Caught `before-whirr`'s static chord (`147 Hz +34.0 dB` tail, `330 Hz +14.7/+31.3 dB`) **and exposed a genuine shared 3D cavity mode** (see §2).

---

## 2. What Failed, Caused False Alarms, or Added Clutter

### A. Why `16/16` Loft Stems Failing `ringing` Breaks Trust (and the Real Bug It Actually Found)
`audit_audio.py:143–146` hard-fails every narrow peak `>10 dB` regardless of sound type, harmonicity, or motion. That mixes **three completely different phenomena** into one red `FAIL`:
1. **Unintended synth/cavity whine (REAL BUGS):**
   - `before-whirr-takeoff-5s.wav`: static `147.0 Hz (+34.0 dB tail)` and `330.0 Hz (+14.7 active / +31.3 dB tail)`.
   - **Corpus discovery:** **14/16 `*_3d.wav` stems** share a narrow peak inside `680–725 Hz` — ALL **9/9 `gorilla_*_3d`** (`683–716.5 Hz`, `+10.3` to `+18.4 dB`, even unvoiced `gorilla_heavy_breath_3d` at `713.5/715.0 Hz`!) and ALL **4/4 `obsidian_*_3d`** (`691.0–692.5 Hz`, `+20.8` to `+27.2 dB`, even `obsidian_heavy_thud_3d`!), plus `opera_aria_3d` (`724.0 Hz`, `+23.4/+36.1 dB`). Do **not** blindly raise the threshold and hide a baked FDTD grid/box mode!
2. **Intentional pitched content:** `human_singing_3d` (`261.5 Hz = C4, +48.3 dB`, `220 Hz = A3`), `opera_aria_3d` (`392 Hz = G4, +28.9 dB`, `220 Hz`), `analog_dance_partner` (`256.5 Hz`), `drift_monster` (`1251.5 / 1931 Hz`), and `[0-5s]`/`[5-12.5s]` of `full18s` (`843–856 Hz`).
3. **Field-recording texture:** `real_gorilla_chest_beat` (`945.5 Hz +15.3 dB`), `rock_crumble` (`61.5 Hz +14.1 dB` tail), `ground_crash` (`65.5 Hz +10.7 dB` tail).

**Fix:** Separate Layer 1 **safety** from Layer 2 **tonal warnings**. Classify every peak by:
- **Harmonic match**: is `f` within `±2%` of `k·F0` when `voiced_fraction >= 0.4`? (Suppresses singing/engine harmonics.)
- **Stationarity**: STFT track `drift_pct` & frame persistence across active+tail. (Catches locked `before-whirr` sines and FDTD box modes vs vibrato/RPM sweeps.)
- **Batch cross-stem flag**: if `≥3` unrelated stems in a run share a stationary peak within `±1.5% Hz`, flag **`shared_cavity_mode`** (would instantly pinpoint `~692–715 Hz`!).
- **Profile policy** (`--profile`, §3): `blast` fails sustained inharmonic peaks `>12 dB`; `voice`/`engine`/`ambient` warn unless inharmonic + stationary.

### B. Contradictory `--ref` Advice (`stromboli_eruption_48k.wav`)
`compare_to_reference()` (`characterize.py:276–305`) matches **broadband** RMS from `0 Hz` to Nyquist. Comparing clean `3d-fdtd-seismic-takeoff-5s.wav` (`0.20% <25 Hz`) against raw un-HPF'd field `stromboli_eruption_48k.wav` (`29.45% <25 Hz`, `0.0034%` at `1.8–8 kHz`, `+0.02 dBTP` clipped) causes **three compounding errors**:
1. **Direct safety contradiction**: tells the agent `"-21.7 dB short in <25 Hz infrasound"` against Layer 1's `<2.5%` gate.
2. **RMS tilt from infrasound**: Stromboli's `29.45%` `<25 Hz` steals **`1.51 dB`** from every audible band. Re-normalizing inside `>25 Hz` flips `50–120 Hz` punch from **`+1.35 dB` excess** to **`-0.15 dB` (exact match)**, shrinks `120–400 Hz` from `+3.67` to `+2.16 dB`, and shifts `25–50 Hz` from `-2.29` to `-3.80 dB`.
3. **Noise-floor division + unaligned envelope**: `powers[:, i].max() >= 1e-4` (`characterize.py:296`) lets a `0.0034%` reference denominator produce **`+20.5 dB` excess in crackle** even though candidate only has `0.38%`! And `envelope_correlation = -0.628` compares an unaligned 5 s clip against the first 5 s of an 18.9 s eruption.

**Fix:** Split `--ref` into `--ref-mode codec|style`.
- `codec`: raw full-band match (MP4 vs WAV, zero tolerance changes).
- `style` (default for different filenames/durations): apply a **zero-phase 4th-order Butterworth `30–16000 Hz` speaker-safe bandpass** to *both* signals before RMS matching and STFT/band deltas; exclude `<25 Hz` from style advice (report only as `ref_safety_note: "raw ref has 29.5% <25 Hz, excluded"`); require `min(cand, ref) >= 0.1%` (or clamp floor at `-30 dB` relative) before emitting `±dB` text; suppress `envelope_r` unless duration ratio is within `0.8–1.25×` and onset-aligned.

### C. Redundant, Conflicting, or Broken Metrics to Prune or Fix
- **Conflicting roughness (`r = 0.501`!):** Top-level `modulation_roughness_20_120hz` (`spectral_metrics.roughness_band`) and `characterization.modulation.20_120hz` disagree by **2× on `gorilla_growl_3d` (`0.335` vs `0.695`)** and **6× on `rock_crumble` (`0.675` vs `0.115`)**. Keep **one** canonical definition (normalized Welch band power of Hilbert envelope) and delete the duplicate.
- **Hardcoded global `crest 7..16.5 dB` fails great dynamic audio**: rejects `3d-fdtd-seismic-full18s` (`18.59 dB`), `ground_crash` (`18.56 dB`), and `real_gorilla_chest_beat` (`25.00 dB`). Move from universal safety gate to per-profile advisory target.
- **`max_slew > 0.24` conflates clicks with crackle/sibilance**: `opera_aria_3d` (`0.513`, `n=660`), `rocket-ignition-crack` (`0.466`, `n=1349`), and `lava_pops_48k` (`0.295`, `n=21`) fail alongside single-sample clicks. Add **`click_isolation_ratio`** (`|Δx| / local_median(|Δx|, ±5 ms)`) so isolated discontinuities (`ratio > 12`, `n < 10`) `FAIL` as clicks while bright crackle/vocals `WARN` as hot HF transients.
- **Broken `t60_s` extrapolation**: `8/29` fits exceed **`2× clip duration`** (`analog_dance_partner 231.2 s / 8 s, R²=0.005`; `drift_monster 165.8 s / 8 s, R²=0.025`; `stromboli 167.3 s / 18.9 s, R²=0.205`); `22/29` have `R² < 0.9`. Gate on `R² >= 0.75` and `t60_s <= 2 * duration_s`, else emit `null`.
- **Broken `burst_count` on continuous beds**: `lava_pops_48k.wav` reports **`1` burst over `15.0 s`** because `4 * median(env)` swallows pops beneath the rumble. Replace global median with a **`200 ms` local median threshold** on the high-pass envelope.
- **Flaky `attack_ms` & `slope_db_oct`**: `attack_ms` hits `1051–1570 ms` whenever an early ripple passes `0.25 * max` (`gorilla_hoot`, `real_gorilla_chest_beat`, `full18s`). Time the rise of the **loudest crest** (or P90 slope in dB/s). Suppress `slope_db_oct` when `flatness < 0.001` (tonal spectra bias slope to `-16 dB/oct`).
- **JSON bloat & redundant fields (4.8 KB/row)**: `bands_pct`, `ringing_peaks`, and `mono_fold_notch_db` are duplicated verbatim at top level and under `characterization`. `active_crest_db` vs `whole_file_crest_db` (`r = 0.992`), `rolloff85` vs `centroid` (`r = 0.969`), and `pressure_full.kurtosis` vs `pressure_gt300.kurtosis` (`r = 0.859`) are redundant. Round floats to 2–3 decimals (~60% smaller JSON).
- **Drop/hide uninformative raw stats**: `pressure_full.skewness` (dominated by pauses/bass), `resolution_limited` `q_est` (38/60 active peaks hit the Welch floor — emit `q_lower_bound` or `null`!).

### D. High-Leverage Missing Perceptual Metrics
1. **Stationarity / Drone Index (`0..1`)**: mean frame-to-frame log-STFT flux inverse + % frames dominated by the same `±1%` tonal bins. Instantly separates static FM buzz/stuck oscillators (`before-whirr`) from living, breathing motion (`3d-fdtd-seismic`, `gorilla_nostril_grunt_3d`, `stromboli`).
2. **Band-Specific Dynamic Range (`dyn_lu_by_band`: sub/mid/hi)**: P95−P10 of `100 ms` RMS per band (dB). Tells an agent *where* punch lives vs what got squashed by a limiter.
3. **Effective HF Crackle & Air (`hf_body_db`, `crackle_rate_hz`)**: `1.8–8 kHz` and `8–16 kHz` energy in dB relative to `50–400 Hz` body (much easier to reason about than `0.0034%` vs `0.38%`!), plus local-median-adapted crackle rate & positive-pressure skew.
4. **Automatic Short-Term Loudness Jump (`max_st_jump_lu`, `lra_lu`)**: 3 s sliding BS.1770 jump & loudness range so `+13.2 LU` montage bugs fire **without** passing `--sections`.

---

## 3. Concrete v2 UX, Profiles & Schema Redesign

### CLI Presets (`--profile`)
| Profile | Intended Audio | Ringing Rule | Crest Target (Warn) | Infrasound `<25 Hz` | Slew / Click |
|---|---|---|---|---|---|
| `general` (default) | Unknown / mixed | Warn if stationary + inharmonic `>12 dB` | `6–20 dB` | `≤2.5%` fail | Click fail, dense warn |
| `blast` | Explosions, rockets, seismic, volcano | **Fail** stationary peak `>12 dB` | `8–18 dB` | `≤2.5%` fail | Click fail, crackle `≤0.5` |
| `voice` | Creatures, singing, breath, foley | Suppress `±2%` harmonics of `F0`; **warn** inharmonic stationary `>12 dB` | `8–22 dB` | `≤2.5%` fail | Click fail |
| `engine` | Vehicles, drift, turbines | Suppress tracked `F0` orders; **warn** static non-tracking lines `>14 dB` | `6–16 dB` | `≤2.5%` fail | Click fail |
| `ambient` | Beds, rain, caldera wind | **Fail** stationary tonal line `>10 dB` | `5–18 dB` | `≤2.5%` fail | Click fail |

Add `--ref-mode auto|codec|style` (`auto` picks `codec` when duration ratio is `0.95–1.05×` and active correlation `>0.95`, else `style` in `30–16000 Hz`). Add `--full` only for raw diagnostics; default output fits in **4 crisp lines per file**:

```text
3d-fdtd-seismic-takeoff-5s.wav [blast]  PASS  (0 fail, 0 warn)
  Safety : TP -2.16 dBTP | LUFS -13.8 | <25Hz 0.20% | Clicks 0 (max 0.103) | L/R 0.90 (sub 0.98) | Notch 3.1 dB
  Feel   : cent 182 Hz | body-to-crackle -19.5 dB | drone 0.18 | dyn sub/mid/hi 9.2/11.4/14.1 dB | maxΔLU 1.8
  vs ref : [style 30-16kHz, Stromboli] mid +6.8 dB, 25-50Hz -3.8 dB, punch -0.2 dB (raw ref 29.5% <25Hz ignored)
```

### Lean v2 JSON (~1.2 KB/row, zero duplication)
```json
{
  "label": "before-whirr-takeoff-5s.wav",
  "profile": "blast",
  "safety_pass": false,
  "fails": ["infrasound_<25Hz=7.63%>2.5%", "stationary_tone=147.0Hz(+34.0dB,drift=0.2%)"],
  "warns": ["crest=19.1dB>18", "drone_index=0.71"],
  "safety": { "tp_dbtp": -1.79, "flat_tops": 0, "dc": 0.0, "subnormals": 0, "infrasound_pct": 7.63,
              "max_slew": 0.159, "click_count": 0, "click_t_s": null, "lr_corr": 0.77, "mono_notch_db": 2.39 },
  "loudness": { "lufs": -17.9, "lra_lu": 6.4, "max_st_jump_lu": 3.1, "active_crest_db": 19.1 },
  "bands_pct": { "lt25": 7.63, "b25_50": 25.04, "b50_120": 18.31, "b120_400": 29.93, "b400_1800": 10.24, "b1800_8k": 8.10, "gt8k": 0.74 },
  "perceptual": { "centroid_hz": 546.7, "rolloff95_hz": 2900, "drift_hz_s": -167.0, "drone_index": 0.71,
                  "dyn_db": { "sub": 8.4, "mid": 7.1, "high": 9.8 }, "hf_rel_body_db": -8.2, "crackle_hz": 12.4,
                  "mod_4_20": 0.022, "mod_20_120": 0.115, "f0_hz": null, "hnr_db": -0.2, "t60_s": null },
  "tones": [{ "hz": 147.0, "prom_db": 34.0, "drift_pct": 0.2, "harmonic": false, "res_limited": true, "kind": "stationary_whine" }],
  "ref": null
}
```
(Optional batch footer: `"shared_modes": [{"hz": 713.0, "stems": 9, "note": "likely shared FDTD cavity mode"}]`.)
