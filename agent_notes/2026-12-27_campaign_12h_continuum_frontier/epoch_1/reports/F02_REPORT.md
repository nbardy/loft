# F02 · Visible actor at 1024²

**CPU optical gate passed. Hold promotion.** The optimistic motion model gives **3.71 ms actor / 11.02 ms frame** on Elba and **6.17 / 9.56 ms** on Cave Troll. Troll misses the 4.50 ms actor allocation. Metal image and timing gates remain open. The cache preserves the full Troll fractures, 32-tap disk, single key-frame Hermite evaluation and wet film. The complete allocation grows by **200.63 MiB on Elba and 199.05 MiB on Troll**.

[Proof plate](f02_visible_actor_proof.webp) · [Machine-readable results](metrics_f02.json) · [Offline checks](checks/summary.json) · [Shader](f02_visible_actor.wgsl)

## What to run

| Reference | Static | Motion |
|---|---|---|
| Full optics, Elba | [visible_actor.loft](visible_actor.loft) | [visible_actor_motion.loft](visible_actor_motion.loft) |
| Full optics, Cave Troll | [visible_actor_troll.loft](visible_actor_troll.loft) | [visible_actor_troll_motion.loft](visible_actor_troll_motion.loft) |
| Frozen A02 Elba | [static](roster_elba_static_both.loft) | [moving](roster_elba_motion_both.loft) |
| Frozen A02 Cave Troll | [static](roster_troll_static_both.loft) | [moving](roster_troll_motion_both.loft) |

Both suites cross site reuse and lighting visibility reuse independently. The manifests [full](profile_arms.json) and [A02](roster_arms.json) map `live`, `site`, `visibility` and `both` to masks 0, 1, 2 and 3. Every arm resolves the current winners. Mask 0 rebuilds both fields for every winner. The numerical oracle is a separate monolithic fragment with the original 34 MiB atlas, integer deep map and complete reference caster geometry.

* The requested scenes combine F01’s complete optics with A01’s measured vertex gather. They use the matching A02 order-two white endpoint at shirt reflectance 0.82, 16 bytes per vertex including the direct key integral. Diffuse uses `Eobs` once with a correction for hair blocking on that key. [Transfer registration](transfer_metrics.json) checks the pose, corners, rest, lights and endpoint. A01’s reported 1.94 ms minimum and 2.77 ms median motivate moving transport out of the fragment. They provide no timing credit here.
* The second suite reproduces A02’s beauty equations at their defaults, including measured disc visibility, finite deep transition, filtered lower-lid film, pigment and oil treatment. The [frozen shader](frozen_a02_actor.inc) has SHA-256 prefix `13038eb8e259`. The [tables](frozen/exact_replay.sha256) preserve the original registered rig before A02 changed Elba’s key. All eleven source tables match the hashes from optical replay. Later A02 rebakes require a new comparison. A02 and the F01 disk path are distinct images. Each comparison uses its own uncached reference.
* The [rooted Troll](rooted_troll.loft) and [live control](rooted_troll_live.loft) add C01 to the intact fracture bank. The fixed C01 load maps 85,306 faces by their ordered rest vertices. The 89 rigid caps get zero opening. All 85,395 height probes matched C01. Gradient p95 absolute error was 6.80 × 10⁻⁷. [C01 measurements](cleft_metrics.json) include the index and dynamics cost.

## Cache contract

