# Undercurrent

[Local screening page](../../out/sandworm_atlas/undercurrent.html) · [Shot settings](undercurrent.json) · [Previous shot](INWARD.md) · [Transport background](EDDY.md)

The white curl behind the jaws is the reference to protect. At the bottom of the shot the lee slope should guide the dust. The first loose sheet should tear away, run downhill and settle while the upper cloud is still rolling. The dark holes between those layers should reveal the surface. Look inside the mouth for five staggered rows of curved hooks fading from wet shell to dark red.

## What changed in Loft

At the 26 December snapshot, the seven-day scan from 19 December KST covered 104 recently updated local and remote names including aliases, with 494 unique commits. Main at `0d9b181c` contained 444, and 50 were reachable only from other heads. [Local inventory](../../out/sandworm_atlas/undercurrent/history.md) lists subjects, tips and reachability. The following work was inspected for this shot.

| Work | Decision |
| --- | --- |
| Eight commits on main after Inward, `d7671206..0d9b181c` | Site, illustrations and image preference evaluation. No scene or physics changes in that interval. Preserve the earlier film and inspect matched frames. |
| Live DM, `2b235314` | Borrow the idea of sharing one release between the bed and the air. The branch adapter reads a motor signal that stays idle on action 7. Read the existing swept-skin release directly from `Chambers` and `Shove`. No second withdrawal from the bed. |
| T08 tooth optics in the local frontier notes, 26 December | Apply a wet outer interface and a bounded estimate of extra red light after the two mesh bounces. Adapt the optics to the varying thickness already measured on the hooks. The notes were local research at review time. |
| Four glint, anisotropy, compiler and benchmarking worktrees at `b78fa288` | Experimental surface work. A glitter model would introduce the very bright speckles the low sand needs to lose. No engine fork. |
| Delayed muscle response `4a6a9789`, hoof traction `73977a8b`, spring solvers `a9a4df5d` and `e6250022` | The free span already follows a fixed-length path. Save compliant response for the valves. A contact-driven gait would risk braking the collar at the receiving dune. |
| Character DNA and cloth `b13fd8bf` | No pretrained sand evolution or light solver here. Keep the converted PCDM-Fourier sample from `f4034b92` as a small-scale velocity field. No learned pressure prediction or model training in this pass. |
| Serenity prints `d23b26e2` and acoustics `3a6c3d4d` | Use a shot-specific sound clock and short, dark returns. Keep the Oasis stock. No rocket recordings or impulse responses enter this mix. |

## Physics and cost

[settling_flux.wgsl](../../stdlib/physics/settling_flux.wgsl) transports volume and both horizontal momentum components. [drift_sheet.wgsl](drift_sheet.wgsl) owns the grid and the scene's units. Each cell starts with the previous tick, adds incoming flux, subtracts outgoing flux, then receives the difference of two adjacent cumulative release counts in units of 1/4096 m³. The difference resets at every tick boundary. A parcel starts with 76% of the measured horizontal launch velocity. Initial winds are reduced to 27% near the bed.

For a face with outward horizontal unit vector n, the donor fraction is max(0, v·n Δt/Δx). With Δx = 2.4 m and Δt = 1/12 s, limiting |vx| + |vz| to 23.616 m/s bounds the sum of all four outgoing fractions by 0.82. Edge fluxes vanish. The terrain is the same `face_level` datum and repose displacement used by the ballistic bank. At local slope g = ∇h, fixed for one step,

```
terminal = wind − 9.81 × 0.79 × g / (1 + g·g)
velocity = terminal + (incoming velocity − terminal) exp(−Δt / 0.79)
retained = incoming volume × exp(−Δt / 1.63)
settled  = incoming volume − retained
```

The retained fraction is a **passive tracer** of the measured ejecta. Its settled value retires optical weight. Ballistic landings already credit the bed. This is a one-way approximation with prescribed drag, lifetime and mixing depth. It does not resolve individual grain collisions or update the worm from fluid forces.

