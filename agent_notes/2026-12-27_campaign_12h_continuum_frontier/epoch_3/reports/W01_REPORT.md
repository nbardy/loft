# W01 · Basalt Pass

[CPU plate](w01_basalt_pass_proof.webp) · [Scene](w01_basalt_pass.loft) · [Shader](w01_basalt_pass.wgsl) · [Measurements](metrics_w01.json)

**Metal evaluation is open.** The target is a moving 1536 × 1024 frame at ≤12 ms p95 on Apple M4. This lane ran only offline checks and CPU replay.

## Shot list

At time zero, use the following live values. The clock adds seconds to the 4.4 s motion cycle. The head and body turn together, the arm reaches with a weighted elbow, and the grip, wick and volumetric emitter move rigidly together. The legs hold a split stride.

| Shot | phase | truck | unified | view |
|---|---:|---:|---:|---:|
| [Approach](cpu_hero.webp) | .135 | 0 | 1 | 0 |
| [Clear](cpu_clear.webp) | .24 | 0 | 1 | 0 |
| [Edge](cpu_edge.webp) | .29 | 0 | 1 | 0 |
| [Crossing](cpu_crossing.webp) | .325 | 0 | 1 | 0 |
| [Truck](cpu_truck.webp) | .18 | 60 | 1 | 0 |
| [Reverse](cpu_reverse.webp) | .33 | 0 | 1 | 1 |
| [Independent](cpu_control.webp) | .135 | 0 | 0 | 0 |

The camera follows a 60° arc around the parapet and pulls away, panning toward the arch. The reverse lens sits inside the far passage. The control keeps eye depth and exposure fixed. Only the carrier sees the moving lamp, with mesh self-shadowing. Solids keep the sky light. The shared return is disabled.

## CPU findings

At phase .325 the projected light center is at pixel (856, 351). The horn wins at 1.535 m axial depth, ahead of the light at 1.859 m. A 97-pixel line centered on the source at each of .135, .29 and .325 gave **0 mismatches in 291 samples** against all triangles and solid programs. The hero and independent control have identical full-frame depth and owner hashes.

Sampling every fifth pixel at the crossing found 55,007 lit samples on the opposite pier and wall, with 12,151 in shadow behind a mesh blocker. That shadow count was 2,465 on approach. Both legs of the diffuse return were open at 581 lower-face and 16,923 underside samples. The counts measure visibility only. The horn hides the flame core while an edge of the bright cage and airborne sparks remain visible.

All 7 passes report `det: true`, with 0 B workgroup memory, at most 4 storage bindings plus the live parameter buffer and no offline diagnostics. The 359 analytic solids and 182,937 triangles occupy 7,445,904 input bytes. Loft reports 26.17 MiB of tables. The six fixed-size raster attachments add 21.42 MiB before driver overhead. The hero tile lists average 10.47 entries, with 112 of 31,248 tiles taking full traversal.

## What changed

D03 supplies the clipped ellipsoids, tapered sweeps and interval math. The builder compares all 90 original programs with the binary, removes ten diagonal corner cuts, recomputes their bounds, and adds continuous backing and forequarters. The masonry consists of convex half-space cuts with a recessed second arch barrel, broken column crowns and beveled flagstones. C03 contributes displaced roar geometry and fold slopes. V01 supplies the shoulder welds, armor, rivets and guide seats. W01 adds the lower costume, arms, grip and light cage.

Each lens uses axial depth. The triangle raster writes a face ID and reciprocal fragment W. Analytic events compete with that depth in the same ray parameter. One signed owner selects the surface. An 8 × 8 tile shares a conservative candidate list in storage. Overflow takes the complete threaded BVH. The ray volume ends at the winning opaque surface.

The lamp has one wide mesh-facing map at 512² and five 160² side maps for solids. One diffuse return comes from a fixed sample on the ochre coping. The incoming segment uses lamp visibility and the outgoing segment uses a second 192² combined depth map. Filtering and slope bias make shadows approximate. The sky fill and screen-space contact term are artistic. No captured color or history is used.

## Reproduce

From the checkout root, run the CPU replay with the existing Loft binary, Naga, clang++ and cached Python dependencies.

```sh
W=out/campaign_12h_continuum_frontier/epoch_3/W01_basalt_pass_torch_world
bash "$W/cpu.sh" proof.py --build
```

The replay runs `wgsl-check --forbid-holes --json` and `check --offline --json`. It lowers WGSL through Naga for CPU arithmetic and substitutes a perspective software raster for hardware coverage. Device sample rules, Metal arithmetic and temporal stability require live inspection.

## Orchestrator only

[metal.sh](metal.sh) expands the shot list, compares two lossless hero captures and runs three exclusive timing blocks. Run when the host permits GPU work and exclusive timing.

```sh
W=out/campaign_12h_continuum_frontier/epoch_3/W01_basalt_pass_torch_world
bash "$W/metal.sh" capture
bash "$W/metal.sh" timing
```

Equivalent individual commands for the crossing and one moving block follow.

```sh
export WGPU_BACKEND=metal PATH="$HOME/.local/bin:$PATH"
W=out/campaign_12h_continuum_frontier/epoch_3/W01_basalt_pass_torch_world
mkdir -p "$W/metal"
tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$W/w01_basalt_pass.loft" \
  --size 1536x1024 --variant det-only --precision f32 --time 0 \
  --live phase=.325 --live truck=0 --live unified=1 --live view=0 --out "$W/metal/crossing.png"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$W/metal/1.gate.json" -- \
  target/lab/loft profile "$W/w01_basalt_pass.loft" --size 1536x1024 --variant det-only \
  --precision f32 --timestamps immediate --warmup 30 --frames 300 --json "$W/metal/1.json"
```

Leave time unset for profiling. Require advancing frame times, complete timestamps, a clean gate and uncontended device load. Score rank 285 of 300 elapsed spans from first GPU start to last end, then take the median across three clean blocks. Inspect the hand, horn edge and opposite pier during motion before promotion.
