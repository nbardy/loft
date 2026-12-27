# B06 · Explicit swept curves

**Metal verdict OPEN.** [Proof plate](b06_swept_curves_proof.webp) · [Metrics](metrics_b06.json) · [Native CPU views](cpu/) · [Predictions](DESIGN.md)

The 1024² CPU replay lowers the actual [groom WGSL](b06_swept_curves.wgsl) and a lane-local V01 receiver through F01's scalar harness. It rounds the MRTs and premultiplied fiber attachment to binary16. Device precision, raster snapping, the **2.5 ms resolve, 3.8 ms groom and 12 ms portrait p95** and blind preference against B04 and B05 remain unmeasured. Keep the incumbent pending those gates.

## Method

V01 supplies the dressed heads, lens, exposure, base guide sets, barycentrics and 3.3 rad/s wind. B03 supplies contact routines. B01 supplies homogeneous reflectance and diffuse forward coefficients at optical depth two. The new prelight evaluates approximate Marschner R, TT and TRT with mirrored cuticle shifts once per surviving span. A broad angular average tied to scalp position bridges the opposing combs. The 256² key map retains the first depth and summed coverage, softening distant shadows with a 3×3 transmission filter. It approximates deep self-shadow and can leave stepped shadows at the temples.

One camera traversal uses 8×8 tile masks, the farthest receiver in each tile and 2 px X/Y strip intersections at the current phase of eight wind sectors. The three prepacked view permutations sort whole guides into 4 mm near-depth bands. They are locality hints. The live queue uses actual clipped depth. Consecutive links merge by maximum coverage only at a covered common knot. Other passages enter independently. Three ordered events precede an opacity-weighted tail with product transmission. There is no spill or second walk. Tail color loses depth order. The analytic normal-width filter approximates a pixel box and does not model correlated subrays.

## Evidence

The three modules pass `wgsl-check --forbid-holes`. All four schedules pass `check --offline --json`. The [gallery](b06_groom_triptych.loft) uses 97 passes and each portrait uses 32. All 193 passes are deterministic, with at most seven storage bindings per stage and 0 B workgroup memory. The new groom has 353 lines and 14 `if` statements. It uses six compute passes with one camera resolve into a dedicated rgba16f target. The inherited dressed receiver and gallery are separate. The species scan excludes quoted paths.

| Style | Spans | Converted bytes | Declared groom bytes | Forehead p95 |
|---|---:|---:|---:|---:|
| [Silvan](b06_silvan_braid.loft) | 139,772 | 8,436,688 | 55,683,856 | 0.569 mm |
| [Elba](b06_elba_coils.loft) | 181,281 | 11,490,732 | 68,616,524 | 0.401 mm |
| [Heroine](b06_heroine_part.loft) | 139,772 | 3,201,936 | 55,683,856 | 0.538 mm |

Converted bytes count production tables created here. The groom allocation includes shared guide data where used, the rim map and fiber target. Device residency is unknown. The 6,972,256-byte Elba control is separate.

**Geometry and comparison.** All 460,809 original spans remain. The copper braid continues through the free nape lengths of 1,563 guides and releases into the original shoulder fit. The coil fringe uses a length-preserving reseat on 1,523 guides. The diagnostic curl adds 16 links on an existing temple seat. The pale style keeps the original knots. The six `*_original.webp` views retain the common knots on both changed styles, including the same diagnostic curl for Elba. Compare those controls before attributing a visual difference to the engine. Two groups of nine strands each receive an extra tip gust at `wind=2` on Silvan and Heroine.

## CPU results

