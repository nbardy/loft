# Foliage at three physical widths

For North Shore, the hand-lens landmark is a sword-fern pinna with a raised midrib, a hooked heel and 1.52 mm marginal teeth. For the Leafy Golem, it is the shadow under a broad salal plate. On pulling back, neighboring blades should turn together and leave quiet fields between highlights. Sorrel should give the brightest backlit edge. The russet row should retain its dark skeleton as its cuticle dries.

The fern and dry litter use three overlapping frond layers. The evergreen couples dew height to coat coverage. The sorrel joins three notched leaflets at a petiole. Russet combines torn, curled pinnae with larger fallen alder-like blades. All four use the stock flat and 3D studios. The authored relief displaces the flat photograph and supplies material normals on the analytic 3D solids.

For comparison, I inspected 360 × 300 native crops from Oregon State University’s photographs. Upper-left pixel coordinates were (113,50) for the fern’s rib and toothed tip, (58,50) for the salal’s connecting veins, and (120,50) for sorrel’s petiole and distal notch. The photographs have no scale bar. [Sword fern](https://landscapeplants.oregonstate.edu/sites/landscapeplants.oregonstate.edu/files/plantimage/pomu28.jpg) · [Salal](https://landscapeplants.oregonstate.edu/sites/landscapeplants.oregonstate.edu/files/plantimage/gash66.jpg) · [Redwood sorrel](https://landscapeplants.oregonstate.edu/sites/landscapeplants.oregonstate.edu/files/plantimage/oxor22.jpg)

## V2 study design

The focal cue is a dark vein crossing a blade lit from behind. Run the same evaluator in both stock rc20 studios. In the overcast rig, look for the convexity of the pinnae and highlights on water beads. In the marsh rim, examine the front of the wedge for unbroken veins across bright tissue. In the rake, follow the shadow from the upper blade onto the lower one. Keep the 96, 480 and 1800 mm chart origins and the order of the four specimens fixed.

The lamina model spans 0.18–0.32 mm. Vein cores span 0.95–1.65 mm, and the next overlapping blade adds optical thickness drawn from 0.63–1.36 mm. The raised rib and the absorbing vein share the same filtered profile. Nominal scattering weights for fern, broadleaf, sorrel and russet are 0.58, 0.54, 0.62 and 0.31. Their mean free paths are 0.71, 0.65, 0.59 and 0.68 mm. Both studios pass these values into rc20's thin-sheet transmission. The smear of a vein narrower than a pixel also contributes slope variance to the GGX base and coat.

For the repetition check, use the same central 90% square, linear Rec.709 luminance, Hann-weighted mean removal and separable Hann window as the band-power measurement. Test every 3 × 3 local maximum in the 30–250 mm band of the **unsmoothed 2D power spectrum**. Compare with the median at all azimuths within ±max(0.9 bin, 7.5% of the peak radius), excluding DC and a 2.1-bin disc around the peak and its conjugate. Report the maximum. On the archived v1 lossless photographs, the 480 / 1800 mm ratios were 12.43 / 99.93× for fern, 10.77 / 51.11× for broadleaf, 9.67 / 51.13× for sorrel and 21.39 / 68.97× for russet.

## Round-five 1200² checkpoint

These numbers and the five checkpoint WebPs come from the same Apple M4 revision in `study_foliage_v2/evidence/r5/`. Fern and sorrel still exceed at least one gate. Broadleaf and russet pass the two FFT widths, the meso budget, all three specular comparisons and the slope target.

| Finish | Meso power, 480 / 1800 mm (%) | FFT peak, 480 / 1800 mm (× median) | Specular drift, 96 / 480 / 1800 mm (%) | RMS slope / v1 | Backlit lamina / vein / double lamina |
|---|---:|---:|---:|---:|---:|
| Fern | 56.87 / 67.76 | 6.94 / 12.55 | 3.819 / 2.514 / 0.174 | 2.98× | 0.13264 / 0.03103 / 0.02084 |
| Broadleaf | 83.69 / 86.85 | 9.31 / 11.45 | 0.118 / 0.201 / 1.472 | 3.10× | 0.10147 / 0.01994 / 0.02989 |
| Sorrel | 72.53 / 77.74 | 11.26 / 12.02 | 0.167 / 1.132 / 2.544 | 2.98× | 0.15709 / 0.04224 / 0.05422 |
| Russet | 81.42 / 78.69 | 9.52 / 10.65 | 0.115 / 0.749 / 0.595 | 2.67× | 0.06345 / 0.01657 / 0.01036 |

The transmission checkpoint averages positive transmitted-light samples on the rig 1 wedge front. All four controls with SSS disabled returned zero over the entire image. Normal slope is RMS `length(n.xy)/n.z` at 480 mm and 1200², measured on the actual material normals. The reflection channel isolates the studio's base and coat response before display encoding.

### Native refinement observations

1. Neighbor-cell placement broke the rows of whole fronds. The first 600² Metal proof still showed long comb shadows and grooves in the exposed backing. At 480 mm the fern had only 27.85% meso power.
2. Attaching density to the plant's site kept a thinning stand from cutting off a blade midway. Moving relief into pinna camber and varying absorption across crowns brought the broadleaf and sorrel above 81% meso power at 480 mm. Their normal slopes were still below twice the baseline.
3. Taller attached veins reached 2.79–2.96× baseline slope contrast on the fresh finishes. Round crown highlights and parallel sorrel folds remained conspicuous in the distance plate. The isolated marsh sun already distinguished all three tissue classes and gave zero transmission with scattering disabled.
4. Connected growth patches replaced the round crowns. Sorrel gained a fan of veins radiating from each petiole. Grazing light picked out the folds, but the unfiltered 1800 mm fern reflection drifted 3.05%.
5. Integrating the exponential vein profile over the tap and carrying its rejected slope variance into GGX brought that fern drift to 0.17%. The dew-bearing broadleaf and dry litter passed both FFT widths in the full 1200² photographs. The flat fern showed a crowded overlap at its centre.
6. Lowering the lip between blades left more of the broadleaf face visible. The 600² fern reached 65.02 / 79.00% meso power, but its slope contrast fell to 2.35×. The dry margin also needed more relief.
7. A taller camber, direct tangent-plane projection of the height gradient and a softer fern cuticle produced 75.20 / 75.39% meso power in the 1200² fern photographs. Their peak ratios were 12.74 / 12.83×. Specular drift at 96 / 480 / 1800 mm was 1.079 / 1.746 / 0.448%. The 480 mm reflection and both periodicity checks still miss their thresholds. The quarter-scale fern field and native close-up are archived with this revision. The round-five WebPs have a separate shader snapshot.

## V1 native Metal measurements

The chart origin, exposure and lights stayed fixed. At 96, 480 and 1800 mm, the 1200² photograph samples 0.080, 0.400 and 1.500 mm/pixel. The 1536² relief bake spans 1.25 times the width, giving 0.078125, 0.390625 and 1.464844 mm/texel. The sampled overscan heights ran from −12.18 to +16.65 mm inside the ±24 mm ray bracket.

| Finish | 30–250 mm power, 480 / 1800 mm | 1–8 mm power, 480 / 1800 mm | 4× specular drift, 96 / 480 / 1800 mm |
|---|---:|---:|---:|
| Waxy sword fern | 66.23 / 74.87% | 10.84 / 5.89% | 0.007 / 0.083 / 0.620% |
| Shingled ivy armor | 78.29 / 81.68% | 9.10 / 4.80% | 0.021 / 0.028 / 0.366% |
| Translucent broadleaf sorrel | 71.49 / 81.39% | 7.77 / 2.61% | 0.021 / 0.014 / 0.692% |
| Dried russet frond | 67.08 / 83.22% | 15.56 / 4.35% | 0.023 / 0.207 / 0.259% |

For band power, decode the lossless photograph to linear Rec.709 luminance and take the inner 1080² pixels. Subtract the Hann-weighted mean, apply a 2D Hann window and divide the radial band’s squared Fourier magnitude by total non-DC power. For specular, capture the studio’s base-plus-coat reflection before exposure and tone mapping, packing linear luminance into 16 bits. Compare area means over the complete 1200² and 300² views at identical physical width. Native means ranged from 0.0140 to 0.0511. The microrelief filter folds rejected slope variance into GGX roughness once.

In a separate linear-albedo probe, the 1st–99th percentile spans of the 1–8 mm band at 96 mm were 0.201, 0.060, 0.109 and 0.201 in row order. The widest corresponding span at 480 mm was 0.130. These intervals describe typical fabric contrast. Individual silhouettes and torn margins exceed them.

## V1 backlight and coat

Rig 0 uses the rainforest skybreak and warm low bounce. Rig 1 sends a 12° rear sun through a wedge tapering from 18.8 to 3 mm. The table isolates transmitted linear luminance on its front face. Both masks span the central 24 mm horizontally. Their heights are 65–73 mm and 32–40 mm, corresponding to 4.2–5.8 mm and 10.8–12.4 mm of geometric thickness. The stock shader calculates the exit path along the light direction. The radii below are calibrated to this enlarged inspection wedge.

| Finish | Nominal SSS weight / radius | Thin region | Thick region | Thin / thick |
|---|---:|---:|---:|---:|
| Fern | 0.145 / 5.0 mm | 0.01041 | 0.00356 | 2.93× |
| Ivy armor | 0.150 / 4.2 mm | 0.00626 | 0.00126 | 4.97× |
| Sorrel | 0.480 / 6.1 mm | 0.08019 | 0.04349 | 1.84× |
| Russet | 0.120 / 4.5 mm | 0.00704 | 0.00212 | 3.31× |

All four transmitted-only images were zero everywhere with SSS disabled. Half, nominal and double radii gave sorrel thin-region means of 0.04821, 0.08019 and 0.10473. The corresponding thick-region means were 0.01593, 0.04349 and 0.07476. The nominal radius keeps the bright rim distinct while the veins hold their color. Removing coat at fixed base roughness changed the evergreen’s overcast sphere highlight. Both russet coat settings yielded identical pixels, with sampled perceptual roughness 0.730–0.776.

## V1 refinement rounds

Each round used checked Loft scenes, warm sheets on Apple M4 Metal and serialized 90-second GPU bursts. I reviewed all twelve 1200² photographs at 25%, in grayscale and in unresized [495,705) × [495,705) crops.

1. Fern pinnae resolved, but the gaps dominated at distance. Fern meso power was 25.1 / 26.1%. The evergreen’s exposed backing resembled cords.
2. Blending height into the lower blade softened the lips. Fern meso power rose to 34.5 / 36.1%, while its 1800 mm specular drift reached 25.59%.
3. Measuring slopes across a fixed 0.32 mm chart interval stabilized the highlights. Crown-scale relief and pigment took all eight wider views above 65%. The fern’s widest specular comparison still measured 1.59%.
4. Conserving the integrated midrib width and softening the cuticle brought every specular comparison below 0.70%. The wedge exposed an inversion on fern and russet where absorption tint varied with crown pigment.
5. Narrowing the absorption-tint range restored thin-edge transmission on all four finishes. Fern and russet still had macro fabric spans of 0.246 and 0.230.
6. Deeper frond pigments reduced both spans to 0.201. The evergreen retains its overlapping lips at character width, while sorrel merges into the palest, quietest field at scene width.

The two smoke scenes expose the same specimen order, 0–3. The flat scene takes `width_mm`. The 3D scene takes `light_rig`, `sss_gain` and `coat_gain`. The v1 output directory, `study_foliage_leaves/evidence/r6/`, holds its lossless sheets, render graphs and measurements.
