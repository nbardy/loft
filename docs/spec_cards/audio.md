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
- Bake/stream WAV: `loft-tools av-bake` or `loft-tools dump --stream`.
- Verify physical signal quality: `tools/audio_qa/math_critic.py` (checks true peak ceiling, integrated LUFS, DC offset, and frame-boundary tick spurs).
