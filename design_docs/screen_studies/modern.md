# Serenity, modern study

## Design target

Retain the crane neck and drooped nose, the two swivel pods and the luminous tapered tail in [views 072, 086, 102 and 148](REFERENCES.md). Cast the profile as a modern courier with replaceable ceramic heat shields and an exposed drive. Use 162 for the scale of an uninterrupted white panel, 179 to see how a lip partly hides a turbine, 187 for the weight of a recessed opening and 200 for detail in shadow.

From the side the nose and engine should span about 4.6 units. The pod centers are 2.43 apart. At 600 × 338 the front three-quarter view should give two contrasting intakes, a dark ribbon between the upper neck and belly, individual tail slits and an unbroken line of light down the long dorsal panel. The recognition test is the silhouette in clay. The focal point in color is the curved flight deck. Reserve the hottest small lights for the drive and navigation lamps.

## What changed in the model

The [entry point](../../scenes/serenity_modern/main.loft) shares its inspection controls with the [older freighter](../../scenes/serenity/main.loft). The silhouette, cutaways and material coordinates live in a separate [field](../../scenes/serenity_modern/form.wgsl) and [surface shader](../../scenes/serenity_modern/finish.wgsl).

- A scooped beak and glazed pressure hull sit inside two white shells. Refracted rays locate the console and the far cabin braces on two interior planes. This gives visible parallax with a small amount of math. A close view through the side window would expose the missing seats, wiring and occupants.
- The nacelles sit on open, unequal spars with moving-joint clearances. The bypass fans turn into bronze collars, slotted ceramic shields and a ring of exhaust petals. Each intake has 31 blades. The small stencil sits in local pod coordinates and follows the live pod spacing. The white areas hold broad highlights. Thin marks and roughness variation concentrate near hatches and thermal seams.
- A separate hot inner chamber sits behind eight vanes. The shell opens at the sides and tapers away from the glow. Rings and small longitudinal shields break the view into it. The thermal core needs a second-angle check because a convincing front view hides most of its structure.
- The camera shares a celestial frame with the [ringed planet](../../scenes/serenity_modern/orbit.wgsl). Changing yaw changes the apparent planet position. The rear view intentionally faces open space.

## Comparison log

The early sheets used a 592 × 340 tile, yaw 0.794, elevation 0.41, frame height 2.94 and key azimuth −0.67 radians. Three more tiles checked the profile, rear and underside. The side view caught a regular stripe pattern and the reverse angle made the blank lower cargo hold obvious.

| Pass | Observation | Decision |
| --- | --- | --- |
| A, clay and broad colors | The pod centers and neck read correctly. The canopy was a single blue-black solid. The close-up showed speckles on a lower seam and the tail glow nearly vanished behind the shell. | Separate the two overlapping belly surfaces. Shorten the distance between the illuminated chamber and the outer vanes. Recess the air brakes. |
| B, first finish | The split canopy and cutaway machinery gave scale where the white faces had looked like plastic. The second copy of the dorsal registration was mirrored, two thin radar bars appeared to hang in space and the orange bands dominated the profile. | Use one dorsal registration, keep the number on each pod, remove the bars, narrow the paint and wrap it around the heat shield. |
| C, shared cinema rig | Reflected machinery gave the crown and windshield more depth. Saw-shaped bands appeared across the neck under the warm rim. They were absent in the base color, normal, roughness, key visibility and isolated reflection pictures. | Inspect the rim visibility calculation. Compare the same camera before and after changing how acceleration bounds are handled. Recheck the cargo ramp at a low angle. |

The next geometry pass replaces the flat cargo face with a sloping two-leaf door, recessed runners, hinge, marker lamps and a second plate behind the lower clamps. Check that the ramp reads as an opening with a frame in the low view. The side numeral now runs left to right on both nacelles. The [comparison graph](cinema.json) includes a matching full-ship camera, clay views and a cut-in on the near pod to isolate reflection contributions.

On the first tile the image-wide 95th percentile of display luma fell from 0.773 to 0.702 between A and B. In C it was 0.671. The darker environment put 42.95% of the whole picture near black, much of it empty sky. Judge the interior with a crop before raising exposure. The changes between these three passes are combined art and lighting changes. They do not isolate a renderer improvement.

