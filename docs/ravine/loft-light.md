[Ravine guide](README.md) · [Reference light transport](light.md) · [Stone](loft-stone.md) · [Plants](loft-flora.md)

# What Loft already knows about light

A sun patch has a cause at each scale. A hole in the canopy admits the beam. A moving branch divides it into frond-sized pieces. The rock receives those pieces on a tilted bed. An open seam hides some of the sky, and its wet lower lip reflects the rest. The leaf above it can be dark on the camera side and still glow from behind.

## 1. Recover the useful parts of earlier renderers

| Implementation | Actual measurement | What it buys |
|---|---|---|
| [Showcase](../../stdlib/lighting/patch_irradiance.wgsl) | 128 directions on the sphere. The sign of the cosine selects a side. A luminance-weighted direction survives the bake. The nearby lamp also gets 48 visibility tests. | A translucent leaf sees two environments. A view-dependent highlight can move across it. One luminance vector cannot distinguish a red opening on the left and a blue one on the right. |
| [North Shore v6 today](../../scenes/north_shore_v6/bake_light.wgsl) | Up to 48 traced directions at chart vertices and stem stations. Nine RGB coefficients for diffuse, 24 paired directional colours in RGB9E5, separate light visibility. Underwater rays can refract into air on their way to the donor. | A newly resolved normal can turn into differently coloured fill. The original underwater direction determines the receiver weight. The refracted ray selects the source. |
| [North Shore v7](../../scenes/north_shore_v7/north_shore_v7.loft) and [the other gorge](../../scenes/ravine_loft/ravine_loft.loft) | The first builds studied here used analytic canopy estimates. In the 03:40 local snapshot on 29 December both schedules bake a 384 × 480 atlas on load, reduce it, compute a return and gather separate bounce and opening textures. | A scene pays for the bake once. The local gorge grows the final flora after the bake, so its visibility estimate cannot include all final leaf triangles. Check the pass order before attributing a change to the light field. |
| [Ravine](light.md#1-canopy) | A static radiance volume with three coarser levels. Reflected colour and visible sky survive as distinct directional information. Close solar contacts, material horizons and the line integral through humid air remain separate queries. | A rock face, its neighbouring leaf and the air in front can respond differently to the same opening. The capture does not establish that every moving leaf changes the bake. |

The earlier comment that v6 lost direction describes an intermediate revision. [The subsequent RGB study](../../agent_notes/2026-12-28_north_shore_rgb.md) reduced mean absolute linear RGB error against Cinema on the orbit from 0.02903 to 0.01619 after 8 × 8 block averaging. Those figures measure agreement with another Loft renderer. They say little about a barren bank or the size of the opening.

The [Cedar Bend sampling study](../../agent_notes/2026-12-28_north_shore_clearing.md) measured a different effect. Changing the integrator reduced the RMS change in linear luminance between 16 and 32 samples from 0.014073 to 0.006706. The 32-sample means differed by just 0.000043. Preserve that estimator in Cinema. More camera samples in a raster scene address a different source of instability.

## 2. How Fern Bank reconstructs the light

[The schedule](../../scenes/fern_bank/main.loft) writes vertex positions once, then reads them from the solar map, volume, reflected view and primary camera. The first 5,588,736 vertices use 24 bytes each. Position remains three 32-bit floats. An integer identifies the material and specimen. Octahedral normal and leaf coordinates use two 16-bit components each. Another 6,992,640 [bank vertices](../../scenes/fern_bank/packed.wgsl) take 16 bytes each, with 20 bits per position component and a 22-bit tag. No camera-dependent plant cutout is needed.

### 2.1 From a triangle to a partially opaque cell

[Cover](../../scenes/fern_bank/transport.wgsl) measures triangle area A in squared cell units. Subdivide an edge into `r = clamp(ceil(1.46 × longest edge), 1, 12)` intervals. The triangle contains `r²` congruent pieces. Each contributes `max(1, round(8192 A / r²))` at its centroid. The integer sum removes write-order dependence. A second word selects the largest contribution with triangle ID as a tie breaker. This approximation keeps one representative orientation per cell. Crossed leaves in the same cell can lose one of their orientations.

For covered area a the opacity is `1 − exp(−ka)`, with k = 2.85 for solid surfaces and 1.02 for leaf geometry. The colour stored alongside it is premultiplied. A nearly transparent cell should contribute little radiance. The first gather sees the sky and the reflection of direct sunlight. The return pass evaluates that irradiance on the donor normal, modulates it by an approximate diffuse colour and adds it to the same opacity. A second gather sees both contributions. Incoming light is frozen between gathers.

### 2.2 Why the relative position of blockers matters

[The shared reducer](../../stdlib/lighting/ravine_canopy.wgsl) evaluates `A(1 − αB/2) + B(1 − αA/2)` on the twelve axial pairs of a 2 × 2 × 2 neighbourhood. This equals the mean of both traversal orders for each pair. The alpha channel is the probability of interception along the pair.

The older [mean-based reduction](../../stdlib/lighting/radiance_volume.wgsl) computes `m(2 − m.a)` for a block mean m. Four occupied sites always give 0.75 alpha by that rule. A solid plane occupies four sites, but catches four paths across the plane and just two in each parallel direction, or 8/12. The parity checkerboard catches all twelve. Both cases are included among the 256 masks in the [numeric probe](../../scenes/fern_bank/verify/README.md). The scorer traces all 24 directed paths, including the colour of the first site hit.

### 2.3 What a directional probe can and cannot represent

For an incoming colour L from direction w and receiver normal n, let `t = n·w`. The [quadrature](../../stdlib/lighting/directional_irradiance.wgsl) accumulates the average of

`L(w) [1 + 2t + 15/8 (t² − 1/3)]`.

This is the order-two projection of Lambertian irradiance divided by π. The 48 sample directions integrate products of this basis exactly. Trilinear interpolation precedes clamping. A constant field of 0.75 should remain 0.75 in every direction. A linear lobe scales by 2/3 and a trace-free quadratic by 1/4. [The test](../../tools/loft-verify/fern_bank.py) puts one case in each colour channel. Its largest observed RGB error was 1.27 × 10⁻⁷.

For [a broad reflection](../../stdlib/lighting/glossy_irradiance.wgsl), undo the two cosine factors and multiply band l by `exp(−l(l+1) σ²/2)`, with `σ ≈ 1.95 roughness²` radians. This recovers a broad sky opening. Nine coefficients have no information about a sharp image of a branch or the solar disk. Keep the direct microfacet response and the separate reflected camera for water.

[Surface shading](../../scenes/fern_bank/surface.wgsl) samples the two sides of leaf tissue at different positions. The solar comparison follows the geometric normal. The material and water film have independent slopes and roughness. Local horizon occlusion affects indirect diffuse light. At screen resolution the camera stores separate RGB fill so a contact shadow cannot remove an unrelated direct highlight.


## 3. Separate a change in brightness from a change in direction

Hold seed 17, all geometry, sun azimuth 153°, elevation 51°, the 58 mm lens, focus and display transform fixed. Aim at (−0.11, 0.66, 0.09) m from azimuth −25°, elevation 17°. The plane at focus is 1.79 m wide. Here directionality zero uses the probe mean for the diffuse and broad glossy queries. Directionality one uses both angular bands for both queries. The direct sun has its own map in both. This study uses the creek set, `subject=0`, and the earlier 2.67 m lighting setup described in the [scene guide](../../scenes/fern_bank/README.md).

On the 960 × 540 bank view, enabling both bands at the same exposure raised mean display luma by 7.088 codes. The direct-only pictures matched byte for byte. To remove the mean change I raised the scalar frame by 0.3376 stops. Mean display luma now agreed within 0.001/255 at 48.05. Compared with the angular frame, 30.62% of scalar pixels were darker by more than four codes and 30.73% were brighter by more than four. RMS RGB difference was 8.880/255. Look at the underside of the foreground joint, then at the top of the shield leaf. Matching exposure leaves the joint too light and the upward-facing wax too dark.

### 3.1 Is the fine detail noisy?

I compared nested, deterministic samples of the primary view with the 65-sample image for the same aperture. These are RMS differences in 8-bit display RGB computed from lossless PNGs. The reference includes the earlier samples. It is a practical convergence check, not an independent estimate of the true error.

| Samples | Pinhole | 13 mm pupil |
|---:|---:|---:|
| 1 | 8.001 | 8.466 |
| 5 | 2.663 | 3.728 |
| 9 | 2.285 | 2.724 |
| 17 | 2.104 | 2.093 |
| 33 | 0.870 | 1.264 |

The most visible changes occur where narrow leaflets, stem edges and moss cross a pixel. The first sample sits at pixel centre. Each subsequent group of four rotates an offset through all quadrants, giving exactly zero mean offset. Lens points occur in opposite pairs. [The camera](../../scenes/fern_bank/view.wgsl) translates the pupil and shears the projection so the focus plane stays fixed. [The image pass](../../scenes/fern_bank/water.wgsl) averages linear radiance in RGBA16F before the display transform. There is no sharpening pass. Repeating only the camera leaves the light field, shadow map and mirror resolution unchanged.

The stationary frame and the return from an 18° turn both reproduced the lossless image exactly. That rules out frame-dependent grain in this test. It cannot rule out aliasing under motion, unstable shadow comparisons, or variance in Cinema's separate path estimator.

The lossless data and 17-sample examples for this measurement are under `out/studies/fern-bank-20261229/{ablations,exposure}` in the local checkout, from the bank revision before the wide gorge. The JSON beside the images records the lens and every override.


### 3.2 A circular lens that sampled an ellipse

The close view of the rock orchid put a much larger demand on the lens. A bright frond behind the focused plane broke into several recognizable outlines. A dimmer frame could hide those outlines but the problem would still be there.

For each point `(x,y)` of a unit-radius lens, form the empirical matrix `C = mean([x,y]ᵀ[x,y])`. A uniform disk has `C = I/4`. In the original pattern, point pairs cancelled the mean. However the squared radius advanced by .754877666 modulo one while orientation modulo half a turn advanced by `2.39996323/π ≈ .763932`. The slow difference locked orientation to radius over the first few dozen samples. At 17 samples the standard-deviation ratio `√(λmax/λmin)` was 1.458. The trace was .369 against the expected .5.

[The revised pupil](../../scenes/fern_bank/view.wgsl) takes the first point at the centre. For quartet `j`, start at

- `r² = fract(.73708244 + .68648390 j)`
- `θ = π/2 (.074 + fract(.57565501 j))`
- `p = r (cos θ, sin θ)`

and use all four quarter turns. Their sum is zero and their outer products sum to `2r² I`. Swapping opposite points in selected groups reduces correlation with the separate pixel offsets. The covariance stays isotropic for `1+4m` samples. This statement does not imply that a small finite set reproduces the whole blur disk.

A defocused straight edge has an analytic profile. The fraction of the disk left of a chord at normalised distance `x` is

`F(x) = 1/2 + (asin x + x√(1−x²))/π`.

For each edge angle project and sort the pupil points. At position `xᵢ` compare this integral to `(i+1/2)/N` for zero-based `i`. The largest absolute discrepancy plus `1/(2N)` is the maximum step error, including both sides of each jump. I chose the increments by minimising a combination of trace error, RMS and maximum chord error across counts 5, 9, …, 513 on 13 directions in a quadrant. The search used 8,192 candidate triples from fractional multiples of `(√2,√3,√5)`, retaining initial squared radii between .573 and .745. Scores below use 128 directions in a half turn.

| Samples | Old maximum chord error | New maximum chord error | Old RGB RMS | New RGB RMS |
|---:|---:|---:|---:|---:|
| 17 | 21.62% | 14.59% | 7.809 | 5.519 |
| 33 | 18.11% | 8.49% | 6.022 | 3.909 |
| 65 | 11.95% | 5.67% | 4.636 | 2.872 |
| 129 | 6.46% | 3.81% | 3.009 | 2.194 |

The image test used the very same plant and 720 × 480 camera at both settings. Focus width .354 m, aim (.036, .962, 1.511) m, yaw 58.3°, elevation 3°, lens 92 mm, pupil diameter 31 mm. Sun yaw −58°, elevation 76°, sky 1.41. The separate 257-sample reference uses the centre and a Fermat spiral with `r²=(i−.5)/256` and `θ=2.39996323(i−.351)` for `i=1…256`. It changes the lens pattern while retaining the pixel offsets. This still has quadrature and half-float accumulation error. Even at 257 samples the two sequences differ by 1.643 display codes RMS.

Lossless images live under `pupil-before` and `pupil-after` in the study directory, with the spiral in `pupil-after/ref.png`. The test scene preceded the final planting. The analytic edge profile is an independent check of sampling efficiency. The orchid comparison only measures this shot.
