# Loft v1.0 stdlib index

For shader balls, angle comparisons and parameter grids see [Visual studies](../docs/STUDIES.md). Run `loft docs` to find the matching skills.

Paths below are relative to `stdlib/`. Start with the [studio quickstart](../docs/LOFT_QUICKSTART.md) for a working scene and WebP plate, and [the Consumer & Meta-Engine Context Guide](../docs/LOFT_CONSUMER_CONTEXT.md) for shape-aware raymarched detail, 4D Continuum Materials, crowds, unified 3D audio, visual-reflection loops, and `crates/` navigation.
> **Auto-loaded prelude ([core.loft](core.loft)):** `TAU`, `Sun`, `Sky`, `cull_indirect`, `tile_classify`, `tonemap`, `tonemap_aces`, plus bare exports from `sdf::solid`, `noise::value`, `materials::bsdf`, `geometry::{analytic,layout}`, `frames::transport`, `motion::solve`, `integrators::direct`, `styles::woodblock`, `lighting::emitters`, `sky::environment`, `post::display::{paper_grain}`. Everything else is opt-in via `use stdlib::<dir>::<mod>`.

---

## Tier 1 — Core Authoring APIs

### SDFs, volumes and live sculpting
| Module | Purpose & Key Public Exports |
| --- | --- |
| [sdf/solid.loft](sdf/solid.loft) | Core exact/smooth & chamfer SDF primitives/ops: `sphere`, `capsule`, `box_sdf`, `round_box`, `round_cone`, `ellipsoid`, `taper`, `shell`, `plane_cut`, `bezier_taper`, `bezier_cone`, `smin`, `smax`, `ssub`, `chamfer_union`, `chamfer_inter`, `chamfer_sub` |
| [sdf/sculpt_pull.loft](sdf/sculpt_pull.loft) | `sculpt_pull` gives a compact signed displacement with smooth falloff. [Rhino fitting](../docs/pipeline/LOFT_TOOLS_GUIDE.md#fit-geometry-to-silhouettes) |
| [sdf/sculpt.loft](sdf/sculpt.loft) | Organic/character SDF shapes: `vesica_segment`, `uneven_capsule_3d`, `oval_cone`, `oval_bezier`, `feather_blade`, `collar_roll`, `brow_carve`, `sabs`, `tapered_ellipsoid`, `hood_shell`, `braid_twist_offset` |
| [sdf/creature.loft](sdf/creature.loft) | Anatomical/cave SDF helpers: `bony_limb`, `hunched_spine`, `rib_arch`, `clawed_digit`, `stalagmite`, `cave_mushroom` |
| [sdf/shape_detail.loft](sdf/shape_detail.loft) | Physics/shape-aware dynamic SDF joins (`dynamic_join`, `overlap_apron_join`, `flexion_joint_join`, `chisel_plane`, `gravity_drape_fold`, `strap_pinch_join`), raymarched creases/plates/nodules (`joint_crease_fold`, `plate_step_fold`, `dermal_tubercle_bump`), and surface masks (`sdf_curvature_masks`, `contact_seam_mask`, `ground_weather_masks`, `growth_flow_pattern`). [Smoke scene](../scenes/smoke_shape_detail.loft) |
| [sdf/soft_tissue.loft](sdf/soft_tissue.loft) | Gravity-settled soft tissue & blubber SDFs: `gravity_blubber_sag`, `hanging_dewlap_wattle`, `junction_blubber_folds`, `subcutaneous_weight_pocket` |
| [sdf/gear_fit.loft](sdf/gear_fit.loft) | Physics-conforming non-clipping gear & strap SDFs: `conformal_strap_sdf`, `catenary_bridged_strap`, `conformal_armor_plate`, `contact_load_mask`, `loaded_flesh_response` |
| [sdf/continuum_skin.loft](sdf/continuum_skin.loft) | Generic 4D volumetric deformation-gradient skin mechanics: `skin_deformation_strain` (exact 2×2 Cauchy–Green eigen-decomposition), `incompressible_skin_bulge`, `compression_buckle_relief`, `material_space_dermis_normal` |
| [sdf/marks.loft](sdf/marks.loft) | 2D mark SDFs: `isosceles_distance` |
| [field/field.loft](field/field.loft) | Live `VolField` sculpting, tricubic normals and Hessian `(H,K,d1)`. `vol_build_live`, `vol_build_custom`, `vol_cast_shadow`, `vol_draw_custom_v2`, `vol_hair_locks_shadow`, `vol_hair_locks_draw`. Includes cloth and simulated hair schedules. |
| [field/brushes.loft](field/brushes.loft) | Composable pure-`.loft` VolField sculpt brushes: `voronoi_3d`, `brush_sym_x`, `brush_planar_chisel`, `brush_crease_spline`, `brush_clay_buildup`, `brush_inflate_pinch`, `brush_voronoi_fracture`, `brush_flute_ribs`, `brush_scar_gouge`, `brush_fold_drape` |
| [field/materials.loft](field/materials.loft) | UV-free Hessian & U(1) 2/4-RoSy surface shaders: `gauge_rosy_weave`, `mat_sculpted_skin`, `mat_carved_marble_bronze`, `mat_woven_velvet_4rosy`, `mat_chiseled_basalt` |
| [sculpt/brick_field.loft](sculpt/brick_field.loft) | Sparse 8³ brick residuals + trilinear Lipschitz certification: `BrickHeaderRow`, `SculptVoxelRow`, `sculpt_combine`, `sculpt_step_scale`, `SculptStroke` (+ `brush_apply.wgsl`, `lipschitz_cert.wgsl`) |
| [sculpt/brushes.loft](sculpt/brushes.loft) | Replayable brush operators & stamp constants: `BrushStrokeRow`, `BrushStrokeUniform`, `brush_add/subtract/crease/flatten/inflate`, `apply_brush_stroke` |

`VolSculptOps` opcode 99 sets the symmetry pivot in `p0_rad.xyz` and plane normal in `p1_str.xyz`. See the quickstart for table packing, picking and replacement.

### Materials, BSDFs & Procedural Noise
| Module | Purpose & Key Public Exports |
| --- | --- |
| [materials/continuum.loft](materials/continuum.loft) | **Loft Continuum Materials core (`0 LOC` in `crates/`):** `ContinuumRow` (20 B), `ContinuumState`, `continuum_bank_tables`, `continuum_reduce_and_publish` (`2×256²` linear-moment pyramid = `3.33 MiB`, exact 2×2 f32 moment mips). Include [continuum.wgsl](materials/continuum.wgsl) + [continuum_reduce.wgsl](materials/continuum_reduce.wgsl). See [docs/STUDIES.md](../docs/STUDIES.md) for the full category catalog of forkable examples. |
| [materials/continuum_obsidian.loft](materials/continuum_obsidian.loft) | Multi-scale volcanic glass (`Tumbled/Fractured`, `Obsidian Veil`, `Chiseled Basalt–Obsidian`) with 3D fracture projection, Wallner arcs, and per-rock seeds. [WGSL](materials/continuum_obsidian.wgsl) |
| [materials/continuum_granite.loft](materials/continuum_granite.loft) | Multi-scale granite (`12 mm → 10 m` quarry joints, seepage aprons, interlocking minerals). Also see proven `96 mm` craft in [textures/granite_study.wgsl](textures/granite_study.wgsl). [WGSL](materials/continuum_granite.wgsl) |
| [materials/continuum_bark.loft](materials/continuum_bark.loft) | Directional cylindrical bark (`0/2π` seam closure, non-repeating macro furrows). Also see proven high-res cedar craft in [textures/bark_wood_study.wgsl](textures/bark_wood_study.wgsl). [WGSL](materials/continuum_bark.wgsl) |
| [materials/openpbr.loft](materials/openpbr.loft) | Extended OpenPBR BSDF (`openpbr.wgsl` — **always include `materials/dfg_lut.wgsl` alongside it**), plus [materials/woven_cloth.loft](materials/woven_cloth.loft) (LTC sheen), [materials/glint_ggx.loft](materials/glint_ggx.loft), and [materials/hair_marschner.loft](materials/hair_marschner.loft). |
| [materials/bsdf.loft](materials/bsdf.loft) | Energy-conserving Kulla-Conty GGX & layered lobes: `lambert`, `ggx`, `coat`, `film`, `sss`, `emit_lobe`, `sheen`, `ggx_bump`, `coat_bump`, `sheen_bump`, `velvet_bump`, `fabric_bsdf` |
| [materials/automotive.loft](materials/automotive.loft) | Automotive/road BSDF presets: `clearcoat_metallic`, `fresnel_glass_tint`, `heated_brake_rotor`, `wet_asphalt_finish`, `tire_rubber` |
| [materials/volume_carve.loft](materials/volume_carve.loft) | Intersect a centimetre-scale 3D moss or wood shell in metres and query local light visibility. The hit includes its world position, gradient normal, height and travel. [WGSL](materials/volume_carve.wgsl) |
| [materials/surface_eval.loft](materials/surface_eval.loft) | Prepare granite, cedar, bryophyte, duff or a thin sheet. Evaluate the reciprocal closure, sample its mixture, recover its PDF or project a two-hemisphere lighting cache. Include the [value field](noise/value3.wgsl), [volume](materials/volume_carve.wgsl), [layers](materials/layers.wgsl) and [surface evaluator](materials/surface_eval.wgsl) in custom WGSL passes. |
| [materials/botanical_maps.loft](materials/botanical_maps.loft) | Analytical pinna, moss and cedar charts. Each lookup returns pigment, the tangent-space normal of the differentiated height, roughness, relative thickness and cavity occlusion. [WGSL](materials/botanical_maps.wgsl) |
| [materials/water.loft](materials/water.loft) | Amber-tannin transmittance in metres, Fresnel at the free surface, obstacle wakes with derivative slopes and shear-weighted cellular riffle foam. Retain radiance and range in [octahedral reflection probes](render/stream_probes.wgsl) and resolve [parallax and refraction](render/stream_resolve.wgsl) on a river-coordinate chart. [WGSL](materials/water.wgsl) |
| [materials/layers.loft](materials/layers.loft) | Porous wetting, GGX films, Toksvig variance, finite Kubelka–Munk velvet, substrate weights and a bifacial thin slab. The [WGSL fragment](materials/layers.wgsl) provides direct lighting, both hemispheres of IBL and matched BSDF sampling for the wrapped diffuse and forward-scattering transmission lobes. |
| [ecology/surface_fields.loft](ecology/surface_fields.loft) | Four-neighbour film flux, pore storage, flood scour, diffusing logistic biomass and tannin stain. [GPU tile baker](ecology/surface_bake.wgsl) and [scene chart](../scenes/north_shore_showcase/bake_ecology.wgsl). |
| [materials/foliage.loft](materials/foliage.loft) | Thin-walled bifacial PBR callbacks and records. `LeafMaterial`, `LeafSurface`, `broadleaf_material`, `leaf_blade`, `build_leaf_surface`, `eval_leaf_direct_light`, `eval_leaf_ibl`, `multi_bounce_ao`. |
| [materials/foliage.wgsl](materials/foliage.wgsl) | WGSL implementations and path sampling. `sample_leaf_bsdf`, `leaf_bsdf_pdf`. Bind `color` and `shade` when including this fragment. [Lantern Test](../scenes/queue6_foliage_smoke.loft). |
| [materials/chitin.loft](materials/chitin.loft) | Crustacean/carapace material helpers: `granules`, `carapace`, `limb_albedo`, `limb_tilt`, `limb` |
| [materials/surface_relief.loft](materials/surface_relief.loft) | Calibrated tangent-projected procedural micro-normals: `cracked_dermis_normal` (3D Voronoi hide/leather/mud), `fractured_rock_normal` (cleaved volcanic basalt/slate), `hammered_metal_normal` (forged bronze/iron peen dimples). |
| [materials/anisotropic_dermis.loft](materials/anisotropic_dermis.loft) | Strain-warped 3D Voronoi scales & branching fold-crease micro-normals: `morph_dermis_eval`, `morph_dermis_normal`, `fold_crease_normal` |
| [materials/dermal_color.loft](materials/dermal_color.loft) | Multi-scale Worley/Voronoi hide mottling, per-scale tint & dark `F2-F1` crack mortar + warm vascular fold colorization: `voronoi_hide_mottle`, `fold_vascular_colorize`, `anatomical_hide_palette` |
| [noise/value.loft](noise/value.loft) | Fast 2D/3D value noise & FBM: `hash3`, `vnoise`, `fbm2`, `noise2`, `fractal2`, `fractal3` |
| [noise/cellular.loft](noise/cellular.loft) | Voronoi / Worley cellular noise: `cellular2`, `facet_site` |
| [noise/pattern.loft](noise/pattern.loft) | Domain-warped 3D bump & fabric tilts: `tangent_tilt`, `warp3`, `warped_fbm`, `cloth_bump`, `feather_bump`, `stone_bump`, `hammered_bump`, `asphalt_bump`, `turf_bump`, `uv_weave_bump`, `medieval_wool_bump` |

### Lighting, Sky, Integrators & Post
| Module | Purpose & Key Public Exports |
| --- | --- |
| [lighting/canopy_light_field.loft](lighting/canopy_light_field.loft) | Directional CIE sky, clumped gap transmission, two-stream canopy bounce and Henyey–Greenstein mist. |
| [lighting/gtao_gi.loft](lighting/gtao_gi.loft) | `gtao_gi` applies multi-horizon AO, bent-normal GI and a 3×3 bilateral resolve (optional `neighbor_weight`, default 1). `gtao_half_field` exposes half-resolution horizons for a composed 3×3 joint bilateral resolve. |
| [lighting/reciprocal_hrc.loft](lighting/reciprocal_hrc.loft) | **Reciprocal Holographic Radiance Cascades (R-HRC, 0 LOC in `crates/`):** constant-time $O(N^2 \log N)$ 2D/2.5D volumetric GI with exact Crofton measure, reverse-mode AD transpose down pass, 3-tap tent filter (removes binary spokes), Beer–Lambert media, and PSD-stable multi-bounce (`reciprocal_hrc_128`, `reciprocal_hrc_256`, `reciprocal_hrc_256_bounce`, `rhrc_bounce_256`). [WGSL](lighting/reciprocal_hrc.wgsl) · [Smoke scene](../scenes/smoke_reciprocal_hrc.loft) |
| [lighting/screen_space_rc.loft](lighting/screen_space_rc.loft) | **Screen-Space 2.5D Radiance Cascades (SSRC):** 4-cascade `K=4, l=4` half-res screen-space GI with depth-thickness anti-leak occlusion and bilateral merge; drop-in schedules for `Vis64` (`screen_space_rc_vis64`), `realtime_aaa` (`screen_space_rc_aaa`), and generic color+depth (`screen_space_rc_depth`). [WGSL](lighting/screen_space_rc.wgsl) |
| [lighting/split_radiance_cascades.loft](lighting/split_radiance_cascades.loft) | **3D Split Radiance Cascades (SRC, `arXiv:2607.20384`, 29.75 MiB):** sparse world-space GPU hashmap probes on visible surfaces (Chebyshev LODs), hierarchical R2 ray splitting, Eq. 7 top-down cascade merge, temporal accumulation + multibounce, and 6×6 octahedral probe irradiance (`split_radiance_cascades`). [WGSL](lighting/split_radiance_cascades.wgsl) |
| [lighting/local_lights.loft](lighting/local_lights.loft) | Shadowed points, spots and capsule lightbars. `LocalLightRow`, `local_lights_apply` (contact shadows), `local_lights_vol_apply` (also traces `VolField`). Upload `SceneLights` in world space. |
| [lighting/lookdev.loft](lighting/lookdev.loft) | IQ living look-dev lighting & eye/grade helpers: `warm_skin_ao`, `terminator_sss`, `grazing_fuzz`, `corneal_iris`, `lookdev_shade`, `lookdev_grade` |
| [lighting/pixar_eye.loft](lighting/pixar_eye.loft) | `pixar_eye_bsdf` shades a refractive cornea, iris and wet coat. |
| [lighting/ibl.loft](lighting/ibl.loft) | Zero-texture analytical IBL & micro-shadowing: `ibl_hemisphere_diffuse`, `ibl_fresnel_rough`, `ibl_specular_brdf`, `ibl_prefiltered_env`, `micro_shadow`, `cloth_translucency` |
| [lighting/atmosphere.loft](lighting/atmosphere.loft) | Analytic height mist & light halos: `height_mist`, `apply_height_mist`, `point_light_halo` |
| [lighting/csm.loft](lighting/csm.loft) | Cascaded shadow projection & rotated Vogel PCF: `CsmCascadeRow`, `vogel_disk_offset`, `interleaved_gradient_noise`, `cascade_blend_weight`, `csm_snap_texel_xy`, `csm_receiver_normal_bias` |
| [lighting/emitters.loft](lighting/emitters.loft) | Stock light types & defaults: `DEFAULT_SUN_COLOR`, `PointLamp` |
| [lighting/world.loft](lighting/world.loft) | Ray/world/media structs for path & tiled world queries: `World`, `RngKey`, `Ray`, `Hit`, `Scatter`, `Lit`, `Sigma`, `Vol`, `FieldMedium` |
| [lighting/chiaroscuro.loft](lighting/chiaroscuro.loft) | Orbital chiaroscuro lighting rig (`aaa-chiaroscuro` defaults): secondary-bounce earthshine clamp (`env_earthshine`, `env_earthshine_tinted`), bounce/cavity-gated studio cards (`card_bounce_gain`, `card_rim_gain`, `card_fill_gain`, `card_rim_width`, `drive_bounce_gain`), key/rim/earthshine balance (`key_sun_radius`, `key_sun_energy`, `chiaroscuro_balance`), and 3D shadow pockets (`architectural_pocket`, `practical_bar_size`, `practical_radiance`). [WGSL](lighting/chiaroscuro.wgsl) · [Smoke scene](../scenes/smoke_sky_chiaroscuro.loft) |
| [sky/environment.loft](sky/environment.loft) | Procedural sky dome: `DEFAULT_ZENITH`, `DEFAULT_HORIZON`, `sky_dome`, `sky_patch`, `sky_color` |
| [sky/night_sky.loft](sky/night_sky.loft) | Band-limited procedural night sky in `V=0` stars/sr: analytical sub-pixel Gaussian PSF stars (`point_star`), 14 Gaia/Tycho magnitude layers with zoom-invariant continuum hand-off, and fog-free `k^-2.7` lognormal Milky Way dust lanes (`Galaxy`, `milky_way`, `galaxy_preset`, `star_blackbody`, `dust_extinction`, `night_sky`). [WGSL](sky/night_sky.wgsl) · [Smoke scene](../scenes/smoke_sky_chiaroscuro.loft) |
| [sky/planet_clouds.loft](sky/planet_clouds.loft) | Grid-free orbital planet clouds, bent-lattice alpine snow/valleys, city-light settlement webs, and moonlit night-side limb with green O(1S) 557.7 nm / red O(1D) 630 nm airglow (`Weather`, `Clouds`, `PlanetRelief`, `LimbAtmosphere`, `earth_weather`, `limb_day_air`, `limb_moonlit_air`, `cloud_cover`, `clouds_over`, `planet_alpine`, `planet_city_lights`, `planet_limb_airglow`). [WGSL](sky/planet_clouds.wgsl) · [Smoke scene](../scenes/smoke_sky_chiaroscuro.loft) |
| [integrators/direct.loft](integrators/direct.loft) | Stock direct-light shading callbacks: `sun_sky`, `sun_sky_deep`, `sun_sky_ibl` |
| [integrators/restir.loft](integrators/restir.loft) | ReSTIR reservoir combinators: `reservoir_add`, `reservoir_reuse`, `reservoir_scale` |
| [post/bloom.loft](post/bloom.loft) | HDR dual-ring bloom + ACES + grade + vignette drop-in for `tonemap_aces`: `bloom_present` (+ `bloom.wgsl`) |
| [post/display.loft](post/display.loft) | Display transforms & grain: `paper_grain`, `agx_display` |

### Physics, Geometry, Frames, Foliage & Culling
| Module | Purpose & Key Public Exports |
| --- | --- |
| [physics/xpbd.loft](physics/xpbd.loft) | Generic XPBD/FTL constraint & collider math: `xpbd_{capsule,ellipsoid,torus}_{sdf,hit}`, `xpbd_push_out`, `xpbd_friction_prev`, `xpbd_distance_delta(_asym)`, `xpbd_lra_tether`, `xpbd_ftl_step`, `xpbd_curl_wind`, `xpbd_catmull_rom` |
| [physics/cloth.loft](physics/cloth.loft) | Shared-mem XPBD cloth schedules (`cloth_drape`, `cloth_cast_shadow`, `cloth_draw_scene`, `draw_cloth`, `present_cloth`) + `cloth_*.wgsl` |
| [physics/hair.loft](physics/hair.loft) | 96×16 FTL/XPBD guide-strand hair (`hair_sim`, `hair_cast_shadow`, `hair_draw_scene`) + `hair_*.wgsl` |
| [physics/fur.loft](physics/fur.loft) | 256×12 FTL/XPBD guide-tuft fur (`fur_sim`, `fur_cast_shadow`, `fur_draw_scene`) + `fur_*.wgsl` |
| [physics/particle_*.wgsl](physics/) | Raw WGSL compute kernels for FLIP fluid (`particle_flip.wgsl`), radix sort (`particle_sort.wgsl`), splash (`particle_splash.wgsl`) |
| [geometry/revolve.loft](geometry/revolve.loft) | Rotate quadratic profiles with `revolve_z` and place fittings on a `pitch_circle`. [Field camera](../scenes/palace_camera/) |
| [geometry/arch.loft](geometry/arch.loft) | `arch_point` samples an elliptical rib. `arch_crossing` locates the joint of two diagonal braces. [Glasshouse](../scenes/palace_arcade/) |
| [geometry/analytic.loft](geometry/analytic.loft) | Exact ray intersections: `ray_sphere`, `ray_capsule`, `ray_round_cone`, `ray_ground`, `ray_capsule_chain`, `capsule_chain`, `hit_min` |
| [mesh/mesh.loft](mesh/mesh.loft) | `MeshSweepRow` and `MeshSheetRow` drive Bézier tubes and drapery. `mesh_sweeps_shadow`, `mesh_sweeps_draw`, `mesh_sheets_shadow`, `mesh_sheets_draw`. |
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
| [crowd/combat_sim.loft](crowd/combat_sim.loft) | 100,000 soldiers as a pure function of time, so any frame can be scrubbed: uniform-grid melee with duel states and sparks, blast and breach surge, blur-aware screen-height tiers, analytic capsule-rig figures and ballistic masonry. `crowd_sim`, `crowd_draw`, `crowd_fx`, `AgentRow`, `SparkRow`, `WallChunkRow`, `CrowdHdr`, `CrowdDepth`. The scene supplies one WGSL fragment (clock, camera, muster, terrain, light). [Stormwall](../scenes/stormwall/main.loft) |
| [crowd/mesh_crowd.loft](crowd/mesh_crowd.loft) | Rasterized tiers for a `crowd_sim` army: near and mid soldiers as triangles generated from the rig, far soldiers as quads over an 8x8 hemi-octahedral atlas baked from the same rig on the first frame. No fragment writes depth. `mesh_crowd_near`, `mesh_crowd_far`. A unit archetype is one WGSL fragment: [contract](crowd/crowd_rig.wgsl), [stock pair](crowd/rig_soldiers.wgsl). [Smoke scene](../scenes/smoke_mesh_crowd.loft) |
| [crowd/clash_physics.loft](crowd/clash_physics.loft) | A stateful melee over chosen `crowd_sim` soldiers: bodies that shove and pass blows through the ranks, blades that meet as segments and recoil, guard breaks, wounds, the fallen who stay down, sparks. `clash_physics`. Also `crowd_pressure` in `combat_sim.loft`, a persistent pressure field that spreads a crush. State persists between frames: capture with [serve_preroll.py](../tools/loft-verify/serve_preroll.py). [Smoke scene](../scenes/smoke_clash_physics.loft) · [every module in one schedule](../scenes/smoke_crowd_all.loft) · [CPU twin](../tools/loft-verify/clash_twin.py) |
| [physics/ragdoll.loft](physics/ragdoll.loft) | A 12-node XPBD ragdoll on `xpbd.loft`: 11 bones (one a sword), 13 joint ranges, ground and capsule colliders with friction, blades that knock bodies down, plus additive `RagdollContacts` capture for audio. `ragdoll_sim`, `ragdoll_draw`, `ragdoll_bend_range`, `ragdoll_blade_impulse`, `RagdollContactRow`. [Smoke scene](../scenes/smoke_ragdoll.loft) · [CPU twin](../tools/loft-verify/ragdoll_twin.py) |
| [audio/bus.loft](audio/bus.loft) | Deterministic Motion-to-Audio Event Bus & CameraTrack ABI (`0 LOC` in `crates/`): `AudioEvent` (64 B), `CameraTrackRow` (80 B, LH/RH screen-right + `CAM_FLAG_CUT`), `AudioBusWord` (20-word `AudioBusMeta`), `AudioFieldSectorRow` (16 world-compass polar wedges), `audio_bus_tables`, `audio_bus_begin`, `audio_bus_commit` (single-workgroup `@workgroup_size(256)` 64-bit bitonic sort over `STAGE_CAP=1024`), `audio_camera_from_crowd`. [ABI WGSL](audio/bus_rows.wgsl) · [Commit WGSL](audio/bus_commit.wgsl) |
| [audio/crowd_bus.loft](audio/crowd_bus.loft) | Crowd, stateful melee clash, and XPBD ragdoll audio emitters: `crowd_audio_emit` (16 listener-centered polar sectors via commutative fixed-point `atomicAdd` + large debris `h.z >= 0.80` + breach blast wave), `clash_audio_emit` (`<= 45 m` discrete clashes/blows + distant sector fold), `ragdoll_audio_emit` (`<= 20` sub-step bone/blade impacts). [WGSL](audio/crowd_bus.wgsl) |
| [audio/spatial/propagation.loft](audio/spatial/propagation.loft) | `arrival_path(relative_m, obstruction, reference_m)` gives ear delays, pressure gain and bandwidth. [Loft example](../scenes/smoke_audio_arrival.loft) · [48 kHz PCM and Web Audio](audio/spatial/propagation.js) · [Moving sources](../scenes/orbital_burn/sound.md) |
| [audio/modal.loft](audio/modal.loft) | Sound from the scene's own bodies and cavities: one bank holds every resonance, struck, pushed and heard at places. `push_and_heard(places)` declares `Push` and `Heard`; `ring(modes, places, place, mode, shape, hear)` steps the bank once per sample for the tick and takes `AUDIO_KIND_IMPACT` rows of `AudioEvents` as strikes. Formulas: `shell_hz`, `shell_shape`, `plate_hz`, `cavity_hz`, `helmholtz_hz`, `sound_speed`, `t60_of_q`, `resonant_gain`, `hiss_gain`, `radiation`, `hash2`, `hash3`, `first_draw`. [WGSL](audio/modal.wgsl) · [Noise for source passes](audio/noise.wgsl) · [Design](../design_docs/audio_engine_rework.md) · [The film's vessel](../scenes/serenity_studies/sound/engine/vessel.loft) |
| [audio/spatial/listen.loft](audio/spatial/listen.loft) | `listen(places, place, mic, gate?)` carries what is heard at each place to the camera in `CameraTrack`: through air with delay, Doppler, spreading, obstruction, optional per-place acoustic door `gate` (gain + low-pass cutoff by listener position), and head shadow, or through the structure. Writes `AudioOutBlock` for `loft-tools dump --stream`. `open_air` is the default microphone. [WGSL](audio/spatial/listen.wgsl) |
| [audio/signal.loft](audio/signal.loft) | Frame-locked GPU audio control sampler (`AudioSignal`: `rumble_signal`, `roar_peak_signal`, `impact_shock`, `hf_crackle`): `sample_audio_track(rows, hz, clock)` (linear interpolation into `CurrentAudio[0]` + temporal derivative in `CurrentAudio[1]`) and backward-compatible `sample_audio(192, 24)`. [WGSL](audio/signal.wgsl) |
| [geometry/prim_mesh.wgsl](geometry/prim_mesh.wgsl) | Capsule, sphere and slab triangle meshes generated from the vertex index, for `draw()` passes that have no vertex buffer: `prim_vertex`, `prim_capsule_vertex`, `prim_slab_vertex`. |

