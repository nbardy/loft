# Loft Spec: CLI Commands, Flags, JSON Schemas & Exit Codes

## Spec & Authoring Discovery
- `loft spec [TOPIC] [--json] [--tokens]` — Print token-budgeted spec card (`core` default, or `schedule|lighting|sdf|materials|audio|neural|cli`). `--tokens` prints byte/token counts; `--json` emits `{topic, bytes, tokens, content}`.
- Backward-compatible aliases: `loft context [--section core|bandlimit|pbr|engines|styles|passes|geometry|sculpt|cull|motion|all] [--guide TOPIC]` and `loft docs [TOPIC]`.
- `loft fork <stdlib_mod> <dest.loft> [--force]` — Copy a stdlib module locally with rebased imports (`use self::<stem>`).

## Pre-Render Verification (`loft check` & `loft inspect`)
- `loft check SCENE [--json] [--offline] [--no-fuse] [--t S] [--set K=V]...`
  - Text (default): CPU compile + bundle dry-run + scheduled GPU `check` (unless `--offline`).
  - `--json`: compact CPU L0+L1 (<70 ms): `ok`, `elapsed_ms`, `exit_code`, `l0_static` (`modules`, `passes`, `vram_tables_mib`, `max_binding_mib`, `max_storage_per_stage`, `max_workgroup_shmem_bytes`, `diagnostics`), `l1_spatial` (`kinds`, `camera`, `warnings`).
- `loft wgsl-check [--json] [--forbid-holes] [--features LIST] FILE_OR_DIR ...` — Naga validation + `//@import` link + ABI hash.
- `loft test-gpu <file.wgsl> [--entry NAME] [--workgroups X[,Y[,Z]]] [--words N] [--json]` — Seam C `test_in`/`test_out` real-GPU shader tests (alias `loft test --gpu`).
- `loft inspect SCENE [--json] [--t S] [--set K=V]...` · `loft lint [--strict] SCENE...` · `loft show SCENE [MOD] [--kind K] [--plan] [--json]` · `tools/wgsl_lint.py --warn-legacy|--forbid-holes` (flags deprecated `{{HOLE}}`/`Unused*`).

## Build, Render, Profile & Playback
- `loft build SCENE [--no-fuse] [-o OUT.loftb [--size WxH] [--target portable|native|webgpu-baseline|metal-m4|vulkan-rtx] [--det-only] [--manifest OUT.json]] [--json TELEM.json]`
- `loft render SCENE --out FILE.png|.webp [--size WxH] [--samples N] [--time S] [--no-fuse] [--band-rows N] [--variant fastest|portable|det-only] [--table NAME=FILE.bin]... [--preroll PASS=N] [--repeat A..B=N] [--live K=V]... [--aov AOV] [--engine ENG] [--max-build-ms MS] [--max-frame-ms MS]` (`--band-rows N`: untimed stills on shared GPUs w/ Metal recovery guard).
- `loft still SCENE|MODEL.glb OUT.png [--t S] [--size WxH] [--aov AOV] [--max-frame-ms MS]`
- `loft profile SCENE [--size WxH] [--frames N] [--warmup N] [--time S] [--variant fastest|portable|det-only] [--timestamps immediate|ring|ab] [--nonce N] [--loads N] [--json OUT]`
- `loft play SCENE|MODEL.glb [--size WxH] [--frames N] [--headless] [--watch] [--orbit-speed RAD/S] [--fov DEG]`
- `loft clip SCENE --size WxH --frames N --fps F [--start S] [--out DIR] [--json OUT] [--live K=V]`
- `loft bench MODEL.glb [--size WxH] [--warmup N] [--frames N]` · `loft diff REF FRAME` · `loft gate [--approve]`

## Common Flags & Exit Codes (v1.5 Compatible)
- `--set KEY=VAL` (repeatable for distinct keys; duplicate `KEY` fails with `E602`) · `--precision f32`.
- **Exit codes:** `0` ok · `1` compile · `2` truth/check · `3` parity · `4` load · `5` usage · `6` device · `7` budget.
