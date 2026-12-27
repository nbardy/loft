# F03 · Rest-space moments under continuous roll

**CPU optical and declared-memory gates pass at 1024². Hold promotion for M4 Metal.** The 4.50 ms actor target and device image agreement remain open. The lane ran offline checks and a CPU replay only. Loft's current target formats also leave one literal requirement open. The winner carries one 32-bit triangle ID in a two-channel attachment.

[Proof plate](f03_rest_space_proof.webp) · [Results and per-frame counters](metrics_f03.json) · [Production shader](f03_rest_space.wgsl) · [Forward control](f03_uncached.wgsl) · [Verifier](verify_f03_rest.py)

| CPU replay | Elba | Cave Troll |
|---|---:|---:|
| Matched 1024² comparisons | 14 | 14 |
| Visible samples | 7,405,796 | 10,466,818 |
| Cold linear NRMSE | 0.00006005% | 0.00061495% |
| Isolated roll with translation | 0.00006413% | 0.00063141% |
| Isolated jaw motion | 0.00006126% | 0.00063527% |
| **Worst sampled linear NRMSE** | **0.00007091%** at 147 | **0.00076273%** at 224 |
| Worst after rounding three MRTs to half | 0.00053269% | 0.00177134% |
| Worst skin-only linear NRMSE | 0.00086866% | 0.00076628% |
| Stale IDs / changed depths / extra or lost samples | 0 / 0 / 0 | 0 / 0 / 0 |
| Roll invalidations | 0 | 0 |
| Added scene memory | 16.923569 MiB | 26.912979 MiB |
| M4 actor p95, static and moving | Unmeasured | Unmeasured |

## Scene pairs

| Actor | Seated | Continuous roll, translation, jaw, light and gaze | Uncached forward control |
|---|---|---|---|
| Elba | [static](f03_elba_static.loft) | [motion](f03_elba_motion.loft) | [uncached](f03_elba_uncached.loft) |
| Cave Troll | [static](f03_troll_static.loft) | [motion](f03_troll_motion.loft) | [uncached](f03_troll_uncached.loft) |

At time zero the moving control also supplies the seated comparison. All four cached scenes use the same [WGSL](f03_rest_space.wgsl). The forward controls shade rasterized fragments directly with native interpolants, `dpdx` and `dpdy`, decode the original 35,651,584-byte atlas, and evaluate the original procedural fracture search. No control reads `Rest`. Both sides share the same A02 inputs, updated eye treatment, motion, light equations and C02 cuts. This measures the cost in image fidelity of the cache and the reconstruction relative to the matched forward path. Changes in lid art direction, added fractures or moving-light approximation are outside that error metric.

## Where the work goes

1. **Current visibility.** `vis_id` writes `vertex_index / 3 + 1` and hardware depth. Zero denotes sky. The marker carries no gradients, coordinates, lighting or previous-frame validity. `shade_visible` gathers three current corners. For these orthographic projections every clip w is one. In centered pixel coordinates, let E have columns (b − a, c − a). The two weights are E⁻¹(x − a), and E⁻¹ is their derivative. Applying the same weights and derivatives to current, seated, rest and UV edges gives the footprint without crossing a silhouette or chart seam. The direct control is independent of these reconstructed weights.
2. **Persistent data.** `rest_moment_cache` runs on load with 5,120 groups of 64. It reads the immutable rig, transfer and atlas. The schedule supplies no camera, frame, depth or time input to this pass. Only this pass writes the static table. In each rig the ordered seam corners select a registered atlas address, with level and child index supplying scale. Reverse-facing and degenerate UV cases use the original tap decoder. A new recipe, transfer, chart layout or atlas requires reloading the scene. The load lifetime supplies the generation. There is no in-place edit protocol. Across the replay 94.20% of Elba prior taps and 99.98% of Troll prior taps used the cache.
3. **Current shading.** `shade_visible` filters raw μ and Q across adjacent texels and LODs before subtracting μμᵀ. Let R₀ and R be the upper triangular QR factors of the seated and current tangent derivatives. A common UV determinant cancels. The covector map is A = (R R₀⁻¹)⁻ᵀ. The shader applies A to the mean, contracts the full symmetric covariance to tr(A (Q − μμᵀ) Aᵀ), including the shear cross term, then folds unresolved pore energy into roughness once at squared gain. The separate fold and biological slope losses retain their own terms. At the registered pose A is identity. In the isolated jaw probe 80,277 Elba and 186,382 Troll winners moved, with peak |A − I| of 0.572 and 0.436 respectively.

