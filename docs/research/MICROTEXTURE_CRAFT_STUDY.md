# Microtexture at the scale of a pixel

## Photographic brief

In the first lava photograph a single orange opening passes under a lip. Folded blue-black skin occupies the dark mass, torn burgundy undersides the middle values, and the narrow yellow core carries the light. The daylight photograph supplies a second constraint. Cold crust must still have a shape when its only bright feature is a reflection of sky.

On the stream boulder, look where the green cap gives way to a wet, dark face. Keep a substantial area of exposed stone in shadow. A softer middle band carries mineral body colour. Sky should pick out just a few cleavage planes. Read the ochre-green edge against the face before looking for individual grains.

On the cedar snag, follow one raised strip down the bole. Its silver edge catches a canopy opening, the damp inner wood is cinnamon, and the slot below falls almost black. Most of the shaded flank should be quiet. Cross-breaks belong to individual strips and end at their margins.

The camera looks slightly across the relief. The light is an overcast hemisphere with a broad opening to the upper left and a dark lower hemisphere. The melt emits its own light. A wet facet reflects the sky, while a lifted cedar edge exposes pale wood to the canopy opening. Keep roughly two fifths of each frame comparatively quiet. The four references have no scale bar. The scene sets its own millimetre scale.

## Before rendering

A 4 m / 1024 atlas samples every 3.90625 mm. Even an ideal reconstruction loses periods shorter than 7.8125 mm. At 96 mm / 1200 the pitch is 0.080 mm, giving 62.5 pixels per 5 mm, 12.5 per millimetre and 2.5 per 0.2 mm. Expect the shortest band to have attenuated contrast even at the hero resolution. At 300 pixels across it should contribute to the specular width. It should disappear as a visible line.

The visual test is whether a crack bends the little glass ropes on both sides, a glint stays confined to a crystal, and a bark break terminates the fibres it cuts. The technical test is to inspect the full photograph beside the full render, then look at unresized pixels and at a minified render.

## A fracture graph in physical coordinates

A material point has an undeformed coordinate, a deformation, a history of damage, and an exposed layer. In that order, each stage restricts what the next one can change. Adobe's Designer demonstration takes a shape border, dilates it into a damage mask, subtracts crystal-shaped damage, and uses warp and slope blur to affect particular edges. The translation here is to carry a signed opening distance, subtract local damage in the deformed chart, then use the surviving skin for height, pigment and optical properties. Separate response widths let a thin hot underside remain visible beyond the bevel. [Adobe, *Creating edge damage*](https://www.adobe.com/learn/substance-3d-designer/web/create-edge-damage)

| Surface | Parent form and damage | Detail at 0.2–5 mm | Optical response |
|---|---|---|---|
| Torn volcanic glass | Resolve the velocity direction and its transverse axis. Stretch in this frame, shear with the stress gradient, locally roll the sheet and displace its two sides across a fault. Reuse the resulting coordinates for both banks of a tensile opening. | Directional excursions of the same stress field narrow into vesicles. The opening splits around surviving rafts. Creases carry successively shorter splinters. Triangles sharing edge heights change cleavage angle. Bounded Gabor packets end on the thin drawing lines. | A purple-black lid has nominal perceptual roughness 0.08–0.22. A fractured dust patch has 0.78–0.92. Rejected slope variance can broaden either. Cooler entrained threads suppress green radiance within the hot layer. The emission ramp is an artistic RGB temperature ordering. |
| Wet gneiss / granite | An oblique section through a three-dimensional grain field follows bent foliation. Neighbouring mineral sites compete for all the available volume. An uphill-facing shoulder favors growth. Downward streaks, recesses and the supplied water availability govern wetness. | The closest two sites carry their own grades and planes. Blend them over the footprint at their bisector. Distinct plane tilts, feldspar steps, pockets of erosion and an irregular crust share the grain relief. | Dark biotite and pale feldspar flank brighter quartz. Quartz uses the OpenPBR subsurface angular marginal. Iron stain absorbs blue and green. Wet interstices darken beneath a dielectric coat with IOR 1.333. Lichen interrupts that film. |
| Shredded cedar | The surface chart measures circumferential and axial distances. A wandering deep split exposes a flank. A field of axial bundle strength confines each delamination. A transverse break cuts a ragged wedge where that bundle weakens. | Smaller bundles follow their parents. A retreating tip terminates different fibre lengths. Short, localized packets and a warped octave cascade put fine irregular grooves within a single raised strip. | The raised weathered rind carries pale fibres, while the damp inner bast retains a warm cinnamon body colour. Deep slots lose sky visibility. Small deposits of pale lichen dust favour exposed rind. |

