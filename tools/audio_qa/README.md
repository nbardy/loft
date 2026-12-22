# `tools/audio_qa/`

Scene-agnostic audio bake, finiteness, level-solving, and spectral QA tools for Loft scenes.

## `bake_driver.cjs` (Node.js, zero dependencies)

Extracted from `scenes/serenity_studies/sound/engine/{bake,check}.js` so any Loft audio scene can reuse:

- **Exit-69 backoff retry** (`runAgentBuild`): wraps `agent-build --gpu-share` with exponential backoff on queue timeout (exit 69, configurable via `BAKE_RETRIES`, `BAKE_BACKOFF_S`), reporting wall time, GPU queue wait, and net bake seconds.
- **`--omit-pass` prefix matching & WGSL validation** (`expandOmitPasses`, `scenePasses`, `validateScene`): expands exact pass names or prefixes (e.g. `ring` -> `ring_first`, `ring_second`, ...), validates every expanded module through `naga`, enforces `const PLACES` vs schedule `P` agreement, and applies later-wins deduplication on `--set k=v`.
- **`--check-finite` NaN/inf scanner** (`scanWav32f`, `scanRawF32`, `diagnoseFinite`): scans stereo IEEE float32 `.wav32f` and raw `.f32`/`Ring` buffers, pinpointing the exact sample/tick/channel/mode of the first non-finite value (and optionally re-running without `listen_end` to isolate `Push` -> `Ring` -> `Heard` -> `Carried`).
- **Log-secant & bisection `dial` root-finder** (`solveDial`, `measureWavMetrics`, `computeLufs`): solves a scene parameter (`knob`) to hit a target `low400_db` (20–400 Hz RMS over 0–6 s), BS.1770-4 gated stereo `lufs` / `lufs_0_5`, `rms03_db`, `roar_db`, `hit_db`, or `hit_over_rms03_db`.

### CLI Usage

```bash
# Pure-CPU unit self-test (exit-69 retry, prefix omit, NaN/inf scan, low400/LUFS, secant & bisect dial)
node tools/audio_qa/bake_driver.cjs self-test

# Scan .wav32f or raw .f32 / Ring dumps for NaN/inf (exits 1 if non-finite)
node tools/audio_qa/bake_driver.cjs check-finite path/to/stem.wav32f [Ring.f32 ...]

# Measure low400_db, BS.1770-4 LUFS, rms03_db, roar_db, hit_db on a stereo float32 WAV
node tools/audio_qa/bake_driver.cjs metrics path/to/stem.wav32f

# List compute passes and preview --omit-pass prefix expansion
node tools/audio_qa/bake_driver.cjs passes path/to/scene.loft --omit-pass ring --omit-pass listen

# Validate expanded WGSL modules with naga + check place-count agreement
node tools/audio_qa/bake_driver.cjs validate path/to/scene.loft

# Run a GPU bake via agent-build --gpu-share with retries and finiteness check
node tools/audio_qa/bake_driver.cjs bake path/to/scene.loft \
  --out out/stem.wav32f --tables out/tables.json --frames 908 \
  --set door=2 --omit-pass tap --check-finite

# Solve a knob with log-secant to match low400_db or LUFS (absolute dB or ref.wav32f+dB)
node tools/audio_qa/bake_driver.cjs dial path/to/scene.loft \
  --out out/solved.wav32f --tables out/tables.json \
  --knob roar_k --metric low400_db --target ref.wav32f+0 --method secant --tol 0.1
```

### JS API Contract (`require('./tools/audio_qa/bake_driver.cjs')`)

