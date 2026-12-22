# Helium Signal-Processing & Mathematical Accuracy Critique — Audio Audit v1

Audited: `tools/audio_qa/{characterize,audit_audio,validate_audit_corpus}.py`, `out/audio_audit_validation/v1_{calibration,corpus}.json`, `v1_report.md`.
All numerical diagnoses below were verified directly against the v1 code and waveforms.

## 1. Diagnosed Estimator Bugs, Biases, and Misleading Outputs

1. **`ringing` / `q_est` window-broadening cap (`characterize.py:86-116`)**
   - `nperseg=24000` (0.5 s at 48 kHz, `Δf=2.0 Hz`) uses Welch's Hann window, whose exact −3 dB FWHM is `1.4411·Δf = 2.882 Hz` (capping 500 Hz `Q` below `173.5`). Zero-padding (`nfft=4*n`) only interpolates the broadened mainlobe.
   - Slow 500 Hz decay (`T60=1.2 s`, Lorentzian FWHM `1.832 Hz`, true `Q=272.88`) smears to `4.316 Hz` → `Q=115.77` (**−57.6%**). Fast `Q=40` (`FWHM=12.50 Hz`) reads `13.792 Hz` → `Q=36.25` (**−9.4%**). Pure 440 Hz sine reads `bw=2.936 Hz`, `Q=149.86`.
   - Neither quadrature (`sqrt(4.319²−2.882²)=3.217 Hz`, +76%) nor linear (`4.319−2.882=1.437 Hz`, −22%) deconvolution recovers `1.832 Hz` because Hann² * Lorentzian is neither Gaussian nor Lorentzian.
   - `resolution_limited` checks `width <= 3·sr/min(n, len)`: on `Q40` (`active=5760`), the cutoff evaluates to `25 Hz`, falsely flagging a resolved `13.8 Hz` peak. Hard `width > 30 Hz` drops lower-Q modes (`Q=20` at 1 kHz has `FWHM=50 Hz`), and `30 Hz` dedup hides beating pairs.

2. **`ringing` gate, median floor & harmonic blind spot (`characterize.py:93-112`, `audit_audio.py:117-149`)**
   - Flags **16/16 Loft stems** because it cannot distinguish intentional musical notes, vocal harmonics, or engine orders from parasitic ring (`human_singing_3d` `+48.3 dB`, `opera_aria_3d` `+28.9 dB`).
   - Decimated 242 Hz median (`db[::4]`, kernel 121 bins) drops faster than odd-harmonic roll-off, while `p.max()*1e-6` (−60 dB relative) admits near-inaudible partials: on `Hard clip`, `1320 Hz` (`−19.51 dB`, `+47.22 dB` prom) beats `440 Hz` (`−6.60 dB`, `+47.03 dB`) and `6600 Hz` (`−48.45 dB`) gets `+46.59 dB`.
   - `tail_ringing` on `before-whirr` jumps `+14.7 → +34.0 dB` at 147 Hz even though peak power *dropped* `−38.7 → −40.6 dB` (broadband floor decayed faster than the note).

3. **`_crackle` burst detection & HPF boundary ring (`characterize.py:203-213`)**
   - `lava_pops_48k.wav` reports `burst_count=1` in 15.0 s: the 300 Hz HPF keeps the low-mid lava bed (`median=0.12716`, `max=0.52645`, `max/med=4.14` or 12.3 dB), placing `floor = max(4·med, 0.1·max) = 0.50864` at **96.6% of max**.
   - `0.1·env.max()` suppresses every legitimate crackle >20 dB below a single loud transient.
   - `distance=5 ms` merges Poisson arrivals (`E[merges] = 82·(1−e^(−8·0.005)) = 3.22`, observed `82 → 79`).
   - `padlen=min(len−1, 15)` on a 4th-order Butterworth HPF injects a `0.01160` boundary transient at sample 36 on `18+80 Hz` (interior RMS `5.42e-6`, a **2,140× spike**), causing false `burst_count=1`, `skew=35.97`, `kurtosis=2213.35`.
   - Zero-phase 300 Hz HPF ringing cancels asymmetry in oscillatory pops (`lava_pops` HF skew `−0.015`, `rock_crumble` `−0.066`).

