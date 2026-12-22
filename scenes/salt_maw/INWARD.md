# Inward

[Compare both details](../../out/sandworm_atlas/inward.html#details) · [Motion test](../../out/sandworm_atlas/undertow-fangs/Inward.mp4) · [Loft preset](inward.json) · [Earlier lighting study](RAKING_LIGHT.md)

Keep the pale, curling crest at the left of the portrait. The mouth should draw the eye into depth, with narrow enamel edges emerging from red folds and disappearing into the dark. The sand along the lower edge should move in masses large enough to catch light on the way down the slope.

## The mouth

The earlier three bands had 48 shallow plates each. Every edge, including the tip, turned back into the gum. With `fang_m` positive the same 144 charts carry 24, 24, 32, 32 and 32 fangs. [Each socket](fangs.wgsl) stays attached to a triangle on the moving liner. The section moves along a quadratic curve toward the centre and back down the throat. `fang_m` scales this curve in metres. The chosen 3.54 m is a scale, so individual lengths vary with row, lean and renewal. The camera and the mesh lighting pass wrap the same seam.

The earlier ivory tint flattened the cylinder even in shadow. The [finish](shade.wgsl) now uses the minor diameter as an estimate of the free section's optical thickness. Only the collar receives the backing from the gum. A soft, directional return helps the silhouette read deep in the mouth. The final two rows are mostly lost in darkness in this view. Zero length restores the earlier plates.

## The foot of the cloud

A single transported clump can describe thousands of grains. The old camera represented much of that material with isolated soft dots. At full suspension, `sand_veil` transfers a fraction of their projected area to the illuminated volume. This applies to action 7 with air transport, dust lighting and the finite grain shutter enabled. Set it to zero to restore the earlier treatment. The new preset uses 0.98 in the interior of the grid and fades the fraction toward the boundary.

1. [Subtract transferred packets](illuminate.wgsl) from the coarse shadow and reduce their [camera footprints](grains.wgsl). Scale the moved volume by opacity, ejecta and grain depth divided by 1.34, matching the shutter kernel's area convention.
2. [Filter area](diffuse_grains.wgsl) in the unused second word of the three existing scratch passes. Dividing the trilinear reconstruction by the cube of the source spacing gives extinction per metre.
3. [Measure the slope](bank_roll.wgsl) at each of 160 × 160 columns with the same triangles used in the shot. A short leading surge follows the breach, with a longer supply from passing body sections. [Reconstruct the skirt](lift_dust.wgsl) there before the existing eddy redistribution, sun tracing and [diffuse return](return_light.wgsl).

The new table costs 400 KiB. The moving front and bounce from the dune are approximations. The transfer is sampled on two grids, its folds modulate density, and the low roll adds an optical source. The result does not measure a conserved mass of airborne sand. The bed solver, body path, Oasis grade and upper plume controls remain unchanged.

## Matched check

Compare the lossless 3200 × 1600 frames at 3.479 s in display codes with luma weights 0.2126, 0.7152 and 0.0722. The right and bottom crop limits are exclusive. Measure fine-scale contrast as the RMS difference between Gaussian blurs of radius 2 and 7 pixels within each crop. This includes real detail and grain together. Check the pictures for the visual effect.

| Crop (x, y, right, bottom) | Raking light RMS | Inward RMS | Mean absolute luma change |
|---|---:|---:|---:|
| Crest (136, 360, 958, 760) | 2.015 | 2.015 | 0.023 |
| Speckled region (195, 998, 619, 1170) | 1.321 | 0.605 | 9.017 |
| Dune (276, 1190, 905, 1510) | 1.305 | 0.847 | 10.588 |

The earlier one-sample Raking Light setup was also rendered with both new controls at zero. Against the archived 1280 × 640 inputs, 50, 28 and 113 channel values changed in the three views respectively, by at most one display code each.

## Reproduce

Use the commands in [Raking light](RAKING_LIGHT.md#recreate-the-three-stills) with `plan=scenes/salt_maw/inward.json` and a fresh output directory. The stills use six samples and a 24° shutter. For the motion test, change the preset size to 1280x640, set the face shot to two samples and 90°, and render `face --first 24 --count 48` at the existing 24 fps. The short loop covers the breach only. Capture used shared GPU scheduling on the Apple M4.
