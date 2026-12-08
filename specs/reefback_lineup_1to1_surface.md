# True 1-to-1 Math & Code Port: Reefback Titan 5-Crab Lineup -> Modern Loft v1 `surface(u, v)` + Exact Woodblock Style

## 1. Core Directive: DO NOT RE-CREATE — PORT THE EXACT TS MATH & CODE 1-TO-1!
Every crab in `examples/bosses/titan/` is built out of parametric **`strand({ spine(m), girth(m), section, tips, paint(m, v) })`** and **`surface((u, v) => ...)`** curves rendered in **Japanese ukiyo-e woodblock print** (`753f5fc6:src/style/{woodblock,sky,sea}.ts`).

**Modern Loft v1 ALREADY HAS native parametric `surface(u, v) grid NxM` + `material(p, n, uv)` + `woodblock_passes`!**
We have already built & verified (`loft check` PASS, `derive 0.00 s`!):
1. **`stdlib/geometry/strand.loft`**:
   - Smooth C-infinity Bezier curves & tangents (`bez3/4/5`, `bez*_tan`), smooth tips (`tip_round_s`, `tip_point_s`), pure-arithmetic Bishop-frame superellipse sweep (`strand_v3(o, t, up, v, rx, ry, expo)`), transported-frame sweep (`strand_frame_pt`), Catmull-Rom (`through3/4/5`), and exact TS paint helpers (`cut_edge`, `brick_mottle`, `brick_mortar`).
2. **`stdlib/styles/reefback_woodblock.loft`**:
   - Exact TS `n.ink` palette constants (`INK_BLACK`, `INK_INDIGO`, `INK_CREAM`, `INK_BRICK`, `INK_BRICK_DARK`, `INK_MOSS`, `INK_MOSS_DEEP`, `INK_STONE`, `INK_BARK`, `INK_CORAL`, `INK_LACQUER`, `INK_STRAW`, `INK_THORN`, `INK_SHRINE`, `INK_PAPER`, `INK_MAW`, `INK_TONGUE`, etc.).
   - Exact TS `overprint` woodblock lighting (`reefback_woodblock_pigment`, ZERO shiny plastic specular!).
   - Exact TS `SUNSET` sky (`reefback_sunset_sky`), exact `WOODBLOCK_SEA` (`reefback_sea_albedo`), and `reefback_woodblock_passes` (`Vis64` + `ShadowMap` + `shade_tiles` + `outline_and_paper` + `tonemap_aces`).
3. **`scenes/reefback_lineup/wb_raster.py`**:
   - Exact 1-to-1 Python mirror of `753f5fc6:src/geom/strand.ts` + `src/style/woodblock.ts` (`build_strand`, `build_surface`, `through`, `mottle`, `mortar`, `cut`, `INK`, `render_woodblock`).
   - Renders ANY list of `SurfGrid`s with **TRUE inverted black outline hulls, per-pixel `paint_fn(u, v)` + indigo overprint shadows, ZERO plastic specular, exact `SUNSET` sky, and exact `WOODBLOCK_SEA` swell lines** in **~1.5 seconds per frame**!

## 2. Exact Target Visual Reference (Inspect FIRST with `Read`!)
Inspect the ACTUAL original Phase-5 TS 1080p renders before writing code:
- `/Users/nicholasbardy/git/loft/out/reefback_original_refs/01_wide_V.png` (All 4/5 crabs in default woodblock look!)
- `/Users/nicholasbardy/git/loft/out/reefback_original_refs/02_slam.png` (Close Fiddler + Bruiser + sailboats!)
- `/Users/nicholasbardy/git/loft/out/reefback_original_refs/05_t18.png` (Close mottling, keylines, hatching!)
- `/Users/nicholasbardy/git/loft/out/reefback_original_refs/08_engraving.png` (Engraving hatched look!)

