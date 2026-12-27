# N01 · Synthetic motion without GNM

[Proof plate](n01_distilled_motion_proof.webp) · [Clock replay](motion.webp) · [Metrics](metrics_n01.json) · [Scene](n01_distilled_motion.loft) · [Guide layout](GUIDES.md)

**Select Rank-12 for the Metal trial.** Both students passed the sealed geometry and byte gates. Rank-12 costs 79,616 B less than the MLP. The MLP has the lowest worst-species p95 by 0.0046 mm. **No breakthrough claim.** Apple M4 inference <0.5 ms and moving portrait ≤10 ms remain open. No GPU commands ran.

| 3D p95 in mm | Interpolation | Rank-12 | Reduction | MLP | Reduction |
|---|---:|---:|---:|---:|---:|
| Human | 0.3881 | **0.1203** | 69.0% | 0.1240 | 68.0% |
| Silvan elf | 0.3846 | 0.0943 | 75.5% | **0.0934** | 75.7% |
| Tusked orc | 0.5018 | 0.1333 | 73.4% | **0.1287** | 74.3% |
| Bytes | 24,576 | 45,312 | | 124,928 | |

The [predeclared gate](PLAN.md) needs ≤0.25 mm and ≥25% improvement on **each** body plan. On T8 alone the worst p95s were 0.5041, 0.1359 and 0.1324 mm. The 13,410 loaded stations contributed 67,050 3D landmarks, five per station. All arms used the same mask. A station qualifies if any teacher landmark moves at least 0.05 mm from neutral. The heatmaps show signed center Δz on one pose. The p95s include transverse displacement, roll and width across the entire sealed set.

**What failed locally.** The lower lid was the largest remaining source of error. Its own p95 reached 0.344 mm for Rank-12 and 0.330 mm for the network, even with essentially exact closure. Peak individual errors were 0.826 and 0.803 mm. A pooled p95 does not guarantee every feature meets 0.25 mm.

All arms had maximum 3D blink separation ≤0.000002 mm across 96 closed station pairs per arm, minimum conservative tusk clearance 0.209999 mm, zero penetrations, zero lost or invented guide openings, and tendon attachment and neutral drift ≤0.000008 mm. These are post-projection checks. The stop also caps the interpolated front wall in the portrait. The air test compares paired guide gaps at a 0.1 mm threshold.

## Fit and evidence

- The [user split](splits.json) supersedes the dispatch validation split. 48 actors × 8 trajectories × 17 samples give 6,528 pairs. Fit on 4,284 rows from 01–14 and T1–6 only. Quarantine 2,040 cross-combinations. Both T7 and T8 combine asymmetric smile, squint, clench, counterturn, press and a blink. Open 204 rows from #15–16 × T7–8 once after [freezing the weights](frozen.sha256). The size-first selection rule was fixed before scoring.
- [Teacher](generate_pairs.py) solves a synthetic quasi-static spring network at 312 stations. Its energy combines actuator tethers, nonlinear along-strip and cross-strip tension and a depth–width coupling. Projected iterations constrain closures, teeth and fixed insertions. Largest final update was 1.31 × 10⁻⁷ mm. Actuation includes shortening beyond 2% take-up, unequal cheek banks, rotated mastoid distances and separate masseter recruitment. These are authored mechanics without clinical calibration. No GNM template, atlas, deltas or weights enter any stage.
- [Fit](fit.js) takes only the training export. Linear interpolates mean responses at neutral, half and full load, with signed endpoints for rotation. Rank-12 adds 12 factored bilinear products with fixed directions to a jointly fitted linear map. The 32 → 64 → 64 → 384 MLP uses fixed signed SiLU features and a ridge-fitted output layer. The shared Mac pauses local training. The closed-form fits ran in an isolated V8 computation, leaving local policy unchanged. The net was not optimized end to end. 31,232 f32 values including biases are 124,928 B or **122 KiB**.
- [CPU replay](verify.py) uses Naga's MSL translation of the live shader with Clang vector intrinsics. Across all 612 student poses, the largest projected component discrepancy against an independent NumPy decoder was 0.00000368. The plate uses teacher knots and frozen student outputs on the same 1024² carrier. Portrait-only refinements after scoring reused [saved outputs](held_views.npz).
- [WGSL](wgsl_check.json) and [offline Loft](loft_check.json) passed. Eight deterministic passes, five peak storage bindings including parameters, 0 B workgroup memory, no species tokens in WGSL. All three arms together use **194,816 B**, plus 4,800 shared rest bytes, 128 live parameter bytes and 33,563,392 transient table bytes. No per-identity pose cache.
- The carrier is a local smooth relief study using projected depth normals and screen-space visibility. The fold depth proxy and sampled gaps do not establish exact multi-interval overhang visibility, a production D05/M05/M07 join, blind preference or real-actor transfer. [Guide correspondence](GUIDES.md) records the interface differences. The earlier lanes supplied section and contact ideas and CPU replay conventions only.

## Reproduction

Run from the Loft root. The first two lines suffice with the supplied weights and data. The next three rebuild on a training-enabled machine with pnpm, Node, Naga, Clang, NumPy and Pillow.

```bash
D=out/campaign_12h_continuum_frontier/epoch_4/N01_distilled_motion
bash "$D/cpu.sh" verify.py --plate
bash "$D/cpu.sh" generate_pairs.py
bash "$D/cpu.sh" train.py
bash "$D/cpu.sh" verify.py
```

## Orchestrator only · Apple M4 Metal

```bash
D=out/campaign_12h_continuum_frontier/epoch_4/N01_distilled_motion
bash "$D/metal.sh"
```

[metal.sh](metal.sh) captures all nine arm/actor pairs at phase 0.625 and profiles each with phase −1, advancing at 60 Hz. Model 0/1/2 selects linear, basis or network. Species 0/1/2 selects the three table rows in order. Phase 0…1 scrubs T8, 1…2 scrubs T7, and clay 1 shows dry relief. The exact single-block command inside the sweep is

```bash
export WGPU_BACKEND=metal
S="$D/n01_distilled_motion.loft"
O=$(mktemp -d "$D/metal.XXXXXX")
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$O/p_2_1_1.host.json" -- \
  target/lab/loft profile "$S" --variant det-only --precision f32 --size 1024x1024 \
  --set species=2 --set model=1 --set phase=-1 --set yaw=-5 --set clay=0 \
  --timestamps immediate --warmup 30 --frames 300 --json "$O/p_2_1_1.json"
```

[Scoring](timing.py) rejects incomplete or contended captures. Take the frame envelope from earliest start through latest end for passes 1–5 and separately 1–8. Use sorted sample 285 of 300, median across three clean blocks, then the worst actor per arm. Never add percentiles.
