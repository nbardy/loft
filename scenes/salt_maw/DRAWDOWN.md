# Drawdown

The first motion should be a hole widening under its own weight. The far lip breaks the light first. A narrow stream of grains drops across the near lip, then the shoulder appears through a curtain. The gold at the top of the cloud should stay pale while the bed turns ochre in its own shadow. Keep the three-valve silhouette, recessed fangs, warm red inner return and low sun from [the direction sheet](NORTH_STAR.md).

[Screening room](../../out/sandworm_atlas/drawdown-master.html) · [Portable page](../../out/sandworm_atlas/drawdown-master/Drawdown-review.html) · [First print](../../out/sandworm_atlas/drawdown.html) · [Contact studies](../../out/sandworm_atlas/drawdown/study.html) · [Shot settings](drawdown.json) · [Earlier cut](CATARACT.md)

## Ingestion

The [three-second mouth study](../../out/sandworm_atlas/ingestion/Ingestion.html) holds the opening lens through frame 29 and follows the face through frame 72. The slider compares the same 17 exposures with the pressure take. Set the film to quarter speed and follow the sand between the lips during the last third of the first shot.

```sh
tools/loft-verify/salt_maw/drawdown.sh out/sandworm_atlas/ingestion --bite out/sandworm_atlas/drawdown-master/pressure
```

The previous pressure negative is optional. Leave out its folder to render just the film and measurements. Use a fresh destination if any shader or control changes. The preset keeps the pressure lens, shutter, Oasis grade, 25.2 m/s drive and a zero rigid fraction. `bite_response = 1` enables contact on the Drawdown shot. At zero the graph uses the earlier response.

### What the mouth feels

1. Run the pressure stroke once. At pose k, sample the loose layer from pose k−1 at the **current folded** tip. Use both horizontal neighbours on each side of the centreline. The completed step is essential because a cover interval interpolates between two mouth poses. Reading the end of that same interval would make the actuator depend on its own future travel.
2. Let h be static cover plus the signed change in loose height, in metres. The fraction of remaining stroke released is `jaw_relief × (1 − smoothstep(0, roof_depth_m, h))`. When the bed drops the lips can part. A pile pressing on them can delay the stroke. [BiteLoad](biteload.wgsl) records static height, mobile height, prescribed opening and corrected opening. Refit the driven spine, springs and lip, clear the provisional sand transfers and solve again. Only this last bed pays for the intake. This is one correction on a prescribed path. It leaves the worm's forward speed and landing unchanged.
3. Use the [measured inner roll](rim_sample.wgsl) to intersect the camera and solar depth rays with the same opening. Behind the roll, intersect 60 meridians from the rendered inner wall with a plane normal to the curved spine. A ray from its centre to the sample measures the local radius. A constant radius left a bright band of terrain between the fangs as the liner widened. The coarser [ray mesh](clear_passage.wgsl) tests triangle centres. The loose layer still owns the volume ledger. The signed [cut](cavity.wgsl) suppresses the part of a single-valued height field that would otherwise continue through the hollow throat.

### What each stream hits

The [contact pass](intake_trails.wgsl) evaluates each end of a packet from its own release time. Tangential slip on the moving roll is bounded by dry friction. A parcel either slides on the return or falls through the opening. At the trailing edge it inherits the local velocity, then falls under gravity. The resolved fraction spends only the corresponding donor debit. Remainders are unresolved swallowed material. The stream width and resolved optical fraction are art controls.

A fang can travel about 2.1 m in a 12 Hz step. Each of 144 fangs contributes five cross sections sampled from the actual [enamel chart](tooth_path.wgsl). Fit area-equivalent circles, join four tapers and sweep between poses. Cull groups of eight, then individual swept bounds. [Advance against a supporting plane](../../stdlib/physics/swept_taper.wgsl) until separation is at most 50 µm, up to 20 iterations. The grain chord over one pose differs from a gravity arc by at most g Δt²/8, or 8.52 mm, within the 34 mm collision radius. The timing tolerance applies to the linear surrogate. A grazing touch can still be missed at the iteration limit. [Resolve](sieve_grains.wgsl) up to two impacts with friction 0.38 and normal restitution 0.075 relative to the moving tooth. ToothHits records the latest impact on either end of a strand. Many strands become hidden or lose their optical weight.

