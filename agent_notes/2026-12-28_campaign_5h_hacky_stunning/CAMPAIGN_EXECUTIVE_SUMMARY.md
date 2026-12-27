# 5-Hour Autonomous Campaign Executive Summary — "Hacky, Fast, Visually Stunning Shaders"

- **Campaign Window:** 2026-12-28 (`4` Rounds × `12` Fresh Subagents = **`48` Subagents**: `24 Gemini Neon (High)` + `24 Gemini Helium (High)`)
- **Code Discipline:** Strictly **`0 LOC` in `crates/`**, `0` Gaussian splats, `100% det: true` & `0 B` workgroup shmem across all `48` lanes, all live renders & boosted profiles verified on Apple M4 Metal (`1024×1024`, `--precision f32 --variant det-only`), audited independently at every round by **Claude Opus** (`zero-inflation`).

## 1. Four-Round Verified Progression (Independent Claude Opus Scores & Live Apple M4 Metal `f32` p95)

| Flagship Track | Round 1 | Round 2 | Round 3 | **Round 4 (Final)** | Speedup vs R1 | Equal-Speed `0.5°/f` Flicker |
|---|---:|---:|---:|---:|---:|---:|
| **Male NEON v4** (Closed-mouth Elba + 8-seg Coils) | `6.5` (`>10 ms`) | `6.4` (`7.16 ms`) | `7.3` (`5.87 ms`) | **`7.6` (`3.94 ms` p95)** | **~3.7× vs OpenPBR** | `5.99%` (coils) |
| **Spider-Verse / Hades v4** (Brooklyn skyline) | `6.8` (`13.1 ms`) | `7.2` (`2.00 ms`) | `7.4` (`2.85 ms`) | **`7.5` (`2.49 ms` p95)** | **5.26×** | `1.88%` (`-44%` vs R3) |
| **Male Studio v4** (Rembrandt) | `6.5` (`>10 ms`) | `6.4` (`7.16 ms`) | `7.0` (`6.01 ms`) | **`7.4` (`3.93 ms` p95)** | **~3.5× vs OpenPBR** | `4.22%` |
| **Arcane / Fortiche v4** (Piltover lamp + Zaun mist) | `6.0` (`12.7 ms`) | `7.1` (`2.35 ms`) | `7.2` (`3.36 ms`) | **`7.3` (`3.20 ms` p95)** | **3.97×** | **`0.73%`** (hero) / `1.05%` (`-32°`) |
| **Rodin Clay / Recess Bronze v4** | `4.8` (`5.0 ms`) | `6.6` (`1.59 ms`) | `7.1` (`1.84 ms`) | **`7.2` (`1.48–1.51 ms` p95)** | **~3.4×** | `1.27%` / `2.95%` |
| **Shinkai Cumulus v4** (`on_dirty` baked sky) | `5.8` (`12.8 ms`) | `6.6` (`2.39 ms`) | `6.7` (`2.62 ms`) | **`6.9` (`2.67 ms` p95)** | **4.79×** | `1.97%` |
| **Top-3 Distinct-Style Mean** | `6.5 / 10` | `7.0 / 10` | `7.3 / 10` | **`7.5 / 10`** | **`15 / 17` views `<= 5 ms` p95** | — |

## 2. Core Thesis Verdict
- **Appeal per millisecond — DECISIVE WIN:** `Male Neon v4` (**`7.6 / 10` at `3.94 ms` p95**) matched our best-ever Epoch-6 physical OpenPBR portrait (`elba_v`, `7.6 / 10` at `14.67 ms` p95) at **`3.7×` less GPU time**, beat physical fast mode (`6.4 / 10` at `13.78 ms`) by **`+1.2` points**, and beat 64-spp offline cinema (`7.3 / 10`) by **`+0.3` points** — while our stylized looks (`Spider-Verse 7.5 @ 2.49 ms`, `Arcane 7.3 @ 3.20 ms`, `Clay/Bronze 7.2 @ 1.48 ms`) run at **300–675 FPS** live on Apple M4 Metal `f32`.
- **Where the biggest speed wins actually came from:**
  1. Replacing legacy `3.13M`-vert `Groom.bin` (`11.5 ms`) with **opaque hardware-Z sculpted clump hair** (`~0.14–0.41 ms`, **~30–65× faster**).
  2. Cutting portrait-distance Inés coils to **`17,700` 8-segment coils + baked `96×88×64` 3D density volume** (`0.74–0.75 ms` `coil_hair`) + exact `346,002` Elba verts + `cull: back` + 7-load hybrid bilinear `Skin.bin` + VS-only `HairVol` shadow.
  3. Baking complex stylized skies (`on_dirty` `SkyTex`) once (`0.00 ms`/frame).

## 3. Staged Reusable Library (`out/campaign_5h_hacky_stunning/round_4/stdlib_hacky_pack/`)
Five zero-binding, zero-landmark WGSL modules (`2,499` LOC total) + 4 concise examples (`138–158` LOC each) verified offline & live on Metal:
- **Ready to promote after minor polish (Opus audit):** `styles/sculpture_museum.wgsl` (soften patina crease edge, time `ex03`), `post/ink_and_motion.wgsl` (without joined-hair skull line), `groom/clump_and_coil_shade.wgsl` (wire into Male Hero).
- **Hold for targeted polish before tracked `stdlib/` promotion:** `styles/comic_spiderverse.wgsl` (move lip shading into module so `ex01` keeps lips; rename neutrally e.g. `comic_halftone.wgsl`), `styles/painterly_arcane.wgsl` (parameterize hair color so Elba doesn't turn ginger; optimize 3-dir triplanar brush so Orc/Elba Arcane clear `<= 5 ms` p95; rename neutrally `painterly_gouache.wgsl`).
- **Do NOT promote:** `clump_hair_v4.bin` (crown parting shards & temple edge still visible in Clay/1:1 zoom).

## 4. Honest Gaps & Next Frontier (Breaking Past `8.0 -> 9.0 / 10`)
1. **Author the Character, Not Just the Shader:** Pushing from `7.6` to `8.3–9.0/10` requires sculpting dedicated stylized head + seamless parting hair + expressive poses/acting (readable at thumbnail size) + body/costume/staging — not more post-filters on one scan-based head.
2. **Remaining Surgical Bugs Logged Clearly:** Woman crown parting shards & temple step, Male Neon gold rim black seam + parted mouth slit + `5.99%` coil flicker at `0.5°/frame`, `Orc/Elba Arcane` `5.05–6.65 ms` triplanar brush cost, and adding post-warmup load-control support when `crates/` work is authorized.

## 5. Key Artifacts
- Master 4-Round Visual Progression: `CAMPAIGN_R1_TO_R4_PROGRESSION.webp`
- Final Independent Audit: `FINAL_5H_CLAUDE_OPUS_AUDIT.md`
- Round 1–4 Audits & Sheets: `round_1/`, `round_2/`, `round_3/`, `round_4/`
- Mid-Point Reflection: `MIDPOINT_REFLECTION.md`
- Staged Reusable Modules: `out/campaign_5h_hacky_stunning/round_4/stdlib_hacky_pack/` (`README.md`, `CATALOG.md`)