The Gabor kernel gives the fine line a controllable direction and wavelength. We evaluate a signed atom in each neighbouring bin with a hashed center and taper its influence within one bin radius. Unequal physical axis lengths stretch the envelope and the carrier together. This adaptation uses one impulse per bin. Lagae et al. derive a sparse stochastic convolution and its spectrum. [Lagae et al., *Procedural Noise Using Sparse Gabor Convolution*](https://graphics.cs.kuleuven.be/publications/LLDD09PNSGC/LLDD09PNSGC_paper.pdf)

A crystal glints when its exposed normal reflects a bright part of the environment into the camera. Yan et al. integrate the distribution of normals in a pixel footprint. Chermain et al. construct local normal distributions from a dictionary of one-dimensional marginals. Both explain why assigning a white random hash to a flake fails under a change of lighting. Here resolved grains have explicit stable faces. A broad sky opening illuminates them through the BRDF. Unresolved relief contributes a slope-width estimate. This approximation cannot reproduce a multimodal subpixel glint distribution or spatial transport inside an individual quartz grain. [Yan et al., *Rendering Glints on High-Resolution Normal-Mapped Specular Surfaces*](https://rgl.epfl.ch/publications/Yan2014Rendering) · [Chermain et al., *Procedural Physically Based BRDF for Real-Time Rendering of Glints*](https://igg.unistra.fr/People/chermain/assets/pdf/Chermain2020Procedural.pdf)

## Resolving a shrinking footprint

Pass the worst pixel-axis pitch in metres. The material measures the derivatives of each deformed chart in the fragment shader. If the caller asks for a wider footprint, scale the chart derivatives proportionately. For nominal frequency in cycles per pixel, use full amplitude through 0.25, fade with a cubic smoothstep and reach zero at 0.5. A threshold with intrinsic bevel half-width b uses at least half of fwidth of its input as its transition half-width. These filters approximate coverage. Nonlinear masking and first-hit visibility still introduce frequencies beyond the filtered lattice bands.

For the residual relief, let the local height in mm be A times signed quintic lattice noise at q. A pixel-axis height differential is the sum of A times the dot product of the analytic lattice gradient with the corresponding chart differential and the noise value times the amplitude differential. Differentiate both terms at fixed LOD. Rotate the chart and both differentials, raise frequency by 1.97 and reduce height amplitude by 0.48 for each of four overlapping bands. A 1.6 mm base band reaches 0.209 mm. Use the dual surface tangents to convert the two height differentials into one tangential slope, including on an oblique rock face. [Repository derivative and filtering derivations](PROCEDURAL_NOISE_AND_MICROTEXTURE_STUDY.md)

For independent signed uniform lattice corners, the expected per-axis gradient variance of the interpolant is 3620/4851. The factors are the variance of a difference of two corners (2/3), the phase average of the squared quintic derivative (10/7) and the sum of the two transverse interpolation weights squared, averaged over the cell (181/231). For a chart Jacobian J in cycles per physical mm, the mean per-axis slope variance is therefore (1810/4851) A² times the squared Frobenius norm of J. Compute that norm in the surface metric from the two screen-to-surface tangents. Keep weight w on the resolved height and accumulate the nominal variance times (1 − w²) in the unresolved band. The independence assumption makes this an ensemble estimate. A particular warped grain can deviate substantially.

OpenPBR squares perceptual roughness r to obtain the GGX slope-width parameter. Combining that width and the estimated missing RMS slope in quadrature gives a new perceptual roughness of min(1, (r⁴ + variance)^(1/4)). This is a finite-band width match. An untruncated GGX distribution has no finite slope second moment. Thin material boundaries may also cover multiple optical lobes inside one pixel.

## What runs in Loft

The three fragment-stage functions in [micro_craft.loft](../../stdlib/textures/micro_craft.loft) expose the same return record. Base colour and emission are linear RGB. Height is metres. Lava and bark return chart-local normals with positive Z pointing out. Granite returns an object-space normal. Granite takes object-space position with Y up and a unit geometric normal. Cedar takes **metres** of unwrapped circumference and bole height. Mesh UV in the range 0–1 needs its physical metric before this call. For lava, keep the position origin local to a coherent flow patch when supplying a spatially varying flow. The scene includes all three functions through their public Loft signatures.

1. Draw the height of a 128 mm patch into a 1536² floating-point target. At 0.0833 mm per texel the 96 mm photograph has a 16 mm border for parallax and nearby horizon queries. Request a 0.17 mm footprint for the intersection surface. The closest detail is reconstructed during shading.
2. Bake four maximum elevation slopes per texel from that height. Each of four directions uses ten distances growing geometrically from 2 to 250 texels, about 0.17–20.8 mm. The source texel and neighbouring elevations give the visibility of the fissure floor to an extended light. At the outer border the field clamps.
3. Intersect the relief from front to back and refine the first bracket. At the hit, re-evaluate the material with its current footprint. Combine the OpenPBR EON diffuse, GGX reflection, quartz angular marginal and water coat under the overcast environment. Use 24 deterministic quadrature points per active lobe and four rotated subpixel positions. The visibility varies with each incident direction. The swapchain encodes the linear result for display. [Smoke scene](../../scenes/smoke_micro_craft.loft) · [OpenPBR implementation](../../stdlib/materials/openpbr.wgsl)

The two RGBA16F targets occupy 36 MiB together. Each bake visits 2,359,296 texels. A 1200² photograph evaluates 5,760,000 subpixel positions. Each evaluates the central material plus four coarse-height neighbours. The residual band supplies its own analytic slope at the centre. These two authored draws bake the selected specimen per frame so a live material change updates both targets. The OpenPBR DFG is a separate on-load bake. The scene contains no photographic texture, image loader or learned material. A renderer integrating the evaluators can cache fixed height and visibility independently of pixel-scale shading. First-hit height and local scattering set limits on deep undercuts, multiple scattering inside crystals and genuinely detached cedar fibres.

## What to reject at review

- **Round vesicles stamped onto rubber.** Trace either side of an opening into neighbouring ropes and along the advancing flow. Independent circular holes fail this test.
- **Smooth wax between decorative marks.** Follow an exposed patch into the reflected sky. It needs a material-specific angular response and a bounded spectrum of normals all the way to the camera pitch.
- **Diamond or comb hatching.** Follow several adjacent fibres to their ends. Ends that align in rows, fixed widths and identical crosscuts reveal a stamping process.
- **Spot-coloured mineral noise.** Moving the light should move the glint while leaving the grain and its iron stain in place. Shared cleavage planes and angular boundaries must be visible.
- **A fixed atlas passed off as macro detail.** State metres per texel, metres per pixel and shortest retained band. Downsample in linear light for a resolution comparison.
- **A fitted reference presented as a native macro photograph.** Include the source crop dimensions and unscaled source pixels. Upsampling a distant trunk cannot reveal its physical fibre width.

## What changed on the comparison plate

| Capture | Native-pixel finding | Change carried forward |
|---|---|---|
| First render | Smooth marbling dominated the opening. Cedar terminated in blunt rectangular tabs. | Split the lava bank into rafts and narrow tears. Replace the row of slats with continuous longitudinal strain and a separate cross-break field. |
| Revision 1 | The cedar ends split and the lava showed a hot underside. The cold glass and the rock coat still contained abrupt changes in reflected light. | Give each optical lobe a fixed set of environment samples and separate the lifted layer from its damp substrate. |
| Revision 2 | Fibres had finer ridges, but grazing highlights exposed stairs. Sage patches were hard to distinguish from the stone in grayscale. | Add analytic sub-mm relief and strengthen the link from shoulder slope to the growth mask. |
| Revision 3 | Angular faces broke up the glass reflection. Several bright openings of similar width competed at the corners. | Integrate four positions per pixel. Retain the dark fracture face beside the lichen and thin contours in the melt. |
| Revision 4 | One connected opening now crosses the square. The cedar has a pale splitting flank alongside the darker bast. | Widen the spacing of major breakouts, stabilize the dust chart across material boundaries and let the exposed face carry longer silver fibres. |

A separate normal-channel check isolated dark dashes on the cedar. Taking a second screen derivative of footprint-dependent coarse height made the highlights alternate across pixel quads. A symmetric difference across the pixel removed the dashes while retaining the analytic residual slope. The final captures include this correction, short attached tip fibres, powder on the basalt and chipped pigment in the lichen.

The lava gives the closest large-scale match. Its molten threads remain smoother than the splinter-filled openings in the photograph. The rock shows the contrast between a water-dark fracture and a lichen-covered shoulder. The photograph contains a thicker, softer moss canopy. The cedar still has a more continuous outer sheet than the shredded photographed snag. At 1:1, a heightfield shows the split face of the wood and loses the silhouettes of individual free fibres.

The 1358 × 2920 comparison has three material rows and two columns. Every upper-left tile is a reference crop fitted for comparison. The lower strips preserve original source and render pixels. Source rectangles below use top-left origin and exclusive right/bottom coordinates.

| Material | Reference | Source rectangle | Native pixels |
|---|---|---|---|
| Lava | uploaded_media_2_1796118092051.webp | (137, 0) to (629, 492) | 492 × 492 |
| Rock | ref2.webp | (155, 237) to (303, 385) | 148 × 148 |
| Cedar | ref4.webp | (695, 850) to (778, 933) | 83 × 83 |

The second lava photograph guided the shape of the reflected daylight on cold crust. The forest crops support comparisons of colour, orientation, surface cover and broad cracks. Neither resolves a calibrated 0.2 mm detail or identifies mineral species. The procedural specimens are hypotheses about those features.

### Resolution check

A separate 300² render has a pitch of 0.320 mm. Its 0.2 mm carrier is beyond Nyquist. For comparison, decode the 1200² PNG to linear light, average each 4 × 4 block, encode once to sRGB and subtract from the native 300² PNG. Errors below are 8-bit code levels, calculated before WebP encoding. Mean signed shift stays within 2.4 code levels in every channel. Individual pixel differences are larger along the lava lips and wet cleft, where changing the footprint changes both coverage and reflected light.

| Material | Mean signed difference, RGB | Mean absolute difference, all channels | Measured baked height range, mm |
|---|---|---:|---:|
| Lava | +0.79, −1.75, +1.69 | 13.84 | −0.70 to +7.31 |
| Rock | +1.18, +1.10, +2.35 | 12.80 | −9.34 to +17.78 |
| Cedar | +1.18, +0.87, +0.84 | 9.17 | −11.01 to +8.60 |

The height ranges cover the full overscanned bake of each selected specimen. All fit inside the scene's −14 to +19 mm ray slab. The roughness readback on the lava patch spans 0.082 to 1.000 after filtering, with a median of 0.224. The upper tail includes unresolved steep folds. These measurements describe this camera and authored patch.

### Reproduce the three photographs

From the checkout root, the existing lab binaries can validate the pass graph and generate the source stills. Output PNGs preserve the values for the resolution test. The delivered stills and plate are WebP at quality 95, method 6.

```sh
lab=/Users/nicholasbardy/git/_wt/loft-v1-rc/target/lab
scene=scenes/smoke_micro_craft.loft
"$lab/loft" check "$scene"
"$lab/loft-tools" inspect "$scene" --json
for pair in 0:lava 1:granite 2:bark; do
    "$lab/loft" render "$scene" --size 1200x1200 --live "specimen=${pair%:*}" \
        --out "/tmp/micro_${pair#*:}_1x1.png"
    cwebp -quiet -q 95 -m 6 "/tmp/micro_${pair#*:}_1x1.png" -o "/tmp/micro_${pair#*:}_1x1.webp"
done
```
