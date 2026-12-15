# Texture craft in Loft

Start with the smallest feature the camera must resolve. For cedar, that might be a 0.2 mm fibre
ending at a torn strip. For gneiss, it might be the edge of a 2 mm crystal catching the sky.
Keep the feature in the same place through a change of light, view and resolution.

## Start from a description

Use [procedural finishes](PROCEDURAL_FINISHES.md) and [the curved sample rig](../scenes/finish_study/main.loft) when there is no image. Run `loft render scenes/finish_study/main.loft --size 1440x720 --out out/finish.png`. Compare `--live amount=0` with `--live amount=1`. Move `--live light=1.65` and inspect `--live channel=3` for roughness. Change the substrate in `recipes.wgsl`. A groove in rubber can alter slope and roughness while staying entirely dielectric.

## Photograph a material in six lines

The studio supplies the relief bake, horizon lighting, OpenPBR response and subsurface transport for a 96 mm macro view. Here is the complete second gallery scene.

```loft
use stdlib::textures::micro_materials_wave2::{wave2_studio}

# Honed marble, etched steel, wet split slate, worn full-grain hide.
param specimen: f = 0.0 in 0.0..3.0
fn selected_specimen() -> f { specimen }
schedule Main { wave2_studio(selected_specimen) }
```

For a new specimen, implement `evaluate(p_m,n,treatment,fp_m) -> MicroSurface` on the local XY chart, with +Z out. A material can fit in roughly 60 lines of WGSL. Use `micro_filter` to measure footprint and fold unresolved slope power into roughness, and `micro_atoms` to form crystals, fractures or fibre packets. Return their shared pigment, relief, normal and optical properties through `micro_surface`. A family schedule calls `micro_studio(evaluate,selector,"your_material.wgsl")` to photograph it. [First six-line scene](../scenes/smoke_micro_studio.loft) · [Second six-line scene](../scenes/smoke_micro_studio_wave2.loft)

### Seven specimens in five material classes

From the checkout root, with the rc9 `loft` executable on `PATH`, each command writes one square macro photograph.

| Specimen | Physical class | What to look for | Command |
| --- | --- | --- | --- |
| `coarse_biotite_granite` | Crystalline aggregate | Interlocking quartz and feldspar meet at angular contacts. Mica plates share a cleavage normal across each glint. | `loft render scenes/smoke_micro_studio.loft --live specimen=0 --size 1200x1200 --out coarse_biotite_granite.png` |
| `nephrite_imperial_jade` | Translucent mineral | Felted fibres at three optical depths soften inside the polished body and emerge at shell fractures. | `loft render scenes/smoke_micro_studio.loft --live specimen=1 --size 1200x1200 --out nephrite_imperial_jade.png` |
| `hammered_patinated_bronze` | Worked metal | Peening forms rims and sheltered hollows. Burnished metal reflects along the tool stroke while oxide collects below. | `loft render scenes/smoke_micro_studio.loft --live specimen=2 --size 1200x1200 --out hammered_patinated_bronze.png` |
| `honed_carrara_marble` | Translucent mineral | Honing truncates calcite facets. Folded impurity veins persist below the surface. | `loft render scenes/smoke_micro_studio_wave2.loft --live specimen=0 --size 1200x1200 --out honed_carrara_marble.png` |
| `folded_damascus_steel` | Worked metal | A cut through a twisted 44-layer billet exposes folded eyes. Etch depth follows the nickel and oxide boundary. | `loft render scenes/smoke_micro_studio_wave2.loft --live specimen=1 --size 1200x1200 --out folded_damascus_steel.png` |
| `wet_split_slate` | Laminated stone | Cross-joints terminate cleavage plates. Water pools on low benches and leaves the raised lips dry. | `loft render scenes/smoke_micro_studio_wave2.loft --live specimen=2 --size 1200x1200 --out wet_split_slate.png` |
| `aged_fullgrain_leather` | Fibrous organic | Contact polishes grain crowns. Open folds expose rough collagen beneath the dyed grain. | `loft render scenes/smoke_micro_studio_wave2.loft --live specimen=3 --size 1200x1200 --out aged_fullgrain_leather.png` |

### Use the same evaluator on a 3D surface

Inside a scene schedule, `bake_micro_atlas(coarse_biotite_granite,"../../stdlib/textures/micro_materials.wgsl")` bakes four 512² periodic rows at 0.5 mm/texel. The companion path here assumes a scene one directory below `scenes/`. The evaluator's third argument receives the row number. Wrap it to choose a treatment or a different material per row. Supply `pitch_m:` to change the bake pitch.

