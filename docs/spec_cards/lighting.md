# Loft Spec: Lighting, GI, Sky & Film Presentation

## Direct Lighting & Lookdev
- **Prelude (`stdlib::integrators::direct`):** `sun_sky(bsdf, n, v, sun, shadow, ao)`, `sun_sky_deep`, `sun_sky_ibl`.
- **Emitters (`stdlib::lighting::emitters`):** `DEFAULT_SUN_COLOR`, `PointLamp`.
- **Analytical IBL (`stdlib::lighting::ibl`):** `ibl_hemisphere_diffuse`, `ibl_fresnel_rough`, `ibl_specular_brdf`, `ibl_prefiltered_env`, `micro_shadow`, `cloth_translucency`.
- **Character lookdev (`stdlib::lighting::lookdev`):** `warm_skin_ao`, `terminator_sss`, `grazing_fuzz`, `corneal_iris`, `lookdev_shade`, `lookdev_grade`.
- **Orbital chiaroscuro (`stdlib::lighting::chiaroscuro`):** `env_earthshine`, `env_earthshine_tinted`, `card_bounce_gain`, `card_rim_gain`, `card_fill_gain`, `chiaroscuro_balance`, `architectural_pocket`.
- **Ray/media structs (`stdlib::lighting::world`):** `World`, `RngKey`, `Ray`, `Hit`, `Scatter`, `Lit`, `Sigma`, `Vol`, `FieldMedium`.

## Shadows & Local Lights
- **Shadow map:** `find_shadow_map(Casters, size: 1024u)` (64..8192 px; supports `on load` / `on dirty(Casters)`).
- **2-Cascade CSM (`stdlib::lighting::csm`):** `CsmCascadeRow`, `vogel_disk_offset`, `interleaved_gradient_noise`, `cascade_blend_weight`, `csm_snap_texel_xy`, `csm_receiver_normal_bias`.
- **Local lights (`stdlib::lighting::local_lights`):** `LocalLightRow` (point=0, capsule=1, spot=2 in `SceneLights`), `local_lights_apply(cap, steps)`, `local_lights_vol_apply(min..., max..., res)`.

## Global Illumination & Radiance Cascades
| Module | Exports | Use When |
|---|---|---|
| `lighting::gtao_gi` | `gtao_gi(r, str, bounce)`, `gtao_half_field` | 3x3 bilateral AO + bent-normal 1-bounce GI |
| `lighting::screen_space_rc` | `screen_space_rc_vis64`, `screen_space_rc_aaa`, `screen_space_rc_depth` | 4-cascade half-res screen-space GI (`K=4, l=4`) |
| `lighting::reciprocal_hrc` | `reciprocal_hrc_128`, `reciprocal_hrc_256`, `reciprocal_hrc_256_bounce` | Reciprocal O(N^2 log N) 2D/2.5D volumetric GI |
| `lighting::split_radiance_cascades` | `split_radiance_cascades` | 3D world-space sparse probe GI (`29.75 MiB`) |
| `lighting::canopy_light_field` | CIE sky + two-stream canopy bounce | Forest canopy & volumetric mist |
| `integrators::restir` | `reservoir_add`, `reservoir_reuse`, `reservoir_scale` | Many-light RIS / ReSTIR resampling |

## Sky & Atmosphere
- **Procedural dome (`stdlib::sky::environment`, prelude):** `sky_color(dir, sun)`, `sky_dome`, `sky_patch`, `DEFAULT_ZENITH`, `DEFAULT_HORIZON`.
  - **Horizon continuity lint:** Never branch sharply on `d.y > 0.0` / `d.y >= 0.0`; blend across the horizon with `smoothstep(-0.02, 0.04, d.y)` (`loft check --json` warns on discontinuous horizons).
- **Night sky (`stdlib::sky::night_sky`):** `night_sky`, `milky_way`, `point_star`, `star_blackbody`, `dust_extinction`, `galaxy_preset`.
- **Orbital clouds (`stdlib::sky::planet_clouds`):** `clouds_over`, `cloud_cover`, `planet_alpine`, `planet_city_lights`, `planet_limb_airglow`.
- **Height mist (`stdlib::lighting::atmosphere`):** `height_mist`, `apply_height_mist`, `point_light_halo`.

## Film & Presentation
- **Stock (prelude):** `tonemap_aces(ColorHdr, sky: sky_color[, aa: true])` or `tonemap(ColorHdr, sky:, film:)`.
- **Bloom & Display (`stdlib::post::{bloom,display}`, `stdlib::render::bloom_kawase`, `stdlib::engines::studio_ray`):** `bloom_present`, `bloom_kawase`, `film_present(scatter, raw)`, `agx_display`, `paper_grain`, `studio_vol_fog`, `studio_lut_present`.
- Keep lighting linear RGB (`ColorHdr`) and `n`, `v`, `l` normalized in `@World`.