1. `vis_resolve` writes one-based triangle ID, two barycentrics, the 1× coverage bit and two barycentric gradients to two RGBA32F targets. Sky clears to zero. Hardware depth remains available to cornea, fibers and SSS. The two chart edges pull the Jacobian into texture and rest coordinates without taking a derivative across unrelated winners.
2. `site_moment_cache` launches 128 × 128 groups of 8 × 8 every frame. Subtracting the integer truck modulo 1024 permutes the addresses. Each lane owns a unique slot. A hit requires matching primitive, barycentrics, full Jacobian and input generation. The ordered primitive fixes all three rest-chart addresses, including seam sides. A sky sample retires its key. Dirty lanes in a mixed tile rebuild before shading. No hash, reprojection tolerance or previous-frame radiance enters the decision.
3. `shade_visible` reads seven f32 vectors per layered site. These retain substrate, cavity mixture, perturbed normal, roughness, tangent, fold variance and phase, reflectance, wet film and diffusion terms. Three 228-byte cavity operators evaluated for two recipes produce six 336-byte port responses. The BRDF evaluates the current view, key and wet mix. Eyes, mouth and cloth stay live. Lighting samples use the exact low/high 16-bit split into neighboring RGBA32F texels, test depth per event and weight transmittances afterwards. Elba carried 45,416 populated deep events. The bare Troll binds a two-texel sentinel.

The registered camera translates by up to 64 × 23 pixels. Gaze moves and the entire stage rolls by up to 0.115 rad with its lights. This is rigid motion with fixed relative transport. An independent facial deformation, light change or new groom requires a fresh transfer, caster list and input generation. The profile launcher checks registered hashes. Use 1024² only.

[Side culling](cull_metrics.json) retains 95,277 of 230,962 Elba triangles and 57,770 of 170,790 Troll triangles. Each possible receiver sample needs a guaranteed nearer blocker before rejection, with 1/16 px XY and 0.125 mm depth guards. Both half-atlas depth maps matched every word in the original, snapped and perturbed CPU rasters. Outside those uncertainty bounds, the list needs revalidation. The lists are baked per rig. The reduced draws run every frame.

## CPU evidence

**140 comparisons, 92,501,652 visible sample comparisons.** Maximum linear RGB NRMSE was **0.000000%** on Elba and Cave Troll, including A02 and rooted C01. The 0.100% limit held in all four cache combinations. The maximum per-attachment error, number of changed RGB pixels, stale IDs, depth differences, extra or lost coverage, phase-probe ID mismatches and split-word errors were all zero. The cold silhouettes contained 1,658 partially covered pixels on Elba and 1,257 on Troll under the extra four phases. All 34 Loft scenes and five shaders passed offline checks. Each of the 402 passes is deterministic, uses at most seven storage buffers per stage and has zero workgroup memory.

[Replay](verify_f02_visible.py) lowers both arithmetic paths separately to f32 C++ with contraction disabled. Two rasters in original primitive order use the F01 top-left rule. At opaque winners, `L = pigment × irradiance + specular` and `NRMSE = √(Σ‖L−Lref‖² / Σ‖Lref‖²)`. The comparison also checks part zero, all twelve MRT channels, half-rounded attachments, depth, ID, retired keys and deep words. Four extra offset rasters probe partial coverage separately from the scene’s single-sample centers. This measures the linear actor before diffusion, separate cornea, final fiber composition and display. Metal interpolation, derivative quads and raster snapping still need device comparison.

| Full, both caches | Visible | Dirty tiles | Site rebuilds | Lighting rebuilds | Fracture searches | 32-tap disks |
|---|---:|---:|---:|---:|---:|---:|
| Elba cold | 547,674 | 8,715 | 278,448 | 547,674 | 0 | 0 |
| Elba first truck | 546,674 | 972 | 17,228 | 21,415 | 0 | 0 |
| Elba roll | 549,394 | 8,745 | 278,461 | 549,394 | 0 | 0 |
| Troll cold | 770,983 | 12,168 | 754,070 | 770,983 | 1,463,164 | 570,390 |
| Troll first truck | 769,561 | 1,147 | 26,247 | 27,828 | 55,532 | 18,777 |
| Troll roll | 748,984 | 11,844 | 732,084 | 748,984 | 1,415,112 | 548,428 |

The optical sequence uses frame indices 0, 0, 1, 30, 75, 76, 76 and 76. The penultimate sample increments only the version, forcing a complete rebuild. Both identical repeats hit every valid key. The additional C01 sequence uses the first three probes. The archived NPZs contain lossless reference RGB at winning centers, IDs, cache state and absolute-error maps. The proof plate applies a display curve only to the preview.

