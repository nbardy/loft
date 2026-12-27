# F01 · Actor pass attribution on Apple M4 Metal

**Reject arm 3 for image quality. Device timing remains OPEN.** The biggest Troll regression comes from dropping fracture branches. Preserve the full site evaluation and use the frozen factorial to measure how much it is worth caching. The 45-frame M12.5 files describe the historical baseline. All new results below are offline.

[Attribution figure](f01_perf_attribution_proof.webp) · [Linear error maps](f01_linear_delta.webp) · [Metrics](metrics_f01.json) · [Ticks, source lines, buffers and model](attribution.json) · [Probe map](probes.json)

## Optical gate

All **26 scenes, 350 deterministic passes and 16 WGSL files** passed offline checks, with at most seven storage buffers per stage and zero shared memory. No GPU commands ran. All CPU comparisons preserved every winning triangle and part ID, including sky. The seven-buffer baseline and three frozen controls reproduce the original actor exactly.

| Linear NRMSE vs original, limit 0.100% | Elba | Cave Troll |
|---|---:|---:|
| 0, site frozen, visibility frozen, both frozen | 0.000000% | 0.000000% |
| 1 · compact | 0.124064% | 3.112066% |
| 2 · compact + two lobes | 0.130881% | 3.113703% |
| **3 · combined** | **0.137482%** | **17.490095%** |
| Two lobes alone | 0.041725% | 0.089035% |
| Eight-tap disk alone | 0.000000% | 2.030121% |
| Two-candidate relief alone | 0.041003% | 17.068839% |
| Disable fold gain | 0.062045% | 0.480319% |
| Disable wet film | 0.034958% | 6.191129% |

The Troll disk changes 123,797 of 570,390 wide-mask pixels in linear RGB. Within that mask the key visibility after wide blending has mean signed change −0.000691, MAE 0.007894, p95 absolute change 0.0625 and peak 0.346602. There are 37,751 absolute changes above 0.05. RGB NRMSE in that region is 2.238226%. The difference follows the neck and shoulder penumbra. Missing cracks extend across the face and torso. The single-factor errors are not additive.

The CPU replays the actual transport, subdivision, normal handling, Cholesky ports, depth rasters, groom binding and deep events, then evaluates the specialized WGSL expressions with a narrow C++ lowering. Max pose error versus the pose tables was 0.000092 mm on Elba and 0.000061 mm on Troll. The fixed-point compact table keeps 373 and 207 separate seam rows respectively. Deep's integer split and reconstruction had zero mismatched words.

Compare unexposed RGB = pigment × irradiance + specular by ‖candidate − reference‖₂ / ‖reference‖₂ over all opaque pixel centers. The bright shirt dilutes Elba's global error. Arm 3 on part zero alone is 1.588% Elba and 17.528% Troll. Quantizing the three plates to binary16 gives global errors of 0.137511% and 17.490118%. CPU replay excludes SSS spread, cornea, final fiber composite, display transform, Metal subpixel snapping, shader contraction and motion. The cache replay uses the same packing equations on CPU. GPU cache scheduling remains unverified.

[Elba AOVs](elba_aov.npz) and [Troll AOVs](troll_aov.npz) store a 1024² triangle map and row-major samples at nonzero IDs. They include linear RGB for the core arms and shadow/detail controls, part IDs, disk visibility and blended key. [Per-arm results](parity.json) include the individual MRT errors.

## What the timers can establish

| M12.5, ms | Actor column p50 / p95 | Actor query span p50 / p95 | Frame p50 / p95 | Load control |
|---|---:|---:|---:|---|
| Elba | 8.874 / 10.095 | 10.022 / 11.853 | 17.271 / 18.731 | clear flag, exclusivity unknown |
| Cave Troll | 21.766 / 24.882 | 21.573 / 24.417 | 23.533 / 26.647 | **contended, diagnostic only** |

Loft assigns each pass the nonnegative difference between consecutive end stamps. A query span includes overlap. Elba frame 58 gives actor **0.017875 ms** in the column, **11.853166 ms** between its own ticks and **9.648166 ms** assigned to prelight. All 45 Elba rows have unequal pass sums and elapsed spans. Median overcount is 1.966 ms. Compute frame time from the latest end minus earliest start. Rank changes by matched frame p95 deltas. Neither metric measures the marginal cost of PCF.

The 1.850 / 1.538 / 0.843 ms fill, deep and bind figures came from Lane 34's **M12** Elba control. M12.5 medians are 2.055 / 1.971 / 0.975 ms. The historical files have no size or override record. Never promote on these captures.

## What the shader actually executes

