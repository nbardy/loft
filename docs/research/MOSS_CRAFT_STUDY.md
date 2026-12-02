# Moss, lichen and forest floor humus

At 96 mm, a red-brown rachis is visible through overlapping olive tips. At 480 mm the eye follows cushion shoulders and peat gullies. At 1800 mm those shoulders still separate the two moss finishes, while pale crust on blue-grey stone and cedar banks around wet mud give the other rows distinct silhouettes. The intended uses are North Shore forest ground, Leafy Golem growth and Hairy Golem surface accents.

## Material history

| Specimen | Cause of the visible finish |
| --- | --- |
| 0 · Plush feather moss | Overlapping cushions rise from a damp mat. Their finite shoulders span 64–174 mm across the principal axes. Three shoot generations cross the shoulders. Directional folds, narrow reddish stems and scattering at the young tips give the close view its structure. The relief bake casts horizon shadows into the intervening peat. |
| 1 · Dry ochre crown moss | The same bed dries first at its crests. Exposed shoots shorten and curl, tips turn ochre to russet, and a subset carries a fine stalk and capsule. Sheltered shoots keep their olive pigment. |
| 2 · Crustose stone lichen | A weathered mineral host opens along damp fractures. Colonies spread into scalloped margins with radial furrows. Older centres separate into small plates. The powdery cortex has base roughness 0.846–0.894 above satin stone. |
| 3 · Wet humus and cedar litter | Drainage exposes coated mud between higher peat banks. The banks retain buried scale fans, later needles, broken sprays and longer knotted twigs. Quartz silt remains visible in the damp pockets. |

Two unresized reference crops guided the shoots. In Walter Siegmund’s 2848 × 4272 photograph, rectangle (1184, 1896, 480, 480) shows overlapping leaf edges on a young shoot. In Tigerente’s 3872 × 2592 photograph, (1700, 1050, 400, 400) shows the reddish rachis between lateral branches. Rectangles are x, y, width, height in source pixels. Both serve as morphological references. The millimetre dimensions in the shader are authored. [Young shoot, Walter Siegmund](https://commons.wikimedia.org/wiki/File:Hylocomium_splendens_1453.JPG) · [Branching mat, Tigerente](https://commons.wikimedia.org/wiki/File:Hylocomium_splendens_detail.jpg)

## Six Metal rounds

Each round photographed all twelve fields at 1200² on Apple M4 Metal. Review used native crops, quarter-size images and grayscale reductions. Chart origin, lights and exposure were locked. The prediction was ≥65% meso power in each wider field and <1.5% fourfold specular drift in every field.

1. Evenly spaced pinnae and pointed lichen stars dominated the macro fields. At 480 mm the lichen and humus meso shares were 43.5% and 42.4%.
2. Staggered shoot insertions, bounded rosette lobes and quiet mud reflections improved the outlines. Lichen reached 77.7% at 480 mm. Bright moss edges still crowded the cushions and specular drift reached 13.0%.
3. Taking the canopy normal from the physical bank slope prevented a screen derivative from bridging separate parallax hits. All wider fields passed. Maximum specular drift fell to 0.12%, but the twig and colony margins looked flat.
4. Folded leaves, visible rachises, raised colony margins and a twig cross-section restored local light response. Plush moss lost the 480 mm budget at 60.1%.
5. Filtering submillimetre leaf margins separately from shoot coverage and raising cushion shoulders restored the budget. The 3D rake exposed stretched shoots near the sphere shoulder.
6. Blending orthogonal charts by geometric normal removed the long streaks on the sphere. Overlapping finite cushions preserved their shoulders as the smallest leaves merged.

## Final measurements

Ordered triples correspond to **96 / 480 / 1800 mm**. All entries are percentages.

| Finish | 30–250 mm power | 1–8 mm power | Linear specular drift, 1200² → 300² |
| --- | ---: | ---: | ---: |
| Plush | 42.18 / 77.87 / 91.49 | 22.18 / 9.39 / 0.91 | 0.148 / 0.677 / 0.020 |
| Dry crown | 41.14 / 80.47 / 91.35 | 17.06 / 7.42 / 0.96 | 0.026 / 0.036 / 0.017 |
| Lichen | 63.90 / 73.19 / 76.09 | 10.51 / 6.67 / 3.01 | 0.002 / 0.078 / 0.020 |
| Humus | 71.82 / 67.55 / 72.42 | 5.27 / 10.46 / 5.14 | 0.017 / 0.014 / 0.103 |

Photograph pitches were 0.080 / 0.400 / 1.500 mm per pixel. The overscanned 1536² relief pitches were 0.078125 / 0.390625 / 1.464844 mm per texel. Decode the lossless photographs from sRGB to linear Rec.709 luminance. On the central 90% square, remove the Hann-weighted mean, apply the separable Hann window and sum squared 2D FFT amplitudes by radial wavelength. The denominator includes all resolved non-DC bins.

The specular probe isolated the stock studio’s base and coat reflections before tone mapping and packed linear luminance at 16-bit precision. It used the same physical field, bake, lights and native sampling policy at each resolution. Drift is the absolute change in mean radiance on the registered central 90%, divided by the native mean. Native means ranged from 0.0117 to 0.0435. A separate four-band slope calculation agreed with the shader’s folded roughness within 0.000001 on the 300² flat probes.

## Lighting verification

Rig 0 retains the warm lantern return on the lower-left faces and the cool canopy reflection on wet mud. Rig 3 reveals the lichen lip and the break between dry cedar and mud on the bevel. The sphere, bevel and wedge carry material normals on analytic silhouettes. The displaced flat plate supplies the micro-horizon evidence.

With base roughness held fixed, removing the coat lowered mean rig-0 ball luminance in the same interior patch from 0.04768 to 0.04692 for lichen and 0.02523 to 0.02446 for humus. A separate backlight probe isolated wedge transmission. At the authored 1.45 mm diffusion radius the upper and lower quartiles of the lit plush wedge returned 0.001156 and 0.000225. Halving and doubling the radius gave 0.000337 and 0.002381 in the upper quartile. Zero scattering weight gave zero transmitted light.

To reproduce a field, check `scenes/smoke_moss_study.loft` and use a `loft-tools run` render sheet with live `specimen` and `width_mm` overrides. For 3D use `scenes/smoke_moss_lighting.loft` and `light_rig` 0 or 3. Each warm batch used one serialized `agent-build --gpu-burst`. The output directory’s `evidence/` folder holds the graphs, lossless sheets, round snapshots, reference crops and measurement scripts.
