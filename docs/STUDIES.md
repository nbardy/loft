# Loft Look-Dev Studies, Shader Balls & Pairwise Reflection Guide

A **Study** in Loft is a standardized, reproducible multi-bounce HDR look-dev scene + capture script designed so humans and AI agents can:
1. Evaluate any material or character honestly across scales, lighting rigs, and real reference photographs,
2. **Branch, iterate, and reflect** without layout/lighting confounders,
3. Archive matched A vs. B renders + frozen `.loft`/`.wgsl` sources + `pair/*` git tags for pairwise aesthetic voting.

---

## 1. The Standard Study Layout (Always Use the Same Rig!)

Never judge a material from one flat 2D square or a single-bounce diffuse preview. A complete Loft Material Study renders **all five views** in the **same calibrated multi-bounce HDR studio lighting** (`Film Studio` softboxes + `Grazing Rake`):

| Panel | Physical Spec | What It Proves |
| --- | --- | --- |
| **1. Multi-Scale Strip** | `12 mm · 96 mm · 480 mm · 1,800 mm · 10 m` (or `6 m` for bark/cloth) | Micro sharpness up close AND organized non-repeating macro at vista scale (no mottling, no repeating knots/tiles). |
| **2. Multi-Seed & Live Edit** | `Seed 1 · Seed 2 · Seed 3` + live parameter edit | Each seed generates a distinct physical history (not a shifted copy of one tile); sliders update all scales coherently. |
| **3. Anchored Zoom Strip** | `1,800 mm → 480 mm → 96 mm → 24 mm → 6 mm` locked to ONE feature | Macro seams/folds stay locked while micro threads, scratches, or crystals resolve continuously with zero pop or brightness drift. |
| **4. 3D Industry Shader Ball / Specimens** | Shader ball (or sphere + beveled block + draped cloth / trunk cylinder) under **Film Studio** + **Grazing Rake** | Grazing Fresnel, anisotropic sheen, silhouette/normal continuity across 3D curvature and `0/2π` seams, zero 2D XY stretching. |
| **5. PBR AOV Breakdown + Photo Compare** | `Albedo · World Normal · Roughness · Beauty` + side-by-side **real reference photograph** | Proves specular highlights and gloss are physically computed (not painted into albedo) and grounded in real optics. |

---

## 2. Working Reference Templates in This Repo

Start by copying and adapting one of these proven templates rather than inventing a new ad-hoc harness:

1. **Multi-Bounce HDR Studio & Shader-Specimen Template:**
   - [scenes/continuum_obsidian_sheet/main.loft](scenes/continuum_obsidian_sheet/main.loft), `studio.wgsl`, `capture.py`
   - Complete multi-scale (`12 mm → 10 m`), multi-seed, anchored zoom, Film Studio + Grazing Rake 3D sphere/beveled-block, PBR AOVs, HDR non-finite pixel audit, and real-photo comparison plate.
2. **3D Character / Hero Object Iteration Template ("Sets of Golems"):**
   - [scenes/monolith_golem/main.loft](scenes/monolith_golem/main.loft), `transport.wgsl`, `studio_lights.wgsl`
   - Full 16–32 SPP multi-bounce HDR raytracer with 66 per-part deterministic seeds & rock-local frames (`RayBlocks[hit.id]`), Hero + `2.5×` face/shoulder close-up layout. Swap in any Continuum material to test how it reads on complex 3D forms!
3. **Continuum Core Math Gate Template:**
   - [scenes/continuum_moment_verify/main.loft](scenes/continuum_moment_verify/main.loft), `run_verify.py`
   - Proves exact linear-moment variance folding (`C = Q − μμᵀ`), 3-way triplanar normal continuity, and clean-frame skipping before look-dev.
4. **Directional Cylinder / Seam-Closure Template:**
   - [scenes/continuum_granite_bark_sheet/bark.loft](scenes/continuum_granite_bark_sheet/bark.loft), `capture.py`
   - Shows periodic `0/2π` cylindrical trunk wrapping with front-face seam verification (`< 0.001` error).

---

## 3. Branching, Reflecting & Pairwise Voting Loop

When iterating on a material or character:
1. **Isolate in a Cambium worktree:** `git cambium add -b hero/<topic> -name <name> -ephemeral ~/git/_wt/<name>`.
2. **Inspect real reference photos first** (Unsplash / CC0 / domain captures) and write down the physical causes you are modeling (e.g. satin weave twill angle, yarn twist, anisotropic sheen, micro-fuzz, fold compression) — NEVER start from raw Voronoi/Perlin noise.
3. **Render in multi-bounce HDR PBR** via `agent-build --gpu-burst --gpu-util 50` (or exclusive `--gpu` for final benchmarks).
4. **Visually inspect EVERY `.webp` at 1:1** alongside the reference photo and PBR AOVs. Be brutally honest: reject plastic sheen, regular grids, airbrushed smoothness, or uncoupled splotches even if automated metrics pass.
5. **Comment decisions in code & commit incrementally with `Motivation:` bodies** explaining what failed in the previous pass and what changed.
6. **Preserve pairwise evidence before removing the worktree:** copy before/after plates and frozen sources into `out/pairwise_*` and tag milestones (`pair/<name>`) so every iteration trains future 3D pairwise aesthetic models.
