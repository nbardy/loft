# Loft Spec: Lighting, GI, Sky & Film/LUTs

## Direct Lighting & Lookdev
- **Prelude (`integrators::direct`):** `sun_sky(bsdf, n, v, sun, shadow, ao)`, `sun_sky_deep`, `sun_sky_ibl`.
- **Emitters (`lighting::emitters`):** `DEFAULT_SUN_COLOR`, `PointLamp`.
- **Analytical IBL (`lighting::ibl`):** `ibl_hemisphere_diffuse`, `ibl_fresnel_rough`, `ibl_specular_brdf`, `ibl_prefiltered_env`, `micro_shadow`, `cloth_translucency`.
- **Lookdev (`lighting::lookdev`):** `warm_skin_ao`, `terminator_sss`, `grazing_fuzz`, `corneal_iris`, `lookdev_shade`, `lookdev_grade`.
- **Chiaroscuro (`lighting::chiaroscuro`):** `env_earthshine(_tinted)`, `card_{bounce,rim,fill}_gain`, `chiaroscuro_balance`, `architectural_pocket`.
- **Ray/media (`lighting::world`):** `World`, `RngKey`, `Ray`, `Hit`, `Scatter`, `Lit`, `Sigma`, `Vol`, `FieldMedium`.

## Shadows & Local Lights
- **Shadow map:** `find_shadow_map(Casters, size: 1024u)` (64..8192 px; `on load` / `on dirty(Casters)`).
- **2-Cascade CSM (`lighting::csm`):** `CsmCascadeRow`, `vogel_disk_offset`, `interleaved_gradient_noise`, `cascade_blend_weight`, `csm_snap_texel_xy`, `csm_receiver_normal_bias`.
- **Local lights (`lighting::local_lights`):** `LocalLightRow` (point=0, capsule=1, spot=2 in `SceneLights`), `local_lights_apply(cap, steps)`, `local_lights_vol_apply(min..., max..., res)`.

## Global Illumination & Radiance Cascades
| Module | Exports | Use When |
|---|---|---|
| `lighting::gtao_gi` | `gtao_gi(r, str, bounce)`, `gtao_half_field` | 3x3 bilateral AO + 1-bounce GI |
| `lighting::screen_space_rc` | `screen_space_rc_{vis64,aaa,depth}` | 4-cascade half-res screen-space GI |
| `lighting::reciprocal_hrc` | `reciprocal_hrc_{128,256,256_bounce}` | O(N^2 log N) 2D/2.5D volumetric GI |
| `lighting::split_radiance_cascades` | `split_radiance_cascades` | 3D world-space sparse probe GI |
| `lighting::canopy_light_field` | CIE sky + two-stream canopy bounce | Forest canopy & volumetric mist |
| `integrators::restir` | `reservoir_{add,reuse,scale}` | Many-light RIS / ReSTIR resampling |

## Sky & Atmosphere
- **Dome (`sky::environment`, prelude):** `sky_color(dir, sun)`, `sky_dome`, `sky_patch`, `DEFAULT_{ZENITH,HORIZON}`. Blend horizons with `smoothstep(-0.02, 0.04, d.y)` (never sharp `d.y > 0`).
- **Night (`sky::night_sky`):** `night_sky`, `milky_way`, `point_star`, `star_blackbody`, `dust_extinction`, `galaxy_preset`.
- **Clouds (`sky::planet_clouds`):** `clouds_over`, `cloud_cover`, `planet_{alpine,city_lights,limb_airglow}`.
- **Mist (`lighting::atmosphere`):** `height_mist`, `apply_height_mist`, `point_light_halo`.

## Film, 3D LUTs & Presentation
- **Stock:** `tonemap_aces(ColorHdr, sky: sky_color[, aa: true])` or `tonemap(ColorHdr, sky:, film:)`.
- **33³ GPU 3D LUT & Film Drop-ins (`stdlib::post::lut3d`):**
  - `lut3d_present(sky:, stock: 0..15, strength:, exposure:, bloom:, grain:, vignette:)` — GPU-bakes 33³ RGB10 LUT (`0` Kiln, `1` Saffron, `2` Salt, `3` Carmine, `4` Night, `5` Silver, `6` Ochre16, `7` Oxide, `8` Linen, `9` Verdigris, `10` Ember, `11` Cobalt, `12` Umber, `13` Camera, `14` Dune, `15` StormAmber; fork `lut3d_stocks.wgsl`).
  - `dune_present(sky:, strength:, toe_lift:, grain:, warm_hi:, bloom:)` (35mm print + grain).
  - `pigment_present(sky:, spill:, stroke:, radius:, grain:, vignette:)` (optical spill + contour brush).
- **Other post (`post::{bloom,display}`, `render::bloom_kawase`, `engines::studio_ray`):** `bloom_present`, `bloom_kawase`, `film_present`, `agx_display`, `paper_grain`, `studio_vol_fog`, `studio_lut_present`.
- Keep lighting linear RGB (`ColorHdr`) and `n`, `v`, `l` normalized in `@World`.
