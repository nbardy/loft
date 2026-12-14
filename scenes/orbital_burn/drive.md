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

The [engine](fireflies.js) creates new fireflies as fuel arrives. At each 96 Hz tick it adds the incoming fraction to a running total and spawns one firefly for each whole unit. The film starts the intake 140 ticks (1.46 seconds) before the camera opens. Its base feed is 116 per second. Chamber light raises the flow by up to 12%, pressure restricts it by up to 85%, and the supply closes before ignition. Each arrival gets a fresh ID, phase, motion, lifetime of 9–17 seconds and its own pending signals. The engine retires a firefly when its life ends or it passes the end of the visible jet.

The clock follows [Nicky Case’s Fireflies](https://ncase.me/fireflies/) and the [neighbor rule in the source](https://github.com/ncase/fireflies/blob/gh-pages/js/index.js#L212-L245). At phase 1 a firefly flashes and resets to 0. Each nearby flash multiplies the receiver’s current phase by `1 + pull`, capped at 1. For example, a phase of 0.8 becomes 0.816 at the default pull. For the first 15% of a cycle after reset the clock advances at its own rate and ignores nudges. This gives it time to recharge. In a dense core, 140 simultaneous replies would otherwise multiply the phase by about 16. Direct nudges arrive together on the next tick so array order cannot steer a wave.

| Sender | Clock | Range in model units | Pull | Glass echo |
| --- | ---: | ---: | ---: | --- |
| Film, inside | 0.40 Hz | 0.110 | 2% | On |
| Film, outside | 1.25 Hz | 0.56 | 5.6% | Off |
| Lab defaults | 0.40 Hz | 0.110 | 2% | Off |

For a reflection, mirror the sender through the local tangent plane of the glass. A direct neighbor inside the vessel can get a second nudge if the reflected path is shorter than 0.42 units. Add four ticks plus path length divided by 1.84 units per second, rounded up to a tick. Reflected pull starts at 3.5% of the direct pull and falls linearly to zero. These delays model the response of the fireflies. Each one retains its phase through the nozzle as the current speeds up and the color turns orange.

### How the core ignites

The local phase rule above synchronizes the clocks. The booster adds a second signal for heat. At birth the radial coordinate uses a uniform draw raised to 1.45, so the axis receives more fuel per unit area than the glass. The igniter starts at phase 0.28 and runs at the interior clock rate. At each wrap it lights only fuel within 0.059 units of the axis.

A newly hot ember checks the same neighbors as a flashing clock. For a neighbor still inside, at distance `d` and at least 0.004 units farther out in radius, the delay in ticks is

`min(30, 1 + ceil(96 × (Δr + 0.09 × d) × min(1.5, 0.8 / speed) × skew))`.

In chamber coordinates, let **u** be the direction from the axis to the receiver and θ the spin rate times elapsed simulation seconds. The factor `skew = 1 + bias × dot(u, [cos θ, sin θ])` changes travel time. Ripple uses a bias of 0.22 and a spin of 0.65 radians per second. Opposite sides of the glass can therefore take 78% and 122% of the unrounded travel time. The CPU and GPU compute the direction once per tick. Only an actual neighbor can deliver heat.

The first arrival lights the ember. It ignores other routes for 0.54 cycles, so the same wave cannot keep relighting a cluster. Disabling **Nudge** leaves independent flashes. The glass echo still acts on phase only. The emission color and offset glow follow a stable birth ID and the simulation clock. They add no senders to the neighbor search.

At 116 births per second with Ripple, 27.8% of the CPU population was inside the ignition radius at tick 173. To isolate the pilot, the probe skips the first 7% of each local clock cycle and looks for energy above 0.19. The core, middle (0.105–0.175) and rim (beyond 0.226) first lit at ticks 174, 185 and 201. At radius 0.040 the rim never received that first signal.

The lab lets the local flashes outshine the pilot at slow, short-range settings. The pilot contributes up to 0.32 of a full flash in Ripple. The film keeps the same neighbor rules but raises the pilot contribution to 0.84 to make the two ignitions legible in three seconds. Both start every new clock at a random phase. The film opens with fuel already inside. To watch synchronization build from an empty vessel, run the lab.

### Choosing a pattern

The [27-setting study](../../tools/loft-verify/serenity-patterns.cjs) runs the CPU lab from empty with one fixed seed and measures seconds 2–8. The aim was to keep the core-to-rim wave legible while giving nearby clocks more freedom to break into groups. The lab uses Ripple as a middle ground. The film keeps its glass echo on. Switching patterns in a running lab preserves the history, so its next wave can differ from a cold start.

[Watch the synchronized chambers](../../design_docs/screen_studies/cinema/serenity-timing.mp4) from seconds 2–7. The [timing sheet](../../design_docs/screen_studies/cinema/serenity-timing.webp) instead aligns the strongest core pulses to compare how each one crosses the glass.

| Pattern | Feed / s | Hz | Radius | Pull | Echoes | Bias | Spin (rad/s) | Rim delay | Side difference |
| --- | ---: | ---: | ---: | ---: | --- | ---: | ---: | ---: | ---: |
| Ripple | 116 | 0.40 | 0.110 | 2% | Off | 0.22 | 0.65 | 333 ms | 104 ms |
| Radial | 116 | 0.40 | 0.110 | 2% | Off | 0 | 0 | 396 ms | 94 ms |
| Spiral | 124 | 0.70 | 0.115 | 3.1% | On | 0.46 | 1.82 | 229 ms | 135 ms |
| Backspin | 124 | 0.70 | 0.115 | 3.1% | On | 0.46 | −1.82 | 229 ms | 135 ms |
| Swell | 132 | 0.40 | 0.135 | 4.2% | On | 0.32 | 0.47 | 313 ms | 94 ms |
| Flurry | 140 | 1.25 | 0.100 | 2.4% | Off | 0.36 | 2.73 | 177 ms | 52 ms |
| Tide | 88 | 0.55 | 0.080 | 6.8% | On | 0 | 0 | 333 ms | −10 ms |
| Cascade | 100 | 1.70 | 0.100 | 5.5% | On | 0 | 0 | 156 ms | 0 ms |
| Flock | 116 | 0.80 | 0.090 | 2.2% | Off | 0 | 0 | 260 ms | 0 ms |
| Unison | 116 | 0.80 | 0.220 | 3.5% | Off | 0 | 0 | 219 ms | 0 ms |

Rim delay is the offset that gives the strongest correlation between the core and rim brightness over 0–60 ticks. Measure it separately on opposite halves of the rim and subtract to get the side difference. For zero spin, use Ripple’s rotating measurement axis. Uneven fuel distribution can give a small difference either way even at zero bias. For this seed Ripple increased the separation by one tick. Spiral and Backspin make the directional effect easier to see.

The study also prints the magnitude of the mean unit phase vector and the excess alignment of nearby pairs over the whole population. Ripple’s global alignment was 0.256 and its local excess was 0.160. In a longer run its mean alignment rose through 0.163, 0.311, 0.585 and 0.696 over four consecutive four-second windows. This uses the actual phase of each resident, independent of its brightness. Unison reached 0.862 and 0.155 respectively.

### When a coal touches quartz

The [photo study](references.md) guided the shift from deep red through orange to pale amber. The bright streaks in those photographs integrate motion over an exposure. The instantaneous ember here has a rounded edge, a molten spot that shifts within the edge and a fainter lobe of hot gas that leans to one side. Each has a different orientation and flicker. The field renderer samples real motion through the shutter.

After ignition, pressure pushes the outer particles toward the quartz. Radial displacement peaks 130 ms after the heat arrives. The independent phase flash adds a smaller pulse peaking at 90 ms. The first outward crossing of the local wall stores its position in ship coordinates. Mirroring the overshoot returns the coal to the chamber. Heat spreads along the pane and fades over half a second. A small droplet leaves the contact along the projected surface normal, drifting sideways as it cools. **Echoes** controls the delayed phase reply independently of the visible strike.

Only the parent has a phase and inbox. The visible droplet adds no oscillator to the population. The main valve later releases whole fireflies that keep communicating. The [CPU check](../../tools/loft-verify/serenity-emission.cjs) counted 53 strikes in four seconds of Ripple. It checks the curved surface, stationary marks, recoil, expiry and presentation between ticks.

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

The [WebGPU test](../../tools/loft-verify/serenity-swarm.cjs) checks direct replies against all pairs, verifies the delayed reflection, perturbs the swarm with a brush stroke and checks a full drain and restart. It samples the first Ripple wave every four ticks. A separate draw test compares half-tick presentation with a repeated exposure to detect skipped interpolation and accidental physics advances.

On Apple Metal 3, the four-tick probe isolated the ignition signal at ticks 176, 188 and 204 from the core out. The largest error between the stored contact and the surface was 4.5 × 10⁻⁸ model units. The Unison check measured 0.952 alignment with nudges and 0.041 without. The count fell from 570 to zero when the feed closed, then reached 80 after it reopened. The shader test found zero mismatched pixels against the exhaustive emitter lists in all 16 exposures on SwiftShader. These checks ran on a shared machine and do not measure speed.

### What the run shows

The film spawns 793 fireflies in all, with 713 alive at the peak. Internal flashes charge a leaking reservoir and drive a damped hinge. Below 0.80 Hz each discharge carries more charge, scaled by 0.8 divided by speed up to 1.5×, to maintain pressure through the longer rests. The edit controls the valve and the final ignition. The first spark passes the midpoint of the color transition at 9.08 s. At 12.96 s, 265 of the 517 active sparks have crossed that point. The pilot briefly falls to 1% thrust before the main jet reaches full output at 13.19 s.

| Seconds | 0 | 1 | 3 | 6 | 9 | 12 | 14 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Active | 169 | 286 | 518 | 677 | 708 | 626 | 0 |
| Hinge travel | 0% | 1% | 3% | 34% | 75% | 96% | 100% |

In the [lab test](../../tools/loft-verify/serenity-emission.cjs), the length of the average clock vector measured **0.966** with nudges and **0.040** without them over the last two of eight natural cycles. This statistic is 1 when all clocks point the same way, even across the phase reset. Both runs start empty with the same seed, a radius of 0.22 and a feed of 80 per second for comparison with previous runs. Closing the feed leaves 577 fireflies to expire in the coupled run. Reopening it for one natural cycle creates 100 new identities.

The preview tests sparks against opaque depth after glazing. The field renderer allows light through the bulb on region 7, with distance and station limits to exclude the nozzle. Escaping coals keep the same rounded surface while the gas grows brighter in the open flow. The interior uses a polar intake map behind the actual 3D motes. The map stores directions from z = −2.19. As the lens retreats, rays hit the seat at z = −1.355 or the surrounding wall at radius 0.434. The projected opening has radius 0.080 in model space. As the camera turns, the pilot lights the same opening and obscures the interior. See [the camera measurements](lighting.md#one-continuous-take).

The [opening study](../../tools/loft-verify/serenity-embers.cjs) measures warm chroma over the first 72 preview frames. Step through frames 67, 69 and 71 for the second wave. At lab tick 452, [removing just the strike records](../../design_docs/screen_studies/index.html#quartz) leaves the same embers and lighting. Adding the 40 records back raises the red or blue channel by more than eight levels in 15,269 of 624,000 pixels. This comparison uses raw 8-bit pixels before WebP encoding.

## Light transfer

The inner rings are black volcanic glass. The polar map carries polished facets, the strength of folded reflections on the far pane, a cool sky reflection on the near face and a surface slope. Four radial light readings and eight angular ones come from the live swarm. The strongest flashes form a pale core, an amber shoulder and a dim, curved echo within five ember radii. That bound lets the [preview](sparks.js), [field shader](ember.wgsl) and [interactive chamber](lantern.wgsl) keep the same sprite coverage. The [Edison bulb](references.md#glass-under-load) inspired these light paths. On the exterior a spherical chord estimates where the eye sees a far hoop through the quartz. Both treatments approximate internal reflections.

The flight shader and preview interpolate light between eight angular sectors of the drum. Outside the glass, one falloff-weighted centroid approximates the light returned by the hot sparks to nearby metal. Every spark is still rendered separately. The preview stores diffuse transport and solar visibility at the four [opening and pressure pairs](pose.js). Only adjacent poses are blended. Over 96 Hz samples through 14 seconds, the maximum difference between the live mid-arm bow and the bow represented by the lighting poses falls from 0.08388 for two unbent poses to 0.07330 model units. The largest error is at 12.70 s. The arms approach the stops before the pressure drops, so interpolation by opening alone underestimates the bow near launch. This tests the pose coordinate used for lighting. The mesh itself follows live pressure.

For each exposure the host merges the three shutter samples by ID. When a firefly dies, its last position fades to black instead of joining the trajectory that takes its place in memory. The host bins swept footprints, including the glow and escaping droplets, on a 32 × 16 grid. A tile has one occupancy word and one mask word per 32 distinct IDs in this exposure. An empty frame takes 2,272 bytes. The streaming GPU buffer grows as needed and leaves the hull bake intact. The field visibility cache compares cumulative travel over the shutter so hinge rotation and changing bow cannot cancel each other.

Running the [coverage calculation](ultra-study.cjs) in Node at 1440 × 624 found all 90,430 visible projected emitter centers, including glass strikes, in their bins across 432 frames. The largest packed frame used 133,472 bytes. There were 1,068,674 candidate pairs of tiles and lights, down from 98,986,496 with every light in every tile. This measures skipped work. The [shader check](../../tools/loft-verify/serenity-sparks.cjs) compares the binned and exhaustive paths over 16 exposures at 240 × 104, including the nozzle reveal, a refracted view through the chamber and an empty frame after launch.

The browser divides large field renders into separate GPU submissions. At up to four samples per pixel the cap is 32,768 potential samples for iris close-ups, 98,304 elsewhere with the hull in view and 262,144 for the opening and wake. Above four samples the compute pass evaluates at most 8,192 positions per submission. Completed pixels keep their result in the full-frame HDR target. Bloom runs once across the assembled frame. These tiles are independent of the 32 × 16 emitter grid.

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

## The jump

[Step across the launch](../../design_docs/screen_studies/index.html#jump) at 13.125 s. The bright part of the jet follows the ship. The wave expands from the point where the pilot flared. Look through its leading edge at the planet.

The [preview](preview.js) reconstructs distance along the nozzle axis with reciprocal depth. A rounded cap closes the near end and the outer envelope covers the entire falloff. Projecting a narrow bounding rectangle used to cut a straight line across the glow. The hot gas now carries its texture downstream. The orange layer widens around a pale center, with a smaller blue contribution on the outside. Radiance accumulates before the display curve so a bright knot can approach white without bleaching the edges.

The shock is a tilted sheet in the ignition plane. Its ripples use the two components of a unit direction, so the pattern meets itself across the angle wrap. Each pixel refracts a fresh copy of the underlying picture. The [field render](wake.wgsl) also clips the luminous volume at the nearest solid and filters the fine radial streaks over the pixel footprint. The mesh preview lacks that exact volume intersection.

The [jump check](../../tools/loft-verify/serenity-blast.cjs) decodes frames 588–708 at 48 fps onto a common 1200 × 520 grid. It measures horizontal ridges against their two flanks, uninterrupted hard edges along either axis and the frame-to-frame change in luma above the planet. A short straight edge could be a real panel. Read the numbers with the sheet showing the same 12 instants from each movie.

~~~sh
agent-build --sim --cpu-cores 2 node tools/loft-verify/serenity-blast.cjs before.mp4 out/orbital_burn/playback.mp4 out/blast
~~~

The weathered takes at `63a397c2` and `7117d286` gave the following peaks. These values describe this edit.

| Measurement | Earlier | Revised |
| --- | ---: | ---: |
| Peak length of bright ridge (px) | 562 | 145 |
| Longest hard horizontal or vertical edge (px) | 134 | 46 |
| Largest mean change in luma between frames (levels) | 44.728 | 14.637 |

## What survives compression

Pause holds the native movie frame. Moving a single tick with an arrow draws the uncompressed mesh preview on a 24 Hz grid. This can change detail even when the camera hardly moves. The [compression check](../../tools/loft-verify/serenity-compression.cjs) instead renders the exact presentation time from the same build. For each crop it projects decoded horizontal and vertical gradients onto the original gradients. A value of one means the original edge contrast survived on average. Unrelated high-frequency noise contributes little to that score. The format control converts through the same color sampling and resize steps with no video encoder.

The old movie used one color sample per 2 × 2 block of the 1200 × 520 image. That is costly when the important feature is a moving orange fleck a few pixels wide. More geometric coverage samples alone cannot recover color lost after rendering. The embedded film now draws the first four seconds at 2400 × 1040, keeping the same angular size for each ember and impact. As the throat comes into view it expands the resolved 1200 × 520 RGB frame with Lanczos before 4:2:0 conversion. This preserves a denser color signal without adding geometric detail to the hull.

All delivery shots retain SVT-AV1 preset 10 and CRF 42. Perceptual tuning and variance boost protect fine textures. Temporal filtering is off to keep a short flash from averaging into its neighbors. The encoder starts a new prediction group at 13 s to keep the jump from affecting the preceding sky.

The two earlier releases at `63a397c2` and `7117d286` retained the following mean edge contrast across the same four 320 × 160 opening crops at 0.875, 1.333, 2.042 and 2.417 s, measured at 1200 × 520. Each release uses its own raw frames as the reference. The art and timing changed as well as the encode.

| Signal | Earlier | Revised |
| --- | ---: | ---: |
| Luma after color conversion alone | 99.7% | 98.8% |
| Color after conversion alone | 62.1% | 78.4% |
| Luma after AV1 | 52.8% | 89.2% |
| Color after AV1 | 29.6% | 67.1% |

To isolate the codec settings, a separate test encoded the very same 16 RGB frames of the earlier preview from frame 109 at 48 fps. For pixels where red plus green reached 65 on the 8-bit scale, the RMS error in RGB levels was 12.57 with the original settings, 10.41 with just the encoder tuning, 9.16 with just the doubled output dimensions and 7.24 with both. Making every frame a keyframe as well gave 7.46 and nearly doubled the clip size again, so the film keeps inter-frame prediction.

At `7117d286`, the weathered movie occupied 12.8 MiB, up from 3.0 MiB. Both finishes together brought the standalone page to 43.7 MiB. The live lab and hangar stay procedural.

In the continuous take the new weathered movie occupies 12.3 MiB. The two finishes and procedural tools share a 42.3 MiB page. The first four crops retained 90.6% of the source luma contrast and 65.9% of the source color contrast. The compression check also samples the change in render resolution at four seconds and the nozzle reveal.
