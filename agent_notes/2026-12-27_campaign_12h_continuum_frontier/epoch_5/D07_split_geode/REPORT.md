# D07 · Amethyst in basalt

[Scene](d07_split_geode.loft) · [CPU plate](d07_split_geode_proof.webp) · [Motion samples](cpu/motion.webp) · [Measurements](metrics_d07.json) · [Matched ends](seam_pairs.json) · [Predictions](PLAN.md)

**Metal gate OPEN.** The plate uses a single-core f32 replay of the shader via Naga and Clang, with sRGB encoding and WebP q95. The three macro panels are native pixel crops. No GPU work or independent beauty review was performed.

## CPU results

| Check | Result |
|---|---|
| Reassembly | 0 mm difference at the two vein probes 0.4 mm inside the exterior. Across 13,667 intact pairs, maximum closed position difference was 0.000000954 mm and vein coordinate difference was 0.0000153 mm. |
| Complement | No unmatched contacts in five poses. Maximum distance after inverse motion was 0.0000281 mm. Opposed normal dots stayed below −0.999999. A 12 mm chart shift on one side produced 2.325 mm RMS error. |
| Lamp | 0 leaks on 65,536 sealed directions. On a fixed 30 × 42 mm receiver, 0 of 20,160 rays passed at closure, 5,136 at quarter opening and 19,227 at half opening. The painted-line control passed none. |
| Oblique cut | 2,304 shader queries against a separate f64 polynomial solve, zero hit disagreements and worst depth difference 0.0000117 mm. |
| Crystal culling | 6,144 rays against all 320 solids on the selected side. No owner or distance changes. |

These are sampled tests. The cut uses one height per rest coordinate, so the opposite inequalities cover the host at closure. The deliberately missing chip is outside the intact registration sample. The light tests include the chip.

The [WGSL](wgsl_check.json) and [offline Loft](loft_check.json) checks passed. One deterministic draw, two storage buffers including controls, 0 B workgroup memory, zero subject-token matches in expanded WGSL. The sole triangle covers the display. **32,704 B** of authored data, **54,914 B** including all scene and shader sources. No transient scene tables. The repeated hero was byte-identical before encoding.

## Construction

H05 #97 supplies the matching banks. M07 supplies the support interval idea. D07 restricts the shell to an intersection of eight ellipsoids, subtracts a three-ellipsoid cavity and takes a small wedge out of the exterior at the cut. Inside each 4 mm cell, substituting a ray into the bilinear height function gives a quadratic. The two pieces share its coefficients and use opposite signs. The first rising crossing includes a possible excursion between two outside endpoints. The lamp uses the same occupied spans as the camera.

The vein, basalt grains and hairline width live in rest millimetres. The first 38% of travel pulls straight apart. Each bank then turns through its own angle with outward shift 6.6 + 69 sin |θ| mm. The ±5.8 mm cut and ±68 mm depth bounds keep each half at least 0.8 mm from centre during rotation. Closure sets both transforms to identity.

A packed hierarchy selects from 640 hexagonal prisms with six terminal facets each. Refraction uses η = 1.544, absorption over the internal path and up to one internal reflection. Environment and indirect cavity light are approximations. The cortex uses the [M09 film functions](stdlib/continuum/water_film.wgsl) with a static dose. Clay retains only geometric normals, hard visibility and fixed fill. There is no fluid transport.

## Reproduce

From the checkout root, the CPU wrapper reserves the light slot and keeps scratch files local. It uses M09's host intrinsics, Naga lowering pattern and uv environment discovery.

```bash
D=out/campaign_12h_continuum_frontier/epoch_5/D07_split_geode
bash "$D/cpu.sh" -u verify.py
target/lab/loft wgsl-check --forbid-holes --json "$D/d07_split_geode.wgsl"
target/lab/loft check --offline --json "$D/d07_split_geode.loft"
```

## Metal orchestrator only

[metal.sh](metal.sh) records every command, all four controls and input hashes in new directories under `metal/`. Static yaw is in degrees. Yaw 181 drives a five-second opening and return. Yaw 182 closes from behind and reopens. Run timing in an exclusive window.

```bash
set -eu
D=out/campaign_12h_continuum_frontier/epoch_5/D07_split_geode
C=$(bash "$D/metal.sh" capture)
bash "$D/cpu.sh" plate.py "$C"
T=$(bash "$D/metal.sh" timing)
cmp "$C/inputs.sha256" "$T/inputs.sha256"
bash "$D/cpu.sh" score.py "$T" > "$T/score.json"
```

The script expands the hero and first timing block as follows, with `out` set to the corresponding fresh run directory.

```bash
scene="$PWD/$D/d07_split_geode.loft"
WGPU_BACKEND=metal tools/gpu_lock.sh --gpu-share --cpu-cores 1 -- \
  env HOME="$out" target/lab/loft render "$scene" --size 1024x1024 --precision f32 --variant det-only \
  --live azimuth=345 --live clay=0 --live open=1 --live yaw=-4 --time 0 --out "$out/hero.webp"
WGPU_BACKEND=metal tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$out/yaw181_1.gate.json" -- \
  env HOME="$out" target/lab/loft profile "$scene" --size 1024x1024 --precision f32 --variant det-only \
  --timestamps immediate --warmup 30 --frames 300 --json "$out/yaw181_1.json" \
  --set azimuth=345 --set clay=0 --set open=1 --set yaw=181
```

For each motion, take the median of three block p95s at sorted rank 285 of 300 after 30 warmups. Both medians must be ≤10 ms on Apple M4 Metal. Missing or overlapping timestamps, duplicate blocks, changed inputs, contention or either control outside (0, 1.10] ms leave timing open.
