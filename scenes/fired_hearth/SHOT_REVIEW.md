# Fired Hearth · Shot review · 21 December

The [standing shot](standing_rider.loft) is ready for a camera and gesture review. The animal can carry a close-up. The [three-soldier test](first_rank_camera.loft) isolates contact at walking pace. A charge still needs acceleration, sustained travel and a readable aftermath. Judge the [direction](NORTH_STAR.md) against a wide frame, a close view of the strain and a fixed-camera stride.

![The standing commander, broadside animal and four escorts in the wide study.](review/wide.webp)

## What changed on screen

The white rhino has a high shoulder, two clean horn arcs and a small eye under a heavy lid. The neck compresses, the hide moves with the joints, and a crest of displaced earth forms near the planted foot. The [earlier Stormwall study](../stormwall_armies_v10/war_rhino_v10.loft) still gives the feet better scale cues through vegetation and has more convincing wear at the straps. The low side view makes the deck and both feet legible. From the front the horn and eye read strongly, but the two feet overlap. Cut to the broadside view before the pull. The far hand can still disappear behind the rib cage.

The [rider](lib/standing_rider.wgsl) shares the animal's shadow and camera field. Both feet ride the sprung deck. The two hands grip separate spindles. One timber tip bends and the return line sags. The portrait supplied the face, mane, hands, paws and material language. The new torso, garment and pose fit this platform. A fixed-length two-bone solve sets each knee and elbow. Cloth, tail, deck and line tension follow authored phase functions. The animal does not respond to the pull yet.

![At peak load, the leading paw bears down and the back leg extends. The nearer hand overlaps the pulling line.](review/profile.webp)

| What to inspect | Measurable expectation |
| --- | --- |
| Footing | Pins 1.263 m apart. In deck coordinates the nearest pad corner is 0.287 m inside the platform. |
| Reach | Across 1,001 phases at five rein loads, the tightest elbow has 36 mm of reach left. The tightest knee has 41 mm. |
| Weight | At full load the torso tilts 32–46° from deck vertical. The pelvis drops 8.9 cm. The near forefoot plants at phase 0.79 and the rider compresses most around 0.852. |
| Rein | A fixed anchor previously required about 13 cm of stretch over one stride. The fifth joint now moves with the bent tiller. With the default sweep, the two six-segment lines are cut to 2.490 m and 2.075 m. |
| Travel | The animal advances 1.94 m once. Repeating the phase alone would snap the root back. A charge needs accumulated motion and a different gait. |

The reach and length figures come from a separate geometric calculation in metres. They establish that the anchors and limb lengths are consistent. They do not measure traction, force, balance or image quality.

At phase 0.855, releasing the line changes torso lean from 45.9° to 9.1°. The midpoint of the lead rein drops from 2 mm to 312 mm below its chord. Both boots stay on the same pads. The path of the rhino is identical. This is the clearest test of what the shot still lacks. The rider needs to influence where the next foot lands.

## Materials and physically based rendering

The eye, horn, hide and indigo have different highlight widths. The [hide shader](colossal_rhino_materials.wgsl) uses an authored microfacet response, roughness around 0.53–0.97 on skin and 0.17 at the eye. The eye also gets a placed glint. [Stretching dermis](../../stdlib/materials/stretching_dermis.wgsl) follows the rest pose and [the shared kit](../../stdlib/materials/hearth_kit.wgsl) handles the rider's wool, leather, metal and cracked ceramic. Shadow maps, screen-space occlusion and bounce, a rim and a film finish contribute to the result.

The hide uses a view-dependent Fresnel term and roughness-dependent highlights. The kit uses separate artist-controlled gloss curves for leather, bronze and glaze. A fixed reflectance of 0.035 in the animal pass, a highlight cap and hand-placed light mean the result is not calibrated across materials. The eye glint and edge light can flatter one camera. At close range, several large creases run in parallel, and some wear sits on wood and armour without a clear source of rubbing. Test the same light sweep at fixed exposure on one buckle, one horn base and one piece of hide before adding more texture. Compare with the rim disabled, with print strength at zero, and at the intended viewing distance.