Bind `MicroAlbedoAO` and `MicroSlopeMoment` as sampled textures with those WGSL names and include `micro_atlas_baker.wgsl`. Call `atlas_chart_map(row,uv_m,tangent,bitangent,n,v,fp_m,pitch_m)` for a measured chart or `atlas_box_map(row,p_m,n,v,fp_m,pitch_m)` for rock. Use unit directions, a view vector toward the eye and a positive footprint in metres. Read linear `color`, sky visibility `sky`, `atlas_relief_normal(n,map.tilt,v)` and perceptual roughness `min(1,map.width4)^(1/4)`. The two atlas textures carry the isotropic surface response. The consumer supplies its coat, transmission and other optical layers.

The bake joins a 32-texel apron including the slope of the blend, measures four horizons at radii 1 through 64 texels in powers of two, and area-averages ten levels. Every level carries the mean slope and `E[r⁴ + |s|²/2]`. Bilinear and trilinear sampling use the same weights for both, then subtract `|E[s]|²/2` to recover the filtered width, up to storage precision. [Baker](../stdlib/textures/micro_atlas_baker.loft)

## 1. Work in physical coordinates

Write down the patch width, feature wavelengths, relief amplitude and texel pitch in **millimetres**.
Loft's `micro_craft` inputs and `height_m` use **metres**. Convert once at the material boundary.
A cylindrical bole of radius `R_m` and length `L_m` takes the chart `(u · 2πR_m, v · L_m)`.
For a tapered or bent stem, carry arc length around the local section and distance along the axis.
Use object-space position and a unit geometric normal for rock. A normalized UV alone carries no scale.

| Sampling a 96 mm patch | Pitch | Samples per 0.2 mm feature | Expected result |
| --- | ---: | ---: | --- |
| 1200 pixels across | 0.080 mm | 2.5 | Attenuated but still visible |
| 300 pixels across | 0.320 mm | 0.625 | Fold the band into roughness |

## 2. Build one physical history for every channel

**Undeformed coordinate → deformation → damage in the deformed chart → surviving exposed layer.**
Carry a signed opening distance or surviving thickness from the damage stage into the layer selection.
Derive height, its normal, pigment and roughness from those layers. Derive AO from the same relief.

| Material | Deform | Damage | Exposed layer and response |
| --- | --- | --- | --- |
| Cedar | Bend the axial bundle chart around a split | Delaminate one strip, cut its weak tip | Pale raised rind catches sky, damp cinnamon bast sits below, the slot loses sky |
| Gneiss | Bend foliation through neighbouring mineral grains | Cleave a crystal and erode its margins | Grain identity sets plane and pigment, runoff darkens the recess beneath a water coat |
| Glass | Stretch and shear a sheet along flow | Pull its banks apart across a fault | A dark lid and narrow hot underside follow the same opening |

### Copy a working material call

Save the two blocks as `scenes/craft_patch.loft` and `scenes/craft_patch.wgsl`.
This fragment previews 96 mm of wet vertical rock under a raking light. The typed noise calls
attenuate runoff variation at a measured 24 mm wavelength. Each `use` names an exported module.

```loft
use stdlib::textures::micro_craft::{CraftSurface,wet_gneiss_granite}
use stdlib::textures::gabor::{gabor_kernel}
use stdlib::noise::grad_deriv::{noised2}
use stdlib::noise::ridged_spectra::{bandlimit_weight}

schedule Main {
  pass patch reads [FrameUniform] writes [Swapchain] {
    draw("craft_patch.wgsl","screen","shade",vertices: 3,cull: none,
      lattice_src: "../stdlib/noise/value3.wgsl", grad: "../stdlib/noise/grad_deriv.wgsl",
      spectra: "../stdlib/noise/ridged_spectra.wgsl", craft: "../stdlib/textures/micro_craft.wgsl",
      gabor_atom: gabor_kernel, rock: wet_gneiss_granite, jet: noised2, keep: bandlimit_weight)
  }
}
```

```wgsl
{{LATTICE_SRC}}
{{GRAD}}
{{SPECTRA}}
{{CRAFT}}
@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn shade(@builtin(position) px:vec4f) -> @location(0) vec4f {
    let size = vec2f(frame.size.xy);
    let xy = (px.xy - 0.5*size) * vec2f(1,-1) * (0.096 / min(size.x,size.y));
    let fp = max(length(dpdx(xy)),length(dpdy(xy)));
    let runoff = 0.5 + ({{JET}}(xy/0.024).x - 0.5) * {{KEEP}}(1.0,fp/0.024);
    let s = {{ROCK}}(vec3f(xy,0),vec3f(0,0,1),runoff,fp);
    let light = normalize(vec3f(-0.8,0.4,0.3));
    return vec4f(s.base_color * (0.2 + max(0.0,dot(s.normal,light))),1);
}
```