Each 48-byte record uses three four-word rows. The first stores μ and its local trait derivative. The second stores Qxx, Qxy, Qyy and a signed pair for the linear and quadratic trace coefficients. The last stores either four packed 1024² child slopes or the 256² optical fields. Native point samples have Q = μμᵀ. A02 supplies only tr(Q) for the coarse taps. F03 assigns the unresolved trace equally to the two axes at each such tap, retaining signed quantization residuals until filtering. Variation between tap means contributes directionally. Anisotropy within an individual coarse tap is unobserved. Both arms use this same completion. The authored LOD clamps at 2, so the 512² and 256² records plus the embedded native samples cover the entire source chain.

### Live light, eyes and fractures

[Build and registration](build.py) compares the A02 solve hashes and the concatenated rig payload before generating scenes. Elba uses `tables/09/Transfer.bin` (SHA-256 prefix `b8d59062e60f1125`), Troll uses `tables/04/Transfer.bin` (`7ebe562759e5038d`). The endpoint is A02 order two, shirt reflectance 0.82. The load pass evaluates the invariant vertex return and the two seated disc terms once per vertex. This removes three transfer polynomial evaluations and six disc evaluations per visible pixel. Each new frame still draws the key depth, moves the key direction, adjusts the disc integral using current normal and four weighted depth comparisons, and applies current deep transmittance. Secondary bounce, rim and corneal probe data remain registered to A02. The moving-light model approximates a new pose and omits a full indirect rebake.

At time t in seconds the image rolls by 0.29t + 0.081 sin(2.46t) radians and translates by (42 sin(1.8t), 19 sin(2.7t)) pixels. Roll speed stays above 0.0907 rad/s. A spatially weighted jaw rotates by up to 0.052(1 − cos(4.7t)) radians, with attached normals, lip points and groom roots following the surface. Key yaw is 0.11 sin(1.71t). Wet film, lid margins, cornea, gaze and specular response stay live. [Groom v5](f03_groom.wgsl) uses the same current projection.

The Troll corner stream preserves A02 geometry and appends C02's ordered face map, opening endpoints and capsule graph. 85,306 of 85,395 faces match, covering all 73,330 skin faces with bitwise registered rest positions. The other 89 are non-skin caps. The graph retains 579,282 references and up to 255 in one page. The 4,719,664-byte graph and its maps add 6,783,264 bytes to **both** arms. The C02 contribution is optical relief on this mesh. Opening follows the turn-to-roar stress endpoints. Capsule selection is independent of wear, so the cached path evaluates the three wear samples, separated by 0.04 mm, only after finding a supported capsule.

For A02's procedural faults, a 184² table stores origins, finite extents and directions for both grain settings. Each query still evaluates all 27 branches, including secondary and torso searches where enabled. Out-of-range cells and other grain values run the full procedural path. Cold Troll executes 1,463,165 searches, 18,641,060 C02 capsule tests, 283,358 supported clefts and 753,796 wet evaluations. These live costs are the main remaining risk to 4.50 ms. Eliminating roll rebuilds alone gives no timing guarantee.

## Byte ledger

| 1024² allocation in bytes | Elba | Cave Troll |
|---|---:|---:|
| Original forward scene including shared resources | 155,792,508 | 94,068,880 |
| (512² + 256²) × 48 | 15,728,640 | 15,728,640 |
| A02 seated coefficients, 32 B per vertex | 2,016,992 | 1,394,560 |
| Procedural branch constants, 184² × 80 | 0 | 2,708,480 |
| Additional visibility attachment | 0 | 8,388,608 |
| Extra draw arguments | 16 | 16 |
| Cached scene | 173,538,156 | 122,289,184 |
| **Total incremental** | **17,745,648** | **28,220,304** |
| Remaining under 29,360,128 | 11,614,480 | 1,139,824 |

**ID format exception.** Loft's [target parser](../../../../crates/loft-check/src/check.rs#L71) and [runner](../../../../crates/loft-runner/src/storage.rs#L112) expose `rg32uint` as the narrowest unsigned attachment. A literal `r32uint` target would fail offline compilation. The shader stores a 4,194,304-byte ID payload in R and zeros G. The physical attachment is 8,388,608 bytes. For Elba the later fiber resolve overwrites both words with four nonnegative half channels, reusing the existing fiber allocation. For Troll the ledger charges both channels in full. Counting even the unused G channel as scratch, the conservative auxiliary totals are 6,211,312 and 8,297,360 bytes, below 8,388,608. Hardware actor and key depths already exist in both controls.

