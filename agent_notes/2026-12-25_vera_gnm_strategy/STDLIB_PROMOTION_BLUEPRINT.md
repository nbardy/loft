# Continuum promotion blueprint

**Proposed change to `crates/` — 0 LOC.** Promote five independently usable WGSL modules in stages. Keep the character builders, calibration data and pose constraints in `experimental_lib/character/`. This is a plan. The overnight files remain the reference implementations.

An author should be able to change the carrier, surface recipe or lighting independently. For example, a smooth chart consumer can already express the shape part using the [A1 interface](../../wave_a/lane_23_sdf_surface_math/continuum_shape_sdf.wgsl).

```wgsl
//@import "shape_sdf.wgsl" as shape
// Inside the calling shader, with all four jets in the same frame
let graph = shape::shape_compose(tube, bands, bounds, orientation_gain);
let site = shape::shape_material(graph);
```

The caller supplies geometry, optics and lighting. Thin `.loft` schedules own tables, capacity, dispatch, draw order and aliases. Use `//@import` for pure WGSL and `use wgsl` for entry points. Keep cameras, gallery order, named presets and display transforms in examples. Preserve the existing [Continuum bank](../../../../stdlib/materials/continuum.loft), [groom schedules](../../../../stdlib/groom/tile.loft) and their public signatures.

## First extraction · Shape and surface

### `stdlib/continuum/shape_sdf.wgsl`

Move A1's binding-free `ShapeTube`, `ShapeJet`, composition, projection and differential functions together. The input is a closest footpoint, an oriented principal frame, principal curvatures, their covariant derivatives and an independently certified lower bound on reach. Use millimetres, outward normal, positive inward height and positive mean curvature on a convex sphere. Convert metre footprints once at the library boundary.

- Bound absolute height and slope over **every prefix**, including overlap derivatives. Apply one chart-compatible gain limiting height to 0.2 reach and slope to 0.4. Within that tube, `1 ≤ |∇Φ| ≤ √1.25`. Clip `abs(Φ)/1.118035` at the certified boundary. A missing reach certificate routes to explicit carrier geometry with displacement disabled and the reason recorded.
- Evaluate mean and Gaussian curvature at each prefix's own root. Pass the signed sum of bands 3 and 4 as the inward residual. Export these values separately from the default `shape_material` response so the consumer controls deposition and wear. Preserve first and raw second slope moments only for detail omitted from geometry.
- Replay the [sphere, opposing sheets and discrete mesh controls](../../wave_a/lane_23_sdf_surface_math/PLAN.md). Require independent binary64 principal-curvature error below 1e−10/mm, zero guarded inversions and no new disjoint intersections. Keep the raw failures. A positive local determinant cannot certify separation of neighbouring sheets.

### `stdlib/continuum/surface_v2.wgsl`

Extract [A3](../../wave_a/lane_25_general_continuum_skin/continuum_surface_general.wgsl) in five parts. Keep substrate optics, port transport, clamped two-node Hermite buckling, exposure-driven deposits and reciprocal BRDF evaluation. Replace the gallery's site generator with caller-supplied rest coordinates, footprint, strain, normal frame, curvature and inward residual. Pressure strokes belong to the caller. Fold lost slope variance into roughness once via the existing [moment functions](../../../../stdlib/materials/continuum.wgsl).

Use one `recolor` invocation per recipe and cavity family. Each **228 B** input contains 57 packed words, distinct from the **336 B** output of 21 upper-triangular RGB `vec4f` rows. A 9×9 factorization handles six right-hand sides. Six recipes × three families require 18 invocations and 6,048 B of output. Invalidate on lining, weather or payload changes. A light move can reuse the cache.

