# B01 · Ordered volumetric fiber transport

**CPU Gate B PASS. Metal Gate B remains OPEN.** The signed change in front-lit luminance from putting silver in front of dark hair was **+0.038989**. The independent walk gave **+0.038673**. Mixing the same column gave exactly zero.

[Proof plate](b01_fiber_transport_proof.webp) · [Measurements](metrics_b01.json) · [Derivation and conservation proof](TRANSPORT.md) · [B02 interface and replay](PORT.md) · [Pre-run predictions](DESIGN.md)

## Layer reversal

The two beds use the same optical thicknesses, 2 for low-pigment silver and 1 for dark hair. Only their order changes. The oracle's approximate 95% sampling interval for ΔY is [0.038256, 0.039090]. This interval excludes model and discretization error.

| Arm | Front ΔY | Relative error |
|---|---:|---:|
| M12 direct-lobe control | 0.004578 | 88.16% |
| Single event | 0.008506 | 78.00% |
| Collapsed tail | 0.000000 | 100.00% |
| Ordered f64 | 0.038989 | 0.82% |
| Packed CPU readback | 0.038978 | 0.79% |
| Full-event MC | 0.038673 | reference |

The largest ordered RGB component error is 0.82%. Even using the worst interval endpoint, the packed ΔY error is 1.89%. Reversing the normal-to-normal transmission coefficient changes it by only 6.939e-17, as expected from reciprocity.

## Radiance and volume

Each error pools three linear bands under 0°, 90° and 160° unit-peak panels. The last column measures ordered 160° luminance divided by the one-event result. No exposure, compositing, image fit or clamping enters these errors.

| Bed | Single RMSE | Mixed RMSE | Ordered RMSE | LUT RMSE | Backlit gain |
|---|---:|---:|---:|---:|---:|
| Dark Afro | 0.00008984 | 0.00003609 | 0.000006411 | 0.000005967 | 1.07× |
| Fair Chestnut | 0.005670 | 0.0009356 | 0.00002282 | 0.00003177 | 1.29× |
| Silver over dark | 0.03095 | 0.01531 | 0.0001546 | 0.0001484 | 2.41× |
| Blond backlit | 0.02197 | 0.001211 | 0.00007350 | 0.00006699 | 1.51× |
| Uruk matted locks | 0.0001911 | 0.0001320 | 0.00002253 | 0.00002183 | 1.08× |
| Dark over silver | 0.02605 | 0.008167 | 0.0001552 | 0.0001689 | 2.45× |
| three clumps | 0.01289 | 0.002409 | 0.00007194 | replay | 1.49× |
| off-knot chestnut | 0.004692 | 0.0009926 | 0.00003410 | 0.0009207 | 1.28× |

Across the six primary beds, RMSE falls from 0.01894 to 0.00009528. Chestnut, silver-first and blond together improve by **222.2×**. Their later events add 0.014751, 0.003840, 0.043066 to linear red minus blue at 160°. The corresponding MC estimates are 0.014717, 0.003824, 0.043173. The gain is small on the darkest bed.

The single-event arm uses the same reciprocal kernel as the full solver. The additional M12 control averages the supplied direct lobes over impact using M12 widths, panel power and exact slab visibility. M12 also has a hand-tuned bounce and shoulder, so neither control is a frame replay. The mixed control retains an optical-depth-weighted angular kernel and solves every order in one uniform bed. It removes only the material sequence.

## What passed

* The clear furnace deviates from 1 by at most 5.018e-14. Maximum port total is 1.0000000000000502 before any rounding. Largest reciprocal residual is 6.128e-14. The proof bounds the whole pigment square, verified numerically at 19 pigment pairs. The floating-point tolerance is 2×10⁻¹⁰.
* Chestnut R, TT and TRT longitudinal centroids are 4.34°, -1.90°, -1.96° at 2° cuticle tilt. Surface R is neutral. The residual-order events are explicitly sampled. All 4,194,304 histories ended in escape or accounted roulette, with up to 46 collisions.
* Hairline width is **3.921 mm** on the accumulated 10–90% occupancy scan. The four-stratum control has 0 holes across 67,584 dense subrays. Root radii run 7–35 µm and both radius and occupancy reach zero at the tip. The shaft sketch is illustrative.
* The eight-span scratch test preserved 591,737 M12 directory entries including 589,057 excess entries. These are directory records, not visible fragments. Five synthetic columns exercised another 32,833 excess spans, including a 32,768 boundary and three flagged replays. Lost spans were 0.
* [Shader validation](checks/wgsl.log) passed with zero species tokens. [Offline Loft validation](checks/loft.log) reports deterministic compute, six storage buffers and no diagnostics. [The LUT](tables/b01_dual_scatter_luts.bin) uses **250,720 bytes**. The worst packed knot error is 0.0001137. The CPU mirror decoded all 31,744 finite nonnegative half patterns exactly.

## Handoff limits

These are synthetic aligned 4 mm beds in three spectral bands. The reference uses a finer independent 19 × 46 grid, 48 impact nodes and individual random flights. It shares the collision model with the 15 × 34, 40-impact solver. Agreement tests slab transport, not the approximation of curved 3D grooms or real measured hair. The plate shows angular response maps.

The table is for a normal camera, a fixed panel width and six ordered material pairs. Interpolation, especially away from optical knots, costs accuracy as shown above. A third run, unsupported order or excessive depth requires full replay. The CPU handles that replay. B02 still needs a device route, motion and silhouette validation, visual review and uncontended whole-groom timing. No GPU work was run.

## Reproduction

From this directory run `./cpu.sh verify_b01_fiber.py`. It bakes the table, checks both shaders and the offline fixture, runs the deterministic CPU experiments, writes metrics and regenerates the plate. It exits nonzero on any failed check. The host light lock and the existing offline uv environment are required. Rebuild only the plate with `./cpu.sh proof_plate.py`.