## Memory

The 48-byte carrier uses two exact 24-byte optical records per UV key, with 43,580 allocated slots. Geometry remains in FineRest. This specializes the bridge layout to optical data. Compact-only F01 lost 0.124064% on Elba and 3.112066% on Troll. A mask and prefix count per 32 texels redirect exact duplicates to carrier or residual records. All other taps retain their full consumed fields before bilinear and LOD filtering. The escape directory is sparse, but exact residuals are dense. [Decoder validation](prior_metrics.json) recovered all 15 consumed fields of all 1,376,256 texels per subject.

| MiB per subject | Elba | Troll |
|---|---:|---:|
| Original atlas | 34.00 | 34.00 |
| Carrier | 1.99 | 1.99 |
| Directory and addresses | 1.23 | 1.27 |
| Residuals and padding | 21.08 | 20.91 |
| **Saved on priors** | **9.69** | **9.83** |
| Winner and footprint | 32.00 | 32.00 |
| Persistent material | 112.00 | 112.00 |
| Persistent keys and light | 64.00 | 64.00 |
| Extra deep storage | 1.00 | 16 B |
| Side indices and transfer | 1.33 | 0.89 |
| **Full net added** | **200.63** | **199.05** |
| **A02 net added** | **215.31** | **214.17** |

The ledger includes metadata and checks the byte delta against both complete scene declarations. Shared geometry, dynamic body, areas, normals, groom and plates cancel. A02 retains its transfer and adds one extra light plane. The rooted variant adds 6,598,896 bytes over the main Troll. Figures cover declared resources before driver padding, staging and swapchain. The gross 32.005 MiB prior reduction cannot be booked as net savings.

## Motion cost and decision

[Motion census](motion_census.py) rasterizes the exact 30 warmup timestamps `i/30` followed by the 300 measurement timestamps `i × f32(1/60)`, including the clock reset. It checks its cold start, first truck and consecutive roll counts against the optical replay. [Elba](motion_full_elba.json) rebuilt 34,510,400 of 83,537,057 layered sites and 67,989,902 of 163,854,223 lighting records. [Troll](motion_full_troll.json) rebuilt 92,320,921 of 222,752,904 sites and 94,470,586 of 227,825,746 lighting records. Both had 120 frames with no reuse and 16 with complete reuse. Large total savings coexist with full rebuilds at p95.

[The model](publish.py) uses F01’s illustrative rates. Per pass, take the maximum of selected scalar work at 2 TFLOP/s, bandwidth at 100 GB/s, filtering at 16 Gtap/s and special operations at 50 G/s. Sum the passes with no overlap credit. Stream all scratch, cache and attachment traffic. Vary the fraction of repeated lookups reaching external memory from 8% to 25%. Every refresh, retirement and hit check is charged. The 300-frame model uses actual rebuild counts with fracture, wet and disk frequencies scaled from the cold optical replay. The individual optical probes use their own measured predicates. The timing model excludes the optional C01 addition.

The other-pass allocations are 3.92 ms for Elba grooming, 1.25 ms for full-path side draws, 0.94 ms for rig, key and ports, and 1.20 ms for cornea, spread and finish. The groom allocation is the H01 goal. The shipped scenes retain their matched reference grooms. These estimates omit some straight-line work, scheduling, divergence, helper lanes and spills. They cannot establish device p95.

| Both caches, ms | Actor at 8% | Frame at 8% | Actor at 25% | Frame at 25% |
|---|---:|---:|---:|---:|
| Elba hot | 2.71 | 10.02 | 4.13 | 11.44 |
| Troll hot | 4.18 | 7.57 | 7.38 | 10.77 |
| Elba motion p95 | 3.71 | 11.02 | 5.80 | 13.11 |
| Troll motion p95 | **6.17** | 9.56 | 10.23 | 13.62 |
| A02 Elba motion p95 | 3.51 | 9.57 | 4.78 | 10.84 |
| A02 Troll motion p95 | **5.25** | 7.39 | 7.17 | 9.31 |

