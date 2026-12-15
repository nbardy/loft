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
| Film, inside | 0.32 Hz | 0.110 | 2% | On |
| Film, outside | 1.25 Hz | 0.56 | 5.6% | Off |
| Lab defaults | 0.32 Hz | 0.110 | 2% | Off |

For a reflection, mirror the sender through the local tangent plane of the glass. A direct neighbor inside the vessel can get a second nudge if the reflected path is shorter than 0.42 units. Add four ticks plus path length divided by 1.84 units per second, rounded up to a tick. Reflected pull starts at 3.5% of the direct pull and falls linearly to zero. These delays model the response of the fireflies. Each one retains its phase through the nozzle as the current speeds up and the color turns orange.

### How the core ignites

The igniter heats the core independently of the phase nudges. Each birth draws a uniform radius fraction raised to 1.45, concentrating fuel near the axis. The igniter starts at phase 0.28. At 0.32 Hz it wraps after 216 ticks and every 300 ticks thereafter. Each wrap lights fuel within 0.059 units of the axis. With the 140-tick lead, the first two waves start at about 0.79 and 3.92 seconds in the film. The empty lab takes 2.25 seconds to reach its first wave.

A newly heated ember checks the same neighbors as a flashing clock. Heat travels only to an interior neighbor whose radius increases by Δr > 0.004. For separation d, the delay in ticks is

`min(30, 1 + ceil(96 × (Δr + 0.09 × d) × stretch × skew))`. Both implementations use `stretch = min(1.65 − 0.15 × smoothstep(0.32, 0.40, speed), 0.8 / speed)`. At the default speed, even a full 0.110-unit hop on the slow side fits in 25 ticks.

In chamber coordinates, let **u** be the direction from the axis to the receiver and θ the spin rate times elapsed simulation seconds. The factor `skew = 1 + bias × dot(u, [cos θ, sin θ])` changes travel time. Ripple uses a bias of 0.22 and a spin of 0.65 radians per second. Opposite sides of the glass can therefore take 78% and 122% of the unrounded travel time. The CPU and GPU compute the direction once per tick. Only an actual neighbor can deliver heat.

The first arrival lights the ember. It ignores other routes for 0.54 cycles, so the same wave cannot keep relighting a cluster. Disabling **Nudge** leaves independent flashes. The glass echo still acts on phase only. The emission color and offset glow follow a stable birth ID and the simulation clock. They add no senders to the neighbor search.

The [CPU probe](../../tools/loft-verify/serenity-emission.cjs) skips the first 7% of each local cycle to exclude independent flashes. The first glow of at least 0.19 reached the core, middle (0.105–0.175) and rim (beyond 0.226) at ticks 219, 228 and 246 respectively. With a 0.040 interaction radius the probe detected no wave at the rim.

Ripple lets each local flash contribute up to 0.95 and the pilot up to 0.32. The film raises the pilot contribution to 0.84 so the outward wave stands out. Both start each new clock at a random phase. Changing the lab pattern keeps the existing clocks and queued signals. **Reset** clears the chamber and restores Ripple.

### Choosing a pattern

The [27-setting study](../../tools/loft-verify/serenity-patterns.cjs) runs the CPU lab from empty with one fixed seed and measures seconds 2–8. The aim was to keep the core-to-rim wave legible while giving nearby clocks more freedom to break into groups. The lab uses Ripple as a middle ground. The film keeps its glass echo on. Switching patterns in a running lab preserves the history, so its next wave can differ from a cold start.

The [timing film](../../design_docs/screen_studies/cinema/serenity-timing.mp4) compares seconds 2–7 on a common clock. The [timing sheet](../../design_docs/screen_studies/cinema/serenity-timing.webp) aligns the strongest core pulses. Slowing Ripple from 0.40 to 0.32 Hz lengthened the measured rim delay from 333 to 427 ms. The two sides still disagree by about two preview frames.