The [light grid](curtain.wgsl) integrates four locations along each exposed strand into 25 cm cells facing the sun. Spread projected area over the eight neighbours and sum optical depth down each column to the slab midpoint. Attenuate the direct beam on both grains and skin. The falling layer casts its own shadow without issuing a second cloud. The far plume keeps its existing transport.

[Contact checks](../../tools/loft-verify/salt_maw/check_bite.py) compare a disabled stroke, full contact and a toothless mouth. They test the predicted displacement at all 313 poses, section centres against rendered vertices, rebound in the moving frame, both ends of a deflected strand, the projected area and the optical depth prefix. A separate shallow crossing has known first contact at 1/30 of an interval even when both endpoints are outside.

In this take, the folded-tip correction peaks at 2.0833 s of simulation time. The additional 0.0610 opening fraction buys 0.366 m of reach. The loose-layer debit rises from 122.806 to 130.818 m³. Maximum imbalance over the cover history is 1.72 × 10⁻⁶ m³. At 2.4375 s (1.1875 s on film) 27 teeth register contact. Of 387 intercepted strands with positive optical weight, 381 move by over 1 cm relative to the toothless control. These are simulation counts before camera occlusion. Both prints use the same lens, shutter, grade and body motion. The new print also increases `intake_dust` from 0.44 to 1.02. This weights the visible sand and its shadow. The bed ledger is independent of this setting. See the [GPU measurements](../../out/sandworm_atlas/ingestion/verification.json).

## Where to look in the earlier cuts

Start with [the early opening](../../out/sandworm_atlas/drawdown-master/pressure/Drawdown.mp4). At 0.77 s the lower valve lifts clear while the middle of the dune continues to fall. At 0.90 s the two lips straddle a curtain of moving sand. This is my preferred take for the bite. The [later opening](../../out/sandworm_atlas/drawdown-master/Drawdown.mp4) holds a smaller, deeper pocket for longer. Its first white curl is easier to read. The [quarter-speed view](../../out/sandworm_atlas/drawdown-master/First-contact.mp4) follows that later opening. Aim the slider at frame 22 of 29 and switch between the takes with the frame held still.

## Run

Use a built Loft checkout with `loft-tools` and `loft` in `target/lab/`, FFmpeg with SVT-AV1, `cwebp`, the local build scheduler and the existing offline UV packages. Run from the repository root. Keep a separate output folder for every shader revision. Frames are resumable within one revision. The recipe pins the scene parameters and lenses but does not pin the source files.

```sh
export PATH="$PWD/target/lab:$HOME/.local/bin:$PATH"
tools=tools/loft-verify/salt_maw
out=out/sandworm_atlas/drawdown-master
loft check scenes/salt_maw/story.loft --offline
"$tools/drawdown.sh" "$out"
"$tools/drawdown.sh" "$out" --pressure
```

The second command runs the alternate from its own empty history, with only `jaw_relief` changed. Both cuts include the full landing and tail.

The film runs at 24 fps and 1920 × 960. There are 348 exposures and no time jump between lenses. Loft integrates 5 samples of the 46° shutter over the opening, 4 of the 52° shutter on the face, then 2 of the 64° shutter in the crossing. The first frame is centred at 1.270833 s of simulation time. The high curl at 3.479167 s falls 2.229167 s into the film. The far bank takes the head at 4.920232 s. The last exposure ends by 15.75 s of simulation time. Oasis grades the entire exposure. The two-bank ledger drives the stereo mix.

For the optional close inspection, run the detail pass. It samples the same 29-frame interval 116 times at 96 Hz with three shutter samples per exposure. The silent clip plays those new exposures at 24 fps. The six contact prints use eight samples at 2880 × 1440. The comparison needs a local copy of the original Cataract negative.

```sh
"$tools/drawdown_detail.sh" "$out"
previous=out/sandworm_atlas/cataract/frames
tools/gpu_lock.sh --gpu-burst --cpu-cores 1 --mem 1.75 --max-minutes 5 "Match seven camera exposures" \
    uv run --offline --no-project python "$tools/drawdown_match.py" "$out" "$previous"
agent-build --light --cpu-cores 2 uv run --offline --no-project python "$tools/drawdown_review.py" "$out" \
    --previous "$previous" --matched "$out/matched" --portrait "$out/hero/porcelain-0000.png"
```