| Export | Signature | Notes |
|---|---|---|
| `runAgentBuild` | `(cmd, opts?) => {status, retries, backoffs, wall_s, queue_s, bake_s, stderr}` | Retries exit 69 with exponential backoff (`maxRetries`, `baseBackoffS`, `maxBackoffS`, injectable `spawnFn`/`sleepFn`). |
| `expandOmitPasses` | `(passesOrScenePath, patterns, opts?) => string[]` | Exact or prefix match; throws listing available passes unless `{optional: true}`. |
| `dedupeSets` | `(pairsOrTokens) => string[]` | Later-wins `--set k=v` flag list. |
| `validateScene` | `(scenePath, opts?) => {modules, places}` | Runs `loft show` + `naga` + `const PLACES` check. |
| `scanWav32f` | `(file, {samplesPerFrame}?) => {finite, non_finite_count, floats_checked, first}` | Scans stereo float32 WAV; reports first `{sample_index, channel, tick, time_s, value}`. |
| `scanRawF32` / `scanFloat32Array` | `(fileOrF32, {kind, frames, places, modes, ...}) => {finite, non_finite_count, first}` | Supports `f32`, `Push`, `Heard`, `Carried`, and `Ring` (`vec4u` re/im). |
| `measureWavMetrics` | `(fileOrStereo, {windowS, lufsWindowS}?) => {...}` | Returns `low400_db`, `low400_rms`, `lufs`, `lufs_0_5`, `rms03_db`, `roar_db`, `hit_db`, `hit_over_rms03_db`. |
| `computeLufs` | `(L, R, from?, to?, rate=48000) => number` | BS.1770-4 gated stereo loudness (48 kHz K-weighting). |
| `runBake` | `({scenePath, outWav, tablesJson, setTokens, omitPatterns, checkFinite, frames, ...}) => {...}` | End-to-end GPU bake with validation, retries, JSONL log, and finiteness check. |
| `solveDial` | `({knob, metric, target, method, lo, hi, init, tol, maxProbes, evaluate}) => {solved, achieved, error_db, bakes, probes}` | Scene-agnostic log-secant (`secant`) or geometric bisection (`bisect`) root-finder. |
| `residualDb` / `correlation` | `(a, b, len?) => number` | Waveform residual (dB re `b`) and Pearson correlation. |

## Python Spectral & QA Suite

### Stage 2 audit and characterization

Run from the checkout root. WAV inputs support signed PCM16/24/32 and IEEE
float32. FFprobe selects the first AAC stream. FFmpeg decodes it and supplies
EBU R128 loudness. No GPU or network required with cached dependencies.

```bash
uv run --offline --script tools/audio_qa/audit_audio.py --profile voice stems/*.wav
uv run --offline --script tools/audio_qa/audit_audio.py --profile blast --ref field.wav --ref-mode style --characterize --json take.wav
uv run --offline --script tools/audio_qa/audit_audio.py --ref mix.wav --ref-mode codec film.mp4
uv run --offline --script tools/audio_qa/audit_audio.py --sections 0:5,5:12.5,12.8:17.8 film.wav
~/.local/bin/agent-build --cpu-cores 1 uv run --offline --with numpy --with scipy python tools/audio_qa/validate_audit_corpus.py
~/.local/bin/agent-build --cpu-cores 1 uv run --offline --with numpy --with scipy python tools/audio_qa/test_characterize.py
```

Exit 0 means every interval passed safety. Exit 1 means a delivery failure
and 2 indicates an input or usage error. Warnings are advisory. The v2
`--json` object contains `rows` and `shared_modes`. Replace v1 array indexing
with `result["rows"][i]`. Each row holds `bands_pct`, `tones` and `stereo`
once. `--characterize` adds `characterization` in JSON and a pitch, decay
and burst line in text. Use `--json` for every warning. Unsupported values
are null. Indices are zero-based relative to each interval. Divide a frame
index by `sample_rate_hz` to recover seconds.

#### Safety and warnings

The four-phase BS.1770 Annex 2 true peak includes both reconstruction
tails. Fail on silence, nonfinite samples, stored float32 subnormals, peaks
above −1 dBTP, three-sample same-polarity runs at or above 0.975 FS, channel
DC magnitude ≥0.002, isolated clicks, supported mono loss >6 dB near
80–4000 Hz or >2.5% of power below 25 Hz. Computed float64 tails that
would become subnormal on float32 conversion generate export warnings.
`--max-tp`, `--max-infrasound` and `--max-slew` adjust the respective limits.

A click needs opposite steps both above 0.24 FS, curvature over 12 times
the ±5 ms median and fewer than ten local curvatures above half its size.
Other steep steps and L/R correlation below +0.2 merit review. Mono loss
uses 1/12-octave bands with ≥0.01% of total power. Start with pooled loss
and count deeper notches when loss exceeds 10 dB or cancellation exceeds
3.5 estimated standard errors under independent phases. ILD is left minus
right. Channel powers sum before normalization, including DC and Nyquist.

| `--profile` | Active crest target, dB | Stationary warning above, dB |
|---|---:|---:|
| general (default) | 6–20 | 12 |
| blast | 8–18 | 12 |
| voice | 8–22 | 12 |
| engine | 6–16 | 14 |
| ambient | 5–18 | 10 |

`--max-ring-db` overrides the prominence warning. The active span includes
all samples from the first through the last 20 ms RMS block within 35 dB
of the maximum. `max_st_jump_lu` is the signed largest absolute difference
between adjacent 3 s windows on a 100 ms grid. It needs 6 s. FFmpeg supplies
integrated LUFS and LRA. `--sections` also compares adjacent integrated
levels in argument order. Both jumps warn above 8 LU in magnitude.

#### Interpreting the measurements

