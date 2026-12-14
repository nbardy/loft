# Opening the original retro drive

The [still](../serenity/main.loft) and [flight](main.loft) share the retro [hull](../serenity/form.wgsl) and [finish](../serenity/finish.wgsl). The inspection scene leaves the drive controls at zero, preserving the original fixed cage, amber vents and weathered paint. The flight shader selects `chromeAmount` for the frame. The host supplies [three samples](sparks.js) around each frame. [The shader](sparks.wgsl) interpolates `burn` for each shutter sample.

| Control | Effect |
| --- | --- |
| `burn.x` | Seconds, used for the wave of light traveling aft |
| `burn.y` | Opening from 0 to 1, spanning 0.79 radians |
| `burn.z` | Heat from 0 to 1, driven by flash energy, pressure, the pause and ignition |
| `burn.w` | Thrust from 0 to 1, raising nozzle output and extending the reflected jet |
| `chromeAmount` | 0 keeps the worn warm plating. 1 polishes the exposed plates to cool nickel |

Both flight finishes keep the bright red coupling at z = −0.896, the lettering, solar cells, glass, copper fittings and turbine markings. Apply polish before cutting seams, rivets and louvers into the coating. Otherwise the highlights will fill the engraved lines.

## Delayed replies

The [engine](fireflies.js) creates new fireflies as fuel arrives. At each 96 Hz tick it adds the incoming fraction to a running total and spawns one firefly for each whole unit. The film starts the intake 125 ms before the camera opens. Its base feed is 80 per second. Chamber light raises the flow by up to 12%, pressure restricts it by up to 85%, and the supply closes before ignition. Each arrival gets a fresh ID, phase, motion, lifetime of 9–17 seconds and its own pending signals. The engine retires a firefly when its life ends or it passes the end of the visible jet.