The print uses independent AV1 pictures. A long prediction chain leaked blocks of bright sky into the jaw before a camera cut. [The print check](../../tools/loft-verify/salt_maw/check_print.py) compares decoded and source luminance averaged over every 64 × 64 tile and verifies timestamps and keyframes. This detects block contamination and dropped frames. It does not measure preservation of individual grains.

The review page uses the first and second lenses on one continuous time line. The before-and-after section looks through the older lens throughout. The two views must match shot timing, resolution, shutter and camera settings. The scrubber linearly interpolates the 24 Hz cover ledger at the centre of each shutter. Loft owns all geometry, lighting, accumulation and colour. Browser code only runs playback, inspection and the scrubber.

## What actually moves

The existing [Cataract](CATARACT.md) contact grid records the main bed, launch and return. The former display deformation could raise a mound before the rim had reached it. With `drawdown=1`, the launch bank is displaced by the coarse ledger and the additional movement of a 4.2 m loose layer. The preset heave contributes zero there. `clod_share=0` sends the full coarse discharge through the loose path. No detached polygonal rocks are needed.

1. [Measure the mouth](mouth_section.wgsl). Use the 80 sampled points of the inner return. At every 12 Hz pose, project the polygon into the plane perpendicular to station 295. Intersect 80 uniform rays with the edges and keep the nearest positive radius and axial offset. Use these hits for intake. A normalised triangular average over 13 neighbours spreads the pressure. The full polygon retains the different emergence times of the three tips.
2. [Step the cover](drawdown.wgsl). On a 64 × 48 patch at 0.72 m spacing the solver evaluates the moving polygon at the midpoint of each 1/24 s interval. A column inside the opening can fall at up to the smaller of the normal approach speed and the free-fall speed over the available drop. Its accepted debit cannot exceed the remaining depth. Local support falls inside the advancing aperture. Compression raises the outside edge. Both forces act as pressure differences across cell faces.
3. [Transfer on faces](../../stdlib/physics/granular_cover.wgsl). Horizontal gravity is projected onto the slope. Dry friction removes speed without reversing it. Pressure accelerates a face separately. The donor flux is its signed face speed times the mobile depth, capped at 2.35 m, times `dt/dx`. Each face can take at most 3/16 of its donor in a step. The absolute speed cap is 3.24 m/s. All four faces together leave at least a quarter. Only the inner-rim debit removes material from the patch.
4. [Move the visible surface](sculpt.wgsl). The camera and sun use the same triangles. Contact for the loose layer uses the underlying finite-volume columns. Terrain vertices hit the centres of every cover cell and the zero-valued ghost rows. Finer knots resolve the central cut. Material coordinates follow a backward trace of the staggered velocities. [Shading](shade.wgsl) transports the gradients through that map and tapers detail at the pixel footprint. Two pairs of signed noise fields change wind-ripple amplitude and phase. Where a pair vanishes, a crest can split or terminate. Sliding erases these ridges. The bed uses measured sky visibility under the lip. Sand coating on the rim sheds as it rises.
5. [Resolve the falling layer](intake_trails.wgsl). Sixteen 24 Hz intervals share 122,880 slots. Compact the draining cells in row order. Up to 120 active columns each get 8 × 8 subcell positions. At higher occupancy the solver retains at least one position per donor. The opening uses all 64 strata per column.
   Each shutter sample moves the donor point within its stratum, using the same position for successive release intervals. Otherwise a single trail breaks into dots. The lateral footprint includes the 9 cm stratum's box variance of 0.000675 m². The integral of opacity stays fixed as the strand broadens.
6. [Intercept on the rim](intake_trails.wgsl). The two endpoints of adjacent intervals use exactly the same free-flight function. A candidate packet brackets the first change from positive to negative lead and refines it with up to five secant steps. A small radial miss permits a short ride on that angular sector. Keep the initial offset across the rolled edge and vary the grip by the local pocket. Concentrating every packet onto the contour produced a false second lip in the first trial. Release after 43–143 ms with a fraction of the measured edge velocity, an inward slip and gravity. Discard the optical chord between incompatible endpoints. Teeth occlude the grain pass but have no individual collision response.
7. [Light the strands](grains.wgsl). The intercepted fraction uses the same [folded solar path](beam_depth.wgsl) as the jaw, with another path to the zenith. This approximates the grain colour with two light sources. The displayed volume is bounded by the past debit of its own interval. The optical packet gains change visibility without creating new material.