---

## Engines, styles and motion

| Directory | Contents & Key Exports |
| --- | --- |
| [render/field_study.loft](render/field_study.loft) | Inspect a distance field in clay, base color, shaded normal, roughness and beauty with `field_study`. Use `field_cinema` for a scene world, exposure, roll, key and rim visibility, and a reflected hit. Both write linear `ColorHdr`. [Three scenes and usage notes](../design_docs/screen_studies/CINEMA.md). |
| [render/bloom_kawase.loft](render/bloom_kawase.loft) | `bloom_kawase` presents the studio image. `film_present(scatter, raw)` pairs the same bloom levels with AgX and an optional callback that bypasses the look for inspection channels. |
| [engines/studio_pathtrace_4k.loft](engines/studio_pathtrace_4k.loft) | Progressive linear HDR exposure for up to 8,294,400 pixels. Accumulate radiance, reflectance, normal, depth and the luminance second moment. Three variance-guided À-Trous passes filter the demodulated film. Supply a GPU transport schedule and display callback. [North Shore](../scenes/north_shore_showcase/main_4k.loft) traces the same procedural patches as the game camera. |
| [engines/studio_ray.loft](engines/studio_ray.loft) | `studio_vol_fog` integrates heterogeneous fog around a clear pocket. `studio_lut_present` presents it with the Storm Amber 3D LUT and FXAA. |
| [engines/studio_lookdev.loft](engines/studio_lookdev.loft) | `studio_lookdev` composes live sculpting, meshes, hair, GTAO, local lights and bloom. |
| [engines/](engines/) | **Render schedules:** `realtime.loft` (`Realtime`), `woodblock.loft` (`Woodblock`/`woodblock`), `reference.loft` (`Reference`), `spectral_caustic.loft` (`SpectralCaustic`), `raster_pbr.loft` (`RasterPbr`, `RasterPbrRt`, `RasterPbrInstanced`). |
| [styles/](styles/) | Stylized shading callbacks: `woodblock.loft` (`woodblock_pigment`), `cel.loft` (`cel`), `watercolour.loft` (`watercolour`), `backlight.loft` (`backlight`). |
| [motion/](motion/) | Articulated kinematics & hexapod/octopod gait: `solve.loft` (`solve_2bone_ik`, `solve_s_neck_ik`, `step_spring_exact`, `capture_point_ff`), `springs.loft` (`spring_follow`, `squash_stretch`), `mood.loft`, `act.loft`, `roam.loft`, `body.loft` (`Walker`), `gait.loft`, `legs.loft` (`Trunk`/`Leg`), `audit.loft`. |
| [motion/lie.loft](motion/lie.loft) | Rigid rotations and poses. `q_exp`, `q_log`, `q_slerp`, `DualQuat`, `dq_transform_point`, `se3_exp_translation`. |
| [motion/bundle.loft](motion/bundle.loft) | Body motion from shape and momentum. `locked_inertia_2d`, `shape_momentum`, `connection_body_twist`, `geometric_phase_step`. |
| [motion/dcm.loft](motion/dcm.loft) | Divergent component of motion and two-step foot placement. `dcm_point`, `dcm_state_step`, `dcm_foot_target`. |
| [motion/dcm_walker.loft](motion/dcm_walker.loft) | Walker reversal braking and landing placement. `brake_velocity`, `capture_landing`. |
| [motion/cosserat.loft](motion/cosserat.loft) | Bending and twisting rods. `cosserat_darboux`, `cosserat_relax`, `cosserat_step_frame`, `cosserat_edge`. |
| [motion/skin.loft](motion/skin.loft) | Dual-quaternion pullback and two-bone skinning. `dq_inv_apply`, `dq_skin2_point`, `dq_skin2_normal`, `dq_capsule_weight`. |
| [motion/pipeline.loft](motion/pipeline.loft) | Composed foot, body and style controls. `motion_foot_plan`, `motion_body_twist`, `motion_accent`, `motion_swing_lift`. |
| [migration/](migration/) | Legacy Phase 5 observation harness only (`bead_observation.loft`, `trace_coverage.loft`). Do not use in new scenes. |

