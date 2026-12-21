# A fold with an underside

The three images to keep together are Grassland arm1-028 (foot), Grassland arm1-026 (head) and V9-019 (nose). The new comparison is in `out/fired_hearth/rhino_anatomy/index.html#selected`. The clay views run the same signed distance field as the lit animal, with the gear hidden. Colour and fine bump are switched out for a neutral material. No hand-built mesh is involved.

## Save the motion

The owner liked the leg timing, the clay and the skin animation on 21 December. Preserve the planted interval and limb angles. The [local four-leg walk](../scenes/fired_hearth/lib/colossal_rhino.wgsl) is authored here. [Loft's adaptive walker](../stdlib/motion/gait.loft) is still available for choosing where a foot lands. Its replanning is unnecessary for this straight step. The rider already uses the [two-link solve](../stdlib/motion/solve.loft).

- The loaded cheek has a bank, an overhanging lip and a return. A cut along Z at X = −2.710, Y = 3.910 m through the short step has one crossing at phase 0.340 and three at 0.855. The gap at the second pose is about 59 mm. Check the lining from below as well as in profile.
- [overlap_fold](../stdlib/sdf/shape_detail.loft) is the shared part of the shape. A support used by the next fold has to be continuous even outside its own visible surface. Two samples 0.125 mm apart under the ear used to differ by more than 25 mm in field value. Tapering the support at its limits removed that jump. At gain 1.25, none of 55,763 clay hits in the 560 × 420 quarter-density check landed more than 1 mm inside by field value. Eleven had previously been more than 10 mm inside. This is a sampled check.
- The diagonal from the hip to the tail has a flatter turn. With the long step at phase 0.72 and Y = 4.06 m, the measured 45° radius changed from 1.7325 to 1.5325 m. The added calf changes the point of the hock in silhouette. The joint centres and the three nails follow their old paths.

## Isolate inertia from the walk

Keep the camera in the skull frame. Hold the pose at 0.855, use a 4.4 m stride and sweep `brake_time` from 0 to 1.5 seconds. Zero bypasses the experiment. Compare the same frame in modes 4 (clay) and 5 (hide). This is a prescribed acceleration of the support. The test does not change the trajectory of a foot or run a collision against the reins.

With speed √(4.4 × 1.94) m/s, drive a single damped mode at constant acceleration for 5/24 s. The [existing exact spring](../stdlib/motion/solve.loft) carries position and velocity into the unforced interval. For poles −4 ± 9i, the predicted maximum is 149 mm at 0.248 s followed by −37 mm at 0.597 s. These are artistic settings. A point on the outside follows a different arc from the spring coordinate.

In each horizontal section, convert an ellipse into a unit disc. Rotate by a function of squared radius and height, then reverse the scale. Radius and height are unchanged. This shear in polar coordinates has unit determinant. Its inverse is the same twist with opposite angle. Sample the field and the material chart through that same inverse exactly once. The two sides taper to zero before the midline. The method preserves volume but needs a separate contact model to press against a strap.

## Follow the load

Each hand now pulls on its own iron in the brow. The [bend of the hook](../scenes/fired_hearth/head_tackle.loft) returns under the lifted skin. A pair of ridges follows the pull, then opens as the load comes off. The halter and the hoop in the nose are separate. On the horn, two teeth flank a stamped pendant. The shortest bead ran 6 mm into the most upright horn. Tilting its suspension eye outward as the shaft stands up left 19.6 mm there and at least 13.1 mm across six sampled settings. These are field values at the bead centre less its radius, measured at 96 phases each.

The [pad](../scenes/fired_hearth/colossal_rhino_deck.loft) follows the back under the board, bunches on the free side of a strap and shares the movement of the girth under it. The free edge uses the harmonic response to heave and pitch. At the board centre its relative travel is ±32 mm with a 103 ms lag on the short stride, ±13 mm with a 77 ms lag on the long one. The pendants also use support acceleration with their own lengths and pivot positions. The approximation assumes steady travel. It has no memory of a sudden turn and cannot solve cloth self-contact.

A sweep of 25 phases at each of six settings varied stride, pull, shoulder height, horn reach and pitch. At 65 samples per wire both ends stayed inside their attachments, with no blocked interior samples. Raising the shoulder to 7 m required up to 348 mm of extra lift. Inspect the lines from above, and the edge of the board from below, before changing that clearance.

## Reuse the motion in Loft 2.1

The isolated test in `6d810512` measured 148.865 mm at 0.2475 seconds, then −36.847 mm at 0.5967 seconds. A surface mark near (−2.89, 3.501, 1.952) moved 176.9 mm forward at frame 6 and 43.5 mm back at frame 14. The field residual was below 0.57 µm and the pigment coordinate error below 0.80 µm at 6,084 moving surface samples. Across 61,180 probes the maximum numerical volume error was 0.000291. The values describe this pose and test load.

[The spring](../stdlib/motion/springs.loft) and [the inverse twist](../stdlib/motion/skin.loft) can now be used separately. A new creature supplies the sign of acceleration, the spring frequency, damping ratio and the extent of mobile tissue. Give each surface point to the same inverse in the distance query and in the material lookup. Keep a conservative step bound wherever the chart stretches. Here is the use in the [rhino](../scenes/fired_hearth/colossal_rhino_body.loft), with one unit disc per horizontal slice.

```loft
let state = spring_pulse(drive: speed / stop, duration: stop * 1s,
  hz: w / 6.283185307, damping: 4.0 / w, elapsed: brake_time * 1s)
let uv = untwist_disc(q, 0.6, (state.x / (1.5 * 0.525)) * slack)
```

The regression in [queue8_motion](../tests/queue8_motion.rs) catches lost velocity at release, the zero-frequency limit, an unpinned border, an inverted rotation and changes in area through the shear. The shared layer has no dependency on a head, a gait, a material or a renderer.

The [cross section](../stdlib/sdf/shape_detail.loft) is now Loft too. Use the distance to the parent surface and a signed distance across the seam in metres. Taper the length along its path with `extent`. The root lies on the positive side of the seam. Increasing `load` allows the lip to turn back over its support.

```loft
let cheek = overlap_fold(d: skin, u: seam, radius: 0.22m, extent: side, load: pressure)
```

A scene still has to supply the path, available tissue and load. A second fold can sit on the result. Take the nearer field for branches sharing one bed. Account for the slopes of the path, radius and masks when choosing the march bound. The four recordings used to check this move were the profile, the hook from above, the face in daylight and the peak of the braking test. With camera, materials and gear held at `0bf0d526`, the four CPU display buffers matched byte for byte. Across both strides, the camera and diagnostic contact streams also retained all four table hashes.
