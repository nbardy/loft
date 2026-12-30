# Loft Core Architecture: Live Middle Representations, Fiber/Gauge Primitives & Tooling

This 1-page specification locks down the refined interaction between Loft's ~10k LOC core (`crates/`), programmable `stdlib/`, look-dev DAG runner (`tools/loft-tools/`), and authoring craft skills (`.agents/skills/`).

---

## 1. The Four Orthogonal Layers

| Layer | Responsibility | Hard Invariant |
|---|---|---|
| **Core Meta-Engine (`crates/`)** | Generic compiler (`L=1` interval bounds, `.loft` → WGSL), generic `table` / `dispatch` / `draw` / stock render targets (`ColorHdr`, `Vis64`, `DepthBuf`, `ShadowMap`). | ~10k LOC cap; ZERO physics, sculpt, hair, or scene special-casing in Rust. `loft check` validates full `bundle::lower_program` lowering on CPU. |
| **Programmable Stdlib (`stdlib/`)** | All geometry, live middle reps (`stdlib/field/`), physics (`stdlib/physics/`), lighting (`stdlib/lighting/`), post-FX (`stdlib/post/`), and render passes (`stdlib/render/`). | ZERO hardcoded scene presets inside `stdlib/`. Scenes supply their own `.loft` field/material/light functions via `frame_pass.rs` holes. |
| **Look-Dev Pipeline (`tools/loft-tools/`)** | Fast DAG runner (`inspect`, `slice`, `render`, `clip`, `diff`, `trail`) with `blake3` caching and visual honesty gates. | Every `clip` auto-emits a 4×2 contact-sheet filmstrip PNG; `inspect` surfaces per-kind `derive_s`, `bound_evals`, true shadow `mm/texel`, and GPU table budgets. |
| **Authoring Craft (`.agents/skills/`)** | `visual-art-direction` + `sdf-character-craft`: Art Brief → Clay/Silhouette Gate → Sculpt/Middle Rep → Living Light → Filmstrip Gate → Absolute 1–10 Critique. | Never touch shaders/physics while bare Clay Matcap is broken; never claim video quality without inspecting the filmstrip. |

---

## 2. Two Chooseable, Non-Destructive Middle Representations

3D geometry splits along a fundamental mathematical fault line — **codimension-0 solids** vs. **codimension-1 thin manifolds** — so Loft supports **two complementary, live-compiled middle reps** sharing ONE `.loft` source of truth (never dead baked files!):

### Rep 1: `VolField` (`stdlib/field/` — Frame-Anchored Narrow-Band Residual Field)
- **Source IR:** A `.loft` base SDF `fn base_shape(p, t) -> f` + named local frames + an ordered declarative sculpt operator stack (`planar_chisel`, `crease_spline`, `clay_buildup`, `curvature_smooth`, `cavity_erode`, `voronoi_chip`).
- **Runtime IR:** A per-part local `f16`-packed 3D narrow-band brick (`96³` = `1.77 MB` or `128³` = `4.19 MB`) populated on Frame 0 (`~2 ms`) via `{{FIELD}}(p)` hole compilation (`f_total = f_base + Δ_sculpt`).
- **Consumers (zero duplication!):**
  1. **Renderer (`vol_trace.wgsl`):** Raymarches `VolField` into `ColorHdr` / `Vis64` / `DepthBuf` / `ShadowMap` with `O(1)` differential geometry and soft shadows.
  2. **Physics (`cloth_sim`, `hair_sim`, `fur_sim`):** Samples `VolField` directly in 1 trilinear lookup — exact collision against the *post-sculpted* surface, making eye/limb clipping structurally impossible.
  3. **Optional Mesh Export:** Dual Contouring / Surface Nets lowers `VolField` to triangles/`.glb` on demand without disconnecting `.loft`.

### Rep 2: `SurfMesh` (Anchored 2-Manifold Surface)
- **Role:** Thin multi-layered sheets (XPBD cloth, capes, wings, leaves) and crisp sharp-edged shells where codimension-1 topology is natural.
- **Interaction:** Collides directly against `VolField` (monotonic normal-bundle height ordering across layers) and composites via shared `DepthBuf` + `ShadowMap` + `Vis64`.

---

## 3. Differential Geometry, Gauge Invariance & Fiber Bundles (Practical Core)

Instead of global UV charts (which break at poles/seams by the Hairy Ball Theorem) or gimbal-flipping `ref_up` hacks, `stdlib/field/` and `stdlib/physics/` expose three compact, gauge-invariant primitives:

1. **Second Fundamental Form / Hessian Shape Operator (`vol_shape_op` on `VolField`):**
   - Computes the 3×3 Hessian $\nabla^2 f$ in 6 finite-difference taps and projects onto the tangent plane to extract:
     - **Mean curvature $H = \frac{1}{2}(\kappa_1 + \kappa_2)$** — convex worn stone edges vs. concave folds.
     - **Gaussian curvature $K = \kappa_1 \kappa_2$** — distinguishes peaks/knuckles ($K > 0$), cylindrical folds ($K \approx 0$), and saddles ($K < 0$).
     - **Principal curvature directions $(d_1, d_2)$** — a gauge-covariant 2-RoSy direction field aligning strata, chisel marks, brush grain, and anisotropic sheen along true surface geometry with **zero UVs**.
   - Plus `O(1)` **Cavity** (`f(p + rN) - r`) for crevice moss/grime and **Thickness** (`f(p - rN)`) for warm translucent SSS.
2. **Parallel-Transported Bishop Connection Along 1D Fibers (`bishop_step`):**
   - Hair/fur locks are modeled as a **Fiber Bundle** $\pi: E \to \mathcal{M}$ over the base surface.
   - Transporting each strand's frame $(u_j, v_j)$ from segment $j \to j+1$ via minimal rotation $R(t_j \to t_{j+1})$ eliminates the 90° gimbal-flip bowtie kinks caused by `select((0,1,0), (1,0,0), |t.y| > 0.9)`.
3. **Normalized Living Look-Dev (`ray_geometry_contact.wgsl`, `stdlib/lighting/lookdev.loft`, `stdlib/post/bloom.wgsl`):**
   - Normalized multi-scale AO (micro facial taps `0.006..0.24 m`, zero black clamping), smooth quadratic penumbra soft shadows, warm key + cool sky fill + warm-tinted skin AO + negative-`N·L` terminator SSS + directional environment bounce + HDR bloom + warm/cool grade + parabolic vignette.
