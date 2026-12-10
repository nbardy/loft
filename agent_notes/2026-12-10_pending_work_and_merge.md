# Session Handoff & Pending Work Log (2026-12-10)

All code across our 3 active creative/engineering tracks is **merged onto `main`** (`0 LOC` touched in `crates/`).
This note captures exact status, verified artifacts, and pending work (primarily GPU-gated renders and clean trace capture).

---

## 1. Reefback Titan 5-Crab Dancing Lineup — True 1-to-1 TS → Loft v1 Port

### Completed & Merged on `main`
- **Reusable stdlibs extended (`0 LOC` in `crates/`):**
  - `stdlib/geometry/strand.loft` — C-infinity differentiable Bezier/tangent sweeps (`bez3/4/5`, `bez*_tan`), smooth tip caps (`tip_round_s`, `tip_point_s`), pure-arithmetic Bishop-frame superellipse sweep (`strand_v3`, `strand_frame_pt`), exact Catmull-Rom (`through3/4/5`), `cut_edge`, `brick_mottle`, `brick_mortar`.
  - `stdlib/styles/reefback_woodblock.loft` — exact `753f5fc6:src/style/{woodblock,sky,sea}.ts` `print.overprint` (`shadowIndigo=0.42`, `shadowValue=0.78`, `black=0.10`, zero plastic specular), 4-band `SUNSET` sky + crimson sun disc + 3 ink-outlined cream clouds, `WOODBLOCK_SEA` swell contour lines, and `reefback_woodblock_passes` (`Vis64` + `ShadowMap` + `shade_tiles` + `outline_and_paper` + `tonemap_aces`).
  - `stdlib/textures/chitin_warp.loft` & `stdlib/materials/crab_species.loft` — body-warped dome/helical-shell/claw-arc chitin stdlib.
- **All 6 native Loft v1 `surface(u, v)` + woodblock scenes (`scenes/reefback_1to1/`):**
  - `fiddler.loft`, `mask.loft`, `islander.loft`, `bruiser.loft`, `stilt.loft`, `stage.loft` — all pass `./target/lab/loft check` (`0` errors, `< 0.3 s` derive).
- **Verified side-by-side woodblock renders:**
  - Review gallery: `out/reefback_side_by_side.html` (`http://127.0.0.1:8787/reefback_side_by_side.html`)
  - Reference originals extracted from `out/lineup_final/lineup_1080p.mp4` & `out/lineup_engraving/lineup_1080p.mp4` into `out/reefback_original_refs/`
  - 9 verified renders in `out/reefback_1to1/` (`lineup_4crab_original_match.webp`, `lineup_4crab_engraving.webp`, `lineup_5crab_full_V.webp`, plus all 5 individual turnarounds).

### Pending Work (Track 1)
1. **Real Metal GPU Verification (`./target/lab/loft still`):** Once host memory pressure drops to `normal` and GPU frees up, run `./target/lab/loft still` directly on `scenes/reefback_1to1/{fiddler,mask,islander,bruiser,stilt,stage}.loft` via `agent-build --gpu-burst` to confirm real GPU `Vis64` + `outline_and_paper` parity with `out/reefback_1to1/*.webp`.
2. **Unified `scenes/reefback_1to1/main.loft`:** Compose all 5 crabs + `stage.loft` into a single animated `.loft` scene driven by the 64-count 120 BPM choreography and bake the 32s clip.
3. **Minor framing tweak:** Pull camera back ~6 units on `lineup_4crab_original_match.webp` so Bruiser's far-left claw tip has clean breathing room.

---

## 2. Brief → Multi-Model Pipeline & Robin Hood GPU Heist

### Completed & Merged on `main`
- Upgraded `tools/spec_rollout.py` with `--backend agent-cli --harness <claude|codex|gemini|...>`, Claude-safe creative prompts, and automatic `"training_eligible"` tagging (Claude runs are always stamped `"training_eligible": false`).
- Both parallel challengers for `"Robinhood stealing NVDA GPUs from Sam Altman and giving them to Hugging Face"` (`specs/robinhood_gpu_heist.{md,json}`) are preserved on `main`:
  - **Opus 5.5:** `scenes/robinhood_gpu_heist/{main,kit}.loft` (`983 LOC`, pendulum rope-arrow swing, orange-hoodie Hugging Face, timber cottage)
  - **Fable 5.2:** `scenes/robinhood_gpu_heist/fable52/{main.loft,cpu_preview.py,metrics.json,NOTES.md}` (`707 LOC`, all 11 kinds `derived L = 1.0000`, `0` ground clipping)
- Review gallery: `out/robinhood_gpu_heist_review.html` (`http://127.0.0.1:8787/robinhood_gpu_heist_review.html`).

### Pending Work (Track 2)
1. **Pick a winning Robin Hood direction** (or combine Fable 5.2's `L=1.0` clean rig with Opus 5.5's cottage/swing staging) and render real GPU `loft still` + animated clip.
2. **Mint clean training-eligible Loft agentic traces:**
   - Do **NOT** train on existing Claude traces (`training_eligible: false` stamped across `out/rollouts/`).
   - For future training-trace runs on training-eligible models, remove Python `*_grids.py` / `wb_raster.py` twins completely and run during a clean GPU window so every trace is **pure `.loft` → `./target/lab/loft check` → `./target/lab/loft still` → visual diff → refine `.loft`**.

---

## 3. Obsidian Golem Emerge 01 Hero Movie

### Completed & Merged on `main`
- Locked Moai Obsidian Monolith head + Astra Face 01 66-rock body + Emerge 01 vault-launch choreography + FLUX-3 texture/caldera bible (`out/flux3_golem_variants.html`).
- Pure `.loft` Continuum Obsidian v1.2 + OpenPBR VNDF material (`stdlib/materials/granite_obsidian.loft`), 3D pyroclastic volcanic caldera (`scenes/monolith_golem/caldera.loft`), unified `AudioSignals → pose → material → caldera` compute graph (`scenes/monolith_golem/epic_movie.loft`), synced 8.5s 3D FDTD mastered stereo WAV (`out/emerge_01_hero/emerge_01_master_8p5s.wav`, `0.000%` clip, `-2.16 dBFS`), and resumable 205-frame AAA HDR movie baker (`scenes/monolith_golem/bake_emerge_01_movie.py`).
- Review gallery: `out/emerge_01_aaa_stills.html` (`http://127.0.0.1:8787/emerge_01_aaa_stills.html`).

### Pending Work (Track 3)
1. **Run AAA HDR Keyframe Stills + 205-Frame Movie Bake:** Once host GPU & RAM (`memory pressure normal`) open up, run:
   - `agent-build --gpu --max-minutes 15 "Emerge 01 AAA keyframe stills" uv run python scenes/monolith_golem/render_aaa_stills.py`
   - `agent-build --gpu --max-minutes 45 "Emerge 01 205-frame HDR movie bake" uv run python scenes/monolith_golem/bake_emerge_01_movie.py`
   and mux with `out/emerge_01_hero/emerge_01_master_8p5s.wav`.
