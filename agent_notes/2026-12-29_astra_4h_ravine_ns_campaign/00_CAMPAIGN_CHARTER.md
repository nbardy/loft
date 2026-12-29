# 4-Hour GPT-6.3-Astra Ultra Campaign — Closing the Structural Gap on `ravine_loft` & `north_shore_v7`

**Start Time:** 2026-12-29 01:48 JST
**Target Horizon:** ~4 hours across 4 disciplined Epochs (Review & Blueprint → Structural `stdlib/` Foundation → Dual-Scene Rebuild & Live Metal Verification → Ruthless Opus-Driven Structural Polish & Final Scorecard)
**Hard Invariants:**
- **Strictly `0 LOC` in `crates/`** — all breakthroughs live in composable, forkable `stdlib/` + scene `.loft`/`.wgsl`.
- **100% `det: true`**, `0 B` workgroup shared memory unless strictly deterministic & justified, `0` WGSL holes (`loft wgsl-check --forbid-holes`), `0` screen-space derivatives (`fwidth`/`dpdx`/`dpdy`) in deterministic passes.
- **No GPU execution inside Astra workers** — workers run CPU analysis, WGSL/Loft edits, `loft wgsl-check --forbid-holes --json`, and `loft check --offline --json` ONLY. Orchestrator runs all live Apple M4 Metal renders (`1280×720`, `f32`, `det-only`) and independent `claude -p --model opus` audits between epochs.
- **Honest Metrics Only:** Always report deduplicated unique nonblank LOC alongside raw LOC, true `220×220→512px` zoomed detail crops, and `contended=False` M4 Metal p50/p95 timings.

---

## Baseline Entering Campaign (Round 6 Verified)

| Scene | Raw LOC | Unique Nonblank LOC | Runtime VRAM | Live M4 Metal p50 / p95 (`1280×720`) | Claude Opus R6 Score |
|---|---:|---:|---:|---:|---:|
| **Ravine WebGPU Baseline** | 18,802 | **8,130** | `2.37 GiB` buf + `728 MiB` tex | *Browser WebGPU* | **8.5 / 10** |
| **Stock North Shore v6** | 2,725 *(excl. `stdlib`)* | **2,253** *(excl. `stdlib`)* | Multi-atlas + BVH | *Unprofiled* | **6.5 / 10** |
| **Loft `scenes/ravine_loft/` (R6)** | 1,922 *(+2,257 `stdlib`)* | **1,456** | **47.67 MiB** | **15.29 / 17.43 ms** (`contended=False`) | **6.3 / 10** |
| **Loft `scenes/north_shore_v7/` (R6)** | 1,925 *(+2,257 `stdlib`)* | **1,393** | **33.58 MiB** | **8.36 / 9.61 ms** (`contended=False`) | **6.0 / 10** |

**Target Outcome:** Push **`north_shore_v7` decisively PAST Stock North Shore v6 (`6.5 → 7.5–8.2/10`)** AND push **`ravine_loft` from `6.3 → 7.8–8.5/10`** (closing the structural gap to Ravine while remaining **`>= 2×–5×` leaner in unique LOC**, **`>= 15×–40×` leaner in VRAM**, **`100% det: true`**, and **`<= 16.0 ms` p95 (`>= 60 FPS`) at `1280×720` on Apple M4 Metal**)!

---

## Epoch Roadmap

- **Epoch 1 (`epoch_1_review/`):** 4 parallel GPT-6.3-Astra Ultra deep reviews of `docs/research/ravine_deep_study/`, our R6 side-by-side plates, our 4 new `stdlib/` modules, existing `stdlib/botany/` + `stdlib/lighting/` + `scenes/north_shore_v6/`, and both Loft scenes — producing exact, zero-fluff structural blueprints for Epoch 2.
- **Epoch 2 (`epoch_2_stdlib/`):** 4–5 parallel GPT-6.3-Astra Ultra builders implementing the highest-ROI structural `stdlib/` upgrades (true 3D multi-species curved foliage/branching + silhouette moss tufts, real startup 3D voxel canopy indirect bounce + sky-opening light field, load-time correlated material/height/slope-mip bake cutting terrain/gorge pass `7.6 → <3 ms`, and physically banked shoreline + deep reflective water + continuous caustics + TAA/AA).
- **Epoch 3 (`epoch_3_scenes/`):** 2–4 parallel GPT-6.3-Astra Ultra builders upgrading BOTH `scenes/ravine_loft/` and `scenes/north_shore_v7/` onto the Epoch 2 structural stack → live Apple M4 Metal renders (`1280×720`) + `contended=False` profiles + independent Claude Opus audit.
- **Epoch 4 (`epoch_4_polish/`):** Ruthless Opus-driven 4× Astra Ultra structural polish pass fixing every defect caught in Epoch 3 → final live Apple M4 Metal verification, honest scorecard, and final Claude Opus audit!
