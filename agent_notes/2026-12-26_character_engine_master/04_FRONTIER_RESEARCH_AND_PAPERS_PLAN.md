# 04 — Frontier Research, SIGGRAPH/TOG Paper Pipeline & Cross-System Multiplier Plan

> **Status:** Research Master Plan (2026-12-26) · **Architectural Invariant:** `0 LOC` in `crates/` — every runtime shader, LUT, schedule, and solver lives in `stdlib/` / `tools/loft-verify/` (or isolated `out/` lanes until promoted).  
> **Primary Evidence Base:** [11_ASTRA_ULTRA_FRONTIER_MATH_IDEAS.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/11_ASTRA_ULTRA_FRONTIER_MATH_IDEAS.md) · [03_frontier_research_training_and_inference.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/03_frontier_research_training_and_inference.md) · [12_FINAL_OPUS_MERGE_GATE_REVIEW.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/12_FINAL_OPUS_MERGE_GATE_REVIEW.md) · [Lane A REPORT](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_a_hair_locks/REPORT.md) · [Lane B REPORT](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_b_piola_contact/REPORT.md) · [Lane C REPORT](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_c_wrinkle_optics/REPORT.md)

**Guiding Thesis:** Conventional character pipelines discard physical information at every representation boundary—hair grooms lose *directional gap structure*, volumetric lips lose *orientation feasibility and contact force localization*, and compressed skin loses its *non-Gaussian slope distribution*. Each information loss has a compact mathematical remedy ideally suited to Loft's **offline-operator + deterministic-WGSL** architecture.

**Sequencing Discipline:** Paper tracks and Tier-2 moonshots are **explicitly gated behind E2 (one shippable human hero on exclusive GPU timing)**. Nothing in this document authorizes expanding `crates/` or bypassing falsifiers.

---

## 1. Honest Scientific Triage: What Already Cooked vs. What Failed Falsification

### 1.1 Proven Breakthroughs (CPU-Validated + Standalone Statically Clean)

| Breakthrough | Lane / Idea | Key Verified Evidence on Disk | Open Caveats / Remaining Gaps |
|---|---|---|---|
| **Analytic 2nd-Antiderivative Lock Visibility $H_\theta(u)$** | Lane A / Idea #1 | Coverage MAE **`0.01374`** (`< 0.025`); joint two-ray gap error **`0.00205–0.00295`** across `0.125 / 0.25 / 0.5 / 1.0 px` (`< 0.025`); motion luminance drift **`0.8033%`** (`< 1.5%`); Chiang LUT max projected error **`0.1091%`** (`< 1%`); white-furnace **`0.999998`** ($\le 1$); inward lash roots **`0/392`**; max bend **`30.535°`** (`< 60°`); **`3.51%`** explicit curve fraction (`29,728 / 32,768` residual segments, `8 MiB` LUT, `11/11` deterministic passes, `6/8` max storage buffers). | Joint two-ray estimator is **CPU-only** today (not yet in WGSL). Standalone contended M4 render took `33.55 ms` p50 (`key_depth 10.73`, `deep_min 10.60`, `deep_sum 10.50`, `resolve 6.16 ms`) — needs dual-shadow/tile-candidate optimization + linear-depth/camera integration fixes flagged by [Opus Merge Gate](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/12_FINAL_OPUS_MERGE_GATE_REVIEW.md). |
| **Directional Determinant-Constrained Finite-Strain Flesh** | Lane B / Idea #5 | Independent scalar solver (all **15/15** real GNM-derived lip cases, 60 ablation solves): inverted tets **`1,514 → 0`**, patch volume passes **`0/15 → 15/15`**, contact passes **`1/15 → 12/15`** (Variant D), **`0`** surviving all-held inversions, `min J = 0.01632`, lateral area expansion **`1.256×`**. Separate Python teacher (12/15 cases before 10-min CPU timeout on Orc 19): inverted tets **`1,236 → 0`**, **`277`** all-held inverted tets released via weighted integer cover (**`113`** anchor releases), patch volume error **`≤ 3.66e-13%`**, max affine error **`≤ 7.03e-12`**. | **`0/15`** cases met convergence tolerance within 12 directional sweeps; worst contact remained **`9.745 mm`** (scalar) / **`2.500 mm`** (12-case Python); mouth opening regressed from `9/15` to **`5/15`** in Variant D (ring & contact enabled together — must be ablated separately!). |
| **GGX-Harmonic-Corrected 2-Node Arcsine Quadrature + Conserved Blood Graph PDE** | Lane C / Ideas #6 & #7 | **12/12 CPU gates passed.** Elliptic inverse LUT error **`0.000195%`** (`< 0.1%`); arclength error **`0.000229%`** (`< 0.5%`); dark-skin zoom drift **`0.326%`** (`< 3%`); highlight RMSE win **`94.94%`** vs. matched Gaussian & **`98.41%`** vs. roughness fold (`≥ 25%`); rigid-rotation activation **`0`** (`20,823` tris, `32` rotations). Blood graph (`4,096` nodes, `12,193` edges, `10` conflict-free colors, `104` seam connections, `0` opposing-lip edges): drift **`1.56e-7`** over 600 steps (`< 1e-4`), min mass **`3.595 ≥ 0`**, peak spatial RMSE **`0.282%`**, contact-region RMSE **`1.56%`**, center blanching **`51.66%`**, peripheral hyperemia **`11.66%`**, scar flux blocking **`80.91%`** (persisted under 2× refinement to `8,192` nodes). Standalone contended M4 `redistribute` pass: **`0.163 ms` p50** (`0.164 ms` sample; `0.243 ms` p95). | Integrable phase projection carries **`63.12%`** weighted gradient discrepancy against the anatomical Langer target. Blood RMSE is `0.282%` in resting-fill units, but **`7.90–10.41%`** when normalized by the redistribution signal alone. Blood solver currently consumes a scripted `pressure()` fixture (no lane emits calibrated contact pressure yet). Wrinkle optics win is proven against GGX area panels — must be spliced cleanly at the specular block of Lane E (`:1037-1047`). |