## 3. Exact Loft v1 `surface(u, v)` Rules (Zero Compiler Errors!)
1. **Single-line `use` imports**: `use stdlib::geometry::strand::{bez3, bez3_tan, tip_round_s, strand_v3, brick_mortar}`.
2. **NO C0 kinks (`min`/`max`/`abs`/`clamp`/`if`) or `dir(...)` on `u`/`v` inside `surface(u, v)`!**
   - Loft auto-differentiates `surface(u, v)` analytically (`E307`/`E405`).
   - Use smooth arithmetic (`bez3/4/5`, `bez*_tan`, `tip_round_s`, `tip_point_s`, `strand_v3`, `sin`, `cos`, `exp`, `smoothstep`, `mix`) OR `scan ... on bake_lut` inside `surface(u, v)`.
   - Inside `material(p, n, uv)`, ALL ops (`abs`, `fract`, `floor`, `min`, `max`, `clamp`, `if`, `brick_mottle`, `brick_mortar`, `cut_edge`) are 100% allowed!
3. **ZERO shiny plastic materials**: Use `lambert(col)` (or `lambert(col) + emit_lobe(...)` ONLY for glowing shrine paper lanterns!) paired with `reefback_woodblock_passes`!
4. **Coordinate system (`examples/bosses/titan/numbers.ts`)**:
   - `+x` forward/bow toward camera, `+y` up from still water `y = 0`, `+z` crab's right (camera's left, where every great crusher claw stands!).
   - `ride = 1.35`, `floor = -1.7` (except `stilt`, where `ride = 6.8`!).
5. **`0 LOC` in `crates/`** — never touch Rust core files; never run `cargo build`; run `./target/lab/loft check` directly (it finishes in `< 2 seconds` for `surface(u, v)` scenes!).

## 4. Exact Dual Deliverables per Lane (Zero-Collision Integration)
Each lane creates files ONLY under `scenes/reefback_1to1/`:
1. **Pure Modern Loft v1 Scene (`scenes/reefback_1to1/<name>.loft`)**:
   - Native `kind ... @World (...) { surface(u, v) grid NxM { ... } material(p, n, uv) { ... lambert(...) } }` porting every major `strand(...)` and `surface(...)` from its TS files verbatim, wired to `reefback_woodblock_passes`!
   - MUST pass `./target/lab/loft check scenes/reefback_1to1/<name>.loft` with **0 errors**!
2. **Exact Parametric Grid Module (`scenes/reefback_1to1/<name>_grids.py`)**:
   - Imports `wb_raster.py` (`sys.path.insert(0, "scenes/reefback_lineup")`) and exports:
     ```python
     def build_<name>_grids(origin_xz=(0.0, 0.0), t=0.0, yaw=0.0, lift=0.0, lean=0.0, claw_raise=0.0, claw_open=0.0, slam=0.0) -> list[SurfGrid]:
     ```
   - Translates EVERY `strand(...)` and `surface(...)` from the TS source files **line-for-line** (same control points, same `girth(m)`, same `aspect`, same `tips`, same `paint(m, v)` formulas!).
3. **4-Panel Woodblock Verification Render (`<archive_dir>/renders/<name>_1to1.webp`)**:
   - Rendered via `uv run --with numpy --with pillow python3` calling `wb_raster.render_woodblock(..., ssaa=2)` (~1.5s/panel!), showing:
     - Panel 1: Front hero matching `01_wide_V.png`
     - Panel 2: 3/4 hero matching `02_slam.png`
     - Panel 3: Back architecture close-up
     - Panel 4: Animated dance/slam/expression pose (and/or engraving mode!)
   - Visually inspect your rendered `.webp` side-by-side against `/Users/nicholasbardy/git/loft/out/reefback_original_refs/01_wide_V.png` & `02_slam.png` with `Read`, fix ANY missing landmark, shape error, or paint discrepancy, write `NOTES.md` & `metrics.json`, and commit cleanly!
