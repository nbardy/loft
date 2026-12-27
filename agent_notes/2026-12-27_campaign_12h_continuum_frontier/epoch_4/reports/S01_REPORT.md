# After Rain · S01

[Proof plate](s01_after_rain_proof.webp) · [Hero](cpu_hero.webp) · [Dry](cpu_dry.webp) · [No shelter](cpu_naive.webp) · [Same pose without waves](cpu_still.webp) · [Measurements](metrics_s01.json) · [Scene](s01_after_rain.loft)

**Apple M4 Metal ≤12 ms is open.** These 1536 × 1024 images use the scene WGSL lowered by Naga and replayed with Clang on one CPU core. No GPU commands ran.

## CPU evidence

[Prediction](PLAN.md) · [WGSL](wgsl.json) · [Offline Loft](offline.json) · [Yaw +12°](cpu_yaw.webp)

* One deterministic draw, two storage buffers including live controls, zero shared bytes, zero forbidden tokens. The 35,933 B runtime set includes the 4,096 B geometry and water table.
* The first sampled contact was phase 0.40. Slope was zero through contact. At phase 0.56 the radial slope peaked at 224 mm. The packet center predicted near 270 mm lies ahead of the strongest crest.
* Across 101 phases, direct rain reached 0/3,232 points under the moving return and 3,232/3,232 on the welt. The oblique probes crossed 22.23–25.77 mm of air before the backing. Disabling shelter exposed both sets of 32 hero samples. On the step, 0/32 protected and 32/32 exposed points received rain.
* At fixed pose, removing just the wave changed 136,131 of 284,067 puddle pixels by more than 0.01 in at least one display-linear channel. Zero pixels changed outside the water. The ray hit the luminous glass in one image and missed it in the other at 4,847 pixels. The dry and [drained](cpu_drained.webp) shots had no standing water. The repeated CPU frame was bit-identical.

Mean display-linear luminance over the same visible points in each frame follows. Iron changes with the directional highlight and oxide, while its underlying conductor reflectance stays fixed.

| Receiver | Dry | Post-storm | Shelter off |
|---|---:|---:|---:|
| Recessed leather | 0.1248 | 0.1248 | 0.0258 |
| Exposed welt | 0.3292 | 0.1138 | 0.1138 |
| Exposed paving above water | 0.3244 | 0.1600 | 0.1600 |
| Exposed iron | 0.2421 | 0.1788 | 0.1788 |

## How the shot works

One 2.55 s cycle drives the moving assembly. The camera looks across the water at a boot with five overlapping toe plates. K01 supplied the analytic mirror and wave precedent. Here each pixel reflects a fresh ray about the local slope. The camera, key, oblique rain and reflected view query the same posed solids. The hollow return and independent leather backing specialize M07’s section principle to clipped quadrics. This scene imports its own binding-free [film module](stdlib/continuum/water_film.wgsl).

The 3D rain ray points along (0.30, 1, 0.63). At `shelter_ctrl=0` every point receives rain. The key and the material laws stay fixed. The iron’s base reflectance stays fixed while a directional water lobe sharpens over scored metal and oxide. Leather absorbs more slowly. Porous paving approaches linear albedo raised to 1.8, with mirror reflection confined to positive depth.

[forge.py](forge.py) packs geometry and bounds. [verify.py](verify.py) samples the shader’s bed and projected rainfall on a 256 × 192 grid at 21 poses. A finite catchment receives direct rain and 84% of the moving interception. The awning diverts its share. Of 17.923 L collected in the hero, the porous bed takes 2.711 L, the drain and overflow take 10.242 L, and 4.969 L remains.

This is a single communicating reservoir with an analytic outlet and wave packet. It omits time-stepped channel flow, splash particles, water displacement by the foot and progressive material removal. The chipped stone, sky and distant lamp are procedural. The lamp uses a fixed plane.

## Replay from the checkout root

```sh
S=out/campaign_12h_continuum_frontier/epoch_4/S01_after_rain
bash "$S/cpu.sh" -u verify.py
target/lab/loft wgsl-check --forbid-holes --json "$S/s01_after_rain.wgsl"
target/lab/loft check --offline --json "$S/s01_after_rain.loft"
```

## Metal orchestrator only

```sh
S=out/campaign_12h_continuum_frontier/epoch_4/S01_after_rain
bash "$S/metal.sh" capture
bash "$S/metal.sh" timing
```

[metal.sh](metal.sh) writes shared preview captures under `metal/capture.XXXXXX/` and exclusive traces under `metal/timing.XXXXXX/`. Each run prints the actual directory. The host must allow exclusive jobs for timing. Both use 1536 × 1024, f32 and det-only. The script pins capture time to zero and leaves profile time advancing. Each arm gets three uncontended blocks of 30 warmups and 300 frames. Score rank 285, take the median across blocks and use the worst arm. Keep `*.gate.json`, `*.score.json`, `elapsed.json` and the raw `<arm>.<block>.json`. Reject missing timestamps, frozen time, changed shaders and contention.

The hero commands inside those batches are equivalent to the following for a single capture and timing block.

```sh
export WGPU_BACKEND=metal PATH="$HOME/.local/bin:$PATH"
S=out/campaign_12h_continuum_frontier/epoch_4/S01_after_rain
M=$(mktemp -d "$S/hero.XXXXXX")
tools/gpu_lock.sh --gpu-share --cpu-cores 1 -- target/lab/loft render "$S/s01_after_rain.loft" \
  --size 1536x1024 --precision f32 --variant det-only --time 0 \
  --live phase=.56 --live rain=1 --live shelter_ctrl=1 --live yaw=0 --out "$M/hero.png"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$M/hero.1.gate.json" -- \
  target/lab/loft profile "$S/s01_after_rain.loft" --size 1536x1024 --precision f32 --variant det-only \
  --set phase=.56 --set rain=1 --set shelter_ctrl=1 --set yaw=0 \
  --timestamps immediate --warmup 30 --frames 300 --json "$M/hero.1.json"
```
