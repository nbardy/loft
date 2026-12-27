# W03 · Root Cathedral

[Proof plate](w03_root_cathedral_proof.webp) · [Hero](cpu_hero.webp) · [Scene](w03_root_cathedral.loft) · [Shader](w03_root_cathedral.wgsl) · [Measurements](metrics_w03.json) · [Fork anchors](fork_anchor.json)

**Apple M4 Metal p95 remains unmeasured.** The plate uses CPU execution of the Naga translation of the actual shader at 1536 × 1024. No GPU commands ran. The only display primitive is the fullscreen triangle.

## CPU results

The three runtime files total **198,378 bytes (193.7 KiB)** for 4,529 fixed and 84 moving solids. [WGSL](wgsl.json) passed with holes forbidden. [Offline validation](offline.json) found six deterministic passes, zero diagnostics, 0 B shared memory and 44.94 MiB of tables. Peak storage bindings including live parameters came to four. The source vocabulary check found zero species tokens.

| Test | Observed |
|---|---|
| Visibility | Across ten captures, 15,078 sampled rays agreed with exhaustive traversal to 0.025 mm in ray depth using the same f32 intersections. The hero averaged 15.03 list entries per tile. One tile overflowed and took the exhaustive path. |
| Crossing | The hero had 18,263 calf pixels and 22,188 water pixels sampling its reflection. Linear RGB and material IDs repeated byte for byte. At 1,201 poses, two or three feet were planted with less than 0.001 mm drift. |
| Camera | The nearest enclosing box stayed at least 29.4 cm from the lens at 242 sampled forward and reverse positions with phase 0.5. |
| Fork | With ridges removed, 1,038 of 1,152 rays reached the cambium and none saw sky. All 32 probes on the largest curl found a lifted wall, 1.23–8.02 mm of air and solid backing. |

To identify shadow receivers, follow each blocked sun ray again with only the blocking class removed. At mid-crossing, 1,344 calf-blocked rays reached the bed and 743 reached roots or moss. Above-water root or moss hits changed from 606 to 641 to 0 across the three poses. On the fork, 1,353 curl-blocked rays reached cambium (138), ridges (1,183) or moss (32). These counts use the sun maps with transmission ≥0.10. The macro shows some stair steps at hard shadow edges.

## Shot list

| Frame | clay | phase | truck | view | seconds |
|---|---:|---:|---:|---:|---:|
| [Lens 25 cm above water](cpu_hero.webp) | 0 | .5 | 0 | 0 | 0 |
| [Approach](cpu_early.webp) and [exit](cpu_late.webp) | 0 | .17 / .81 | 0 | 0 | 0 |
| [Halfway](cpu_midway.webp) and [under the arch](cpu_slide.webp) | 0 | .5 | .5 / 1 | 0 | 0 |
| [Reverse](cpu_reverse.webp) | 0 | .5 | 0 | 1 | 0 |
| [Fork](cpu_macro.webp) and [clay](cpu_clay.webp) | 0 / 1 | .5 | 0 | 2 | 0 |
| [Same clay under a higher sun](cpu_rake.webp) | 1 | 0 | 0 | 2 | 2.25 |

The four live parameters are alphabetical. The clock adds one crossing per 4.5 seconds to `phase`, with a reset between crossings. Set time to zero to scrub the full closed interval. To retain exactly four parameters, `sun_tilt()` uses the clock. Its vertical component before normalization is 0.82 + 0.156 sin(0.731 t). The two clay captures hold the pose and lens fixed. The plate crops the same 1128 × 752 native pixels from beauty and clay.

## Geometry and light

D03 supplies the tapered ball sweeps. The WGSL starts with the M07 section module and calls its sweep and support-normal routines in metres. W03 uses its own tile ordering and closed annular sectors for the curls. Twelve raised strips follow the outer support of a fork. Seven travel up one branch and five up the other. The cracks open between solid ridges over continuous cambium. Four scales retain their embedded ends. The largest bends through 2.18 radians at 22 mm radius with 2.4 mm wall thickness and a bevel-cut end.

The spotted calf uses 84 live solids, three strides and a planted portion of 63% per foot. K01 supplies the mirrored-camera and footfall approach. The 75 mm stream uses a planar interface with analytic slope perturbation, a refracted bed and a 480-row reflection. W02 supplies the bounded shaft integration approach. The eye, mirror and two sun maps use the same posed geometry. The canopy transmission varies across parallel sun rays. Each ray stops at its first solid. Forty samples per half-resolution air ray are reconstructed by depth, with fresh integration at unmatched edges.

## Reproduction

From the checkout root, the CPU script holds a one-core light slot and places scratch files in this lane. It regenerates the packed scene, validates both sources, compares sampled rays against exhaustive traversal and writes the frames and metrics.

```sh
W=out/campaign_12h_continuum_frontier/epoch_4/W03_root_cathedral
bash "$W/cpu.sh" proof.py
target/lab/loft wgsl-check --forbid-holes --json "$W/w03_root_cathedral.wgsl"
target/lab/loft check --offline --json "$W/w03_root_cathedral.loft"
```

## Orchestrator only · Apple M4 Metal

[metal.sh](metal.sh) captures the shots, compares lossless hero repeats and runs three moving timing blocks per camera. Use `bash "$W/metal.sh" capture` and `bash "$W/metal.sh" timing` from the root. The individual hero commands are below.

```sh
export WGPU_BACKEND=metal PATH="$HOME/.local/bin:$PATH"
W=out/campaign_12h_continuum_frontier/epoch_4/W03_root_cathedral
mkdir -p "$W/metal"
tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$W/w03_root_cathedral.loft" \
  --size 1536x1024 --precision f32 --variant det-only --time 0 \
  --live clay=0 --live phase=.5 --live truck=0 --live view=0 --out "$W/metal/hero.png"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$W/metal/hero.1.gate.json" -- \
  target/lab/loft profile "$W/w03_root_cathedral.loft" --size 1536x1024 --precision f32 \
  --variant det-only --set clay=0 --set phase=.5 --set truck=0 --set view=0 \
  --timestamps immediate --warmup 30 --frames 300 --json "$W/metal/hero.1.json"
```

Require advancing frame times, Apple M4 Metal, 12 positive timestamps per frame and no contention. Use the 285th sorted first-start to last-end span of 300. Compare the worst of four camera medians over three clean blocks to 12 ms. Inspect the waterline, shadow motion, fine-scale stair steps and repeated playback on device before promotion.
