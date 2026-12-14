# Serenity Ultra ember references

The study saved the originals locally under their Wikimedia filenames in `out/serenity-glass/glass/reference/`. Use the original links below to repeat the study on another machine. Appending `.webp` gives a resized preview under the same license. These are visual references only. Exposure times come from the originals’ EXIF.

- [Bonfire Sparks](https://commons.wikimedia.org/wiki/File:Bonfire_Sparks.jpg) by TwilightLiliez, [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/), [original](https://upload.wikimedia.org/wikipedia/commons/1/1f/Bonfire_Sparks.jpg). In 1/25 s, fine arcs cross, kink and change brightness. A few broad streaks split into luminous edges. Bend the traces with local flow and leave dark gaps between groups.
- [Bonfire Embers](https://commons.wikimedia.org/wiki/File:Bonfire_Embers.jpg) by Simpsons fan 66 at English Wikipedia, [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/), [original](https://upload.wikimedia.org/wikipedia/commons/2/29/Bonfire_Embers.jpg). At 1/13 s, adjacent strokes share a sweeping direction. Dense orange strands fan into isolated dim copper marks. Let neighboring particles move together before they disperse. The stills show spatial fading only. Shutter trails cannot establish a particle lifetime.
- [Embers 01](https://commons.wikimedia.org/wiki/File:Embers_01.JPG) by Jens Buurgaard Nielsen, public domain, [original](https://upload.wikimedia.org/wikipedia/commons/1/1e/Embers_01.JPG). At 1/8 s, gray crust interrupts bright orange seams. Preserve nearly black cavities alongside the brightest contacts. When a fragment cools, try shrinking its bright patches and leaving a dull red rim.

## Color check

In the top 1,350 rows of the 4,608-pixel-wide Bonfire Sparks original, above the coal bed, 92.51% of pixels have red below 80. The rest break down as follows using decoded 8-bit RGB and channel means rounded down.

| Red channel | Area of crop | Mean RGB |
| --- | ---: | --- |
| 80–159 | 2.33% | 114, 17, 5 |
| 160–239 | 1.83% | 198, 69, 27 |
| 240–255 | 3.33% | 254, 185, 105 |

Compare these colors after tone mapping. The brightest band is pale amber on average. Reserve white for small highlights. The area fractions depend on framing and exposure.

## Glass under load

[The Edison bulb study](https://preview.redd.it/edison-light-bulbs-v0-owakgxyxzpdb1.png?width=1024&format=png&auto=webp&s=9f90ac431d32e63982a16b4f36b37b4f69a07573) shows a small white center, a wider amber shoulder, a broken reflection on the far wall and two cooler reflections on the near wall. The local reference is `out/serenity-forge/reveal/edison.png` (1024 × 1024, SHA-256 `f01e2cef2bdab64b63606117647a60a018ac5be5564245e41e0a6d8b3a340b9d`). The photo is a lighting reference only. It is absent from the bundle.

In the chamber the fireflies retain their own outlines, clock phases and moving hot spots. Each hot spot has a bent secondary reflection inside its existing sprite. The polar atlas stores how strongly a folded patch of glass returns the light. The four radial and eight angular samples of the live swarm drive that return each frame. Cool sky reflections remain on the front surface between waves. This is a bounded approximation of the optics.

The [gallery slider](../../design_docs/screen_studies/index.html#embers) holds the lens and population fixed at 2.875 seconds. In the [first 72 preview frames](../../tools/loft-verify/serenity-embers.cjs), mean warm chroma at the core rose from 12.90 to 20.77 levels after the glass study. Beyond half a frame height from the center it rose from 0.53 to 1.24. This metric sums red minus blue only where red ≥ green ≥ blue, then divides by all pixels in the region. It measures the distribution of warm light in the uncompressed preview. For the core, use a radius of 20% of the frame height.
