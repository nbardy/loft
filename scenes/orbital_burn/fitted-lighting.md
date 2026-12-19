# Lighting the fitted flight

## Cinema on the same mesh

[Cinema](cinema.loft) is the default for the [downloadable film and inspector](../../design_docs/screen_studies/serenity-loft.html). [Live](fitted.loft) covers continuous edits with baked transfer, local light volumes and multisample rasterization. Both read the same rest mesh, surface charts, lamps, [materials](fitted-finish.wgsl), [pose](fitted-mesh.wgsl), firefly clocks and lens. Both finish in [forward film](../../stdlib/engines/forward_film.loft). The camera name selects only a view. The 72 close-ups and the film all use Cinema.

Start with the [neck comparison](../../design_docs/screen_studies/serenity-closeups/index.html#compare-Neck). The earlier covers had very little change in slope across their faces. A bright source could illuminate almost the whole face at once, leaving the finish flat even where its scratches were visible. The [new blanks](airframe.js) roll through two pressed ribs. Hinge barrels, riveted cheek, lamp surround, pipe bridge and end guards cast shadows and appear in each other's reflections. At a distance the ribs break up the highlight when individual scratches are smaller than a pixel.

![The former panels, new panels under direct lighting, and new panels with full transport, at two scales](../../design_docs/screen_studies/cinema/serenity-cinema-neck.webp)

**Read across each row.** The first column is the earlier Live release. The middle one has the new steel, geometry and lights with the secondary paths switched off. The last column restores the diffuse and glossy returns from the same 128 samples. Look inside the dip above the latch, at the inner rim of each hatch and at the strip under the pipes. Much of the wider highlight comes from the shape of the metal and the angle of the direct light. The secondary paths fill recesses and reflect the nearby warm hardware.

### Transport

The schedule calls [`cinema_pathtrace`](../../stdlib/engines/cinema_pathtrace.loft). Its default sampler knows the [lantern example's](../smoke_cinema_pathtrace.loft) world and medium contract. It cannot infer a ship's triangle records, texture coordinates, moving parts or camera. Here `sample_mesh` binds those inputs and calls the [standard surface integrator](../../stdlib/engines/cinema_surface.wgsl). `print_mesh` consumes the linear film before the lens. The same hooks can host a different scene. No renderer-specific Rust branch is involved.

1. [Build once](../../stdlib/mesh/indexed_bvh.js) from the indexed mesh. Split independently moving groups before spatial binning. Preserve the three original vertex indices through the reorder. A position-only join loses the normal and chart at a crease. [Refit](../../stdlib/render/indexed_refit.wgsl) the moving leaves and their ancestors from the current GPU pose. For this hull the tree contains 641,236 triangles in 204,907 leaves. Its deepest leaf is at depth 29. Six ordered refit passes update 55,205 of 409,813 nodes. The packed tree uses 2,766,561 rows of 16 bytes, excluding capacity padding. The pose stays fixed through the exposure.
2. The [trace kernel](fitted-trace.wgsl) samples the subpixel position and pupil. [Closest hit](../../stdlib/render/indexed_bvh.wgsl) returns the barycentrics. [`rayFootprint`](fitted-world.wgsl) projects two ray offsets onto the triangle plane and solves for their displacements in the undeformed chart. The [alloy evaluator](../../stdlib/materials/rolled_alloy.wgsl) receives that footprint or the equivalent fragment derivatives in Live. Fine slopes that no longer resolve widen and orient the specular lobe through the eigenvectors of the slope covariance. The resulting normal and brush tangent follow the moving plate.
3. Trace a maximum of five vertices, including sheets. Use cosine sampling for diffuse and an anisotropic GGX distribution of visible normals for glossy continuation. After the third scattering opportunity, use Russian roulette with throughput compensation. A primary pane splits reflection and transmission. The parallel faces of a thin sheet restore the incident direction with a lateral shift, Fresnel loss and tinted attenuation. Opaque bars interrupt shadows through the canopy.
4. Keep the primary light, emission and visible background separate. Classify the rest by the first scattering event. [Accumulate](../../stdlib/render/cinema_accumulate.wgsl) diffuse and glossy moments and material guides. [Filter](../../stdlib/render/atrous_split.loft) the two returns at strides 1, 2, 4, 8 and 16. [Restore the material response](fitted-print.wgsl) and add the sharp primary term before lens, glare and display mapping. The direct glint on a screw never goes through the wavelet. **Show unfiltered paths** skips this filtering in the displayed result.
5. Reuse the sample history when switching the bounce masks or viewing raw light. Reset on motion, a clock change, geometry change or relight. The browser submits strips of at most 160 rows on the stationary full grid to bound individual WebGPU submissions. Native `--repeat open_exposure..expose_mesh=N` repeats only the exposure range. It does not replay the simulation, refit or final lens N times.

The original [lantern](../smoke_cinema_pathtrace.loft) keeps the default sampler and film. At 512 × 288 and 2.8125 s on this Mac it gave identical PNGs before and after the change at 8 and 24 samples. Repeating `sample_cinema..remember_camera=3` also matched prerolling `remember_camera=2` and submitting one final frame. Repeating the narrow range is useful on the ship because the simulation and moving mesh sit earlier in the graph.

### What the lights represent

The key has a finite angular radius. The [world shader](fitted-world.wgsl) evaluates a broad GGX response for the source and traces visibility to a sampled point on its disk. The long warm and cool reflections come from finite rectangular studio lights placed around the hull. They are art-directed lights in ship space and can be blocked by geometry. Each fitting also sees the nearby service lamp for its bay. Letting the light graze the bent steel changes the fraction of each panel that reflects it. Moving the sun at a fixed camera tests whether that response comes from shading.

This is a hybrid surface path tracer. The strip and disk responses approximate an area integral with a separate visibility sample. Cabin lights, plume and chamber emission have analytic terms. Secondary rays at the hot glass use a local bulb radiance estimate. The bore, individual coals and escaped sparks still use two depth-tested projections, each with four coverage samples. The hangar and orbit use procedural surroundings. A scratch can reflect a nearby bolt outside the screen. It cannot resolve every firefly as an independent light source through thick dispersive glass. The baked diffuse transfer and approximate light volume used by Live are excluded from the Cinema estimate.

### When a groove falls below a pixel

An ordinary filtered normal map loses the width of the reflection when two equal and opposite slopes cancel. In the [stock packer](../../stdlib/materials/pack_alloy.js) the mip levels retain the mean slope and a second moment. [Brush the steel](../../stdlib/materials/rolled_alloy.wgsl) in its original chart. Use the mean slope for the shading normal. Project the lost slope variance onto the tangent plane, with less variance along the length of the cut. Add that 2 × 2 covariance to the squared GGX widths, then use its principal directions for the new tangent and its eigenvalues for the widths. This is an approximation for the additional roughness. A sharp groove stays a groove in close-up and widens the reflected light in the wide shot.

[Check it on the GPU](../../tools/loft-verify/metal-rectangle.cjs) with `tools/gpu_lock.sh --gpu-burst node tools/loft-verify/metal-rectangle.cjs`. With opposite slopes of 0.1 and roughness 0.2, the mean normal became flat and the effective roughness reached 0.28503. The second test crossed a 4∶1 brush over a different grain at 33 angles from 0° to 180°. Reconstructing the covariance from the returned tangent and widths gave a maximum absolute component error of 1.73 × 10⁻⁹ against the analytic sum on this GPU. Dropping the mixed term would rotate the glint at oblique angles.

### Matched measurements

The reference is the 2400 × 1040 weathered shot at 10.25 seconds, Chrome 159 on Apple Metal 3. All comparisons below use lossless RGBA before WebP or video compression. Rendering ran on a shared machine. These results describe appearance and deterministic replay, with no wall-clock performance claim.

| Test | Observation |
| --- | --- |
| Same lens, turn the sun from Neck to Rake | Beauty changed at 68.07% of pixels by at least four RGB8 levels in one channel at eight samples. Base color, normal and roughness images each remained byte-identical at four samples. |
| Suppress one return on Neck | With eight samples, removing glossy light changed 56.63% of pixels by the same threshold. Removing diffuse light changed 6.06%. Removing both changed 62.98%. |
| Hold all else fixed at 128 samples | [Direct versus full](../../design_docs/screen_studies/serenity-closeups/index.html#light-Neck) changed 63.88% of all pixels and 93.59% of the hatches at x=1098, y=306, width=500, height=270. |
| Previous release to Cinema | The hatches' 10th, 50th and 90th luma percentiles moved from 11, 55 and 104 to 20, 67 and 153. The release change includes geometry, lighting and finish. |
| 24 versus 128 samples with the same finish | Mean absolute error per RGB8 channel was 0.70 on Neck and 0.92 on the hatches. These two exposures share a sample prefix. |
| Pull back to [Flight](../../design_docs/screen_studies/serenity-closeups/index.html#compare-Flight) | On the neck at x=1470, y=280, width=358, height=144, the same luma percentiles rose from 13, 42 and 93 to 21, 64 and 147. We computed luma with 0.2126 R + 0.7152 G + 0.0722 B on the display bytes. |
| [Direct versus full in flight](../../design_docs/screen_studies/serenity-closeups/index.html#light-Flight) | 80.34% of the neck crop crossed the four-level threshold. The mean change per channel was 6.04 for the lighting switch and 32.72 for the entire revision. The 24-sample movie input differed from the new 128-sample render by 1.52 in this crop and 0.46 over the frame. |
| Discard navigation history | The stationary first sample before and after motion matched exactly. Rebuilding eight samples from zero reproduced the progressive exposure. Extending, retracting and extending the landing gear restored the original pixels. |

**Native and browser agreement.** At the same 24 samples the mean absolute differences per RGB8 channel between native Loft and Chrome WebGPU were 0.00265 for Flight and 0.00375 for Neck. Of 2,496,000 pixels per view, 484 and 284 respectively changed by at least four levels in any channel. The largest single-channel differences were 80 on a fin and 59 at a canopy edge. These small regions matter for pixel comparisons. Use one backend for both sides of a material check. Two native 960 × 416 renders at 24 samples were byte-identical.

At 24 samples the split filter reduced mean absolute RGB8 error from 1.146 to 0.875 on Neck and from 1.505 to 1.158 on Seam against the 128-sample unfiltered image. RMS error fell from 3.138 to 2.357 and from 3.393 to 2.434 respectively.

A further run extended the Neck exposure through 512 samples to check how much that reference influenced the result. These are whole-frame errors in display RGB8 against the longer **unfiltered** exposure. Each row uses the same prefix. The 24-sample setting is the film budget while the hull fills the frame.

| Samples per pixel | Mean absolute error, raw | Mean absolute error, filtered | RMS error, raw | RMS error, filtered |
| ---: | ---: | ---: | ---: | ---: |
| 8 | 1.983 | 1.416 | 5.181 | 3.597 |
| 24 | 1.206 | 0.840 | 3.331 | 2.252 |
| 128 | 0.483 | 0.423 | 1.427 | 1.157 |
| 256 | 0.279 | 0.341 | 0.871 | 0.911 |

On the hatches the 24-sample filtered error was 1.082. At 256 samples the raw estimate is closer to this particular reference. Half of the reference paths already occur in the 256-sample image. Use **Show unfiltered paths** on a long exposure to inspect the last few isolated glints. A small average error can hide individual pixels that still change by more than 100 levels.

[Reproduce the captures](README.md#build-and-check-the-offline-viewer). The [gallery tool](../../tools/loft-verify/serenity-gallery.cjs) records the viewer hash, compiled graph, samples, raw RGBA hash and WebP hash. `--only Neck --convergence 128` additionally compares 1, 8, 24, 64 and 128 samples with the unfiltered 128-sample print and writes `out/fitted-loft/pixel-diff/Neck-errors.json`. Use `--only Neck --convergence 512` for the longer run. The measurement includes the display curve. The finite reference shares a sample prefix and carries its own noise. It can show convergence within this renderer.

---

## Live lighting and earlier measurements

Select **Live** for the controls and effects below. The archived measurements apply to the named forward releases, including their older geometry, camera counts and recordings.

## Coverage and draw order

[The schedule](fitted.loft) advances the swarm at 96 Hz. Both exposures use the same pose and particle positions. [The camera](fitted-view.wgsl) shifts the projection by (−0.25, −0.125) and (+0.25, +0.125) pixels. Each exposure has its own four-sample HDR and depth targets. MSAA resolves triangle coverage. The two projections also sample material detail at different positions.

Each exposure draws the sky, opaque hull, intake, resident coals, glazing, then escaped droplets and glass strikes. [The sprite shader](fitted-motes.wgsl) tests all four depth samples. Glazing attenuates the resident light already on the plate and writes depth. A droplet in front adds its light afterward. A nearer pane can still hide it.

[Forward film](../../stdlib/engines/forward_film.loft) averages the eight coverage samples in linear HDR before focus, glare and the display curve. The [jump](jump.wgsl) adds the pressure front, exhaust and streaks in display space.

## Checking which finish reaches the screen

Match **Neck** and **Rake** at 10.25 s. Follow the same bend through **Normals**, **Roughness** and **Beauty**. The changing highlight should reveal the steel grain, while the wear stays fixed. Check **Rex** for a small smooth catchlight against the textured brow. Both features travel through the same material dispatcher.

The [figures](miniatures.js) use 158 for the body, 159 for the limbs and 166 for smooth painted details. Code 160 belongs to blued steel. Sharing it used to replace the steel's base color, normal, tangent and roughness with the smooth finish while retaining the steel's metalness on the eyes. The [stock check](../../tools/loft-verify/serenity-stock.cjs) verifies that the figures have exclusive use of their three codes across the assembled airframe and gear.

Compared with `09c17a10`, only 6,912 vertex material IDs changed. All 53,590 steel vertices kept their original IDs. Rebuilding every table reproduced the same geometry, light transfer, stock, lamps and chamber. At 10.25 s, the following shares of uncompressed pixels changed by at least four RGB8 levels in one or more channels. These are whole-frame differences at 2400 × 1040 on Apple Metal, so a distant fitting can affect a small fraction of the image even when its entire finish changes.

| Camera | Beauty | Normals | Roughness |
| --- | ---: | ---: | ---: |
| Cover | 27.68% | 7.08% | 20.37% |
| Neck | 10.69% | 4.36% | 10.30% |
| Fin | 7.52% | 2.92% | 4.75% |
| Rivets | 2.90% | 0.89% | 2.21% |
| Rex | 2.00% | 1.21% | 1.73% |
| Flight | 2.18% | 0.70% | 2.13% |

In the 48 fps flight, 462 of 864 source frames changed. The first was frame 234 at 4.875 s. The last was frame 695 at 14.48 s. The other frames, the swarm replay and the stereo score matched the previous export byte for byte. At frame 492 the live **Flight** view matched the full frame sent to the encoder. The [movie comparison](#how-much-survives-the-movie) measures what happens after that step.

## Nearby surfaces

Select **Live** and open [Cover](../../design_docs/screen_studies/serenity-loft.html?view=Cover&cinema=0). Keep **Beauty** selected and switch **Full lighting** to **Skip local reflections**. Look at the metal around a screw and the underside of the hinge. Try **Skip local bounce** on the painted leaf. The two diagnostic channels show incoming radiance before the receiving material, compressed with `sqrt(L / (0.18 + L))`. A red reflection on blue paint can be faint in the finished image.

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

[Live](fitted.loft) uses the local field for nearby detail. Two mirrors reflecting each other and objects between individual grille slats can fall below the grid's resolution. Increasing MSAA cannot recover them. Switch to [Cinema](cinema.loft) to intersect the posed triangles at secondary hits. Both engines approximate the quartz as a thin sheet, so neither traces refraction through both walls of a thick curved vessel.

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
| Flight, neck | 1470, 280, 358, 144 | 7.67 | 10.22 |
| Flight, engine pod | 1340, 685, 234, 126 | 8.02 | 8.68 |
| Neck | 390, 349, 1310, 332 | 4.50 | 5.83 |
| Cover | 405, 300, 1100, 460 | 3.53 | 7.69 |
| Head | 555, 210, 1120, 446 | 6.13 | 7.88 |
| Shoulder | 536, 216, 1062, 310 | 10.52 | 9.02 |
| Fin | 415, 285, 1034, 333 | 5.29 | 4.60 |
| Cowl | 640, 240, 810, 474 | 2.65 | 2.57 |
| Ring | 655, 333, 678, 486 | 6.89 | 7.40 |
| Rivets | 610, 100, 730, 650 | 6.06 | 6.01 |
| Glass | 770, 277, 545, 386 | 8.15 | 9.03 |

The neck gained contrast at both distances. The shoulder and fin have lower contrast in these particular crops. The fraction above luma 230 fell from 2.16% to 1.18% on the shoulder and from 1.38% to 0.53% on the fin. Judge the shape of the highlight across the rolled seam and the individual fins in the vent. Added noise can raise these scores without improving a surface. **Rivets** retains its narrow bright reflection. In **Glass**, the percentage of the crop above 230 went from 5.14% to 5.15%.

### Isolating the local lighting

[Toggle the return on the same cover](../../design_docs/screen_studies/serenity-closeups/index.html#light-Cover). To separate the two terms, open **Live in Loft** and use **Skip local reflections** and **Skip local bounce** in turn. At full lighting the two baked diffuse bounces, direct emitters and sky all contribute alongside the local field. The toggles remove only the selected field contribution and restore distant illumination in those directions. They leave the light fixtures, exposure and geometry unchanged.

[Browser verification](../../tools/loft-verify/serenity-loft-check.cjs) measures the mean absolute RGB8 channel change over the whole frame. The percentages count pixels where at least one channel changed by four or more code values. Each comparison starts with both effects enabled. The first five rows come from that check. The remaining rows use the same measurements in the packaged offline player at 10.25 s, with **Weathered**, **Beauty** and **Film · 2400** selected.

| View | Skip reflection | Pixels | Skip diffuse | Pixels |
| --- | ---: | ---: | ---: | ---: |
| Cover | 3.665 | 23.91% | 0.288 | 0.57% |
| Head | 2.241 | 20.12% | 0.161 | 0.66% |
| Ridge | 2.781 | 21.27% | 0.129 | <0.01% |
| Scoop | 2.622 | 18.95% | 0.076 | 0.04% |
| Fin | 3.862 | 26.73% | 0.154 | 0.57% |
| Rivets | 3.432 | 27.36% | 0.165 | 0.02% |
| Neck | 2.620 | 19.95% | 0.216 | 0.90% |
| Flight | 1.325 | 9.74% | 0.065 | 0.30% |
| Glass | 1.463 | 11.47% | 0.087 | 0.64% |
| Deck | 0.993 | 7.57% | 0.173 | 0.38% |
| Wash | 1.309 | 12.68% | 0.246 | 1.30% |
| Rex | 0.958 | 6.77% | 0.324 | 1.72% |

Nearby reflections had the larger effect in every view. The extra diffuse light was easier to see on the painted figures than on the rivets. Both sides of each comparison kept the baked light, so these figures cannot tell us the value of removing a baked bounce. When the hull looks flat, first check that the material keeps its grain and roughness, then turn the camera to see what the surface can reflect.

### How much survives the movie?

The [bank crops](../../design_docs/screen_studies/cinema/serenity-loft-codec.webp) show the codec study from `b011a2fd`, before the steel and enamel correction. Compare the edges of the vent, the narrow spacing between the pod ribs and the lip on the fin. The source RGBA hashes matched for all 864 frames across both exports. The score and Loft bundle also matched. The sheet uses FFmpeg to decode and WebP for display. The measurements below use Chrome 159 on Apple M4 Metal at 2400 × 1040, before any screenshot, WebP or display scaling.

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

The [exporter](../../tools/loft-verify/serenity-loft-film.cjs) used SVT-AV1 at preset 10, CRF 42, 4:2:0 and variance boost strength 4 with temporal filtering disabled. Fine glints were disappearing next to large areas of comparatively smooth paint. For seconds 6 to 13 it used variance boost curve 1 and octile 1 to favor the quietest part of a block. From 4 to 6 and 13 to 14 it used curve 1 and octile 2. Other seconds retained the original settings. In that comparison the MP4 grew from 14.76 to 23.89 MB. Losslessly grouping like bytes of the packed asset tables before compression saved 8.63 MB in the HTML, leaving a 99.09 MB standalone player.

### Checking the steel and enamel revision

The earlier player at `dcd726b1` was 99.17 MB including the 23.93 MB movie. All 864 presentation timestamps fell within one microsecond of the 48 Hz clock. Across the 11-second join the mean absolute change in 600 × 260 decoded gray was 7.57, against a median of 7.59 over the six steps on either side. Only the last three steps of the fade repeated exactly at that resolution.

Chrome 159 opened the file offline and decoded all 66 camera thumbnails. Returning from the film to live 3D reproduced the original uncompressed pixels at frames 80, 252, 492 and 528. At frame 492, decoded gradient gain was 0.890 for the whole frame, 0.915 on the hull and 0.833 on the neck. The corresponding mean absolute RGB8 errors were 2.12, 4.32 and 4.45. At frame 528 the neck measured 0.969 and 3.29. The loss depends on framing and motion even with the same shader.

To judge fine scoring, pause the film and use **Inspect frame in 3D** at **Film · 2400**. To judge a change to the filter, use the uncompressed live pixels and keep the camera, finish, grid and clock settings fixed.
