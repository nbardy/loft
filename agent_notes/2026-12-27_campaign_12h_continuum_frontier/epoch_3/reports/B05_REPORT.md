# B05 · Directional volume groom

**M4 timing and blind selection remain open.** [CPU proof](b05_volume_groom_proof.webp) · [Compare B04 and B06](compare.html) · [Measurements](metrics_b05.json) · [Triptych](b05_groom_triptych.loft) · [Shader](b05_volume_groom.wgsl)

All 460,809 V01 spans retain their original guides, occupancy and pigments. The 555 braid guides remain in place. All 18 framing guides render explicitly.

| V01 source | Occupied material cells | Two populated axes¹ | Explicit spans² | Converted bytes | First 10 mm p95 |
|---|---:|---:|---:|---:|---:|
| [Silvan](b05_silvan_braid.loft) | 45,168 | 30,207 | 49,432 | 9,081,600 | 0.569 mm |
| [Elba](b05_elba_coils.loft) | 112,066 | 59,378 | 59,314 | 16,452,480 | 5.552 mm |
| [Heroine](b05_heroine_part.loft) | 80,575 | 37,791 | 51,171 | 12,647,616 | 0.538 mm |

¹ Secondary area exceeds 1%. ² Includes V01 brows and lashes. The shared B01 and V01 optics extract is 118,656 bytes. The JSON lists source hashes and declared memory. Device residency is unknown.

## CPU evidence

Three shaders passed `wgsl-check --forbid-holes`. Four schedules passed `check --offline --json`. All 199 passes are deterministic, with ≤7 storage buffers per stage, 0 B shared memory and zero species tokens in WGSL.

Across 22 native frames, the deepest occupied column had seven sublayers. Zero of 1,711,198 dense reference samples had zero B05 opacity. Dense requires >95% original-guide coverage across a 5×5 neighborhood. Mean absolute alpha error on the union of supports ranged from 0.032 to 0.074 per frame.

* **Silvan.** The 72° gap stayed open in both images on 91/91 tested rows. Width p10 / median / p90 was 7 / 13 / 19 px. The helix strip had zero p95 hair opacity. Most braid crossings sit behind the head.
* **Elba.** Silver first gave +0.0389825 linear Y on the B01 panel, 0.80% above the reference. Mean gain across 2,933 mixed frontal bands was +0.004942. All tested views gave positive means. On 5,787 coil pixels without strokes, directional and scalar median Y were 0.00211 and 0.00213. The directional p95 rose 53%. In the dressed coil crop, the median luma difference was only 1.86 display codes.
* **Heroine.** Director interpolation alone left a lighting split. A broad return from the moving scalp normal cut the largest eight-pixel crown step from 0.1372 to 0.0312 in display luma. The scan averages rows 138–203 over x 422–585. Minimum center opacity was 0.855. Some highlights and forehead shadows remain angular.

**Contact.** B03 rest tests found zero scalp crossings on the long styles and all promoted scalp fibers. Two original Elba links cross in guides converted to volume. Its 5.552 mm clearance exceeds the seated 1 mm criterion. The guides remain locked. Check the temple in motion.

**Comparison.** [18 pairs](compare.html) reference adjacent CPU stills. B06 uses original knots with one extra temple curl on Elba. Its pale front crown has a softer WebP scan than B05, 0.0145 versus 0.0309. B04 shows the temple weave more clearly. Its 78° set matches yaw, wind control, clock and key switch, with different guides, receiver, lens and lamps.

## What runs

[Conversion](convert.py) removes promoted roots before length integration. Each occupied pigment cell stores two axial populations, occupied shaft area, length, centroid, skin weights and wind harmonics. The shader refits them and the tapered edge fibers every frame.

Each population projects an ellipsoid onto a 384² grid. Analytic chords clip at receiver depth. Three depth ranges each retain four separately ordered material channels, bounding the walk at 12. B01 paired responses for silver and dark use separate source gains. A 1024² pass adds transverse detail and edge fibers into a dedicated rgba16f target.

`scalar_ctrl=0` enables directionality. At `1`, the same mass and pigment order use spherical support, π/4 cross section and separate angular, glint and transverse averages. Both preserve explicit fibers.

Approximations include one anchor per cell, one centroid per pigment per depth range, a four-unit B01 source cap, two light-space moments and nearest color plus summed extinction on overlapping explicit fibers. There is no tile overflow path. Atomic contention and the 42.9 MiB deposition buffer remain device risks.

## Reproduction

In B05, `bash run.sh` converts, checks, tests contact and replays the WGSL on one CPU core through F01. The [native frames](cpu/) omit Metal subpixel snapping. Portraits are 1024² and the triptych is 3072×1024.

**Metal orchestrator only.** From the repository root, use the following commands. Inspect the first cut before timing. Each invocation writes a fresh directory beneath B05. Capture uses a shared GPU slot. Timing requires an exclusive window, currently disabled by host policy.

```sh
cd out/campaign_12h_continuum_frontier/epoch_3/B05_directional_volume_groom
bash metal.sh capture
bash metal.sh timing
```

[metal.sh](metal.sh) includes both controls, two histories, fixed views and a moving tour. These commands reproduce one still and one timing block from B05.

```sh
export PATH="$HOME/.local/bin:$PATH"
root=$(cd ../../../.. && pwd)
run=$(mktemp -d "$PWD/measurement.XXXXXX")
scene="$PWD/b05_elba_coils.loft"
"$root/tools/gpu_lock.sh" --gpu-share --cpu-cores 1 -- "$root/target/lab/loft" render "$scene" \
  --size 1024x1024 --variant det-only --time 0 --live key_flip=0 --live scalar_ctrl=0 \
  --live wind=1 --live yaw=72 --out "$run/ear.webp"
"$root/tools/gpu_lock.sh" --zero-contention --cpu-cores 1 --timing-json "$run/tour.gate.json" -- \
  "$root/target/lab/loft" profile "$scene" --size 1024x1024 --variant det-only \
  --set key_flip=0 --set scalar_ctrl=0 --set wind=1 --set yaw=100 \
  --timestamps immediate --warmup 30 --frames 300 --json "$run/tour.json"
```

[Scoring](score_metal.py) uses rank 285 and the median of three clean blocks per style and shot. The 3.8 ms charge includes the full clear-through-resolve interval plus steering, rim depth and finish. This can double count overlapping queries. The scorer also reports their union and V01 attribution. The 12 ms gate uses the entire dressed GPU interval. Frozen time, missing timestamps and contention invalidate a block. No live performance, visual preference or win over B04, B06 or V01 is claimed.
