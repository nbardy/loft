# Drawdown

The first motion should be a hole widening under its own weight. The far lip breaks the light first. A narrow stream of grains drops across the near lip, then the shoulder appears through a curtain. The gold at the top of the cloud should stay pale while the bed turns ochre in its own shadow. Keep the three-valve silhouette, recessed fangs, warm red inner return and low sun from [the direction sheet](NORTH_STAR.md).

[Screening room](../../out/sandworm_atlas/drawdown-final.html) · [Portable page](../../out/sandworm_atlas/drawdown-final/Drawdown-review.html) · [First print](../../out/sandworm_atlas/drawdown.html) · [Contact studies](../../out/sandworm_atlas/drawdown/study.html) · [Shot settings](drawdown.json) · [Earlier cut](CATARACT.md)

## Run

Use a built Loft checkout with `loft-tools` and `loft` in `target/lab/`, FFmpeg with SVT-AV1, `cwebp`, the local build scheduler and the existing offline UV packages. Run from the repository root. Keep a separate output folder for every shader revision. Frames are resumable within one revision. The recipe pins the scene parameters and lenses but does not pin the source files.

```sh
export PATH="$PWD/target/lab:$HOME/.local/bin:$PATH"
tools=tools/loft-verify/salt_maw
out=out/sandworm_atlas/drawdown-final
loft check scenes/salt_maw/story.loft --offline
"$tools/drawdown.sh" "$out"
```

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

The review page uses the first and second lenses on one continuous time line. The before-and-after section looks through the older lens throughout. The two views must match shot timing, resolution, shutter and camera settings. The scrubber linearly interpolates the 24 Hz cover ledger at the centre of each shutter. Loft owns all geometry, lighting, accumulation and colour. Browser code only runs playback, inspection and the scrubber.

## What actually moves

The existing [Cataract](CATARACT.md) contact grid records the main bed, launch and return. The former display deformation could raise a mound before the rim had reached it. With `drawdown=1`, the launch bank is displaced by the coarse ledger and the additional movement of a 4.2 m loose layer. The preset heave contributes zero there. `clod_share=0` sends the full coarse discharge through the loose path. No detached polygonal rocks are needed.

1. [Measure the mouth](mouth_section.wgsl). Use the 80 sampled points of the inner return. At every 12 Hz pose, project the polygon into the plane perpendicular to station 295. Intersect 80 uniform rays with the edges and keep the nearest positive radius and axial offset. Use these hits for intake. A normalised triangular average over 13 neighbours spreads the pressure. The full polygon retains the different emergence times of the three tips.
2. [Step the cover](drawdown.wgsl). On a 64 × 48 patch at 0.72 m spacing the solver evaluates the moving polygon at the midpoint of each 1/24 s interval. A column inside the opening can fall at up to the smaller of the normal approach speed and the free-fall speed over the available drop. Its accepted debit cannot exceed the remaining depth. Local support falls inside the advancing aperture. Compression raises the outside edge. Both forces act as pressure differences across cell faces.
3. [Transfer on faces](../../stdlib/physics/granular_cover.wgsl). Horizontal gravity is projected onto the slope. Dry friction removes speed without reversing it. Pressure accelerates a face separately. The donor flux is its signed face speed times the mobile depth, capped at 2.35 m, times `dt/dx`. Each face can take at most 3/16 of its donor in a step. The absolute speed cap is 3.24 m/s. All four faces together leave at least a quarter. Only the inner-rim debit removes material from the patch.
4. [Move the visible surface](sculpt.wgsl). The camera and sun use the same triangles. Contact for the loose layer uses the underlying finite-volume columns. Terrain vertices hit the centres of every cover cell and the zero-valued ghost rows. Finer knots resolve the central cut. Material coordinates follow a backward trace of the staggered velocities. [Shading](shade.wgsl) transports the gradients through that map and tapers detail at the pixel footprint. Two pairs of signed noise fields change wind-ripple amplitude and phase. Where a pair vanishes, a crest can split or terminate. Sliding erases these ridges. The bed uses measured sky visibility under the lip. Sand coating on the rim sheds as it rises.
5. [Resolve the falling layer](intake_trails.wgsl). Sixteen 24 Hz intervals share 122,880 slots. Compact the draining cells in row order. Up to 120 active columns each get 8 × 8 subcell positions. At higher occupancy the solver retains at least one position per donor. The opening uses all 64 strata per column.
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

## Controls and checks

| Control | Effect |
| --- | --- |
| `drawdown` | Set to 1 for the opening in action 7 with sand enabled and positive roof depth. Zero keeps legacy placement. |
| `dune_ribs` | Wind relief transported with the loose cover. The print uses 0.93. |
| `dust_scatter` | Controls the updated optical path. Leave at 1 for this print. |
| `intake_dust` | Resolved streams across the aperture. Zero hides the trails. |
| `dust` | Zero exposes the bare geometry. |
| `clod_share` | Fraction of ejected material assigned to the older rigid path. Zero for this shot. |

[The verification pass](../../tools/loft-verify/salt_maw/check_drawdown.py) checks every interface flux, the deficit against integrated intake, the contour and its pressure footprint, the donor list, the two vent histories and the projected spray area. It seeks into the tail and back and changes the physics key on a warm server. [The parent check](../../tools/loft-verify/salt_maw/check_undercurrent.py) also audits the older bed, body and lighting contracts. The resulting `verification.json` and `intake.csv` belong with the negative.

## Measured on the final recipe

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
