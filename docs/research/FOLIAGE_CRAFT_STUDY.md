# Foliage at three physical widths

For North Shore, the hand-lens landmark is a sword-fern pinna with a raised midrib, a hooked heel and 1.52 mm marginal teeth. For the Leafy Golem, it is the shadow under a broad salal plate. On pulling back, neighboring blades should turn together and leave quiet fields between highlights. Sorrel should give the brightest backlit edge. The russet row should retain its dark skeleton as its cuticle dries.

The fern and dry litter use three overlapping frond layers. The evergreen couples dew height to coat coverage. The sorrel joins three notched leaflets at a petiole. Russet combines torn, curled pinnae with larger fallen alder-like blades. All four use the stock flat and 3D studios. The authored relief displaces the flat photograph and supplies material normals on the analytic 3D solids.

For comparison, I inspected 360 × 300 native crops from Oregon State University’s photographs. Upper-left pixel coordinates were (113,50) for the fern’s rib and toothed tip, (58,50) for the salal’s connecting veins, and (120,50) for sorrel’s petiole and distal notch. The photographs have no scale bar. [Sword fern](https://landscapeplants.oregonstate.edu/sites/landscapeplants.oregonstate.edu/files/plantimage/pomu28.jpg) · [Salal](https://landscapeplants.oregonstate.edu/sites/landscapeplants.oregonstate.edu/files/plantimage/gash66.jpg) · [Redwood sorrel](https://landscapeplants.oregonstate.edu/sites/landscapeplants.oregonstate.edu/files/plantimage/oxor22.jpg)

## Native Metal measurements

The chart origin, exposure and lights stayed fixed. At 96, 480 and 1800 mm, the 1200² photograph samples 0.080, 0.400 and 1.500 mm/pixel. The 1536² relief bake spans 1.25 times the width, giving 0.078125, 0.390625 and 1.464844 mm/texel. The sampled overscan heights ran from −12.18 to +16.65 mm inside the ±24 mm ray bracket.

| Finish | 30–250 mm power, 480 / 1800 mm | 1–8 mm power, 480 / 1800 mm | 4× specular drift, 96 / 480 / 1800 mm |
|---|---:|---:|---:|
| Waxy sword fern | 66.23 / 74.87% | 10.84 / 5.89% | 0.007 / 0.083 / 0.620% |
| Shingled ivy armor | 78.29 / 81.68% | 9.10 / 4.80% | 0.021 / 0.028 / 0.366% |
| Translucent broadleaf sorrel | 71.49 / 81.39% | 7.77 / 2.61% | 0.021 / 0.014 / 0.692% |
| Dried russet frond | 67.08 / 83.22% | 15.56 / 4.35% | 0.023 / 0.207 / 0.259% |

For band power, decode the lossless photograph to linear Rec.709 luminance and take the inner 1080² pixels. Subtract the Hann-weighted mean, apply a 2D Hann window and divide the radial band’s squared Fourier magnitude by total non-DC power. For specular, capture the studio’s base-plus-coat reflection before exposure and tone mapping, packing linear luminance into 16 bits. Compare area means over the complete 1200² and 300² views at identical physical width. Native means ranged from 0.0140 to 0.0511. The microrelief filter folds rejected slope variance into GGX roughness once.

In a separate linear-albedo probe, the 1st–99th percentile spans of the 1–8 mm band at 96 mm were 0.201, 0.060, 0.109 and 0.201 in row order. The widest corresponding span at 480 mm was 0.130. These intervals describe typical fabric contrast. Individual silhouettes and torn margins exceed them.

## Backlight and coat

Rig 0 uses the rainforest skybreak and warm low bounce. Rig 1 sends a 12° rear sun through a wedge tapering from 18.8 to 3 mm. The table isolates transmitted linear luminance on its front face. Both masks span the central 24 mm horizontally. Their heights are 65–73 mm and 32–40 mm, corresponding to 4.2–5.8 mm and 10.8–12.4 mm of geometric thickness. The stock shader calculates the exit path along the light direction. The radii below are calibrated to this enlarged inspection wedge.

| Finish | Nominal SSS weight / radius | Thin region | Thick region | Thin / thick |
|---|---:|---:|---:|---:|
| Fern | 0.145 / 5.0 mm | 0.01041 | 0.00356 | 2.93× |
| Ivy armor | 0.150 / 4.2 mm | 0.00626 | 0.00126 | 4.97× |
| Sorrel | 0.480 / 6.1 mm | 0.08019 | 0.04349 | 1.84× |
| Russet | 0.120 / 4.5 mm | 0.00704 | 0.00212 | 3.31× |

All four transmitted-only images were zero everywhere with SSS disabled. Half, nominal and double radii gave sorrel thin-region means of 0.04821, 0.08019 and 0.10473. The corresponding thick-region means were 0.01593, 0.04349 and 0.07476. The nominal radius keeps the bright rim distinct while the veins hold their color. Removing coat at fixed base roughness changed the evergreen’s overcast sphere highlight. Both russet coat settings yielded identical pixels, with sampled perceptual roughness 0.730–0.776.

## Six refinement rounds

Each round used checked Loft scenes, warm sheets on Apple M4 Metal and serialized 90-second GPU bursts. I reviewed all twelve 1200² photographs at 25%, in grayscale and in unresized [495,705) × [495,705) crops.

1. Fern pinnae resolved, but the gaps dominated at distance. Fern meso power was 25.1 / 26.1%. The evergreen’s exposed backing resembled cords.
2. Blending height into the lower blade softened the lips. Fern meso power rose to 34.5 / 36.1%, while its 1800 mm specular drift reached 25.59%.
3. Measuring slopes across a fixed 0.32 mm chart interval stabilized the highlights. Crown-scale relief and pigment took all eight wider views above 65%. The fern’s widest specular comparison still measured 1.59%.
4. Conserving the integrated midrib width and softening the cuticle brought every specular comparison below 0.70%. The wedge exposed an inversion on fern and russet where absorption tint varied with crown pigment.
5. Narrowing the absorption-tint range restored thin-edge transmission on all four finishes. Fern and russet still had macro fabric spans of 0.246 and 0.230.
6. Deeper frond pigments reduced both spans to 0.201. The evergreen retains its overlapping lips at character width, while sorrel merges into the palest, quietest field at scene width.

The two smoke scenes expose the same specimen order, 0–3. The flat scene takes `width_mm`. The 3D scene takes `light_rig`, `sss_gain` and `coat_gain`. The output’s `evidence/r6/` directory contains the final lossless sheets, render graphs and measurement JSON.
