[Ravine guide](README.md) · [Light under the canopy](light.md)

# Camera, history and film

Look at the dark twigs against the sky in [Look up](figures/rise.webp) and the surface from [Underwater](figures/bank.webp). When the camera turns, a twig can share a pixel with the sky. When it rises, two views at the same distance can lie on opposite sides of the waterline. Ravine treats those ambiguities differently.

| Question | Decision |
| --- | --- |
| How much of the frame can be shaded? | [1. Budget](#1-budget) separates the internal image from the canvas. |
| Where did this sample come from? | [2. Motion](#2-motion) follows surfaces, fluid parcels and particles. |
| How much can the older frame contribute? | [3. History](#3-history) tests medium, parallax, distance and sampling phase. |
| How bright should the image be? | [4. Meter](#4-meter) tracks the centre and bright area in linear light. |
| What lies between the scene and the eye? | [5. Glass](#5-glass) separates the pool, meniscus, beads and drainage. |
| What makes fine detail readable? | [6. Film](#6-film) restores contrast before focus, bloom and the final curve. |

The [captured flight](../../out/studies/ravine-20261228/flight.json) records `meter → temporal → lens` on every one of 98 frames, with `bead → cap` draws between temporal and lens on 27 frames. There are **zero M26 flow dispatches** in this trace. The drainage implementation below is evidence from shader source. The five stills cannot establish stability in motion or adaptive frame rate.

Throughout, `S(a,b,x)` is the clamped cubic ramp from a to b, including descending ranges. `sat` clamps to [0,1]. Luminance Y uses RGB weights (.25,.65,.10). UV runs right and down. Ranges are metres along normalized rays, time is in seconds and +Y in the world points up. [M24 · coordinate transforms, 27–44](../../out/studies/ravine-20261228/index.html#24-27).

## 1. Budget

### 1.1 Decide how many new samples to buy

[Browser · resize, 6–41](../../out/studies/ravine-20261228/index.html#27-6) uses heights 720, 864, 1080, 1296, 1440, 1800 and 2160 as names for 16∶9 **pixel counts**. Start at 1080. For tier h the budget B is rounded `16h²/9`. Native count N includes device pixel ratio squared. Automatic canvas count aims for the smallest of N, 1.43B and 8,294,400. Scale both CSS dimensions together with an 8192 maximum long side, round and floor each at 8. The third argument to `world.resize` is `min(1,√(B/(width × height)))`.

**Check** on a native 3840 × 2160 display, the starting budget is 2,073,600 pixels. The output target is 2,965,248 pixels or about 2296 × 1291 after rounding. The shading scale is roughly .836. The 43% extra area buys about 19.6% more samples along each output axis. M24 retains history on this output grid.

An integer `?height=` from 240 to 2160 selects a fixed height using the actual viewport aspect and the same overall pixel cap. It bypasses load adaptation and the native-count limit. The archived 960 × 540 capture illustrates the pipeline at that size. It cannot demonstrate the automatic tier ladder.

### 1.2 Spend reserve quickly and recover slowly

[Browser · sampleLoad, 43–79](../../out/studies/ravine-20261228/index.html#27-43) ignores 12 initial attempts and 10 after each tier change. Cost is `world.latency_ms()` capped at 80 ms. The controller has a 30 ms target and counts a zero return from `world.frame` as late. Pressure starts at zero and cannot go negative.

| First matching test | Pressure increment |
| --- | ---: |
| Zero return or elapsed time above 46.8 ms | +2.4 |
| Cost above 52.2 ms | +1.5 |
| Cost above 42.9 ms | +1 |
| Otherwise | −.81 |

Evaluate after 60 samples or as soon as pressure reaches 8.5. Four consecutive late attempts suffice from zero. Effective fps is successful attempts divided by elapsed time. A burst, fps below 30 or mean cost above 35.7 ms lowers the tier. Skip lower tiers that would still cover native resolution, then drop one further, or two when mean cost exceeds 57.6 ms. Clamp to the bottom.

To recover, windows must exceed 44 fps **and** average below 17.4 ms. Two consecutive qualifying windows suffice below baseline, three at or above it. Move up one only when the current budget is below native. Pressure survives an ordinary window boundary except at the bottom tier. A change clears pressure and the recovery count. These host feedback signals include delays outside individual shader passes.

[Browser · startup, 106–130](../../out/studies/ravine-20261228/index.html#27-106) waits for the first accepted frame and its pending work before exposing the ready state. Window resize resets the controller to baseline. [Input and render, 179–226](../../out/studies/ravine-20261228/index.html#27-179) aim at 60 ticks/s, allow 1.65 ms early, bound dt at .1 s and schedule the next tick at least 5 ms ahead of now. Mouse gain is .003 per movement unit. Unlocked pointer movement towards an edge adds up to 2.4 radians/s. The host source exposes these controls, while the exact projection jitter sequence lives beyond this JavaScript.

## 2. Motion

### 2.1 Reconstruct one current observation

[M24 · temporal, 954–973](../../out/studies/ravine-20261228/index.html#24-954) starts at output UV u. Add `sampleOffset.xy` to get j, snap j to the nearest internal pixel centre s, and measure `δ = (j−s) × internalSize`. Read current colour and range at s. Reconstruct `P = eye + range × ray(j)`. Keeping the unsnapped ray preserves the output direction while δ records how well the shaded sample represents it.

Texture names change meaning between passes. In `temporal` the image supplies current colour and range, history holds the previous reconstruction, rays supplies filament moments, reflection supplies weighted flow, canopy holds opaque displacement and scene supplies particle moments. See [M24 · bindings and interfaceAt, 382–403](../../out/studies/ravine-20261228/index.html#24-382) and [filamentAt, 863–868](../../out/studies/ravine-20261228/index.html#24-863).

### 2.2 Choose a previous location and initial history allowance

**Solid geometry.** Start with `min(.964,.865 + .214|δ|²)`. For positive dt, add prior-minus-current world displacement before applying the previous view-projection. Trunks difference wind samples. Blades reevaluate bending with prior wind and prior eye, including camera contact. [M20 · branch, 892–913](../../out/studies/ravine-20261228/index.html#20-892), [blade, 943–952](../../out/studies/ravine-20261228/index.html#20-943) and [M24 · previous position, 1017–1023](../../out/studies/ravine-20261228/index.html#24-1017).

**Water interface.** Select the nearer valid pool or jet layer using .065 m as the minimum range. Accept water within .19 m behind the composited distance. Ordinary water starts with .51 carry and uses the reconstructed world point. It does not follow every moving reflection.

**Jet and spray.** An interface code above 1 with range below current distance + .56 m, or filament signal X above .026 with weight above .000001, activates [M24 · parcel backtrace, 974–1016](../../out/studies/ravine-20261228/index.html#24-974).

1. For filaments, divide depth and flow moments by their weight. Clamp the rebound fraction b to [0,1]. With current velocity v, prior position is `Pflow − v dt − (0,4.905 dt²,0)`. The negative Y term is required when stepping backward from the **current** velocity. At 1/30 s it is −5.45 mm.
2. For an attached fold, preserve its release time and lateral coordinate. Evaluate `attached` now and at the earlier age. A 1 ms forward difference estimates velocity for blur. If the prior time precedes launch, extend with exit velocity including −.21 m/s vertically. A feeder with no positive age uses horizontal flow and −.18 m/s vertically.
3. Let `a = max(b,S(.13,.48,Pflow.y))`. Blend from the ordinary world point to the backtraced parcel by a. Carry is `mix(.24 + .372a,.452,b)`. Descending water high on the fall gets .612, a full rebound .452 and low unrebounded flow .24.

**Particles.** [M21 · displacement, 1322–1327](../../out/studies/ravine-20261228/index.html#21-1322) measures previous UV minus current unjittered UV. [mist, 1934–1937](../../out/studies/ravine-20261228/index.html#21-1934) emits travel, range and coverage. [M24 · layer selection, 1024–1044](../../out/studies/ravine-20261228/index.html#24-1024) divides accumulated moments by coverage α floored at .001. Select particle UV and depth when α exceeds .51 and depth exceeds .038 m. Even below that threshold, disagreement matters. Separation in internal pixels drives `S(.271,1.48,separation) S(.029,.409,α)`. This pulls carry towards `.548 − .296 S(.004,.044,dt) − .19(1−S(.49,.931,α))`. A partly transparent streak therefore gets less reuse as its motion diverges from the background.

### 2.3 Integrate a short shutter separately

[M24 · shutter and jetBlur, 869–901](../../out/studies/ravine-20261228/index.html#24-869) projects parcel velocity minus camera velocity for .94 ms at .21 m, reaching 1.76 ms at 2.61 m. Limit the span to 37 internal pixels. Add twelve jittered samples along it to the centre with weights `1−2.4f²` for fractional displacement f in [−.5,.5]. Blend up to 89% of this result as width rises from .58 to 2.4 pixels.

On the air side near the falls, [crossing, 904–927](../../out/studies/ravine-20261228/index.html#24-904) also treats background pixels beside fast filaments. Intersect a fixed box clipped at the current hit, estimate velocity 38% along that interval and take eight samples. Only signal above .023 and weighted depth in front of the hit contributes. This lets a streak cross the silhouette while protecting a nearer rock.

## 3. History

### 3.1 Preserve texture during a pan

[M24 · reproject, 929–952](../../out/studies/ravine-20261228/index.html#24-929) uses five bilinear reads for a cubic approximation on moving solid pixels. The trigger is UV distance times internal height above .047 with prior clip W above .01. Water, jets and other cases use a linear history read.

For each axis at fractional coordinate f, `t=.704f(1−f)`. Outer weights are `−t(1−f)` and `−tf`. The merged inner pair has weight `1+t` and shifts by `f(.704+1.592f−1.296f²)/(1+t)`. Omit the four outer corners and renormalize by `1−tₓtᵧ`. At half phase on both axes the omitted sum is .176² = .030976. A constant colour remains constant. Floor each RGB channel at .302 times the central sample to limit dark outlines. Range comes from the centre only.

### 3.2 Reject the wrong medium and bound disagreement

[M24 · clamp and validity, 1045–1072](../../out/studies/ravine-20261228/index.html#24-1045) takes channelwise extrema of the centre and four axial neighbours. Expand each interval by .34 of its width on land or .26 for water and jet, plus .0014. Clamp history to that interval. Negative history alpha means the ray began underwater. Its magnitude is the previous range. Opposite signs of medium, UV on or outside the frame border, nonpositive previous clip W or negative frame dt invalidate reuse. The sign is tested after sampling, so interpolation across a split waterline can also perturb the range.

Compare the chosen history coordinate q with the old projection of the current **direction**, homogeneous W = 0. This removes camera translation from the infinite-distance reference. Let H be internal height, d current distance and r absolute stored range.

- `parallax = H |q−q∞| × |1−d/max(r,.038)|`. Pure rotation of a static point gives nearly zero even at a twig–sky depth discontinuity.
- `error = |r−d|/(.1+d)`. Agreement is the greater of `S(.17,.011,error)` and .98 times a stillness factor. The latter is `S(1.09,.051,parallax)` on land and `S(.002,.00005,|q−u|)` for water or jet.
- **Check** with d = 5 m, r = 10 m and a four-unit shift in the H-scaled metric, parallax is 2 and error ≈ .98. Both routes reject old colour on land. With pure rotation the stillness route preserves .98 agreement, subject to the colour clamp. Scaling both UV axes by height differs from measuring actual pixels on a wide canvas.

### 3.3 Prefer a fresh sample when resampling softens the old one

[M24 · final weights, 1073–1091](../../out/studies/ravine-20261228/index.html#24-1073) uses motion `m = H|q−u|`. Let f be the fractional part of the displacement in **history** texels. Loss is `sat(3.21 Σ fᵢ(1−fᵢ)) S(.03,.31,m)`. It vanishes at whole-texel steps and peaks near half steps.

1. The moving cap falls from .921 to .781 over m = .73 to 5.1. Loss pulls it towards `max(.801,.682+.693|δ|²+.089 S(.027,.224,error))`.
2. Solid coverage `k = S(1.34,.15,parallax)`, zero on water and jet, pulls that cap by .49k towards a steadier .968 to .879 over m = .91 to 7.6.
3. Valid history weight is agreement times the smaller of this cap and carry + .067k. Invalid history gets zero. The current input mixes the snapped centre towards the linear sample at j by `.125+.69 S(.59,0,weight)`, then receives any shutter treatment. Mix this with bounded history and write signed distance.

**Check** at a centred stationary opaque sample with matching depth and no particle motion, the cap is .94403 and carry plus coverage is .932. History contributes 93.2%. Under fixed conditions a prior contribution halves in about 9.84 frames. This is a frame-based response. The exposure meter below uses elapsed time.

## 4. Meter

[M25 · meter, 9–37](../../out/studies/ravine-20261228/index.html#25-9) dispatches one 16 × 16 workgroup. Each lane reads eight cells of a 64 × 32 grid. Weight `1.02−1.6|uv−.5|²` approaches .22 at the corners. A shared reduction gives weighted means L of log₂ luminance clamped to [−7.2,.96] and B of `S(.73,2,Y)`. A third capped arithmetic reading is accumulated but unused in the final target.

Target stops are `clamp(.224(−4.48−L),−.52,.79) − 1.14 S(.014,.32,B)`. The first valid update snaps to target. Later updates move by fraction `1−exp(−speed × dt)`. Reducing exposure uses 4.71/s, increasing it 1.84/s. Half-times are 147 and 377 ms respectively. The GPU stores stops, their power-of-two multiplier, L and a ready flag. Only the multiplier reaches the final grade. This keeps changes of exposure out of accumulated linear colour.

**Check** uniform Y = .0625 produces L = −4, no highlight penalty and −.10752 stops, or .928×. At full highlight response the extra −1.14 stops multiplies the midtone setting by .454. The shoulder responds to the weighted area of highlights, so a few isolated glints have little effect.

## 5. Glass

### 5.1 Find the line where water touches the port

[M24 · rimHeight, 721–741](../../out/studies/ravine-20261228/index.html#24-721) uses eye height directly outside ±.31 m. Inside, compare a point 67 mm along each ray with the gravity-wave surface. Within 13 mm include fine capillary ripples and a pinned rise of 2.715 mm times a factor clamped to [.043,1.387]. Vertical camera velocity and two texture channels vary this factor. The correction reaches full weight at 7 mm. This same boundary decides history sign.

[M24 · lens, 1180–1228](../../out/studies/ravine-20261228/index.html#24-1180) uses fine screen derivatives of contact height to bend UV along the local normal. The wet Gaussian width multiplier is .439 on the air side and .794 below. Separate dark and bright lines centre at −.19 and +.283 widths. A transient sheet above water decays over the `motion.w` interval .014 to .42. A `wake.w` value of at least 2 enables running film and its low integer bit enables beads.

### 5.2 Beads and flowing film have different optics

[M24 · bead, cap and port, 1098–1149](../../out/studies/ravine-20261228/index.html#24-1098) stretches a tilted cap with fall speed and leaves a narrow wake. Its slope scales as `r/√max(.19,1.29−|r|²)`. The port reconstruction weights the centre .28 and four neighbours .18 each. Estimate radius from accumulated size divided by coverage floored at .07. A bounded slope drives a negative UV offset scaled by `.043 + 2.67 radius`. Powers 41 and 18 pick out the sun and a broader glint. Nearby scene radiance affects the halo.

[M24 · runningWater, 1151–1171](../../out/studies/ravine-20261228/index.html#24-1151) differences the film thickness across opposite texels, scales by aspect over 139 texel widths and adds moving ripple detail. Refract through the planar inner surface at ratio .75019, then the sloped outer surface at 1.333. Reflect when the exit direction fails the forward test. Clamp projected displacement to ±.148 per component before coverage and aspect. An undisturbed parallel film approximately cancels angular deviation because the index ratios are reciprocal to rounding.

#### 5.2.1 How the optional film drains

[M26 · flow, 1–49](../../out/studies/ravine-20261228/index.html#26-1) describes thickness in millimetres, two velocity components in port heights per second and an air fraction. The trace allocates two 160 × 96 RGBA16F port textures. Outside reads return zero. Interior values take the retention multiplier. A 3 × 3 gather reconstructs where each neighbour deposited its bilinear footprint after displacement limited to ±.997 cells per axis. For a .25 by .5 cell move the four weights are .375, .125, .375 and .125. They conserve the interior transport sum before edge losses, sources and drainage.

[M26 · deposition and mobility, 50–79](../../out/studies/ravine-20261228/index.html#26-50) adds pulsing incident spray, smooths towards the four-neighbour mean at 6.92/s and subtracts `dt(.091+1.77 oldMass)`. Thickness is bounded to [0,1.16] mm. Mobility rises between .035 and .296 mm. Gravity drives sliding with factor `2.081(1−exp(−11.1h²))`. Opposing thickness differences resist piling up, drag rate falls from 17.3 to 10.2/s with mobility and air fraction decays at 5.43/s. These empirical rates describe this pass. Its activation frequency remains unknown in the recorded flight.

### 5.3 Defocus the foam without losing the view behind it

[M24 · portCircle, 1173–1179](../../out/studies/ravine-20261228/index.html#24-1173) maps valid pool depth d to `sat((1/max(.067,d)−3.1)/11.83)`. The normalized radius goes to zero by .323 m. Within ±.43 m of the waterline [the aperture gather, 1254–1296](../../out/studies/ravine-20261228/index.html#24-1254) takes 65 golden-angle candidates to a maximum radius .011064 image heights, about 12 px at 1080p. Radius grows as u^1.5, so area weighting includes 3u².

Surface layer 6 supplies clean background and transmission. Limit background by stored radiance divided by transmission floored at .073. Subtract transmitted background from stored colour and keep the nonnegative residual as foreground foam. Gather that over the broad aperture and background over a radius scaled by .306 with a .046 floor. Recombine foreground plus transmission times background. The effect fades by coverage and eye height. It approximates two distinct focus distances from a composite.

## 6. Film

Read the final controls in execution order. All shutter and history work precedes these display operations.

1. **Local detail.** [M24 · lens, 1229–1253](../../out/studies/ravine-20261228/index.html#24-1229) compares centre luminance C with the mean R of four neighbours. The air correction multiplies RGB by `2^(1.197(C−R)/(.008+R+C))`. The submerged route adds .29 of the channel residual bounded to ±.64 of centre colour. Blend by `day = S(−.15,.17,eyeY)`. Ordinary close-focus blur uses eight extra taps and radius `clamp(.326/max(.048,d)−.914,0,4.8)`. Although the branch begins below .64 m, the radius becomes positive only below .357 m.
2. **Wet diffusion.** After the aperture gather, combine ten extra samples with the centre, reduce transmission along the meniscus by up to .318 and add glints. [M24 · liquid, 1297–1308](../../out/studies/ravine-20261228/index.html#24-1297).
3. **Bloom and exposure.** Nine spiral taps at radii `2+39(i/9)²` add channel excess over .78 divided by `1+.34Y` with gain .014. Relative local contrast contributes a daylight gain in stops. Multiply by metered exposure and `1.09−.089|2uv−1|²`, giving 1.09 in the centre and .912 at a corner. [M24 · lens, 1309–1323](../../out/studies/ravine-20261228/index.html#24-1309).
4. **Print.** Interpolate RGB gains from (1.03,.98,1.06) underwater to (1.121,1.083,1.019) in air. [M24 · film, 1093–1097](../../out/studies/ravine-20261228/index.html#24-1093) maps nonnegative x to `sat(x(2.51x+.03)/(x(2.43x+.59)+.14))^.4545` per channel. [Final adjustments, 1324–1331](../../out/studies/ravine-20261228/index.html#24-1324) lift midtones up to 11.3%, trim bright values up to 1.4%, deepen dark air-side colours, retain .932 to .886 of chroma and dither by about ±.006. The rational curve alone does not reproduce the final picture.