- A 0.5 s Hann Welch scan keeps 60–8000 Hz lines within 35 dB of the
  strongest peak, ≥8 dB over the ±¼-octave median and apparent Q ≥8.
  Three distinct orders support a harmonic family. A stationary drone
  persists in at least half the active 200 ms frames with ≤1% drift.
  Unexplained rings need audition. Last-two-second lines must also clear
  −35 dB/Hz relative to active mean square. Q comes from a clean interior
  Hilbert log-envelope decay fit. Sustained tones have no fitted Q.
  A `shared_cavity_mode` needs three distinct input labels within ±1.5%.
  Supply independent stems together. Sections are excluded from clustering.
- Attack times the last 10–90% rise to the loudest crest. T60 extrapolates
  Schroeder reverse-integrated energy from −5 to −25 or −35 dB. Reject
  re-excitation, insufficient pressure decay, R² below .95, estimates over
  2.5× duration or T20/T30 disagreement above 25%. A clean fade can still
  mimic free decay.
- Centroid, energy-weighted drift, 95% rolloff, flatness and band P95−P10
  use 100 ms Hann windows. Sub/mid/hi split at 120 and 1800 Hz. Slope fits
  third-octave mean power density at flatness ≥.02. HF/body compares
  1800–8000 Hz with 50–400 Hz. Drone index combines stable dominant bins,
  inverse log spectral flux and persistent narrow lines. It ranges from
  zero to one and is a screening heuristic.
- Pressure moments use the active span. `pressure_gt300hz` measures signed
  pressure after a zero-phase high-pass with 50 ms odd reflection. Its
  burst count uses positive log spectral flux above 1.5 kHz, local 200 ms
  median plus 4.5 scaled MAD, and 15 ms separation. Sparse impulse trains
  use shorter windows and 1.5 ms separation. Rates use the entire interval.
  These are detected onsets. Echoes can split them and close pairs can merge.
- Pitch uses normalized autocorrelation of the strongest channel, 50 ms
  frames every 5 ms, 65–1000 Hz, parabolic interpolation and a 60 dB HNR
  ceiling. At least three frames and half the energetic frames must qualify.
  RAP is the mean absolute deviation of each central period from its local
  three-period mean divided by mean period. Skip gaps and jumps ≥0.15 octave.
  Use pulse intervals for sparse trains. Frame RAP is a tracking descriptor.
  `roughness_20_120hz` uses the existing carrier-bank Hilbert envelope Welch
  power normalized by summed squared mean envelopes, with a carrier floor.

#### Reference comparisons and validation

`--ref-mode auto` chooses codec for durations within 5% and active 10 ms
RMS correlation above .95. Override for constant envelopes. Codec preserves
the full-band v1 active-RMS match, original timing and −100 dB floor.
Style filters both signals with a zero-phase fourth-order Butterworth
30–16000 Hz bandpass limited by common Nyquist. Correlate log RMS over
±2 s or half the shorter clip, whichever is smaller. Positive lag means
the reference is later. Only crop correlated, comparable events. Suppress
timing scores outside a duration ratio of 0.8–1.25. Band deltas are
candidate minus reference after adding 0.0001 to each power share.
Exclude infrasound and unsupported bands from advice. The summary requires
≥3 dB difference and ≥0.1% on both sides. Log distance averages absolute
differences in time-averaged STFT power across five window sizes.

The validator runs 17 fixture families and measures the Serenity, Volcano,
Gorilla, Loft 3D and Car assets. It writes `v2_calibration.json`,
`v2_corpus.json` and `v2_report.md` under
`~/git/loft/out/audio_audit_validation/`. Existing v1 JSON supplies the
scoreboard. Override paths with `--root` and `--cars`. Calibration misses
or missing inputs return nonzero. Delivery failures in deliberately clipped
fixtures or field references are expected. Listening remains a separate gate.

### Existing tools

- `run_all.sh`: entrypoint for `test`, `qa`, and `fit`.
- `spectral_metrics.py`: WAV/AAC decoding, integrated LUFS, 4x true peak, band shares.
- `qa_gates.py`, `math_critic.py`, `fit_params.py`: physical-audio QA gates and parameter fitting.

## Roar comparisons

Run `uv run --script tools/audio_qa/roar_compare.py --help`. Supply
a reference WAV and the same time range for every take. Use `--also` for
additional candidates. Inspect the longest quiet gap alongside the pitch,
formant tracks and band energy. A room tail can mask a break in the dry
excitation, so compare a dry stem as well as a mix.

The alternative source models stay pinned to their performances. Inspect
`1d3ef9f7` for the silverback, `629f45eb` for the two-valve airway, and
`55750882` for the coupled folds and dry breath check. Each edits the same
voice entry point. The current renderer retains its existing voice IDs.
