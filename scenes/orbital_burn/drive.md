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

The [engine](fireflies.js) creates new fireflies as fuel arrives. At each 96 Hz tick it adds the incoming fraction to a running total and spawns one firefly for each whole unit. The film starts the intake 42 ticks (437.5 ms) before the camera opens. Its base feed is 116 per second. Chamber light raises the flow by up to 12%, pressure restricts it by up to 85%, and the supply closes before ignition. Each arrival gets a fresh ID, phase, motion, lifetime of 9–17 seconds and its own pending signals. The engine retires a firefly when its life ends or it passes the end of the visible jet.

The clock follows [Nicky Case’s Fireflies](https://ncase.me/fireflies/) and the [neighbor rule in the source](https://github.com/ncase/fireflies/blob/gh-pages/js/index.js#L212-L245). At phase 1 a firefly flashes and resets to 0. Each nearby flash multiplies the receiver’s current phase by `1 + pull`, capped at 1. For example, a phase of 0.8 becomes 0.828 at the default pull. For the first 15% of a cycle after reset the clock advances at its own rate and ignores nudges. This gives it time to recharge. In a dense core, 140 simultaneous replies would otherwise multiply the phase by about 124. Direct nudges arrive together on the next tick so array order cannot steer a wave.

| Sender | Clock | Range in model units | Pull | Glass echo |
| --- | ---: | ---: | ---: | --- |
| Film, inside | 0.80 Hz | 0.125 | 3.5% | On |
| Film, outside | 1.63 Hz | 0.56 | 5.6% | Off |
| Lab defaults | 0.80 Hz | 0.125 | 3.5% | Off |

For a reflection, mirror the sender through the local tangent plane of the glass. A direct neighbor inside the vessel can get a second nudge if the reflected path is shorter than 0.42 units. Add four ticks plus path length divided by 1.84 units per second, rounded up to a tick. Reflected pull starts at 3.5% of the direct pull and falls linearly to zero. These delays model the response of the fireflies. Each one retains its phase through the nozzle as the current speeds up and the color turns orange.

### How the core ignites

The local phase rule above synchronizes the clocks. The booster adds a second signal for heat. At birth the radial coordinate uses a uniform draw raised to 1.45, so the axis receives more fuel per unit area than the glass. The igniter starts at phase 0.28 and runs at the interior clock rate. At each wrap it lights only fuel within 0.059 units of the axis.

A newly hot ember checks the same neighbors as a flashing clock. For a neighbor still inside, at distance `d` and at least 0.004 units farther out in radius, the delay in ticks is

`min(30, 1 + ceil(96 × (Δr + 0.09 × d) × min(1, 0.8 / speed)))`.

The first arrival lights the ember. It ignores other routes for 0.54 cycles, so the same wave cannot keep relighting a cluster. Disabling **Nudge** leaves independent flashes. The glass echo still acts on phase only. The flame and two chips are drawn from a stable ID and the simulation clock. They add no senders to the neighbor search.

At 116 births per second, 28.6% of the CPU population was inside the ignition radius at tick 87. The first ember brighter than 0.6 reached the core, middle (0.105–0.175) and rim (beyond 0.226) at ticks 88, 96 and 108. Reducing the communication radius from 0.125 to 0.04 left the middle and rim below threshold through tick 144. On Apple Metal, 28.3% were in the core at tick 88. Sampling every four ticks, the first bright readings were at 88, 96 and 108.

### Choosing a pattern

The [20-setting study](../../tools/loft-verify/serenity-patterns.cjs) runs the CPU lab from empty with one fixed seed and measures seconds 2–8. The aim was to keep the core-to-rim wave legible while giving nearby clocks more freedom to break into groups. The lab uses Ripple as a middle ground. The film keeps its glass echo on. Switching patterns in a running lab preserves the history, so its next wave can differ from a cold start.

| Pattern | Feed per second | Hz | Radius | Pull | Echoes | Global alignment | Local excess | Rim delay | Correlation |
| --- | ---: | ---: | ---: | ---: | --- | ---: | ---: | ---: | ---: |
| Ripple | 116 | 0.80 | 0.125 | 3.5% | Off | 0.551 | 0.340 | 250 ms | 0.901 |
| Tide | 88 | 0.55 | 0.080 | 6.8% | On | 0.229 | 0.239 | 250 ms | 0.836 |
| Cascade | 100 | 1.70 | 0.100 | 5.5% | On | 0.537 | 0.427 | 156 ms | 0.920 |
| Flock | 116 | 0.80 | 0.090 | 2.2% | Off | 0.246 | 0.188 | 260 ms | 0.864 |
| Unison | 116 | 0.80 | 0.220 | 3.5% | Off | 0.862 | 0.155 | 219 ms | 0.837 |
| No nudge | 116 | 0.80 | 0.220 | 0% | Off | 0.029 | 0.003 | — | 0.262 |

Global alignment is the magnitude of the mean unit phase vector. Local excess is the mean cosine of phase differences for pairs in the same 0.12-unit cube minus that for all distinct pairs. It falls near zero for both random phases and a fully synchronized room. Rim delay maximizes the correlation of mean core brightness with mean rim brightness over offsets of 0–40 ticks. This measures repeated pulses across a changing population. The first arrival above uses a single threshold crossing. The control has no clear wave.

### When a coal touches quartz

The [photo study](references.md) guided the split hot seams in the coal and the thin, uneven tips on its streaks. After ignition, pressure pushes the outer particles toward the quartz. Radial displacement peaks 130 ms after the heat arrives. The independent phase flash adds a smaller pulse peaking at 90 ms. The first outward crossing of the local wall stores its position in ship coordinates. Mirroring the overshoot returns the coal to the chamber. A warm spot and a thin, expanding rim stay on the glass for half a second while two cooling strands peel away along its projected normal. **Echoes** controls the delayed phase reply independently of the visible strike.

Only the parent has a phase and inbox. The two escaping strands are visual fragments. They cool without spawning another oscillator or inflating the population. The main valve later releases whole fireflies that keep communicating. The [CPU check](../../tools/loft-verify/serenity-emission.cjs) counted 135 strikes in four seconds of Ripple. It checks the curved surface, stationary marks, recoil, expiry and presentation between ticks.

### Live WebGPU simulation

The [schedule](swarm.loft) runs four [compute passes](swarm.wgsl) per 1/96 second. Each pass reads the preceding dispatch’s writes.

| Pass | Work |
| --- | --- |
| Feed | Integrate fuel and the launch valve, issue new IDs and clear the grid. |
| Drift | Advance trajectories and clocks, consume delayed replies and insert live slots into a 16³ spatial grid. |
| Signal | Flashing or newly ignited senders visit adjacent cells. Test Euclidean distance before queuing a nudge, echo or outward ignition. |
| Collect | Compact live slots in order and integrate light across eight sectors and four radial bands, spill, pressure, hinge motion and the circular mean of the clocks. Write the draw arguments. |

A 3,072-slot pool bounds memory. Even at 140 births per second with a 12% light boost and a 17-second lifetime, at most 2,666 births overlap. A slot gets a fresh identity and a cleared 32-tick inbox on reuse. Simultaneous nudges add their base-2 logarithms as fixed-point integers with 21 fractional bits. The high bit marks ignition. A bitwise OR can set it while clocks add replies because even the maximum combined nudge fits in the low 31 bits. This makes delivery independent of the order in which GPU threads traverse the cells.

The [browser](swarm-gpu.js) uploads 80 bytes of controls per submitted frame plus 16 bytes per drag segment. The [chamber shader](lantern.wgsl) shares the [ember material](ember.wgsl) with the flight and uses the live count for two indirect draws. Each draws a six-vertex quad per firefly. The second collapses the quad when there is no recent strike. The draw interpolates each position over the last simulation tick, including display refreshes where no new tick is due. Copper texture samples blend along the radius and across the angular seam. The meters read back 32 bytes asynchronously at most ten times a second.

The [presentation check](../../tools/loft-verify/serenity-emission.cjs) follows one ember for 120 display intervals from 2 to 3 s. Holding each 96 Hz pose gave 24 identical position pairs. Interpolating between completed ticks gave zero. This simulated clock test excludes dropped frames and display scheduling.

The live [crackle](sound.md) uses the light value in the same readback. The browser limits the queue to two frames. Slow devices can fall behind real time.

For reproducible edits, the film, sound and mesh sample a separate seeded JavaScript recording made once on load. The live GPU and CPU versions share the rule. Fixed-point nudges, floating-point precision and independent gesture randomness can change individual trajectories. The GPU flight test exercises the timed valve and hot exhaust. The interactive lab keeps the main valve shut.

In Chrome on Apple Metal (metal-3), the [WebGPU test](../../tools/loft-verify/serenity-swarm.cjs) at 80 births per second measured **0.960** clock alignment with nudges and **0.041** without them. The meter differed from a double-precision recalculation by less than 0.000005. The test checked 29 direct contacts against all pairs, saw 8 clocks diverge after the echo delay, and scattered the 107 clocks inside a projected brush stroke. It drained 566 live fireflies to zero and counted 81 new ones after reopening the feed for a second. The same check on SwiftShader measured 0.954 with nudges and 0.041 without. Both adapters saw the first wave at ticks 88, 96 and 108. The largest measured radial error on a glass mark was below 0.00000006 model units. With a fixed lens and no new physics step, drawing a half-tick offset changed 1,699 red-channel pixels by more than eight levels on Metal and 1,697 on SwiftShader. Repeating the original offset restored the original red channel exactly. These runs measure behavior only.

### What the run shows

The film spawns 701 fireflies in all, with 639 alive at the peak. Internal flashes charge a leaking reservoir and drive a damped hinge. The edit controls the valve and the final ignition. The first spark passes the midpoint of the color transition at 9.07 s. At 12.96 s, 259 of the 507 active sparks have crossed that point. The pilot briefly falls to 1% thrust before the main jet reaches full output at 13.19 s.

| Seconds | 0 | 1 | 3 | 6 | 9 | 12 | 14 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Active | 50 | 167 | 401 | 585 | 635 | 593 | 0 |
| Hinge travel | 0% | 1% | 3% | 31% | 73% | 98% | 100% |

In the [lab test](../../tools/loft-verify/serenity-emission.cjs), the length of the average clock vector measured **0.951** with nudges and **0.040** without them over the last two of eight natural cycles. This statistic is 1 when all clocks point the same way, even across the phase reset. Both runs start empty with the same seed, a radius of 0.22 and a feed of 80 per second for comparison with previous runs. Closing the feed leaves 567 fireflies to expire in the coupled run. Reopening it for one natural cycle creates 100 new identities.

The preview tests sparks against opaque depth after glazing. The field renderer allows light through the bulb on region 7, with distance and station limits to exclude the nozzle. Escaping coals leave tapered red trails of different lengths along their projected velocities. A hot fragment peels away from each trail. The interior uses a polar intake map behind the actual 3D motes. It supports the fixed axial lens, its roll and focal-length change.

The [opening study](../../tools/loft-verify/serenity-embers.cjs) compares the first 72 uncompressed preview frames with revision `066e5ce0`. For pixels with R ≥ G ≥ B it sums R − B and divides by all pixels, splitting red-orange from yellow at 45° hue. Mean red-orange rose from 5.72 to 7.30 display levels. Yellow changed from 0.017 to 0.020. The result includes the metal lit by the sparks. At lab tick 364, [removing just the strike records](../../design_docs/screen_studies/index.html#quartz) leaves the same embers and lighting. Adding the 55 records back raises the red or blue channel by more than eight levels in 95,801 of 624,000 pixels. This comparison uses raw 8-bit pixels before WebP encoding.

## Light transfer

The flight shader and preview interpolate light between eight angular sectors of the drum. Outside the glass, one falloff-weighted centroid approximates the light returned by the hot sparks to nearby metal. Every spark is still rendered separately. The preview stores diffuse transport and solar visibility at the four [opening and pressure pairs](pose.js). Only adjacent poses are blended. Over 96 Hz samples through 14 seconds, the maximum difference between the live mid-arm bow and the bow represented by the lighting poses falls from 0.08249 for two unbent poses to 0.06692 model units. The largest error is at 12.26 s. The arms approach the stops before the pressure drops, so interpolation by opening alone underestimates the bow near launch. This tests the pose coordinate used for lighting. The mesh itself follows live pressure.

For each exposure the host merges the three shutter samples by ID. When a firefly dies, its last position fades to black instead of joining the trajectory that takes its place in memory. The host bins swept footprints, including the flame, flying chips and trail length, on a 32 × 16 grid. A tile has one occupancy word and one mask word per 32 distinct IDs in this exposure. An empty frame takes 2,272 bytes. The streaming GPU buffer grows as needed and leaves the hull bake intact. The field visibility cache compares cumulative travel over the shutter so hinge rotation and changing bow cannot cancel each other.

At 1440 × 624 the [browser study](ultra-study.cjs) found all 114,919 projected emitter centers, including glass strikes, in their bins across 432 frames. The largest packed frame used 121,376 bytes. There were 1,376,954 candidate pairs of tiles and lights, down from 86,858,752 with every light in every tile. This measures skipped work. It does not establish a speedup. The [shader check](../../tools/loft-verify/serenity-sparks.cjs) compared 14 exposures at 240 × 104 on SwiftShader, including the Bridge cut, a refracted view through the chamber and an empty frame after launch. The maximum absolute channel difference in linear light was zero.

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
