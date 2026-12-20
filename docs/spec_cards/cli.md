# Loft Spec: CLI Commands, Flags, JSON Schemas & Exit Codes

## Spec & Authoring Discovery
- `loft spec [TOPIC] [--json] [--tokens]` — Print token-budgeted spec card (`core` default, or `schedule|lighting|sdf|materials|audio|neural|cli`). `--tokens` prints byte/token counts; `--json` emits `{topic, bytes, tokens, content}`.
- Backward-compatible aliases: `loft context [--section core|bandlimit|pbr|engines|styles|passes|geometry|sculpt|cull|motion|all] [--guide TOPIC]` and `loft docs [TOPIC]`.
- `loft fork <stdlib_mod> <dest.loft> [--force]` — Copy a stdlib module locally with rebased imports (`use self::<stem>`).

## Pre-Render Verification (`loft check` & `loft inspect`)
- `loft check SCENE [--json] [--offline] [--t S] [--set K=V]...`
  - Text mode (default): runs CPU compile + bundle dry-run + scheduled GPU `check` assertions (unless `--offline`) and prints kind bounds & passes.
  - `--json` mode: emits compact structured JSON (CPU L0 + L1 <70 ms):
    - `ok` (bool), `elapsed_ms` (f64), `exit_code` (u8)
    - `l0_static`: `modules`, `passes` (`[{label, kind, trigger, storage_buffers, shmem_bytes, det}]`), `vram_tables_mib`, `max_binding_mib`, `max_storage_per_stage`, `max_workgroup_shmem_bytes`, `diagnostics` (`E520_STRIDE_MISMATCH`, `E520_UNUSED_HOLE`, `W_WEBGPU_*`, unscheduled `law`, discontinuous sky horizon, `derived L` Lipschitz attribution with sub-expressions/spans).
    - `l1_spatial`: `kinds` (`[{module, name, symbol, draw, rows, l_max, bbox, bbox_screen_frac, clipped_edges}]`), `camera` (`eye`, `at`, `min_eye_dist_m`, `near_m`, `near_clip_risk`, `bbox_screen_frac`, `clipped_edges`), `warnings` (`almost_touch`, `interpenetrating`, `occluded_origin`, `almost_coaxial`).
- `loft inspect SCENE [--json] [--t S] [--set K=V]...` — Spatial AABB, camera framing, shadow texel density, and pairwise clearance report.
- `loft lint [--strict] SCENE...` — Source token cap and repeated-literal lint.
- `loft show SCENE [MODULE] [--kind K] [--plan] [--json]` — Emit generated WGSL and pass plan.

## Build, Render, Profile & Playback
- `loft build SCENE [-o OUT.loftb [--size WxH] [--target portable|native|webgpu-baseline|metal-m4|vulkan-rtx] [--det-only] [--manifest OUT.json]] [--json TELEM.json]`
  - Emits `.loftb` fat or target-pruned bundle; `--manifest` records `size`, `sha256`, `tables`, `passes`, optional `frame`, plus v4 `target`, `det_only`, `determinism`, and `variants`.
- `loft render SCENE --out FILE.png|.webp [--size WxH] [--samples N] [--time S] [--variant fastest|portable|det-only] [--table NAME=FILE.bin]... [--preroll PASS=N] [--repeat A..B=N] [--live K=V]... [--aov AOV] [--engine ENG] [--max-build-ms MS] [--max-frame-ms MS]`
- `loft still SCENE|MODEL.glb OUT.png [--t S] [--size WxH] [--aov AOV] [--max-frame-ms MS]`
- `loft profile SCENE [--size WxH] [--frames N] [--warmup N] [--time S] [--variant fastest|portable|det-only] [--timestamps immediate|ring|ab] [--nonce N] [--loads N] [--json OUT]`
- `loft play SCENE|MODEL.glb [--size WxH] [--frames N] [--headless] [--watch] [--orbit-speed RAD/S] [--fov DEG]`
- `loft clip SCENE --size WxH --frames N --fps F [--start S] [--out DIR] [--json OUT] [--live K=V]`
- `loft bench MODEL.glb [--size WxH] [--warmup N] [--frames N]` · `loft diff REF FRAME` · `loft gate [--approve]`

## Common Flags & Exit Codes (v1.5 Compatible)
- `--set KEY=VAL` (repeatable for distinct keys; duplicate `KEY` fails with `E602`) · `--precision f32`.
- **Exit codes:** `0` ok · `1` compile · `2` truth/check · `3` parity · `4` load · `5` usage · `6` device · `7` budget.