4. **`_envelope` unvalidated `t60_s` & `attack_ms` (`characterize.py:160-191`)**
   - Fits OLS directly to raw 10 ms RMS from `argmax` to the first `−35 dB` crossing with **no Schroeder backwards integration, no monotonicity gate, no `R²` gate, and no duration cap**.
   - Stationary beds dipping late extrapolate absurd decays: `analog_dance_partner` `231.17 s` (`R²=0.005`), `drift_monster` `165.78 s` (`R²=0.025`), `stromboli` `167.31 s` (`R²=0.205`). Scripted fades mimic reverb (`before-whirr` `7.29 s`, `R²=0.97`).
   - `attack_ms` sets `front = env[:crests[0]]` (`height≥0.25·max`, `prom≥0.1·max`), spanning `1.2–1.6 s` on slow builds / multi-event clips (`3d-fdtd-full18s`: `1208 ms`, `stromboli`: `1431 ms`), while collapsing sharp starts to `0.0 ms`.

5. **`_pitch` jitter inflation, unvoiced rumble & HNR lag bias (`characterize.py:216-247`)**
   - `jitter_cv_pct = 100·std(f0)/mean(f0)` measures melody/glides/octave jumps (`human_singing_3d`: `35.0%`, `opera_aria_3d`: `41.7%`, `analog_dance_partner`: `72.6%`), **not** cycle-to-cycle jitter (typically 0.2–1.5%).
   - Searching lags down to `25 Hz` labels sub-bass engine rumble (`47–74 Hz`) as voiced (`vf=0.89–0.94`).
   - `scores.append(float(b))` stores the *uninterpolated* autocorrelation peak: for `440 Hz` (`i=109, d=0.0911`), raw `b=0.999986` yields `48.63 dB` while the interpolated peak hits the `60.0 dB` clamp (`r ≤ 1−1e-6`).
   - When `len(rates)<3`, `f0_hz` becomes `None` while `vf=1.0` and `hnr_db=60.0` still populate (`Q40`). Rectangular frames + fixed `0.95` threshold permit octave flips on real voices.

6. **`_timbre`, `_moments`, `modulation` (`characterize.py:124-154, 194-200, 255-263`)**
   - `slope_db_oct` runs ungated on tones (`440 Hz`: `−1.66 dB/oct`, `500 Hz` decay: `−8.50`, `Q40`: `−13.00`), fitting sidelobe leakage and the `1e-12` clamp. Linear `df=20 Hz` bins give `3000–6000 Hz` **151 bins** vs **3 bins** in `60–120 Hz` (**50:1 leverage skew**).
   - `centroid_drift_hz_s` weights `−34 dB` tail frames equally with `0 dB` peaks; `n=0.05·sr` quantizes rolloff to 20 Hz (`460 Hz` for `440 Hz` sine) and drops short-clip end frames (`t <= (len−n/2)/sr`).
   - `_moments` includes silence/pauses, scaling kurtosis with `T / T_active` (`Single click`: `143,995`; `3d-fdtd-full18s`: `14.77` vs `1.11` for its 2.5 s excerpt).
   - `modulation` computes broadband Hilbert without carrier-band isolation or reflect padding: `18+80 Hz` yields `20_120hz=0.104` from pure two-tone beating. (Scaling check: `10 Hz` AM `m=0.5` accurately returns `0.1251` on both `0.3 s` and `3.0 s`.)

7. **`compare_to_reference` (`characterize.py:268-297`)**
   - `env[0][:n], env[1][:n]` truncates with **zero lag alignment**: shifting an identical burst inside an active span destroys `env_r`, explaining `3d-fdtd-takeoff-5s` vs `stromboli` `env_r=−0.628`.
   - Fixed `1e-10` floor applies identically to silent/AAC-cutoff bins and tiny denominators (`stromboli` has `0.0034%` in `1.8–8 kHz`), producing `+20.5 dB` / `+19.3 dB` deltas on minimal absolute energy.
   - Whole-band active-RMS normalization tilts every band down when the reference carries excess infrasound (`stromboli`: `29.45% <25 Hz`). `sm.stft` uses uncalibrated magnitude scaling before the fixed floor.

8. **Layer 1 delivery gates (`audit_audio.py:86-152`)**
   - `subnormals` flags pure float64 `e^(−αt)` tails below `float32.tiny` (`1.175e-38`, `−758 dBFS`): `Q40` fails with `39563` samples.
   - `max_slew > 0.24` is frequency-dependent: a clean `12 kHz` sine at `−3 dBFS` has `|Δx|=1.11`. `opera_aria_3d` (`0.513`, `n=660`) and rockets fail legitimately steep HF energy.
   - `lr_corr < 0.2` penalizes normal uncorrelated stereo ambience/reverb (theoretical mono loss `3.01 dB`). `1/3`-octave summed `mono_notch_db` dilutes deep narrowband phase notches.

