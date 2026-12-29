# Helium-09 — Stdlib Audit: SDF Sculpt & GPU Mesh Primitives

**Scope:** Read-only audit of `stdlib/sdf/{solid.loft, sculpt.loft, shape_detail.loft, pagoda_roof.wgsl, fluted_lock.wgsl}` and `stdlib/mesh/{mesh.loft, mesh_surface.wgsl, mesh_sweep.wgsl}`, cross-referenced against current repo usage (`scenes/fired_hearth/`, `scenes/north_shore_v5/`, `stdlib/lighting/online_nrc.loft`, `stdlib/render/caustic_splat.loft`).
**Constraint:** `0 LOC` in `crates/` — catalog existing primitives, `on load` compute-bake compatibility, and concrete upgrade paths for North Shore's carved stone shrine.

---

## 1. Executive Summary

Loft's `stdlib/` already contains a remarkably complete **two-tier geometry toolkit**:
1. **Analytical, `@Space`-polymorphic, interval-proved `.loft` SDF libraries** (`solid.loft`, `sculpt.loft`, `shape_detail.loft`) — exact/bounded-Lipschitz primitives, organic sweeps, beveled CSG, and shape-aware anatomical relief/fold operators.
2. **Compute-safe raw `.wgsl` architectural/ornamental SDF snippets** (`pagoda_roof.wgsl`, `fluted_lock.wgsl`) — zero bindings, zero derivatives, zero template slots; already injected via Loft shader-slot parameters (`roof:`, `locks:`).
3. **Zero-CPU-buffer GPU procedural triangle mesh schedules** (`mesh.loft`, `mesh_sweep.wgsl`, `mesh_surface.wgsl`) — data-driven storage tables (`MeshSweeps`, `MeshSheets`) rendered via vertex-pull draws with built-in ShadowMap, Vis64, DepthBuf, ColorHdr, and Normal AOV support.

**Key opportunity:** None of the `stdlib/mesh/` schedules currently bake to persistent geometry via `on load` compute — they re-evaluate parallel transport (`msw_frame` **3× per vertex** in non-shadow passes) every frame. Meanwhile, `north_shore_v5` *already* proves the `on load` / readiness-gated GPU `Patch[]` + Morton-TLAS bake pattern (`world.loft`), and its carved stone lantern (`CHARTS[10]`, 30,720 quads) still approximates a four-hip pagoda roof with a soft circular `cos(4*a + 0.54)` sinusoid. Dropping `pagoda_roof.wgsl` (+ `scroll_tip` / `fluted_lock`) into that `on load` bake sharply resolves the square hip ribs, fascia overhang, and upturned eaves at **0 LOC in `crates/`**.

---

## 2. Inventory: `stdlib/sdf/`

### 2.1 `solid.loft` (138 lines) — Core CSG & Primitives (`.loft`, `@Space`-polymorphic)

| Function | Signature / Summary | Lipschitz / Notes |
|---|---|---|
| `sphere` | `[S](v: v3@S, r: f) -> f` | Exact `length(v) - r`. |
| `capsule` | `[S](p, a, b: p3@S, r: f) -> f` | Exact uniform capsule; `dot(ba,ba)` clamped at `1e-12`. |
| `box_sdf` | `[S](v: v3@S, half: rgb) -> f` | Exact axis-aligned box (`rgb` used as `v3` alias). |
| `round_box` | `[S](v: v3@S, half: rgb, r: f) -> f` | Rounded box (`box_sdf(v, half - r) - r`). |
| `ellipsoid` | `[S](v: v3@S, r: v3) -> f` | 1-Lipschitz bound `(length(v/r) - 1) * min(r)`. |
| `round_cone` | `[S](p, a, b: p3@S, ra, rb: m) -> m` | Exact convex hull of two endpoint balls; handles nested/coincident balls; interval-checker clamps `span >= 1e-6`, `c >= 1e-6`. |
| `taper` | `[S](p, a, b: p3@S, ra, rb: f) -> f` | Linear-radius capsule; `L = 1 + |rb - ra|/|b - a|`. |
| `shell` | `(d: f, half_thickness: f) -> f` | Thin hollow shell `abs(d) - half_thickness`; preserves `L(d)`. |
| `plane_cut` | `[S](p, origin: p3@S, normal: rgb) -> f` | Oriented half-space (use inside `max`/`smax`). |
| `bezier_taper` | `[S](p, a, b, c: p3@S, ra, rb: f) -> f` | Unrolled 4-segment quadratic Bézier via `taper`. |
| `bezier_cone` | `[S](p, a, b, c: p3@S, ra, rb: m) -> m` | Exact 1-Lipschitz 4-segment quadratic Bézier via `round_cone`. |
| `smin` / `smax` / `ssub` | `(a, b, k: f) -> f` | Polynomial smooth CSG (IQ); convex-combination gradient. |
| `chamfer_union` / `inter` / `sub` | `(a, b, r: f) -> f` | Hard-surface 45° Mercury/IQ bevel CSG (zero roundness). |

