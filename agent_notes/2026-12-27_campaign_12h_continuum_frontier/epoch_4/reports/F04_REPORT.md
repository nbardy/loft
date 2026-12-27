# F04 · The torn edge

[Proof plate](f04_continuous_zoom_proof.webp) · [Scene](f04_continuous_zoom.loft) · [Shader](f04_continuous_zoom.wgsl) · [Measurements](metrics_f04.json)

**Hold for Apple M4 Metal.** The target is a full moving p95 of 12 ms at 1536 × 1024. No GPU commands ran in this lane. W03’s device profile is marked contended.

## CPU findings

| Test | Observed |
|---|---|
| Lock | 1,025 monotonically shrinking fields hit one guide row. Two off-axis probes against a double-precision projection differed by at most 0.00030 px. All 32 probes found 1.23–8.02 mm of air above backing. |
| Playback | Over 301 clock samples including both endpoints the maximum relative field error was 0.00020%. |
| Slope covariance | Maximum absolute error 2.53 × 10⁻⁹ or less across 19 sampled widths, including the cross term. |
| Fixed patch | Mean specular changed 0.0964% at 4×, below the 1.5% gate. Linear luminance changed 0.368%. Largest adjacent octave changes were 0.098% and 0.205% respectively. |
| Temporal error | Against 48 × 48 point samples per pixel over five phases, filtering reduced specular RMS error in frame differences by 82.6% and luminance error by 75.8%. |
| Static checks | [WGSL](wgsl.json) passed with holes forbidden. [Offline](offline.json) reported six deterministic passes, no diagnostics, 0 B shared memory and 46.65 MiB of tables. Six storage bindings including live parameters. Zero species tokens. Runtime inputs total 429,158 bytes. |

The [cold start](cpu_cold.webp), [push](cpu_push.webp) and [pullback](cpu_pull.webp) at 24 mm matched byte for byte. Rotating the sun by 1.32 rad preserved all first-hit IDs at 2 and 0.1 mm. The guide lists matched full hierarchy traversal on 7,002 sampled queries across 18 captures.

In the 96 mm crop, a 0.02% zoom step changed luminance by 0.01588 RMS with filtering off and 0.00310 with it on, down **80.5%** across 192,302 unchanged owners. The maximum individual change was still 0.348. Thin silhouettes and hard shadows remain the weak points. These samples cannot certify zero shimmer or pop-free playback across every frame.

## The shot

One decentered lens follows the terminal split of a 0.1 mm strand on W03 guide 6. Gold brackets on the plate mark pixel (706.5, 596.5). The chief ray crosses the same split in every field. The eye moves along this line. The distance in mm is 95 + 0.37 W, where W = 20000 exp(−t ln 200000). Set `zoom_t` from 0 to 1 for manual control. The negative setting −1 drives a five-second round trip for profiling. The water moves with time. The crossing pose is fixed at W03 phase 0.81.

| Field | zoom_t | 0.1 mm transverse span |
|---|---:|---:|
| [20 m](cpu_nave.webp) | 0 | 0.00768 px |
| [2 m](cpu_arch.webp) | .188642585 | 0.0768 px |
| [1,800 mm](cpu_approach.webp) | .197274396 | 0.0853 px |
| [480 mm](cpu_fork.webp) | .305561138 | 0.32 px |
| [200 mm](cpu_ridges.webp) | .377285169 | 0.768 px |
| 153.6 mm | .398910925 | 1 px |
| [96 mm](cpu_split.webp) | .437416646 | 1.6 px |
| [24 mm](cpu_push.webp) | .550990799 | 6.4 px |
| [20 mm](cpu_curl.webp) | .565927754 | 7.68 px |
| [2 mm](cpu_stem.webp) | .754570339 | 76.8 px |
| [0.1 mm](cpu_end.webp) | 1 | 1536 px |

W03 supplies the full unmodified `root_vault.bin`, the analytic world and the M07 section prefix. [guides.py](guides.py) registers the 22 mm curl from the published table and grows 2,254 fibre and moss sweeps in millimetres. Their geometry and skip links live in [anchored_path.bin](anchored_path.bin) at every width. Local rays start on the focal plane to avoid subtracting metre positions at a 65 nm pixel pitch. The original curl still blocks the sun. Local sweeps also block one another. The finest authored diameter is 1.1 µm and the finest chart wavelength is 1.50 µm. The last field magnifies these existing surfaces.

## What the filter conserves

[footprint.wgsl](stdlib/continuum/footprint.wgsl) projects two film derivatives onto the local tangent plane. Each independent mode has a correlated two-component slope amplitude g. At amplitude gain G, resolved phase covariance is G² ggᵀ/2. The remaining (1−G²) ggᵀ/2 enters the normalized elliptical slope density once. The sum is exact in phase expectation. Different subjects enter the frame, so whole-frame brightness changes. A separate edge test preserves the first solid backing beneath a partial strand. Defocus widens only the material footprint. [Filter off](cpu_raw.webp) samples the full spectrum at a point. [Light rotation](cpu_turn.webp) moves the sun and its incident aperture about the pin. [Clay](cpu_clay.webp) removes optical relief.

## Reproduce from the checkout root

```sh
F=out/campaign_12h_continuum_frontier/epoch_4/F04_continuous_zoom
bash "$F/cpu.sh" proof.py
target/lab/loft wgsl-check --forbid-holes --json "$F/f04_continuous_zoom.wgsl"
target/lab/loft check --offline --json "$F/f04_continuous_zoom.loft"
```

[proof.py](proof.py) lowers the WGSL with Naga, then executes the arithmetic and six pass bodies on one CPU core via [replay.cpp](replay.cpp). Image hashes use uncompressed f32 display-linear RGB and the first owner. The optical test uses the same bent chart, slopes and lobe on a fixed, illuminated patch of 157.29 mm² before the camera curve. It compares 2048 × 1536 to 512 × 384. Each octave uses the same 65,536 positions. The whole-frame scene changes subject as it magnifies.

## Metal commands for the orchestrator

```sh
F=out/campaign_12h_continuum_frontier/epoch_4/F04_continuous_zoom
export WGPU_BACKEND=metal PATH="$HOME/.local/bin:$PATH"
bash "$F/metal.sh" capture
bash "$F/metal.sh" timing
```

[metal.sh](metal.sh) captures both filter states, relighting, clay, the push and the return. It compares lossless repeats, then scores three clean 300-frame blocks. Equivalent single capture and timing block follow.

```sh
mkdir -p "$F/metal"
tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$F/f04_continuous_zoom.loft" \
  --size 1536x1024 --precision f32 --variant det-only --time 0 \
  --live azimuth=0 --live clay=0 --live filter_on=1 --live zoom_t=.55099079921 --out "$F/metal/push.png"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$F/metal/zoom.1.gate.json" -- \
  target/lab/loft profile "$F/f04_continuous_zoom.loft" --size 1536x1024 --precision f32 \
  --variant det-only --set azimuth=0 --set clay=0 --set filter_on=1 --set zoom_t=-1 \
  --timestamps immediate --warmup 30 --frames 300 --json "$F/metal/zoom.1.json"
```

Use rank 285 of 300 first-start to last-end spans and take the median p95 over the three clean blocks. Inspect the moving return at native scale, especially subpixel coverage at 153.6 mm and shadow edges on the roll. Reject failed repeat hashes, visible pops, sparkle, drift above 1 px or a median p95 above 12 ms.