### What the new scopes tell us

The [display scopes](../../tools/loft_scopes.py) that came in with the cinema work put a number on the gap between the reference and the rider. In both pictures the bright end is almost the same. The reference has room between light and dark for a fold in a sleeve. Our profile jumps from a very dark forearm to pale sky.

| Frame | Darkest tenth ends at | Median | Brightest tenth starts at | Pixels between 18 and 60 IRE |
| --- | ---: | ---: | ---: | ---: |
| [Stance reference](refs/07_standing_rider_tension.jpg) | 24.7 | 50.8 | 88.4 | 55.2% |
| [Profile](rider.json) at the pull, 1152 × 480 | 7.2 | 74.9 | 88.2 | 9.3% |
| Mounted wide, 1152 × 540 | 11.5 | 70.6 | 87.7 | 19.5% |

These are whole-frame Rec. 709 display luma measurements in IRE after the print. The reference contains much more ground. Matching its histogram would sacrifice the sky.

I turned the key while holding the profile, exposure and print fixed. At 576 × 240 with 512-pixel shadows, moving `key_angle` from −1.76 to −0.35 raised the median of a small patch on the cheek from 18.3 to 36.6 IRE. The near sleeve went from 11.0 to 7.5. The intermediate angle, −0.93, also darkened the sleeve. Keep the backlit outline and test light reflected from the deck. Check the cuff, elbow and knee against the bright rein. The three-quarter portrait can carry the face.

The [new grading module](../../stdlib/post/grade_aov.loft) takes separate direct, diffuse and glossy light, albedo, reflectance and geometry. The [rhino camera](colossal_rhino_studio.loft) currently writes combined HDR colour, visibility and depth. For a useful PBR test, expose the three light contributions before the print and verify their sum against the ordinary image. This would let us tell a hot bronze reflection from a painted rim. Adopting another print curve alone cannot make that distinction.

## What the other work buys this shot

The [branch review](../../agent_notes/2026-12-21_branch_consolidation.md) separates three periods. At the split on 14 December, Stormwall already had a crowd and a ragdoll solver. The shared creature materials, directional finishes and browser depth support reached main while the animal was on its own branch. This integration brought the animal and commander together with the landing tests, gait studies and print controls. The mounted pose, two-rein solve, contact map and moving-leg handoff were built during the review.

| Evidence | Action |
| --- | --- |
| The shared creature kit landed on main in `1ac2cc52`. The mounted study now uses it. | Keep the portrait as a face and surface control. Resolve contact and gaze on the moving animal. |
| [Finite landing surface](../../stdlib/motion/body.loft) and [gait audit](../../tools/loft-verify/gorilla_gait.py) | Use the same tests for planted feet, folded knees, deck boundaries and clearance. The lion's two fixed pads need no walking planner yet. |
| [35 mm print](../../stdlib/post/lut3d.loft) from `a1ea1504` | The new camera opts into preserving the HDR sky and dust at visibility misses. Change exposure and print strength together through one live function. Compare the two prints on one frame. |
| [Bronze](../../stdlib/materials/continuum_bronze.loft) and [ceramic](../../stdlib/materials/continuum_ceramic.loft) in `d9bcb028`, with directional roughness in `d81474f0` | Test rubbed metal at one rope guide and glaze on the badge. Follow the wear direction. Keep large cloth and skin areas matte. |
| [Salt Maw](../salt_maw/main.loft) and [wireframe performances](../monolith_golem/STUDIES.md) | Give each forefoot a persistent dust wake. Verify the timing with simple geometry first. Salt Maw's particles belong to a different surface and scale. |
| Browser depth sharing in `0286e433` and refitted mesh acceleration in `843561df` | Use synchronized cameras and depth to inspect overlaps. The cinema path follows posed triangle geometry. The rhino is an analytic field, so switching renderers would first require a geometry and material bridge. |

