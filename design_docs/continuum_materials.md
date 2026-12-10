# Loft Continuum Materials — Design Doc

> **Tagline:** *Editable surfaces from mineral grain to landscape.*
> **Measured launch promise:** Coherent, editable, physically scaled appearance from **0.2 mm features through 20 m views** with **0 LOC in `crates/`**.

Full Chief-Scientist literature review & citations: [astra_infinite_materials_lit_review.md](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/astra_infinite_materials_lit_review.md).

---

## 1. The Problem We Are Solving

Traditional 3D materials force an ugly three-way trade-off:
1. **Static 4K/8K PBR scans (Megascans / Poly Haven):** 64–256 MiB opaque bitmaps. Blurs at `1 mm` close-ups, repeats at `20 m` vistas, and cannot be meaningfully customized in code.
2. **Substance `.sbsar` graphs:** Editable sliders, *but* closed binary graphs that still bake a fixed finite tile (blurs up close, repeats zoomed out).
3. **Pure online procedural shaders:** Infinite resolution, *but* too slow in real time for rich geology, shimmers wildly when zoomed out if normals aren't variance-prefiltered, and easily slips into "Voronoi cobweb / Perlin cotton-ball" clichés.

## 2. The Architecture: Causal 3-Scale Continuum

Loft Continuum Materials eliminates the trade-off by combining three causally coupled layers inside `stdlib/materials/`:

```text
Layer 1 · MACRO (0.5 m – 20 m, always live in 3D rest/world metres)
  Physical history: quarry joints, fracture paths, flow strata, branch wounds, gravity runoff.
  Outputs ContinuumMacroState: (d_seam_m, seam_tangent, plate_id, flow_dir, wear_mask, facies_mean).
                                      │
                                      ▼  causal conditioning (aligned across every zoom!)
Layer 2 · MESO (5 mm – 500 mm, GPU-prebaked 2×256² Linear-Moment Pyramid = 3.33 MiB)
  Baked once on load or dirty structural parameter (< 50 ms warm target).
  5×u32 packed texels store: linear color residual + phase, (s_u, s_v, height_mm, r⁴),
  and raw second moments (s_u², s_u·s_v, s_v², secondary_mask).
  8 ordered f32 2×2 box reductions produce mathematically exact covariance mips: C = Q − μμᵀ.
                                      │
                                      ▼  warp-coherent bandwidth gate (σ_min(D)·f_min < 1.0)
Layer 3 · MICRO (< 5 mm / < 20 mm, analytic infinite-res — skipped when unresolved!)
  Razor-sharp crystal cleavage steps, finite directional scratches, hairline crazing,
  and strictly energy-conserving dielectric glints — folded smoothly into roughness when far.
```

### Why This Works Without Seams or Popping
- **Macro never disappears when you zoom in:** a master crack or quarry joint stays in the exact same 3D location from `20 m` down to `0.2 mm`.
- **Micro aligns to Macro:** micro chips, fracture chatter, and bright mineral infill spawn *along `d_seam_m`*, while crystal grain breaks cleanly across `plate_id` and bends along `flow_dir`.
- **Zero shimmer & zero fake shiny zoom-out:** raw slope moments `(μ, Q)` filter linearly in ordinary 2×2 mipmaps; reconstructing `C = Q − μμᵀ` folds lost bumpiness into `r_eff = (r⁴ + tr(C)/2)^(1/4)` in a single ledger (never double-counted!).
- **Fast at distance:** unresolved far hits skip the micro layer and bypass heavy anisotropic DFG / glint loops (`openpbr_prepare`'s 128-sample `op_aniso_dfg`, `glint_ggx`'s 64-sample loop) to evaluate a clean cached smooth lobe.
- **Pure code by default, scan-donor compatible:** our flagship materials are kilobytes of readable, AI-editable `.loft`/`.wgsl` code — while the exact same 3-plane `256²` layout can accept a landmark-scrubbed scan donor whenever a blind `96 mm` A/B test proves it wins.

## 3. Core Code Map (`0 LOC` in `crates/`)

- `stdlib/materials/continuum.loft` — `ContinuumRow` (20 B), `ContinuumState` (48 B), `continuum_bank_tables`, `continuum_reduce_and_publish`.
- `stdlib/materials/continuum.wgsl` — portable binary16 codec, wrapped bilinear/trilinear sampling, 3-tap triangle-lattice stochastic sampler (isotropic rotation for stone; translation-only for directional bark), exact Jacobian pullback (`Jᵀs`, `JᵀQJ`), PSD covariance reconstruction, RNM normal composition, ray-cone bounce advancement, and bandwidth early-out.
- `stdlib/materials/continuum_reduce.wgsl` — dirty-input classifier, 8-level f32 2×2 box moment reducer, and atomic generation publisher.
- `scenes/continuum_moment_verify/` — GPU unit gate verifying the exact 4-quadrant opposite-slope identity (`μ = 0`, `C = diag(a²/2, a²/2)`, `r_eff⁴ − r⁴ = a²/2`), flat-surface 3-way-tie normal continuity, constant-tilt invariance, and clean-frame skipping.

## 4. Non-Negotiable Release Gates

1. **Exact Moment Math Gate (`v1a`):** Quadrant opposite-slope, flat 6-axis + 3-way-tie normal continuity (`dot > 0.99999`), constant-tilt zero-variance, and clean-frame skip (`dirty == 0`).
2. **Physical Scale & Zoom Gate:** Side-by-side `12 mm · 96 mm · 480 mm · 1,800 mm · 10 m` panels + anchored zoom sequence into a single seam/joint with zero pop, zero brightness shift, and zero reseeding.
3. **Multi-Seed Gate:** Distinct seeds produce genuinely distinct fracture/joint/wound histories — never shifted copies of one tile.
4. **3D Form & PBR Gate:** Verified on studio balls + beveled blocks + hero objects (Monolith Golem multi-bounce HDR) under Film Studio + Grazing Rake + PBR AOVs (`Albedo · Normal · Roughness · Beauty`).
5. **Morphology Over Metrics:** Reject Voronoi cobwebs, concentric bullseyes, `*` stars, `1,800 mm` round mottling, and repeating bark knots by eye even if FFT/autocorrelation numbers pass.
6. **Budget Gate:** `0 LOC` in `crates/`, `≤ 5 MiB` persistent resident bank (3.33 MiB for two 256² chains), warm Metal rebake target `< 50 ms`, clean-frame classifier `< 0.10 ms`.
