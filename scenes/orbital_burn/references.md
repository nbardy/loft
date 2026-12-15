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

The small bright center and amber falloff informed the ember colors. In the earlier study, a folded pattern in the material brightened with the flash. It stayed fixed to the glass even when the emitter moved. In the current shot, each firefly lights the [back plate and curved wall](drive.md#light-transfer) from its own position. The glass has a broad reflected highlight. The near rim and the dark gaps between ribs make the turn visible.

The [gallery slider](../../design_docs/screen_studies/index.html#embers) pairs two moments in the second pulse. The earlier camera looked straight down the shaft at 2.96 s. At 4.0 s the new camera is already turning. The clocks, lens and population differ. For a controlled check, [rotate a single light](../../tools/loft-verify/serenity-sparks.cjs) on the same surface, then move the eye alone.

## Flight deck

The [Firefly set photograph in Creative Bloq’s VFX interview](https://www.creativebloq.com/features/the-secrets-of-fireflys-vfx) shows a low bank of switches lit by a work lamp, a second lamp on a flexible neck, and clusters of small colored indicators. The [series still in Looper’s timeline](https://www.looper.com/759625/the-entire-firefly-timeline-explained/) gives a better sense of how much of the cockpit stays dark. Look at the amber spill on the edge of the console.

The [Serenity bridge still](https://popapostle.com/Serenity/html/episodes/A-Better-World.htm) separates the stations with a broad rib and lets the cold window light pick out the sloped desks. The [QMx miniature photos](https://geektyrant.com/news/astonishing-replica-model-of-serenity-from-firefly) show the tapered nose and the layers of hardware around the panes.

The [live viewer](../../design_docs/screen_studies/serenity-orbit.html?view=Canopy) keeps the original Loft hull. Its instruments, graphics, lamp fittings and switch layout are original studies of those cues. The bundle contains no set photographs or textures from the reference images.

### Console and toy shelf

The [640 × 480 view from behind the pilot](https://i.pinimg.com/736x/43/0e/6f/430e6f75d26aff19cf38cfa6d3ad2043.jpg) puts the inclined blue desk outboard of the chair. The light over the switch bank sits lower than the overhead rail. The chair has a lifting bar, deep vertical flutes and a small pale placard. Follow those landmarks in [Console](../../design_docs/screen_studies/serenity-orbit.html?view=Console).

The [739 × 415 reverse angle](https://encrypted-tbn0.gstatic.com/images?q=tbn:ANd9GcSX_7IaiiVO9aVHN0dER2Tzcb0b8kbG7_FVXbft8PRUgQShtymg6aXXBI4&s=10) shows a curved lip just below the little figures, greenery between them, indicator rows to the left and a circular hatch behind the right station. [Wash](../../design_docs/screen_studies/serenity-orbit.html?view=Wash) looks aft across that ledge. The exact paint, species, small lettering and obscured controls are interpretations. The screens, switch faces and dinosaurs are built at render resolution from curves and mesh sections.