## The first rank

The four figures in the portrait march in animal coordinates. Their distance from the advancing body stays fixed. The tip of the front horn rises 2.25 m from a root at 3.96 m. A standing soldier can pass under it. Test the foreleg and a braced shield before inventing a horn impact.

[Stormwall Clash](../stormwall_clash/main.loft) has 3,040 troops, 604 close fighters and ten active ragdoll slots. Nine have scheduled wakes and one uses a blade. [The solver](../../stdlib/physics/ragdoll.wgsl) predates this branch. It has twelve nodes including the weapon tip, eleven bones and thirteen joint limits per body. The old path only projects an external collider against an already active body. Its behaviour remains the default.

The [new moving-capsule path](../../stdlib/physics/ragdoll.loft) accepts each capsule’s previous and current endpoints. At 240 Hz for the three tested frame rates it checks the posed joints and the weapon tip against the interpolated surface, wakes on a closing contact and transfers velocity along the contact normal. Active bodies slide relative to that moving surface. This samples motion at substeps. Very fast, thin objects can still pass between samples.

[The contact map](contact_study.loft) places a stationary stock pose at each lane offset and samples the same animal field as the camera. It reports possible contacts. The pose stays standing throughout the test. A geometric overlap is not a simulated collision.

The [diagnostic](first_rank.loft) and the [shot](first_rank_camera.loft) both use the [same near foreleg](first_rank_stride.wgsl). Each lion has the same body ID at rest and in motion. The [drawn figures](first_rank_visible.wgsl) use the actual joint positions in both light and camera passes. The tunics, bucklers and manes add visible volume beyond the simulated skeleton. This is a one-second walk followed by a hold, with a stationary first rank. There is no bracing response or independent shield contact yet.

The distinction between the field and the collider matters. The detailed hide reaches a joint radius at 2.05 m off centre. A separate calculation using the four collision capsules predicts a 26 mm miss there. Moving the second soldier 5 cm inward gives about 24 mm of overlap against the upright pose. Keep the two measurements separate when staging contacts.

### What happened in the take

![The planted foreleg at frame 22. The first soldier has fallen and the other two are still on their feet.](review/landing.webp)

At 0.917 s, the first soldier is already down. The second has started to turn. The soldier on the right is still standing clear. This is [frame 22 of the recorded take](../../tools/loft-verify/first_rank.py), counted from zero at 24 frames per second.

**First touch.** At all three frame rates, reconstructing the 240 Hz substeps from the exported capsules puts the first contact on the first man's head at 0.5917 s. The next soldier's sword hand catches at 0.7083 s. The third soldier stays upright. At 24 fps the closest of his twelve joint spheres stays 0.76 m clear of the four capsules. The shield and outer clothing extend beyond these spheres.

**What the camera captures.** The [GPU check](../../tools/loft-verify/first_rank.py) records the first frame in which each soldier leaves the standing pose. The three distances below are offsets from the centre line. Times are the ends of those frames in seconds from the start of the walk. The last two columns are the worst readings at frame boundaries, including the sword tip. A peak between samples can be higher.

| Frames per second | At 1.25 m | At 2.00 m | At 2.90 m | Peak speed | Largest bone length error |
| ---: | ---: | ---: | --- | ---: | ---: |
| 24 | 0.625 | 0.708 | Clear | 15.37 m/s | 5.2 mm |
| 30 | 0.600 | 0.733 | Clear | 13.66 m/s | 21.9 mm |
| 60 | 0.600 | 0.717 | Clear | 16.05 m/s | 22.5 mm |

