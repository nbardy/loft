# W05 · The night watch

[Proof plate](w05_lantern_exchange_proof.webp) · [Scene](w05_lantern_exchange.loft) · [WGSL](w05_lantern_exchange.wgsl) · [Measurements](metrics_w05.json) · [Predictions](PLAN.md)

**Metal p95 is unmeasured.** The plate uses 1536 × 1024 CPU replays of the Naga translation with software triangle coverage. Apple M4 timing, edge coverage and visual approval require the orchestrator.

## The handoff

A watchman and a courier meet across a flooded stone parapet. At time zero, `phase` 0, .5 and 1 give sole left grip, shared grip and sole right grip. With time advancing, each crossing takes 3.65 s. `truck` orbits in degrees, `rain` controls surface dose and retained water, and `cloak_color` goes from matched gray to crimson. The live runtime needs the scene, its sibling WGSL and `stage.bin`.

The watchman inherits A05’s loaded face, harness and breastplate. The courier uses the V01 heroine carrier. W05 adds the fitted casque, mantle, new hands, lantern and courtyard. Hard and recessed beds share M07’s warped section datum. The two views of the courtyard use the same posed triangles, including the gate, slotted timbers and broken masonry.

One point moves with the bail. Three overlapping projections store its shadow depths in one atlas. Four samples on the actual mantle use A05’s lamp visibility, projected patch area and second depth test to the receiver. The rain view tests S01’s exposure principle on separate cuff and hide geometry. The puddle uses a refracted stone bed and Schlick reflectance with F₀ = .02. A small slope deflects the lookup in the reflected view. Flame emission is integrated inside the cage. Mist integrates a softened inverse-square source up to the nearest opaque hit.

## CPU results

Both offline checks passed. All 15 passes are deterministic with 0 B shared memory, at most six storage bindings including live parameters and zero species tokens. The scene has 365,184 triangles. Ten views use 1,881,204 triangle submissions and 3,772,416 texels. The shared-grip repeat matched bit for bit. The 45° truck preserved every light, rain and return depth.

| Phase | Hand shadow on watchman’s face (px) | Hand shadow on courier’s face (px) | Reflected lantern center x (px) |
|---|---:|---:|---:|
| 0 | 221 (0 fingers) | 6,710 (2,284 fingers) | 621.1 |
| .5 | 1,068 (0 fingers) | 537 (0 fingers) | 767.3 |
| 1 | 8,214 (364 fingers) | 1,753 (0 fingers) | 914.7 |

Counts use skin facing the lamp with less than half visibility and a nearest blocker more than 4 mm in front. Finger counts include nails. Palms cast the hand shadows at transfer. Arms and fittings blocked another 5,359 pixels on the watchman and 5,908 on the courier.

**Cloak return is subtle.** At matched Rec. 709 luminance .1270012, swapping gray for crimson left every depth and direct visibility unchanged. Mean scene-linear Δ(R−G) on 1,472 watchman cheek pixels was +.00328 at transfer, below the predicted .005–.02. At phase 1 it was +.00241 with zero direct visibility. Blocking either leg independently at transfer reduced the maximum absolute difference to zero. [Face crops and 32× positive difference](cpu_return.webp) show where the light lands.

Rain lowered mean display-linear luminance from .04666 to .02892 on 27,907 exposed leather pixels and from .24465 to .24450 on 7,109 sheltered pixels. Drying the stone removed all 260,606 water pixels. Measured film reflectance was .0200, .3411 and 1.000 at incidence cosines 1, .2 and 0.

The depth projections cover the staged action. Thin silhouettes can alias. The mirror uses a cropped 1152 × 384 view, and mist integrates to the visible surface without sampling blockers in the air.

## Replay and orchestrator

Run from the Loft root. The first command rebuilds from the read-only predecessors, runs both offline checks and generates the CPU evidence.

```sh
W=out/campaign_12h_continuum_frontier/epoch_5/W05_lantern_exchange
bash "$W/cpu.sh" proof.py
target/lab/loft wgsl-check --forbid-holes --json "$W/w05_lantern_exchange.wgsl"
target/lab/loft check --offline --json "$W/w05_lantern_exchange.loft"
```

Run the two Metal batches only on the orchestrator. [metal.sh](metal.sh) sets the backend and overrides, takes the GPU lock and prints a fresh lane-local directory for each batch. Capture also builds a separately labeled Metal plate from the lossless frames.

```sh
W=out/campaign_12h_continuum_frontier/epoch_5/W05_lantern_exchange
bash "$W/metal.sh" capture
bash "$W/metal.sh" timing
```

The individual transfer capture and one timing block expand to these commands.

```sh
export WGPU_BACKEND=metal PATH="$HOME/.local/bin:$PATH"
W=out/campaign_12h_continuum_frontier/epoch_5/W05_lantern_exchange
S="$W/w05_lantern_exchange.loft"
M=$(mktemp -d "$W/transfer.XXXXXX")
tools/gpu_lock.sh --gpu-share --cpu-cores 1 -- target/lab/loft render "$S" \
  --size 1536x1024 --precision f32 --variant det-only --time 0 \
  --live cloak_color=1 --live phase=.5 --live rain=1 --live truck=0 --out "$M/transfer.png"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$M/transfer.1.gate.json" -- \
  target/lab/loft profile "$S" --size 1536x1024 --precision f32 --variant det-only \
  --set cloak_color=1 --set phase=.5 --set rain=1 --set truck=0 \
  --timestamps immediate --warmup 30 --frames 300 --json "$M/transfer.1.json"
```

Require Apple M4 Metal, advancing time, 30 timestamps per frame, matching shaders and no contention. For each of left, transfer, right and truck, take the median of three exclusive block p95s at rank 285. The worst median must be ≤12 ms. Capture timings do not count.
