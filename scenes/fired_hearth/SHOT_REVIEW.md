# Fired Hearth · Shot review · 21 December

The [standing shot](standing_rider.loft) is ready for a camera and gesture review. The animal can carry a close-up. The charge still needs a convincing change in speed, a first contact and an aftermath. Judge the [direction](NORTH_STAR.md) against a wide frame, a close view of the strain and a fixed-camera stride.

## What changed on screen

The white rhino has a high shoulder, two clean horn arcs and a small eye under a heavy lid. The neck compresses, the hide moves with the joints, and a crest of displaced earth forms near the planted foot. The [earlier Stormwall study](../stormwall_armies_v10/war_rhino_v10.loft) still gives the feet better scale cues through vegetation and has more convincing wear at the straps. In the current wide frame the feet of the commander can coincide. Cut to the broadside view before the pull.

The [rider](lib/standing_rider.wgsl) shares the animal's shadow and camera field. Both feet ride the sprung deck. The two hands grip separate spindles. One timber tip bends and the return line sags. The portrait supplied the face, mane, hands, paws and material language. The new torso, garment and pose fit this platform. A fixed-length two-bone solve sets each knee and elbow. Cloth, tail, deck and line tension follow authored phase functions. The animal does not respond to the pull yet.

| What to inspect | Measurable expectation |
| --- | --- |
| Footing | Pins 1.263 m apart. In deck coordinates the nearest pad corner is 0.287 m inside the platform. |
| Reach | Across 1,001 phases at five rein loads, the tightest elbow has 36 mm of reach left. The tightest knee has 41 mm. |
| Weight | At full load the torso tilts 32–46° from deck vertical. The pelvis drops 8.9 cm. The near forefoot plants at phase 0.79 and the rider compresses most around 0.852. |
| Rein | A fixed anchor previously required about 13 cm of stretch over one stride. The fifth joint now moves with the bent tiller. With the default sweep, the two six-segment lines are cut to 2.490 m and 2.075 m. |
| Travel | The animal advances 1.94 m once. Repeating the phase alone would snap the root back. A charge needs accumulated motion and a different gait. |

The reach and length figures come from a separate geometric calculation in metres. They establish that the anchors and limb lengths are consistent. They do not measure traction, force, balance or image quality.

## Materials and physically based rendering

The eye, horn, hide and indigo have different highlight widths. The [hide shader](colossal_rhino_materials.wgsl) uses an authored microfacet response, roughness around 0.53–0.97 on skin and 0.17 at the eye. The eye also gets a placed glint. [Stretching dermis](../../stdlib/materials/stretching_dermis.wgsl) follows the rest pose and [the shared kit](../../stdlib/materials/hearth_kit.wgsl) handles the rider's wool, leather, metal and cracked ceramic. Shadow maps, screen-space occlusion and bounce, a rim and a film finish contribute to the result.

This is a hybrid. The materials do not share one energy-calibrated reflection model. The eye glint and edge light can flatter one camera. At close range, several large creases run in parallel, and some wear sits on wood and armour without a clear source of rubbing. Test the same light sweep at fixed exposure on one buckle, one horn base and one piece of hide before adding more texture. Compare with the rim disabled, with print strength at zero, and at the intended viewing distance.

## What the other work buys this shot

| Evidence | Action |
| --- | --- |
| The shared creature kit landed on main in `1ac2cc52`. The mounted study now uses it. | Keep the portrait as a face and surface control. Resolve contact and gaze on the moving animal. |
| [Finite landing surface](../../stdlib/motion/body.loft) and [gait audit](../../tools/loft-verify/gorilla_gait.py) | Use the same tests for planted feet, folded knees, deck boundaries and clearance. The lion's two fixed pads need no walking planner yet. |
| [35 mm print](../../stdlib/post/lut3d.loft) from `a1ea1504` | The new camera opts into preserving the HDR sky and dust at visibility misses. Change exposure and print strength together through one live function. Compare the two prints on one frame. |
| [Bronze](../../stdlib/materials/continuum_bronze.loft), [ceramic](../../stdlib/materials/continuum_ceramic.loft) and directional roughness from `d81474f0` | Test rubbed metal at one rope guide and glaze on the badge. Follow the wear direction. Keep large cloth and skin areas matte. |
| [Salt Maw](../salt_maw/main.loft) and [wireframe performances](../monolith_golem/STUDIES.md) | Give each forefoot a persistent dust wake. Verify the timing with simple geometry first. Salt Maw's particles belong to a different surface and scale. |
| Browser depth sharing in `0286e433` and refitted mesh acceleration in `843561df` | Use synchronized cameras and depth to inspect overlaps. The cinema path follows posed triangle geometry. The rhino is an analytic field, so switching renderers would first require a geometry and material bridge. |

## The first rank

The four figures in the portrait march in animal coordinates. Their distance from the advancing body stays fixed. The tip of the front horn rises 2.25 m from a root at 3.96 m. A standing soldier can pass under it. Test the foreleg and a braced shield before inventing a horn impact.

[Stormwall Clash](../stormwall_clash/main.loft) has 3,040 troops, 604 close fighters and ten active ragdoll slots. Nine have scheduled wakes and one uses a blade. [The solver](../../stdlib/physics/ragdoll.wgsl) predates this branch. It has twelve nodes including the weapon tip, eleven bones and thirteen joint limits per body. A moving external capsule currently enters the projection loop only after a body wakes. Feeding it a rhino collider alone cannot wake a posed soldier.

[The contact map](contact_study.loft) places a stationary stock pose at each lane offset and samples the same animal field as the camera. It reports possible contacts. The pose stays standing throughout the test. A geometric overlap is not a simulated collision.

1. Keep one soldier ID across the formation, the flinch and the fall. Expose moving foreleg and shoulder volumes with previous and current transforms. Test their sweep before the wake decision, carry through the animated velocity, and use relative speed at the contact.
2. Put the troop, creature and debris into compatible camera depth, visibility and shadow buffers. Keep dust behind a nearby silhouette. Let a shield rotate away, then settle and stay visible.
3. Record a short deterministic interval with checkpoints, contacts and actor IDs. Replay at 24, 30 and 60 Hz. Watch one direct hit, one glancing contact and a clear miss. Check that a miss stays standing, the first contact agrees within one frame, and no second body appears at the switch.
4. Once those cases read, try three staggered ranks of 8–12 figures. Reserve articulated simulation for the people the camera can resolve. Expand the background last.

## Time spent

The first 53 minutes went mostly to identifying the split work, resolving overlapping histories, checking compatibility and recovering an interrupted checkout. The revised direction arrived at 04:28 UTC. The first mounted version was committed at 04:40. Its render waited 16 minutes 52 seconds for a slot. Seeing the hands, tail and trumpet together exposed problems that the separate portraits had hidden.

Next time, freeze one camera on the pair as soon as the two source studies are available. Spend the first review on the outline and one landing. Run the wider integration and verification while the short sequence is queued. Commit a camera graph with the pose so the next review can start at the same shot.