## Where Loft got in the way

A visibility ray sees the nearest distance returned by the field. When a distant subassembly is skipped, its enclosing box provides a safe step but can make an empty region appear to occlude a broad light. Use a finite enclosure and return zero for its region. A shadow should come from a sampled surface. When we first saw the bands only the key had its own visibility view. [Field transport](../../stdlib/render/field_transport.wgsl) now exposes the rim separately. To check the failure area, focus on (0.07, 0.258, 0.489), use the camera above with a frame height of 1.329 and compare channels 5 (key), 6 (reflected hit) and 7 (rim). Look at the long highlight immediately above the brass rail.

The two spacecraft variants share a frame and a few dimensions. The windshield and projected mullions originally computed the same contours twice. Both now read the sill height and front half-width from `windowSection` in the model. The pressure hull narrows behind the front frame, so its rear taper remains in the geometry. A general window shader would need another example with different curvature and a real interior before defining its contract. A useful library experiment would compare one recessed window and one section of thermal seam on three ships. Measure their appearance and distance-field cost independently at matched screen size.

The [primary pass](../../stdlib/render/field_study.wgsl) allows 242 steps and four samples for a normal. Add five occlusion probes, 56 key steps and 24 for the rim. A reflected hit adds up to 52 steps, four for a normal and 14 for a shadow. This gives an upper bound of 401 field evaluations per beauty sample, or 1,604 at four samples. Most rays exit early. Reducing the sample count for a broad study and checking the small parts in a crop saves work.

This is a still study. The reflected surface uses one secondary hit. The cockpit optical model, approximate metal response, analytic environment and exhaust lights are deliberate simplifications. The illuminated core has no volumetric plume or simulated heat shimmer. For motion, check the subpixel fan edges, contact occlusion and stencil filtering with an actual moving camera.

## Checking the banding diagnosis

A small CPU probe evaluated the field math on the neck before comparing any further pictures. It sampled 16 meridians at angles 0.123 + 0.077 k from the crown, with 181 axial samples from z = 0.664 to 1.384 in steps of 0.004. Retaining only the ceramic surface within 0.0001 of the ellipse gave 2,398 points. Each ray started 0.0021 units above the surface, aimed toward the broad rim at (0.68, 0.23, −0.95). Both versions took the same distance steps.

| Geometry | Adjacent visibility jumps over 0.09 when bounds shade | Jumps with bounds used only for stepping |
| --- | ---: | ---: |
| C, original guards | 139 | 0 |
| Revised, finite boxes | 316 | 0 |

On both versions, 2,387 points changed visibility by more than 0.01. In each case, the old minimum came from a region-zero bound. Tightening the boxes alone made the discontinuities worse. This experiment isolates one light on the neck with an approximate CPU translation of the WGSL. It cannot certify image equivalence or GPU performance.

**GPU check.** With the original geometry and the same 488 × 316 camera crop, the saw-shaped bands disappeared. Across one ceramic panel above the brass rail (x = 130–199, y = 172–191 inclusive, origin at top left), 58 of 1,380 horizontal pixel pairs differed by more than 12 grayscale levels before the visibility fix. Afterward none did. These counts use 8-bit grayscale from the displayed WebPs. The final geometry kept the smooth highlight in a second, 640 × 360 crop. From below at elevation −0.512, the two ramp panels, brass guides and hinge read separately. At full-ship scale the small guide lamps remain easier to see than the seam between the doors.

## From bands to weather

The first planet had clean, evenly spaced stripes visible at every scale. At thumbnail size they resembled wood grain. In the [camera bracket](cinema/modern-key.webp), the same bands bend around three oblong vortices. The broad cloud color and the fine turbulent streaks now have different scales. The sphere carries the storms, so the camera can see different portions of them. The ring plane receives a projected shadow from the planet. Its fine density bands fade as the apparent pixel footprint along the radius grows.

The lower two shots demonstrate the tradeoff. The darker planet at lower right separates the engine cage but dims the underside of both pods. The bright reflection on the left draws attention off the ceramic panel. I kept a sun between those extremes and exposed for the near pod. Compare the rear view to check the engine before deciding whether to turn up its emission.