### 2.2 `sculpt.loft` (349 lines) — Organic Sculpting Primitives (`.loft`, `@Space`-polymorphic, L = 1.00)

Internal helpers (private): `axis_u`, `transport_u` (twist-free parallel transport with degenerate fallback at `1e-5`), `to_local` (component-wise orthonormal projection to keep exact interval Jacobian `L = 1.00`), `oval_segment_framed`.

| Public Function | Summary | Compute / Bake Notes |
|---|---|---|
| `vesica_segment` | Exact 3D almond/lens revolution solid (`a -> b`, midpoint half-width `w`) via 5-segment inscribed-ball `round_cone` envelope folded across `abs(q.z)`. | Loop-free; `L = 1.00`. Good for leaves, petals, eyes, stone finials. |
| `uneven_capsule_3d` | Wrapper over `round_cone` with clamped nonnegative radii. | Loop-free; `L = 1.00`. |
| `fur_lock` | Core guard lock + 5 deterministic splitting tapered locks around `facing`. | Static `for i in 0..5` loop; distance-bounded for straight guide. |
| `oval_cone` | Anisotropic tapered oval cone (`rx`, `ry`, `r_tip`) via scaled `round_cone`. | Loop-free; `L = 1.00`. |
| `oval_bezier` | 4-segment quadratic Bézier with parallel-transported oval cross-section (`flat_x`). | Loop-free unrolled chain; great for beaks, ribbons, arched brackets. |
| `feather_blade` | Curved lanceolate vane (`oval_segment_framed` × 4) + proud central rachis quill (`round_cone` × 4), joined with `smin`. | Loop-free; `L = 1.00`. |
| `collar_roll` | Draped 16-segment ring (mirrored across `abs(q.x)` from 8 `round_cone`s) with cosine front sag `droop`. | Loop-free; `L = 1.00`. |
| `brow_carve` | `ssub` eye sockets (`k=0.015`) + `smin` overhanging brow ridge (`k=0.018`). | Pure scalar CSG. |
| `sabs` | C2-smooth `sqrt(x*x + max(k, 1e-8))` to kill midline lighting creases. | Pure scalar. |
| `tapered_ellipsoid` | Ellipsoid interpolating `r_bot -> r_top` linearly along Y in `[y0, y1]`. | Pure vector; ideal for torsos, urns, balusters. |
| `hood_shell` | Thickened cloth shell `abs(d) - max(thickness, 0.0)`. | Pure scalar. |
| `braid_twist_offset` | 2D offset of strand `k` in a 3-strand braid (`ang = t*18 + k*2π/3`). | Pure 2D helper. |

### 2.3 `shape_detail.loft` (206 lines) — Shape-Aware Relief, Joins & Weathering Masks (`.loft`)

Designed for raymarched surfaces and procedural sculpting without uniform `smin` bloat.