The verifier sums every declared table and attachment plus 16 bytes per explicit vertex draw. It checks all backing file lengths, equal static and motion declarations and every per-resource difference. See `offline.memory` in [metrics](metrics_f03.json). These are declared bytes before driver alignment, staging and common presentation resources. CPU replay storage, readback-only scenes and proof assets do not enter the production allocations.

## Optical evidence

[verify_f03_rest.py](verify_f03_rest.py) lowers the two WGSL paths separately through F01's fixed-subset translator and builds a one-core f32 C++ replay with contraction disabled. [run.hpp](run.hpp) uses two independent draws in source order and the same top-left depth rule. Only the forward draw saves the rasterizer's double edge equations for its interpolation. The cached draw receives an integer ID at each winning center. Every probe compares ID, depth, missing and extra coverage over the entire image and checks all persistent records byte-for-byte against the cold copy. The isolated jaw uses a fixed camera. The isolated roll and truck use the registered pose. A return to zero checks repeatability after disocclusion.

The normal motion probes are frames 0, 1, 2, 3, 30, 40, 75, 76, 147, 224 and 299 at 60 Hz. Separate CPU clock masks produce the camera-only probe at 75 and jaw-only probe at 40, then the run repeats frame zero. These are sampled comparisons, with no claim for every intermediate Metal frame.

As a regression check, both cold f32 beauty images and all 28 f32 error maps retained their SHA-256 digests after moving seated light calculations to load time, narrowing the branch lattice and postponing wear evaluation until contact. The narrower lattice sent 4,363 of 1,463,165 cold Troll searches through the direct procedural path.

At each winner the linear actor signal is L = pigment × irradiance + specular before diffusion, fiber and display. The score in percent is 100 √(Σ ‖L − Lref‖² / Σ ‖Lref‖²). Each frame has its own denominator. The 0.100% threshold applies to the largest frame score. The secondary half-rounded score includes the quantization of each attachment separately. Metal interpolation, quad derivatives, raster snapping and device math still need direct measurement.

The proof takes its orange panels from the archived F02 full-roll cache maps. Teal shows the F03 UV records read during this run and confirmed unchanged. The two maps have different coordinate systems. Color in the error panels encodes the maximum linear RGB error norm per 4 × 4 block on each worst sampled frame. [Elba](elba_evidence.npz) and [Troll](troll_evidence.npz) retain the lossless display bytes, cold IDs, per-record visits and worst-frame error norm.

### Elba eyes

The projected upper and lower margins attenuate diffuse return smoothly. Scleral albedo is scaled by 0.63 outside the iris. The upper lid attenuates reflected environment light near the edge. Gaze, A02 tear film, corneal cap and source highlights stay live. Both controls and candidates use these equations. The light transfer is the latest A02 endpoint. The added penumbra and scleral adjustment intentionally change the registered beauty.

| Source | Left box | Right box | Pooled Y ≤ 12 | Y p90 |
|---|---:|---:|---:|---:|
| F02 archived Metal WebP | 38.125% | 50.875% | 44.500% | 85.94 |
| A02 archived Metal WebP | 3.625% | 7.156% | 5.391% | 145.76 |
| F03 CPU, before WebP encoding | 5.219% | 10.656% | **7.938%** | 123.36 |

The audit did not publish the exact crop coordinates. For reproducibility this lane fixes half-open boxes [390,394,490,426) and [578,394,678,426) at 1024², left to right in image order. Y = 0.2126R + 0.7152G + 0.0722B on display sRGB8 after SSS and fiber composition. F03 has 508 dark samples of 6,400. The target is 5–15%. Archived WebP values give context across two different sources and encodings. The device check uses lossless PNGs and identical boxes.

## Reproduction

Use the Loft root. [cpu.sh](cpu.sh) wraps the Python steps with the host light-slot lock and `~/.local/bin/agent-build --light --cpu-cores 1 -- uv run --no-project --with numpy --with scipy --with pillow python`. Its temporary directory, module cache and generated files are lane-local. It expects the existing offline Python environment. The full verifier regenerates the scenes, checks sources and file sizes, runs both offline checks, compiles the replay, measures all probes and writes the plate and metrics.

```sh
D=out/campaign_12h_continuum_frontier/epoch_2/F03_rest_space_moments
bash "$D/cpu.sh" verify_f03_rest.py
```

For an offline-only syntax and schedule check use the following commands.

