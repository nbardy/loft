# Loft Continuum Materials

**Editable, physically scaled surfaces from 0.2 mm mineral grain to 20 m vistas — in 3.33 MiB, with 0 LOC in `crates/`.**

See [Learning generative rules from nature](../design_docs/continuum_discovery.md) for how Continuum Shapes and Continuum Materials can learn from the same specimens.

**[Explore the live WebGPU &amp; HTML Studies Portal &rarr;](https://nbardy.github.io/loft/)** · [Live Procedural Finish Relighter](https://nbardy.github.io/loft/design_docs/screen_studies/finish-study.html) · [Serenity Macro Inspector](https://nbardy.github.io/loft/design_docs/screen_studies/serenity-closeups/index.html) · [Fired Hearth Rhino Study](https://nbardy.github.io/loft/studies/fired-hearth/index.html)

Traditional 3D material pipelines force a three-way trade-off:
1. **Static 4K/8K PBR scans (Megascans / Poly Haven):** 64–256 MiB opaque textures that blur at `1 mm` close-ups, tile visibly at `20 m`, and cannot be customized structurally in code.
2. **Closed procedural graphs (`.sbsar`):** Editable parameters, but baked into finite tiles that still blur up close and repeat zoomed out.
3. **Pure online procedural shaders:** Infinite resolution, but expensive per pixel, prone to grazing shimmer without variance prefiltering, and easy to fall into repetitive noise clichés.

Loft **Continuum Materials** solves all three inside [`stdlib/materials/`](../stdlib/materials/) using a causally coupled three-scale architecture that feeds directly into Loft's `OpenPBR` / `MicroSurface` pipeline.

---

## Macro → Micro Anchored Zooms

Every row below zooms straight onto a single fixed rest-space anchor (same seed, camera axis, and studio lighting) — verifying that macro folds, quarry joints, stitch grooves, and fractures stay locked in 3D space while sub-millimetre yarns, cleavage steps, pores, and scratches emerge cleanly with zero popping or brightness drift.

![Anchored macro to micro zooms for Indigo Denim, Wool Herringbone, and Coastal Granodiorite from 1,800 mm down to 6 mm](continuum/macro_to_micro_zooms.webp)

![Anchored macro to micro zooms for Stitched Saddle Leather from 1,800 mm to 12 mm and Volcanic Obsidian from 1,800 mm to 24 mm](continuum/leather_obsidian_zooms.webp)

---

## Close-Up Showcase

### Flagship 3D Continuum Specimens

Multi-bounce HDR Metal renders of volcanic obsidian, coastal granodiorite, seamless `0/2π`-wrapped old-growth cedar bark, and in-scene saddle leather, cast brass, and quilted woven cloth:

![Flagship 3D Continuum close-ups: tumbled volcanic obsidian, coastal granodiorite, old-growth cedar bark, and in-scene saddle leather with cast brass and quilted cloth](continuum/flagship_specimens.webp)

### Fabrics & Sub-Millimetre Organic Fibres

Five woven Continuum fabrics (each backed by two registered `256²` relaxed/worn moment banks for instant live wear edits without rebaking) alongside sub-millimetre split fur locks, feather vanes, and compressed saddle leather:

![Five draped Continuum fabrics and sub-millimetre close-ups of split fur locks, feather vanes, and stitched saddle leather](continuum/fabrics_and_fibres.webp)

### Formed Metal, Scored Wear & Real-Model Macro Zooms

The same linear-moment slope filtering extends to formed edges, analytic directional scratches (`scoring.wgsl`), and weathered industrial metals — verified across the full fitted Serenity airframe from orbital distance down to individual rivets, louvers, and hammered copper badges (see also [Design a finish without reference images](PROCEDURAL_FINISHES.md)):

| Orbital Airframe (Full Model) | Mid-Field Hull & Copper Conduits |
| --- | --- |
| ![Serenity in orbit over a night-lit planet with volumetric drive plume and weathered metallic plating](../design_docs/screen_studies/cinema/serenity-ultra.webp) | ![Mid-field hull close-up showing weathered steel panels, copper conduits, louvers, and Serenity livery](../design_docs/screen_studies/serenity-closeups/neck.webp) |

| Stamped Hatches & Rolled Hinges | Scratched Louvers & Warm Emissive Bounce |
| --- | --- |
| ![Close-up of stamped access hatches, rolled hinges, fasteners, and weathered brushed steel](../design_docs/screen_studies/serenity-closeups/cover.webp) | ![Macro close-up of anisotropic scratched steel louvers, warm bronze backing, and emissive strip bounce](../design_docs/screen_studies/serenity-closeups/blinds.webp) |

| Extreme Macro: Rivets, Micro-Scores & Hammered Copper | Fired Hearth Saddle: Leather, Brass, Cloth & Hide |
| --- | --- |
| ![Extreme macro of domed rivets, rolled bevel lip wear, micro-scratches, and hammered copper badge with brass bars](../design_docs/screen_studies/serenity-closeups/seam.webp) | ![In-scene close-up of Continuum stitched saddle leather, cast brass buckles, quilted cloth, drum, feathers, and rhino hide](showcase/fired_hearth_saddle.webp) |

### Hybrid `0.2 mm` BioSkin & Translucent Mineral Close-Ups

The same macro-atlas + analytic micro-relief pattern drives Loft's beta **GNM + Hybrid BioSkin** skin pipeline (`512²` physiological tissue atlas + `0.2 mm` bandlimited pores and Gabor furrows with Continuum slope-variance folding) alongside our image-free finishes:

| GNM + Hybrid BioSkin (`0.2 mm` Multi-Scale Continuity) | Four Image-Free Finishes & Carved Nephrite |
| --- | --- |
| ![Comparison of raw 512x512 skin maps vs Hybrid BioSkin with 0.2 mm analytic pores, Gabor furrows, and live story edits](showcase/gnm_bioskin_multiscale.webp) | [![Chipped blue enamel, drawn brass, glazed stoneware, and creased leather under strip lights](../design_docs/screen_studies/cinema/finish-lit.webp)](PROCEDURAL_FINISHES.md)<br>![Macro close-up of translucent carved nephrite jade showing internal mineral banding and fractured rind](studies/nephrite.webp) |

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
- **Zero shimmer & zero fake shiny zoom-out:** Raw slope moments `(μ, Q)` filter linearly in standard 2×2 mipmaps. Reconstructing the positive-semidefinite covariance `C = Q − μμᵀ` folds sub-pixel bump variance into effective roughness in one ledger — `r_eff = (r⁴ + tr(C)/2)^(1/4)` — without double-counting.
- **Fast at distance:** Unresolved far hits take a warp-coherent early-out that skips micro evaluation and heavy glint/anisotropic loops, falling back cleanly to the filtered smooth lobe.
- **Pure code by default, scan-donor compatible:** Flagship materials (`continuum_granite`, `continuum_obsidian`, `continuum_bark`, `continuum_fabrics`, `continuum_leather`, `continuum_fibre`) are kilobytes of readable, agent-editable `.loft`/`.wgsl` code, while the same `2×256²` linear-moment bank layout can also ingest landmark-scrubbed scan donors.

![PBR channel breakdown for Continuum Obsidian: Albedo, World Normal, Roughness with covariance folding, and multi-bounce studio Beauty](continuum/obsidian_pbr_aov.webp)

---

## Core Modules (`stdlib/materials/`, `0 LOC` in `crates/`)

| Module | Role |
| --- | --- |
| [`stdlib/materials/continuum.loft`](../stdlib/materials/continuum.loft) | `ContinuumRow` (20 B), `ContinuumState` (48 B), `continuum_inputs`, `continuum_bank_tables`, `continuum_reduce_and_publish`, `continuum_study_donors`. |
| [`stdlib/materials/continuum.wgsl`](../stdlib/materials/continuum.wgsl) | Binary16 codec, wrapped bilinear/trilinear lookup, 3-tap triangle-lattice stochastic sampler (isotropic rotation for stone; translation-only for directional bark), exact Jacobian pullback (`Jᵀs`, `JᵀQJ`), PSD covariance reconstruction, RNM normal composition, ray-cone bounce advancement, and bandwidth early-out. |
| [`stdlib/materials/continuum_reduce.wgsl`](../stdlib/materials/continuum_reduce.wgsl) | Dirty-input classifier (`< 0.10 ms` on clean frames), 8-level `f32` 2×2 box moment reducer, and atomic generation publisher. |
| [`continuum_obsidian.loft`](../stdlib/materials/continuum_obsidian.loft) · [`continuum_granite.loft`](../stdlib/materials/continuum_granite.loft) · [`continuum_bark.loft`](../stdlib/materials/continuum_bark.loft) | Flagship geological and botanical Continuum evaluators (conchoidal obsidian, granodiorite, and `0/2π`-wrapped cedar bark). |
| [`continuum_fabrics.loft`](../stdlib/materials/continuum_fabrics.loft) · [`continuum_leather.loft`](../stdlib/materials/continuum_leather.loft) · [`continuum_fibre.loft`](../stdlib/materials/continuum_fibre.loft) | Woven fabrics (silk, linen, denim, velvet, herringbone wool), stitched saddle leather, and organic fur/feather fibres. |
| [`continuum_ceramic.loft`](../stdlib/materials/continuum_ceramic.loft) · [`continuum_bronze.loft`](../stdlib/materials/continuum_bronze.loft) · [`continuum_travertine.loft`](../stdlib/materials/continuum_travertine.loft) · [`continuum_slate.loft`](../stdlib/materials/continuum_slate.loft) · [`continuum_damascus.loft`](../stdlib/materials/continuum_damascus.loft) | Extended library covering celadon crackle glaze, verdigris bronze, banded travertine, highland slate, forged Damascus steel, terracotta, driftwood, glacial ice, and iridescent chitin. |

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

## Verification, Budgets & Reference Scenes

- **Exact Moment Math Gate ([`scenes/continuum_moment_verify/`](../scenes/continuum_moment_verify/)):** Verifies the 4-quadrant opposite-slope identity (`μ = 0`, `C = diag(a²/2, a²/2)`, `r_eff⁴ − r⁴ = a²/2`), flat-surface 3-way-tie normal continuity, constant-tilt invariance, and clean-frame skip.
- **Anchored Zoom & Studio Harnesses:**
  - Obsidian: [`scenes/continuum_obsidian_sheet/main.loft`](../scenes/continuum_obsidian_sheet/main.loft)
  - Granite & Cedar Bark: [`scenes/continuum_granite_bark_sheet/granite.loft`](../scenes/continuum_granite_bark_sheet/granite.loft), [`scenes/continuum_granite_bark_sheet/bark.loft`](../scenes/continuum_granite_bark_sheet/bark.loft)
  - Woven Fabrics: [`scenes/continuum_fabrics/main.loft`](../scenes/continuum_fabrics/main.loft) ([README](../scenes/continuum_fabrics/README.md))
  - Procedural Finishes & WebGPU Study: [PROCEDURAL_FINISHES.md](PROCEDURAL_FINISHES.md) · [STUDIES.md](STUDIES.md)
- **Memory & Latency Budgets:** `0 LOC` in `crates/`, `3.33 MiB` resident bank (`≤ 5 MiB` budget), `< 50 ms` warm Metal rebake on structural edit, `< 0.10 ms` clean-frame classifier.