| Public Function | Category | Lipschitz / Key Property |
|---|---|---|
| `joint_crease_fold` | Relief | Quintic-tapered cosine flexion creases perpendicular to `bend_axis`; amplitude-capped so base + crease stays `< L = 2.5`. |
| `plate_step_fold` | Relief | Raised beveled plate (`smax`) over recessed groove along `d_seam == 0`. |
| `dermal_tubercle_bump` | Relief | Positive tri-periodic nodule relief masked by `region_mask` (documented slope budget). |
| `dynamic_join` | CSG Join | Spatially varying sharpness between `k_soft` and `k_sharp` via `max(s_soft, s_sharp - (1-m)*gap_max)` — avoids `mix()` smear. |
| `overlap_apron_join` | CSG Join | Hinge-to-overhang shield/flap with crisp beveled lip and undercut shadow trench (`depth <= 0.30*w`). |
| `flexion_joint_join` | CSG Join | Outer bony tautness (`k_taut`) vs inner pinched crease (`k_pinch`) + buckled skin rolls along medial plane `d_upper - d_lower`. |
| `chisel_plane` | Hard-surface | Localized beveled plane cut (`smax`) shifting half-space away by `reach` outside `mask`. |
| `gravity_drape_fold` | Cloth/Skin | Asymmetric hanging apron with crisp lower lip + undercut shadow trench (`0.65*h`). |
| `overlap_fold` | Cloth/Skin | Pressure-driven rolling lip over soft bank (`fold_lip`, private), bounded window (`d in [-r, 4r]`, `|u| <= 4.5r`). Signed field, not unit distance. |
| `strap_pinch_join` | Contact | Indents `d_body` under `d_strap <= 0` and pushes pinched bulges flanking both sides. |
| `sdf_curvature_masks` | Mask | `[convex_wear, concave_grime]` from 6 axial Laplacian taps at `±eps`. |
| `contact_seam_mask` | Mask | Zero-crossing contact mask around `d_other == 0` with `warp` width modulation (`±50%`). |
| `ground_weather_masks` | Mask | `[mud_splash, dorsal_dust]` for `+Y` up and ground `y=0`. |
| `growth_flow_pattern` | Mask | `[signed_relief, groove_mask]` from arc-aligned rings + azimuth flutes + tip wear. |

### 2.4 `pagoda_roof.wgsl` (17 lines) — Architectural Roof Primitive (Raw `.wgsl`, Stateless)

```wgsl
fn pagoda_roof(p:vec3f, span:f32, rise:f32, turn:f32) -> vec2f
```
- **Folding:** Exact square-plan 4-hip symmetry via `v = abs(p.xz)`, `r = max(v.x, v.y)`, `along = min(v.x, v.y)`.
- **Profile:** Concave parabolic slope `pitch = rise*(1-u)*(1-0.58*u)` + cubic corner upturn `tip = turn*s*s*s` (`u = saturate(r/span)`, `s = saturate(along/span)`).
- **Slope correction:** `y = (p.y - pitch - tip) * 0.72`.
- **Dual output `vec2f(roof, min(fascia, rib))`:**
  - `.x` (`roof`): slab shell `max(abs(y) - 0.0038, edge) - 0.0013`
  - `.y` (`min(fascia, rib)`): rounded eaves lip `length(vec2f(edge, y)) - 0.0056` and raised 45° diagonal hip rib `max(length(vec2f(0.7071*(r - along), y - 0.003)) - 0.0035, edge)`.
- **Current consumer:** `scenes/fired_hearth/porcelain_sovereign_portrait.loft` injects it via `roof: "../../stdlib/sdf/pagoda_roof.wgsl"` into `kiln_deity.wgsl:shrine()`, which uses `.x` with material `8` (cobalt roof) and `.y` with material `3` (gold fascia/hip ribs).
- **Scale caveat:** All five thickness/bevel/rib constants (`.0038`, `.0013`, `.0056`, `.003`, `.0035`) are hardcoded for `kiln_deity` figurine scale (`span ≈ 0.14–0.20 m`). See §5 for scaling to North Shore.

### 2.5 `fluted_lock.wgsl` (40 lines) — Swept Ribbed Curves & Volutes (Raw `.wgsl`, Stateless)

