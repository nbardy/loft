# B04 · Curved ribbons and strand borders

**M4 eligibility is open.** The [proof](b04_ribbon_strand_proof.webp) is a single-core CPU rendering of the shader and tables. [Native stills](proof/) retain the five tested angles and lighting states. [Measurements](metrics_b04.json) separate the offline checks from unmeasured live timing. [Predictions](DESIGN.md) were made before scoring.

## Offline score at 1024²

| Style | Dense holes / samples | First 10 mm gap p95 / max, mm | Peak 16×16 ΔY | Groom bytes | Receiver bytes | Table MiB |
|---|---:|---:|---:|---:|---:|---:|
| Silvan | 0 / 304,545 | 0.638 / 0.776 | 0.0282 | 5,819,508 | 5,812,836 | 42.39 |
| Elba | 0 / 423,676 | 0.431 / 0.450 | 0.0543 | 9,997,128 | 4,841,304 | 47.70 |
| Heroine | 0 / 337,880 | 0.454 / 0.670 | 0.0470 | 6,530,752 | 5,812,836 | 43.44 |

* **Contact and clearance.** Dense samples are visible skin pixels at interpolated follicle grade ≥4, computed from six neighboring V01 scalp seats, nearest distance and the sideburn population. The lowest groom alpha was 0.791. Extending the root layer onto the dressed neck triangles closed six nape holes. For primary guides starting at y ≥330 and z ≥70 mm, B03 point-to-mesh checks every 0.5 mm gave 40,183 samples. None of 8,297 clipped links crossed the surface. No near upper helix pixel exceeded 0.5 hair alpha in 26,826 samples across the three turned Silvan views.
* **Part.** The front and reversed-key patches at x [485,539), y [135,192) both had minimum alpha 1. Mean absolute luminance step between columns 511 and 512 was 0.00215 and 0.00286, below the respective patch averages of 0.00578 and 0.00640. Staggered roots and squared tangent projections keep the part shaded through the direction change.
* **Depth order.** The B03 five-hit reversal gave +0.03898 linear Y in rgba16f against +0.03867 from the oracle. Exchanging the nearest silver and dark depths in 64,783 mixed beard pixels gave +0.05483 on average in front and at least +0.05054 per view. There were 641 negative individual responses. Reversing list arrival left every multi-hit half-float result bit-identical.
* **Motion.** At front, 78° backlight, reversed key with wind, 38° and 89°, perturb yaw by +0.05° and key and wind by 0.001 at fixed time. A 3×3 binomial shadow footprint suppressed a 0.087 jump. Across 15 pairs, zero 16×16 blocks exceeded 0.08 mean absolute linear display ΔY, masking to the union of hair pixels. Continuous motion on Metal remains untested.

The [offline checks](checks/) report **55/55 deterministic passes**, four storage buffers per stage at most, zero workgroup bytes, zero shader vocabulary hits and no WGSL holes. Each standalone declares 40.5 MiB of attachments in addition to its tables, before padding and swapchain. The shared optical table is 8,160 bytes. The triptych declares 133.51 MiB of tables and 145.5 MiB of attachments.

The largest partial pool use was 297,917 of 1,048,576 nodes with zero overflows. **Timing risks** include up to 3,979,534 candidate fragments in the collection draw and a deepest list of 112 hits. Visually, the neutral receiver is stylized, the copper peak still has grouped roots and the pale side locks cast distinct bands on the neck.

## What runs

* V01 supplies posed head geometry, materials, scalp follicles, lengths, curl and facial guides. B03 supplies triangle contact queries. The converter changes the silhouette and lighting model. It seats a graded undercoat against the actual triangles, bends the long roots, interlaces the temple sections and separates silver tips. The receiver is a lighter neutral-pose draw with live shading. A controlled comparison with the original actor is still needed.
* The two edges and raised center of each wide ribbon share knot stations. The camera sees the projected support of an elliptical cross section. This replaces the second crossed card of 2.01.08 with one continuous width and one opacity contribution. Pixel-box edge coverage and attenuated strand bands modulate the interior. Extracted edge fibers debit their parent at the same stations. The thin controls retain brow and lash guides. 
* A 256² light raster feeds 16 integer optical-depth slices. Prefix integration supplies trilinear self-shadow and receiver shadow. Two B01 panel directions and an even longitudinal highlight are evaluated at each knot. The image approximates transport locally. B03’s multi-run two-port solve is omitted.
* Hardware Z owns the nearest ≥98.4% opaque sample. Partial samples in front of both opaque surfaces form per-pixel lists. Four nearest hits are consumed in depth and triangle order per walk. Longer lists reuse the same nodes until exhausted or fully opaque. Allocation order never breaks a tie. A saturated pool invalidates the shot in magenta. The dedicated Fiber target stores premultiplied linear rgba16f.
* The packed CPU replay uses F01's arithmetic lowering, center-sampled top-left coverage and rounded half attachments. It cannot model Metal subpixel snapping, hardware scheduling or elapsed time.

## Reproduction from the Loft root

```bash
D=out/campaign_12h_continuum_frontier/epoch_3/B04_ribbon_strand_groom
bash "$D/cpu.sh" verify.py all
target/lab/loft wgsl-check --forbid-holes --json "$D/b04_ribbon_strand.wgsl"
for scene in "$D"/b04_*.loft; do
  target/lab/loft check --offline --json "$scene"
done
```

## Orchestrator only · Apple M4 Metal

```bash
D=out/campaign_12h_continuum_frontier/epoch_3/B04_ribbon_strand_groom
bash "$D/metal.sh" capture
bash "$D/metal.sh" profile
```

[metal.sh](metal.sh) expands both commands. Inspect the native paired PNGs, replay hashes and the adverse profile before timing. Reject a lost tip, exposed seam, double-dark edge, visible card, pool overflow or ear crossing. For a single explicit adverse capture and one timing block use a fresh output directory.

```bash
mkdir -p "$D/metal"
O=$(mktemp -d "$PWD/$D/metal/manual.XXXXXX")
scene="$D/b04_silvan_braid.loft"
tools/gpu_lock.sh --cpu-cores 1 -- env HOME="$O" target/lab/loft render "$scene" \
  --size 1024x1024 --variant det-only --time 0 --live yaw=78 --live key_flip=0 \
  --live wind=0 --live strands_on=1 --out "$O/ear.png"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$O/block.lock.json" -- \
  env HOME="$O" target/lab/loft profile "$scene" --size 1024x1024 --variant det-only \
  --set yaw=-1 --set key_flip=0 --set wind=1 --set strands_on=1 \
  --timestamps immediate --warmup 30 --frames 300 --json "$O/block.json"
```

Yaw −1 runs the five-second turn, light reversal and crosswind. Score 1024² standalones only. [score_metal.py](score_metal.py) requires three independent clean blocks per style, rank 285 of 300 moving elapsed intervals, and median p95 ≤3.8 ms. This charges **all nine passes**, including the receiver, spills and display, from first start to last end. The triptych is for inspection only. The dressed production frame, blind ranking, linear readback and matched V01 motion comparison remain separate promotion gates.