The full-roll frames place the live and cached paths at the same modeled motion p95. At 8% external lookup traffic, varying bandwidth alone would require about 82.5 GB/s for Elba and 185.5 GB/s for Troll to meet both limits at the assumed compute rates. These are required rates. The major opportunity is to avoid writing and rereading 112 bytes of site data for every layered sample during full refreshes. F01’s simplified detail and eight-tap disk remain excluded. Its fast arm changed Troll RGB by 17.49%.


## Orchestrator handoff

No GPU command ran in this lane. On an exclusive-enabled M4 Metal host, from the checkout root, run both matched sweeps. The shared host policy must allow exclusive timing.

```bash
D=out/campaign_12h_continuum_frontier/epoch_1/F02_visible_actor_sub4_5ms
bash "$D/profile_f02.sh"
bash "$D/profile_f02.sh" --roster
```

The launcher enters `tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$dir/gate.json" -- …` once for all four arms of a sweep. For example, these are the individual commands inside that exclusive lock, with `dir` pointing to a fresh capture folder. Let the launcher supply the unique destinations.

```bash
target/lab/loft profile "$D/visible_actor.loft" --size 1024x1024 --variant det-only \
  --warmup 30 --frames 300 --timestamps immediate --time 0 --json "$dir/elba_static.json"
target/lab/loft profile "$D/visible_actor_troll.loft" --size 1024x1024 --variant det-only \
  --warmup 30 --frames 300 --timestamps immediate --time 0 --json "$dir/troll_static.json"
target/lab/loft profile "$D/visible_actor_motion.loft" --size 1024x1024 --variant det-only \
  --warmup 30 --frames 300 --timestamps immediate --json "$dir/elba_motion.json"
target/lab/loft profile "$D/visible_actor_troll_motion.loft" --size 1024x1024 --variant det-only \
  --warmup 30 --frames 300 --timestamps immediate --json "$dir/troll_motion.json"
```

The motion commands omit `--time` to keep the 60 Hz clock live. [Scoring](score_f02.py) rejects a pinned motion stream, contended sweeps, load controls above 1.10 ms, incomplete stamps and changes to the registered files. The promotion statistic is the median of three block p95s, each the 285th sorted value after 30 warmups and 300 measurements. Sum the three actor columns per frame before ranking. Report their query span separately. Frame elapsed time is the latest end minus the earliest start. The whole groom budget is 4 ms. For live, site, visibility and both costs A, B, C, D, the paired site and visibility savings are (A−B+C−D)/2 and (A−C+B−D)/2. Read `captures/<run>/paired.json`. Device image parity still needs a separate matched capture.

## Reproduction without a GPU

All Python jobs use [cpu.sh](cpu.sh), which requests the host light slot, one CPU core and the specified uv dependencies. The generated scenes refer to the frozen A02 copy and existing read-only F01 and roster assets by relative path. Use the registered helpers in order from the repo root.

```bash
D=out/campaign_12h_continuum_frontier/epoch_1/F02_visible_actor_sub4_5ms
bash "$D/cpu.sh" generate_transfer.py --a02
bash "$D/cpu.sh" cull.py
bash "$D/cpu.sh" pack_priors.py
bash "$D/cpu.sh" pack_clefts.py
bash "$D/cpu.sh" verify_f02_visible.py
bash "$D/cpu.sh" motion_census.py
bash "$D/cpu.sh" publish.py
```

The verifier regenerates both suites and saves one check per file under [checks](checks). To repeat just the Loft checks, run the following from the repo root.

```bash
target/lab/loft wgsl-check --forbid-holes --json "$D"/*.wgsl
for scene in "$D"/*.loft; do
  target/lab/loft check "$scene" --offline --json || break
done
```