Both struck soldiers end with their chests 0.15 m above ground. The third stays at 1.45 m. Shifting the leg 3 m away leaves all three standing. Over 73 frames at 24 fps, the two scenes produced identical bytes for nodes, state, colliders and contact records. The existing static-collider smoke scene retained its node, state and contact bytes for 85 frames.

The GPU keeps only the strongest body contact in each frame. At 24 fps, the initial head contact transfers an estimated 26.8 N·s. A larger 68.8 N·s chest impact 33 ms later replaces it in the record. At 30 and 60 fps the first frame ends at 0.600 s, with the head contact still the strongest on record. Keep contact onset, point, normal and peak impulse separate when triggering animation or sound.

The second soldier received only 1.05 N·s at the right hand in the 24 fps take. Both soldiers lost all muscular control. The second fall is a useful warning. A hand brushing a moving animal should allow a step to recover balance. The untouched soldier also needs a decision. At present he watches motionless while the other two fall.

In an earlier take the weapon could be about 65 mm inside the moving leg before its owner woke. Projecting that overlap out in a single substep produced a 30.9 m/s tip speed at 60 fps. The weapon now participates in the first contact and rests behind its owner's hand. After position correction the solver removes relative motion along each rigid bone. The limits stayed at 20 m/s and 40 mm.

## What the engine still needs for this scene

1. **The rider must affect the path.** Feed the difference in line tension into a bounded head turn and the next planted foot. Track accumulated root travel through a second stride. Compare slack and loaded paths under the same camera.
2. **The two contact surfaces must agree.** Expose the first hit, joint, signed clearance and contact normal on the shaded image. Flag a visible overlap before the simulated wake. Repeat at the shoulder and chest before adding speed.
3. **Keep a short interval replayable.** Loft already has checkpoints for motion state and a clip resume path. This custom schedule keeps the joints and activation flags in two separate tables. The verifier restores both and the exact recorded clock for stills. A general review tool should bind those tables, driving pose, actor IDs and camera to one saved take. Let artists inspect images when hardware timing is unavailable. Keep performance gates strict.
4. **Earn the crowd.** Let one fighter raise a shield, another turn clear and a third fall. Give the shield a real release, carry dust forward in world space and keep the fallen character and shield visible. Then use three staggered ranks of 8–12 actors. Spend active simulation on bodies close to the camera.

## Time spent

The first 53 minutes went mostly to identifying the split work, resolving overlapping histories, checking compatibility and recovering an interrupted checkout. The revised direction arrived at 04:28 UTC. The first mounted version was committed at 04:40. Its render waited 16 minutes 52 seconds for a slot. Seeing the hands, tail and trumpet together exposed problems that the separate portraits had hidden.

Through 07:05 UTC, the integration checkout had finished 16 GPU jobs in the shared scheduler, counting tests and failed runs and excluding cancellations. The median job queued for 22 minutes 44 seconds and held a slot for 22 seconds. These are separate medians, with overlapping waits and ongoing work in the checkout. They measure review latency. They cannot establish renderer throughput.

I split the image questions into too many submissions. The expensive mistake was learning about the silhouette late. The useful engineering was making the measurements and the camera agree. One of the first geometry checks exposed a line stretching by about 13 cm. The three-person test then revealed that the sword tip, the hand and the chest all deserve different responses.

Next time, use [the small review command](README.md#reproduce-the-shot) as soon as the animal and commander are available. It groups the wide, pull, release and both views of the landing into one request. Use the wait to check anchors, the motion of the foot and reach. Keep wider integration and release verification in a separate batch. The most valuable next image is a second footprint that moves when the rider steers.

The [Metal recovery log](../../agent_notes/2026-12-21-metal-recoveries.md) explains why a nonblack frame can still contain a missing strip. A timed sheet also stopped on invalid timestamps. Keep the timing failure visible. Use the small untimed preview in the [scene guide](README.md) to inspect the composition, and stop on any device recovery. A full-resolution banded render still needs a controlled test on an isolated machine.