- **`fluted_lock(p, a, b, c, d, r0, r1, front) -> f32`:** 10-segment cubic Bézier core + **separately projected** tapered raised front rib (`0.84*R` offset, `0.255*R` radius). Explicitly solves the ridge-beading artifact caused by reusing the core closest-point `u` at knot transitions.
- **`scroll_tip(p, centre, r, width) -> f32`:** 16-segment inward logarithmic-like volute spiral in XY (`angle = 6.65*t`, radius decays `1 - 0.8*t`, drifts forward `+0.44*width*t`), tapering capsule width by `1 - 0.74*(...)`.
- **Current consumers:** `scenes/fired_hearth/lib/kintsugi_lion_head.wgsl` and `kintsugi_sovereign.wgsl`, injected via `locks: "../../stdlib/sdf/fluted_lock.wgsl"`.

---

## 3. Inventory: `stdlib/mesh/`

Zero CPU vertex buffers — **pure vertex-pull GPU procedural meshes** with integrated shadow, normal-AOV, depth, and Vis64 (`0x7779xxxx` sweeps / `0x777Axxxx` sheets) output.

| Primitive | Struct & Stride | Tessellation | Key Features |
|---|---|---|---|
| `MeshSweeps` (`mesh.loft`, `mesh_sweep.wgsl`) | `MeshSweepRow`: `6 × v4` (**96 B** / 24 f32) | `MSW_SEGS=20 × MSW_SIDES=16 × 6` = **1,920 verts/row** (cap 256 → 491,520 verts) | Cubic Bézier swept tube with Rodrigues parallel transport (`msw_frame`), aspect `ry/rx`, twist, N-gon facet or fluted cosine profile (`msw_profile`), 3 cap modes (dome / open / needle), 5 materials (stone, metal GGX, wood, velvet, emissive), negative `mat_id` skips shadow. |
| `MeshSheets` (`mesh.loft`, `mesh_surface.wgsl`) | `MeshSheetRow`: `7 × v4` (**112 B** / 28 f32) | `MSH_NU=24 × MSH_NV=24 × 6` = **3,456 verts/row** (cap 64 → 221,184 verts) | Bilinear quad patch with hem scallop, top collar arch bow, gravity sag, animated wind flutter (`frame.eye.w`), dual-harmonic pleats, tangent-aligned weave micro-normal, accent hem trim, 5 materials (velvet, anisotropic silk, linen, brocade/metal, backlit leaf). |

**Schedules exported by `mesh.loft`:** `mesh_sweeps_shadow(capacity=256)`, `mesh_sweeps_draw(capacity=256, shadow_soft=2.8)`, `mesh_sheets_shadow(capacity=64)`, `mesh_sheets_draw(capacity=64, shadow_soft=2.8)`.

**Used by:** `studio_lookdev.loft`, `golem_v1_loft`, `heron_v1_loft`, `heron_v2_loft`, `stormwall_armies_v3/v4/v5`, `queue2_studio_ray_smoke.loft`.

### Compute-Bake Limitations Found in `stdlib/mesh/`
1. **Per-vertex redundant work in `vs_mesh_sweep`:** `msw_frame()` executes a sequential transport loop `1..=ceil(t*20)` **3 times per vertex** in the color pass (`t`, `t-0.001`, `t+0.001` for finite-difference tangents). Baking vertices/normals once in an `on load` compute pass removes all redundant transport loops for static sweeps and exposes real triangles to BVH/TLAS path tracers.
2. **Fragment-only derivatives:**
   - `mesh_sweep.wgsl:117` uses `dpdx`/`dpdy` for flat-faceted N-gon normals (`count >= 3 && amp >= 0.99`).
   - `mesh_surface.wgsl:84` uses `fwidth(weave_uv)` to anti-alias fabric weave threads.
   - Neither can run verbatim inside a compute kernel; compute bakers must compute face normals analytically from corner positions and replace `fwidth` with texel/cell footprints.
