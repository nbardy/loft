# Loft Spec: Materials, BSDFs, Continuum & Anti-Aliasing

## Composable BSDF Lobes (`stdlib::materials::bsdf`, prelude)
- Stock lobes omit trailing `(n, v, l)` (the compiler supplies them):
  - `lambert(albedo)` · `ggx(albedo, rough, metal)` · `coat(weight, rough)` · `sheen(color, rough)` · `sss(color, wrap)` · `film(weight, ior, thickness_nm)` · `emit_lobe(rgb)`
  - Bump variants take `tilt: rgb` (`bump.xyz` from `stdlib::noise::pattern`): `ggx_bump`, `coat_bump`, `sheen_bump`, `velvet_bump`, `fabric_bsdf`.
- Combine lobes with `+`, `mix_bsdf(a, b, t)`, `select(false_b, true_b, cond)`, or `with_normal(n2, bsdf)` (e.g. `with_normal(n3(0, 1, 0.1)@World, ggx(...)) + coat(...)`); construct space-typed vectors with `p3`/`v3`/`d3`/`n3(...)@Space`.
- Custom lobes use `[pub] lobe name(..., n: rgb, v: rgb, l: rgb) { v4(brdf_cos, trans) }`.
- Avoid plastic/clay surfaces: give sky-facing surfaces roughness variation + normal micro-structure (or use `RasterPbr` / `openpbr`).

## SOTA BSDF Modules (`stdlib::materials`)
- **`stdlib::materials::openpbr`:** Extended OpenPBR Surface (`coat_normal`, `coat_darkening`, F82 `specular_color`, `opacity`, `subsurface_anisotropy`, `bent_normal`, `transmission_dispersion`). **WGSL rule:** always include `materials/dfg_lut.wgsl` alongside `materials/openpbr.wgsl`.
- **`stdlib::materials::hair_marschner`:** Fiber hair/fur (`R`, `TT`, `TRT` lobes, cuticle tilt, melanin).
- **`stdlib::materials::glint_ggx`:** Footprint-adaptive stochastic microfacet glints (granite mica, snow, metallic flakes).
- **`stdlib::materials::woven_cloth`:** Dual-axis warp/weft micro-cylinder cloth with LTC sheen.
- **`stdlib::materials::foliage`:** Thin-walled bifacial leaves (`LeafMaterial`, `LeafSurface`, `broadleaf_material`, `build_leaf_surface`, `eval_leaf_direct_light`, `eval_leaf_ibl`); draw with `cull: none`.
- **`stdlib::materials::automotive`:** `clearcoat_metallic`, `fresnel_glass_tint`, `heated_brake_rotor`, `wet_asphalt_finish`, `tire_rubber`.

## Continuum Materials & Procedural Micro-Relief (Image-Free)
- **`stdlib::materials::continuum`:** Multi-scale linear-moment pyramid (`ContinuumRow`, `ContinuumState`, `continuum_bank_tables`, `continuum_reduce_and_publish`, 3.33 MiB). Forkable specimens: `continuum_granite`, `continuum_bark`, `continuum_obsidian`.
- **Micro-relief normals (`stdlib::materials::surface_relief`):** `cracked_dermis_normal`, `fractured_rock_normal`, `hammered_metal_normal`.
- **Noise & bump (`stdlib::noise::{value,cellular,pattern}`):**
  - `value` (prelude): `hash3`, `vnoise`, `fbm2`, `noise2`, `fractal2`, `fractal3`.
  - `cellular`: `cellular2`, `facet_site`.
  - `pattern`: `tangent_tilt`, `warp3`, `warped_fbm`, `cloth_bump`, `feather_bump`, `stone_bump`, `hammered_bump`, `asphalt_bump`, `turf_bump`, `uv_weave_bump`.
- **Metric studios & atlas baking (`stdlib::textures`):**
  - `micro_studio(eval)` (96–1800 mm slab), `lighting_study(eval, preset, lib, optics)` (4-rig 3D calibration), `micro_atlas_baker::bake_micro_atlas` (10 slope-moment mips).

## Bandlimiting, AA & External Asset Import
- **Prevent moiré/shimmer:** Use `stdlib::textures::bandlimit_lod` and `stdlib::textures::micro_filter` (`strength = 0.0` bypass) on raymarched micro-detail, fences, and foliage; enable `tonemap_aces(..., aa: true)` for FXAA on raster edges.
- **Imported PBR packs (`stdlib::materials::pbr_pack`):** Mipmaps + Toksvig roughness + Heitz–Neyret stochastic untiling.
- **Importers (`tools/`):** `fetch_cc0_packs.py`, `import_pbr_pack.py`, `import_mtlx.py` (`stdlib::materials::mtlx_runtime`), `import_blend.py`, `import_shader.py`, `import_shadergraph.py`, `import_fal_patina.py`.