* **Priors, lines 740–781.** Three levels occupy 24 + 8 + 2 MiB. A base bilinear sample reads 96 B, a coarse one 128 B, and a fractional level reads 224 or 256 B. Neighboring fragments can reuse those rows. No cache-miss counter exists in these files. The compact experiment uses 43,580 × 48 B = 2,091,840 B (2.092 MB, 1.995 MiB), a 17.04× allocation reduction. It samples the middle mip offline, interpolates decoded moments, then evaluates the strain weights at the vertex. It loses spatial frequencies and continuous LOD. Negative skin part codes in the packed draw stream carry unique chart addresses, decoded back to part zero. Both geometry streams keep all positions and corner order.
* **Visibility, 1035–1106.** Three 3×3 comparisons run in the map interiors. The torso adds 32 Vogel comparisons on a tilted receiver plane only where the wide mask is positive and the body pitch ratio exceeds 1. Elba's ratio is 1 and Troll's is 3.2. The eight-tap arm preserves the 10.5 mm disk, per-tap plane, depth transition, border fade and independent narrow kernel. The disk itself is nonseparable.
* **Folds, 259–333 and 1600–1627.** The flat call returns before the harmonic loop. The gated folded call evaluates eight modes in the key frame. The result scales combined specular. Six lobes already use prefiltered GGX. Arm 2 evaluates key and rim independently and leaves four broad contributions unchanged. Its upper bound is 16 modes versus 8 in the real control. A 48-to-16 comparison would require a different baseline.
* **Cracks and pores, 374–400, 426–457, 826–842 and 1402–1504.** Each fracture searches nine cells and three branches, up to four searches across the neck blend and secondary bands. Elba skin disables it. Arm 3 evaluates one path in each of two cells, center and nearest edge, and uses the same two-candidate rule for both pit scans and the ecological pore search. It changes geometry-derived shading. The point of the separate controls is to measure the loss.
* **Lighting, 196–208 and 525–568.** Each IBL call addresses 48 vec4 records plus header reads. Wet film adds another call. A live cavity reads 21 symmetric triples from just 2,016 B of ports. The prior allocation alone cannot identify the dominant memory cost.

## Coverage-weighted roofline

| CPU frontmost samples at 1024² | Elba 0 → 3 | Troll 0 → 3 |
|---|---:|---:|
| Visible / part zero | 547,674 / 278,448 | 770,983 / 754,070 |
| Prior bytes → semantic vertex bytes | 43,166,688 → 11,481,984 | 95,796,768 → 10,559,520 |
| Extra torso taps | 0 → 0 | 18,252,480 → 4,563,120 |
| Fracture branches | 0 → 0 | 39,505,428 → 2,926,328 |
| Harmonic modes | 608,968 → 703,416 | 729,872 → 797,792 |
| Wet second lookups | 48,399 → 48,393 | 753,675 → 753,571 |
| Selected scalar float work, billions | 1.306 → 1.046 | 6.137 → 2.519 |
| Selected logical record traffic, GB | 0.844 → 0.812 | 2.044 → 1.823 |
| Model floor at 25% external traffic, ms | 2.110 → 2.030 | 5.109 → 4.556 |

Use **max(F/P, T/R, S/U, fB/W)** for selected float work, texels, special functions and external bytes. The plotted sensitivity assumes 2 TFLOP/s, 16 Gtexel/s, 50 billion special operations/s and 100 GB/s. These are illustrative rates. Vary the external fraction f because ports, neighbor reads and the lighting table have different reuse. Misses, transactions, occupancy, divergence, spills, interpolation, helper invocations and early-Z behavior require hardware measurements. The source ledger counts original WGSL tokens and expands selected loops. The compiler's 2,658 static ALU operations and two texture sites are not dynamic Metal instruction counts.

At the design rates even arm 3 requires f ≤ 24.69% on Troll before charging omitted work. At 25% it already fails 4.5 ms. The 32-tap disk alone would need an effective 1.52–1.83 Gtap/s to consume 10–12 ms, or roughly 55–66 external bytes per tap if bandwidth alone dominated. The capture supplies no such evidence. Test the frozen site first, then visibility and wet lighting. The 1,463,164 fracture searches and nearly universal wet pass are stronger reasons to investigate Troll's cost than the nominal 34 MiB allocation.

## Probe design

The original actor uses eight storage buffers. Every F01 draw uses the original FineRest bytes followed by the full Corners stream in one allocation. All accesses use the same logical indices. This is the common layout change needed to fit seven bindings. Compare to arm 0 within this suite. The original eight-binding reference is also replayed on CPU.

| Comparison | Elba | Troll |
|---|---|---|
| 0 · M12.5 equations | [actor_probe.loft](actor_probe.loft) | [troll_probe.loft](troll_probe.loft) |
| 1 · compact only | [compact](actor_probe_compact.loft) | [compact](troll_probe_compact.loft) |
| 2 · arm 1 + directional folds | [directional](actor_probe_directional.loft) | [directional](troll_probe_directional.loft) |
| 3 · arm 2 + disk and detail | [actor_probe_fast.loft](actor_probe_fast.loft) | [troll_probe_fast.loft](troll_probe_fast.loft) |