---

## Kernel sources

- [core/](core/) contains the WGSL fragments used by the stock passes in [core.loft](core.loft).
- [render/](render/) contains raster, path, studio and PBR shaders used by the engine schedules.

## v1.0 Meta-Engine & Procedural Expansion (`v1.0.0-rc3`)
- `stdlib/materials/openpbr` + `dfg_lut` + `volume_carve` + `surface_eval` + `water` + `botanical_maps` + `layers` — OpenPBR Surface (EON diffuse, Kulla–Conty multiscatter GGX, Zeltner/Charlie sheen, anisotropic GGX, thin-film, Burley SSS), load-time DFG LUT, 3D shell Voronoi volume carving, refractive tannin water.
- `stdlib/ref/{filament_brdf,openpbr_mx,xegtao_ref,pbrt_v4_ref}` — Direct pinned upstream Apache 2.0 / MIT shader ports (`google/filament`, `MaterialX`, `Intel XeGTAO`, `PBRT-v4`).
- `stdlib/noise/{grad_deriv,domain_warp,curl_flow,ridged_spectra,voronoi_craft,tile_untile}` — IQ analytical-derivative `noised` & slope-damped erosion, coupled 2-stage domain warp, Bridson curl + Vlachos dual-phase flow, Musgrave ridged multifractal + Nyquist micro-grit, constant-width Voronoi edges, Heitz–Neyret histogram-preserving untiling.
- `stdlib/textures/{gabor,erosion,microflake,histogram_blend,atlas_baker,asphalt_puddles,grass_blade}` — Stage-0 multi-pass pure-math PBR atlas bakers.
- [botany/trunk_relief.loft](botany/trunk_relief.loft) provides cedar flutes, branched fissures and deciduous knot swells as radial displacement in metres with a matching cavity mask. [WGSL](botany/trunk_relief.wgsl)
- [botany/forest_litter.loft](botany/forest_litter.loft) provides rooted moss tufts, fallen twigs and needles, sorrel leaflets, peeling bark and shed cedar fans. [WGSL](botany/forest_litter.wgsl)
- `stdlib/botany/{colonization,pipe_model,branch_weld,frond_cards,micro_sprigs,understory_shrubs}` — Palubicki Space Colonization, Da Vinci Pipe Model + buttress roots, smooth branch-collar welding, curved fronds, 3D micro-sprig moss & understory shrubs.
- `stdlib/render/{tlas_blas,bloom_kawase,svgf,atrous_split}` + `stdlib/lighting/{ibl_octa,xegtao,froxel_fog,vol_equiangular,canopy_light_field}` + `stdlib/sampling/pmj02` — Two-level 100k+ instance `TLAS+BLAS` BVH, Real-Time AAA (`realtime_aaa`) and Slow Cinema (`cinema_pathtrace`, `studio_pathtrace_4k`, `loft_apex_merged`) meta-engines.
- `stdlib/domains/{roads_asphalt,grass_meadow}` + `docs/META_ENGINE_ARCHITECTURE.md` + `docs/research/{PROCEDURAL_NOISE_AND_MICROTEXTURE_STUDY,AAA_REALISM_POSTMORTEM}.md`.

