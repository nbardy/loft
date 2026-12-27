# K02 · A wing across the nave

[Proof plate](k02_membrane_flight_proof.webp) · [Full frame](proof/hero.webp) · [Return](proof/reverse.webp) · [Scene](k02_membrane_flight.loft) · [Measurements](metrics_k02.json) · [Receiver pairs](receiver_pairs.json)

**CPU evidence only.** Apple M4 Metal p95 ≤12 ms at 1536 × 1024 remains open for both views. No device runs or independent votes. The stills use F01’s WGSL-to-Clang lowering of the scheduled shader, a single thread, f32 vectors and sRGB display encoding. Metal arithmetic and performance require separate verification.

## What moves

V04 supplies the 4,360-record layout, analytic foliage, air integration, wet stone and bark finishes. Twelve additional supports extend the eastern bank. The 84-solid W03 fawn stands on the near bed at 80% scale. The only draw is three display vertices. The [80-byte fan](wing.bin) stores a length, two angles and a torsion slope for each of five fingers. A moving wrist drives six curved sections on each side. At time zero, `unfurl` gives the requested spread directly. It sets the maximum during the five-second cycle. Phase offsets the bank, beat, approach and waves. Sun angle rotates the light in degrees.

The [section module](stdlib/continuum/membrane.wgsl) intersects both quadratic faces and the curved hem. Its reference-axis thickness is **0.4 + 3.6(1−u−v)² mm**. The two spar axes have zero camber. The sum of the surviving ray intervals gives the optical path, including separate crossings in one fold. A forked vessel pattern in this moving chart raises extinction in the middle 56% of the path. It is a sublayer model with filtered coverage and authored RGB coefficients per mm. Camera and mirror shade the first sheet over the nearest solid. The solar map multiplies transmitted RGB across sheets, storing RGB8 and the first sheet depth separately from opaque depth. Shaft samples use scalar luminance. Deep overlapping layers share the first attenuating depth.

## CPU findings

The full span covers 131,483 membrane pixels and the rippled mirror returns another 56,767. Mean red transmission dropped from **0.683** on sun chords below 0.8 mm to **0.252** above 2 mm. Compare [constant](proof/constant.webp) at 0.55 in both groups, [opaque](proof/opaque.webp) at zero and [sun path removed](proof/clear.webp). All three retained identical eye and mirror depth and ownership. The hero replay matched byte for byte in f32.

| Rib shadow on a lit receiver, pixels | [Folded](proof/folded.webp) | [Half](proof/half.webp) | [Extended](proof/hero.webp) |
|---|---:|---:|---:|
| Stream | 2,131 | 1,930 | 1,739 |
| Stone | 1,302 | 1,411 | 2,550 |
| Buttress and moss | 349 | 591 | 1,125 |
| Fawn | 601 | 495 | 316 |

The plate compares direct irradiance before fog at fixed phase, lens and exposure. The lower strips identify the blocker with brightness proportional to peak RGB loss up to 0.55. Two half-spread bands become one at water row 678. Stone shows the same effect at row 668 from folded to extended. No such merger was measured on the fawn in those three stills. The 896² light grid leaves visible steps in the close-up.

On the fawn, the shader traces an exact sun ray using the solar tile candidates. At 160 body and head sites over 300 poses, **22 of 22** visible, lit releases recovered the full reference on the first clear frame. Site 146 received zero red at frame 174 against 0.23043 with the glider removed from sunlight. Frame 175 gave 0.23030 in both runs. A zero baseline is ineligible.

Across 301 poses, 108,360 two-sided section probes had zero misses. The maximum insertion error was 0.00144 mm. The 54,180 oblique rays included 3,851 multiple-interval paths and differed from the double-precision interval reference by at most 0.00171 mm. Two earlier paths intersected a branch by 21.4 and 11.5 mm. Moving the return inboard left 24.55 mm minimum sampled clearance between the spars and fixed sweeps. These probes do not certify continuous collision freedom.

Both WGSL files and all six scene variants passed offline validation. Six deterministic passes use at most five storage buffers including controls, 0 B workgroup memory and zero species tokens under the V04 scan. The five runtime files total 201,158 B, including 139,984 B of binary inputs. Transient tables occupy 66,761,632 B excluding live controls and presentation. See [preflight](PLAN.md) and [hashes and raw counts](metrics_k02.json).

## Reproduce from the checkout root

```bash
K=out/campaign_12h_continuum_frontier/epoch_5/K02_membrane_flight
target/lab/loft wgsl-check --forbid-holes --json "$K/flight.wgsl" "$K/stdlib/continuum/membrane.wgsl"
target/lab/loft check --offline --json "$K/k02_membrane_flight.loft"
bash "$K/cpu.sh" verify.py
```

## Orchestrator only · Apple M4 Metal

```bash
K=out/campaign_12h_continuum_frontier/epoch_5/K02_membrane_flight
bash "$K/metal.sh" capture
bash "$K/metal.sh" profile
```

[Exact commands and scorer](metal.sh) save arguments, input hashes, lossless repeats, host reports and raw timestamps under separate `metal/capture.*` and `metal/profile.*` directories. Capture uses `--live` at zero seconds. The moving run interleaves the crossing and reverse for three blocks each with `--zero-contention`, det-only f32, immediate timestamps, 30 warmups and 300 advancing frames. Compare the larger of the two median rank-285 frame spans against 12 ms. Missing exclusivity, timestamps, load controls or valid replay leave the gate open.

For a single native capture and one timing block from the checkout root, use the following commands. The script above runs the full set.

```bash
export WGPU_BACKEND=metal PATH="$HOME/.local/bin:$PATH"
K=out/campaign_12h_continuum_frontier/epoch_5/K02_membrane_flight
scene="$K/k02_membrane_flight.loft"
mkdir -p "$K/metal" "$K/.cache"
dest=$(mktemp -d "$PWD/$K/metal/block.XXXXXX")
tools/gpu_lock.sh --gpu-share --cpu-cores 1 -- env HOME="$dest" TMPDIR="$PWD/$K/.cache" \
  target/lab/loft render "$scene" --size 1536x1024 --precision f32 --variant det-only --time 0 \
  --live clay=0 --live phase=.5 --live sun_angle=0 --live unfurl=1 --out "$dest/hero.png"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$dest/host.json" -- \
  env HOME="$dest" TMPDIR="$PWD/$K/.cache" target/lab/loft profile "$scene" \
  --size 1536x1024 --precision f32 --variant det-only --timestamps immediate --warmup 30 --frames 300 \
  --set clay=0 --set phase=.5 --set sun_angle=0 --set unfurl=1 --json "$dest/trace.json"
```
