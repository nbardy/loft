# Loft Spec: Schedule Algebra, Capabilities & WGSL ABI

## Stage-0 vs Stage-2 Loops
- **Stage-0 unroll (`build for` / `build if`, cap 64):** Expands at compile time; disambiguates labels (`label__0`). Use when per-step extents, entries, targets, or WGSL holes differ (mips, radiance cascades). Bare `for` in `schedule` -> `E520`.
  ```loft
  build for lvl in 0..6 {
    pass merge reads [C_hi] writes [C_lo] { dispatch("rc.wgsl", "merge", Groups, level: lvl) }
  }
  ```
- **Stage-2 runtime loop (`repeat N [while Buf[off] != 0] as step`):** Lowers to `Pass::ComputeLoop` (1 `ComputePass`, 1 timestamp pair, 0 heap allocs/frame). Reads `StepUniform` at `@group(0) @binding(3)` (`has_dynamic_offset: true`, 256 B stride, uploaded once: `{ iter, count, parity, t_norm, inv_count }`).
  ```loft
  repeat 20 as step on dirty(seed, Weights) {
    pass denoise reads [Latent, Weights] writes [Latent] { dispatch("flow.wgsl", "step", Pixels) }
  }
  ```

## Triggers, Persistence & Ping-Pong
- Triggers on any `pass`, `repeat`, schedule call, or `bake_tex` (evaluated in-place):
  - `on load` — run once at load/first frame.
  - `on dirty(p1, TableA, viewport, camera)` — rerun on dirty inputs (`frame.flags`: `CAM_FLAG_CUT=1`, `VIEWPORT_RESIZED=2`, `PARAMS_DIRTY=4`, `FIRST_FRAME=8`).
  - `on every(N)` / `on every(N, phase: K)` — run when `(frame_idx % N) == K`.
- **Targets:** `target Name: rgba16float view [msaa 4] [persistent[(reset: cut)]] [ping_pong]`.
  - `persistent` pre-seeds `available` (no `E505`), uses `LoadOp::Load`, resets on resize/cut if `reset: cut`.
  - `ping_pong` allocates 2 slots; `reads [X]` binds `X[parity]`, `writes [X]` binds `X[parity ^ 1]` (no RO/RW aliasing), flips parity after write.
- **Tables & views:** `table(Name, row: Row, capacity: cap[, lifetime: static|transient|ping_pong|external, from: "init.bin"])`; `view(Table, off, len)` lowers to `BufferView` (`Execution::ranges`, bindings <= 128 MiB even on >256 MiB slab-backed tables); `dispatch("f.wgsl", "ep", indirect(Args, offset: 0u))`.

## Capability Tiering & Determinism (D2)
Ordered `tier requires(...)` blocks inside a `pass`, ending in mandatory portable `tier default` (`features = empty`, `shmem <= 16 KiB`, `storage_binding <= 128 MiB`):
```loft
pass train nondet(max_rel: 2e-2, psnr_min: 38.0) reads [Q, T] writes [W] {
  tier requires(coop_matrix, f16, subgroups, float32_atomics, shmem: 48 KiB) {
    dispatch("train_coop.wgsl", "main", Groups)
  }
  tier requires(f16, subgroups, shmem: 16 KiB) { dispatch("train_f16.wgsl", "main", Groups) }
  tier default { dispatch("train_f32.wgsl", "main", Groups) }
}
```
- Capabilities: `f16`, `subgroups`, `float32_atomics`, `coop_matrix`, `ray_query`, `packed_int8_dot`, `shmem: N KiB`, `storage_binding: N MiB`.
- **Strict 2-Tier Determinism:**
  - `Det` (default): exact-hash reproducible. Rejects (`E504`) `f16`, `coop_matrix`, `float32_atomics`, `ray_query`, `subgroup_add(f32)`, `atomic_add(f32)`, or reading any `NonDet` table.
  - `nondet(max_abs:, max_rel:, psnr_min:)`: explicit bounded tolerance checked via `--variant fastest` vs `--variant portable`.

## WGSL ABI & Portable WebGPU Limits
- `@group(0)`: `@binding(0)` FrameUniform, `@binding(1)` ParamsBuf, `@binding(2)` LUTs, `@binding(3)` StepUniform (`repeat`). `@group(1..3)`: compiler-remapped read/rw storage, textures, samplers.
- Template holes must match `{{HOLE}}` (`E520_UNUSED_HOLE`); struct strides must match (`E520_STRIDE_MISMATCH`).
- Portable WebGPU caps (`W_WEBGPU_*`): `<= 8` storage/stage, `<= 128 MiB` binding, `<= 16 KiB` shmem.
