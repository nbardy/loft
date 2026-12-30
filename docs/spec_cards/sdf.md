# Loft Spec: SDFs, Kinds, Volumes & Spatial Soundness

## Declaring Kinds & Unified `shape(q, n)`
Prefer unified `shape(q, n)` for multi-material heroes (exact CSG material selection + certified Lipschitz bounds):
```loft
kind Pillar @World (at: p3@World, h: m > 0m = 1.2m, r: m > 0m = 0.25m) {
  shape(q, n) {
    subtract(0.02) {
      union(0.03) {
        capsule(q, at, at + [0, h, 0], r) with lambert([0.65, 0.62, 0.56])
        round_box(q - at, [r * 1.4, 0.08, r * 1.4], 0.02) with ggx([0.5, 0.48, 0.44], 0.5, 0.0)
      }
      sphere(q - (at + [0, h, 0]), r * 0.6) with ggx([0.2, 0.2, 0.22], 0.3, 0.8)
    }
  }
}
```
- CSG ops: `union`, `union(k)`, `subtract`, `subtract(k)`, `intersect`, `intersect(k)`.
- Split form also valid: `trace(q) = ...`, `material(q, n) = ...`, optional `visible(q, d) = ...`, or `surface(u, v) = ...`.
- Populate rows in `build { build for i in 0..n { emit Kind(...) } }`. Positive column bounds (`r: m > 0m`) keep interval bounds sound.

## Core & Organic SDF Library
- **Prelude (`stdlib::sdf::solid`):**
  - Centered (pass `q - c`): `sphere(p, r)`, `box_sdf(p, b)`, `round_box(p, b, r)`, `ellipsoid(p, r)`.
  - Segment/curve (pass `q, a, b, ...`): `capsule(p, a, b, r)`, `round_cone(p, a, b, r1, r2)`, `taper`, `bezier_taper`, `bezier_cone`.
  - Ops: `shell(d, half_t)` (wall `2 * half_t`), `plane_cut(p, o, n)` (ONLY inside `intersect`/`max`/`smax`), `smin(a, b, k)`, `smax`, `ssub`, `chamfer_union`, `chamfer_inter`, `chamfer_sub`.
- **Organic (`stdlib::sdf::{sculpt,creature}`):** `vesica_segment`, `uneven_capsule_3d`, `oval_cone`, `oval_bezier`, `feather_blade`, `collar_roll`, `brow_carve`, `sabs`, `tapered_ellipsoid`, `hood_shell`, `bony_limb`, `hunched_spine`, `rib_arch`.
- **Detail & gear (`stdlib::sdf::{shape_detail,gear_fit,sculpt_pull}`):** `dynamic_join`, `overlap_apron_join`, `flexion_joint_join`, `joint_crease_fold`, `plate_step_fold`, `sdf_curvature_masks`, `conformal_strap_sdf`, `conformal_armor_plate`, `sculpt_pull`.
- **Analytic ray hits (`stdlib::geometry::analytic`, prelude):** `ray_sphere`, `ray_capsule`, `ray_round_cone`, `ray_ground`, `hit_min`.

## Live Volumes, Sculpting & Mesh Baking
- **Live 128^3 `VolField` (`stdlib::field::{field,brushes}`):** `vol_build_live`, `vol_build_custom`, `vol_cast_shadow`, `vol_draw_custom_v2`, `brush_clay_buildup`, `brush_planar_chisel`, `brush_crease_spline`.
- **Sparse brick sculpt (`stdlib::sculpt::{brick_field,brushes}`):** `SculptStroke`, `sculpt_combine`, `sculpt_step_scale`, `apply_brush_stroke`.
- **Curves & baking (`stdlib::mesh::mesh`, `stdlib::geometry::mesh_bake`):** `MeshSweepRow`, `MeshSheetRow`, `BakeMeshSurfaceNets` (GPU Surface Nets SDF->mesh).

## Lipschitz Soundness & L1 Spatial Verification
- Loft derives per-kind world AABB + Lipschitz `L` via interval arithmetic (target `derived L <= 4.0`).
- If `L > 4.0`, `loft check --json` reports `l0_static.diagnostics` with offending sub-expressions and source spans:
  - Replace manual trig rotations with `rot_x`/`rot_y`/`rot_z` map stages.
  - Replace non-uniform scale or steep `pow`/`exp`/`fract` in `trace` with `ellipsoid` or move relief to `material`.
  - Keep `visible(q, d)`, `trace(q)`, and shadow casters aligned.
- `loft check --json` / `loft inspect --json` `l1_spatial` flags: `almost_touch` (0.5-5 mm), `interpenetrating` (overlap), `occluded_origin` (origin/eye inside AABB), `almost_coaxial` (1-10 mm off-axis), `near_clip_risk` (`min_eye_dist_m < near_m * 1.5`), and `clipped_edges` at `t = 0`.