## From spray to cloud

The finer surface is a one-way receiver of the prescribed body motion. The new cover ledger and the larger ejection ledger are separate. The reported swallowed volume is the integrated sink from the loose cover alone. The coarse budget still owns all material lofted off both banks.

- [Discharge](release_field.wgsl) bins the coarse release and momentum by time, bank and azimuth, after any packed mass is deducted. [Two causal filters](release_history.wgsl) over 64 directions retain a short impulse and a longer tail. These are visual reconstructions of the same release.
- [Spindrift](spindrift.wgsl) launches the first spray from the compressed cells around the actual rim. A 12 Hz record supplies its two preceding 24 Hz intervals. Cross section is capped at 0.34 m² per m³ of loose issue. The 16 parcels per source have fixed keys, linear drag, wind and gravity. Pull each world-space source through the same shear map as the camera before depositing its fixed-point cross section into the fine light volume. Omitting that pull offsets new spray from the surface. This transfer adds no mass to either ledger.
- [The high curl](lift_dust.wgsl) reads two travel times along the expanding front. The faster fraction can lead the crest where the measured source supports it. Releasing from the old tangent lets the falling shoulder peel away from the turning head. The receiving sheet splits around the descending body. As the pressure pulse ends, dilute the continuing release by the ratio of its initial radius times thickness to its current radius times thickness. That eliminates a dark streak which previously detached and rose into the sky after the tail vanished. Small-scale breakup still uses the existing [eddy field](EDDY.md).
- Near the moving mouth, use the solid angle of a disk to estimate the increase in approach speed. With `z` the positive axial distance in aperture radii, the on-axis factor is `1 − z/√(1 + z²)`. At constant flux the local residence fraction is `drift / (drift + approach)`. Apply that fraction to reconstructed extinction before scattering. This makes the flow into the throat visible without cutting a hard-edged tunnel through the plume.
- Direct and diffuse light, the return from sand and the camera see the folded 160 × 160 × 128 volume. [Sky light](light_dust.wgsl) integrates two oblique path lengths through the local column. [Neighbour exchange](return_light.wgsl) limits leakage across the edge of a shadow. [Camera integration](air.wgsl) includes the full displaced support and uses a normalised angular response. This is an approximation to multiple scattering.

The motion is art-directed. It does not solve feedback from grains into the animal or a full granular continuum coupled to three-dimensional fluid dynamics. The small patch stores one height per column for six seconds. The main ledger lasts 26 seconds. The density and light reconstruction can be tuned without changing the measured sand debit.

## Opening under load

The original actuator begins its opening stroke eight metres before the collar crosses the crest. At peak intake the jaw setting barely matters. In the new [stroke](runout.wgsl) the folded tip sits 0.47 times the resting reach ahead of the collar. Evaluate its actual curved path against the same analytic [dune](scarp.wgsl) that defines the launch. The vertical overburden at this point is `h`. Keep the sensor at the folded length to avoid a loop where lifting the lip automatically unloads it further.

Approximate the ratio of overburden pressures by `h / roof_depth_m`. With `f` the distance-driven opening fraction, the released fraction before closure is

```
u = 1 − smoothstep(0, roof_depth_m, h)
opening = f + (1 − f) × jaw_relief × drawdown × u
```

The early version uses `jaw_relief = 0.38` and an 11 m pressure depth. Once the jaw has fully opened, both versions share the same closure, heading and forward travel. The pressure sensor estimates the overlying load from the resting dune. It does not read stresses back from the mobile sand. The loose layer responds to the resulting moving inner contour.