The suffixes `_shadow`, `_cracks`, `_two_lobe`, `_fold_off` and `_wet_off` change one factor relative to 0. `_site`, `_vis` and `_both` cross cached site and cached visibility, excluding first-frame generation. Site uses 64 B/pixel, visibility and IDs use 24 B/pixel. For live, site, visibility and both times A, B, C and D, assign site (A−B+C−D)/2 and visibility (A−C+B−D)/2. Their sum is A−D. Report A−B−C+D separately to show interaction.

Elba's `_bare` measures total groom removal including the change in incident light. The separate `_deeptex` probe tests the texture path. Each Deep texel contains four packed 16-bit depth and 16-bit optical-depth pairs. The probe writes two adjacent RGBA32F texels with exact numeric high and low halves. This costs 2 MiB versus the original 1 MiB. It compares depth before weighting four transmittances. A single RGBA16F texel would lose information, and filtering depths before a threshold changes occlusion. The texture experiment is deliberately isolated from arm 1.

## Budget to test

Apply the Hour 0 substitution to each elapsed row before taking nearest-rank p95. Replacing actor alone produces 21.551 ms on Elba because work moves into prelight. Replacing the pair with 4.50 + 0.35 gives **13.419791 ms**. A net 1.50 ms further reduction gives 11.919791 ms.

| Elba work | Observed p50 / p95 (ms) | Allocation (ms) | Live change to cost |
|---|---:|---:|---|
| Fill and rim | 2.055 / 2.873 | 1.25 | Cull caster triangles against the two side frusta before the doubled draw. Charge compaction. |
| Clear and bind | 0.975 / 1.141 | 0.74 | Merge mask updates by span slab, including overflow guards and clear. |
| Deep opacity | 1.971 / 2.364 | 1.03 | Share ordered candidate lists in 8×8 light tiles. Keep the three events and tail. |
| Prelight | 0.358 / 8.862 | 0.35 | Keep coupled timing with actor. |
| Resolve | 2.791 / 3.312 | 1.80 | Stage camera candidates once per tile, retaining cap tests, coverage and termination. |

These are required allocations. Groom totals 3.92 ms. For each row subtract a fraction η of the remaining gross tail saving from the Hour 0 span. Elba needs η ≥ 0.430. At 0.30 the p95 is 12.387 ms, at 0.50 it is **11.880 ms**, at 1.00 it is 10.582 ms. Restoring all overcount at η = 1 gives **12.618 ms**, a veto. The same substitution on the contended bare Troll gives 6.861 ms and carries no timing credit.

Within 4.50 ms reserve 0.60 for geometry and visible IDs, 0.85 for site detail, 0.50 for visibility, 1.60 for material, IBL and cavities, 0.45 for folds and wet film, 0.40 for validation and dirty rebuilds, and 0.10 for margin. A site bake storing two RGBA16F moment fields costs 16 MiB per 1024² level and 64 logical bytes per bilinear query. Gate it against the live rig under motion. Any stale ID, omitted rebuild or coverage loss vetoes promotion.

## Central profiling

Run at the repo root under an exclusive-enabled host policy. The current shared policy disables exclusive sessions. Keep that guard intact. The script acquires the GPU lock, alternates order, records file hashes and all timestamp pairs, discards contended sweeps, and scores three 300-frame blocks after 30 warmups each. Each scene starts in a fresh process at time zero. The full factorial run includes the four core arms.

```bash
F=out/campaign_12h_continuum_frontier/epoch_1/F01_actor_perf_attribution
bash "$F/profile_pairs.sh" --all
```

The four-arm run uses `bash "$F/profile_pairs.sh"`. Each sweep uses the following CLI form inside the exclusive lock, with `file`, `dest` and `key` read from the generated order.

```bash
target/lab/loft profile "$F/$file" --size 1024x1024 --warmup 30 --frames 300 \
  --time 0 --variant det-only --timestamps immediate --json "$dest/$key.json"
```

Read `captures/<run>/paired.json`. Savings are the median of paired block p95 differences, positive when faster. Each gate uses the median of three nearest-rank p95s. Keep the actor column, query span and elapsed frame distinct. Static cache draws happen on load, outside scored frames. Their replay costs and ID guards remain live. Reload after any pose, camera, light, material or size change. Magenta marks a stale primitive, including sky disocclusion. Frozen and effect-off rows are diagnostics only.

## Offline reproduction

```bash
F=out/campaign_12h_continuum_frontier/epoch_1/F01_actor_perf_attribution
bash "$F/cpu.sh" analyze_m12_5_actor.py
bash "$F/cpu.sh" verify_f01_parity.py
bash "$F/cpu.sh" publish.py
```

The wrapper holds the host light lock and runs the requested single-core agent-build and uv command with lane-local caches. The verifier regenerates the probes from Lane 35, runs `target/lab/loft wgsl-check --forbid-holes --json` and `target/lab/loft check SCENE --offline --json`, and builds an Apple Clang CPU replay of the shader subset. The original Lane 31 and Lane 35 table paths remain read-only dependencies.
