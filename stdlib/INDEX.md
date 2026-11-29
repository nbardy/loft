# Loft `stdlib/` Index (Progressive-Disclosure Map)

> **166 files · ~16.9k LOC.** Read this map (~1k tokens) to locate the exact module and public symbols before opening any file.
> **Auto-loaded prelude ([core.loft](core.loft)):** `TAU`, `Sun`, `Sky`, `cull_indirect`, `tile_classify`, `tonemap`, `tonemap_aces`, plus bare exports from `sdf::solid`, `noise::value`, `materials::bsdf`, `geometry::{analytic,layout}`, `frames::transport`, `motion::solve`, `integrators::direct`, `styles::woodblock`, `lighting::emitters`, `sky::environment`, `post::display::{paper_grain}`. Everything else is opt-in via `use stdlib::<dir>::<mod>`.

---

## Tier 1 — Core Authoring APIs

### SDFs & Live Sculpt / Volume Middle Reps
| Module | Purpose & Key Public Exports |
| --- | --- |
| [sdf/solid.loft](sdf/solid.loft) | Core exact/smooth SDF primitives & ops: `sphere`, `capsule`, `box_sdf`, `round_box`, `round_cone`, `ellipsoid`, `taper`, `shell`, `plane_cut`, `bezier_taper`, `bezier_cone`, `smin`, `smax`, `ssub` |
| [sdf/sculpt.loft](sdf/sculpt.loft) | Organic/character SDF shapes: `vesica_segment`, `uneven_capsule_3d`, `oval_cone`, `oval_bezier`, `feather_blade`, `collar_roll`, `brow_carve`, `sabs`, `tapered_ellipsoid`, `hood_shell`, `braid_twist_offset` |
| [sdf/creature.loft](sdf/creature.loft) | Anatomical/cave SDF helpers: `bony_limb`, `hunched_spine`, `rib_arch`, `clawed_digit`, `stalagmite`, `cave_mushroom` |
| [sdf/marks.loft](sdf/marks.loft) | 2D mark SDFs: `isosceles_distance` |
| [field/field.loft](field/field.loft) | Live `VolField` 96³ residual SDF + Hessian `(H,K,d1)` + zero-preset cloth/hair + Bishop fibers + Pixar clump hair: `vol_build(_custom)`, `vol_cast_shadow`, `vol_draw_scene`, `vol_draw_custom`, `vol_cloth_{sim,draw,custom_*,layer2_*}`, `vol_hair_*`, `pixar_hair_{sim,shadow,draw}`, `vol_fiber_compare` (+ `vol_*.wgsl`, `pixar_hair_*.wgsl`) |
| [field/brushes.loft](field/brushes.loft) | Composable pure-`.loft` VolField sculpt brushes: `voronoi_3d`, `brush_sym_x`, `brush_planar_chisel`, `brush_crease_spline`, `brush_clay_buildup`, `brush_inflate_pinch`, `brush_voronoi_fracture`, `brush_flute_ribs`, `brush_scar_gouge`, `brush_fold_drape` |
| [field/materials.loft](field/materials.loft) | UV-free Hessian & U(1) 2/4-RoSy surface shaders: `gauge_rosy_weave`, `mat_sculpted_skin`, `mat_carved_marble_bronze`, `mat_woven_velvet_4rosy`, `mat_chiseled_basalt` |
| [sculpt/brick_field.loft](sculpt/brick_field.loft) | Sparse 8³ brick residuals + trilinear Lipschitz certification: `BrickHeaderRow`, `SculptVoxelRow`, `sculpt_combine`, `sculpt_step_scale`, `SculptStroke` (+ `brush_apply.wgsl`, `lipschitz_cert.wgsl`) |
| [sculpt/brushes.loft](sculpt/brushes.loft) | Replayable brush operators & stamp constants: `BrushStrokeRow`, `BrushStrokeUniform`, `brush_add/subtract/crease/flatten/inflate`, `apply_brush_stroke` |

### Materials, BSDFs & Procedural Noise
| Module | Purpose & Key Public Exports |
| --- | --- |
| [materials/bsdf.loft](materials/bsdf.loft) | Energy-conserving Kulla-Conty GGX & layered lobes: `lambert`, `ggx`, `coat`, `film`, `sss`, `emit_lobe`, `sheen`, `ggx_bump`, `coat_bump`, `sheen_bump`, `velvet_bump`, `fabric_bsdf` |
| [materials/automotive.loft](materials/automotive.loft) | Automotive/road BSDF presets: `clearcoat_metallic`, `fresnel_glass_tint`, `heated_brake_rotor`, `wet_asphalt_finish`, `tire_rubber` |
| [materials/chitin.loft](materials/chitin.loft) | Crustacean/carapace material helpers: `granules`, `carapace`, `limb_albedo`, `limb_tilt`, `limb` |
| [noise/value.loft](noise/value.loft) | Fast 2D/3D value noise & FBM: `hash3`, `vnoise`, `fbm2`, `noise2`, `fractal2`, `fractal3` |
| [noise/cellular.loft](noise/cellular.loft) | Voronoi / Worley cellular noise: `cellular2`, `facet_site` |
| [noise/pattern.loft](noise/pattern.loft) | Domain-warped 3D bump & fabric tilts: `tangent_tilt`, `warp3`, `warped_fbm`, `cloth_bump`, `feather_bump`, `stone_bump`, `hammered_bump`, `asphalt_bump`, `turf_bump`, `uv_weave_bump`, `medieval_wool_bump` |

