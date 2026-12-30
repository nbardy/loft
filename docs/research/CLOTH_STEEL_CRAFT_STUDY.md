# Woven cloth, hide and forged scythe steel

At sleeve distance the linen should read through the weight of the fold. The indigo collar should hold a narrow gold line, the harness should show where a stitch sinks into its groove, and the scythe should catch a continuous highlight along its hone. The darker field around the crescent is the anvil backing of the flat specimen.

## Finish decisions

| Finish | Physical and optical calibration |
| --- | --- |
| Linen | The 0.84 × 0.69 mm warp and weft alternate sheds. Slubs widen individual yarns along their length. A sagging weft follows the hanging folds. Wicking darkens the lower hem and takes dielectric roughness from about 0.78 to 0.65. A warm Zeltner fibre lobe uses weight 0.26 and roughness 0.59. |
| Silk | A 2/1 twill uses 0.38 × 0.34 mm yarn spacing. The indigo ground has anisotropy 0.76 and zero metalness. Two laid gold cords follow the wave, with a transverse binding about every 4.7 mm. Cord coverage controls the raised height, gold reflectance and metalness. The cord tangent follows the embroidery. |
| Hide | Two straps cross a folded, pebbled backing. Recessed saddle seams carry slanted waxed-linen stitches on a 5.4 mm pitch. The burnished lips carry up to 0.43 coat at 0.27 coat roughness. Fatigue creases interrupt that coat and expose a lighter, rougher surface. |
| Steel | Finite hammer contacts recess the fire scale. A shallow fuller leads into a satin ground face with directional scratches. Across the 96 mm chart the fully covered spine measured 0.510–0.576 roughness. The finely nicked hone measured 0.137–0.180 at metalness 1. The grind angle varies along the crescent while its narrow outer land holds its own angle. |

## Scale and reflection

Each cell is a separate 1200² photograph of the same chart origin. The 96, 480 and 1800 mm fields sample 0.080, 0.400 and 1.500 mm/pixel. The 1536² relief bake spans 1.25 field widths, giving 0.078125, 0.390625 and 1.464844 mm/texel. The shared studio supplies displacement, horizon visibility, exposure and sampling.

| Finish | 30–250 mm power, 480 / 1800 mm (%) | 1–8 mm power, 96 / 480 / 1800 mm (%) | 4× specular drift, 96 / 480 / 1800 mm (%) |
| --- | ---: | ---: | ---: |
| Slubbed marsh linen | 69.76 / 74.83 | 18.30 / 3.12 / 0.06 | 0.003 / 0.240 / 0.000 |
| Embroidered indigo silk | 66.77 / 86.88 | 55.98 / 21.15 / 4.49 | 0.008 / 0.139 / 0.041 |
| Oiled hide straps | 66.25 / 83.95 | 34.27 / 20.98 / 5.54 | 0.003 / 0.053 / 0.033 |
| Forged crescent steel | 76.93 / 68.55 | 9.07 / 8.04 / 6.62 | 0.016 / 0.008 / 0.058 |

For image power, decode the lossless photographs to linear Rec.709 luminance, inset 60 pixels, remove the Hann-weighted mean and apply a separable Hann window. Divide radial FFT power in each band by all non-DC power. For reflection, isolate the studio’s GGX, coat and fibre sheen at the displaced hit before exposure and tone mapping. Pack luminance at a step of 2⁻²⁰ and compare whole-image area means from independent 1200² and 300² renders at each physical width.

In the unlit 96 mm base-colour probe, 1st–99th percentile spans of the 1–8 mm band on the four substrates were 0.068 / 0.021 / 0.111 / 0.033. The reconstruction uses an even extension of the same interior crop. For silk and steel, the substrate mask excludes points within 8 mm of an optical boundary. Including the gold cord or the polished metal boundary raises the corresponding full-field spans to 0.374 / 0.512.

## Six Metal rounds

1. An equal-height yarn crossing looked like a grid. The first series of hide strips read as parallel rails, and the entire steel bevel caught white.
2. Two crossing straps and a separate hone established the harness and crescent. Hide still put only 39.45% of mid-view power in the meso band.
3. Opposing sheds gave the linen a visible overpass. Merging strap heights at the overlap and broadening flex wear brought hide to 66.70% at 480 mm. Hammer glints pulled steel down to 33.84%.
4. Shallower hammer contacts restored the dark spine. Rigidly registering each swatch across the 3D fixture brought its landmark onto both sphere and ridge. Steel reached 69.52% at 480 mm and 62.22% at 1800 mm.
5. A wider satin land let the reflector travel along the grind. Steel reached 76.94% and 70.87%. At scene width the backing still competed with the cutting edge.
6. Lowering the backing relief and reflectance variation left the long highlight visible against a quieter field. The other three recipes retained their fifth-round appearance.

The 12° marsh sun separates the linen rim from the face. Under the Pixar three-point rig the silk carries a broad directional highlight beneath the gold. The 14° rake catches stitch lips and the polished land as it crosses the bevel. Each rig uses the stock grey floor. At fixed exposure, removing linen sheen, isotropizing the silk ground, removing hide coat and roughening the hone to 0.54 gave whole-image RMS changes of 0.0059 / 0.0029 / 0.0024 / 0.0109 in three-point linearized display luminance. All four surfaces are opaque. At 1:1, the stock three-point integrator shows steps in the softbox reflection on the sphere. The flat plate resolves the weave and grind marks more clearly.

## Native references and reproduction

For yarn crossings and leather grain, compare the unresized rectangle [1880,2180) × [1920,2220) in each 4K albedo photograph with the central [495,705) × [495,705) crop of each render. The linen image shows intermittent thick yarns, and the leather image shows fine creases breaking up the broader grain. The earlier 768² Heron hero also supplied two composition references, the crescent at [218,490) × [22,242) and collar at [258,458) × [270,490). [Poly Haven Rough Linen](https://polyhaven.com/a/rough_linen) · [Poly Haven Brown Leather](https://polyhaven.com/a/brown_leather)

Use the supplied rc18 binaries. Check both smoke scenes with `loft check`, then use `agent-build --gpu-burst` with `WGPU_BACKEND=metal` and a warm `loft-tools run` sheet. Sweep `specimen` from 0 through 3, `width_mm` over 96 / 480 / 1800, and `light_rig` over 1 / 2 / 3. The five sRGB WebPs are in the external study directory with lossless sheets, render graphs, measurements and native crops under `evidence/`. With the default surface response, both studios reproduced the rc18 jade control sheets pixel for pixel.

Both smoke scenes passed `loft check`. Earley and llguidance accepted all five edited Loft files. Comparing the final checkout with the verified foliage fixture tree gave 678 identical fixtures and 11 freshly checked fixtures, covering all 689 expected outcomes.