3. **Hardwired shader boilerplate:** Both files expect `{{SHADOW_PCF}}`, `{{AOV_MODE}}`, `{{SHADOW_SOFT}}` template substitutions and hardcoded `@group(1) @binding(0)`. Reusing `msw_frame`/`msw_eval`/`msh_eval` in compute bakes requires factoring pure geometry evaluators into slot-injectable WGSL snippets (matching `pagoda_roof.wgsl`'s convention).
4. **Edge-case note:** `msw_frame` guards `cosine > -0.9999` against 180° reversal; degenerate zero-length curves fall back to `(0,1,0)`. Static-frame baking makes adding proper Bishop/double-reflection parallel transport cheap.

---

## 4. Patterns That Work Cleanly With `on load` Compute Passes (`0 LOC` in `crates/`)

Verified directly in current `stdlib/` and `scenes/`:

| Pattern | Repo Proof Point | Best Use |
|---|---|---|
| **A. `pass ... on load` compute dispatch** | `stdlib/lighting/online_nrc.loft:31` (`pass nrc_init on load`), `stdlib/render/caustic_splat.loft:10,17` (`clear_caustics`, `trace_splats`) | One-shot buffer init, SDF-to-patch/mesh baking, sweep vertex precomputation, scatter/binning tables. |
| **B. `bake_tex ... on load` procedural texture/LUT** | `stdlib/materials/dfg_lut.loft`, `edge_dfg.loft`, `stdlib/lighting/ibl_octa.loft`, `stdlib/textures/{erosion, atlas_baker, rock_strata, car_materials}.loft` | Static `rgba16float` lookup tables, profile curves, and pre-baked SDF roof height/rib/AO masks. |
| **C. Multi-pass readiness-gated bake + TLAS publish** | `scenes/north_shore_v5/world.loft` (`CraftReady`, `CreekReady`, `TlasReady` 1-`u32` tables + `dispatch(...)` into `Patches[]`, `Nodes[]`, `TlasKeys[]` + `sort_morton` + `publish`) | Path-traced scenes baking static geometry patches + BVH once at startup, compatible with both raster and RT integrators. |
| **D. Slot-injected stateless `.wgsl` SDF snippets** | `scenes/fired_hearth/porcelain_sovereign_portrait.loft:5-6,13-14` (`locks: "../../stdlib/sdf/fluted_lock.wgsl"`, `roof: "../../stdlib/sdf/pagoda_roof.wgsl"`) | Composing pure, binding-free, derivative-free WGSL SDFs into any `on load` compute shader with zero compiler changes. |

**Important compatibility note:** `sculpt.loft`, `shape_detail.loft`, and `solid.loft` are `.loft` modules (not standalone `.wgsl`), so they plug into `.loft`-compiled shader graphs rather than raw `dispatch("foo.wgsl", ...)` slot injection. Meanwhile, `pagoda_roof.wgsl` and `fluted_lock.wgsl` are **immediately drop-in ready** for `on load` WGSL compute shaders. Also note that `docs/pipeline/META_ENGINE_AND_KERNELS.md` contains an older statement claiming `on load` was rejected for custom passes — modern `stdlib/lighting/online_nrc.loft` and `stdlib/render/caustic_splat.loft` confirm `pass ... on load` is now used in live schedules.

---

## 5. How `pagoda_roof.wgsl` (and `fluted_lock.wgsl`) Can Sharpen North Shore's Carved Shrine

### Current State (`scenes/north_shore_v5/`)
- `types.wgsl:30`: `CHARTS[10]` allocates `vec4u(178304, 128, 12, 20)` = **30,720 quads** (20 organs × 128 × 12) into `Patches[]`, baked once inside `stone_and_timber` (`geometry.wgsl:populate`).
- `geometry.wgsl:68-98`: `stone_point(piece, uv)` sweeps a 17-point radial profile (`y ∈ [0, 1.572 m]`, max roof half-width `0.55 m` in `y ∈ [1.042, 1.316 m]`). `piece == 7` is the `BRONZE` element; `piece 16..19` are 4 corner pillars; the rest are `CARVED` stone.
- **Visual weakness:** The roof eaves (`eaves` band in `y ∈ [1.012, 1.33]`) rely on a **circular harmonic bump** — `radial*(profile.y*(1 + 0.068*eaves*cos(4*a + 0.54))) + UP*(profile.x + 0.047*eaves*cos(4*a + 0.54))`. This lacks:
  1. True **square-plan flat hip planes** meeting at crisp 45° diagonal ridges,
  2. A rounded **carved stone fascia/drip lip** separating lit overhang from shadowed soffit,
  3. Authentic **cubic upturned eaves corners** instead of soft sinusoidal waves,
  4. Separate slope-vs-trim identity for moss/weathering accumulation.
- The finial flutes (`piece 14..15`) use a faint `0.004 * cos(10*a + 0.42)` sinusoid.

### Concrete Upgrade Paths (`0 LOC` in `crates/`, keeps `CHARTS[10]` TLAS slot intact)

1. **Inject `pagoda_roof.wgsl` into `geometry.wgsl` (with mandatory scale factor!):**
   - **Critical scale caveat:** Raw `pagoda_roof` constants (`.0038` half-thick, `.0013` bevel, `.0056` fascia radius, `.0035` hip rib radius) were tuned for `kiln_deity`'s `span ≈ 0.14–0.20 m` miniature. On North Shore's `span ≈ 0.55 m` stone lantern, raw constants yield paper-thin ~8 mm edges.
   - **Immediate zero-edit call:** Evaluate `pagoda_roof(p_local / k, span / k, rise / k, turn / k) * k` with **`k ≈ 3.0–3.5`** — scaling stone slab thickness to **~23–27 mm**, fascia radius to **~17–20 mm**, and hip rib radius to **~10.5–12 mm** (physically authentic carved granite).
   - **Cleaner long-term stdlib addition:** Add a parameterized sibling `pagoda_roof_scaled(p, span, rise, turn, thick, fascia_r, rib_r)` in `stdlib/sdf/pagoda_roof.wgsl` while keeping `pagoda_roof` byte-identical for `fired_hearth`.
   - **Rotation match:** Rotate `p.xz` by the shrine's existing `0.3927` rad (`π/8`) yaw so the four square hips align with the four corner pillars (`piece 16..19` at `π/4 + k*π/2`).

2. **Exploit the `vec2f(roof, min(fascia, rib))` dual distance return:**
   - Replace the roof tiers (`piece 10..13`) inside the `on load` patch baker by projecting a **folded square-plan grid** onto `min(roof.x, roof.y) == 0` (3–4 Newton/bisection steps along the vertical/radial chart direction, or direct analytical `y = pitch + tip` with the `fascia` & `rib` fillet blended smoothly), then layering the existing `grain3` fracture micro-relief on top.
   - **Free material/ecology mask:** Store/encode `smoothstep(0.0, 0.008, roof.x - roof.y)` in the patch UV or material tag — proud dressed hip ribs and fascia shed rainwater and catch crisp grazing rim highlights, while recessed hip slopes accumulate wet lichen/moss in `surfaces.wgsl`.
   - Because `stone_point` computes normals via finite differences, crisp 45° hip ridges and fascia rollovers emerge automatically with **zero extra patch budget** (still 30,720 quads) and zero TLAS/shader changes downstream.

3. **Pair with `fluted_lock.wgsl` for authentic shrine ornament:**
   - Use **`scroll_tip`** at the four upturned corner eaves (`±span, turn, ±span`) to carve miniature stone **warabi-te** corner scrolls.
   - Use **`fluted_lock`** along the upper finial lotus/flame ribs (`piece 14..15`) instead of `0.004 * cos(10*a + 0.42)` — its independent rib closest-point projection guarantees bead-free crisp ridges right up to the apex.

---

## 6. Recommended Next Steps for Wave 2

1. **Zero-edit pilot (`north_shore` roof):** Wire `roof: "../../stdlib/sdf/pagoda_roof.wgsl"` into `north_shore`'s `on load` `stone_and_timber` pass with `k = 3.2` scaling on the lantern roof tier (`piece 10..13`); verify silhouette, soffit undercut, and moss-on-slope vs dressed-rib read.
2. **Stdlib factoring (`.wgsl` only):** Extract pure `msw_frame`/`msw_eval`/`msh_eval` math out of `mesh_sweep.wgsl`/`mesh_surface.wgsl` into binding-free helper files so `on load` compute passes can bake static sweeps/sheets directly into `Patches[]` or vertex buffers (eliminating 3× per-vertex transport loops and removing `dpdx`/`fwidth` compute incompatibilities).
3. **Parameterized `pagoda_roof_scaled`:** Add explicit thickness/fascia/rib parameters in `pagoda_roof.wgsl` (preserving existing `pagoda_roof` signature) for reuse across architectural stone, timber, and bronze roofs at arbitrary metric scales.