### Lighting, Sky, Integrators & Post
| Module | Purpose & Key Public Exports |
| --- | --- |
| [lighting/lookdev.loft](lighting/lookdev.loft) | IQ living look-dev lighting & eye/grade helpers: `warm_skin_ao`, `terminator_sss`, `grazing_fuzz`, `corneal_iris`, `lookdev_shade`, `lookdev_grade` |
| [lighting/pixar_eye.loft](lighting/pixar_eye.loft) | Real-time 2-layer refracted parallax cornea eye BSDF (limbal ring, radial collarette, caustic glow, upper-lid shadow, caruncle, wet coat): `pixar_eye_bsdf` |
| [lighting/ibl.loft](lighting/ibl.loft) | Zero-texture analytical IBL & micro-shadowing: `ibl_hemisphere_diffuse`, `ibl_fresnel_rough`, `ibl_specular_brdf`, `ibl_prefiltered_env`, `micro_shadow`, `cloth_translucency` |
| [lighting/atmosphere.loft](lighting/atmosphere.loft) | Analytic height mist & light halos: `height_mist`, `apply_height_mist`, `point_light_halo` |
| [lighting/csm.loft](lighting/csm.loft) | Cascaded shadow projection & rotated Vogel PCF: `CsmCascadeRow`, `vogel_disk_offset`, `interleaved_gradient_noise`, `cascade_blend_weight`, `csm_snap_texel_xy`, `csm_receiver_normal_bias` |
| [lighting/emitters.loft](lighting/emitters.loft) | Stock light types & defaults: `DEFAULT_SUN_COLOR`, `PointLamp` |
| [lighting/world.loft](lighting/world.loft) | Ray/world/media structs for path & tiled world queries: `World`, `RngKey`, `Ray`, `Hit`, `Scatter`, `Lit`, `Sigma`, `Vol`, `FieldMedium` |
| [sky/environment.loft](sky/environment.loft) | Procedural sky dome: `DEFAULT_ZENITH`, `DEFAULT_HORIZON`, `sky_dome`, `sky_patch`, `sky_color` |
| [integrators/direct.loft](integrators/direct.loft) | Stock direct-light shading callbacks: `sun_sky`, `sun_sky_deep`, `sun_sky_ibl` |
| [integrators/restir.loft](integrators/restir.loft) | ReSTIR reservoir combinators: `reservoir_add`, `reservoir_reuse`, `reservoir_scale` |
| [post/bloom.loft](post/bloom.loft) | HDR dual-ring bloom + ACES + grade + vignette drop-in for `tonemap_aces`: `bloom_present` (+ `bloom.wgsl`) |
| [post/display.loft](post/display.loft) | Display transforms & grain: `paper_grain`, `agx_display` |

