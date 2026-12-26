# Loft `stdlib/` vs. `experimental_lib/` Split & Clean Integration Architecture

**Status:** Master Architecture Specification (v1.0)  
**Date:** 2026-12-26  
**Scope:** Structural separation, single-baker ABI, 7-buffer actor packing, and graduation governance for real-time character rendering and physics in Loft.  
**Core Invariant:** **`0 LOC` added to `crates/`.** All character rendering, grooming, mechanics, hemodynamics, and optics live strictly in authored `.loft`, `.wgsl`, and `tools/loft-verify/` modules.

**Primary Evidence & Upstream Reviews:**
- [AGENTS.md](file:///Users/nicholasbardy/git/loft/AGENTS.md) · [PHILOSOPHY.md](file:///Users/nicholasbardy/git/loft/docs/PHILOSOPHY.md) (§6 Architectural Red Lines)
- [10_ASTRA_ULTRA_ENGINEERING_REVIEW.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/10_ASTRA_ULTRA_ENGINEERING_REVIEW.md) (§4, §5, §10)
- [12_FINAL_OPUS_MERGE_GATE_REVIEW.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/12_FINAL_OPUS_MERGE_GATE_REVIEW.md) (§2, §3)
- Sprint reports: [Lane A](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_a_hair_locks/REPORT.md) · [Lane B](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_b_piola_contact/REPORT.md) · [Lane C](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_c_wrinkle_optics/REPORT.md) · [Lane D](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_d_p0_rig_fix/REPORT.md) · [Lane E](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_e_p0_face_polish/REPORT.md)

---

## 1. Why the Split Fits Loft’s Philosophy (`0 LOC` in `crates/`)

Loft’s [Architectural Red Lines](file:///Users/nicholasbardy/git/loft/docs/PHILOSOPHY.md#L145-L183) draw a hard boundary between the **~10k LOC Rust meta-engine** (`crates/`) and **uncapped authored libraries** (`stdlib/`). As character work expanded into GNM v4 383-mode rigs, multi-scale hair visibility, finite-strain lip flesh, dermal blood transport, and BioSkin chromophore inversion, keeping both production primitives and high-velocity frontier experiments in a flat `stdlib/` created two opposing failure modes:

1. **Premature pollution of `stdlib/`:** Character-specific recipes (Orc tusk cones, 46-region GNM head atlases, BioSkin calibration grids) and unproven research kernels (vertex-only Piola contact, scripted-pressure hemodynamics, quadrant-product lock estimators) erode `stdlib/`’s neutrality and determinism guarantees.
2. **Stagnation in isolated `out/` folders:** Leaving active research trapped in unmerged sprint directories caused incompatible bakes across upstream lanes (`exp06` vs. `lane02`, `lane01` vs. `lane02` Orc rest heads) and duplicated shader plumbing (`FrameData`, `project_pt`, `get_rig_lights`).

Splitting authored code into **`stdlib/`** and **`experimental_lib/`** resolves both tensions cleanly on `main`:

| Tier | Role | Stability & Dependency Rule | Hard Constraints |
|---|---|---|---|
| **`crates/`** (~10k LOC target) | Compiler, static analysis (`@Space`, Lipschitz/interval, AD, `det_*`), generic `wgpu` pass-graph runner | Imports **neither** `stdlib/` nor `experimental_lib/` | Zero renderers, zero creature/scene structs, zero WGSL `.replace(...)` surgery |
| **`stdlib/`** (uncapped) | **Generic, timeless, production-gated GPU primitives** reusable across any character, creature, or scene | May import **only** other `stdlib/` modules; **never** imports `experimental_lib/` | `0` character/asset names, `det: true`, `<= 8` storage buffers/pass, graduated via §4 |
| **`experimental_lib/`** (uncapped) | **High-velocity frontier research & character-specific pipelines** living cleanly on `main` | May import `stdlib/` and sibling `experimental_lib/` modules | Isolated per domain; explicit status (`ACTIVE` / `HOLD` / `QUARANTINED`); never breaks `stdlib/` or legacy rollouts |
| **`tools/loft-verify/`** | Offline importers, bakers, CPU mathematical oracles, mesh/ray falsifiers, timestamp analyzers | Consumes schemas from `stdlib/` and `experimental_lib/`; excluded from runtime GPU bundle | Never bypassed to make a gate green; strict contention & SHA-256 checks |

```mermaid
flowchart TD
    CORE["crates/ (Compiler + Generic wgpu Runner, ~10k LOC target, 0 char LOC)"]
    STD["stdlib/ (Generic, Timeless, Production-Gated Primitives)"]
    EXP["experimental_lib/ (Frontier Research & Character Pipelines)"]
    VER["tools/loft-verify/ (Importers, Bakers, CPU Falsifiers, Timestamp Audit)"]
    EXT["Partner Repo: ~/git/skyrim_max/ (Finite-Strain Flesh Repair Bridge)"]

    CORE -->|"compiles & runs pass graphs"| STD
    CORE -->|"compiles & runs pass graphs"| EXP
    EXP -->|"imports stable primitives (one-way)"| STD
    VER -->|"validates, imports, bakes"| STD
    VER -->|"audits & gates"| EXP
    EXP -.->|"one-way method handoff (mechanics/)"| EXT
```

### Backward-Compatibility Contract

- **No broken consumer rollouts:** Existing paths (`out/spark_pairs/`, `corpus/`, `scenes/`, `engines/gates.json`, and existing `stdlib/groom/curve.wgsl`, `stdlib/materials/hair_marschner.wgsl`, `stdlib/materials/dermis.wgsl`, `stdlib/materials/cornea.wgsl`) retain their public signatures.
- **Strictly additive upgrades:** When upgrading a `stdlib/` module (e.g., adding exact RGB Burley CDF annulus helpers to `dermis.wgsl`), existing entry points keep identical signatures and behavior or gain explicitly named sibling helpers.
- **No hidden engine magic:** Hair visibility, deep opacity shadows, finite-emitter lighting, and parallel-transport deformation execute purely through standard Loft pass graphs (fixed vertex draws, explicit/indirect compute, integer atomics, RGBA16F/RGBA32F storage textures, `<= 8` storage buffers per pass).

---

## 2. Target Directory Layout & Module Ownership

```text
loft/
├── stdlib/
│   ├── groom/
│   │   ├── curve.wgsl                 # [EXISTING] Optical-depth curve primitives & fiber::over
│   │   ├── bind.wgsl                  # [NEW] Root-triangle barycentric binding & clearance storage
│   │   ├── guides.wgsl                # [NEW] Parallel-transport guide deformation & follower frames
│   │   ├── locks.wgsl                 # [NEW] Sculpted elliptical lock sweeps & cross-section frames
│   │   ├── visibility.wgsl            # [NEW] 16x16 deterministic tile bitset + local K4/tail resolve
│   │   ├── deep_shadow.wgsl           # [NEW] 5-word u32 atomicMin/atomicAdd deep opacity shadow map
│   │   └── groom.loft                 # [NEW] Composable pass-graph recipe (<= 8 storage buffers/stage)
│   │
│   ├── materials/
│   │   ├── dermis.wgsl                # [EXISTING -> UPGRADE] Add exact RGB Burley CDF annulus weights
│   │   ├── hair_marschner.wgsl        # [EXISTING] Numerical single-fiber Chiang/PBRT-v4 reference
│   │   ├── cornea.wgsl                # [EXISTING] Shared corneal surface optics
│   │   ├── hair_chiang_lut.wgsl       # [NEW] Preintegrated (M_p, Q_p) LUT sampler & energy bounds
│   │   ├── wrinkle_arcsine.wgsl       # [NEW] Two-lobe arcsine wrinkle quadrature + harmonic correction
│   │   └── emitters.wgsl              # [NEW] Unified RigEmitter panel/irradiance/variance/penumbra
│   │
│   └── rig/                           # [NEW DIRECTORY]
│       ├── se3_rigid.wgsl             # [NEW] Rigid SE(3) bone/jaw/eye transforms (identity-agnostic)
│       ├── rodrigues_frame.wgsl       # [NEW] C-inf Rodrigues minimal-arc parallel transport (no axis flip)
│       └── cornea_lut.wgsl            # [NEW] Eyelid-over-cornea dome clearance & wrap lookup
│
├── experimental_lib/                  # [NEW TOP-LEVEL DIRECTORY]
│   ├── gnm/
│   │   ├── csr_loader.loft            # GNM v4 383-mode packed8 CSR basis loader
│   │   ├── bake_coherent_rig.py       # Single SHA-256 coherent baker (extends Lane D)
│   │   ├── pack_head_atlas.py         # 46-region canonical flattened 1024^2 3-mip u32 atlas (Lane E)
│   │   ├── bioskin_recipes.wgsl       # BioSkinRGB 2-layer Beer-Lambert + chromophore mappings
│   │   ├── gnm_rig.wgsl               # GNM morph -> SE(3) -> eyelid -> drape -> normals pipeline
│   │   ├── gnm_face.wgsl              # Unified face/eye/teeth/ear actor + single-Fresnel cornea
│   │   ├── gnm_post.wgsl              # RGB Burley SSS + cornea composite + hair composite + expose
│   │   └── characters/                # Identity recipes (human, human_2, orc_hero, elf) & groom masks
│   │
│   ├── mechanics/
│   │   ├── directional_flesh_teacher.py  # Determinant-constrained finite-strain flesh (Lane B #5)
│   │   ├── anchor_feasibility.py         # Pre-solve anchor repair & J > 0 feasibility checks
│   │   ├── skyrim_max_bridge.md          # Integration contract for ~/git/skyrim_max/ (post-e22 repair)
│   │   └── quarantine/
│   │       └── piola_contact.wgsl        # [HOLD / REJECT] Vertex-only guard failed triangle depth (3.62 mm)
│   │
│   ├── hemodynamics/
│   │   ├── graph_transport_pde.wgsl   # Conserved 0.164 ms exponential-split graph PDE (Lane C)
│   │   ├── bake_vascular_graph.py     # 4,096-node / 12,193-edge colored graph builder (scar barrier)
│   │   └── strain_blanch_live.wgsl    # Live area-strain blanching subset approved for initial integration
│   │
│   └── optics/
│       ├── lock_visibility_lut.wgsl   # Non-exponential lock transport & joint two-ray estimator (Lane A)
│       ├── inverse_nnls_groom.py      # Inverse NNLS lock/tuft/fiber optical-depth decomposition
│       └── bioskin_uncertainty.py     # Metamer-aware BioSkin melanin/blood identifiability & error bounds
│
└── tools/loft-verify/
    └── groom/
        ├── import_curves.py           # Blender / Alembic / USC-HairSalon curve importer (GNM var-len)
        ├── verify_geometry.py         # Burial, reversal, max-bend, lid emergence, plait alternation
        ├── verify_scattering.py       # Chiang quadrature, white-furnace <= 1.0, LUT error < 2%
        ├── verify_coverage.py         # Exact box/strip coverage, K4 vs sorted ref, two-ray gap
        ├── verify_dental_lashes.py    # Strict interior Moller-Trumbore + manifest tamper rejection
        └── analyze_timestamps.py      # Monotonic frame_stamps[].ticks window analyzer (no overlap)
```

### Module Ownership & Current Sprint Mapping

| Target Path | Status | Primary Source / Provenance | Key Contract & Known Gate Status |
|---|---|---|---|
| `stdlib/groom/curve.wgsl` | **EXISTING** | [curve.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/groom/curve.wgsl) | Preserved unchanged; provides optical-depth transmittance identity `exp(-sum(-ln(1-a)))` |
| `stdlib/groom/bind.wgsl`, `guides.wgsl`, `locks.wgsl`, `visibility.wgsl`, `deep_shadow.wgsl`, `groom.loft` | **PROMOTE AFTER FIX** | [Lane A](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_a_hair_locks/REPORT.md), [Astra §4–§5](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/10_ASTRA_ULTRA_ENGINEERING_REVIEW.md) | 96–256 dense lock interiors + analytic bundles + explicit fine fibers; deterministic 16×16 tile bitset (32,768 segs); 5-word `u32` deep shadow. Must fix linear vs. reciprocal depth and per-knot lighting before promotion. |
| `stdlib/materials/hair_marschner.wgsl` | **EXISTING** | [hair_marschner.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/hair_marschner.wgsl) | Retained as numerical single-fiber Chiang/PBRT-v4 ground truth |
| `stdlib/materials/hair_chiang_lut.wgsl` | **PROMOTE** | [Lane A](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_a_hair_locks/REPORT.md) | `0.1091%` max projected error (`< 1%`), white-furnace `0.999998 <= 1.0`, eliminates 82.9M runtime logistic evals |
| `stdlib/materials/dermis.wgsl` | **UPGRADE** | [dermis.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/dermis.wgsl) + [Lane E](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_e_p0_face_polish/REPORT.md) | Additive RGB Burley CDF annulus helpers (`24` log-spaced rings `0.025–6.0 mm`); constant-field error `2.22e-16` |
| `stdlib/materials/wrinkle_arcsine.wgsl` | **PROMOTE AFTER FIX** | [Lane C](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_c_wrinkle_optics/REPORT.md) | `0.000195%` elliptic LUT error, `0.326%` zoom drift, `94.94%` RMSE improvement over Gaussian; splice into specular block using `filtered_panel` (avoid double-counting key/fill/rim!) |
| `stdlib/materials/emitters.wgsl` | **PROMOTE AFTER FIX** | [Lane E `gnm_shared_p0.wgsl`](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_e_p0_face_polish/gnm_shared_p0.wgsl) | Unified `RigEmitter` & `RigEnvironment`; apply Opus fixes (`0.1666667` variance, delete `get_rig_lights`, drop double-counted `rim_l`) |
| `stdlib/rig/se3_rigid.wgsl`, `rodrigues_frame.wgsl`, `cornea_lut.wgsl` | **PROMOTE** | [Lane D `gnm_rig_p0.wgsl`](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_d_p0_rig_fix/gnm_rig_p0.wgsl) | Identity-agnostic $SE(3)$ rigid transform + $C^\infty$ Rodrigues parallel transport (`0.0492°` max step vs. `140.21°` axis switch) + cornea wrap lookup |
| `experimental_lib/gnm/` | **ACTIVE** | [Lane D](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_d_p0_rig_fix/REPORT.md) + [Lane E](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_e_p0_face_polish/REPORT.md) | GNM v4 383-mode CSR loader, single SHA-256 coherent baker, 46-region canonical flattened `u32` head atlas, BioSkin recipes, Human / Human 2 / Orc / Elf character definitions |
| `experimental_lib/mechanics/` | **ACTIVE (Method) / HOLD (Kernel)** | [Lane B](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_b_piola_contact/REPORT.md) | Directional flesh achieved `0` inverted tets & `15/15` volume pass (variant D `12/15` contact, `9.745 mm` worst, non-converged in 12 sweeps). Hand method **only** to `~/git/skyrim_max/` as post-`e22.py` repair; **quarantine** `piola_contact.wgsl` (`3.62 mm` residual depth, `+422` flips). |
| `experimental_lib/hemodynamics/` | **HOLD (Full PDE) / ACTIVE (Strain)** | [Lane C](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_c_wrinkle_optics/REPORT.md) | Conserved exponential-split graph PDE runs in **`~0.164 ms`** (`1.56e-7` mass drift over 600 steps, `80.91%` scar barrier), but currently uses a **scripted `pressure()` fixture**. Ship **only live area-strain blanching** until a real contact solver outputs nodal pressure. |
| `experimental_lib/optics/` | **RESEARCH** | [Lane A](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_a_hair_locks/REPORT.md) + Astra #11 | Joint two-ray lock estimator (fixes quadrant-product `0.08642` gap error -> `0.00295`), inverse NNLS groom fitting, metamer-aware BioSkin uncertainty bounds |
| `tools/loft-verify/groom/` | **ACTIVE** | [mhr/curves.py](file:///Users/nicholasbardy/git/loft/tools/loft-verify/mhr/curves.py) + Lane A/D/E verifiers | Adapts MHR's fixed `48k×8` curve importer to variable-length GNM/Blender/Alembic/USC-HairSalon curves; enforces burial, reversal, dental crossing, coverage, and monotonic GPU timing checks |

---

## 3. Locked Single-Baker ABI & 7-Buffer Packing Specification

The [Claude Opus Merge Gate](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-25_vera_gnm_strategy/12_FINAL_OPUS_MERGE_GATE_REVIEW.md) identified **12 raw storage buffers** if Lanes A, C, and E are naively concatenated (`7` from Lane E + `4` from Lane C + `1` from Lane A), exceeding Loft’s **`8` warning threshold** and **`10` hard error limit**.

The specification below consolidates every asset into **one coherent SHA-256 baker** and packs all runtime actor inputs into **exactly `7` storage buffers** (`<= 8`!), leaving one spare slot for future extensions without touching `crates/`.

### 3.1 Single-Baker Coherent Pipeline

```mermaid
flowchart LR
    W["out/character-weights/ (gnm_head, openxr, identity_decoder)"]
    G["Groom Roots & Curves (root-tri knots, exterior lid arcs, 3-strand plait)"]
    B["experimental_lib/gnm/bake_coherent_rig.py (SINGLE SOURCE OF TRUTH)"]
    M["rig_manifest.json (SHA-256 per .bin + cross-table dependency hashes)"]
    T["tables/*.bin (Rest, Expr, PoseParams, DrapeBasis, FaceAtlas, Deep, HairLUT, ArclengthLUT)"]

    W -->|"loaded once"| B
    G -->|"--groom-roots (no invented masks)"| B
    B -->|"quantizes float32 first, then fits SE(3)/eyes/tusks/drape"| T
    B -->|"hashes every table & dependency"| M
    M -->|"load-time verify_rig_manifest() rejects mismatch"| T
```

**Mandatory coherence rules:**
1. **Load weights once, quantize before fitting:** Fit Kabsch $SE(3)$ jaw transforms to the exact emitted `Expr_*.bin` weights (eliminating the `0.24 vs 0.52` human and `0.62 vs 0.48` orc discrepancies), algebraic eye centers per identity (`theta > 38°`), and tusk `sdRoundCone` colliders directly to quantized `float32` `Rest_*.bin` vertices.
2. **Uncentered lip drape (`y_mean = 0`):** Never bake a nonzero mean into `DrapeBasis` when training poses are skewed (48/54 Orcs gave neutral human a mostly-Orc drape). Neutral pose with zero coefficients must produce **`0.000 mm`** drape displacement.
3. **One wound field & one groom root distribution:** `orc_scar_eval` drives displacement, rim, pigment, roughness, stubble suppression, and follicle eligibility from the same rest-surface field. `pack_head_atlas.py` consumes actual groom root UVs via `--groom-roots` instead of inventing hairline masks.
4. **Delete the `4 MiB` phase atlas:** Lane C line 183 only sampled the phase atlas when it already matched the interpolated phase within `0.001`; deleting it saves **`4.00 MiB`** with zero loss of fidelity.

### 3.2 Exact 7-Buffer `actor` Packing Spec

| `@group(1)` Binding | Buffer | Element Layout | Packing Trick & Origin | Approximate Size |
|---:|---|---|---|---:|
| `0` | **`Body`** | `array<vec4f>` | Live deformed vertex positions (`.xyz`) output by `gnm_rig.wgsl` pass 4 (from exact coherent `Expr` + $SE(3)$ + eyelids + drape) | ~1.0 MiB |
| `1` | **`Rest`** | `array<vec4f>` | `.xyz` rest pos + **`Rest[2].zw` repurposed for `TissueZone[2].yz`** (orbital tear / scar rim decoded once; **eliminates `TissueZone` binding slot!**) | ~1.0 MiB |
| `2` | **`OpaqueDraw`** | `array<vec4f>` | Triangle corner/UV/material attrs + **`OpaqueDraw.w` stores wrinkle phase** (matched by triangle ID) + **wrinkle fade packed into fraction of `.x`** | ~3.8 MiB |
| `3` | **`Normals`** | `array<vec4f>` | Live area-weighted smooth vertex normals from `gnm_rig.wgsl` pass 5 | ~1.0 MiB |
| `4` | **`FrameData`** | `array<vec4f>` | `Style[0..11]`, **`[4..5]` eye centers copied from `PoseParams[9..10]`**, `Lens[12..14]`, `EyeQuats[15..16]`, `P0Ctrl[17]`, **+ appended `ArclengthLUT` tail** | < 0.2 MiB |
| `5` | **`FaceAtlas`** | `array<u32>` | **Compact `u32`-packed 4-slice `1024²` 3-mip pyramid** (`5,505,024` texels). Slices 0/2/3 = `rgba8unorm` (err `0.001961`), Slice 1 Langer flow = `rgba8snorm` (err `0.003937`). **`84.00 MiB → 21.00 MiB` (4.0× cut).** | **21.00 MiB** |
| `6` | **`Deep`** | `array<u32>` | Key-light deep opacity shadow (`1024² × 5` words: `[0]` nearest fiber Z, `[1..3]` cum. `τ` at `0.5 / 2 / 8 mm`, `[4]` total `τ`; fixed-point `round(min(8, τ) * 4096.0)`) | **20.00 MiB** |
| `7` | *(spare)* | — | **Unassigned — keeps `actor` at `7/8` storage buffers** (`cornea` uses `6/8`; `post` uses `1/8`) | 0.00 MiB |

**Additional packing eliminating hair & rig buffers:**
- **Hair knots in root-triangle space:** Removes `Head` and `pose_head` storage bindings from the hair engine.
- **No phase atlas:** Eliminates `4.00 MiB` texture/buffer and one binding slot.
- **Shared `FrameData` tail:** Appending `ArclengthLUT` removes Lane C’s separate elliptic/arc-length lookup buffer while staying well under cache limits.

### 3.3 Compact `FaceAtlas` Bit-Level Layout (`21.00 MiB` Exact)

| Slice | Contents | Encoding | WGSL Decode | Max Quant. Error | Gate |
|---:|---|---|---|---:|---:|
| `0` | Macro anatomy (`melanin`, `blood`, `oil`, `pore_scale`) + groom-root follicle densities | `rgba8unorm` (`u32`) | `unpack4x8unorm` | `0.001961` | `< 0.004` |
| `1` | `LangerFlowAtlas` (rest tangent direction + anisotropy + validity) | `rgba8snorm` (`u32`) | `unpack4x8snorm` | `0.003937` | `< 0.004` |
| `2` | Meso-anatomy (pretarsal/palpebromalar folds, alar crease, white-roll, ear cartilage thickness) | `rgba8unorm` (`u32`) | `unpack4x8unorm` | `0.001961` | `< 0.004` |
| `3` | Static AO / cavity / thickness validity / scar mask | `rgba8unorm` (`u32`) | `unpack4x8unorm` | `0.001961` | `< 0.004` |

*(Pyramid: `1024² + 512² + 256²`? Three mips totaling `5,505,024` `u32` words across 4 slices = `22,020,096 B` = **`21.00 MiB`** exact per [pack_compact_atlas.py](file:///Users/nicholasbardy/git/loft/out/astra_frontier_sprint/lane_e_p0_face_polish/pack_compact_atlas.py).)*

### 3.4 `rig_manifest.json` SHA-256 Dependency Contract

Every coherent bake writes `rig_manifest.json`. Runtime loaders and `tools/loft-verify/` must call `verify_rig_manifest()` and **hard-fail** on any hash mismatch, missing entry, or extra unverified `.bin`:

```json
{
  "schema_version": "loft.coherent_rig.v1",
  "identity": "human",
  "expression": "human_smile",
  "source_weights_sha256": {
    "gnm_head.npz": "<sha256>",
    "gnm_openxr_head.npz": "<sha256>",
    "identity_decoder_model.npz": "<sha256>"
  },
  "tables": {
    "Rest.bin":           { "sha256": "<sha256>", "bytes": 0, "depends_on": ["source_weights_sha256"] },
    "Expr.bin":           { "sha256": "<sha256>", "bytes": 0, "depends_on": ["Rest.bin", "expression_recipe_sha256"] },
    "PoseParams.bin":     { "sha256": "<sha256>", "bytes": 0, "depends_on": ["Rest.bin", "Expr.bin"] },
    "DrapeBasis.bin":     { "sha256": "<sha256>", "bytes": 0, "depends_on": ["Rest.bin", "PoseParams.bin"], "y_mean_zero": true },
    "FrameData.bin":      { "sha256": "<sha256>", "bytes": 0, "depends_on": ["PoseParams.bin", "ArclengthLUT"] },
    "OpaqueDraw.bin":     { "sha256": "<sha256>", "bytes": 0, "depends_on": ["Rest.bin", "wrinkle_phase_sha256"] },
    "FaceAtlas.bin":      { "sha256": "<sha256>", "bytes": 0, "depends_on": ["Rest.bin", "groom_roots_sha256"] },
    "HairKnots.bin":      { "sha256": "<sha256>", "bytes": 0, "depends_on": ["Rest.bin", "groom_roots_sha256"] },
    "HairChiangLUT.bin":  { "sha256": "<sha256>", "bytes": 0, "depends_on": ["chiang_params_sha256"] }
  },
  "invariants": {
    "topology_hash": "<sha256>",
    "expression_recipe_sha256": "<sha256>",
    "groom_roots_sha256": "<sha256>",
    "wrinkle_phase_sha256": "<sha256>",
    "neutral_drape_max_mm": 0.0,
    "actor_storage_buffers": 7
  }
}
```

### 3.5 Unified Pass Schedule, Storage-Buffer Counts & Engineering Budget (`1024²`)

| Stage Group | Passes | Peak Storage Buffers | Baseline p50 (contended) | Target Budget | Notes |
|---|---|---:|---:|---:|---|
| Rig (`gnm_rig.wgsl`) | 5 (`morph`, `rigid_se3`, `eyelid_cornea`, `drape_tusk`, `normals`) | **`8/8`** | `0.70 ms` | `0.75 ms` | All passes `det: true`; `do_drape` decoupled from `has_tusks` |
| Light depths | Face, rim (9 taps, not 25!), and hair-key depth | **`4/8`** | `0.06 ms` | `0.15 ms` | Single box filter for shadows; unified face+lock dispatcher |
| Hair (`stdlib/groom/`) | Guides, bin (`16×16` tiles), deep shadow (`atomicMin`/`atomicAdd`), prelight-per-knot, lock cores (`HairSolid`/`HairZ`), tiled K4+tail resolve | **`8/8`** | `33.10 ms` | `3.20 ms` | Light each knot once (`33,856` vs `59,456` evals); test spans vs `min(face_z, core_z)` |
| Actor (`gnm_face.wgsl`) | Opaque skin + teeth + oral + eye interior + `wrinkle_arcsine` splice + live area-strain blanch | **`7/8`** | `5.81 ms` | `4.40 ms` (`2.65 ms` stretch goal) | `filtered_panel` for key/fill/rim; keep only studio shell from env |
| Cornea | Frontmost single-Fresnel wet interface (`(F * L_r, F)`) | **`6/8`** | `0.18 ms` | `0.20 ms` | Eye interior `coat_weight = 0.0`; inverse eye quat on `v` only |
| Post (`gnm_post.wgsl`) | RGB Burley SSS, cornea composite, `HOOK_HAIR_LOCKS`, expose/tonemap | **`1/8`** | `0.81 ms` | `0.90 ms` | `col = fine.rgb + col * (1.0 - fine.a)`; perspective `px_per_mm` |
| **Full Frame** | **≤ 20 passes total** | **`≤ 8/8` everywhere** | **`~40.7 ms`** | **`9.48–9.60 ms`** | **Target only — uncertified until exclusive `--zero-contention` run** |

*(Memory summary: Astra §4.5 projects **`173.29 MiB`** total authored allocation across packed atlas, detail/aux atlas, guides, segments, lit endpoints, `16.50 MiB` tile masks, `20.00 MiB` deep opacity, `3.13 MiB` Chiang LUT, shadow/camera targets, and `16.00 MiB` RGBA32F fine composite — **`~70.4 MiB` below** the `243.67 MiB` baseline.)*

### 3.6 Mandatory P0/P1 Merge-Gate Fixes (Required Before Integration)

| Severity | Issue (Opus §2) | Required Fix |
|---|---|---|
| **P0** | Tangent determinant typo (`gnm_face_p0.wgsl:438`) | `duv_dx.x * duv_dy.y - duv_dx.y * duv_dy.x` (prevents inverted pores on rotated UVs) |
| **P0** | Iris rotates twice with gaze (`:810`, `:1082`) | Keep `e_local = unit3(a.q - eye_c)`; apply inverse eye quat to `v` **only**; lid shadow uses `unit3(a.p - eye_c)` |
| **P0** | Hair depth space mismatch (`hair_lock_engine.wgsl:100`, `:458`) | Replace reciprocal comparison with `if z >= scene::linear_depth_mm(opaque) { continue; }` + `scene::project_pt` |
| **P0** | Nonzero Orc-skewed drape mean (`bake_coherent_rig.py:751`, `:790`) | Uncentered SVD (`y_mean = 0`); add neutral & blink checks to verifier |
| **P0** | Wrinkle hook in wrong block (`gnm_face_p0.wgsl:719`) | Splice `wrinkle_arcsine` into specular block (`:1037–1047`), not `perturb_normal` |
| **P0** | Missing baseline tables | Emit **all** tables (`FrameData`, `OpaqueDraw`, `CorneaDraw`, `TissueZone`→`Rest[2].zw`) from the single baker |
| **P0** | 12 storage buffers in actor | Apply §3.2 packing to drop to **`7/8`** |
| **P1** | Double Fresnel on rim glint, double-counted `rim_l`, 2× emitter variance | `f0 = vec3f(1.0)` on rim glint; drop panel `rim_l`; `emitter_alpha_var` factor `0.1666667`; delete `get_rig_lights` |
| **P1** | Unit & double-blanching mismatches | Multiply `skin_wrinkle_hemo.wgsl` positions by `10` (cm → mm); multiply lip offset by filling; disable duplicate strain redness/creases where Lane C is active |
| **P1** | Vertex-only contact guard | Test edge midpoints through `Ring` in addition to vertices; verify strict interior Möller–Trumbore triangle pairs |
| **P1** | Hair lighting mismatch & composite format | Match `π × emitter_irradiance` for key/fill (rig-aware); composite `col = fine.rgb + col * (1.0 - fine.a)` at `HOOK_HAIR_LOCKS` (not `fiber::over`) |
| **P1** | Invented atlas roots & WGSL `pow(neg, 2.0)` | Pass `--groom-roots` to `pack_head_atlas.py`; replace negative-base `pow` with `x * x` |

---

## 4. Strict Graduation Protocol (`experimental_lib/` → `stdlib/`)

A module may move from `experimental_lib/` into `stdlib/` **only** when it passes **all six gates simultaneously** in a single reproducible revision. Failing any single gate leaves the module in `experimental_lib/` (or `quarantine/`).

```mermaid
stateDiagram-v2
    [*] --> SprintScratch: "Prototype in out/ or branch"
    SprintScratch --> ExperimentalLib: "Clean interface + README + owner"
    ExperimentalLib --> Quarantine: "Falsifier fail (e.g. Piola 3.62 mm)"
    ExperimentalLib --> PartnerHandoff: "Method-only export (e.g. skyrim_max)"
    ExperimentalLib --> GraduationReview: "All 6 gates attempted"
    GraduationReview --> Stdlib: "6/6 PASS (zero waivers)"
    GraduationReview --> ExperimentalLib: "Any gate FAIL / UNMEASURED"
    Quarantine --> ExperimentalLib: "Root cause fixed & re-verified"
    Stdlib --> [*]: "Production-gated, timeless primitive"
```

### The 6-Point Graduation Checklist

| # | Gate | Exact Command / Artifact | Hard Pass Criterion |
|---:|---|---|---|
| **1** | **Static WGSL Hygiene** | `target/lab/loft wgsl-check --forbid-holes --json <file.wgsl>` | `exit_code: 0`, `failed: 0`, `required_features: []` (no interlocks/ROVs/ray-queries/float atomics), no negative `pow` bases, no unguarded `/ 0` denominators, explicit `u32` packed atomics |
| **2** | **Pass-Graph & Determinism Check** | `target/lab/loft check --offline --json <scene.loft>` | `ok: true`, `diagnostics: []`, **`det: true` on 100% of passes**, **`<= 8` storage buffers per stage** (never rely on the `10` hard limit), zero `crates/` modifications |
| **3** | **Zero Domain / Character Hardcoding** | `rg -i 'orc|human|elf|gnm|skyrim|vera|tusk' stdlib/<new_module>` | **`0` matches** in code/identifiers/constants. Generic contracts only (e.g. `ColliderCone`, `GuideBind`, `RigEmitter`); character data remains in `experimental_lib/gnm/characters/` |
| **4** | **CPU Math Falsifier Suite** | `tools/loft-verify/groom/verify_*.py` (or domain oracle) | Exact invariant bounds verified with **unscripted/realistic inputs** and **synthetic tamper-rejection**: e.g., CHIANG LUT `< 2%` weighted / `< 1%` max projected & furnace `<= 1.0`; Burley RGB CDF constant-field error `< 1e-4`; strict interior Möller–Trumbore `0` forbidden crossings; `0` inward lash roots & `0` curve reversals (`max bend < 60°`); `coverage MAE < 0.025` & two-ray gap `< 0.025`; manifest SHA-256 tamper rejected |
| **5** | **Exclusive M4 Metal Profile** | `agent-build --zero-contention` + `tools/gpu_lock.sh target/lab/loft profile <scene.loft> --frames 300` (60 warmup) + `analyze_timestamps.py` | `contended: false`, `f32` deterministic tier, monotonic `frame_stamps[].ticks` windows (fixing `loft-native` saturating-sub overlap), **whole-frame `p95 <= 10.0 ms`** (or documented sub-budget allocation, e.g. `actor <= 4.40 ms`, `hair <= 3.20 ms`, `rig <= 0.75 ms`), adapter + overrides + SHA-256 hashes logged |
| **6** | **Blind Visual & Motion Review** | Matched-camera lossless HDR scene-linear resolve (before exposure/tonemap/WebP) + fixed motion suite | Owner approval on blind A/B sheet across all 3 lighting rigs (`studio`, `raking`, `overcast`), plus motion stability suite (neutral↔smile, blink + `20°` gaze with pupil `< 0.5°` of cornea apex, `30°` turn, profile↔front, moving rim, subpixel pan, rapid cut) |

### Explicit Non-Waiver Rules

- **No CPU-only graduations:** A module with zero GPU renders or only `contended: true` profiles remains in `experimental_lib/` (this directly reflects why Lanes A–E were held at the Opus merge gate).
- **No synthetic-fixture bypasses:** A solver driven by a scripted test fixture (such as Lane C’s `pressure()` curve in the blood PDE) cannot graduate until driven by real upstream physics outputs.
- **No vertex-only collision claims:** Any geometric contact or drape kernel must pass **edge-midpoint + strict interior Möller–Trumbore triangle-pair checks**, not solely vertex-against-analytic-cone distance.
- **Immediate rollback on regression:** If a graduated `stdlib/` module breaks determinism, pushes a stage above `8` storage buffers, or regresses an exclusive M4 gate, fix forward immediately or revert to `experimental_lib/` rather than weakening the gate.
