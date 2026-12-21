# Loft v2.1 Additive Seed Pack (`corpus/seeds_v2/`)

Ten self-contained, idiomatic Loft v2.1 authoring and RL training exemplars:
zero `{{HOLE}}` templates, zero `Unused*` stubs, and strict `@group(1/2/3)`
resource discipline (with `@group(0)` reserved for `test_in`/`test_out` in Seed 09).

> `out/seeds_v1/`, `corpus/manifest.json`, and `corpus/sources.json` remain
> frozen and untouched.

| # | Entry | Highlights |
| - | ----- | ---------- |
| 01 | `01_use_wgsl_aliases.loft` | `use wgsl`, `//@import`, `reads/writes [X as Y]`, `naga::compact` DCE |
| 02 | `02_fuse_3stage_post.loft` | 3-stage pure pointwise `fuse { \|> }` into `Swapchain` + `PixelCtx` |
| 03 | `03_fuse_barrier_split.loft` | 3x3 `@compute` barrier split + additive skip `(base + glow) \|> ...` |
| 04 | `04_grouped_param_struct.loft` | Grouped `param` struct with per-field ranges and dotted access |
| 05 | `05_typed_arrays_sdf.loft` | `[T; N]` const and local arrays with static + dynamic indexing |
| 06 | `06_space_ctors_with_normal.loft` | `p3`/`v3`/`d3`/`n3(...)@World` + `with_normal(n2, bsdf)` |
| 07 | `07_brace_structs_named_args.loft` | Brace structs with defaults, named GPU `fn` args, `log2`/`exp2`/`round`, `match` |
| 08 | `08_wgsl_override_specialize.loft` | Import-time `override { ... }` + per-pass lowercase override arg |
| 09 | `09_gpu_shader_parity.loft` | Standalone Seam C `test_in`/`test_out` suite (`09_gpu_shader_parity.wgsl`) |
| 10 | `10_hero_v2_showcase.loft` | Compact hero combining SDF + v2.1 ergonomics + `fuse -> ColorHdr` + `tonemap_aces` |

## Verify

```sh
python3 tools/wgsl_lint.py --forbid-holes --strict-groups corpus/seeds_v2
uv run --script tools/check_loft_grammar.py corpus/seeds_v2/*.loft
python3 corpus/seeds_v2/verify.py --loft-bin target/lab/loft --cpu-only
tools/gpu_lock.sh python3 corpus/seeds_v2/verify.py --loft-bin target/lab/loft --gpu
```
