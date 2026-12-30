# Bark, burl heartwood and carved timber

Use the pale split lip to read North Shore cedar, the tight knot eye for a Leafy Golem limb, the moving satin highlight for the Heron staff, and the silver check wall for a snag or Hairy Golem. In the flat studio the upper-left key catches the raised faces. Midtones belong to intact wood. The darkest values sit in the exposed bast, knot sockets and drying checks.

## Finish decisions

| Specimen | How the surface acquired its finish |
| --- | --- |
| 0 · Old-growth cedar bark | Adjacent ridges merge as the bark thins. Delamination exposes cinnamon bast beneath silver-tan rind. Finite Gabor packets and tapering slivers split at different axial heights. Abrasion crosses their edges. Olive moss follows sheltered furrows. |
| 1 · Knotted burl heartwood | Growth bends around a buried branch. Its level sets compress into rings around a dark eye. A scrape exposes amber ridges beside weathered pockets. Long drying checks cut across the earlier growth. |
| 2 · Burnished ash staff | A tangential cut opens successive rings and patches of earlywood vessels. Handling darkens the grip and lays oil over shallow impact marks. Grain-aligned anisotropy is 0.57. The native 96 mm roughness readback spans 0.266–0.342. |
| 3 · Weathered split timber | Rain opens drying planes along the stem. The two banks wear at different rates. Bleached latewood ribs survive alongside narrow dark checks, while groups of broken fibres expose warmer steps at staggered heights. |

The cedar reference was Allyzilla’s 2304 × 4096 photograph. The upright, unresized rectangle `[400,760) × [2390,2750)` shows loose strands crossing a dark recess. Compare it with `[370,730) × [450,810)` on the 96 mm cedar photograph. The reference has no physical scale marker. Its detached fibres cast longer shadows than the relief chart can produce. The ash vessel grouping follows the earlywood and latewood sections in the Maryland collection. [Cedar photograph](https://commons.wikimedia.org/wiki/File:Western_Red_Cedar_Bark.jpg) · [Ash anatomy](https://apps.jefpat.maryland.gov/woodandcharcoalid/AmericanAsh.aspx)

## Measurements

All six rounds photographed the same origin at 1200² on Apple M4 Metal. At 96, 480 and 1800 mm the camera pitches are 0.080, 0.400 and 1.500 mm/pixel. The shared 1536² relief bake spans 1.25 view widths, giving 0.078125, 0.390625 and 1.464844 mm/texel. Both smoke scenes use the same local-metre evaluator.

| Finish | 30–250 mm power (%) at 480 / 1800 mm | 1–8 mm power (%) at 96 / 480 / 1800 mm | 1–8 mm base luminance span at 96 mm | 4× specular drift (%) at 96 / 480 / 1800 mm |
| --- | ---: | ---: | ---: | ---: |
| Cedar | 71.85 / 81.05 | 15.54 / 10.98 / 3.70 | 0.210 | 0.016 / 0.386 / 0.153 |
| Burl | 74.44 / 76.86 | 28.16 / 11.95 / 4.14 | 0.093 | 0.110 / 0.045 / 0.721 |
| Ash | 80.24 / 85.89 | 12.81 / 9.96 / 3.68 | 0.145 | 0.012 / 0.365 / 0.346 |
| Split timber | 76.57 / 75.74 | 16.25 / 8.28 / 3.04 | 0.125 | 0.062 / 0.012 / 1.042 |

For image power, decode the lossless photograph to linear Rec.709 luminance, inset 60 pixels on each side, remove the Hann-weighted mean, and window both axes. Divide radial FFT power in each physical band by all non-DC power. For pigment span, use the same inset on the unlit base-colour pass, mirror its edges, isolate 1–8 mm by FFT and take maximum minus minimum.

For reflection, the diagnostic retains the studio’s displaced hit, horizon visibility, OpenPBR lobes and sampling. It captures base-plus-coat reflected luminance before exposure and tone mapping, packed in RGB at a step of 2⁻²⁰. Compare the whole-field area means from independent 1200² and 300² renders using `abs(coarse − native) / native`. Native means span 0.0192–0.0422. At 480 mm the ash film raises the native mean from 0.03554 to 0.03851 at fixed base roughness. Rejected residual slope variance enters GGX roughness once through `mc_fold_roughness`.

## What changed under inspection

1. All eight mid- and wide-view budgets passed. The cedar cords looked smooth and the evenly spaced burl rings repeated across the field.
2. Staggered strip tips and disrupted annual rings improved the hand-lens views. At 480 mm, ash fell to 56.6% meso power and split timber to 44.9%.
3. A darker knot eye, broader grip wear and asymmetric bleached check faces restored the meso budget. The reflection probe still found up to 3.34% drift.
4. Sampling the relief gradient over a physical offset removed the dotted edges visible on sloping rings. Cedar and ash still drifted 1.51% and 2.01% at 480 mm.
5. Shallower fibre walls and oil-filled vessels met the reflection target. Cross-grain chips broke up the cedar rind, but their pigment reduced the cedar mid-view meso share to 61.0%.
6. Less contrast across each chip and a cooler exposed ridge brought the cedar mid-view share to 71.85%. Native crops, quarter-size reductions and grayscale plates retain the dark furrow through all three widths.

The 900² lighting views use the stock sphere, bevel and wedge. Overcast light keeps the red cedar recess warm and the split timber cool. The 12° marsh sun draws a narrow rim along the oiled ash sphere and catches the bevel. The 14° rake picks out alternating lit and sheltered check walls. All four woods use zero subsurface weight. The dark half of the wedge remains opaque. At 1800 mm the repeated axial pulse of the ash and timber is still visible.

## Reproduction

Use the rc15 binaries. Run `loft check` on each smoke scene first. Batch `loft-tools run` through `agent-build --gpu-burst` with `WGPU_BACKEND=metal`. Set `specimen` live to 0–3. In the flat scene, sweep `width_mm` over 96, 480 and 1800. In the lighting scene, sweep `light_rig` over 0, 1 and 3. The external output directory contains the lossless row sheets, graphs, measurement scripts, round-specific shader snapshots and final sRGB WebPs.

Both smoke scenes pass `loft check`. Earley and llguidance accepted the three new Loft files in this checkout. The concurrent rc15 suite covered the other 677 fixtures. Their contents, the grammar, the recognizer script and the author card matched byte for byte.
