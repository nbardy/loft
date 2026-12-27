# A06 · Vespers in the cloister

[Proof plate](a06_colored_aperture_proof.webp) · [Hero](cpu_hero.webp) · [Native crops](native_details.webp) · [Loft](a06_colored_aperture.loft) · [Metrics](metrics_a06.json) · [Predictions](PLAN.md)

**Apple M4 Metal p95 is unmeasured.** The plate uses the scene's Naga arithmetic on one CPU core with software triangle coverage. Device coverage, 4.8 s motion at playback speed, the ≤12 ms gate and independent viewer preference remain open.

## CPU results

All 14 checks passed at 1536 × 1024. The [clear control](cpu_clear.webp) preserved every transmitting ray. [Half travel](cpu_half.webp) zeroed 157,753 cobalt and shared paths with no change to 141,579 amber-only samples. [Full closure](cpu_closed.webp) left **zero** direct, thin, glass and dust radiance. Stained and clear closed frames matched exactly before compression. The hero repeated after changing the camera, with f32 RGBA SHA-256 `da30186a5050ebea0ceace5a6a71d9c91def2b0d95211304d1c518916c0a735a`.

| Hero receiver | Cobalt only | Amber only | Through both | Dust in front |
|---|---:|---:|---:|---:|
| Figure | 7,999 | 59,012 | 16,633 | 176,512 |
| Carved stone | 3,219 | 25,189 | 3,427 | 286,982 |

The first three columns count pixels with direct or thin response above 10⁻⁶. Dust above .001 is counted separately. Across [−4°](cpu_yaw_left.webp) to [+4°](cpu_yaw_right.webp), the central rib travels 67.05 mm on the ear plane and 154.19 mm on the pier plane. Turning from 0 to −4° released 105 ear and 14 carved pixels from that rib with the same triangle and depth. See also [frame 72](cpu_turn.webp), [frame 216](cpu_return.webp) and [the 18° view](cpu_alternate.webp).

Over 121 paired chords, 12 bands gave **.000352 linear RGB RMSE** against 3,000 spectral midpoints. [Matched RGB](cpu_rgb.webp) gave .014598. Single-pane direct differences and fixed-chord order reversal were exactly zero. With 256 real overlap paths per receiver, band versus RGB errors were .000484 versus .015568 on the figure and .000589 versus .016138 on the carving. The synthetic model wins numerically. Visual preference has zero votes. The [first study](study/first.webp) exposed a yellow cast and veiled face. The final pass increased green absorption in the warm glass, shifted the pier toward the light and thinned dust in the front aisle.

## Optical path

The two leaded roundels sit at x = −388 and −311 mm at rest. Amber pivots ±9° on a vertical pin. The sun swings ±4.8° about `sun_yaw`. Camera `view` is an orbit in degrees. `panes_clear=1` removes absorption while keeping every rib and blocker. The sliding iron blades share a cam. At `shutter=.5` the high blue opening and all paths through both panels are shut. At 1 the lower amber opening is shut too.

One solar chart stores the first opaque depth and a filtered spectrum resolved to linear RGB for scattering. The 32-step air integral stops at camera depth. Each receiver tests the actual two intersections and lead separately from the depth filter. Thin tissue uses V04’s measured paths with a second visibility test. This models projected transmission with refracted chords, single scattering and a collimated source. It omits lateral glass displacement, refractive focusing and multiple scattering.

[Optical data](pane_spectra.json) contains authored extinction curves, an equal-energy source and a positive RGB sensor. [Transmission](stdlib/continuum/transmission.wgsl) combines optical depths before conversion. [Matched RGB](a06_rgb.loft) multiplies separately integrated single-pane colors. [Paths](receiver_paths.json) separates calculated plane intercepts from measured receiver pixels.

## Verification

[WGSL](wgsl.json) and [offline](offline.json) passed with 7/7 deterministic passes, seven storage buffers including live controls, 0 B workgroup memory and zero flagged tokens. The 325,580 triangles and model selector cost 16,808,944 bytes. Scratch tables use 58 MiB and attachments 30 MiB, excluding swapchain and driver allocations. The 768 × 512 air pass uses at most 12,582,912 chart taps, plus native retracing at unmatched depth edges. Thin ribbons and lead edges can alias.

Run these commands from the Loft root. The first rebuilds the V04-derived indexed figure, fixed groom ribbons and new arcade, runs both offline checks and regenerates all CPU evidence. W02 supplied the two-depth shaft design. W05 supplied the material and contact approach. S01 and W05 supplied the host arithmetic and raster conventions.

```bash
L=out/campaign_12h_continuum_frontier/epoch_5/A06_colored_aperture
bash "$L/cpu.sh" proof.py
target/lab/loft wgsl-check --forbid-holes --json "$L/a06_colored_aperture.wgsl" "$L/stdlib/continuum/transmission.wgsl"
target/lab/loft check --offline --json "$L/a06_colored_aperture.loft"
```

## Metal orchestrator only

[metal.sh](metal.sh) records the complete states, file hashes, lossless captures, host receipts and device timestamps in fresh subdirectories of `$L/metal/`. It uses `--live` for stills and `--set` with an advancing clock for timed blocks.

```bash
bash "$L/metal.sh" capture
bash "$L/metal.sh" timing
```

The individual hero commands from the root are

```bash
export PATH="$HOME/.local/bin:$PATH" WGPU_BACKEND=metal
S="$L/a06_colored_aperture.loft"
M=$(mktemp -d "$L/hero.XXXXXX")
tools/gpu_lock.sh --gpu-share --cpu-cores 1 -- target/lab/loft render "$S" \
  --size 1536x1024 --precision f32 --variant det-only --time 0 \
  --live panes_clear=0 --live shutter=0 --live sun_yaw=0 --live view=0 --out "$M/hero.png"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$M/1.gate.json" -- \
  target/lab/loft profile "$S" --size 1536x1024 --precision f32 --variant det-only \
  --set panes_clear=0 --set shutter=0 --set sun_yaw=0 --set view=0 \
  --timestamps immediate --warmup 30 --frames 300 --json "$M/1.json"
```

[Scoring](score.py) takes rank 285 of 300 earliest-to-latest GPU spans, then the median across three independent clean blocks per arm. Require the worst median ≤12 ms, both contention flags false, no overlapping PIDs, both load controls in (0, 1.10] ms and all seven timestamp pairs per frame. Shared captures cannot close the gate.
