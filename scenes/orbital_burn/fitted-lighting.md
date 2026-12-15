# Lighting the fitted flight

## Coverage and draw order

[The schedule](fitted.loft) advances the swarm at 96 Hz. Both exposures use the same pose and particle positions. [The camera](fitted-view.wgsl) shifts the projection by (−0.25, −0.125) and (+0.25, +0.125) pixels. Each exposure has its own four-sample HDR and depth targets. MSAA resolves triangle coverage. The two projections also sample material detail at different positions.

Each exposure draws the sky, opaque hull, intake, resident coals, glazing, then escaped droplets and glass strikes. [The sprite shader](fitted-motes.wgsl) tests all four depth samples. Glazing attenuates the resident light already on the plate and writes depth. A droplet in front adds its light afterward. A nearer pane can still hide it.

[Forward film](../../stdlib/engines/forward_film.loft) averages the eight coverage samples in linear HDR before focus, glare and the display curve. The [jump](jump.wgsl) adds the pressure front, exhaust and streaks in display space.

## What the glass transmits

[The flight shader](surface.wgsl) treats the quartz as parallel faces with refractive index 1.46 and thickness 0.005 in hull units. Refraction offsets the start of the gas ray. Its direction stays parallel to the incident ray. [The chamber](corona.wgsl) takes 16 midpoint samples along the interior chord. Each step multiplies transmission by `exp(-density * stepLength)`. For the 16 [clustered emitters](fitted-gas.wgsl), foreground absorption uses the fraction of the chord in front of each source.

The resulting alpha is `1 - (1 - Fresnel) * transmission`. [The draw entry](fitted-surface.wgsl) converts premultiplied radiance to straight color for alpha blending. The windshield starts at 91% transmission before Fresnel and gasket grime.

## Where the approximations show

The opaque nozzle face closes the mesh. [The intake](bore.wgsl) and its sparks share a projected opening of radius 0.080. Inside it, the chamber bypasses nozzle depth. Scrub **Flight** through 4.03 and 4.70 seconds to see the coals through the lip. The exterior sprite style finishes blending at 6.7 seconds. The opening fades from 5.55 to 7.15 seconds, retaining full chamber sprite footprints until it closes.

In **Hangar**, [the deck](hangar.wgsl) receives the mesh shadow. Soft ellipsoid silhouettes approximate hull reflections, so the floor omits fine hardware. Use **Light & lens → Retract** to inspect foot contact.

## Material checks

Compare **Weathered** and **Chrome** in **Rivets**. [Rolled alloy](../../stdlib/materials/rolled_alloy.wgsl) supplies filtered relief, coating wear, scoring and anisotropic light response. The scene assigns paint IDs, hinge coordinates and lamp positions. **Occlusion / sun / glow** maps those three lighting terms to red, green and blue respectively.

### Which scratches survive the pullback?

The old lens faded the entire scoring layer out by frame 289 (6.02 s at 48 fps). The material then applied a second fade based on surface area. At 10.25 s the camera could erase a cut that was still wide enough to see. A 0.003-unit cut across the focal plane spans about 1.18 pixels during the bank and 23 pixels at the Rivets magnification.

[Rolled alloy](../../stdlib/materials/rolled_alloy.wgsl) now uses the local footprint, so a nearby panel and a distant panel in one frame can receive different filtering. The two surface derivatives give the long and short axes of a pixel on each chart. The short axis chooses the mip level, with the ratio capped at 4:1. One, two or four samples cover the long axis. At each transition the new sample positions start together. The filter blends the slope moments into a single coarse average as the scoring die passes from 16 to 48 texels per pixel.

Up close, the walls of the cut change the normal, metal exposure and color. At a distance we estimate how much of the pixel is scored and fit one GGX peak to that mixture. The coverage fit is calibrated to this die. A different scratch distribution needs a new fit. Compare the same timestamp in **Normals** and **Roughness** as the camera backs away. Look for gradual loss of individually resolved grooves, a broadening reflection and no sudden change across the hull.

[The ship shader](surface.wgsl) adds larger rubs and streaks on the exterior. The larger die spans 2.74 hull units. Its marks stay in the resting coordinates of each moving part. The forged cheek retains its own finer finish. The darker castings, heat tint and reflected exhaust use the existing lighting rig. The [drive coupling](collar.js) has separate jaws, recessed louvers, clamps and copper lines that cast shadows. This gives the joint structure at the scale of the whole ship.

### Matched crops

[Slide between renders](../../design_docs/screen_studies/serenity-closeups/index.html#compare) at frame 492. The table uses uncompressed Chrome WebGPU captures at 2400 × 1040 before the WebP and movie encodes. Bounds are x, y, width, height from the top left. Display luma uses Rec. 709 weights on RGB8. Local contrast is the mean absolute luma difference between adjacent pixels across both axes.

| View and crop | Measure | 660e45c5 | Revised |
| --- | --- | ---: | ---: |
| Flight hatch (1080, 300, 286, 110) | Portion above 230 | 5.18% | 1.49% |
| Flight hatch | Mean luma | 91.83 | 74.53 |
| Flight pod (1340, 685, 234, 126) | Local contrast | 7.28 | 8.02 |
| Rivets cheek (610, 100, 730, 650) | Local contrast | 6.13 | 6.06 |
| Cowl skin (640, 240, 810, 474) | Local contrast | 2.69 | 2.65 |

The hatch is darker overall. Some small highlights remain on the curved edges. The pod shows more contrast, while both close-ups retain almost all of theirs. These measurements depend on the pose and light direction. They cannot establish realism or temporal stability on their own.

### How much survives the movie?

The [player check](../../tools/loft-verify/serenity-loft-show.cjs) decodes the packaged AV1 stream and inspects the same frames in live 3D. Chrome 159 on Apple Metal reproduced the pre-encode RGBA hashes at frames 80 and 492. The decoded frame at the bank had a mean absolute channel difference of 2.39 on the 0–255 scale. The hull crop measured 6.23. The fitted ratio of decoded to live luma gradients was 0.775 on the hull and 0.756 on the pod. The opening chamber measured 0.802 at frame 80. These ratios compare the strength of aligned edges, and depend on the encoder, decoder and crop.

To judge fine scoring, pause the film and use **Inspect frame in 3D** at **Film · 2400**. To judge a change to the filter, use the uncompressed live pixels and keep the camera, finish, grid and clock settings fixed.