For cedar, import `shredded_cedar_bark` from the same module, bind it as `cedar`, and call
`{{CEDAR}}(arc_axial_m, object_position_m, moisture_0_to_1, fp_m)`. For lava, bind
`torn_volcanic_glass` as `glass` and call `{{GLASS}}(local_xy_m, flow_velocity, stress_gradient, fp_m)`.
Cedar and glass return chart-space normals (+Z out). Rotate them into the lighting frame.
Granite returns an object-space normal. Base colour and emission are linear RGB. Use `wetness` for
water coat coverage and `quartz` for the subsurface contribution. The evaluators use fragment derivatives.
For compute or ray shading, bake with a raster draw and carry the ray footprint into atlas filtering.

## 3. Bake the micro-horizon and intersect the relief

1. Bake fine height into a floating-point target with a known physical pitch. The specimen uses
   128 mm at 1536² (0.0833 mm/texel) around a 96 mm view. It stores `1000 · height_m` in mm.
2. At each texel, store four maximum elevation slopes along chart +X, −X, +Y, −Y in RGBA.
   For each direction take `max(0, max_d((h_neighbor − h_here − bias_mm) / d_mm))`.
   The specimen samples ten radii from 2 to 250 texels with a 0.05 mm height bias. Account for texture Y orientation.
3. Bracket the first view-ray crossing between the measured height extrema, refine by bisection, then fetch
   all channels at that hit. At grazing incidence, the near crack wall should obscure part of the floor.
4. In the same tangent frame, compare each incident direction's `L.z / length(L.xy)` to the horizon
   interpolated in its azimuth. Integrate visible sky for AO and visible source directions for direct light.
   Overscan for the longest horizon query and lateral view-ray excursion. [Working passes](../scenes/smoke_micro_craft.wgsl)

## 4. Fold rejected slope variance into GGX roughness

For each signed 2D quintic value-noise band with independent uniform corners, let `A` be its height
amplitude in mm and `J` the Jacobian of its lattice chart in cycles per physical tangent mm.
Compute `‖J‖²_F` in an orthonormal tangent frame, or use the inverse surface metric on skewed screen tangents.
For a wall viewed obliquely, the depth-dependent pixel pitch can differ greatly between its two axes.

```text
f_pixel = max(length(dq/dpixel_x), length(dq/dpixel_y))        # cycles/pixel after deformation
w       = 1 − smoothstep(0.25, 0.5, f_pixel)                 # resolved amplitude
var    += (1 − w²) · (1810/4851) · A² · ‖J‖²_F               # rejected mean per-axis slope variance
r_shade = min(1, (r_base⁴ + var)^(1/4))                     # OpenPBR perceptual roughness
```

Use `w` on resolved height and its derivative. Differentiate the warped chart and any amplitude envelope at fixed LOD.
The coefficient applies to signed quintic value noise. The GGX formula matches a finite-band slope width.
`CraftSurface.roughness` already includes the evaluator's rejected bands. [Derivation and minification check](research/MICROTEXTURE_CRAFT_STUDY.md)

## 5. Make facets angular and fibres finite

Give each mineral grain a stable plane keyed to its site. At the bisector, blend adjacent planes over the pixel
footprint. Rotate the light and watch the glint change across an entire face while its boundary stays fixed.
For fibres, stretch the local chart along the bundle, place a Gabor atom at a hashed site, and taper its envelope
to zero before a one-bin radius. Sum the 3×3 neighbouring bins. Mask the packets with surviving strip thickness.
Inspect a grazing view for individual fibre ends and short mineral steps. [Facet and packet implementations](../stdlib/textures/micro_craft.wgsl)

## 6. Reject these seven failures at native resolution

| Reject | Check or repair |
| --- | --- |
| Round Voronoi dots stamped on smooth rubber | Trace a vesicle into a strained fold on both banks. |
| Smooth wax between marks | Light a quiet patch at a grazing angle and inspect its bands of relief. |
| Uniform diamond or comb hatching | Follow adjacent fibres to distinct ends and cross-breaks. |
| Spot-coloured mineral noise | Move the light. Keep pigment attached to the grain and glints attached to face orientation. |
| Salt-and-pepper speckle on distant stone | Inspect at 0.5–2 m FOV, not just 96 mm macro; compress weathered crystal albedo contrast and let meso-scale fracture planes carry distance reads. |
| Low-DPI macro atlases | Report mm/texel and mm/pixel. A 4 m / 1024 bake loses periods below 7.8125 mm. |
| Upscaled references | Record the source rectangle in pixels and compare its unresized crop beside the native render. |
