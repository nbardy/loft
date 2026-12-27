# K01 · The Crossing

[Proof plate](k01_walking_rhino_proof.webp) · [Hero](cpu_hero.webp) · [Rear](cpu_rear.webp) · [Clay orbit](cpu_orbit.webp) · [Scene](k01_walking_rhino.loft) · [Measurements](metrics_k01.json)

**CPU and offline checks passed. Metal timing remains open.** Each proof frame is a 1536 × 1024 CPU replay of the scene's WGSL lowered by Naga. No device execution, timing or device image comparison was performed.

## Evidence

| Check | Result |
|---|---:|
| Shipped Loft + WGSL + bind data | 57,288 B (55.9 KiB) |
| Loft working tables including visibility | 26.22 MiB |
| Deterministic passes / peak storage including live / shared | 4 of 4 / 4 / 0 B |
| [Oblique sections](joint_probes.csv) with lip, air and backing in order | 64 of 64 |
| Air along those rays / sky misses | 24.48–104.20 mm / 0 |
| [Open](cpu_open.webp) → [backed](cpu_closed.webp) joint sky pixels | 70,799 → 0 |
| Azimuth probes / additional crest rays | 360 / 213,840, zero misses or detached spans |
| Maximum stance drift / maximum link length error | 0.00024 / 0.00030 mm |
| Mirrored hero pixels hitting horns / belly | 6,664 / 6,938 |

The builder checks the 90 D03 programs against its binary and reuses 75 head solids. K01 extends W01's continuous backing approach with a closed barrel, 20 moving folds, 15 lining seats and 15 rolled shells. The only triangle is the fullscreen display primitive. [WGSL](wgsl.json) and [Loft](offline.json) passed with no holes or diagnostics. The source scan found zero domain tokens outside quoted paths.

The 3 mm return rounds both radial faces against the trim planes. It moved measured entry depths by 0.895–1.012 mm versus sharp edges. After the lip exit, 56 rays struck pleats and eight struck the continuous hide. Hinging preserves the common cross-sectional radius. Adjacent columns have ≥3.999 mm radial separation. Rows on one hinge occupy disjoint height intervals.

Inward upper cuts and lining seats closed a slot over the spine. A rear fold with 3 mm of clearance closed an isolated pixel at 225°. The final [eight-view orbit audit](orbit.json) found zero enclosed sky pixels. Four views show open notches at the outside tips of the armor. All 178 flagged rays connect to the exterior and pass at least 63 mm outside the main backing. These samples cannot certify every camera and stride combination.

The gait moves 1.06 m per 1.48 s with 64% stance. At 2,049 samples over two cycles, two or three feet bore weight. The measurement reads each posed pad and all three sole planes in riverbed coordinates. The 176 mm lift crosses the 88 mm surface at local phases .73 and .91. Ring origins stay within 0.00048 mm of their bed positions. A mirrored lens traces the posed geometry. Wave slopes perturb the planar lookup and refracted bed sample. Wetting affects both pigment and roughness. The bed uses procedural pebble relief and 44 analytic stones. Water uses an analytic wave model.

## Reproduce offline

Run from the checkout root. The wrapper uses one light CPU core and keeps temporary files in K01.

```sh
K=out/campaign_12h_continuum_frontier/epoch_3/K01_walking_armored_rhino
bash "$K/cpu.sh" proof.py --orbit
target/lab/loft wgsl-check --forbid-holes --json "$K/crossing.wgsl"
target/lab/loft check --offline --json "$K/k01_walking_rhino.loft"
```

## Metal orchestration only

[metal.sh](metal.sh) captures all eight proof views plus a repeat, then supports three exclusive timing blocks. Use the host's normal GPU policy. Run timing when exclusive access is available.

```sh
K=out/campaign_12h_continuum_frontier/epoch_3/K01_walking_armored_rhino
bash "$K/metal.sh" capture
bash "$K/metal.sh" timing
```

Equivalent individual hero and moving profile commands follow.

```sh
export WGPU_BACKEND=metal PATH="$HOME/.local/bin:$PATH"
K=out/campaign_12h_continuum_frontier/epoch_3/K01_walking_armored_rhino
mkdir -p "$K/metal"
tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$K/k01_walking_rhino.loft" \
  --size 1536x1024 --precision f32 --variant det-only --time 0 \
  --live backed_on=1 --live clay=0 --live phase=.35 --live yaw=-32 --out "$K/metal/hero.png"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$K/metal/1.gate.json" -- \
  target/lab/loft profile "$K/k01_walking_rhino.loft" --size 1536x1024 --precision f32 \
  --variant det-only --timestamps immediate --warmup 30 --frames 300 --json "$K/metal/1.json"
```

Leave time unset during profiling. Require Apple M4 Metal, advancing time, eight timestamps per frame and no contention. Score rank 285 of 300 elapsed spans from first GPU start to last end. The median of three clean p95s must be ≤12 ms. Check the heel contact, moving shadows, wet line and reflection at speed before promotion.

## Live controls

| View | backed_on | clay | phase | yaw (degrees) |
|---|---:|---:|---:|---:|
| Hero | 1 | 0 | .35 | −32 |
| Rear | 1 | 0 | .33 | 39 |
| Walk | 1 | 0 | .08, .33, .58, .83 | 0 |
| Oblique diagnostic | 0, 1 | 1 | .16 | 19 |
| Full-body clay | 1 | .5 | 0–1 | −360 to 360 |

These poses use time zero. The clock adds one cycle per 1.48 s. The camera tracks the body, so the riverbed translates during playback.
