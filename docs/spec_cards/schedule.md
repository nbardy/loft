# Loft Spec: Schedule Algebra, Capabilities & WGSL ABI

## Stage-0 vs Stage-2 Loops
- **Stage-0 unroll (`build for` / `build if`, cap 64):** Compile-time expansion (`label__0`) for differing extents/entries/targets. Bare `for` in `schedule` -> `E520`.
  ```loft
  build for lvl in 0..6 {
    pass merge reads [C_hi] writes [C_lo] { dispatch("rc.wgsl", "merge", Groups, level: lvl) }
  }
  ```
- **Stage-2 runtime loop (`repeat N [while Buf[off] != 0] as step`):** `Pass::ComputeLoop` (1 `ComputePass`, 0 allocs/frame). `StepUniform` at `@group(0) @binding(3)` (256 B stride: `{ iter, count, parity, t_norm, inv_count }`).
  ```loft
  repeat 20 as step on dirty(seed, Weights) {
    pass denoise reads [Latent, Weights] writes [Latent] { dispatch("flow.wgsl", "step", Pixels) }
  }
  ```

## Modular WGSL & Pointwise Fusion (v2.1)
- `use wgsl "entry.wgsl" as fx [with lib = "alt.wgsl"] [override { GAIN: 1.5 }]` + WGSL `//@import "lib.wgsl" as lib` + `reads [Buf as SrcData]` / `writes [Hdr as DstImg]` (per-entry `naga::compact` strips unused globals — zero `Unused*` stubs).
- `fuse [-> Out] { let a = In |> post::s1 |> post::s2; let h = a |> post::blur; Swapchain = (a + h) |> post::present }` — auto-fuses pure `fn(vec4f[, PixelCtx]) -> vec4f` chains, splits at neighborhood `@compute` barriers; `--no-fuse` / `LOFT_NO_FUSE=1` disables fusion for A/B checks.
- **Deprecated for new code:** `{{HOLE}}` templates and `Unused*` dummy bindings (lint via `tools/wgsl_lint.py --warn-legacy` / `--forbid-holes`).

## Triggers, Persistence & Ping-Pong
- Triggers (`pass`, `repeat`, schedule call, `bake_tex`): `on load`, `on dirty(p1, TableA, viewport, camera)` (`frame.flags`: `CUT=1`, `RESIZED=2`, `PARAMS=4`, `FIRST=8`), `on every(N[, phase: K])`.
- **Targets:** `target Name: rgba16float view [msaa 4] [persistent[(reset: cut)]] [ping_pong]`. `persistent` pre-seeds `available` (`LoadOp::Load`); `ping_pong` binds `reads` to `parity`, `writes` to `parity ^ 1`, then flips.
- **Tables/views:** `table(Name, row: Row, capacity: cap[, lifetime: static|transient|ping_pong|external, from: "init.bin"])`; `view(Table, off, len)` (<=128 MiB); `dispatch(fx::ep, indirect(Args, offset: 0u))`.

## Capability Tiering & Determinism (D2)
Ordered `tier requires(...)` blocks inside a `pass`, ending in `tier default` (`shmem <= 16 KiB`, `storage_binding <= 128 MiB`):
```loft
pass train nondet(max_rel: 2e-2, psnr_min: 38.0) reads [Q, T] writes [W] {
  tier requires(coop_matrix, f16, subgroups, float32_atomics, shmem: 48 KiB) { dispatch("train_coop.wgsl", "main", Groups) }
  tier default { dispatch("train_f32.wgsl", "main", Groups) }
}
```
- Caps: `f16`, `subgroups`, `float32_atomics`, `coop_matrix`, `ray_query`, `packed_int8_dot`, `shmem: N KiB`, `storage_binding: N MiB`.
- `Det` (default): exact-hash; rejects (`E504`) `f16`/`coop_matrix`/`float32_atomics`/`ray_query`/`subgroup_add(f32)`/`atomic_add(f32)` or reading `NonDet` tables. `nondet(max_abs:, max_rel:, psnr_min:)` checks `--variant fastest` vs `portable`.

## WGSL ABI & Portable WebGPU Limits
- `@group(0)`: `0` FrameUniform, `1` ParamsBuf, `2` LUTs, `3` StepUniform. `@group(1..3)`: read/rw storage, textures, samplers.
- Struct strides must match (`E520_STRIDE_MISMATCH`). Portable caps (`W_WEBGPU_*`): `<=8` storage/stage, `<=128 MiB` binding, `<=16 KiB` shmem.