## 2. Concrete Mathematical Fixes for v2

1. **Decoupled Q Estimation & Harmonic-Comb Classification (`ringing`)**
   - For each candidate peak `f_p`, isolate the mode via zero-phase narrowband bandpass (`BW ≤ min(0.1·f_p, 40 Hz)`, clamped to neighbor spacing) and fit decay rate `α` from the **time-domain Hilbert log-envelope** (verified: recovers **`Q=272.88` exactly** on `T60=1.2 s`). Use Prony/ESPRIT (Hankel SVD) when modes overlap or decay in `<0.2 s`. If only spectral FWHM is available, require `T ≥ 4·Q_target/f_lo` and return `q_est=None` when `BW < BW_Hann(T)`.
   - Use an **octave-scaled median floor** (`±0.25 oct`) plus an energy relevance floor (`level ≥ p_max − 35 dB` or dB(A)-weighted).
   - Estimate `F0` and comb support: classify peaks at `k·F0 ± tol` (`k=1..16`, `≥3` supported harmonics) as `class="harmonic"` (informational), reserving `ringing` failures for isolated parasitic/non-harmonic modes. Evaluate `tail_ringing` on **absolute level** relative to active RMS (`level_tail − level_active`), not prominence over a dropping floor.
   - Replace `30 Hz` bounds with relative-Q bounds (`Q ≥ 8`) and `max(3·Δf, 0.02·f)` peak separation; fix `resolution_limited` to `width <= 2.0·BW_Hann(T_eff)` with `BW_Hann = 1.4411·sr/T_eff`.

2. **Band-Specific HF Flux & MAD Burst Detector (`_crackle`)**
   - Fix HPF padding to `padlen = min(len−1, 3*sos.size)` (or reflect-pad `0.05 s` and trim) so `18+80 Hz` yields `0` bursts and `|skew| < 0.05`.
   - Split bursts into sub (`<250 Hz`), mid (`250–1500 Hz`), and HF crackle (`≥1.5 kHz`). On HF, compute **log-compressed positive spectral flux**: `SF[t] = mean_f max(0, log1p(γ·|Z[t,f]|) − log1p(γ·|Z[t−1,f]|))` (`nperseg=512`, `hop=128`), thresholded robustly at `θ = median(SF) + 4·1.4826·MAD(SF)` with `prom ≥ 3·MAD` and **no `0.1·max` suppression**. (Verified on `lava_pops_48k`: **`1 → 23` bursts, `1.53/s`**.)
   - Report refractory-configurable `burst_count` (`2 ms` synthetic impulse mode, `15 ms` reverberant pops), **active-span-only moments** (`core` frames above `−35 dBFS`), and HF **envelope skewness** (`skew(log(env_HF))`) alongside pressure skewness.

3. **Schroeder Backwards-Integrated T60 with Monotonicity Gating (`_envelope`)**
   - Compute `EDC(t) = 10·log10(∫_t^T x²(τ) dτ / ∫_0^T x²(τ) dτ)` from the peak transient onset with Lundeby noise-floor truncation. Fit `T20` (`−5..−25 dB` × 3) and `T30` (`−5..−35 dB` × 2).
   - Return `t60_s = None, fit_r2 = None` if ANY fails: `R² < 0.95`; smoothed RMS rises `> +3 dB` in any `50 ms` sub-window inside the fit span; dynamic drop `< 20 dB` (`T60 > 3 × clip_duration`); or `|T20 − T30|/T30 > 0.25`.
   - Anchor `attack_ms` to the **global peak event** (backward search from `argmax(env)` to last minimum `≤ 0.05·peak`, sub-sample interpolated 10→90% rise); report `first_onset_attack_ms` separately.

4. **Consistent Pitch, Local Jitter & Interpolated HNR (`_pitch`)**
   - Record **interpolated** autocorrelation peak height `b_interp = b − 0.25·(a−c)·d`. Flag `hnr_saturated=True` (or `None`) when `r ≥ 1−1e-5`. Set `f0_hz = jitter_local_pct = None` whenever `len(rates) < 3` or `voiced_fraction < 0.5`; rename unvoiced `hnr_db` to `periodicity_db`.
   - Raise default voiced `f0_min_hz` to `65 Hz` (configurable for sub-bass engines) and use YIN/CMND or Hann-windowed normalized ACF to suppress octave flips.
   - Replace global `std/mean` with **local jitter** (`RAP` / `mean |T_i − T_{i−1}| / mean(T)` across adjacent voiced frames within `0.15 oct`); report `pitch_span_semitones` separately.