| Pattern | Feed / s | Hz | Radius | Pull | Echoes | Bias | Spin (rad/s) | Rim delay | Side difference |
| --- | ---: | ---: | ---: | ---: | --- | ---: | ---: | ---: | ---: |
| Ripple | 116 | 0.32 | 0.110 | 2% | Off | 0.22 | 0.65 | 427 ms | 83 ms |
| Radial | 116 | 0.32 | 0.110 | 2% | Off | 0 | 0 | 406 ms | 0 ms |
| Spiral | 124 | 0.70 | 0.115 | 3.1% | On | 0.46 | 1.82 | 229 ms | 135 ms |
| Backspin | 124 | 0.70 | 0.115 | 3.1% | On | 0.46 | −1.82 | 229 ms | 135 ms |
| Swell | 132 | 0.40 | 0.135 | 4.2% | On | 0.32 | 0.47 | 313 ms | 94 ms |
| Flurry | 140 | 1.25 | 0.100 | 2.4% | Off | 0.36 | 2.73 | 177 ms | 52 ms |
| Tide | 88 | 0.55 | 0.080 | 6.8% | On | 0 | 0 | 333 ms | −10 ms |
| Cascade | 100 | 1.70 | 0.100 | 5.5% | On | 0 | 0 | 156 ms | 0 ms |
| Flock | 116 | 0.80 | 0.090 | 2.2% | Off | 0 | 0 | 260 ms | 0 ms |
| Unison | 116 | 0.80 | 0.220 | 3.5% | Off | 0 | 0 | 219 ms | 0 ms |

Rim delay is the offset that maximizes correlation between core and rim brightness over 0–60 ticks. Measure each half of the rim separately and subtract the fast side’s delay from the slow side’s. For zero spin, use Ripple’s rotating measurement axis. Uneven fuel distribution can give a difference even at zero bias.

The study also measures alignment from the mean unit phase vector, independently of brightness. Local excess compares nearby pairs with the whole population. Over four consecutive four-second windows, phase alignment went from 0.151 to 0.253, 0.377 and 0.585. The previous 0.40 Hz version reached 0.696 by the last window. Sixteen seconds now cover only 5.12 natural cycles. To compare equal numbers of cycles, the check also samples four windows of 1.6 cycles each (five seconds at 0.32 Hz). Their mean alignments were 0.156, 0.296, 0.514 and 0.632.

### When a coal touches quartz

The [photo study](references.md) guided the shift from deep red through orange to pale amber. The bright streaks in those photographs integrate motion over an exposure. The instantaneous ember here has a rounded edge, a molten spot that shifts within the edge and a fainter lobe of hot gas that leans to one side. Each has a different orientation and flicker. The field renderer samples real motion through the shutter.

After ignition, pressure pushes the outer particles toward the quartz. Radial displacement peaks 130 ms after the heat arrives. The independent phase flash adds a smaller pulse peaking at 90 ms. The first outward crossing of the local wall stores its position in ship coordinates. Mirroring the overshoot returns the coal to the chamber. Heat spreads along the pane and fades over half a second. A small droplet leaves the contact along the projected surface normal, drifting sideways as it cools. **Echoes** controls the delayed phase reply independently of the visible strike.

Only the parent has a phase and inbox. The visible droplet adds no oscillator. The main valve later releases whole fireflies that keep communicating. The [CPU check](../../tools/loft-verify/serenity-emission.cjs) counted 65 strikes in four seconds of Ripple. It checks the curved surface, stationary marks, recoil, expiry and presentation between ticks.

### Live WebGPU simulation

The [schedule](swarm.loft) runs four [compute passes](swarm.wgsl) per 1/96 second. Each pass reads the preceding dispatch’s writes.

| Pass | Work |
| --- | --- |
| Feed | Integrate fuel and the launch valve, issue new IDs and clear the grid. |
| Drift | Advance trajectories and clocks, consume delayed replies and insert live slots into a 16³ spatial grid. |
| Signal | Flashing or newly ignited senders visit adjacent cells. Test Euclidean distance before queuing a nudge, echo or outward ignition. |
| Collect | Compact live slots in order and integrate light across eight sectors and four radial bands, spill, pressure, hinge motion and the circular mean of the clocks. Write the draw arguments. |

