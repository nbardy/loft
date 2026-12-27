# `stdlib_hacky_pack/` — Shared Zero-Binding, Zero-Landmark WGSL Style Library
Zero `@group`/`@binding`, zero entries, zero character landmarks, zero `fwidth`/`dpdx`/`dpdy`, `0 B` shmem, `100% det: true`.
Import from `round_4/<lane>/` via `//@import "../stdlib_hacky_pack/<path>" as <alias>`.

## 1. `styles/comic_spiderverse.wgsl` (`as sv`)
- `sv_wrap_face_signals(n, l, ao, wrap) -> SV_FaceSignals` (Orc/Elba/arbitrary-mesh fallback)
- `sv_shade_skin(p_obj, n_obj, n_w, v, l, ao, sig, hair_vis, hair_drop_zone, neck_zone, glabella_guard, dot_protect, jaw_suppress, nose_suppress, mm_per_px) -> SV_SurfaceOut`
- `sv_shade_surface(p, n, v, l, albedo, ao, k) -> SV_SurfaceOut`
- `sv_open_neck_hatch(base_col, p_obj, n_obj, jac, shade, neck_zone, neck_ao) -> vec3f` (open hatching, no turtleneck)
- `sv_rim_wedge(n, v, ao, jaw_suppress, nose_suppress, gain) -> vec3f` (chin-suppressed cyan/magenta wedges)
- `sv_shade_hair_lock(pos_w, cam_center, n_shade, n_guide, t_dir, view, l_key, ao, vis, uv_v, seed, group_id, px_du, mm_per_px) -> vec3f`
- `sv_shade_eye(rel, eye_r, side, axis, u, v, l, iris_top, iris_mid, iris_low) -> vec3f`
- `sv_brooklyn_backdrop(px, uv) -> vec3f` | `sv_finish_grade(rgb, px, uv) -> vec3f`

## 2. `styles/painterly_arcane.wgsl` (`as arc`)
- `arc_gouache_layer(uv_mm, stroke_len, stroke_wid, seed) -> vec4f` (Opus `1e-5` zero-black-speck fix)
- `arc_triplanar_gouache(p, n, scale_mm) -> vec4f` | `arc_sample_form_brush(p_obj, n_w, r_head, head_center, cyl_radius_mm, w_neck, w_brow, w_nose) -> ARC_BrushSample`
- `arc_shade_skin(skin_base, n_geom, n_paint, v, l, rear_dir, lit_core, terminator, nose_warm_bridge, ao, br, brush_w, neck_calm, rim_gate, mist_height) -> ARC_SurfaceOut`
- `arc_shade_surface(p, n, v, l, albedo, ao, k) -> ARC_SurfaceOut` (restored 15–35 px brushwork; Woman/Orc/Elba)
- `arc_shade_hair_lock(n_shade, n_guide, t_dir, view, l_key, l_rim, ao, trans, uv, seed, group_id, px_du) -> vec3f` (no gold comb marks)
- `arc_shade_eye(rel, eye_r, side, axis, u, v, l, lamp_dir, mist_dir, iris_tint, accent_tint) -> vec3f`
- `arc_piltover_backdrop(uv, yaw_sin, anim_t) -> vec3f` | `arc_filmic(c) -> vec3f`

## 3. `styles/sculpture_museum.wgsl` (`as sm`)
- `sm_sculpt_classical_eye(rel, eye_r, side) -> SM_EyeSculpt`
- `sm_shade_clay(s: SM_Surf, key_view) -> vec3f` | `sm_shade_bronze(s: SM_Surf, key_view) -> vec3f` (multi-cavity recess-only patina)
- `sm_gallery_backdrop(uv, is_bronze) -> vec3f` | `sm_museum_tonemap(rgb, uv, exposure) -> vec3f`

## 4. `post/ink_and_motion.wgsl` (`as im`)
- `im_clump_flute_aa(n, t, view, uv, seed, group_id, clump_w_mm, mm_per_px) -> IM_FluteAA` (+ `_dpdu`)
- `im_sobel_default_params() -> IM_SobelParams` | `im_sobel_init()` | `im_sobel_tap(...)` | `im_sobel_border_tap(...)`
- `sobel_ink_clean(st, edge_weight, inside_cov, n_c, l_key, p) -> f32`
- `im_joined_depth(z_raw, hair_tau, hair_fallback_z, tau_threshold) -> f32` | `im_sobel_ink_4tap_joined(...) -> f32` (no black hair halo)
- `im_silhouette_aa_edge(...) -> f32` | `im_chromatic_silhouette_split(...) -> vec3f`

## 5. `groom/clump_and_coil_shade.wgsl` (`as gc`)
- `gc_inflate_thin_ribbon_vs(...)` | `gc_ribbon_fallback_dir_px(...)` | `gc_tip_edge_alpha(uv_u, cov_fade)`
- `gc_clump_kk_broad(...) -> f32` (anti-comb) | `gc_strand_ink_weight(base_ink, alpha, raw_width_px, is_wisp) -> f32`
- `gc_shade_soft_brows_lashes(uv, n, l_key, is_lash, hair_tint, skin_warmth, cov_fade, boldness) -> GC_SoftBrowLash`
- `gc_shade_coil_beer_lambert(..., rig: GC_CoilRig) -> GC_CoilOut` | `gc_coil_cylinder_coverage(...) -> vec4f`