* At (779, 189), root 36601 contributes two distinct crossings 7 mm apart. Rear transmission drops from 41.85% with the one-hit control to 17.53% with re-entry. The unrounded product predicts 17.51%. The control merges all same-root passages at the nearest depth with maximum coverage.
* On the B01 white panel, silver first increases linear Y by 0.02698. The independent paired table gives 0.03898. The homogeneous approximation preserves the sign and underestimates the response. Reordering mixed beard columns gives positive mean ΔY in every view, with a minimum of +0.070.
* Across 13 views including the single-hit control, the tile walk matches 30,484,868 visible span contributions with zero omissions, extras, dense holes, nonfinite values or overflow walks. Six original-knot controls match another 13,968,960 contributions. The largest candidate count is 14.32 million at Silvan profile. Prioritize that view for device timing.
* There were zero rest intersections in 415,417 tested links. In crosswind, the last spans of 8 and 7 Silvan strands and 9 and 9 Heroine strands survive clipping in the two groups. The pale tips move 13.49 and 12.75 mm on average.
* The pale center is 0.00035 and 0.00024 brighter in display-linear Y than the average of the neighboring strips under front and reversed light. The right-minus-left step falls from +0.0725 and +0.0836 in the [first B06 replay](checks/initial.json) to −0.0038 and +0.0087. The three 16 px strips cover x 488–535 and y 130–193. Reversing each tangent changes the prelight by zero. The central bed has softer strand contrast.
* The worst absolute opacity error against full sorting is 2.3842 × 10⁻⁷. The highest per-view mean RGB L2 error on occupied pixels is 0.0110. A reversed-key pixel reaches 0.7821 in linear RGB. The four-slab approximation is most vulnerable to strongly different colors deep in a lock.

The direct unbinned walk uses the same footprint. Dense means at least eight positive span contributions. Contact checks intersect whole rest centerlines with the fine mesh, excluding the intentional follicle origin. Clearance samples span the first 10 mm at 0.5 mm increments and include short tips. Radii, cloth and moving contact remain untested. The loop crops display the actual fiber transmittance over white at 4×. RGB and transmission errors use an unlimited full sort of the same crossings.

## Reproduce

Run from the B06 directory. Only the first command is CPU-only. The last two are for the M4 orchestrator, with a visual review between capture and timing. The current shared host policy allows 50% GPU and disables exclusive jobs. Timing requires a permitted exclusive window.

```sh
bash cpu.sh verify.py
bash metal.sh capture
bash metal.sh timing
```

[metal.sh](metal.sh) captures the three styles, gallery, original-knot controls, additional comparison angles and two histories ending at 3 s. It checks lossless hashes and input stability. [score.py](score.py) checks the moving 60 Hz clock, adapter, load controls and query coverage. It takes rank 285 of 300 after 30 warmups, then the median of three clean blocks per shot. The 3.8 ms charge spans clear through resolve plus the entire rim and finish durations. It can double count overlapping queries, so the interval union is also recorded. Resolve targets 2.5 ms. The 12 ms dressed gate uses the latest end minus the earliest start. Reject contention. Review matching poses and native crops blind before promotion.

These commands illustrate one still and one moving block from the scripts. Yaw is in degrees. The value 100 selects the five-second front, profile, reversal and crosswind sequence.

```sh
export PATH="$HOME/.local/bin:$PATH"
root=$(cd ../../../.. && pwd)
scene="$PWD/b06_elba_coils.loft"
out=$(mktemp -d "$PWD/m4.XXXXXXXX")
"$root/tools/gpu_lock.sh" --gpu-share --cpu-cores 1 -- "$root/target/lab/loft" render "$scene" \
  --size 1024x1024 --variant det-only --time 0 --set yaw=0 --set wind=1 \
  --set key_flip=0 --set reentry_on=1 --out "$out/front.png"
"$root/tools/gpu_lock.sh" --zero-contention --cpu-cores 1 --timing-json "$out/gate.json" -- \
  "$root/target/lab/loft" profile "$scene" --variant det-only --size 1024x1024 \
  --set yaw=100 --set key_flip=0 --set wind=1 --set reentry_on=1 \
  --timestamps immediate --warmup 30 --frames 300 --json "$out/profile.json"
```

