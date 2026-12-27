# A05 · Shield return at Basalt Pass

[Proof plate](a05_shield_return_proof.webp) · [Scene](a05_shield_return.loft) · [Shader](a05_shield_return.wgsl) · [Measurements](metrics_a05.json)

**Metal timing remains unmeasured.** All images here use the CPU replay. The target is ≤12 ms p95 for a moving 1536 × 1024 frame on Apple M4, f32, det-only.

## Shot

The arch takes the place of W01’s mounted head. Chipped voussoirs sit over split polygonal columns. The bearer has a swept crest, bound side plaits, tusks, buckled straps, layered steel and raised rivets. The wind guard behind the flame keeps direct fire off the lower face. At time zero the shield rises at phase .245, reaches the lamp at .5 and swings away at .705. The clock advances the cycle in 4.8 seconds. Yaw is a camera orbit in degrees.

## Matched CPU controls

Each entry is the mean change in linear R−G from gray to crimson before tone mapping. [The masks](preview.cpp) use material and position, independent of brightness. The [6× difference image](cpu_delta.webp) instead shows the positive change after tone mapping in display-linear space, with the entire shield excluded.

| Phase | Shutter | Chin · 1,474 px | Cuirass · 38,478 px | Left pier and arch · 128,742 px |
|---:|---:|---:|---:|---:|
| [.245](cpu_rise.webp) | 0 | .0181 | .0100 | .0034 |
| [.500](cpu_crimson.webp) | 0 | **.0807** | **.0399** | **.0210** |
| [.705](cpu_fall.webp) | 0 | .0247 | .0151 | .0043 |
| [.500](cpu_partial.webp) | .775 | 0 | 0 | .0077 |
| [.500](cpu_shut.webp) | 1 | 0 | 0 | 0 |

The open chin clears the .02 target with zero direct lamp visibility. At .775 the upper samples retain 96.8% and 99.5% lamp visibility, while all four outgoing paths to the chin and chest are blocked. Red still reaches the brow and high stone. At 1 all incoming weights are zero and the maximum absolute R−G difference off the shield is 0 against a .002 limit. [Reopening](cpu_release.webp) exactly matches the original frame. All five pairs match in eye depth and owner, six light maps and direct visibility. The [−15° view](cpu_oblique.webp) retains the same light maps. Fine hair and the shield’s lower shadow edge show some aliasing.

[WGSL validation](wgsl.json) and [offline scene checks](offline.json) passed. All 12 passes are deterministic with 0 B shared memory, at most six storage buffers including parameters, and no domain-token hits. Geometry totals 229 convex cells and 227,111 triangles. Tables use 29.2 MiB. The seven raster views cover 2,121,728 pixels before overdraw.

## Transport

W01’s signed owner and axial depth merge triangle coverage with exact convex intervals. The same draw stream includes the guard, shutter, glove, fittings and shield in every view. Two lamp frusta cover the set and moving plate. Four 224² depth views start on the lacquer, at local coordinates (±166, ±166, 0) mm. Each represents one quadrant of the annulus between the boss and rim. Lamp visibility, incidence and inverse-square falloff determine the four incoming weights. Each receiver tests the second segment and integrates projected area, receiver cosine and diffuse plus rough glossy response. All weights are overwritten each frame. There is no history.

The pigment switch changes one linear RGB reflectance. Crimson (0.75, 0.0028, 0.0132) and neutral (0.1624056 on each channel) have equal Rec.709 Y. The incident spectrum is warm. This matches pigment luminance and retains the direct lighting on other surfaces, while the reflected spectrum changes. The shutter moves solid iron in world space. The phase, shutter and camera controls never scale a red light.

Four samples approximate the lacquer field. The small metal ornaments are occluders and do not emit a separate return. Depth filtering, slope bias, finite-distance softening and limited angular coverage affect thin and grazing shadows. W01’s sky fill, contact shading and flame volume are artistic. The replay uses Naga’s shader arithmetic with CPU perspective coverage. Edge rules and device timing need a live capture.

## Reproduce

From the Loft checkout root, the first command rebuilds the tables, validates both files and generates the CPU evidence. The other two commands are for the Metal orchestrator on a host that permits exclusive GPU access.

```sh
A=out/campaign_12h_continuum_frontier/epoch_4/A05_shield_return
bash "$A/cpu.sh" proof.py
bash "$A/metal.sh" capture
bash "$A/metal.sh" timing
```

[metal.sh](metal.sh) supplies every override, checks the lossless release capture, and profiles all three arms. The individual hero and first timing block expand to the following commands.

```sh
export WGPU_BACKEND=metal PATH="$HOME/.local/bin:$PATH"
A=out/campaign_12h_continuum_frontier/epoch_4/A05_shield_return
S="$A/a05_shield_return.loft"
mkdir -p "$A/metal"
tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$S" \
  --size 1536x1024 --precision f32 --variant det-only --time 0 \
  --live phase=.5 --live shield_color=1 --live shutter=0 --live yaw=0 --out "$A/metal/crimson.png"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$A/metal/crimson.1.gate.json" -- \
  target/lab/loft profile "$S" --size 1536x1024 --precision f32 --variant det-only \
  --set phase=.5 --set shield_color=1 --set shutter=0 --set yaw=0 \
  --timestamps immediate --warmup 30 --frames 300 --json "$A/metal/crimson.1.json"
```

Keep the clock advancing for timing. Require 24 complete timestamps per frame, the expected adapter and zero contention. Score elapsed GPU spans from first start to last end. Use rank 285 of 300, then the median p95 of three clean blocks per arm.