| Measurement | Later opening | Early opening |
| --- | ---: | ---: |
| Loose sand swallowed | 80.875 m³ | 122.806 m³ |
| Peak rate | 251.49 m³/s | 452.06 m³/s |
| Deepest point in the loose layer | 3.61 m | 2.97 m |
| Intake with jaw reduced from 1.181 to 0.28 | 79.352 m³ | 78.357 m³ |
| Loose ejection at launch, separate ledger | 1,722.59 m³ | 1,666.45 m³ |
| Loose ejection at landing | 917.49 m³ | 917.49 m³ |

Opening early increases the affected area. The pocket takes more material while remaining shallower. The narrow-jaw control changes the early intake by 36%. Restoring the original jaw on the same server reproduces the cover exactly. The largest bed deficit error is below 0.000002 m³ in both takes. The 24 Hz sink measures only loose sand. Do not add it to the coarse ejection numbers to estimate a single closed budget.

## Controls and checks

| Control | Effect |
| --- | --- |
| `drawdown` | Set to 1 for the opening in action 7 with sand enabled and positive roof depth. Zero keeps legacy placement. |
| `bite_response` | Couple the moving cover to the jaw and resolve grains on the lips and teeth. Requires the loose cover. Zero preserves the pressure take. |
| `jaw_relief` | Share of remaining jaw travel released as the folded tip unloads. Zero preserves the later opening. |
| `dune_ribs` | Wind relief transported with the loose cover. The print uses 0.93. |
| `dust_scatter` | Controls the updated optical path. Leave at 1 for this print. |
| `intake_dust` | Resolved streams across the aperture. Zero hides the trails. |
| `dust` | Zero exposes the bare geometry. |
| `clod_share` | Fraction of ejected material assigned to the older rigid path. Zero for this shot. |

[The verification pass](../../tools/loft-verify/salt_maw/check_drawdown.py) checks every interface flux, the deficit against integrated intake, the contour and its pressure footprint, the donor list, the two vent histories and the projected spray area. It seeks into the tail and back and changes the physics key on a warm server. [The parent check](../../tools/loft-verify/salt_maw/check_undercurrent.py) also audits the older bed, body and lighting contracts. The resulting `verification.json` and `intake.csv` belong with the negative.

## Measured on the later opening

| Quantity | Result |
| --- | --- |
| Intake window on film | 0.2083–1.0833 s |
| Peak rate | 251.49 m³/s at the centre of the interval around 0.7292 s |
| Intake, loose layer | 80.8750 m³ |
| Bed deficit versus integrated intake | 1.29 × 10⁻⁶ m³ maximum numerical difference |
| Loose height relative to its supporting bed | −3.607 to +0.875 m |
| Measured speed from body chords | 25.1935–25.2013 m/s |
| Resolved strands at 0.7708 s | 34,816 |
| Fine spray cross section at that instant | 3.287 m², expected 3.142–3.437 m² |
| Loose ejection, launch and receiving banks | 1,722.591 and 917.494 m³ in the separate coarse ledger |

The exposure comparison uses decoded 8-bit luma in matched 1440 × 720 frames. In face frame 53, columns 186–482 and rows 227–329, the target mean was 184–224. The first trial read 148.7 and the selected trial reads 187.2. In crossing frames 0 and 64 the number of samples below 108 on a fixed bright-sky mask drops from 3,275 and 1,217 in Cataract to 0 and 4. The sky mask uses luma above 184 in the corresponding clear control. The mask measures false dark flecks. The old and new cameras are both included in the review.

The first close view showed parallel grain tracks and a stippled slope. On opening frame 1, a 720 × 306 crop starting at (345, 241) has a mean change of −0.26 luma units from the 1440 preview. A Hann-windowed radial spectrum gives 2.27 versus 1.55 units RMS in wavelengths of 8–30 pixels. Finer wavelengths drop from 1.03 to 0.87. The ripple train is still directional, particularly near grazing incidence.

At 1920 × 960 the near-lip check uses opening exposures 18 through 22, zero-based. A 346 × 270 crop at (895, 415) has a change of +0.033 codes in mean luma after resolving the donor footprint. In a Hann-windowed spectrum the energy for periods of 4–15 pixels falls by 27.2%. The portion with absolute vertical frequency below 0.34 times horizontal falls by 34.5%. Energy at 15–46 pixels falls by 2.1%. Fine streaks remain in the stream. Six frames sampled across the three lenses with the new actuator set to zero reproduced the original lossless exposures byte for byte.
