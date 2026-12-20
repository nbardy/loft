# Loft Spec: Neural Schedules, Capability Tiers & ML Interop

## In-Shader Neural Schedules (Execution v4 D1 + D2)
Run Online NRC, diffusion/rectified-flow denoisers, or Q4 neural policies directly inside `.loft` schedules without Rust special cases:
- **Weight tables & >256 MiB WebGPU unification:**
  - Declare weights with `table(Weights, row: U32Row, capacity: cap, lifetime: static, from: "weights_q4.bin")`.
  - Bind per-layer slices via `view(Weights, layer_off, layer_bytes)` in `reads`/`writes` (lowers to `Execution::ranges`).
  - Keep every `view(...)` slice `<= 128 MiB`; if total table size exceeds WebGPU's 256 MiB `max_buffer_size`, `loft-runner` transparently backs the table with 128 MiB aligned slabs so the exact same `.loftb` runs on browser WebGPU and desktop!
- **Iterative steps & zero idle cost:**
  - Wrap diffusion / training iterations in `repeat N as step on dirty(seed, Weights, camera) { ... }` (1 `ComputePass`, `StepUniform` at `@group(0) @binding(3)`).
  - Use `lifetime: ping_pong` for latent buffers (`reads [Latent]` = slot `parity`, `writes [Latent]` = slot `parity ^ 1`).
  - Use `target Accum: rgba16float view persistent(reset: cut)` for temporal NRC/accumulation that survives `Runner::resize`.
- **Ordered capability tiers & bounded NonDet:**
  ```loft
  pass mlp_step nondet(max_rel: 2e-2, psnr_min: 38.0) reads [In, view(Weights, 0u, 16777216u)] writes [Out] {
    tier requires(coop_matrix, f16, subgroups, float32_atomics, shmem: 48 KiB) {
      dispatch("mlp_coop.wgsl", "main", Groups)
    }
    tier requires(f16, subgroups, shmem: 16 KiB) {
      dispatch("mlp_f16.wgsl", "main", Groups)
    }
    tier default { dispatch("mlp_f32.wgsl", "main", Groups) }
  }
  ```
  - `Det` passes statically reject `f16`, `coop_matrix`, `float32_atomics`, `ray_query` (`E504`).
  - Verify cross-tier accuracy by running the same `.loftb` with `--variant fastest` vs `--variant portable` (and `--variant det-only` for exact-hash gates).

## Safe Runner API & `ReadbackRing` (D3, `unsafe_code = "deny"`)
`crates/loft-runner` exposes safe host interop with zero `unsafe`:
- **Device & metadata:** `Runner::device()`, `Runner::queue()`, `Runner::resource_epoch()`, `Runner::table_info(inst, table)`.
- **Zero-stall host writes & external swaps:** `Runner::stage_table_bytes(inst, table, offset, bytes)` (via `StagingBelt`), `Runner::swap_external_buffer(inst, table, buf)`, `Runner::swap_external_texture(inst, table, tex)`.
- **`ReadbackRing` (`loft_runner::readback`):** 3-slot async `map_buffer_on_submit` ring for buffers and textures (including batched 512×512 RGB/RGBA RL observations) with non-blocking `try_consume` / `try_consume_latest` and zero `wait_indefinitely()` render stalls.
- **Browser WebGPU (`extras/loft-web`):** Share `GPUDevice` + ping-pong `GPUBuffer` directly with ONNX Runtime WebGPU / WebLLM (0 bytes copied, 0 `unsafe`).

## Decoupled Multi-Rate Coupling (60–120 Hz Loft ↔ 2–24 Hz ML)
- Never block Loft's GPU queue on a slow external ML queue (avoids macOS Metal 2–5 s watchdog timeouts).
- **Loft → ML:** 3-slot wait-free latest-wins mailbox published on `queue.on_submitted_work_done`.
- **ML → Loft:** 2-slot ping-pong external buffer/texture swap checked via atomic epoch at frame start (~10 µs bind-group refresh).
- **In-shader smoothing:** Stamp `{ epoch, source_time_s, ttl_s, confidence }`, damp cognitive targets with a critically-damped spring, and decay smoothly to local procedural `law`s if external ML pauses.