### 1.2 Falsified & Partial Hypotheses (What Failed — and Why That Was Valuable)

Every falsified hypothesis saved weeks of wasted GPU optimization and sharpened the real math:

| Falsified / Partial Hypothesis | Measured Failure Mode | Root Cause Diagnosed | Direct Lesson / Engineering Action |
|---|---|---|---|
| **Naive Quadrant-Product Lock Visibility** ([Lane A `metrics_lane_a.json`](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_a_hair_locks/metrics_lane_a.json)) | Directional two-ray gap error reached **`0.08642`** at `0.125 px`, **`0.07330`** at `0.25 px`, and **`0.05207`** at `0.5 px` — failing **3 of 4** gates (`< 0.025`). | Multiplying independent quadrant transmittances $(1 - \alpha_{\ell k})$ discards **within-span joint overlap** at sub-pixel lags smaller than a lock/fiber width. | Adding an analytic joint same-span overlap query from $(H, H')$ collapsed worst-case error **`29×` (`0.08642 → 0.00295`)**. **Next:** port that joint query into the WGSL resolve pass. |
| **Vertex-Only Moving Piola Contact Kernel** ([Lane B REPORT](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_b_piola_contact/REPORT.md)) | Beat fixed rank-16 RBF (**`82.71%`** vs. **`11.13%`** pre-guard exterior reduction; witness-weighted rank-16 **`54.62%`**) and reached `92.33%` combined reduction, **but FAILED 4 safety gates**: post-guard exterior triangle-interior depth **`3.620 mm`** (`< 0.05 mm`), worst fold p98 increase **`+54.03°`** (`< +3°`), **`422`** new collar inversions, dental–skin crossings rose **`15,677 → 21,959`**. `15/30` poses required damped volumetric transport ($\beta < 1$) to keep positive determinants. | (1) Exterior **vertex-only** guards leave triangle interiors deeply penetrated by curved tusks/teeth; (2) single-step divergence-free Gaussian impulse kernels ignore surface bending/fold energy and local chart invertibility. Standalone contended M4 `solve1+2+3` took **`3.43 ms` p50** (`1.24 + 1.10 + 1.09 ms`), ~10× above the initial `0.12–0.35 ms` estimate. | **Reject for production.** Any future contact reduction MUST constrain **triangle interiors, edge midpoints, and positive-Jacobian volumetric charts** directly (see Tier-2 Backlog §4.3). |
| **Bare 2-Node Arcsine Quadrature (Uncorrected)** ([Lane C `uncorrected.json`](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_c_wrinkle_optics/uncorrected.json)) | Failed dark-skin zoom drift (**`16.27%`** vs. `< 3%`) and barely beat Gaussian (**`12.37%`** vs. `≥ 25%`!). | Two-node Jacobi quadrature matches slope moments through degree 3, but fails to capture the sharp nonlinear GGX tail curvature across pixel footprint transitions on low-albedo skin. | Adding an **analytic GGX harmonic residual correction** (keeping **exactly 2** lighting evaluations!) cut zoom drift **`50×` (`16.27% → 0.326%`)** and raised RMSE win **`7.7×` (`12.37% → 94.94%`)**. Never omit the uncorrected ablation from Paper R3! |

### 1.3 Operational Note on GPU Timing State

> [!WARNING]
> **Contended standalone profiles exist; exclusive integrated renders do not.** After [12_FINAL_OPUS_MERGE_GATE_REVIEW.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/12_FINAL_OPUS_MERGE_GATE_REVIEW.md) was written (noting zero GPU renders), standalone contended `profile_gpu.json` + `gpu_render_1024.webp` runs landed in Lanes A, B, and C (`Apple M4 (Metal)`, `contended: true`, 60 frames):
> - **Lane A:** `33.547 ms` p50 (`40.071 ms` p95) — dominated by `key_depth` (`10.726 ms`), `deep_min` (`10.602 ms`), `deep_sum` (`10.500 ms`), `resolve_hair_locks` (`6.162 ms`).
> - **Lane B:** `6.097 ms` p50 (`11.650 ms` p95) — `solve1+2+3` = `3.431 ms`, `readback` = `2.031 ms`.
> - **Lane C:** `6.445 ms` p50 (`9.863 ms` p95) — `redistribute` = **`0.163 ms`**, `skin_view` = `4.771 ms`, `expose` = `0.764 ms`.
>
> **None of these are exclusive timings or integrated lit-face renders.** Paper submission benchmarks require 30 warmup + 120 timed frames under exclusive GPU lock, plus the 7 P0 integration fixes catalogued in Opus's review.

---

## 2. Three Flagship Publishable Paper Tracks

Prior art discipline: distinguish **inherited mathematical tools** from **proposed novel contributions**, and plan a formal related-work audit before locking venue titles.

---

### Paper Track R1 — SIGGRAPH / TOG (Mechanics)

**Working Title:** *Exact Directional Determinant-Constrained Finite-Strain Soft Tissue and Anchor-Feasibility Preprocessing*  
**Target Venue:** **SIGGRAPH Technical Papers / ACM Transactions on Graphics (TOG)** (strong joint submission opportunity with **`~/git/skyrim_max/`**).  
**Secondary Venue (if scope narrows to contact/lip repair):** SCA (Symposium on Computer Animation) or CGF.

#### Core Mathematical Novelty
- **Inherited ingredients:** Matrix determinant lemma, active-strain isochoric decomposition $A_e = s_e a_e a_e^\top + s_e^{-1/2}(I - a_e a_e^\top)$, and locally injective deformation barriers ([Schüller et al. 2013](https://igl.ethz.ch/projects/LIM/LIM-2013-schueller.pdf)).
- **Proposed contributions (3-part synergy):**
  1. **Exact finite-step affine determinant identity:** Restricting every free node update to a shared spatial direction $d$ ($x_i' = x_i + d q_i$) makes the deformation-gradient determinant *exactly affine* in $q$ with zero linearization error:
     $$J_e' = J_e + d^\top \operatorname{cof}(F_e) \nabla_X q_e = J_e + B_e(d) q.$$
     Both orientation safety ($B_e(d)q \ge J_{\min} - J_e$) and **exact patchwise volume preservation** ($\sum_{e \in P} V_e^0 B_e(d) q = V_P^\star - \sum_{e \in P} V_e^0 J_e$) become **exact linear constraints**, while the Neo-Hookean + log-barrier subproblem becomes strictly **convex** over $J_e > 0$.
  2. **Prospective Anchor-Feasibility Cover:** Formulates infeasible boundary conditions ($\mathcal{B} = \{e : J_e < J_{\min},\; e \subseteq H\}$) as a weighted minimum set cover $\min_z \sum_i c_i z_i$ s.t. $\sum_{i \in e} z_i \ge 1$, releasing approximate flesh attachments before iteration 1 so no solver fights mathematically impossible all-held inversions (e.g., 10/15 real `skyrim_max` lip runs had all-held inverted tets!).
  3. **Post-solver coupling with existing anatomical solvers:** Integrates as an orientation- and volume-certifying repair/projection stage (preserving opening constraints from `skyrim_max`'s `e22.py`).

#### What Is Already Proven on Disk
- [Lane B `directional_flesh_teacher.py`](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_b_piola_contact/directional_flesh_teacher.py), `scalar_teacher.mjs`, `geometry.py`, `PROTOCOL.md`, and `metrics_lane_b.json`.
- Real GNM-derived 15-case volumetric lip benchmark (5 identities including non-human/orc cases): **`1,514 → 0`** inversions, **`0/15 → 15/15`** exact patch volume (`≤ 3.66e-13%` error on 12-case Python verification), **`277`** all-held inverted cells eliminated by **`113`** weighted anchor releases, **`1.256×`** mean lateral area expansion under compression.
- Directly addresses the documented failure of the 64k-tet partner baseline (`0/15` inversion-free, `0/5` pucker volume, `294` inverted tets in `lips-run6`).

#### Remaining Experiments / Ablations Needed for Submission
1. **Decouple Variant D:** Split active orbicularis ring vs. contact constraints (currently combined at `directional_flesh_teacher.py:368, :374`) to isolate why mouth opening dropped `9/15 → 5/15`.
2. **Solve convergence & directional locking:** Raise direction selection diversity (contact normals, PCA strain axes, lip-opening axis, random orthogonal rotations) + line-search / Anderson acceleration / warm-started continuation from `e22.py`. Run beyond 12 sweeps to quantify real convergence curves.
3. **Generalize beyond lips (required for SIGGRAPH/TOG breadth!):** Add **3 non-lip benchmarks** — e.g., (a) orc/human jaw & cheek bulge, (b) elbow/knee joint extreme flexion with rigid bone capsules, and (c) soft-tissue bar/twist stress test comparing against IPC / ADMM / Projective Dynamics / Newton-barrier.
4. **Formal runtime/memory scaling + blind visual study:** Compare wall-clock time-to-zero-inversions and time-to-1%-volume across 4k, 16k, 64k tets; include blind clay/zebra comparisons against `lips-run6` and `e22.py`.
5. **Prior-art check:** Differentiate cleanly against block-coordinate descent, cyclic coordinate descent, IPC (Li et al. 2020), progressive/trust-region inversion-free solvers, and SAP/SLIM.

#### Hard Kill Criterion
- **Kill the SIGGRAPH/TOG track (downgrade to workshop/short note)** if, after separating the ring ablation and adding anatomical directions, **directional locking prevents reaching `< 0.15 mm` contact + `< 1 mm` mouth opening + `0` inversions on `≥ 14/15` cases within 50 directional sweeps**, OR if standard damped Newton + anchor-feasibility preprocessing beats directional updates on both wall-clock time and volume accuracy across the 3 non-lip benchmarks.

#### 2-Week Sprint Plan (Post-E2)
- **Days 1–2:** Hand off `directional_flesh_teacher.py` + `geometry.py` to `~/git/skyrim_max/`; run the isolated **ring-only vs. contact-only** ablation + `e22.py` warm-start on all 15 cases (fix Orc 19 timeout via compiled/scalar runner).
- **Days 3–5:** Add adaptive direction cycling + explicit mouth-opening linear constraint; target `15/15` inversion-free, `15/15` volume, `≥ 14/15` contact & opening; measure convergence vs. sweep count.
- **Days 6–9:** Implement 3 non-lip benchmarks (joint flexion, cheek/tusk, twist/compression bar) + head-to-head baselines (Projective Dynamics / barrier Newton with and without our anchor-feasibility cover).
- **Days 10–12:** Scaling curves (4k → 64k tets), convergence proof sketch for convex directional subproblems + finite termination on non-degen patches, blind visual plates.
- **Days 13–14:** Decide go/no-go against kill criterion; draft SIGGRAPH/TOG outline + artifact repo.

---

### Paper Track R2 — HPG / EGSR / SIGGRAPH (Real-Time Fiber Optics)

**Working Title:** *Analytic 2nd-Antiderivative Projected Lock Visibility and Correlated Directional Gap Antialiasing*  
**Target Venue:** **HPG (High-Performance Graphics) / EGSR / SIGGRAPH Technical Papers** (especially strong with the inverse void-capacity grooming pairing from Idea #2).

#### Core Mathematical Novelty
- **Inherited ingredients:** Aggregated hair scattering / cluster-based strand LOD ([Huang et al., EGSR 2025](https://kuiwuchn.github.io/hairlod.html)), summed-area / antiderivative prefiltering, and Boolean-model random-set capacity functionals (stochastic geometry).
- **Proposed contributions:**
  1. **Exact $O(1)$ analytic pixel integral over 64-fiber cross-sections via $H_\theta(u)$:** Store the **second antiderivative** $H_\theta(u) = \int_{-\infty}^u (u - z) M_\theta(z)\,dz$ of the merged disjoint interval union $M_\theta(u) = \mathbf{1}_{\cup_j I_j(\theta)}(u)$ across 32 viewing azimuths × 128 transverse samples (`8 MiB` for 256-codebook). Evaluating coverage over *any* affine pixel footprint costs **4 lookups regardless of fiber count**, preserving every microscopic gap and overlap.
  2. **Joint two-ray same-span correlation closure (born from Lane A's falsification!):** Replaces naive independent quadrant products (which failed directional gaps at `0.08642`) with analytic same-span overlap from $(H, H')$, collapsing worst-case two-ray error to **`0.00295`** across `0.125–1.0 px`.
  3. **Inverse void-capacity grooming via NNLS (Idea #2):** Uses the Boolean-model identity $\log \frac{T(r,s)}{T(r)T(s)} = \sum_k \lambda_k p_k(r,s)$ — **linear in bundle intensities $\lambda_k \ge 0$!** — turning sparse hairline, clumping, and scar-margin authoring into a convex NNLS solve instead of brittle procedural waving.

#### What Is Already Proven on Disk
- [Lane A `bake_hair_lock_engine.py`](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_a_hair_locks/bake_hair_lock_engine.py), `hair_lock_engine.wgsl`, `verify_lock_visibility.py`, `HairChiangLUT.bin`, `LockVisibilityLUT.bin` (`8 MiB`), `metrics_lane_a.json`.
- CPU falsifier passes **9/9** gates: `0.01374` coverage MAE, `0.00205–0.00295` directional gap error (vs. `0.08642` quadrant baseline), `0.8033%` subpixel motion drift, `0.1091%` Chiang LUT error, `0.999998` white-furnace energy, `3.51%` explicit curve fraction (`1,240` analytic 64-fiber bundles + `96` dense interiors + `2,888` explicit curves).
- Clean diagnostic motivating measurement already exists: physical 70 µm strands have $\alpha_{\max} = 0.2133$ at 1024² (`0/768,000` CPs reach the `0.5` opaque threshold!), leaving `33.90%` uncovered crown area with massive directional anisotropy (`13.92%` horizontal vs. `27.42%` vertical two-ray clear at `0.25 px`).

#### Remaining Experiments / Ablations Needed for Submission
1. **Port the joint $(H, H')$ overlap query into WGSL** (currently CPU-only!) and prove directional gap error `< 0.025` directly from GPU readback AOVs.
2. **Fix Lane A's P0/P1 integration & performance defects** from [Opus Merge Gate](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/12_FINAL_OPUS_MERGE_GATE_REVIEW.md): linear depth matching (`scene::linear_depth_mm`), `scene::project_pt` camera, light-rig parity (`π × emitter_irradiance`), light each knot once (`59,456 → 33,856` evals), single box filter shadows, and cut the `21.0M` span candidates (`≤ 326/tile`). **Target: `≤ 3.2–6.5 ms` p50 exclusive on M4 @ 1024²** (currently `33.55 ms` contended standalone).
3. **Add a second hero groom (Orc!) + animal fur/grass generalization scene** — prove it works beyond one human scalp.
4. **Build Idea #2's 48-hour NNLS falsifier:** 3 reference clumped patches, fit on 3 views, hold out 5 views; prove `≥ 40%` held-out directional gap reduction vs. density-only fitting, plus an emergent sparse hairline without manual opacity fades.
5. **Direct head-to-head vs. baselines:** Compare GPU time, VRAM, coverage MAE, directional two-ray error, and motion stability against (a) full explicit physical-width strand rasterization / supersampled ray-traced reference, (b) deep opacity maps / front-8 alpha, and (c) Huang et al. (2025)-style cluster aggregation.

#### Hard Kill Criterion
- **Kill the HPG/SIGGRAPH real-time claim** if, after moving the joint $(H, H')$ query to WGSL and optimizing shadow/tile binning, **exclusive M4 p50 exceeds `6.5 ms` @ 1024²** for geometric visibility + shadows (failing to beat explicit strands by `≥ 3×`), OR if > 15% of fibers must stay explicit on the animated Orc + human grooms, OR if Idea #2 fails the `40%` held-out directional gap reduction (in which case submit $H_\theta(u)$ standalone to HPG/EGSR).

#### 2-Week Sprint Plan (Post-E2)
- **Days 1–3:** Fix Lane A's P0 depth/camera/light-parity bugs; optimize single-knot lighting + single-filter shadows + tighter tile culling; hit exclusive M4 budget checkpoint.
- **Days 4–5:** Port joint $(H, H')$ same-span estimator into `hair_lock_engine.wgsl`; add GPU two-ray transmission AOV readback and verify `< 0.025` gap error on GPU.
- **Days 6–8:** Run Idea #2 NNLS inverse void-capacity solver on 3 synthetic reference patches (3 train / 5 holdout views) + human hairline stress test.
- **Days 9–11:** Bake Orc groom + 1 non-hair stress test (fur patch or windblown grass); render matched comparison against explicit supersampled reference & front-8 baseline (portrait, hairline macro, 1/32 px panning, backlit rim).
- **Days 12–14:** Exclusive M4 benchmark (`30` warmup / `120` timed frames), ablation tables (quadrant product vs. joint $H/H'$, density-only vs. pair-NNLS), paper figures.

---

### Paper Track R3 — EGSR / JCGT / SIGGRAPH Talks (Appearance)

**Working Title:** *Exact-Arclength Micro-Buckling with Analytic GGX-Corrected 2-Node Arcsine Quadrature*  
**Target Venue:** **EGSR / JCGT (Journal of Computer Graphics Techniques) / SIGGRAPH Talks** (tight, surgical, reproducible — strong chance of fast acceptance at JCGT or EGSR if cloth + leather generalize cleanly!).

#### Core Mathematical Novelty
- **Inherited ingredients:** Frequency-domain normal map filtering ([Han et al., Columbia](https://www.cs.columbia.edu/cg/normalmap/)), skin microstructure stretching ([Nagano et al. / ICT](https://vgl.ict.usc.edu/Research/SkinStretch/)), Gauss-Jacobi 2-node moment quadrature, and complete elliptic integral of the second kind.
- **Proposed contributions:**
  1. **Finite-strain exact-arclength buckling inversion:** Solves $\Lambda(q) = \frac{1}{2\pi}\int_0^{2\pi}\sqrt{1 + q^2\cos^2\theta}\,d\theta = 1 + \epsilon_{\text{stored}}$ via a tiny 256-entry LUT (`0.000195%` error!) driven directly by the full surface metric $G = (D_u x)^\top D_u x$ and an integrable anatomical phase field $\phi$ — zero UV swimming, zero rigid-rotation activation.
  2. **Continuous phase-aware arcsine slope quadrature + GGX harmonic residual:** Exact first three slope moments ($m_1, m_2, m_3$) of an affine pixel footprint over $p(\xi) = (\pi\sqrt{q^2 - \xi^2})^{-1}$ yield a 2-node quadrature — *plus* the crucial **analytic GGX harmonic correction** discovered after the bare 2-node falsifier failed dark-skin zoom drift (`16.27% → 0.326%`), achieving **`94.94%` RMSE improvement vs. matched-variance Gaussian** while staying at **2 lighting evaluations**.
  3. **Exact visual payoff on dark albedo & zoom transitions:** Produces moving, splitting highlights on compressed creases that survive continuous zoom from macro to portrait without turning into wax or sparkling noise.

#### What Is Already Proven on Disk
- [Lane C `bake_wrinkle_and_hemo.py`](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_c_wrinkle_optics/bake_wrinkle_and_hemo.py), `skin_wrinkle_hemo.wgsl`, `verify_wrinkle_and_hemo.py`, `ArclengthLUT.bin`, `metrics_lane_c.json`, and `uncorrected.json` (complete scientific before/after trail!).
- **`0.000195%`** LUT error, **`0.000229%`** arclength error, **`0.326%`** dark-skin zoom drift (vs. `16.27%` uncorrected), **`94.94%`** win vs. Gaussian, **`98.41%`** win vs. roughness fold, **`0`** rigid-rotation activation across `20,823` tris / `32` rotations.
- Deterministic rebake verified across all 10 binary hashes; WGSL `--forbid-holes` clean (`5` entry points).

#### Remaining Experiments / Ablations Needed for Submission
1. **Prove on general studio / environment lighting (not just GGX area panels!):** [Opus Merge Gate](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/12_FINAL_OPUS_MERGE_GATE_REVIEW.md) correctly flagged that the `94.94%` win was measured against GGX panels. Test against **point/directional lights, multi-lobe HDR environment maps, and high-frequency rim lights**, and splice cleanly at `gnm_face_p0.wgsl:1037-1047` (fixing the cm/mm scale `×10` mismatch and deleting the redundant 4 MiB phase atlas where triangle-interpolated phase suffices).
2. **Improve or characterize the integrable phase projection (`63.12%` discrepancy):** Partition across Langer-line singularity patches, compare vertex-interpolated phase vs. atlas-baked phase, and measure exact visual impact around mouth corners / crow's feet / scar margins.
3. **Add non-skin materials (multiplies venue appeal!):** Demonstrate the *exact same* WGSL function on **woven silk/linen cloth creases** and **dark full-grain leather buckling** (bending sleeve / knee pad), plus explicit displaced-geometry reference renders.
4. **Measure exclusive incremental GPU cost** on M4 (`< 1.0 ms` gate at 1024²) with 1 active band and 2 orthogonal crossed bands (biaxial buckling).
5. **Dual-check shader reproducibility for JCGT:** Clean self-contained WGSL + Python baker + Shadertoy/WebGPU interactive zoom demo showing bare 2-node vs. Gaussian roughness vs. our GGX-corrected 2-node arcsine quadrature side by side.

#### Hard Kill Criterion
- **Kill EGSR/JCGT full paper (keep as internal Loft engine tech / SIGGRAPH Talk)** if, when tested under **real directional/HDR lighting + live integrated skin**, the incremental M4 cost exceeds **`1.0 ms` @ 1024²**, OR the dark-skin zoom drift exceeds **`3%`**, OR the highlight RMSE win over matched-variance Gaussian drops below **`25%`** (e.g., if environment prefiltering washes out the arcsine bimodal peaks).

#### 2-Week Sprint Plan (Post-E2)
- **Days 1–3:** Fix Lane C's cm/mm scale and splice into Lane E's specular block (`:1037-1047`); remove double-counted panel/rim energy; verify on **live integrated human face** in all 3 rigs + HDR probe.
- **Days 4–6:** Quantify performance & accuracy on directional lights + harsh rim lights; measure exclusive M4 cost (`1 band` vs. `2 crossed bands`) and memory savings from dropping the redundant 4 MiB phase atlas.
- **Days 7–9:** Attack the `63.12%` phase-projection discrepancy via cleaner patch cuts; add **cloth crease** and **dark leather buckling** scenes rendered against explicit displaced micro-geometry + 64-phase reference.
- **Days 10–12:** Build full ablation panel (explicit geometry | 64-phase ref | variance roughness | matched Gaussian | bare 2-node | GGX-corrected 2-node) across fair/dark skin, leather, and cloth zoom sweeps.
- **Days 13–14:** Package clean reproducible JCGT/EGSR artifact + draft manuscript.

---

## 3. Cross-System Synergy Matrix — Multiplying *All* of Loft Beyond Faces

None of these primitives are "face code." Every single one lives in **`stdlib/` as a domain-agnostic mathematical operator** (`0 LOC` in `crates/`), turning character-engine breakthroughs into engine-wide moats:

| Math Primitive | Origin | Human / Orc Character Use | **Non-Face Loft Domains Multiplied** | Reusable `stdlib/` Target |
|---|---|---|---|---|
| **Analytic 2nd-Antiderivative Visibility $H_\theta(u)$ + Joint $(H, H')$ Closure** | Lane A / Idea #1 (+ Idea #2 NNLS) | Scalp locks, beard, brows, scar-interrupted hairlines (`~141k–174k` optical fibers from `~1.2k` bundles) | **Animal fur & coats** (lion mane, heron plumes, creature pelts); **grass, reeds & foliage blades** (eliminates distant alpha-test shimmer); **woven fabric threads & loose fringe**; **feathers & barbules** with anisotropic sheen gaps. | `stdlib/render/lock_visibility.{loft,wgsl}` + `tools/loft-verify/bake_void_table.py` |
| **Exact-Arclength Buckling + GGX-Corrected 2-Node Arcsine Quadrature** | Lane C / Idea #6 | Forehead, crow's feet, philtrum, scar margins (`0.326%` dark-skin zoom drift, `94.94%` RMSE win) | **Continuum cloth creases** (silk/linen/denim bunching at elbows/knees with zero wax); **leather buckling** (boots, straps, armor, upholstery); **dark-material zoom stability** (obsidian/rubber/wet slate); **organic bark/leaf/skin fold deformation** under wind or growth. | `stdlib/materials/buckling_arcsine.{loft,wgsl}` |
| **Directional Determinant-Constrained Finite-Strain Soft Tissue + Anchor Cover** | Lane B / Idea #5 | Inner+outer lip slabs, orbicularis ring, tusk/tooth compression (`1,514 → 0` flips, exact patch volume) | **Muscles & cartilage** (biceps/delts/calves without volume collapse); **creature jaws, bellies, jowls & fingers** (dragons, trolls, quadrupeds with zero 4D scan data); **padded cloth/armor & cushions**; **rubber, tires & elastomer seals** under finite compression. | `stdlib/physics/directional_flesh.py` (offline teacher; later GPU `stdlib/physics/`) |
| **Conserved Exponential-Split Graph PDE** (`0.163 ms` p50, `1.56e-7` drift) | Lane C / Idea #7 | Dermal blood blanching (`51.66%`), peripheral hyperemia (`11.66%`), scar-blocked flow (`80.91%`) across UV seams | **Sweat & wetness wicking through cloth** (armpits, collar, rain-soaked seams); **heat & burn conduction** (lava/forge proximity, cooling crusts); **ink, blood & pigment diffusion** (parchment, woodblock bleed, wet mud); **venom, disease & magic spread** across creatures or terrain graphs with obstacle anisotropy. | `stdlib/sim/conserved_graph_pde.{loft,wgsl}` |

### Shared Intermediate Representation (Zero Duplicate Work)

```text
GNM / Creature Pose + Identity
        │
        ▼
Deformed Material Geometry (rest X, live x, volumetric chart χ)
        ├──► Contact Pressure / Stress (λ_a / A_a, N:K)  ──► Blood / Wetness / Burn Graph PDE (0.163 ms)
        ├──► Surface Metric (G₀, G = (D_u x)ᵀ D_u x)     ──► Arcsine Buckling Optics (skin, cloth, leather)
        └──► Follicle / Blade / Fiber Frames (E(s), t)   ──► H_θ(u) Lock Visibility (hair, fur, grass, feathers)
```

One physical event (a tusk pressing a lip, a strap tightening over wool, a claw dragging across hide) drives **geometry, pressure, micro-crease optics, wicking/blanching, and fiber parting from the same material-space definition** — with scars or seams authored *once* as anisotropic stiffness/conductance/follicle masks.

---

## 4. Tier-2 Moonshot Research Backlog (Sequenced *After* E2 Human Hero Ships)

### **Track R4 (Generative-Art / Demoscene × BioSkin Calibration Teacher): *Scan-Calibrated 100% Image-Free Causal Continuum Face Skin***
- **Core Idea:** Keep Loft **100% image-free at runtime** (zero shipped photographic textures — true to Loft’s Continuum Materials philosophy), while using ~20–50 diverse real portraits / public face scans (ICT-FaceKit / FFHQ / Unsplash across skin phototypes & ages) strictly as an **offline Calibration Teacher**:
  1. Warp teacher faces onto GNM’s canonical flattened `UDIM 1001` space and invert them via `lane08` BioSkin into `(melanin, blood, oxygen, pore_height, oil, meso_height)`.
  2. Extract per-region (46 GNM zones) **empirical 2D power spectral densities (PSD), anisotropy tensors, cross-channel correlations, two-tone lip ratios, and left/right asymmetry spectra** across `0.15 mm → 15 mm`.
  3. Author **5 causal procedural operators** in deterministic WGSL (`Meso-Anatomy 0.5–15 mm SDFs`, `Branching Micro-Vascular Capillary Growth`, `Cumulative UV Photodamage & Two-Tone Lip Melanin History`, `Sebaceous Pore Ecology + Lane C Exact-Arclength GGX-Arcsine Buckling`, `Follicle & Vellus Emergence`) and **optimize/calibrate their parameters to match the Teacher’s multi-scale biological spectra**.
- **Why It Cooks:** Bridges the gap from `5.5/10` stationary fBM noise to `~8.5–8.8/10` Continuum skin **with zero runtime photo textures** — generalizing natively to infinite unique humans, aging `20 → 80`, scars, burns, curses, Orcs, and Elves!
- **Kill Criterion:** Must cut multi-scale spectral & cross-channel biological divergence vs. held-out real scans by `≥ 60%` over current fBM noise and win blind side-by-side portraits against `aaa_face_sprint` across fair and dark skin (`< 1.5 ms` incremental M4 Metal cost).

### Additional Tier-2 Moonshots

Do **not** pull any item below ahead of E2's exclusive `< 10 ms` human hero gate. Each has a concrete trigger, mathematical hook, and crisp falsifier ready for activation once E2 lands.

### 4.1 Non-Exponential Renewal-Theory Lock Transport (Idea #3)
- **Why:** Current hair aggregate shadow uses a single exponential $T = \exp[-92\,\Delta z(1-\sqrt{C})]$ from only the nearest hair depth, confusing one empty gap with twenty dense layers.
- **Core Math:** Stationary renewal relation $X_c(s) = X_u'(s)/X_u'(0)$ (d'Eon / Bitterli et al. 2018) with positive two-scale survival $X_u(s) = w e^{-\mu_1 s} + (1-w) e^{-\mu_2 s}$, coupled to Marschner single-fiber scattering matrices $S_\lambda$ into the closed-form multi-scatter operator:
  $$R_\lambda = D + E S_\lambda (I - G S_\lambda)^{-1} B, \qquad \rho(GS_\lambda) < 1.$$
- **Why it wins:** Dramatic internal scattering on **pale-blond, gray, and backlit edges** without washing out dense espresso/black locks. Estimated cost: `0.6–1.5 ms` (`≤ 32 MiB` 6-band LUT).
- **Kill Criterion:** `< 30%` held-out RGB radiance RMSE win vs. calibrated single-exponential closure across chestnut/espresso/gray/blond locks, `> 8%` backlit flux error, or `> 2%` white-furnace discrepancy.
- **Prerequisite:** Lane A `H_θ(u)` live on GPU (supplies unscattered camera transmission $D$ to avoid double attenuation).

### 4.2 Metamer-Aware BioSkin Story Editing (Idea #8 — Solving the `4,126×` Dark-Skin Nullspace)
- **The Hard Fact Measured on Disk:** At dark skin ($m = 0.29924$), Jacobian condition number jumps **`60.71 → 4,126.77`**, and varying blood across nearly its entire range (`0.002 → 0.026`) shifts linear RGB by only **`0.002025`** (below `lane08`'s `0.004` noise floor!). Yet a story edit stripping melanin to `0.03308` blows that invisible difference up **`60.8×` to `0.12307` linear RGB** — imposing a hard triangle-inequality floor of **`0.06154`** worst-case error on *any* deterministic predictor!
- **Core Math:** Propagate the feasible tissue set $\mathcal{B}(y) = \{b : \|\Sigma^{-1/2}(R(b)-y)\|_2 \le \tau,\; b \in \mathcal{P}\}$ through the **downstream story edit $E_k$**, computing edit-specific ambiguity radius $\rho_k = \min_z \max_{c \in \mathcal{C}_k(y)} \|W_k(z - c)\|_2$ (locally $\rho_k^{\text{local}} = \tau \sqrt{\lambda_{\max}(W_k J_k H^{-1} J_k^\top W_k^\top)}$), and emit a minimax prediction + diagnostic uncertainty AOV + coherent anatomical prior draw seeded by character ID.
- **Why it wins:** Prevents catastrophic hidden-blood hallucinations under curses, pale shifts, scars, or narrow-band magic lighting — **no competitor tracks edit-time identifiability**.
- **Kill Criterion:** `< 30%` improvement in worst-decile edited RGB error vs. ordinary residual-gated inversion, `> 0.002` neutral RMSE regression, or `< 90%` empirical coverage from nominal `95%` envelope.
- **Prerequisite:** Align `lane08` and `gnm_face_p0.wgsl` absorption/thickness definitions into one shared spectral reference (`BioSkin.pt` 6-band or full spectrum) first — same-model round trips do not count!

### 4.3 Triangle-Level Incompressible Piola Contact Kernels (Fixing Lane B's Falsification)
- **What Must Change:** Raw vertex-only Moving Piola (`82.71%` pre-guard) failed because triangle interiors penetrated `3.620 mm` and mouth folds jumped `+54.03°`.
- **Proposed Redesign:**
  1. Replace vertex-only witnesses with **triangle-interior + edge-midpoint closest-point witnesses** (`Ring`-consistent barycentric queries — note Opus flagged the exact same vertex-only blind spot in `gnm_rig_p0.wgsl:478`).
  2. Replace unregularized Gaussian divergence-free impulses with a **bending/fold-regularized local contact basis** over a certified positive-Jacobian volumetric chart (eliminating the `15/30` $\beta < 1$ emergency dampings!).
  3. Benchmark whether **GPU `solve` cost can be cut `10×` (`3.43 ms → < 0.35 ms`)** via smaller active witness count ($K=8$), warm-started dual variables across frames, and half-precision compliance solve.
- **Kill Criterion:** Any post-guard interior penetration `> 0.05 mm`, fold p98 increase `> +3°`, any new collar flip, or `> 0.5 ms` p50 exclusive GPU time.

### 4.4 Real-Scan BioSkin Inversion (`lane08` → `FaceAtlas`) + Full-Body Distillation (`03_frontier_research`)
1. **Real-Scan Tissue Injection (Last 15% of Human Realism):** Run `lane08`'s residual-gated BioSkin inverter on a single public permissive high-res portrait/scan (e.g., ICT-FaceKit / Wikihuman Digital Emily — verify license before ingest) directly into `FaceAtlas` `(melanin, blood, oil, pore_scale)` layers, retaining full procedural editability + non-repeating micro-topography. *(Pair with §4.2 metamer-awareness for dark-skin robustness!)*
2. **MHR → GNM Body Pose Corrective Distillation (100% Apache 2.0):** Harmonically map Meta MHR v1's torso/limbs onto GNM Body's 37k topology (masking head/face/hands to protect GNM's strengths), sample 10k–50k mocap poses, extract $\Delta v_{\text{local}} = R_{\text{LBS}}^{-1}(v_{\text{MHR}} - v_{\text{MHR,LBS}})$, and distill into a 2,048–3,000-unit sparse ReLU network running in Loft's existing `stdlib/motion/mhr` WGSL format (`< 0.3 ms`). *(First re-check whether Google shipped native GNM Body pose correctives.)*
3. **Zero-Scanner Physics-Distilled ML Deformers ("Open Ziva"):** Use **Paper R1's directional determinant-constrained FEM teacher** to simulate 1,000–3,000 poses on any arbitrary creature (orc, troll, quadruped, dragon) and distill `v_FEM - v_CoR` into a tiny sparse GPU corrective + optional 4–8 iter live XPBD secondary jiggle pass. **Completely unblocks non-human AAA body deformation where 5,000-subject 4D scan studios will never exist.**

---

## 5. Shared Experimental & Paper-Readiness Protocol

Before any Track (R1/R2/R3) or Moonshot (§4) promotes claims into `docs/` or external drafts:

1. **Matched reference:** Identical `1024²` cameras, linear depth conventions, and calibrated lighting across candidate and baseline; independent lossless geometric/radiometric references (64-phase / 16k-node / exact signed-edge determinants).
2. **New required AOVs:** Add a **two-ray directional transmission AOV** (for R2/hair/fur/grass) and a **min-J / patch-volume / triangle-interior depth readback** (for R1/contact) — scalar alpha and vertex penetration alone hide fatal failures.
3. **Motion & extreme regimes:** Test subpixel translation (`1/32 px`), continuous zoom sweeps (`0.07 → 2.5`), backlit rims, dark albedo ($m \approx 0.30$), and held-out extreme expressions/identities (never identity-gaze-only or neutral-omitted verifiers!).
4. **Exclusive GPU timing:** `tools/gpu_lock.sh` with **30 warmup + 120 timed frames**, recording adapter, contention status, p50/p95, and deterministic per-frame hashes.
5. **Preserve falsifications:** Keep negative-result JSONs (`uncorrected.json`, quadrant product baseline, vertex-only Piola failures) alongside winning runs — they are the strongest proof of scientific rigor in peer review.

---

## 6. Quick Decision Summary (What to Do Next)

| Priority | Track | Trigger | Immediate Concrete Action |
|---:|---|---|---|
| **P0 (Now)** | **Gate E2** | Active | Fix Opus P0 bugs, integrate **Lane A (hair)** + **Lane C (wrinkles)** + **Lane E (face)** into one human hero; certify exclusive `≤ 10 ms` p95 @ 1024². |
| **P1 (Next)** | **Paper R3** *(lowest effort to ship)* | E2 green | Generalize Lane C to directional/HDR lights + cloth & dark leather; drop 4 MiB phase atlas; target **EGSR / JCGT**. |
| **P1 (Parallel w/ `skyrim_max`)** | **Paper R1** *(highest scientific ceiling)* | E2 green | Hand off `directional_flesh_teacher.py` to `~/git/skyrim_max/`; run decoupled ring-vs-contact ablation + 3 non-lip benchmarks; target **SIGGRAPH / TOG**. |
| **P2** | **Paper R2** *(highest engine ROI)* | E2 green + Lane A `< 6.5 ms` | Port joint $(H, H')$ overlap to WGSL + run Idea #2 NNLS void-capacity falsifier + Orc/grass scenes; target **HPG / EGSR**. |
| **P3** | **Tier-2 Moonshots (§4.1–4.4)** | R1–R3 baselines locked | Activate Idea #3 renewal hair transport, Idea #8 metamer-aware BioSkin, triangle-level Piola, MHR→GNM body distillation & Open Ziva. |