## v1.0 Micro-Texture Craft & Cycles-Parity Showcase (`v1.0.0-rc4`)
- `stdlib/textures/micro_craft` — Pure-math `0.08 mm/px` footprint-filtered micro-surfaces (`torn_volcanic_glass`, `wet_gneiss_granite`, `shredded_cedar_bark`) + `docs/research/MICROTEXTURE_CRAFT_STUDY.md`.
- `stdlib/textures/micro_filter` — Metric footprint filtering, analytic residual height jets, unresolved slope variance and normal reconstruction.
- `stdlib/textures/micro_atoms` — Physical-mm crystals, Gabor fibre packets, peening, shell fractures, optical-depth veins and sheltered deposits.
- `stdlib/materials/micro_surface` — Linear `MicroSurface` material contract and anisotropic OpenPBR adapter.
- `stdlib/textures/micro_materials` — Granite, nephrite and patinated bronze evaluators; `wave1_studio(selector)` links the family.
- `stdlib/textures/micro_materials_wave2` — Honed Carrara marble, folded Damascus steel, wet split slate and aged full-grain leather. Link with `wave2_studio(selector)`.
- `stdlib/textures/micro_atlas_baker` — `bake_micro_atlas(evaluate,library,pitch_m)` bakes four periodic PBR tiles with four-direction horizon visibility and ten slope-moment levels. Use `atlas_chart_map`, `atlas_box_map` and `atlas_relief_normal` in `textures/micro_atlas_baker.wgsl`. [3D recipe](../docs/TEXTURE_CRAFT_GUIDE.md#use-the-same-evaluator-on-a-3d-surface)
- `stdlib/engines/micro_studio` — `micro_studio(evaluate)` photographs a calibrated metric slab (96–1800 mm via optional `window` callback, optional `optics` OpenPBR hook, energy-conserving LTC sheen) with relief, horizon shadows and spatial subsurface transport.
- `stdlib/engines/lighting_study` — `lighting_study(evaluate,preset,library,optics)` photographs a 3D calibration sphere, beveled ridge, and tapered SSS wedge under 4 studio/natural lighting rigs (`light_rig=0..3`).
- `stdlib/engines/dual_tlas_engine` — Reusable `build_dual_tlas`, `realtime_tlas_pass`, and `cinema_tlas_pass` dual-mode GPU Morton TLAS/BLAS engine.
- `stdlib/botany/pnw_prototypes` — Reusable sword-fern, alder/maple shoot, cedar bough, open-air feather moss, forest-litter, and BLAS-bounds builders.
- `stdlib/textures/granite_study` — Multi-scale granite finishes (weathered coastal, chiselled Aji, split Sierra, flamed/honed) with `granite_studio(selector,window)`. [Craft study](../docs/research/GRANITE_CRAFT_STUDY.md)
- `stdlib/textures/moss_study` — Multi-scale bryophyte, crustose lichen & forest-floor humus finishes (feather moss, cushion moss, lichen-crusted boulder, wet forest litter). [Craft study](../docs/research/MOSS_CRAFT_STUDY.md)
- `stdlib/textures/bark_wood_study` — Multi-scale bark, burl & carved timber finishes (fluted redcedar bark, silvered driftwood stave, gnarled burl & roots, oiled ebony staff). [Craft study](../docs/research/BARK_WOOD_CRAFT_STUDY.md)
- `stdlib/textures/foliage_study` — Multi-scale living botanical leaf finishes (sword fern pinnae, alder/maple broadband, glossy camellia/ivy, mossy forest-golem leaf plates). [Craft study](../docs/research/FOLIAGE_CRAFT_STUDY.md)
- `stdlib/textures/plumage_study` — Multi-scale avian plumage & keratin finishes (iridescent contour feathers, fluffed plume down, barbed flight primaries, keratin beak & tarsus scutes). [Craft study](../docs/research/PLUMAGE_CRAFT_STUDY.md)
- `stdlib/textures/cloth_steel_study` — Multi-scale woven cloth, oiled hide & forged blade finishes (slubbed marsh linen, embroidered indigo silk, saddle-stitched hide straps, hammered crescent scythe steel). [Craft study](../docs/research/CLOTH_STEEL_CRAFT_STUDY.md)
- `stdlib/textures/fur_study` — Multi-scale shaggy fur & groom lock finishes (matted shaggy pelt, soft undercoat tuft, wet mud-tipped locks, sun-bleached backlit mane). [Craft study](../docs/research/FUR_CRAFT_STUDY.md)
- `stdlib/textures/pixar_stylized_study` — Multi-scale stylized Pixar character finishes (hand-sculpted clay stone, gouache-glazed ceramic wood, plush felt moss, glowing warm wax rune gem). [Craft study](../docs/research/PIXAR_STYLIZED_CRAFT_STUDY.md)
- `stdlib/botany/cambered_leaves` + `scenes/north_shore_v5/{main,main_4k}.loft` — Displaced granite/cedar geometry, 3D cambered/twisted leaves, volumetric blackbody flame, `15.25 ms` GPU p95 720p game mode & `8m44s` 128-spp Metal cinema master (`8.21×` faster than CPU Cycles).

## v1.0 SOTA Meta-Engine Bus & External Ecosystem Importers (`v1.0.0-rc22`)
- `stdlib/materials/openpbr` + `stdlib/materials/micro_surface` — Extended universal OpenPBR/MicroSurface hub with `coat_normal`, `coat_darkening`, F82 `specular_color`, `opacity` alpha cutout, `subsurface_anisotropy`, bifacial `back_color`, `thickness_mm`, `bent_normal`, and `transmission_dispersion`. [Smoke scene](../scenes/smoke_openpbr_sota.loft)
- `stdlib/materials/hair_marschner` — Chiang et al. (2016) / PBRT-v4 fiber hair & fur BSDF (`R`, `TT`, `TRT` lobes, cuticle tilt, melanin absorption). [SOTA BSDF guide](../docs/SOTA_BSDF_MODULES.md)
- `stdlib/materials/glint_ggx` — Deliot & Belcour (2023) footprint-adaptive stochastic microfacet glints for granite mica, snow, and metallic flakes. [SOTA BSDF guide](../docs/SOTA_BSDF_MODULES.md)
- `stdlib/materials/woven_cloth` — Dual-axis warp/weft micro-cylinder woven cloth BSDF with LTC sheen coupling. [SOTA BSDF guide](../docs/SOTA_BSDF_MODULES.md) · [Smoke scene](../scenes/smoke_sota_lobes.loft)
- `stdlib/materials/mtlx_runtime` + `tools/import_mtlx.py` — Native MaterialX (`.mtlx`) compiler for `open_pbr_surface`, `standard_surface`, `gltf_pbr`, and `UsdPreviewSurface` node graphs. [MaterialX import guide](../docs/MATERIALX_IMPORT.md) · [Smoke scene](../scenes/smoke_mtlx_imported.loft)
- `tools/import_shader.py` + `tools/import_shadergraph.py` — Naga-backed GLSL, Shadertoy (`mainImage`), and SPIR-V transpiler plus Unity `.shadergraph` JSON → `MicroSurface` compiler. [Shader import guide](../docs/SHADER_IMPORT.md) · [Smoke scene](../scenes/smoke_shader_imported.loft)
- `stdlib/materials/pbr_pack` + `tools/import_pbr_pack.py` + `tools/import_blend.py` — Mipmapped PBR texture pack sampler with Toksvig roughness filtering and Heitz–Neyret stochastic untiling, plus headless Blender `.blend` → `.mtlx` / Cycles PBR exporter. [PBR & Blender import guide](../docs/PBR_AND_BLENDER_IMPORT.md) · [Smoke scene](../scenes/smoke_pbr_pack.loft)
- `tools/fetch_cc0_packs.py` + `tools/import_fal_patina.py` — One-command CC0 fetcher for Poly Haven & AMD GPUOpen MaterialX packs ([CC0 guide](../docs/CC0_AAA_PACKS.md)) plus `fal.ai` PATINA text-to-PBR / photo-to-PBR importer ([PATINA guide](../docs/FAL_PATINA_IMPORT.md)).

### Analytical creature studies
- [engines/creature_continuum](engines/creature_continuum.loft) — use [creature_shadow.wgsl](engines/creature_shadow.wgsl) for the light view and pair the WGSL fragment `trace_creature` with `creature_present(exposure)` for ColorHdr, Vis64, DepthBuf and world-normal clay. See [portrait](../scenes/stormwall_armies_v10/portrait.loft) for bindings.
- [sdf/dermal_apron.wgsl](sdf/dermal_apron.wgsl) — `hangingHem`, `rolledApron` (finite lining and rounded return), `flexPad`, `coronaryFold`, `loadedDigit` (cuticle and load-bearing nail fields), `footprintBerm` (normalized height).
- [materials/dry_dermis.wgsl](materials/dry_dermis.wgsl) — `cells`, `mudCoverage`, `dermalResponse`, `keratinBands` and `dryLobe` for pixel-scale relief filtering.
- [motion/stride.wgsl](motion/stride.wgsl) — `stanceSwing` gives periodic foot travel, clearance and flexion with constant stance velocity. `stripStrain` returns directional compression and thickness gain from two inverse-map columns.