One 128-lane workgroup advances 64 × 48 cells for 312 steps on a changed flight. Caching all 313 slices costs 14.67 MiB. The movie samples mass and momentum before dividing, so an empty cell cannot steer its neighbour. Two short noise trajectories alternate with a raised-cosine fade. This limits stretching. Detail modulates the extinction where the simulated current goes.

The upper cloud keeps its existing source and optical folds. The new density fades to the older reconstruction from 4.7 to 10 m above the mesh. The [shared inverse map](shear_pair.wgsl) recovers world height from the folded density coordinates. [Ground illumination](light_dust.wgsl) takes one extra sun path per lit column and at most 15 midpoint samples per column through the same fine extinction. The 160 × 160 × 16 return cache occupies 1.56 MiB. The [diffuse gather](return_light.wgsl) stops the downward path at the dune near the bed. A vertical column approximates the upward hemisphere. Sky fill and albedo remain calibrated constants.

The [enamel](shade.wgsl) uses a normal-incidence reflectance of 0.0301. A ratio r = 0.78 (1 − sky access) × (0.42, 0.09, 0.08) bounds the remaining warm bounce series by r/(1 − r) times the second bounce, channel by channel. The previous two bounces remain counted once. Where the mineral section thins, transmission from the existing slab estimate can reach the tip. This models indirect colour approximately. The five hooked rows are inherited from Inward.

## What to measure

A uniform residence time makes the global retained volume predictable without knowing the velocity field. Every tick must agree with V[t] = exp(−Δt/1.63) × (V[t−1] + released[t]). The [GPU audit](../../tools/loft-verify/salt_maw/check_undercurrent.py) checks that curve within 2 × 10⁻⁵ of its peak, total retained plus retired volume within 3 × 10⁻⁶ of the issue, nonnegative loads, active banks, seek repeatability and attenuation along the return path. The usual spine, grip and integer bed accounting checks run on the same graph.

An independent scalar reference injected 1 m³ on three planes for 18 ticks. With no wind or initial speed, a horizontal bed has zero travel and the −0.615 lee slope gives 2.7398 m downhill. An oblique release at (8, −3) m/s on slope (−0.35, 0.3) gives (7.4343, −3.6424) m. Each retains 0.39842 m³. The discrete centroid matched the analytic geometric sum to within 10⁻⁸ m. [Scalar results](../../out/sandworm_atlas/undercurrent/reference.json) test the equations independently of Metal.

Use the jaw at scene time 3.479 s to compare the lip, upper plume and the sloping lower left at equal exposure. Follow the wide view through the receiving bank at 6.938 s and the settling wake at 11.146 s. The photometric comparison holds the flight, lens, shutter, samples and stock fixed. Set `sand_current` and `wet_enamel` to zero to return to the Inward look. Both default to zero. A change to optical density can change integrated brightness outside the immediate area.

## Reproduce

From the repository root with the local Loft tools, uv, cwebp, ffmpeg and ffprobe available, run

```sh
tools/loft-verify/salt_maw/undercurrent.sh
```

The script schedules the audit, measured mix, seven matched frames, 3200 × 1600 six-sample portrait, then a 348-frame 1440 × 720 screening cut. The live recipe is [undercurrent.json](undercurrent.json). The diagram uses the analytic centreline, with 192 m behind the collar at 25.2 m/s. The trajectory is prescribed in material distance along a gravity-shaped arc. The buried drive peaks at −8 rpm, the neck stays fixed, and the final 35 frames let the bank fall in. The separate rehearsal uses estimated sand cues. The measured mix takes release and landing rates from the GPU history. Only an encoded and probed movie replaces the audio player.

Use a fresh parent directory ending in `/undercurrent` after changing shader sources. Within one revision the script can resume interrupted frame batches. It creates the review page in the parent directory. The reference and branch inventory are dated study records.
