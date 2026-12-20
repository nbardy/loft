# Ship Look Study: Metal, Neck Chiaroscuro & Sign Pocket

Cinema path-traced lighting & finish study diagnosing and fixing two post-`58c400cc`/`d81474f0` regressions on Serenity:
1. **Neck shadow depth collapse** (`10.1 → 6.9` / `p10` lifted +68–198% from `environment()` zenith sky fog + 14 unoccluded studio `bounceCard()` fill lights evaluated on all bounces).
2. **Sign contrast collapse** (`1.37× → 1.10×`, surroundings lifted ~15% when `d81474f0` added broadside `card4`/`card5` right onto the sun-shadowed Registry wall).

Read [PREDICTIONS.md](PREDICTIONS.md) for the exact `file:line` forensic root-cause analysis and pre-registered gates, and [FOLD_BACK.md](FOLD_BACK.md) for the 0-LOC-in-`crates/` stdlib & tooling fold-back plan.

Output page & metrics: `~/git/loft/out/serenity-studies/ship-look/index.html` (cache in `.cache/`).

## Variants (`variants.js`)

One Cinema graph (`cinema.loft`, extending `Lens` to 16 rows and `Exposure` to 64 rows) drives all four variants:

| Variant | What changes | Target |
|---|---|---|
| `baseline` | Exact unmodified stock Cinema (`Lens[13..15] = [1,1,1,1] / [1,1,1,1] / [1,1,0,0]`) | Control |
| `sign-pocket` | Suppresses `d81474f0` broadside cards 4/5, restores the recessed cheek pocket, widens/boosts the hooded sign bar (`1.85×`) | `Registry` contrast ≥ 1.35× |
| `aaa-chiaroscuro` | Deep-shadow orbital chiaroscuro: strips zenith sky fog, tightens nadir earthshine (`low³`), narrows studio cards into grazing anisotropic rim strips, gates studio cards to `0.18×` on secondary bounces (keeping 100% physical sun/limb/drive/service bounce), +12% solar key (`r=0.036`) | `Neck` depth ≥ 9.0×, `Registry` ≥ 1.35×, clean `Flight` |
| `simple-new-light` | Same `aaa-chiaroscuro` lighting + 65% quieter `wear`/`scour`/`score` micro-clutter on formed plates while preserving rolled bevels & brushed steel anisotropy (shared 467k-vert mesh) | Isolates finish clutter vs lighting |

## Commands

Run from the worktree root (`/Users/nicholasbardy/git/_wt/serenity-baseline`):

```sh
# 1. CPU-only verification (safe anytime, zero GPU):
node scenes/serenity_studies/ship_look/render.cjs lint
node scenes/serenity_studies/ship_look/render.cjs list

# 2. Full 4-variant × 3-camera study (12 frames @ 1200x520, 24 spp; queued via agent-build --gpu-share):
node scenes/serenity_studies/ship_look/render.cjs render

# 3. CPU-only metrics + offline split-wipe comparison page:
node scenes/serenity_studies/ship_look/render.cjs measure
node scenes/serenity_studies/ship_look/render.cjs page

# Optional: fast 1-variant spot check or hero 2400x1040 @ 64 spp proof:
node scenes/serenity_studies/ship_look/render.cjs render --variant aaa-chiaroscuro --camera Neck,Registry
node scenes/serenity_studies/ship_look/render.cjs render --hero --variant baseline,aaa-chiaroscuro --all-cameras
```

## Files

| File | Purpose |
|---|---|
| `cinema.loft`, `fitted_scene.loft`, `swarm.loft` | Rebased Cinema path-tracing graph (`fit_scene(16)`, `Exposure` capacity 64, 0 LOC in `crates/`) |
| `exposure.wgsl` | Tracks `Lens[13..15]` in `Exposure[61..63]` so progressive accumulation resets on dial changes |
| `world.wgsl` | Fork of `orbital_burn/fitted-world.wgsl` with `Lens[13..15]` chiaroscuro & sign-pocket controls |
| `finish.wgsl` | Fork of `orbital_burn/fitted-finish.wgsl` with `Lens[15].xyz` clutter/brush/roughness controls |
| `variants.js` | Variant table, camera matrix, and quantitative acceptance gates |
| `render.cjs` | Content-cached study runner (`list`, `lint`, `render`, `measure`, `page`) using `agent-build --gpu-share` |
| `PREDICTIONS.md` | Pre-render forensic root-cause analysis & quantitative targets |
| `FOLD_BACK.md` | Reusable Serenity → `stdlib/` & `tools/` fold-back roadmap (0 LOC in `crates/`) |
