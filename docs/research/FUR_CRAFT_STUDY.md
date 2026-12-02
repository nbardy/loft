# Shaggy fur and groom locks

At 96 mm, individual guard hairs cross a darker lock and fork near its end. At 480 mm, the lock joins a group with a common direction of fall. At 1800 mm, shadowed partings carry the shape. The reference is Roy Wood’s muskox shoulder, crop [715,895) × [42,222) in the 900 × 637 original. Pale fibres cross shorter dark ones at uneven angles. [NPS photograph](https://www.nps.gov/bela/learn/nature/images/Muskox2_1.jpg) · [NPS description of the two coats](https://www.nps.gov/bela/learn/nature/muskox.htm)

## Final measurements on Apple M4 Metal

| Finish | 30–250 mm power at 480 mm | At 1800 mm | 1–8 mm albedo span | 4× specular drift (%) at 96 / 480 / 1800 mm |
| --- | ---: | ---: | ---: | --- |
| Matted pelt | 77.46% | 78.46% | 0.197 | 0.175 / 0.084 / 0.009 |
| Soft undercoat | 78.67% | 77.49% | 0.150 | 0.005 / 0.028 / 0.004 |
| Wet mud-tipped locks | 69.08% | 69.23% | 0.126 | 0.342 / 0.125 / 0.006 |
| Bleached mane | 79.83% | 75.03% | 0.202 | 0.174 / 0.179 / 0.009 |

The 1200² photographs sample 0.080, 0.400 and 1.500 mm/pixel. The 1536² overscan bake samples 0.0781, 0.3906 and 1.4648 mm/texel. For the FFT, decode lossless sRGB to linear Rec.709 luminance, inset 5%, remove the Hann-weighted mean and apply the separable Hann window. Divide radial band power by all resolved non-DC power. Albedo span is the full peak-to-peak difference after isolating 1–8 mm on the mirrored, inset 96 mm pigment chart.

The specular instrument reads base-plus-coat reflection before tone mapping, keeping the studio rays, horizons, source cards and strata. Compare area means at 1200² and 300² over the same square, relative to the native mean. The 24-bit linear readback resolves 2⁻²⁰. Native means range from 0.0246 to 0.0447.

## Sheen and transmission

The pelt layers 30–118 mm tapered locks over a continuous bed. Its Marschner-like sheen approximates two lobes spatially. Adjacent fibre groups tilt up to ±4.6° along the groom, with perceptual roughness 0.46–0.54. The mane reaches ±5.3°. On the sphere under the 14° rake, disabling anisotropy changes display-linear luminance by 0.0113 RMS for the pelt and 0.0143 for the mane. Removing coat from the hem gives 0.0104 RMS at fixed base roughness. At 96 mm, the 5th–95th roughness percentiles are 0.205–0.246 on bare wet shafts and 0.768–0.855 on silt-covered tips.

Under the marsh sun, measure transmitted linear luminance on the front wedge within 12 mm of centre, at heights 65–73 mm and 32–40 mm. The mane’s 3.4 mm radius gives **0.02501 / 0.01342** in the thin and thick regions. Half radius gives 0.01778 / 0.00710 and double gives 0.03015 / 0.01981. The undercoat’s 2.3 mm radius gives 0.00418 / 0.00043. Both zero-SSS controls read zero throughout. The sphere shows reflected rim light. Through-thickness transmission is modeled on the wedge.

## Six shaded rounds after clay

Each Metal round covered all twelve cells. Review used the central 180² pixels at 1:1, quarter-size plates and grayscale. Cell widths were 720, 800, 960, 1200, 1200 and 1200 pixels.

1. The wet hem broke into white flashes. Its wider views retained only 55.1% / 56.1% meso power.
2. Irregular partings and water IOR 1.34 recovered the hem budget. Far-view specular drift reached 1.96% on the mane.
3. A fixed 0.12 mm slope measurement stabilized wet highlights. Independently bent guard hairs crossed the pelt.
4. Sharing cuticle tilt across 6.8 mm bundles stabilized the mane. Short crimp separated wool from the flank.
5. A groove opening near each tip clarified overlaps. Isolated guards still had a 0.344 pigment span on the pelt.
6. Mixing visible guards with underlying pile colour retained the relief and brought every fabric span below 0.21. At the widest framing the groom retains a regular direction of fall. Silhouette breakup belongs to the character geometry.

Both smoke scenes pass `loft check`. The static check passed all 689 expected Earley and llguidance outcomes. The external study’s `evidence/` directory contains the warm graphs, native crops and controls. All five WebPs use sRGB, quality 95 and method 6.
