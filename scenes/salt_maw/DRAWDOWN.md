# Drawdown

The first motion should be a hole widening under its own weight. The far lip breaks the light first. A narrow stream of grains drops across the near lip, then the shoulder appears through a curtain. The gold at the top of the cloud should stay pale while the bed turns ochre in its own shadow. Keep the three-valve silhouette, recessed fangs, warm red inner return and low sun from [the direction sheet](NORTH_STAR.md).

[Screening room](../../out/sandworm_atlas/drawdown.html) · [Contact studies](../../out/sandworm_atlas/drawdown/study.html) · [Shot settings](drawdown.json) · [Earlier cut](CATARACT.md)

## Run

Use a built Loft checkout with `loft-tools` and `loft` in `target/lab/`, the media utilities on the path and the existing offline UV packages. Run from the repository root.

```sh
loft check scenes/salt_maw/story.loft --offline
tools/loft-verify/salt_maw/drawdown.sh out/sandworm_atlas/drawdown
```

The cut uses the same absolute time at every lens change. The first frame is centred at 1.270833 s in the simulation. The end is 15.75 s. The film plays 348 exposures at 24 fps, with the same 25.2 m/s arc-length speed through the two banks. The new camera moves independently of the head. The high curl at 3.479167 s is 2.229167 s into the cut. The Oasis print grades the entire exposure.

Use a fresh output folder whenever a shader or source plan changes. The renderer resumes complete PNG exposures by shot and frame, with the plan recorded next to them. The script rebuilds the audio from the two-bank release and landing ledger and encodes a 10-bit AV1 MP4. The screening page uses HTML only for review. Loft owns the geometry, motion, lighting, accumulation and colour.

## What actually moves

The existing [Cataract](CATARACT.md) contact grid records the main bed, launch and return. The former display deformation could raise a mound before the rim had reached it. With `drawdown=1`, the launch bank is displaced by the coarse ledger and the additional movement of a 4.2 m loose layer. The preset heave contributes zero there. `clod_share=0` sends the full coarse discharge through the loose path. No detached polygonal rocks are needed.

1. [Measure the mouth](mouth_section.wgsl). Use the 80 sampled points of the inner return. At every 12 Hz pose, project the polygon into the plane perpendicular to station 295. Intersect 80 uniform rays with the edges and keep the nearest positive radius and axial offset. Use these hits for intake. A normalised triangular average over 13 neighbours spreads the pressure. The full polygon retains the different emergence times of the three tips.
2. [Step the cover](drawdown.wgsl). On a 64 × 48 patch at 0.72 m spacing the solver evaluates the moving polygon at the midpoint of each 1/24 s interval. A column inside the opening can fall at up to the smaller of the normal approach speed and the free-fall speed over the available drop. Its accepted debit cannot exceed the remaining depth. Local support falls inside the advancing aperture. Compression raises the outside edge. Both forces act as pressure differences across cell faces.
3. [Transfer on faces](../../stdlib/physics/granular_cover.wgsl). Horizontal gravity is projected onto the slope. Dry friction removes speed without reversing it. Pressure accelerates a face separately. The donor flux is its signed face speed times the mobile depth, capped at 2.35 m, times `dt/dx`. Each face can take at most 3/16 of its donor in a step. The absolute speed cap is 3.24 m/s. All four faces together leave at least a quarter. Only the inner-rim debit removes material from the patch.
4. [Move the visible surface](sculpt.wgsl). The camera, sun and contact tests use the same triangles. Terrain vertices hit the centres of every cover cell and the zero-valued ghost rows. Finer knots resolve the central cut. Material coordinates follow a backward trace of the staggered velocities. [Shading](shade.wgsl) transports the gradients through that map and tapers detail at the pixel footprint. The bed uses measured sky visibility under the lip. Sand coating on the rim sheds as it rises.
5. [Resolve the falling layer](intake_trails.wgsl). A sorted list of active donors redistributes the existing crumb slots among the last ten intervals. Stable subcell positions join consecutive segments. Each is evaluated under gravity, clipped by scene depth and faded as it enters the moving throat. This is a visible share of material already debited. It never issues fresh sand.

## From spray to cloud

The finer surface is a one-way receiver of the prescribed body motion. The new cover ledger and the larger ejection ledger are separate. The reported swallowed volume is the integrated sink from the loose cover alone. The coarse budget still owns all material lofted off both banks.

- [Discharge](release_field.wgsl) bins the coarse release and momentum by time, bank and azimuth, after any packed mass is deducted. [Two causal filters](release_history.wgsl) over 64 directions retain a short impulse and a longer tail. These are visual reconstructions of the same release.
- [Spindrift](spindrift.wgsl) launches the first spray from the compressed cells around the actual rim. A 12 Hz record supplies its two preceding 24 Hz intervals. Cross section is capped at 0.34 m² per m³ of loose issue. The 16 parcels per source have fixed keys, linear drag, wind and gravity. They deposit fixed-point cross section into the fine light volume. This transfer adds no mass to either ledger.
- [The high curl](lift_dust.wgsl) reads two travel times along the expanding front. The faster fraction can lead the crest where the measured source supports it. Releasing from the old tangent lets the falling shoulder peel away from the turning head. The receiving sheet splits around the descending body. Small-scale breakup still uses the existing [eddy field](EDDY.md).
- Direct and diffuse light, the return from sand and the camera see the folded 160 × 160 × 128 volume. [Sky light](light_dust.wgsl) integrates two oblique path lengths through the local column. [Neighbour exchange](return_light.wgsl) limits leakage across the edge of a shadow. [Camera integration](air.wgsl) includes the full displaced support and uses a normalised angular response. This is an approximation to multiple scattering.

The motion is art-directed. It does not solve feedback from grains into the animal or a full granular continuum coupled to three-dimensional fluid dynamics. The small patch stores one height per column for six seconds. The main ledger lasts 26 seconds. The density and light reconstruction can be tuned without changing the measured sand debit.

## Controls and checks

| Control | Effect |
| --- | --- |
| `drawdown` | Set to 1 for the coupled opening in action 7. Zero keeps legacy placement. |
| `dust_scatter` | Controls the updated optical path. Leave at 1 for this print. |
| `intake_dust` | Resolved streams across the aperture. Zero hides the trails. |
| `dust` | Zero exposes the bare geometry. |
| `clod_share` | Fraction of ejected material assigned to the older rigid path. Zero for this shot. |

[The verification pass](../../tools/loft-verify/salt_maw/check_drawdown.py) checks every interface flux, the deficit against integrated intake, the contour and its pressure footprint, the donor list, the two vent histories and the projected spray area. It seeks into the tail and back and changes the physics key on a warm server. [The parent check](../../tools/loft-verify/salt_maw/check_undercurrent.py) also audits the older bed, body and lighting contracts. The resulting `verification.json` and `intake.csv` belong with the negative.
