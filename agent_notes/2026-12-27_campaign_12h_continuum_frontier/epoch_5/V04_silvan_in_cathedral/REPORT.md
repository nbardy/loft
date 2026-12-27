# V04 · Silvan in the Root Cathedral

[Comparison plate](v04_silvan_in_cathedral_proof.webp) · [Scene](v04_silvan_in_cathedral.loft) · [Shader](crossing.wgsl) · [Metrics](metrics_v04.json)

**CPU replay passed all 10 checks.** No GPU command ran. The 12 ms Metal p95 and 8–8.5 visual targets remain unverified. The plate pairs V04 CPU frames with the supplied portrait and archived V03 and W03 Metal images. Replay uses the scheduled WGSL arithmetic, f32 perspective rasterization and half-float color attachments. Hardware edge snapping and live motion still need inspection.

## What to inspect

| View at phase 0.5 and sun angle 0° | Evidence at 1536 × 1024 |
|---|---|
| [0 · Three-quarter](proof/hero.webp) | Foliage was the nearest solar blocker at 7,009 cheek and 57,317 tunic pixels. Another 4,021 and 48,554 had open paths. Counts use the central shadow sample before filtering. |
| [1 · Nave](proof/wide.webp) | 10,003 direct figure pixels. After ripple displacement, 12,088 water samples saw the figure and 180,638 saw roots. |
| [2 · 65° profile](proof/profile.webp) | 1,608 pixels exceeded 20% lash coverage and 133 saw the tear surface. Mean transmitted red over the upper ear fell from 0.126 to 0.046 at [−14°](proof/rake.webp) in linear shader units. |
| [Clay](proof/clay.webp) · [Three-quarter clay](proof/front_clay.webp) | Zero visible fiber pixels. Across the dressed portrait geometry, 34,126 swept links and 16,174 undercoat triangles had zero detected ear contacts. |

V03 supplied the indexed head, optical tables and strand guides. The refit added 4.85 mm mean lateral support in the sampled cheek region while moving the nose crest at most 0.012 mm. Jaw RMS fell from 4.20 to 3.42 px on the original 29° orthographic registration. This measures the fitted contour only. The eyelids and 288 lashes move together. The nape continues onto the neck. A fine upper ear contour remains visible in clay, and the long copper locks still read as ribbons in profile.

The scout replaces W03’s fawn. The **world** remains mesh-free with 4,360 analytical records, including 1,894 cutout sprays, a 7 + 5 fork over cambium and eight curling flakes. The figure uses indexed surfaces and ribbons. A single depth test resolves each camera ray against them. The wide view repeats that test across the stream plane for 384 rows before distortion and Fresnel reflection. Both close views trace a defocused 576 × 384 environment behind the full-resolution subject. One 768² solar atlas merges both casters and drives shading, ear transmission and shaft integration.

[WGSL](wgsl.json) and [offline](offline.json) checks passed. All 15 passes report `det: true`, with four storage buffers per stage at peak, five including live parameters, 0 B shared memory, zero species tokens and a dedicated `rgba16f` Fiber target. The hero repeated byte-for-byte in linear RGB. No strand list overflowed. One wide tile took the full intersection path.

## Reproduce from the checkout root

```bash
V=out/campaign_12h_continuum_frontier/epoch_5/V04_silvan_in_cathedral
target/lab/loft wgsl-check --forbid-holes --json "$V/crossing.wgsl"
target/lab/loft check --offline --json "$V/v04_silvan_in_cathedral.loft"
bash "$V/cpu.sh" verify.py
```

The supplied tables are ready to use. To regenerate them, run `bash "$V/cpu.sh" scout.py` and `bash "$V/cpu.sh" vault.py` before verification. The verifier assembles the runtime files from local fragments. The CPU tools use the checkout’s F01 translator and cached uv environment.

## Apple M4 Metal · orchestrator only

```bash
V=out/campaign_12h_continuum_frontier/epoch_5/V04_silvan_in_cathedral
bash "$V/metal.sh" capture
bash "$V/metal.sh" profile
```

[metal.sh](metal.sh) creates separate evidence directories. Capture requires identical repeat PNGs before producing a Metal plate. Profile requires an exclusive window, which the current shared policy disables. Each camera gets three interleaved blocks of 30 warmups and 300 moving frames in det-only f32. The script rejects contention and incomplete timestamps. Each block must meet **p95 ≤ 12 ms** using rank 285 of 300 sorted GPU spans, first start to last end.
