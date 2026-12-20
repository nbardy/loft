# Loft Core Spec (v1.5 + Execution v4)

One compiler + generic `wgpu` runner (`unsafe_code = "deny"`). Renderers, GI, materials, audio, and neural passes live in `stdlib/`.

## Minimal Scene & Schedule
```loft
use self::pal::{col}  # sibling pal.loft; builtins & prelude need no import
param glow: f = 0.4 in 0.0..1.0
kind Beacon @World (at: p3@World, r: m > 0m = 0.35m, ph: s = 0s) {
  shape(q, n) {
    union(0.04) {
      sphere(q - at, r) with lambert(mix(col(), [0.9, 0.45, 0.1], glow))
      capsule(q, at, at + [0, 0.5, 0], 0.08) with ggx([0.14, 0.14, 0.16], 0.28, 0.8)
    }
  }
}
law tick(h: Beacon, dt: s) writes h.{ph} { h.ph = h.ph + dt }
build { build for i in 0..3 { emit Beacon(at: [f32(i)*0.8 - 0.8, 0, 0]@World) } }
schedule Main {
  run_laws(tick)
  orbit(at: [0, 0.2, 0]@World, radius: 3m, height: 0.5m, period: 24s, fov: 40deg)
  cull_indirect(Beacon)
  render_bundle(Vis64) { draw_indirect(Beacon) }
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: sun_sky, sun: [0.5, 0.75, 0.35])
  tonemap_aces(ColorHdr, sky: sky_color)
}
```

## Camera & `t = 0` Convention
- `orbit(at: p3@World, radius: m, height: m = 0.5m, period: s = 24s, fov: deg)` (or `use_camera(Cam)`).
- `a = TAU*t/period`; `eye = at + [radius*sin(a), height, radius*cos(a)]`.
- At `t = 0`: `eye = at + [0, height, +radius]`, looking from `+Z` to `at` (`near=0.05m`, `far=400m`). Face hero `+Z`.

## Syntax, Spaces & Imports
- Spaces: `p3@S`, `v3@S`, `d3@S`, `n3@S`, `xf@A>B`; only point literals take `@S` (`[x,y,z]@S`). Units: `m`, `s`, `rad`, `deg`.
- Types: `f`/`i`/`u`/`b`, `v2..v4`, `rgb`, `array[T,N]`, `Table<Row>`; `#` comments, `let`/`var`, `for i in 0..n`, `if`/`else`, `match`, `select(f,t,c)`.
- Imports: `use self::<stem>::{Sym}`, `use stdlib::<dir>::<mod>::{Sym}`. Builtins (`mix`, `length`, `dot`, `smoothstep`, `mix_bsdf`) + prelude (`sphere`, `capsule`, `round_box`, `lambert`, `ggx`, `sun_sky`, `sky_color`, `tonemap_aces`) need no import.

## 4 Lipschitz Rules (`derived L <= 4.0`)
1. Finite shapes (`sphere`, `capsule`, `round_box`, `ellipsoid`); `plane_cut` only in `intersect`/`max`/`smax`.
2. Positive divisors (`r: m > 0m`); avoid `sqrt`/`log` near `0` and `floor`/`fract`/`sign` jumps in `trace`.
3. Rigid maps: `rot_x`/`rot_y`/`rot_z` stages (no manual trig matrices), uniform scale.
4. High-freq detail goes in `material(q, n)`, not raw displacement in `trace(q)`.

## Execution v4 Schedule Algebra (Additive)
- `build for v in lo..hi` / `build if cond`: Stage-0 unroll (cap 64; bare `for` in `schedule` -> `E520`).
- `repeat N [while Buf[off] != 0] as step`: Stage-2 loop (`StepUniform` `@group(0) @binding(3)`).
- Triggers: `on load`, `on dirty(p, Buf, viewport, camera)`, `on every(N[, phase: K])`.
- State: `target T: Fmt view [persistent[(reset: cut)]] [ping_pong]`; `table(..., lifetime: ping_pong|external, from: "f.bin")`; `view(T, off, len)`; `indirect(T, offset: B)`.
- Tiers: `tier requires(f16, subgroups, float32_atomics, coop_matrix, ray_query, shmem: 32 KiB, storage_binding: 400 MiB) { ... } tier default { ... }`. `Det` rejects `f16`/`coop_matrix`/`float32_atomics`/`ray_query` (`E504`); opt in via `nondet(...)`.

## Renderer Router
- Kinds -> `Realtime` | `.glb` -> `loft play`/`RasterPbr` | Traced -> `cinema_pathtrace` (`forward_film` MSAA)
- Field -> `field_study`/`field_cinema` + `film_present` | Sculpt -> `studio_lookdev` | Slab -> `finish_study`/`micro_studio`

## Verify-First & Exit Codes
`loft check --json SCENE` (L0+L1 <70ms) -> `loft still`/`render` -> `loft profile`/`build --target portable`.
Exit: `0` ok, `1` compile, `2` truth, `3` parity, `4` load, `5` usage, `6` device, `7` budget.

## Lazy Topics (`loft spec <topic>`)
`schedule` | `lighting` | `sdf` | `materials` | `audio` | `neural` | `cli` (`--json`, `--tokens`).