```sh
target/lab/loft wgsl-check --forbid-holes --json "$D"/*.wgsl "$D"/diagnostics/*.wgsl
for scene in "$D"/*.loft "$D"/diagnostics/*.loft
do
  target/lab/loft check "$scene" --offline --json || exit 1
done
```

The [check logs](checks/) cover all six production and six readback scenes. The 47 production passes report `det: true`, zero workgroup bytes and at most seven storage buffers per stage. The source audit finds zero species tokens outside quoted filenames and no double-slash comments. The diagnostics also meet the pass limits.

## M4 Metal handoff

**Orchestrator only.** No GPU command below was executed in this lane. Use a host permitting an exclusive GPU slot and zero-contention profiling, with no enclosing build holder. [metal.sh](metal.sh) creates a fresh lane-local run folder per command, records source digests, verifies them after capture and runs [score_metal.py](score_metal.py) through the CPU wrapper. Each batch writes `captures/<mode>.<suffix>/score.json`. The offline metrics retain an open device gate.

```sh
D=out/campaign_12h_continuum_frontier/epoch_2/F03_rest_space_moments
bash "$D/metal.sh" capture
bash "$D/metal.sh" linear
bash "$D/metal.sh" cold
bash "$D/metal.sh" timing
```

The capture batch produces 22 lossless beauty PNGs at time zero and moving frames 0, 1, 30, 75 and 147. The linear batch produces a calibration ramp and five byte planes per capture. The [readback scenes](diagnostics/) append probes to the beauty shaders and evaluate the same actor expressions into RGBA32F. [probe.wgsl](probe.wgsl) exports four byte slices of f32 RGB plus one 24-bit primitive ID through inverse sRGB. The scorer rejects an inexact ramp, invalid samples, unrecognized IDs or shader drift. Check the reconstructed linear score, extra and lost pixels and every ID against the forward control. Display differences are scored separately. Those individual renders start cold. Continuous residency is checked by the CPU byte comparisons and the absence of repeated loads in the warm profile schedule. The linear capture samples a subset of the CPU times and does not exercise the additional CPU-only clock masks.

These are exact single-run examples for the orchestrator. The batch script above adds the matched controls, repetitions, contention checks and scoring.

```sh
export PATH="$HOME/.local/bin:$PATH"
D=out/campaign_12h_continuum_frontier/epoch_2/F03_rest_space_moments
mkdir -p "$D/captures"
RUN=$(mktemp -d "$D/captures/manual.XXXXXX")
tools/gpu_lock.sh --cpu-cores 1 -- \
  target/lab/loft render "$D/f03_elba_static.loft" --size 1024x1024 \
  --variant det-only --time 0 --out "$RUN/elba.png"
tools/gpu_lock.sh --cpu-cores 1 -- \
  target/lab/loft render "$D/f03_troll_motion.loft" --size 1024x1024 \
  --variant det-only --time 1.25 --out "$RUN/troll-75.png"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$RUN/cold-gate.json" -- \
  target/lab/loft profile "$D/f03_troll_motion.loft" --size 1024x1024 \
  --variant det-only --timestamps immediate --warmup 0 --frames 1 --loads 1 \
  --json "$RUN/cold.json"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$RUN/static-gate.json" -- \
  target/lab/loft profile "$D/f03_elba_static.loft" --size 1024x1024 \
  --variant det-only --timestamps immediate --time 0 --warmup 30 --frames 300 \
  --json "$RUN/static.json"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$RUN/motion-gate.json" -- \
  target/lab/loft profile "$D/f03_troll_motion.loft" --size 1024x1024 \
  --variant det-only --timestamps immediate --warmup 30 --frames 300 \
  --json "$RUN/motion.json"
```

Use Apple M4 (Metal), half precision, `det-only`, and 1024². The motion and forward profiles omit `--time` to preserve the 60 Hz clock. Reject overlapping processes, contended traces, missing queries or before/after load-control medians above 1.10 ms. For each clean frame sum the reported actor increments for `vis_id`, `rest_moment_cache` when executed, and `shade_visible`. The forward comparison uses `actor`. Key depth, ports, groom and finish are separate, and the script also reports actor query span and elapsed whole frame. Record the first frame and device load independently. For each production arm, take the 285th sorted actor sum in each 300-frame block after 30 warmups, then the median over three clean blocks. Require ≤4.50 ms for **both** static and moving portraits, ≤0.100% worst linear device error, unchanged visibility and the eye gate before promotion. A first-frame budget miss must also be reported explicitly.

