# Lighting the fitted flight

## Coverage and draw order

[The schedule](fitted.loft) advances the swarm at 96 Hz. Both exposures use the same pose and particle positions. [The camera](fitted-view.wgsl) shifts the projection by (−0.25, −0.125) and (+0.25, +0.125) pixels. Each exposure has its own four-sample HDR and depth targets. MSAA resolves triangle coverage. The two projections also sample material detail at different positions.

Each exposure draws the sky, opaque hull, intake, resident coals, glazing, then escaped droplets and glass strikes. [The sprite shader](fitted-motes.wgsl) tests all four depth samples. Glazing attenuates the resident light already on the plate and writes depth. A droplet in front adds its light afterward. A nearer pane can still hide it.

[Forward film](../../stdlib/engines/forward_film.loft) averages the eight coverage samples in linear HDR before focus, glare and the display curve. The [jump](jump.wgsl) adds the pressure front, exhaust and streaks in display space.

## Nearby surfaces

Start at **Cover** in the [live player](../../design_docs/screen_studies/serenity-loft.html?view=Cover). Keep **Beauty** selected and switch **Full lighting** to **Skip local reflections**. Look at the metal around a screw and the underside of the hinge. Try **Skip local bounce** on the painted leaf. The two diagnostic channels show incoming radiance before the receiving material, compressed with `sqrt(L / (0.18 + L))`. A red reflection on blue paint can be faint in the finished image.

The offline [transfer bake](transfer.cjs) traces 32 directions on both sides of each vertex at four drive positions. It carries two diffuse bounces and a separate response to the hot glass. Fine parts can lie completely inside one bake cell. Increasing bounce count alone leaves those parts unresolved. A small reflection also depends on the observer's direction, which an irradiance value cannot encode.

The [volume schedule](../../stdlib/lighting/radiance_volume.loft) builds a field of nearby radiance on the GPU. The [scene](fitted.loft) runs it once before both exposures.

```loft
use stdlib::lighting::radiance_volume::{radiance_volume}

# Inside the main schedule
radiance_volume(Lens,Vessel,"fitted-view.wgsl","fitted-field.wgsl",return_sources)
```

The first two arguments are read-only control tables. The WGSL fragments declare their bindings and provide `rgActive(grid) -> bool`. The last argument is a schedule taking one output table. It supplies the posed triangles and light sources in two passes, one to assign cells, one to shade them. The shared schedule allocates `Radiance`, clears the active grids and builds the mip levels. A fragment shader can then declare `Radiance:array<u32>` for reading. Keep the grid coordinates identical in both stages and skip disabled levels when sampling.

1. Allocate a table of unsigned words using the [grid layout](../../stdlib/lighting/radiance_grid.wgsl). Each grid holds 160 × 112 × 224 cells and three smaller levels. The example reserves 4,586,400 words per grid, about 52.5 MiB total. The [camera](fitted-field.wgsl) places one grid at the hull origin and two around the focus point at 44, 132 and 396 cells per hull unit. The origins snap to eight cells. Finer grids fade out when their detail no longer resolves.
2. Clear each active base level. [Project each posed triangle](../../stdlib/lighting/radiance_fill.wgsl) along the largest component of its normal. Use nonzero 24-bit IDs. An atomic maximum selects a single triangle per cell by projected coverage, then by draw order. Keep clear, cover and light as separate dispatches. In the [lighting pass](fitted-return.wgsl), project the cell center back onto the winning triangle, test the sun map and encode premultiplied linear radiance. This includes surfaces hidden from the camera.
3. Run one reduction per remaining level. Each parent spans two cells along a ray, so its opacity is `1 - (1 - meanOpacity)²`. Filter color with the same weights. [Trace](../../stdlib/lighting/radiance_trace.wgsl) from the receiving point with its geometric normal for bias and its disturbed normal for reflection. The cone opens with GGX width. Four broad directions sample diffuse return. [Combine](surface.wgsl) the near and distant terms using the remaining transmittance.

The volume approximates a single local return. It stores direction-independent radiance and cannot reproduce a nested mirror reflection, separate sub-cell sheets, or the correct back face of every thin occluder. The sky, planet, large sources and baked diffuse light still contribute. The bulb interior uses its own absorption and emission integral described below.