5. **Log-Weighted Timbre, Aligned Reference Comparison & Layer 1 Refinements**
   - Gate `slope_db_oct` behind `flatness ≥ 0.02` and fit OLS over **1/3-octave integrated bands** (equal 3 points/octave leverage). Use energy-weighted OLS (`w_t = E_t/ΣE_t`) for `centroid_drift_hz_s`.
   - In `compare_to_reference`: (a) align via **normalized cross-correlation of log-RMS envelopes** (`±min(2 s, 0.5·min_len)`), reporting `envelope_correlation_aligned` and `best_lag_ms`; (b) use **floor-regularized band deltas** `10·log10((P_cand + ε)/(P_ref + ε))` with `ε=1e-4` and mark bands `<1e-3` on both sides `uninformative`; (c) normalize on **passband RMS** (excluding `<25 Hz` and above common cutoff); (d) use relative floor `max(1e-6·peak, 1e-8)` in `log_stft_distance_db`.
   - Layer 1: check `subnormals` after float32 quantization (`≥ −140 dBFS` only); replace raw `|Δx|>0.24` with local **second-difference / LPC residual outlier ratio** (`|Δ²x[n]| / median_local(|Δ²x|) > 12`); downgrade `lr_corr < 0.2` to a warning unless `1/12`-octave `mono_fold_notch_db > 6 dB`.

## 3. Required Adversarial Calibration Tests for v2

| Fixture | Construction | Analytical Pass Criteria |
|---|---|---|
| **Time-shifted reference** | `200 ms` burst at `t=0.1 s` vs identical burst at `t=0.55 s` (pilot anchor preserves pre-roll) | `log_stft_distance_db < 0.05 dB`, `|band_delta_db| < 0.1 dB`, `env_corr_aligned > 0.99`, `best_lag_ms = +450 ± 10`. |
| **Pink noise + single click** | 5 s Gaussian pink (−20 dBFS) + 1-sample `+0.4 FS` click at `t=2.317 s` | Outlier detector hits exact sample `111216`; `ringing_peaks == []`; `slope = −3.01 ± 0.25`; HF burst count `== 1`; `t60_s is None`. |
| **Chord vs 60 Hz hum vs comb** | (a) C-major triad (`+6` harmonics each); (b) pink + `60 Hz` (`+15 dB`); (c) impulse → feedback comb (`τ=13 ms`, `g=0.92`) | (a) All `harmonic` (0 ring failures); (b) `60 Hz ± 0.5 Hz` flagged; (c) modes spaced `76.9 ± 1 Hz` with `Q` within `±15%` of `π f τ / (−ln g)`. |
| **HF bursts over sub-bass bed** | `30+55 Hz` rumble (`−6 dBFS`) + 25 Poisson `2.5–6 kHz` `2 ms` pops (`−18 dBFS`) | Bed produces `0` false bursts; HF flux recovers `25 ± 2` bursts; `18+80 Hz` yields `0` bursts and `|HF skew| < 0.1`. |
| **Continuous fluctuating bed** | 8 s modulated bandpass noise (`±4 dB` drift) + `50 ms` fade-out | `t60_s is None` and `fit_r2 is None` (never extrapolate `>3×` duration). |
| **High-Q ring-down + quiet tail** | `500 Hz` damped sine, `T60=1.2 s` (`Q=272.9`) & `2.5 s` (`Q=568.5`), padded to `4 s` | `T60 ± 2%`, `Q ± 5%` (Hilbert/Prony), `subnormal_samples == 0`, `hnr_saturated == True` or `hnr_db > 50`. |
| **Vocal glide/vibrato vs jitter** | (a) `220→440 Hz` sweep + `5.5 Hz ± 0.5 st` vibrato; (b) `220 Hz` pulse train, `1.0%` period jitter | (a) `jitter_local_pct < 0.2%`, `pitch_span_semitones = 12.0 ± 0.5`; (b) `jitter_local_pct = 1.0 ± 0.25%`. |
| **Clean 12 kHz & AAC cutoff** | `12 kHz` sine at `−3 dBFS`; and `cand = ref` lowpassed at `16 kHz` | `12 kHz` passes click gate; `>16 kHz` marked `uninformative`, active bands `|Δ| < 0.2 dB`. |
| **Narrow anti-phase vs wide stereo** | (a) Pink + `1 kHz` (`Q=10`) inverted in R; (b) uncorrelated stereo pink | (a) `1/12`-oct `mono_fold_notch_db > 15 dB` (fail); (b) `mono_fold_notch_db = 3.0 ± 0.8 dB` (pass/warn only). |