### Physics, Geometry, Frames, Foliage & Culling
| Module | Purpose & Key Public Exports |
| --- | --- |
| [physics/xpbd.loft](physics/xpbd.loft) | Generic XPBD/FTL constraint & collider math: `xpbd_{capsule,ellipsoid,torus}_{sdf,hit}`, `xpbd_push_out`, `xpbd_friction_prev`, `xpbd_distance_delta(_asym)`, `xpbd_lra_tether`, `xpbd_ftl_step`, `xpbd_curl_wind`, `xpbd_catmull_rom` |
| [physics/cloth.loft](physics/cloth.loft) | Shared-mem XPBD cloth schedules (`cloth_drape`, `cloth_cast_shadow`, `cloth_draw_scene`, `draw_cloth`, `present_cloth`) + `cloth_*.wgsl` *(note: contains Heron preset)* |
| [physics/hair.loft](physics/hair.loft) | 96×16 FTL/XPBD guide-strand hair (`hair_sim`, `hair_cast_shadow`, `hair_draw_scene`) + `hair_*.wgsl` *(note: GroomBust preset)* |
| [physics/fur.loft](physics/fur.loft) | 256×12 FTL/XPBD guide-tuft fur (`fur_sim`, `fur_cast_shadow`, `fur_draw_scene`) + `fur_*.wgsl` *(note: CaveGolem preset)* |
| [physics/particle_*.wgsl](physics/) | Raw WGSL compute kernels for FLIP fluid (`particle_flip.wgsl`), radix sort (`particle_sort.wgsl`), splash (`particle_splash.wgsl`) |
| [geometry/analytic.loft](geometry/analytic.loft) | Exact ray intersections: `ray_sphere`, `ray_capsule`, `ray_round_cone`, `ray_ground`, `ray_capsule_chain`, `capsule_chain`, `hit_min` |
| [geometry/mesh_bake.loft](geometry/mesh_bake.loft) | GPU Surface Nets SDF-to-mesh extraction: `MeshVertexRow`, `MeshTriRow`, `BakeUniformRow`, `BakeMeshSurfaceNets` (+ `surface_nets.wgsl`) |
| [geometry/impostor.loft](geometry/impostor.loft) | 8×8 octahedral impostor atlas bake & sampling: `oct_hemi_encode/decode`, `ImpostorInstanceRow`, `BakeImpostorAtlas` (+ `impostor_bake.wgsl`) |
| [geometry/mesh.loft](geometry/mesh.loft) | Mesh asset type & drawable kind: `MeshAsset`, `Mesh` |
| [geometry/layout.loft](geometry/layout.loft) | Stage-0 placement helpers: `grid_spot`, `palette` |
| [geometry/drape.loft](geometry/drape.loft) | Parametric catenary hood/cloak/capelet `surface(u,v)` patches: `draped_{hood,cloak,capelet}_point`, `drape_fold_ao` |
| [geometry/{eyes,growth,shell,sampled_sweep}.loft](geometry/) | Specialized build/curve helpers: `stalk_eye`, `lid_point`, `growth_shoot`, `coil_frame`, `sweep_span` |
| [frames/transport.loft](frames/transport.loft) | Double-reflection rotation-minimizing (Bishop) frame transport: `frame`, `transport` |
| [math/sampling.loft](math/sampling.loft) | Monte Carlo sampling: `sample_key`, `cosine_sample` |
| [foliage/trees.loft](foliage/trees.loft) | Procedural branching trees & leaf BSDF: `FoliageInstanceRow`, `tapered_trunk`, `tree_branches`, `foliage_crown`, `tree_sdf`, `foliage_leaf`, `tree_bark` |
| [shapes/{primitives,crab}.loft](shapes/) | Stock drawable kinds (`Capsule`, `GlossBead`) and `crab_outline` silhouette |
| [cull/cull.loft](cull/cull.loft) | GPU frustum/LOD + Hi-Z culling tables & kernels: `CullTables`, `cull_tables` (+ `frustum_lod.wgsl`, `hiz.wgsl`) |

---

## Tier 2 — Reference Engines, Styles, Motion & Legacy Shims
*Read only when forking a full render schedule, writing stylized shading, or building articulated walkers.*

| Directory | Contents & Key Exports |
| --- | --- |
| [engines/](engines/) | **Render schedules:** `realtime.loft` (`Realtime`), `woodblock.loft` (`Woodblock`/`woodblock`), `reference.loft` (`Reference`), `spectral_caustic.loft` (`SpectralCaustic`), `raster_pbr.loft` (`RasterPbr`, `RasterPbrRt`, `RasterPbrInstanced`). **Gate scenes** (pinned by `engines/gates.json`): `capsules.loft`, `blobs.loft`, `hermit.loft`, `coral_shrine.loft`. **Compat shims:** `act.loft`, `roam.loft`, `realtime_matched.loft`. |
| [styles/](styles/) | Stylized shading callbacks: `woodblock.loft` (`woodblock_pigment`), `cel.loft` (`cel`), `watercolour.loft` (`watercolour`), `backlight.loft` (`backlight`). |
| [motion/](motion/) | Articulated kinematics & hexapod/octopod gait: `solve.loft` (`solve_2bone_ik`, `solve_s_neck_ik`, `step_spring_exact`, `capture_point_ff`), `springs.loft` (`spring_follow`, `squash_stretch`), `mood.loft`, `act.loft`, `roam.loft`, `body.loft` (`Walker`), `gait.loft`, `legs.loft` (`Trunk`/`Leg`), `audit.loft`. |
| [migration/](migration/) | Legacy Phase 5 observation harness only (`bead_observation.loft`, `trace_coverage.loft`). Do not use in new scenes. |

---

## Tier 0 — Compiler Internals (`DO NOT READ` unless editing `crates/loft-emit` or `RasterPbr`)
- **[core/](core/)** (37 `.wgsl`, 889 LOC): Compiler-embedded WGSL fragments (`include_str!` in `crates/loft-emit` & `crates/loft-native`) and `core.loft` stock pass templates (`cull`, `classify`, `present`). *10 stale/unreferenced templates are flagged for removal.*
- **[render/](render/)** (33 files, 2,630 LOC): 26 compiler-embedded raster/path/world WGSL templates (`include_str!` in `crates/loft-emit`), 6 `pbr_*.wgsl` shaders for `engines/raster_pbr.loft`, and `woodblock.loft` (`woodblock_passes`).

> **Architecture, Kernel Tiers & Forkability Audit:** see [docs/pipeline/META_ENGINE_AND_KERNELS.md](../docs/pipeline/META_ENGINE_AND_KERNELS.md).
