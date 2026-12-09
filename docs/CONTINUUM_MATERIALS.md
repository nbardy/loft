# Loft Continuum Materials

**Editable, physically scaled surfaces from 0.2 mm mineral grain to 20 m vistas — in 3.33 MiB, with 0 LOC in `crates/`.**

Traditional 3D material pipelines force a three-way trade-off:
1. **Static 4K/8K PBR scans (Megascans / Poly Haven):** 64–256 MiB opaque textures that blur at `1 mm` close-ups, tile visibly at `20 m`, and cannot be customized structurally in code.
2. **Closed procedural graphs (`.sbsar`):** Editable parameters, but baked into finite tiles that still blur up close and repeat zoomed out.
3. **Pure online procedural shaders:** Infinite resolution, but expensive per pixel, prone to grazing shimmer without variance prefiltering, and easy to fall into repetitive noise clichés.

Loft **Continuum Materials** solves all three inside `stdlib/materials/` (implemented on `hero/continuum-v1`) using a causally coupled three-scale architecture that feeds directly into Loft's `OpenPBR` / `MicroSurface` pipeline.

---

## Causal 3-Scale Architecture

```text
Layer 1 · MACRO (0.5 m – 20 m, always live in 3D world/rest metres)
  Physical history: quarry joints, fracture paths, flow strata, branch wounds, gravity runoff.
  Outputs ContinuumMacroState: (d_seam_m, seam_tangent, plate_id, flow_dir, wear_mask, facies_mean).
                                      │
                                      ▼  causal conditioning (aligned at every zoom)
Layer 2 · MESO (5 mm – 500 mm, GPU-prebaked 2×256² Linear-Moment Pyramid = 3.33 MiB)
  Baked once on load or dirty structural parameter (< 50 ms warm target).
  5×u32 packed texels store: linear color residual + phase, (s_u, s_v, height_mm, r⁴),
  and raw second moments (s_u², s_u·s_v, s_v², secondary_mask).
  8 ordered f32 2×2 box reductions build mathematically exact covariance mips: C = Q − μμᵀ.
                                      │
                                      ▼  warp-coherent bandwidth gate (σ_min(D)·f_min < 1.0)
Layer 3 · MICRO (< 5 mm / < 20 mm, analytic infinite-res — skipped when unresolved)
  Razor-sharp crystal cleavage steps, finite scratches, hairline crazing, and
  energy-conserving dielectric glints — folded smoothly into roughness at distance.
```

### Key Properties

- **Aligned across every zoom (`0.2 mm` → `20 m`):** Master fractures and quarry joints stay in the exact same 3D location as you zoom in; micro chips, fracture chatter, and mineral infill spawn causally along `d_seam_m`, break cleanly across `plate_id`, and align to `flow_dir`.
- **Zero shimmer & zero fake shiny zoom-out:** Raw slope moments `(μ, Q)` filter linearly in standard 2×2 mipmaps. Reconstructing the positive-semidefinite covariance `C = Q − μμᵀ` folds sub-pixel bump variance into effective roughness in one ledger—`r_eff = (r⁴ + tr(C)/2)^(1/4)`—without double-counting.
- **Fast at distance:** Unresolved far hits take a warp-coherent early-out that skips micro evaluation and heavy glint/anisotropic loops, falling back cleanly to the filtered smooth lobe.
- **Pure code by default, scan-donor compatible:** Flagship materials (`continuum_granite`, `continuum_obsidian`, `continuum_bark`) are kilobytes of readable, agent-editable `.loft`/`.wgsl` code, while the same `2×256²` linear-moment bank layout can also ingest landmark-scrubbed scan donors.

---

## Core Modules (`stdlib/materials/`, `0 LOC` in `crates/`)

| Module | Role |
| --- | --- |
| `stdlib/materials/continuum.loft` | `ContinuumRow` (20 B), `ContinuumState` (48 B), `continuum_inputs`, `continuum_bank_tables`, `continuum_reduce_and_publish`, `continuum_study_donors`. |
| `stdlib/materials/continuum.wgsl` | Binary16 codec, wrapped bilinear/trilinear lookup, 3-tap triangle-lattice stochastic sampler (isotropic rotation for stone; translation-only for directional bark), exact Jacobian pullback (`Jᵀs`, `JᵀQJ`), PSD covariance reconstruction, RNM normal composition, ray-cone bounce advancement, and bandwidth early-out. |
| `stdlib/materials/continuum_reduce.wgsl` | Dirty-input classifier (`< 0.10 ms` on clean frames), 8-level `f32` 2×2 box moment reducer, and atomic generation publisher. |
| `stdlib/materials/continuum_{granite,obsidian,bark}.loft` | Flagship wrapped Continuum material evaluators (granite, satin/conchoidal obsidian, timber/cedar bark). |

### Schedule Wiring Pattern

```loft
# 1. Allocate the 3.33 MiB two-bank moment pyramid (174,762 × 20 B rows) and classify dirty inputs
continuum_bank_tables(ContinuumBank, ContinuumStatus, inputs)

# 2. Deposit level-0 meso donors (early-outs immediately when dirty == 0)
deposit(ContinuumBank, ContinuumStatus, inputs)

# 3. Run 8 ordered f32 2×2 moment reductions and publish generation before shading
continuum_reduce_and_publish(ContinuumBank, ContinuumStatus, inputs)
```

---

## Verification & Budgets

- **Exact Moment Math Gate (`scenes/continuum_moment_verify/`):** Verifies the 4-quadrant opposite-slope identity (`μ = 0`, `C = diag(a²/2, a²/2)`, `r_eff⁴ − r⁴ = a²/2`), flat-surface 3-way-tie normal continuity, constant-tilt invariance, and clean-frame skip.
- **Memory & Latency Budgets:** `0 LOC` in `crates/`, `3.33 MiB` resident bank (`≤ 5 MiB` budget), `< 50 ms` warm Metal rebake on structural edit, `< 0.10 ms` clean-frame classifier.
