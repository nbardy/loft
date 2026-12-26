# Loft Character Engine — Master Organization, Architecture & Future Plan

**Date:** 2026-12-26  
**Status:** Organized Wrap-Up & Handoff Hub (after 5 sprints, 55+ experiments, 2× `gpt-6.3-astra --effort ultra` audits, 3× `gpt-6.3-astra --effort xhigh` frontier math lanes, and 2× `claude -p --model opus` adversarial reviews).  
**Architectural Red Line Upheld:** **`0 LOC` modified in `crates/`**, **`0` tracked repo files modified** across all experiments.

---

## Start Here — The 4 Master Documents

| Document | Audience | What It Gives You |
|---|---|---|
| **[01_CATALOG_KEEP_KILL_INSPIRE.md](01_CATALOG_KEEP_KILL_INSPIRE.md)** | Everyone | Full chronological catalog of all 5 sprints (`gnm_frontier_12`, `gnm_wave2`, `aaa_face_sprint`, `aaa_hero_unified`, `astra_frontier_sprint`), the strict **4-Bucket Decision Matrix** (Keep→`stdlib/`, Incubate→`experimental_lib/`, Inspire, Retire/Kill), the complete **Visual Proof Gallery** (120 verified `file://` links), and thematic index of all 12 prior strategy docs. |
| **[02_STDLIB_VS_EXPERIMENTAL_ARCHITECTURE.md](02_STDLIB_VS_EXPERIMENTAL_ARCHITECTURE.md)** | Engine Architects | Exact **`stdlib/` vs. `experimental_lib/`** split for `main` (`0 LOC` in `crates/`), target directory trees (`stdlib/groom/`, `stdlib/materials/`, `stdlib/rig/` vs. `experimental_lib/{gnm,mechanics,hemodynamics,optics}/`), the **7-buffer `actor` packing & SHA-256 single-baker ABI**, and the **6-point Graduation Protocol** (`experimental_lib/` → `stdlib/`). |
| **[03_ENGINEERING_EXECUTION_PLAN.md](03_ENGINEERING_EXECUTION_PLAN.md)** | Builders / Sprint Leads | Ranked top-5 bottlenecks + concrete **Milestones E0 → E4** taking us from `4.5/10` component prototypes to one certified **`< 10 ms` @ `1024²` MetaHuman-grade Human Hero** first (line-by-line table of all 7 P0 + 11 P1 Opus merge-gate bugs, replacing Lane A’s `21 ms` global-atomic shadows, real Blender/USC-HairSalon groom import, exclusive M4 certification, then Orc/multi-identity & `~/git/skyrim_max/` handoff). |
| **[04_FRONTIER_RESEARCH_AND_PAPERS_PLAN.md](04_FRONTIER_RESEARCH_AND_PAPERS_PLAN.md)** | Research / Papers | Honest scientific triage (3 proven CPU breakthroughs vs. 2 falsified hypotheses), **3 Flagship Publishable Paper Tracks** (**R1** SIGGRAPH/TOG Directional Determinant Flesh, **R2** HPG/EGSR/SIGGRAPH Analytic 2nd-Antiderivative Lock Visibility, **R3** EGSR/JCGT GGX-Corrected 2-Node Arcsine Micro-Buckling), the **Cross-System Synergy Matrix** (fur, grass, cloth, leather, sweat/burn/magic PDEs), and the Tier-2 moonshot backlog. |
| **[05_SPRINT_LEDGER_AND_RESEARCH_TRACKER.md](05_SPRINT_LEDGER_AND_RESEARCH_TRACKER.md)** | Tracking / Leads | Complete living ledger of **Completed Sprints (S0–S7)**, **Pending Engineering Sprints (E0–E4)**, **Pending Research Directions (R1–R4 + M1–M5)**, and the **Canonical Same-Head Timelapse Protocol**. |
| **[13_ASTRA_ULTRA_9LANE_COOK_REPORT.md](../2026-12-25_vera_gnm_strategy/13_ASTRA_ULTRA_9LANE_COOK_REPORT.md)** | Sprint S6 | Wave 1+2 9-lane `gpt-6.3-astra --effort ultra` (~2.5M tokens) + M08 v2 live M4 Metal renders + Paper Kill-Tests (Lanes 7, 8, 9). |
| **[14_WAVE3_ASTRA_ULTRA_AND_M09_REPORT.md](../2026-12-25_vera_gnm_strategy/14_WAVE3_ASTRA_ULTRA_AND_M09_REPORT.md)** | Sprint S7 (Latest) | Wave 3 6-lane `gpt-6.3-astra --effort ultra` (Lanes 10–15: Paper #1 3D Glossy Cavity GPU `0.24 ms`, Paper #2 R1 Continuous Contact `15/15`, Paper #3 EGSR Hermite `99.66%` & `0.935 ms` GPU, Hair v3 `2.58 ms`, Codex #2 Ranks #4/#5 kills, M09 Orc shard & Age-70) + **M09 Unified Hero (`19.8 ms` p50 Human, `13.3 ms` Orc, Claude Opus `6.4/10` overall, `7.1/10` Orc, `7.0/10` macro)**. |
| **[paper_figures/README.md](paper_figures/README.md)** | Papers / Repro | Version-controlled **Publication-Grade Figures & Reproducibility Bundle** (`23` plates, `31` exact Python/WGSL generator scripts, `19` compact JSON/CSV/LaTeX summaries & `PAPER.md` — zero heavy `.bin`/`.npz` bloat). |
| **[timeline/evolution_master_sheet.webp](timeline/evolution_master_sheet.webp)** | Visual Progress | Version-controlled **Same-Head Evolution Archive** through **M09 Human (`6.4/10` Opus) & M08 Weta Orc (`7.1/10` Opus)** (`timeline/frames/`, `timeline/manifest.json`, `timeline/build_timelapse.py`, plus animated WebP timelapses). |

---

## 60-Second Executive Decisions

### 1. What We Keep vs. Kill
- **PROMOTE TO `stdlib/` (after E0 bug fixes):** Converged `h = sin γ` Chiang LUT (`0.109%` error, `0.999998` furnace), Analytic 2nd-Antiderivative `H_θ(u)` Lock Visibility + deterministic 16×16 tile-bitset local K4 (`comb_guides 0.15 ms`, `resolve 6.1 ms → ~2.5 ms`), Exact Wrinkle Arclength + GGX-Corrected 2-Node Arcsine Quadrature (`94.94%` RMSE win, `0.326%` dark-skin zoom drift), Unified `RigEmitter` + `21 MiB` compact `u32` 3-mip atlas + exact RGB Burley CDF (`2.2e-16` invariance), Rodrigues continuous tangent frame (`0.049°` vs `140.2°`), exterior lid-margin lash binding (`0/392` inward roots), CoR/DQS skinning, `packed8` CSR crowds, RK4 diffeomorphic wrap.
- **INCUBATE IN `experimental_lib/`:** Single SHA-256 coherent GNM baker & BioSkin recipes, Directional Determinant-Constrained Flesh (`1,514 → 0` inversions, `15/15` exact volume — method ready to share with `~/git/skyrim_max/` post-`e22.py`), Conserved `0.164 ms` Exponential-Split Dermal Blood PDE (`1.56e-7` drift), `+760`-tri lip subdiv, Stage-1 invert & 2D guided search.
- **THROW AWAY / RETIRE:** `lane03` additive OIT hair, `aaa_hero_unified` binary `0.5` solid hair cutout, procedural Python hairstyles (`build_grooms_v2.py` scalp/beard curves), raw vertex-only Piola contact kernel (`3.62 mm` triangle-interior depth, `422` collar flips), Lane A’s `21.0 ms` global-atomic `deep_min`/`deep_sum`, and all multi-baker symlink Frankensteining.

### 2. Immediate Next Order of Execution
1. **E0 (3–4 days):** Fix all **7 P0 + 11 P1** Claude Opus merge-gate bugs, build the **single SHA-256 coherent baker** (7-buffer `actor` packing), and replace Lane A’s `21 ms` global-atomic deep shadows with `< 1 ms` tiled/box deep opacity + per-knot lighting.
2. **E1 (4–6 days):** Adapt `tools/loft-verify/mhr/curves.py` to import **one real artist-authored Blender / USC-HairSalon hairstyle** into Lane A’s 3-scale `H_θ(u)` lock engine + author one sculpted human hero identity & Duchenne smile (killing the #1 visual bottleneck).
3. **E2 (3–4 days):** Certify **ONE unmistakable `< 10 ms` @ `1024²` Human Hero** on exclusive `--zero-contention` Apple M4 Metal (`0.000 mm` neutral drape, `20°` gaze check, 3-rig studio/raking/daylight, true 1:1 native HDR crops).
4. **E3–E4 & Papers R1–R3:** Generalize to 2nd human identity + Orc hero, hand `directional_flesh_teacher.py` to `~/git/skyrim_max/` (splitting muscle ring vs. contact first), promote verified modules into `stdlib/` + `experimental_lib/` on `main`, and execute the 3 flagship paper tracks!

---

## Archive & Raw Evidence Directories
- **Prior 12 Strategy, Audit & Review Docs:** [`../2026-12-25_vera_gnm_strategy/README.md`](../2026-12-25_vera_gnm_strategy/README.md)
- **Sprint Workspaces (Raw Evidence — Kept Intact):**
  - Wave 1 (12 Frontier Exps): [`../../out/gnm_frontier_12/`](../../out/gnm_frontier_12/)
  - Wave 2 (12 Lanes × 3 = 36 Exps): [`../../out/gnm_wave2/`](../../out/gnm_wave2/)
  - AAA Face Sprint (Bald BioSkin): [`../../out/aaa_face_sprint/`](../../out/aaa_face_sprint/)
  - Unified AAA Hero + 33 Opus Fixes: [`../../out/aaa_hero_unified/`](../../out/aaa_hero_unified/)
  - Astra `xhigh` + Helium 5-Lane Frontier Sprint: [`../../out/astra_frontier_sprint/`](../../out/astra_frontier_sprint/)
