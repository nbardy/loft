# Loft Spec: Deterministic 3D Audio, Modal Synthesis & FDTD

## Deterministic Motion-to-Audio Bus (`stdlib::audio::bus`)
Zero Rust special cases — the entire audio pipeline is authored `.loft` + `.wgsl`:
- **ABI structs:** `AudioEvent` (64 B), `CameraTrackRow` (80 B: listener pose, LH/RH screen-right, `CAM_FLAG_CUT`), `AudioBusWord` (20-word `AudioBusMeta`), `AudioFieldSectorRow` (16 world-compass polar wedges).
- **Schedule helpers:**
  - `audio_bus_tables` — declares staging/sorted event buffers and bus metadata.
  - `audio_bus_begin` — clears staging counters at frame start.
  - `audio_bus_commit` — single-workgroup `@workgroup_size(256)` 64-bit bitonic sort over `STAGE_CAP = 1024` events for bit-exact ordering across GPU threads.
  - `audio_camera_from_crowd` — populates `CameraTrack` from scene camera.

## Modal Body & Cavity Synthesis (`stdlib::audio::modal`)
Physical sound from the scene's own shells, plates, and cavities:
- `push_and_heard(places)` — declares `Push` excitation and `Heard` per-place acoustic pressure tables.
- `ring(modes, places, place, mode, shape, hear)` — steps the modal resonator bank once per sample for the tick, consuming `AUDIO_KIND_IMPACT` rows from `AudioEvents` as strikes.
- **Physical frequency & damping formulas:** `shell_hz`, `shell_shape`, `plate_hz`, `cavity_hz`, `helmholtz_hz`, `sound_speed`, `t60_of_q`, `resonant_gain`, `hiss_gain`, `radiation`, `hash2`, `hash3`, `first_draw`.

## Spatial Propagation, Listening & Emitters
- **Air & structural listening (`stdlib::audio::spatial::listen`):** `listen(places, place, mic, gate?)` propagates each place's `Heard` signal to the `CameraTrack` listener with propagation delay, Doppler shift, geometric spreading, obstruction, optional acoustic door `gate` (gain + LP cutoff), and head shadow. Writes `AudioOutBlock` for `loft-tools dump --stream`. Default mic: `open_air`.
- **Analytic arrival path (`stdlib::audio::spatial::propagation`):** `arrival_path(relative_m, obstruction, reference_m)` computes ear delays, pressure gain, and bandwidth.
- **Crowd & ragdoll emitters (`stdlib::audio::crowd_bus`):**
  - `crowd_audio_emit` — 16 listener-centered polar sectors via commutative fixed-point `atomicAdd` + debris + blast waves.
  - `clash_audio_emit` — discrete clashes/blows `<= 45 m` + distant sector fold.
  - `ragdoll_audio_emit` — sub-step bone/blade impacts from `RagdollContacts`.
- **Frame-locked visual coupling (`stdlib::audio::signal`):** `sample_audio_track(rows, hz, clock)` writes interpolated `{ rumble_signal, roar_peak_signal, impact_shock, hf_crackle }` into `CurrentAudio[0]` and temporal derivative into `CurrentAudio[1]`.

## Execution v4 Volumetric 3D FDTD Substepping
Use `repeat` + `ping_pong` to run hundreds of audio substeps per frame in **1 `ComputePass`** with 0 per-frame allocations (instead of unrolling 500+ passes):
```loft
table(Pressure, row: F32Row, capacity: 262144, lifetime: ping_pong)
repeat 500 as step {
  pass fdtd_step reads [Pressure, Boundary] writes [Pressure] {
    dispatch("fdtd_3d.wgsl", "step", Groups)
  }
}
```
- Keep FDTD pressure updates deterministic (`Det`, fixed-point or lane-local `f32` stencil); never use `float32_atomics` in `Det` audio passes (`E504`).

## Bake & Audio QA
- Bake/stream WAV: `loft-tools av-bake`, `loft-tools dump --stream`, or `node tools/audio_qa/bake_driver.cjs` (exit-69 GPU retry, WGSL/place validation, NaN/inf scan, LUFS/`low400_db` log-secant dial).
- **General delivery safety & acoustic characterization (`tools/audio_qa/audit_audio.py`, see [README](../../tools/audio_qa/README.md)):**
  - **Layer-1 hard speaker/delivery gates (exit 1):** non-finite/stored float32 subnormals, BS.1770 4-phase true peak `> -1.0 dBTP`, `>= 3`-sample flat-tops `>= 0.975 FS`, `|DC| >= 0.002`, isolated single-sample clicks (`> 0.24 FS` opposite steps), `1/12`-octave mono-fold cancellation `> 6 dB` (`80–4000 Hz`), and `< 25 Hz` infrasound `> 2.5%` (speaker cone buzz).
  - **Layer-2 advisory warnings (`--profile general|blast|voice|engine|ambient`):** active crest range, stationary/tail tonal rings (`harmonic` vs `stationary_drone` vs `unexplained_ring`), automatic `3 s` short-term loudness jumps (`> 8 LU`) & `--sections` deltas, hot transients, and batch `shared_cavity_mode` detection across multiple stems.
  - **Metric characterization (`--characterize`) & reference diff (`--ref-mode auto|codec|style`):** Hilbert decay `Q`, Schroeder EDC `T60`, 7-band energy shares, HF (`>= 1.5 kHz`) spectral-flux burst rate, `20–120 Hz` carrier-bank roughness, parabolic HNR & local RAP jitter, Drone Index, plus exact full-band `codec` vs `30–16000 Hz` lag-aligned `style` diffs.
  - Validate calibrators & corpus: `tools/audio_qa/validate_audit_corpus.py` (`77/77` synthetic checks across 17 fixtures) and `tools/audio_qa/test_characterize.py`.
- Domain-specific 3D voice/volcano oracle: `tools/audio_qa/math_critic.py`.
