# Loft Audio Tool Critique & `--cpu` `.loft`-Native Architecture (2026-12-06)

When an author instinctively reaches for raw Rust instead of `.loft`, that friction is a direct bug report on Loft as a tool. Building the 3D FDTD audio meta-engine (4 GOLD gorilla variations, clear-lyric opera baritone, volcano caldera) exposed **5 concrete tool critiques** and their fixes.

## The 5 Tool Critiques

1. **GPU-Only Execution Breaks Iteration (`--cpu` is mandatory):**
   - When external ML training jobs hold 100% of the M4 GPU for hours, `loft-runner` (WebGPU/Metal) cannot execute a `.loft` schedule interactively — yet baking 3 poses of `60×56×84` 3D FDTD on CPU takes only **~5 seconds**.
   - **Fix:** Support a first-class `--cpu` execution flag on the exact same `.loft` audio files so authors never duplicate Rust mirrors when the GPU is busy.

2. **`.loft` Should Be 500× Faster to Iterate Than Rust (`30 ms` vs `45 s`):**
   - Every gain/timing edit inside `audio_loft_3d.rs` cost a `30–55 s` release `cargo build` + `agent-build` queue wait, whereas `loft_passes::front()` compiles a `.loft` file in `< 30 ms` with zero Cargo.
   - **Fix:** Move grid/material parameters, pose knots, and gesture curves out of Rust `enum Scene` arms into real `.loft` files (`stdlib/audio/scenes/*.loft`) evaluated directly by `loft_eval::eval::Eval`.

3. **One Acoustic SDF Source of Truth (`.loft`, not WGSL + Rust mirrors):**
   - `gorilla_anatomy_3d.wgsl` was authored as raw WGSL and manually mirrored in Rust. Loft's core advantage is compiling `.loft` SDFs to *both* GPU (`loft-emit`) and CPU (`loft-eval`) from one file.
   - **Fix:** Support `custom_air(p, p0, p1)` evaluated straight from `.loft` via `loft-eval` alongside the fast built-in anatomies, moving toward one `.loft` anatomy module for both GPU and `--cpu`.

4. **Hybrid 3-Clock Pipelines (Parallel PDE + Serial ODE + Delivery DSP):**
   - Physical 3D audio spans three clocks: parallel 3D FDTD pose bake (`76.8–120 kHz`), serial 1-lane nonlinear glottal coupling (`~300k` sequential steps, 0.05 s on 1 CPU core), and `48 kHz` FFT pose convolution + stereo room + `24 Hz` `AudioSignals` visual sidecar.
   - **Fix:** Express scene specs and gesture curves cleanly in `.loft` (`audio_grid`, `audio_mix`, `audio_mode`, `pose_knot`, `voice_a`, `voice_b`, optional `thud_hit`), letting the generic runner execute the 3-clock pipeline on `--cpu` or `--gpu` without per-sound Rust code.

5. **First-Class Audio Runner Entry (`--mode render-loft --file <scene.loft> --cpu`):**
   - Visuals have `loft check` / `loft render` / `loft play`. Adding `--mode render-loft --file <path.loft> --cpu` lets any downstream agent author and hot-iterate a brand-new 3D physical sound in a 35-line `.loft` file with **zero Cargo recompiles**.
