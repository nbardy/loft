# Serenity · the freighter

## Art direction

A working ship with a history, crossing out of shadow. The eye lands on the stepped bridge glazing and follows the long raised spine.
The sun skims the cabin ribs, the engine cowl and the pale armoured dome. A blue return comes from below.
Keep three value groups. Intakes, belly and the slot under the docked shuttle stay deep. The collar, brass and mismatched alloys occupy the middle. Reserve the high values for sunward edges, tiny running lights and the distant drive.
Keep at least two fifths quiet in the sky, broad pod cuffs, wing and smooth side of the neck.
Warm ivory and champagne alloy meet worn iron. Desaturated red oxide wraps the coupling. The cabin reflects cold light. A small green starboard beacon helps the eye read the span.

The plan and [flight reference](https://www.slashfilm.com/796008/the-star-wars-easter-egg-you-might-have-missed-in-firefly/) anchor the overall shape. Study the [replica](https://geektyrant.com/news/astonishing-replica-model-of-serenity-from-firefly) for how a window sits behind its jambs. [QMx photographs](https://modelermagic.com/quantum-mechanix-photos-of-the-firefly-serenity-model/) show why panel edges on a single part should vary in contrast. In the local reference index, inspect these native crops before touching the finish.

| Frame | Rectangle in original pixels, x y width height | Expectation |
| --- | --- | --- |
| 106 | 49 223 518 587 | A slotted amber housing with a narrow dark well. The top crossbars occlude the interior when seen from the side. |
| 093 | 786 412 681 412 | Top plates mostly uninterrupted. Port and starboard access covers offset from each other. |
| 109 | 12 83 680 348 | A flat, framed panel against a bright dome, dark space beneath and broken bands of old paint. |

Before revision, predict the window should occupy less than two thirds of the cabin roof and no sidewall at all. A dark gap broad enough to resolve at 900 px should separate the shuttle from the dome. A turbine should read as two broad cuffs above a much finer, shadowed service band. The first control is a clay profile and three-quarter view.

## What was wrong with the first ship

The bridge had glass across both the windshield and the solid cheek. Seen from above, the roof and its reflection combined into one bright, nearly solid shape. A solid blue tube occupied the space that should hold a docked shuttle. Those were disagreements about parts of the ship. More samples could sharpen those mistakes.

1. **Structure.** Rebuilt the bridge roof, central dome, cargo belly, dock, turbine cuffs and drive supports. At 472 × 280 the crown and cheek rails resolve in clay. The bow narrows down to a short lip. The far pod stays distinct in the plan. The collector and small shuttle cast separate profiles against the dark dock.
2. **Materials.** The 1,000 × 562 preview with the original studio light made the recessed windshield look white. In a 556 × 326 close crop at yaw 0.81, elevation 0.36 and key azimuth 0.31, the upper frame occluded the blue interior lights. That discrepancy isolated a light angle problem. Chipped red coupling paint read at distance. The first collector was too uniformly blue, and the first gap behind the nameplate was too narrow.
3. **Lighting.** Kept the same model and used the shared cinema pass. The underside picked up planet light. Backlighting with the sun at azimuth −2.28 and elevation 0.05 put a hot path across the sea but merged the nose into the void. A six-view key and camera bracket at 478 × 262 favored a higher sun and a key direction around −0.68. The bridge now stays bright around the frame with dark blue glazing inside it.
4. **A rendering bug uncovered by the light change.** Diagonal scallops on the upper deck looked like a bad plate texture. Comparing base color, normals, direct visibility, reflection and the same shot with reflection disabled located the pattern in direct visibility. The object field was returning an infinite plane to skip detailed evaluation beyond the hull. This safely advanced most primary rays, yet a distant shadow sample could treat the plane as an occluder because its distance divided by light-cone width fell below one. Finite bounds removed the largest artifact. Tagging the remaining bounds with the shared distance-only region allows the shadow query to distinguish geometry from empty space.
5. **Scale cues.** In the 1,080 × 610 preview the collector still competed with the cockpit. A close view of the dock showed the shutter blades floating above their base. The final model lowers the collector's blue reflectance, gives the blades a shared metal casing, and trails oil back from the engine fittings. The 556 × 326 detail views now show the fins seated on their casing and the shuttle window visible below. In the 1,080 × 610 repeat, the deck and neck both lost their diagonal shadow stripes. The worn coupling still reads at that distance. The stencil is legible in the cabin close-up but breaks into strokes on a small frame.

## Camera and light

Keep the focus at the origin for these views. The angles are in radians. `height` is the vertical span in model units at the focus plane. These are scouting shots with the [film pass](../../scenes/serenity/main.loft), `exposure` at 0.229 and `transport` at 1. Use the [capture graph](cinema.json) for the release framing and lighting.

| Study | `yaw` | `elevation` | `height` | `light` | `sun_elevation` | `roll` | What to inspect |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| Three-quarter | 0.774 | 0.498 | 2.88 | −0.674 | 0.541 | 0 | The glazing should stay dark between bright mullions. |
| Aft | −2.43 | 0.24 | 3.03 | −2.12 | 0.62 | 0 | Check the dark gaps between amber drive slots, then the blue exhaust opposite them. |
| Wider framing trial | 0.85 | 0.457 | 3.8 | −0.67 | 0.62 | −0.13 | Leave space ahead of the nose. Check the silhouette where the planet meets the drive. |
| Backlight | 0.815 | 0.49 | 2.94 | −2.28 | 0.05 | 0 | The Earth reflection and edge light carry this shot. Use another angle to inspect the cabin. |

We compared two aft, two wide and two backlit views with each frame at 476 × 268. At aft yaw −2.25 and elevation 0.391, the drive glows against the ocean, but the dock and the bridge disappear into shadow and clouds. The lower aft view separates the bow from the planet. In the wider trial the blank sky frames the neck, where the higher camera at elevation 0.537 put most of the ship against the clouds. For the rim shot, raising the sun to 0.146 and turning the camera to yaw 0.895 lost most of the gold on the ocean. Keep that reflection near the lower right and use the three-quarter view to assess the glazing.

## A repeatable diagnostic

Use the [entry point](../../scenes/serenity/main.loft) with `loft-tools serve`. The same arguments work in a Loft Tools render graph. Compare channel 5 to 0 along the central dome. A real shadow should track a specific panel or hinge. Stripes visible with both values of `transport` cannot come from the secondary reflection.

```json
{
  "size":"420x288",
  "out":"deck.webp",
  "live":{"yaw":0.82,"elevation":0.931,"focus_x":0.156,"focus_y":0.223,"focus_z":-0.241,"height":1.072,"light":-0.5,"sun_elevation":0.62,"exposure":0,"roll":0,"samples":1},
  "sheet":[
    {"live":{"channel":0,"transport":1}},
    {"live":{"channel":2,"transport":1}},
    {"live":{"channel":3,"transport":1}},
    {"live":{"channel":5,"transport":1}},
    {"live":{"channel":6,"transport":1}},
    {"live":{"channel":0,"transport":0}}
  ]
}
```

The current film pass sends channels 2 through 7 directly to the display, bypassing bloom and grading. The following numbers describe earlier captures with the old display transform. For a quick check on the original 420 × 288 tiles, crop an 80 × 61 rectangle starting at (81, 65) inside channel 5. That lies across the lit portion of the top plates. Count the decoded grayscale pixels below 225 out of 255. The first visibility image had 1,931 such pixels out of 4,880. After replacing infinite planes with finite bounds the count fell to 54. The hatches changed in that pass too. This preview count measures the severity of the visible stripes. It cannot establish linear light loss or isolate the effect of region zero.

## Isolating the shadow error

![Deck and shadow before and after tagging the same bounds](cinema/visibility.webp)

For this pair I froze the early geometry, camera, lights, step sizes and old display transform. Only the region assigned to six empty bounds changed. The top row lets those bounds attenuate the light. The lower row marks them as region zero so only their distance affects the trace. On the right, in the same 80 × 61 rectangle, the number of decoded red values below 225 dropped from **2,128 to zero**. I counted the original tiles before stacking them into this illustration. This second result uses different snapshots from the exploratory 1,931 to 54 comparison. It isolates the region change and says nothing about absolute radiometric error. The hatch shadow and panel seams are still visible.

## What belongs in Loft

- **Shared now.** The surface shader receives position, geometric normal, view and projected footprint. The inverse view ray is sufficient to project into several layers behind a window. The world lighting, secondary ray and separation of acceleration bounds from occluders benefit the rest of the library directly. Region zero is reserved for empty bounds in this transport path. Keep actual surfaces on positive region numbers.
- **Still awkward.** The first neck profile and sign used independent formulas. Raising the bridge could move the plate and leave its paint behind. `neckSection(z)` now returns both the fraction along the neck and the height at that station. [Geometry](../../scenes/serenity/form.wgsl) and [finish](../../scenes/serenity/finish.wgsl) both call it. Keeping coordinate functions together in the form file also gives the glass and the cabin a common `canopy(z)`. Show this pattern in a first model. It works for any attachment that moves with its surface.
- **Stay in the ship.** Keep the hand-drawn stencil, cabin seats, intake geometry, access covers and oxide stripe local. The paint and metal are procedural approximations at model scale. The glazing uses three analytic depth layers, so it has view parallax but no refraction through solid glass. The tiny blue instruments imply a cabin. An interior shot would need a modeled set.
- **Next checks.** Try the same cabin projection on an unrelated sloped canopy. Validate curved glazing separately before extracting it. The narrow braces and relief estimates need new sampling checks under movement. The results here concern stills. No timing or animation claims follow from these shared GPU runs.