A 3,072-slot pool bounds memory. Even at 140 births per second with a 12% light boost and a 17-second lifetime, at most 2,666 births overlap. A slot gets a fresh identity and a cleared 32-tick inbox on reuse. Simultaneous nudges add their base-2 logarithms as fixed-point integers with 21 fractional bits. The high bit marks ignition. A bitwise OR can set it while clocks add replies because even the maximum combined nudge fits in the low 31 bits. This makes delivery independent of the order in which GPU threads traverse the cells.

The [browser](swarm-gpu.js) uploads 80 bytes of controls per frame plus 16 bytes per drag segment. Once per displayed frame, even between simulation ticks, the [chamber shader](lantern.wgsl) evaluates each glowing coal at 128 × 64 sites on the seat and wall. The [CPU preview](sparks.js) uses the same diffuse and glossy terms. A 0.03-unit source radius limits brightness at contact. The shader interpolates both light and copper texture across the angular seam. Two indirect draws use the [flight material](ember.wgsl) to place each firefly and any recent quartz strike at the same presentation time. The meters read back 32 bytes at most ten times a second.

The [presentation check](../../tools/loft-verify/serenity-emission.cjs) follows one ember for 120 display intervals from 2 to 3 s. Holding each 96 Hz pose gave 24 identical position pairs. Interpolating between completed ticks gave zero. This simulated clock test excludes dropped frames and display scheduling.

The live [crackle](sound.md) uses the light value in the same readback. The browser limits the queue to two frames. Slow devices can fall behind real time.

For reproducible edits, the film, sound and mesh sample a separate seeded JavaScript recording made once on load. The live GPU and CPU versions share the rule. Fixed-point nudges, floating-point precision and independent gesture randomness can change individual trajectories. The GPU flight test exercises the timed valve and hot exhaust. The interactive lab keeps the main valve shut.

The [WebGPU test](../../tools/loft-verify/serenity-swarm.cjs) checks direct replies against all pairs, verifies the delayed reflection, perturbs the swarm with a brush stroke and checks a full drain and restart. It samples the first Ripple wave every four ticks. A separate draw test compares half-tick presentation with a repeated exposure to detect skipped interpolation and accidental physics advances.

On Apple Metal 3, 29.9% of the swarm lay inside the ignition radius at tick 216. The four-tick probe detected core, middle and rim ignition at ticks 220, 228 and 248. The maximum contact error was 3.27 × 10⁻⁸ model units. At tick 236, 11 coals differed in brightness by more than 0.1 between Ripple and Radial. With the separate 0.80 Hz test feed, alignment reached 0.952 with nudges and 0.041 without. The count fell from 570 to zero when the feed closed, then reached 80 after it reopened.

### What the run shows

The seeded film spawns 838 fireflies, with up to 758 alive together. The two largest core flashes in the opening land at 0.865 and 3.979 s. These times measure peak summed glow inside a radius of 0.075 at 96 Hz. Internal flashes charge a leaking reservoir and drive a damped hinge. Below 0.80 Hz each discharge carries extra charge, scaled by 0.8 divided by speed up to 1.5×. The exhaust valve starts releasing fuel at 8.85 s. The pilot falls to 1% thrust before launch at 12.96 s and full output at 13.19 s. In the Metal flight check, 672 fireflies remained at 12 s and none at 14 s. Pressure fell from 0.689 to 0.017.

| Film at 0.32 Hz, seconds | 0 | 1 | 3 | 6 | 9 | 12 | 14 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Active | 169 | 285 | 519 | 722 | 753 | 671 | 0 |
| Hinge travel | 0% | 1% | 3% | 26% | 63% | 92% | 100% |