For each active grid, construct `RgProbe(grid, cell, outer, ratio)`. The second and third arguments are **the same surface point** expressed in cells of this grid and the next coarser grid. The ratio is the coarser grid's cells per unit divided by this grid's, here 1/3. Use the same point twice and a ratio of 1 for grid zero. `rgGlossy(probe, geometricNormal, reflectedRay, alpha)` takes the projected GGX width, roughly perceptual roughness squared. It uses up to 13 samples nearby and up to six more on the coarser grid if light still gets through. `rgDiffuse(probe, geometricNormal, tangent)` samples four broad cones. Each result stores premultiplied RGB and blocked fraction. Composite as `near.rgb + (1 - near.a) * far` before applying the receiving material. The far field should supply the missing directions only.

## Lighting a small fitting

Turn from **Neck** to **Rake** to move the sun without moving the camera. Go to **Hinge**, **Blinds**, **Ridge** or **Scoop** for the reflection of an actual service light. The two sides of each fitting carry separate lamps. **Landing** looks into two nickel reflectors. Only the bead at the focus of each paraboloid emits light.

The [alloy shader](../../stdlib/materials/rolled_alloy.wgsl) takes emitter radiance in linear RGB. Positions and half edges are in the same units as the surface point. Both integrators include the solid angle of the light.

```wgsl
let offset = lampCenter - p;
let visible = visibleStrip(lampIndex, offset, u, v, geometricNormal);
var direct = vec3f(0.);
if visible.y > 0. {
    direct = metalRectangle(alloy, view, offset + visible.x*u, visible.y*u, v, lampRGB);
}
let projector = metalSphere(alloy, view, beadCenter - p, beadRadius, beadRGB);
```

Use the uncut rectangle if the path to the lamp is clear. Its two perpendicular half edges are `u` and `v`, with `cross(u,v)` facing the receiver. For a spherical light the receiver must be outside the source. `view` points toward the eye. Reserve these integrals for nearby sources. The cheaper `metalLight` and `metalStrip` take **already integrated** radiance and angular size.

Both integrals slice the visible solid angle into arcs parallel to the receiving horizon. A polished surface can reflect most of a lamp between two sample points. Near the mirror direction the shader linearizes the two slopes of the half vector. It integrates the resulting sharp GGX peak analytically and samples the smoother residual. A rectangle also needs splits at its corners and where the mirror meridian crosses its boundary. The [WebGPU comparison](../../tools/loft-verify/metal-rectangle.cjs) checks 33 view angles at each source pose and roughness against dense point quadrature. Across 2,112 rectangle cases and 1,056 sphere cases the worst relative RMS over one sweep measured 4.76% and 3.61% respectively.

For shadows from thin fixed lights, call [stripDepth](../../stdlib/lighting/strip_visibility.js) with `{positions, indices, stride}` and an array of `{center, u, v}`. Stride counts scalars per vertex, starting with XYZ. Place the long edge along `u`. The [asset compiler](fitted-assets.cjs) reads the corners of the eight actual panes and bakes the rigid, opaque triangles into eight 128 × 128 hemispheres per pane, 256 KiB per light. Each depth is a 16-bit unsigned value. Pack the earlier sample in the low half of a word. Supply `strip_load(wordIndex)` to [the reader](../../stdlib/lighting/strip_visibility.wgsl). Keep receivers within 0.5 / √3 units of the sampling points. The scene fades the result between 0.154 and 0.245 units.

The shadow lookup corrects for the receiver plane and returns the centroid and visible fraction along the lamp. In the moving straight-edge test it gave exactly half coverage at the midpoint and 2.32 percentage points RMS error across 33 positions. Two separate gaps collapse into one interval. Occlusion across the short edge and moving blockers are outside this approximation. The bulb, doors and gear move outside the reach of the fixed strips.

## What the glass transmits

[The flight shader](surface.wgsl) treats the quartz as parallel faces with refractive index 1.46 and thickness 0.005 in hull units. Refraction offsets the start of the gas ray. Its direction stays parallel to the incident ray. [The chamber](corona.wgsl) takes 16 midpoint samples along the interior chord. Each step multiplies transmission by `exp(-density * stepLength)`. For the 16 [clustered emitters](fitted-gas.wgsl), foreground absorption uses the fraction of the chord in front of each source.

The resulting alpha is `1 - (1 - Fresnel) * transmission`. [The draw entry](fitted-surface.wgsl) converts premultiplied radiance to straight color for alpha blending. The windshield starts at 91% transmission before Fresnel and gasket grime.

## Where the approximations show