The clock follows [Nicky Case’s Fireflies](https://ncase.me/fireflies/) and the [neighbor rule in the source](https://github.com/ncase/fireflies/blob/gh-pages/js/index.js#L212-L245). At phase 1 a firefly flashes and resets to 0. Each nearby flash multiplies the receiver’s current phase by `1 + pull`, capped at 1. For example, a phase of 0.8 becomes 0.828 at the default pull. A newly reset clock barely moves. Direct nudges arrive together on the next tick so array order cannot steer a wave.

| Sender | Clock | Range in model units | Pull | Glass echo |
| --- | ---: | ---: | ---: | --- |
| Film, inside | 0.80 Hz | 0.21 | 3.5% | On |
| Film, outside | 1.63 Hz | 0.56 | 5.6% | Off |
| Lab defaults | 0.80 Hz | 0.22 | 3.5% | Off |

For a reflection, mirror the sender through the local tangent plane of the glass. A direct neighbor inside the vessel can get a second nudge if the reflected path is shorter than 0.42 units. Add four ticks plus path length divided by 1.84 units per second, rounded up to a tick. Reflected pull starts at 3.5% of the direct pull and falls linearly to zero. These delays model the response of the fireflies. Each one retains its phase through the nozzle as the current speeds up and the color turns orange.

### Live WebGPU simulation

The [schedule](swarm.loft) runs four [compute passes](swarm.wgsl) per 1/96 second. Each pass reads the preceding dispatch’s writes.

| Pass | Work |
| --- | --- |
| Feed | Integrate fuel and the launch valve, issue new IDs and clear the grid. |
| Drift | Advance trajectories and clocks, consume delayed replies and insert live slots into a 16³ spatial grid. |
| Signal | Only flashing senders visit adjacent cells. Test Euclidean distance before queuing a direct or reflected reply. |
| Collect | Compact live slots in order and integrate sector lights, spill, pressure, hinge motion and the circular mean of the clocks. Write the draw arguments. |

A 3,072-slot pool bounds memory. Even at 140 births per second with a 12% light boost and a 17-second lifetime, at most 2,666 births overlap. A slot gets a fresh identity and a cleared 32-tick inbox on reuse. Simultaneous nudges add their base-2 logarithms as fixed-point integers with 22 fractional bits. This makes delivery independent of the order in which GPU threads traverse the cells.

The [browser](swarm-gpu.js) uploads 64 bytes of controls per submitted frame plus 16 bytes per drag segment. The [chamber shader](lantern.wgsl) draws six vertices per live firefly using the count in the vessel buffer. Only the meters read back state, 32 bytes asynchronously at most ten times a second. The browser limits the queue to two frames. Slow devices can fall behind real time.

For reproducible edits, the film, sound and mesh sample a separate seeded JavaScript recording made once on load. The live GPU and CPU versions share the rule. Fixed-point nudges, floating-point precision and independent gesture randomness can change individual trajectories. The GPU flight test exercises the timed valve and hot exhaust. The interactive lab keeps the valve shut.

On Chrome with SwiftShader, the [WebGPU test](../../tools/loft-verify/serenity-swarm.cjs) measured **0.919** clock alignment with nudges and **0.032** without them. The meter differed from a double-precision recalculation by less than 0.000002. The test checked 250 direct contacts against all pairs, saw 190 clocks diverge after the echo delay, and scattered exactly the six clocks inside a projected brush stroke. It drained 520 live fireflies to zero and counted 80 new ones after reopening the feed for a second. Enabling the phase arcs changed 3,907 green-channel pixels by over 64 levels in a fixed test frame. These measurements check behavior on a software adapter. Hardware throughput remains unmeasured.

### What the run shows

The film spawns 510 fireflies in all, with 471 alive at the peak. Internal flashes charge a leaking reservoir and drive a damped hinge. The edit controls the valve and the final ignition. The first spark passes the midpoint of the color transition at 8.99 s. At 12.96 s, 201 of the 368 active sparks have crossed that point. The pilot briefly falls to 1% thrust before the main jet reaches full output at 13.19 s.

| Seconds | 0 | 1 | 3 | 6 | 9 | 12 | 14 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Active | 10 | 90 | 251 | 430 | 467 | 434 | 0 |
| Hinge travel | 0% | 0% | 2% | 20% | 56% | 90% | 100% |

In the [lab test](../../tools/loft-verify/serenity-emission.cjs), the length of the average clock vector measured **0.913** with nudges and **0.031** without them over the last two of eight natural cycles. This statistic is 1 when all clocks point the same way, even across the phase reset. Both runs start empty with the same seed and inlet settings. Closing the feed leaves 537 fireflies to expire in the coupled run. Reopening it for one natural cycle creates 100 new identities.

The preview tests sparks against opaque depth after glazing. The field renderer allows light through the bulb on region 7, with distance and station limits to exclude the nozzle. Both use a short streak along projected velocity, with a longer red-orange trail outside. The interior uses a polar intake map behind the actual 3D motes. It supports the fixed axial lens, its roll and focal-length change.

## Light transfer

The flight shader and preview interpolate light between eight angular sectors of the drum. Outside the glass, one falloff-weighted centroid approximates the light returned by the hot sparks to nearby metal. Every spark is still rendered separately. The preview stores diffuse transport and solar visibility at the four [opening and pressure pairs](pose.js). Only adjacent poses are blended. Over 96 Hz samples through 14 seconds, the maximum difference between the live mid-arm bow and the bow represented by the lighting poses falls from 0.06883 for two unbent poses to 0.01701 model units. This tests the pose coordinate used for lighting. The mesh itself follows live pressure.

For each exposure the host merges the three shutter samples by ID. When a firefly dies, its last position fades to black instead of joining the trajectory that takes its place in memory. The host bins swept footprints, including defocus and trail length, on a 32 × 16 grid. A tile has one occupancy word and one mask word per 32 distinct IDs in this exposure. An empty frame takes 2,272 bytes. The streaming GPU buffer grows as needed and leaves the hull bake intact. The field visibility cache compares cumulative travel over the shutter so hinge rotation and changing bow cannot cancel each other.

At 1440 × 624 the [browser study](ultra-study.cjs) found all 101,056 projected live centers in their bins across 432 frames. The largest packed frame used 78,208 bytes. There were 727,079 candidate pairs of tiles and lights, down from 57,692,160 with every light in every tile. This measures skipped work. It does not establish a speedup. The [shader check](../../tools/loft-verify/serenity-sparks.cjs) compared 14 exposures at 240 × 104 on SwiftShader, including the Bridge cut, a refracted view through the chamber and an empty frame after launch. The maximum absolute channel difference in linear light was zero.

The browser divides large field renders into separate GPU submissions. With the ship in view the cap is 131,072 potential primary samples per draw at film quality or 262,144 at lookdev quality. A fragment still sees its original pixel and shutter coordinates. Later draws preserve the other tiles, and bloom runs once across the assembled frame. These submission boundaries are independent of the 32 × 16 emitter grid.

## Hinge layout

The nose faces +Z. Write the station aft as t = −z. In a cross section the eight bright slots lie on multiples of 45°. The staves lie between slots, so each journal runs along a tangent at angle π/8 + kπ/4, radius 0.472 and station 1.354. First add 0.1 times pressure times a half sine between stations 1.354 and 2.194 to the local radius. Apply the inverse transpose of this shear to the normal. Rotate the radial coordinate and station by −0.79 times the opening relative to that journal. The tangent coordinate stays fixed. The field query uses the inverse rotation.

The steel shoulders, aft skid lengths and split feed pipes follow their staves. The forward skid sections stay on the coupling. Fixed seats at radius 0.436 and station 1.32 support telescoping links. The far ends ride on lugs at rest radius 0.399 and station 1.621. The luminous pressure vessel stays on the thrust axis, with its nozzle face at (0, 0, −2.252).

Material IDs 21 through 24 indicate articulated plate, steel, lining and bronze. Map each hit and normal back to the closed pose, subtract 20 from the ID, then use the original surface charts. Rotate the perturbed normal back before shading. This keeps the engraving and oxide stains attached through the swing. Region 7 marks the drum, vent faces and nozzle.

The nearest patch of chamber and an axial source moving aft from the nozzle supply reflected heat in the current pose. Both have limited reach. The tail stays outside the static indirect bake. The [wake](wake.wgsl) handles projected exhaust and optical effects.

## Clearance study

The moving tail box has a 1.20 radial half-width. The primary ray filter uses 1.25 and the hull sphere uses 2.7. A CPU sweep sampled 65 openings including both stops, three pressures and 201 stations along the runner, shoulder and shell. The original lower tip could cross into its neighbor’s sector and turn around the wrong pivot. In flight the final 0.43 units of the runner now taper and curve inboard.

| Sampled quantity | Result in model units |
| --- | ---: |
| Largest distance from the thrust axis | 1.0738 |
| Largest distance from the hull origin | 2.4343 |
| Farthest station aft | 2.3540 |
| Smallest runner clearance to a sector boundary | 0.0204 |

These discrete samples do not prove continuous collision clearance. For a visual check, hold the aft camera still, compare closed, halfway and fully open at constant heat, then compare both finishes at the same pose. The same paint chips should remain visible beside each moving brace.
