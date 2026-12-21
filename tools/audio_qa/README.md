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