The opaque nozzle face closes the mesh. [The intake](bore.wgsl) and its sparks share a projected opening of radius 0.080. Inside it, the chamber bypasses nozzle depth. Scrub **Flight** through 4.03 and 4.70 seconds to see the coals through the lip. The exterior sprite style finishes blending at 6.7 seconds. The opening fades from 5.55 to 7.15 seconds, retaining full chamber sprite footprints until it closes.

In **Hangar**, [the deck](hangar.wgsl) receives the mesh shadow. Soft ellipsoid silhouettes approximate hull reflections, so the floor omits fine hardware. Use **Light & lens → Retract** to inspect foot contact.

### Light leaving the drive

Stay on [Returns](../../design_docs/screen_studies/serenity-closeups/index.html#Returns) and move between the copper tubes and the glass in the live player. The tubes, the structure beneath them and the quartz move differently as pressure rises. A fixed orange reflection would slide across the wrong parts.

Once per frame, before either exposure, [two small passes](fitted-quartz.wgsl) estimate the light leaving the pressure vessel.

1. At 128 × 48 points on the shell, integrate the same gas and 16 clustered emitters used for the view through the glass. In the tangent frame sample the center of the projected unit disk with weight ¼ and a hexagon of radius √(⅔) with weight ⅛ per point. This gives the exact means of squared radius and fourth power of radius over the disk. The sample count stays at 43,008 chords per frame. The radiance field uses this map for nearby glossy surfaces.
2. A 64 × 24 lookup integrates 16 × 16 patches of that map for a receiver 0.74 hull units from the axis. Weight by projected area divided by squared distance. Wrap the angle across the seam, clamp the longitudinal coordinate and apply the current drive power once. For direct light the shader uses the nearby section's mean radiance and a spherical source of radius 0.287, fading to an angular approximation for distant metal. The map also lights the secondary surfaces.

The transfer bake already tests visibility toward the vessel. Applying ambient occlusion a second time made the spaces under the fins go dark. The local field now blocks the corresponding part of the analytic source. There is an artistic exposure trim of one stop on outgoing spill after a 0.961 transmission factor. The on-camera gas keeps its previous exposure. These maps approximate directional emission and the receiver's position. They do not solve transport through multiple curved interfaces.

For the two side turbines the [radiance pass](fitted-return.wgsl) samples the [same recessed cavity](corona.wgsl) in seven directions. The earlier mesh uses a blue marker pigment for those discs. Sampling the pigment turned the reflection on the inside of the sleeve violet while the visible flame stayed amber. The [camera test](../../tools/loft-verify/serenity-loft-check.cjs) checks the channel order on that patch at frame 492.

## Material checks

The neck's clipped lids, seals, hinges and vane lips are [modelled geometry](airframe.js). Each lid has one edge chart across the face. A triangulation diagonal is never a manufactured edge. In [rolled alloy](../../stdlib/materials/rolled_alloy.wgsl), pass `true` as the last argument to `formedAlloy` for folded plates with physical fasteners. This narrows the edge radius, disables the procedural sockets and aligns the anisotropic response with the sheet. Use `rolledAlloy` for a flat blank. Both accept sRGB pigment, a rest position and normal, normalized edge coordinates, polish and baked visibility.

For another model, [pressedSheet](../../stdlib/mesh/pressed_sheet.js) accepts a tessellator `grid(nx,ny,position,material,wrap,chart)`. A mount `at(x,y,d)` maps two distances on the blank and one height into model space. Call `const press = pressedSheet(grid)`, then `const lid = press(at, x, y, halfWidth, halfHeight, depth, rise, pigment)`. A raised latch can use `lid` as its mount. The corners, rim and face share edge samples. Set the optional corner size and crown function when the stamping needs a different profile.

Apply `wearCoat`, `scourAlloy` and `scoreAlloy` before any divergent exit. A cut changes pigment, metal coverage, normal and roughness together. The compacted lip catches a sharper glint than the dirty trough. Normal and roughness should therefore agree on the *location* of damage without being copies of one another. The packed roughness already includes each mip's lost slope variance. Reconstruct `r⁴ + ½ |s|²` for every texel before filtering, subtract `½ |mean(s)|²` after filtering and take the fourth root. For two equal and opposite slopes of magnitude 0.1 on a surface at 0.2 roughness, the mean normal is flat but the filtered roughness is about 0.285.

Compare **Weathered** and **Chrome** in **Rivets**. [Rolled alloy](../../stdlib/materials/rolled_alloy.wgsl) supplies filtered relief, coating wear, scoring and anisotropic light response. The scene assigns paint IDs, hinge coordinates and lamp positions. **Occlusion / sun / glow** maps those three lighting terms to red, green and blue respectively. [Compare normals and roughness](../../design_docs/screen_studies/serenity-closeups/index.html#surface-Hinge) at the hinge and the rolled edge of the scoop. A change in the orientation of an entire plate can turn the normal map a new color while the roughness stays constant.

[The stock check](../../tools/loft-verify/serenity-stock.cjs) compares 16,384 bilinear footprints per material with their packed parent texels. Mean absolute alloy roughness error fell from 0.00614 to 0.00109. The 95th percentile fell from 0.02255 to 0.00242. Enamel and pressed grain measured 0.00107 mean error each. [The GPU check](../../tools/loft-verify/metal-rectangle.cjs) also sweeps 33 positions through the opposing slopes above. The two resolved ends read 0.2000 and the center reads 0.2850. It checks the blend with the next mip separately.

### Which scratches survive the pullback?

The old lens faded the entire scoring layer out by frame 289 (6.02 s at 48 fps). The material then applied a second fade based on surface area. At 10.25 s the camera could erase a cut that was still wide enough to see. A 0.003-unit cut across the focal plane spans about 1.18 pixels during the bank and 23 pixels at the Rivets magnification.

[Rolled alloy](../../stdlib/materials/rolled_alloy.wgsl) now uses the local footprint, so a nearby panel and a distant panel in one frame can receive different filtering. The two surface derivatives give the long and short axes of a pixel on each chart. The short axis chooses the mip level, with the ratio capped at 4:1. One, two or four samples cover the long axis. At each transition the new sample positions start together. The filter blends the slope moments into a single coarse average as the scoring die passes from 16 to 48 texels per pixel.

Up close, the walls of the cut change the normal, metal exposure and color. At a distance we estimate how much of the pixel is scored and fit one GGX peak to that mixture. The coverage fit is calibrated to this die. A different scratch distribution needs a new fit. Compare the same timestamp in **Normals** and **Roughness** as the camera backs away. Look for gradual loss of individually resolved grooves, a broadening reflection and no sudden change across the hull.

[The ship shader](surface.wgsl) adds larger rubs and streaks on the exterior. The larger die spans 2.74 hull units. Its marks stay in the resting coordinates of each moving part. The forged cheek retains its own finer finish. The darker castings, heat tint and reflected exhaust use the existing lighting rig. The [drive coupling](collar.js) has separate jaws, recessed louvers, clamps and copper lines that cast shadows. This gives the joint structure at the scale of the whole ship.

### Matched crops

[Slide between builds](../../design_docs/screen_studies/serenity-closeups/index.html#compare-Neck) at frame 492. The table uses uncompressed Chrome WebGPU captures at 2400 × 1040, with the same camera and sun in each pair. Bounds are x, y, width, height from the top left. The numbers are mean absolute differences of adjacent display luma samples, pooling horizontal and vertical pairs, using Rec. 709 weights on RGB8.

| View | Crop | 19aa7b72 | Revised |
| --- | --- | ---: | ---: |
| Flight, neck | 1470, 280, 358, 144 | 7.67 | 10.02 |
| Flight, engine pod | 1340, 685, 234, 126 | 8.02 | 8.47 |
| Neck | 390, 349, 1310, 332 | 4.50 | 5.66 |
| Cover | 405, 300, 1100, 460 | 3.53 | 7.49 |
| Head | 555, 210, 1120, 446 | 6.13 | 7.82 |
| Shoulder | 536, 216, 1062, 310 | 10.52 | 8.95 |
| Fin | 415, 285, 1034, 333 | 5.29 | 4.58 |
| Cowl | 640, 240, 810, 474 | 2.65 | 2.60 |
| Ring | 655, 333, 678, 486 | 6.89 | 7.40 |
| Rivets | 610, 100, 730, 650 | 6.06 | 6.01 |
| Glass | 770, 277, 545, 386 | 8.15 | 8.98 |

The neck gained contrast at both distances. The shoulder and fin have lower contrast in these particular crops. The fraction above luma 230 fell from 2.16% to 1.16% on the shoulder and from 1.38% to 0.48% on the fin. Judge the shape of the highlight across the rolled seam and the individual fins in the vent. Added noise can raise these scores without improving a surface. **Rivets** retains its narrow bright reflection. In **Glass**, 5.14% of the crop exceeds 230 in both captures.

### Isolating the local lighting

[Toggle the return on the same cover](../../design_docs/screen_studies/serenity-closeups/index.html#light-Cover). To separate the two terms, open **Live in Loft** and use **Skip local reflections** and **Skip local bounce** in turn. At full lighting the two baked diffuse bounces, direct emitters and sky all contribute alongside the local field. The toggles remove only the selected field contribution and restore distant illumination in those directions. They leave the light fixtures, exposure and geometry unchanged.

[Browser verification](../../tools/loft-verify/serenity-loft-check.cjs) measures the mean absolute RGB8 channel change over the whole frame. The percentages count pixels where at least one channel changed by four or more code values. Each comparison starts with both effects enabled.

| View | Skip reflection | Pixels | Skip diffuse | Pixels |
| --- | ---: | ---: | ---: | ---: |
| Cover | 3.740 | 24.29% | 0.294 | 0.58% |
| Head | 2.322 | 20.48% | 0.166 | 0.66% |
| Ridge | 2.808 | 21.34% | 0.129 | <0.01% |
| Scoop | 2.674 | 19.08% | 0.078 | 0.04% |
| Fin | 3.917 | 26.86% | 0.155 | 0.58% |

On these five metal views the largest change came from reflecting nearby objects. A test on painted interiors would exercise a different mix. These are image differences on one machine, with no claim about speed or perceptual thresholds.

### How much survives the movie?

The [bank crops](../../design_docs/screen_studies/cinema/serenity-loft-codec.webp) show two encodes of the **revised** model followed by the live image. Compare the edges of the vent, the narrow spacing between the pod ribs and the lip on the fin. The source RGBA hashes matched for all 864 frames across both exports. The score and Loft bundle also matched. The sheet uses FFmpeg to decode and WebP for display. The measurements below use Chrome 159 on Apple M4 Metal at 2400 × 1040, before any screenshot, WebP or display scaling.

The [player check](../../tools/loft-verify/serenity-loft-show.cjs) pauses the actual embedded movie and hands it back to the live 3D viewer. All four live frames matched their pre-encode hashes. Gain is the least-squares fit of the decoded horizontal and vertical luma differences to the live differences, with 1 for a perfect match. Error is mean absolute difference per RGB channel from 0 to 255. These measurements depend on the crop and decoder. A gain of 1 alone says nothing about a color shift or added noise.

| Frame | Crop | First gain | Final gain | First error | Final error |
| ---: | --- | ---: | ---: | ---: | ---: |
| 80 | Chamber | 0.802 | 0.802 | 1.17 | 1.17 |
| 252 | Throat | 0.778 | 0.864 | 2.39 | 2.09 |
| 492 | Whole frame | 0.783 | 0.889 | 2.50 | 2.13 |
| 492 | Glass | 0.788 | 0.890 | 5.22 | 4.20 |
| 492 | Hull | 0.768 | 0.918 | 6.05 | 4.30 |
| 492 | Pod | 0.723 | 0.913 | 3.26 | 2.43 |
| 492 | Neck | 0.704 | 0.837 | 5.40 | 4.41 |
| 492 | Fin | 0.809 | 0.914 | 8.27 | 6.35 |
| 528 | Neck | 0.930 | 0.974 | 4.04 | 3.27 |

The [exporter](../../tools/loft-verify/serenity-loft-film.cjs) keeps SVT-AV1 at preset 10, CRF 42, 4:2:0 and variance boost strength 4 with temporal filtering disabled. Fine glints were disappearing next to large areas of comparatively smooth paint. For seconds 6 to 13 it now uses variance boost curve 1 and octile 1 to favor the quietest part of a block. From 4 to 6 and 13 to 14 it uses curve 1 and octile 2. Other seconds retain the original settings. The MP4 grew from 14.76 to 23.89 MB. Losslessly grouping like bytes of the packed asset tables before compression saved 8.63 MB in the HTML, leaving a 99.09 MB standalone player.

All 864 presentation timestamps fell within one microsecond of the 48 Hz clock. Across the 11-second join the mean absolute change in 600 × 260 decoded gray was 7.55, against a median of 7.56 over the six steps on either side. Only the last three steps of the fade repeated exactly at that resolution.

To judge fine scoring, pause the film and use **Inspect frame in 3D** at **Film · 2400**. To judge a change to the filter, use the uncompressed live pixels and keep the camera, finish, grid and clock settings fixed.