Keep [A3's 24 harmonics](../../wave_a/lane_25_general_continuum_skin/PROTOCOL.md) as a reference. The [C3 degree-eight integral](METHODS.md) uses a polynomial lower bound and limits peak slope to 0.29 times the smaller GGX width. Carry that domain restriction into the call contract. Route higher slopes to the reference until a wider domain is qualified. Compare opposed 75° views, footprint and phase sweeps against direct integration, targeting <0.05% drift and <0.3% mean bias. Require RGB furnace ≤1, endpoint swap error <1e−6, nonnegative reconstructed diagonals and [per-lining transport bounds](../../wave_a/lane_25_general_continuum_skin/cavity_check.py) ≤2.5 percentage points. Port certificates cover specific solves. They confer no guarantee on feature detection or a new lining.

Use [the six-record gallery](c3_multidomain_continuum_universe.loft) as a second consumer alongside the A1 normal graph. It supplies exact curvature from a closed thickness field. The two carriers should meet at the site interface, with physical units, signed residual and a validity mask for absent prefix roots. Keep the gallery table, display rig and oriented sections local to the example.

## Independent consumers

### `stdlib/continuum/silhouette_shell.wgsl`

Combine [B1's gather](../../wave_b/lane_27_subdiv_sdf_silhouette/b1_carrier_gather.wgsl) and [shell](../../wave_b/lane_27_subdiv_sdf_silhouette/b1_silhouette_shell.wgsl). Bake pinned adaptive Loop stencils and child ownership outside the runner. Derive vertex count from the offset table. Gather posed positions, rebuild incident normals and compression, then recompute clearance and chart bounds after pose changes. Keep one writer per vertex.

Expand each projected facet rectangle by the displacement bound **before rasterization**. Solve for every candidate, include tangencies, discard empty rays and select nearest depth consistently for camera and shadows. B1 covers orthographic sinusoidal shear and compact polynomial disks. Every new field or projection needs its own enclosure and root test. Repeat [B1's signed outline, grazing and disocclusion cases](../../wave_b/lane_27_subdiv_sdf_silhouette/METHODS.md) on Metal with zero lost components and zero missed nearer hits. The CPU p95 of 0.000328 px measures a continuous outline.

### `stdlib/groom/groom_v5.wgsl`

Keep [B3's dynamic page layout](../../wave_b/lane_29_general_groom_v5/groom_v5_layout.wgsl) private to the [groom passes](../../wave_b/lane_29_general_groom_v5/groom_v5.wgsl). Attach roots to child barycentrics. Clear masks, bind and bin, compute deep opacity, prelight, then resolve against carrier depth. Allocate camera and light grids from actual dimensions and span count. Traverse intersected row and column bits in ascending ID order.

Move fixed shot, lighting and style data outside the module. B3 caps each edge at 2,048 px. For larger views, process bounded tiles with global projection coordinates and overlap for fiber radius and subpixel coverage. Reject insufficient capacity before dispatch. Test IDs 32,767 and 32,768, partial words, odd dimensions and seams against a brute-force oracle. Require zero span loss, exact candidate sets and <1% withheld motion opacity error. Inspect localized compressed-shadow errors and continuous root motion across all five styles before release.

### `stdlib/lighting/hdr_ibl_6lobe.wgsl`

Extract [B4's lookup](../../wave_b/lane_30_collars_armor_hdr_ibl/ibl_core.wgsl) with its [versioned bake](../../wave_b/lane_30_collars_armor_hdr_ibl/ibl_metrics.json). Isolate the legacy 277-row portrait prefix in an adapter. Preserve six spherical Gaussians, visibility per lobe, separate diffuse and Schlick moments, and fourth-root interpolation for narrow specular peaks. Rotate illumination and visibility together. Allocate the unreflected fraction to diffuse once. For a folded or cavity BRDF, integrate the incoming lobes through that BRDF or bake matching moments. Adding the stock GGX result would count reflection twice.

Support the two baked yaws and orthographic +Z eye explicitly until more views are qualified. Retain the failed hard-side bilinear control. Require withheld linear NRMSE below 5% diffuse and 10% specular, bearing error below 5°, furnace ≤1 and moving reflection peaks on rotation.

## Character work stays experimental

Under `experimental_lib/character/`, keep three independent builders behind the same position, triangle, material and attachment tables.

| Builder | Boundary and release blocker |
|---|---|
| GNM finite transport | Evaluate [B2's finite map](../../wave_b/lane_28_diffeo_expr_transport/METHODS.md) at each displaced material point. Seat rigid parts independently. Interpolate evaluated knot positions only on tested paths. The determinant certificate applies to pre-contact soft tissue. New expression mixtures need fresh swept tests. |
| Active-set contact seal | Solve all nine vertex-pair constraints per active triangle pair. Verify packed positions independently against [B2's gates](../../wave_b/lane_28_diffeo_expr_transport/GATES.md), including ≤0.25 mm corresponding seal distance, zero external crossings and zero unresolved intervals. Resolve the reported 811 front-visible eye-socket segments. Split the eight-binding playback pass before seven-binding integration. |
| Wardrobe and armor | Keep [B4's ring fitting, bevels and attachment rules](../../wave_b/lane_30_collars_armor_hdr_ibl/WARDROBE.md) with the character assets. Require ≥95% of each length-weighted seat arc within 0–3 mm and zero garment-to-skin crossings. The 168 discrete states leave continuous collision and rigid plate articulation open. |

## Release sequence

1. Archive each source hash, layout, units, fixture and failed control. Move independent verification into `tools/loft-verify/` at promotion. Publish the shape and surface pair first, then qualify shell, groom and lighting separately. Keep old imports live through each migration.
2. Run `wgsl-check --forbid-holes` and `check --offline --json` on each consumer and the combined schedule. Require deterministic passes and ≤7 storage buffers per stage including live parameters. Test reordered material rows and a second carrier. Run the repository static and full integration gates once on the combined revision.
3. Compare CPU and device depth, coverage, normals, deposits and linear radiance before display. Archive repeated Metal hashes, allocation, adapter, size, overrides and uncontended p95. Keep unmeasured device and observer gates open. Roll back a failed consumer by restoring its previous imports and table version.
