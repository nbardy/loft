# Plumage and keratin for the crowned marsh heron

The dark overlap beneath a slate covert should read before its ivory shaft and barbs. The near wing in the USFWS photograph shows this hierarchy across broad, quiet vanes. The reference crop is x = 1140–1459, y = 930–1249 at the original 3504 × 2336 pixels. The physical dimensions below are authored for the character. [USFWS photograph](https://www.fws.gov/sites/default/files/banner_images/2021-10/FWS%20Great%20Blue%20Heron.JPG)

## Six rounds on Apple M4 Metal

1. The first 96 mm coverts had thick dark rims. At 1800 mm the outlines formed a grid, and the crest resembled a smaller flight feather.
2. Thinner lips and overlapping tapered tufts separated the crest from the wing. Plume specular drift still reached 2.54% at 1800 mm.
3. Bending whole feather tracts and bringing horn and scutes closer in luminance moved all eight wider photographs above the predicted 65% meso-energy floor.
4. Measuring the relief normal across a fixed 0.12 mm brought worst-case drift to 0.122%. Native crops still showed long uninterrupted runs of barbs.
5. Short lifted barb groups and individual scute side seams improved the macro views. The strongest 1–8 mm pigment edges exceeded the 0.22 reflectance budget.
6. Zipped areas now interrupt the bounded Gabor packets. Drawing pigment toward the local tract colour preserved the pale rachis and the sheen across the primary while softening the distant pattern.

## Final measurements

| Finish | Physical construction | 30–250 mm energy at 480 / 1800 mm (%) | 4× specular drift at 96 / 480 / 1800 mm (%) | 1–8 mm albedo span |
| --- | --- | ---: | ---: | ---: |
| Contour | Staggered 42 × 32 mm follicles. The surviving upper vane owns the shaft, fringe and shadow. | 83.34 / 87.39 | 0.011 / 0.073 / 0.020 | 0.188 |
| Plume | Curved 92–122 mm tufts with independently terminating translucent barbs. | 81.60 / 88.73 | 0.005 / 0.039 / 0.017 | 0.201 |
| Primary | Asymmetric 56 × 99 mm spacing, a tapered rachis up to 1.52 mm in radius, and notches following the barb back toward the shaft. | 74.10 / 81.25 | 0.011 / 0.014 / 0.005 | 0.177 |
| Keratin | Longitudinal horn fibres meet dusty, bowed 12 mm scutes across a shallow recessed seam. | 66.80 / 72.65 | <0.001 / 0.074 / 0.003 | 0.208 |

At 1200², the three views sample 0.080, 0.400 and 1.500 mm/pixel. Their 1536² relief bakes sample 0.078125, 0.390625 and 1.464844 mm/texel. An instrumented studio recorded pre-display linear Rec.709 luminance at 2⁻²⁰ increments. The FFT excludes 60 pixels per side, removes the Hann-weighted mean, applies a separable Hann window and divides band power by total non-DC power. Albedo span uses even extension of the interior 96 mm chart. Drift compares full-area means of the isolated base and coat reflection at 1200² and 300².

## Sheen and transmission

The contour’s 209 nm film has IOR 1.38 over keratin at 1.56. Its RGB Fresnel response shifts from (0.047, 0.046, 0.030) at V·H = 0.95 to (0.203, 0.232, 0.257) at 0.26. Removing the coat lowered native mean reflected luminance from 0.06292 to 0.05123. Rejected packet slope variance enters the fourth root of r⁴ + σ² once. Mean contour roughness rose from 0.4394 to 0.4410 at 4× minification. On the grazing-rake primary sphere, the GGX alpha-axis ratio is 3.57. Rotating its tangent 90° changed the direct specular image by 153.7% in integrated absolute difference relative to original energy.

Plume fringe scattering reaches weight 0.53 at a 2.8 mm radius. The wet horn tip reaches weight 0.235 at 4.9 mm under a 0.34 coat. In the marsh rig, mean transmitted luminance in the thick and thin wedge regions was **0.0404 → 0.0542** for plume and **0.0180 → 0.0308** for horn. Both returned zero at zero SSS weight. Halving and doubling the horn radius gave 0.0187 and 0.0436 at the thin region. The front-face masks use heights 18–35 and 55–74 mm above the floor.

The two smoke scenes use the rc17 binaries and warm render graphs under the 90-second GPU burst gate. Sweep specimens 0–3 over the three widths or light rigs 1, 0 and 3. The optional OpenPBR callback carries the film through both studios. Their default paths reproduced the rc17 granite and jade comparison sheets pixel for pixel.