In the 0.80 Hz [lab test](../../tools/loft-verify/serenity-emission.cjs), the length of the average clock vector measured **0.966** with nudges and **0.040** without them over the last two of eight natural cycles. This statistic is 1 when all clocks point the same way, even across the phase reset. Both runs start empty with the same seed, a radius of 0.22 and a feed of 80 per second for comparison with previous runs. Closing the feed leaves 577 fireflies to expire in the coupled run. Reopening it for one natural cycle creates 100 new identities.

The preview tests sparks against opaque depth after glazing. The field renderer allows light through the bulb on region 7, with distance and station limits to exclude the nozzle. Escaping coals keep the same rounded surface while the gas grows brighter in the open flow. The interior uses a polar intake map behind the actual 3D motes. The map stores directions from z = −2.19. As the lens retreats, rays hit the seat at z = −1.355 or the surrounding wall at radius 0.434. The projected opening has radius 0.080 in model space. As the camera turns, the pilot lights the same opening and obscures the interior. See [the camera measurements](lighting.md#one-continuous-take).

The [opening study](../../tools/loft-verify/serenity-embers.cjs) measures warm chroma over preview frames 0 through 96. Step through frames 94–96 to see the next pulse ignite. At 2.85 s, 94.3% of the preview was near black (all RGB channels below 16). At the second flash, 4 s, that fell to 6.4%. Separating body color from polish brought mean red minus blue in the outer region of that frame from 37.78 to 18.82 levels. That region starts half a frame height from center. Pixels outside the red-to-yellow range contribute zero. At lab tick 452, [removing just the strike records](../../design_docs/screen_studies/index.html#quartz) leaves the same embers and lighting. Adding the four records back raises the red or blue channel by more than eight levels in 955 of 624,000 pixels. This comparison uses raw 8-bit pixels before WebP encoding.

## Light transfer

The inner rings are black volcanic glass. The polar map stores surface finish and body color. The [preview](sparks.js) evaluates each burning ember on a 128 × 64 grid covering the seat and cylindrical wall. A source contributes its glow times the positive cosine of incidence divided by squared distance plus 0.03². The offset bounds a near contact. Gloss follows the angle between the source and the mirror direction, using a squared reciprocal lobe and Schlick Fresnel with 4% normal reflectance. The [Edison bulb study](references.md#glass-under-load) guided the display colors.

One update costs 8,192 visits per active light. Each cell stores diffuse and glossy brightness in two 16-bit channels. The preview and [field renderer](sparks.wgsl) interpolate the same 32 KiB field at the ray hit. The field renderer shares one evaluation across shutter samples. The live lab runs the [equivalent compute pass](lantern.wgsl) once per displayed frame using the GPU particle buffer. Neither the light grid nor the material contains a drawn reflection. This models direct light and a single glossy return on smooth surfaces. It omits mutual occlusion, ray-traced caustics and multiple reflections between panes.

The [light probe](../../tools/loft-verify/serenity-sparks.cjs) found zero light in every cell with the emitter off. Moving one source a quarter turn rotated both fields exactly to 16-bit precision. Moving the camera 0.08 units sideways then changed the glossy response by up to 1,632 levels and left the diffuse field unchanged. At tick 236 the [WebGPU check](../../tools/loft-verify/serenity-swarm.cjs) sent the same Radial swarm to both calculations. On Apple Metal 3 the maximum difference across all 16,384 values was one 16-bit level.

On the outside of the drum the flight shader and preview interpolate light between eight angular sectors. Outside the glass, one falloff-weighted centroid approximates the light returned by the hot sparks to nearby metal. Every spark is still rendered separately. The preview stores diffuse transport and solar visibility at the four [opening and pressure pairs](pose.js). Only adjacent poses are blended. Over 96 Hz samples through 14 seconds, the maximum difference between the live mid-arm bow and the bow represented by the lighting poses falls from 0.08388 for two unbent poses to 0.07330 model units. The largest error is at 12.70 s. The arms approach the stops before the pressure drops, so interpolation by opening alone underestimates the bow near launch. This tests the pose coordinate used for lighting. The mesh itself follows live pressure.

For each exposure the host merges the three shutter samples by ID. When a firefly dies, its last position fades to black instead of joining the trajectory that takes its place in memory. The host bins swept footprints, including the glow and escaping droplets, on a 32 × 16 grid. A tile has one occupancy word and one mask word per 32 distinct IDs in this exposure. An empty frame takes 2,272 bytes. The streaming GPU buffer grows as needed and leaves the hull bake intact. The field visibility cache compares cumulative travel over the shutter so hinge rotation and changing bow cannot cancel each other.

Running the [coverage calculation](ultra-study.cjs) in Node at 1440 × 624 found all 82,288 visible projected emitter centers, including glass strikes, in their bins across 432 frames. The largest packed frame used 142,068 bytes. There were 1,099,109 candidate pairs of tiles and lights, down from 103,591,936 with every light in every tile. This measures skipped work. The [shader check](../../tools/loft-verify/serenity-sparks.cjs) compares the binned and exhaustive paths over 21 exposures at 240 × 104, including the nozzle reveal, a refracted view through the chamber and an empty frame after launch.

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

The fitted movie stays on the decoded frame through pause, chapter jumps and scrubs. Each arrow moves two 48 fps frames. In the earlier release an arrow switched to a lower resolution preview. The [compression check](../../tools/loft-verify/serenity-compression.cjs) instead renders the exact presentation time from the same build. For each crop it projects decoded horizontal and vertical gradients onto the original gradients. A value of one means the original edge contrast survived on average. Unrelated high-frequency noise contributes little to that score. The format control converts through the same color sampling and resize steps with no video encoder.

At `5a90f140`, the opening four seconds rendered at 2400 × 1040. The rest of the shot enlarged a resolved 1200 × 520 RGB frame with Lanczos before 4:2:0 conversion. This helped chroma resolution but could not add hull detail. The [fitted version](lighting.md#fitted-flight) draws at 2400 × 1040 throughout. [Compare the two decoded frames](../../design_docs/screen_studies/index.html#flight).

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

In the earlier continuous take the weathered movie occupied 11.6 MiB. The two finishes and procedural tools shared a 40.5 MiB page. The four original crops retained 92.4% of the source luma contrast and 67.1% of the source color contrast. That study also sampled the change in render resolution at four seconds and the nozzle reveal.

### Fitted flight delivery

[Compare the old and new films](../../design_docs/screen_studies/index.html#flight) at the same time. The updated player weighs 57.5 MiB with two 18-second movies and the procedural tools. The weathered AV1 movie accounts for 14.2 MiB. The original four ignition crops kept 92.4% of their luma edge contrast and 67.1% of their color edge contrast on the 1200 × 520 grid.

[Inspect three crops from frame 492](../../design_docs/screen_studies/cinema/serenity-flight-codec.webp) at 10.25 s. The left column comes from the render canvas and the right from the decoded film. Each crop covers 320 × 160 pixels on the native 2400 × 1040 grid, enlarged twofold for inspection. The measurements use the original bytes before making the WebP sheet.

| Region | Luma after 4:2:0 conversion | Luma after AV1 | Color after 4:2:0 conversion | Color after AV1 |
| --- | ---: | ---: | ---: | ---: |
| Glass rim and collar | 99.9% | 73.2% | 46.4% | 19.1% |
| Dorsal vents and hull | 100.0% | 75.4% | 40.0% | 8.9% |
| Near pod and sky | 100.0% | 73.0% | 45.8% | 10.4% |

The fine colored edges lose contrast first. The one-pixel color differences on the grey hull are small even in the source. The projection measures their survival, not the perceived saturation of the scene. At half size the bank crop at (680, 166) retains 93.8% of luma edge contrast. For judging individual fasteners, open [the bank](../../design_docs/screen_studies/serenity-ultra.html#orbit) and render **Fitted flight** to see the pre-encode frame. Scrub to return to the movie.
