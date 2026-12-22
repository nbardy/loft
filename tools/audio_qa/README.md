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

### Stage 1 audit and characterization

Run from the checkout root with cached NumPy and SciPy. The CLI uses local
`ffmpeg` for gated integrated loudness and `ffprobe` plus `ffmpeg` for the
first AAC stream. WAV supports PCM16/24/32 and IEEE float32. No network or GPU required.

```bash
uv run --offline --with numpy --with scipy python tools/audio_qa/audit_audio.py mix.wav film.mp4
uv run --offline --with numpy --with scipy python tools/audio_qa/audit_audio.py --characterize --ref field.wav --json take.wav
uv run --offline --with numpy --with scipy python tools/audio_qa/audit_audio.py --sections 0:5,5:12.5,12.8:17.8 film.wav
~/.local/bin/agent-build --cpu-cores 1 uv run --offline --with numpy --with scipy python tools/audio_qa/validate_audit_corpus.py
uv run --offline --with numpy --with scipy python tools/audio_qa/test_characterize.py
```

**Layer 1** returns one row per file or requested interval. Exit 0 means all
rows passed, 1 means a gate failed, 2 indicates an input or usage error.
`--json` emits an array even on gate failure. Nonfinite samples end that row
with counts and failures. Missing measurements use JSON null. Adjacent
sections in argument order carry a signed `lufs_delta_lu` and a warning for
absolute jumps above 8 LU. Silence or less than 400 ms can leave LUFS
unavailable. Sample indices and times start at zero in each section.

The 4-phase BS.1770-5 Annex 2 true-peak estimate includes both filter tails.
Defaults are −1 dBTP, maximum step 0.24 FS, absolute DC below 0.002,
no subnormals or same-polarity runs of three samples at or above 0.975
magnitude, active crest 7–16.5 dB, L/R correlation ≥0.2, mono loss ≤10 dB
(80–4000 Hz), ≤2.5% below 25 Hz and ringing prominence ≤10 dB
(12 dB in the last two active seconds). These are screening heuristics.
Intentional notes, wide stereo and isolated impacts can fail. Inspect
`failures` and listen before making a delivery decision.

**Layer 2** adds `characterization` with `--characterize`. Call
`characterize(audio)` or `compare_to_reference(cand, ref)` from
`characterize.py` with `spectral_metrics.Audio(rate, samples)` in floating
full scale, shaped (frames, channels).

- The active span runs from the first to last 20 ms RMS block within 35 dB
  of maximum. Seven power shares use its rectangular DFT summed over ears,
  including DC and Nyquist. Stereo ILD is L minus R. Sub, mid and high
  split at 120 and 1800 Hz. Positive mono loss is worst supported fold
  cancellation, capped at 120 dB.
- Power centroid, 85/95% rolloffs, Wiener flatness, slope (60–6000 Hz)
  and centroid drift use 50 ms Hann spectra. Welch peaks from 60–8000 Hz
  need ≥8 dB over local median and ≤30 Hz half-power width. Q is peak Hz
  divided by that width. Widths up to three native bins
  are marked `resolution_limited` because taper and duration can dominate Q.
- 10–90% rise uses the first prominent crest reaching 25% of active peak
  on a 1 ms peak envelope. Effective T60 fits
  10 ms RMS levels from −5 to −35 dB after the peak. Inspect `fit_r2`.
  Whole-clip pressure moments include gaps. Above 300 Hz, count 1 ms RMS
  peaks ≥4× median and ≥10% of maximum with 5 ms separation. Burst crest
  compares maximum block RMS with the high-pass RMS.
- HNR uses normalized autocorrelation of the strongest channel in 100 ms
  frames. Median F0 and track CV require ≥3 frames with periodicity ≥0.7
  covering at least half the loud frames. CV includes pitch motion.
  Broadband Hilbert modulation is fractional envelope power, distinct from
  Layer 1's audible carrier-bank roughness.

**Layer 3** adds `comparison` independently via `--ref`. Each candidate or
section is compared with the active reference at the lower sample rate,
matched in RMS. Distance averages absolute differences of time-averaged
STFT power in dB across 256–4096 sample windows. Band deltas are candidate
minus reference in dB of power share (−100 dB floor). The summary highlights
differences ≥3 dB with ≥0.01% power on either side. Envelope correlation uses
overlapping 10 ms blocks from active onset without time stretching.

**Validation** writes `v1_calibration.json`, `v1_corpus.json` and
`v1_report.md` under `~/git/loft/out/audio_audit_validation/`. Override
the Loft output tree with `--root` and demo directory with `--cars`.
Check `misses` and `missing` even on successful execution. Case 7 uses
separate 500 Hz free decays for T60 = 1.20 s and Q = 40 because the two
quantities are linked. Validation measures files and leaves listening open.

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
