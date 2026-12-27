# B03 · Ordered dual scattering and gravity-draped hair

**CPU and source gates passed. M4 Metal timing and device images remain open.** This lane ran no GPU commands. The [proof sheet](b03_ordered_groom_proof.webp) compares registered B02 and B03 CPU portraits with the same exposure and crop. [Metrics](metrics_b03.json) separate replay evidence from the device result, currently null. [Predictions](DESIGN.md) precede scoring.

Heroine's two elevated lobes fall into a closer part and longer hanging sections. The brows have visible individual strokes again. Fair's crop now hugs the head and the front edge thins toward skin. Elba has a deeper brown crown and retains the mixed silver jaw. The part still has a strong directional color split on Heroine, and Fair's upper outline is smoother than the original choppy cut. These four scenes reuse B02's fixed M12 camera and receiver. Only the groom moves.

| Test | CPU result | Gate |
|---|---:|---:|
| Silver over dark ΔY against +0.038673 | +0.03897837, 0.790% error | ≤1.5% |
| After rgba16f probe storage | +0.03898250, 0.800% error | ≤1.5% |
| Direct-only negative control | +0.00850631 | outside tolerance |
| Maximum cut vs uncut absolute linear channel error | 9.97802 × 10⁻⁵ | ≤10⁻⁴ |
| Moving exterior opacity MAE, weighted / worst frame | 0.1243% / 0.2383% | <1% |
| Lost source spans | 0 / 573,172 | 0 |
| Missing visible candidates | 0 / 25,805,833 | 0 |
| Zero-alpha dense samples | 0 / 437,616 | 0 |
| Graded comb, 10% to 90% | 3.9212 mm | 2–6 mm |
| Fair free guide clearance p95 | 6.936 → 0.478 mm | ≤1 mm |
| Heroine free guide clearance p95 | 5.486 → 0.332 mm | ≤1 mm |
| Scalp centerline crossings | 0 / 260,312 links | 0 |
| White furnace maximum R + U | 1.000000 | ≤1.00 |
| Directory walks / rescans | 1 / 0 | 1 / 0 |
| Loft static checks | 3 WGSL files, 6 scenes, 40/40 deterministic passes | all |
| Declared storage buffers per stage / shared bytes | 6 maximum, 7 including live scalars / 0 B | ≤7 / 0 B |
| Whole groom, all four styles | OPEN | ≤3.8 ms |
| Resolve reduction and end-to-end speedup | OPEN | ≥15× |

The reversal fixture routes two five-root permutations through the production sorter and LUT. `shader_test.py` translates the exercised WGSL subset for CPU execution. The independent vectorized replay sorts full actual columns and computes the earliest possible release under the unread bounds. The 8,192 backlit stacks cover 528,384 runs, lengths 1–128, HDR receivers up to 7.953, and individual depths up to 23.987. The first certified stop occurred in 6,761 stacks, with median 13 chunks. The maximum f32 backlit error was 9.97689 × 10⁻⁵ with zero bound violations. The proof's histogram and heat map use those stacks. The larger overall error comes from Heroine.

Motion samples at 0, 0.41 and 1.09 seconds compare 128 staggered subrays to 2,048 at 2,048 seeded exterior locations per style, retaining the occupied union (21,886 measurements). The dense test uses all pixels in B02's original masks at all three times. Its minimum alpha is 0.0603, so passing this test still allows thin patches. The B01 seeded comb has zero open subrays out of 67,584 in its dense zone. The independent conservative raster checks the wider ungraded spans at each time. Offscreen or fully hidden links remain in the source count.

## What the single walk saved

At time zero the four portraits together have 12,007,044 packets. Certified exits saved 1,150,271 visits (9.58%) and 1,033,875 of 4,286,058 incremental chunks (24.12%). Some stops occur during final draining and save no packets. Removing B02's repeated scans is a separate saving. These counts do not establish elapsed time.

| Style | Visits | Packets | Spans visited | Spill inserts | Stops | Stops saving packets | Chunks saved | Worst MAE |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Elba | 1,908,114 | 2,305,162 | 2,627,980 | 277,939 | 39,316 | 36,449 | 398,475 | 0.152% |
| Fair | 864,593 | 1,167,022 | 1,258,824 | 160,274 | 40,213 | 35,260 | 249,148 | 0.238% |
| Heroine | 5,709,500 | 5,933,649 | 4,042,572 | 310,883 | 31,386 | 26,954 | 189,386 | 0.082% |
| Uruk | 2,374,566 | 2,601,211 | 2,424,581 | 401,449 | 27,975 | 24,350 | 196,866 | 0.049% |

| Packets per column | Pixels | Visits | Span visits | Spills | Stops | Logical input MiB | Spill payload MiB |
|---|---:|---:|---:|---:|---:|---:|---:|
| interior 1–8 | 186,620 | 623,319 | 706,287 | 30,305 | 3,942 | 47.86 | 0.35 |
| interior 9–32 | 177,673 | 2,372,614 | 2,677,375 | 318,273 | 115,051 | 181.52 | 3.64 |
| interior 33+ | 36,839 | 1,211,350 | 915,796 | 100,646 | 19,897 | 65.14 | 1.15 |
| exterior 1–8 | 60,411 | 210,726 | 217,729 | 5,383 | 0 | 14.90 | 0.06 |
| exterior 9–32 | 65,854 | 1,233,325 | 1,137,621 | 106,533 | 0 | 78.84 | 1.22 |
| exterior 33+ | 80,725 | 5,205,439 | 4,699,149 | 589,405 | 0 | 326.53 | 6.75 |

The per-style density splits are in `styles.*.full.by_density`. The byte model charges 8 bytes per visited packet, 64 per phase-accepted span and 12 per spill insert. These are logical payloads. Header reads, queue shifts, mask traffic, lookups and cache behavior affect device bandwidth. Heroine still visits 5.71 million packets and Uruk still needs many exterior folds. Both are timing risks. The largest binding is 69.08 MiB and the showcase declares 500.19 MiB of tables.

For active dispatch lane i, `Tiles[4 + 4*i]` holds pixel ID in the low 20 bits and density in the high 12. `WorkOut[4*i + 0..3]` stores (packets, spans), (emitted roots, spill inserts), (partial masks, 14-bit chunks, replay bit, stop bit), and the f32 bit pattern of the full-mask transmission. Pairs use low then high 16 bits. Exterior lanes come first. The shader counters are available for orchestrator readback. The figures here come from CPU reconstruction.

## How the stream stays ordered

The [H02 directions](../../consults/H02_EPOCH2_REFLECT_PRUNE_20_LANES.md) supply the stopping theorem and ordering rule. [B01](../../epoch_1/B01_volumetric_fiber_scattering/REPORT.md) supplies the ordered response table and MC reference. [B02](../../epoch_1/B02_live_groom_dual_scatter/REPORT.md) supplies the registered bodies, depth and radiance receivers, shadow maps, emitter quadrature and two-port model. B03 changes the geometry, interval packing, work distribution, appearance and replay.

* **Pack once for the registered camera.** `packing.py` expands swept 8×8 tiles into per-pixel lists. The largest possible radius, wind, pixel footprint, depth at the clamped projection and possible protruding cap all enter the conservative bounds. The near margin includes 0.551 times the wind amplitude in mm and 0.003 mm. Each 8-byte packet contains a lower depth bound, first span, contiguous span count and eight wind phase bits. The sector support radius adds 0.397 times the amplitude, above π/8. At large absolute times the shader uses every sector. Changing the camera, body or motion law requires refitting.
* **Stream once.** A packet reduces all candidate knots of one root to a single event. It unions exterior masks, takes the maximum optical depth and chooses the nearest actual span. The register head emits only for actual depth strictly less than the next unread bound. Equality waits. Span indices increase with root ID, making the secondary key deterministic. Insert other hits in descending order in a per-column storage slice. A closed-interval sweep counts starts before ends on ties and reserves maximum overlap minus the register head. Neither a fixed event limit nor a second directory walk is required. Insertion shifts cost up to the length of the occupied slice.
* **Preserve order through transport.** Keep the current run and at most one completed run. One run or a supported ordered pair up to four optical units per run uses the B01 LUT, including the reverse 5→4 record. A third run, unsupported pair or excess depth transfers the held data once into the incremental two-port fold. Each run uses its first span's angular frame. The long-stack model inherits the B02 approximation. The truncation test measures error against that same model with stopping disabled.
* **Separate coverage.** Interior columns use the analytic footprint. Exterior columns retain all 128 correlated positions. Full masks multiply one scalar. Each partial mask and its transmission occupy five words. Eight lanes integrate 16 subrays each from that compact list. Finish combines the eight sums with the conditional hair color and background. This second dispatch never touches the packet array. There is no private 128-element accumulator. The probe checks duplicate knots and 97 tied events with 96 spill entries.
* **Protect the face.** Regions 7–9 use the original Groom v5 radii, pigmented R, TT and TRT lobes, and front-to-back surface alpha over the volume. A potential surface event disables early exit for the column. Minimum melanin is 0.46 for brows and 0.80 for lashes. The surface layer is intentionally prioritized in this fixed view. Elba's crown uses the dark pair with a linear source multiplier of (0.83, 0.46, 0.32). The silver jaw pair and panel reference are unchanged. Heroine's fine bundles use a 52% angular ensemble within the same material and optical-depth record. Dense support chords borrow comb direction from twelve nearby guides.

## Stopping certificate

For a chunk with reflection R, transmission U, forward source F and backward source B, let D = 1 − QR and H = exp(−d). Starting with Q = f = b = 0 and T = h = 1, update all channels from the old prefix.

```text
f' = f + T² F / D                  b' = (b U + h (B + H Q F)) / D
Q' = min(1, R + U² Q / D)          T' = min(T, T U / D)           h' = h H
```

Nonnegative ports with R + U ≤ 1 and Q ≤ 1 imply U / D ≤ 1. Thus b's prior contribution cannot grow, T and h never increase, and D ≥ 1 − r. Summing the remaining positive increments bounds the absolute error of returning f in each linear channel by

```text
b + h L_bg + ((T² + h) S_f + h S_b) / (1 − r).
```

For n possible chunks, S_f = n (1.657, 1.397, 0.974), S_b = n (1.199, 1.556, 2.075) and r = (0.361, 0.342, 0.300). The verifier checks all 216 records for passivity and all 55 homogeneous records at 224 angles plus the panel for the source bounds. Transmission-space interpolation is convex. The direct and complete lamp banks are stored separately as f32 to avoid half decoding in the directional lookup.

The remaining packet budget counts every unemitted packet including queued events, with a factor of ceil(max(1, maximum diameter + 0.001) / 4). It adds each pending run remainder and any entering event that has yet to be inserted. This overcounts misses safely. The shader tests every completed chunk, including chunks within one long run. It doubles the T² term to allow positive-add rounding, multiplies the result by 1.001 and adds 10⁻⁷. It stops immediately when passivity holds, h < 10⁻⁴ and **all three** guarded bounds are below 10⁻⁴. Direct-only, protected and exterior columns always finish. This is a transport bound before rgba16f storage. Display quantization and Metal arithmetic require separate device comparisons.

## Hairline geometry

`rods.py` fixes the barycentric scalp seats. It builds a combed intrinsic tangent field d, then represents every physical segment by its inherited length ℓ and unit tangent t. The objective in mm, up to a constant, is

```text
½ Σ |Δ(t − d)|² / mean_adjacent_length + Σ ℓ y_midpoint / L³
L = 44 mm for chains longer than 90 mm, 21 mm otherwise.
```

The first tangent and seated root region constrain the fit. Eight red-black tangent sweeps minimize the local quadratic on the sphere. A line search accepts an energy decrease only if every moved link clears the posed fine triangles. Short support chords undergo contact correction. The result is a feasible local fit. The first 10 mm stay close to the scalp, emergence narrows toward the grade boundary, and the free ends taper. Authored wind bends the free lengths after the static fit. A swept contact test pins 121 Fair and 3,054 Heroine segment envelopes. Inextensibility is measured on the packed rest guides. Contact refers to guide centerlines with the intended root contact excluded. The lateral footprint of a bundle represents many fibers.

Forehead selection uses posed z ≥ 70 mm, y ≥ 330 mm and signed cut coordinate < 14 mm. Sample every 0.5 mm along the first 10 mm, including short tips once. The packed data retain exact root offsets and maximum rest length error of 0.0000215 mm. The clearance statistics cover 800 Fair and 1,068 Heroine free guides. Including support chords, p95 of per-guide maximum clearance is 0.579 and 0.494 mm respectively. The maximum height above the highest mesh vertex falls from 39.01 to 6.93 mm for Fair and 18.68 to 5.08 mm for Heroine.

## Reproduction

The [showcase](b03_showcase.loft) reads left to right, top to bottom as Elba, Fair, Heroine and Uruk. All scenes use strictly alphabetical live parameters. The default portrait enables `early_exit_on`, `scatter_on`, and `vellus_on`. Setting them to zero gives the uncut, single-scattering and ungraded controls respectively. The [probe](b03_reversal_probe.loft) enables `white_panel` by default. The code contains no species tokens in authored WGSL, no Loft line comments and no shared workgroup memory.

From the repository root, the complete CPU regeneration and verification sequence is below. `cpu.sh` runs each Python process through the one-core light slot with uv, NumPy, SciPy and Pillow. The proof uses the existing B02 lossless before images and macOS system fonts. The final step runs both Loft checks, validates table sizes and writes [raw check results](checks/), [metrics](metrics_b03.json) and the proof. The two explicit Loft commands allow static checks alone.

```bash
D=out/campaign_12h_continuum_frontier/epoch_2/B03_ordered_groom
"$D/cpu.sh" rods.py
"$D/cpu.sh" packing.py
"$D/cpu.sh" verify_b03_groom.py
target/lab/loft wgsl-check --forbid-holes --json "$D"/*.wgsl
for scene in "$D"/*.loft; do
  target/lab/loft check --offline --json "$scene"
done
```

## Orchestrator only · Apple M4 Metal

Run `bash out/campaign_12h_continuum_frontier/epoch_2/B03_ordered_groom/metal_commands.sh` from the repository root. The exact [script](metal_commands.sh) follows. Only the four 1024² portraits are timing candidates. The 2048² quartet is a visual check. Require green for the reversal fixture, red for single scattering. Preserve the PNG pairs for device pixel differences.

Use exclusive Apple M4 Metal. Reject contaminated blocks and repeat those blocks. Each revision gets three moving 300-frame blocks per style, with 30 warmups per block. Use the median of the three sorted sample-285 values. For every frame compute earliest start to latest finish over all five executed passes. B03 fuses the two lamp depth tests into prelight. Include bind, prelight, resolve, exterior coverage and finish. The scorer also sums per-pass query durations before ranking and reports resolve plus coverage separately. Overlapping queries can make the sum larger than elapsed time.

The audit's Elba 55.644 ms minimum came from a contended trace. It defines a nominal target of **3.7096 ms** for 15×. It cannot establish a measured ratio. H02's historical 0.613 ms allowance for Elba bind and lighting would leave 3.187 ms for everything else. The [scorer](score_metal.py) validates timestamps, block identities, motion sequence, precision and shader agreement, and writes `metal/scores.json`. It reports both matched whole-to-whole and resolve-to-resolve ratios. For acceptance it requires ≤3.8 ms whole, ≤3.7096 ms nominal, and ≥15× from matched B02 resolve to B03 whole for each style. It compares the three lossless display pairs separately from the linear CPU bound. The scorer passed a synthetic timing fixture and rejected the historic contended block. Live performance and device agreement still await the orchestrator.

```bash
#!/bin/bash
# Orchestrator only. Run from the Loft repository root.
set -euo pipefail
D=out/campaign_12h_continuum_frontier/epoch_2/B03_ordered_groom
B02=out/campaign_12h_continuum_frontier/epoch_1/B02_live_groom_dual_scatter
O="$D/metal"
mkdir -p "$O"
tools/gpu_lock.sh target/lab/loft render "$D/b03_reversal_probe.loft" --size 64x64 --out "$O/probe.png"
tools/gpu_lock.sh target/lab/loft render "$D/b03_reversal_probe.loft" --size 64x64 \
  --live scatter_on=0 --out "$O/negative.png"
for t in 0 0.41 1.09; do
  tools/gpu_lock.sh target/lab/loft render "$D/b03_showcase.loft" --size 2048x2048 --time "$t" \
    --out "$O/showcase_$t.webp"
done
for style in elba fair heroine uruk; do
  scene="$D/b03_${style}_groom.loft"
  previous="$style"
  case "$style" in
    heroine) previous=waves ;;
    uruk) previous=locks ;;
  esac
  for arm in on uncut single ungraded; do
    early=1
    scatter=1
    vellus=1
    case "$arm" in
      uncut) early=0 ;;
      single) scatter=0 ;;
      ungraded) vellus=0 ;;
    esac
    for t in 0 0.41 1.09; do
      tools/gpu_lock.sh target/lab/loft render "$scene" --size 1024x1024 --time "$t" \
        --live "early_exit_on=$early" --live "scatter_on=$scatter" --live "vellus_on=$vellus" \
        --out "$O/${style}_${arm}_$t.png"
    done
  done
  for block in 1 2 3; do
    tools/gpu_lock.sh --heavy target/lab/loft profile "$scene" --size 1024x1024 \
      --set early_exit_on=1 --set scatter_on=1 --set vellus_on=1 --set white_panel=0 \
      --variant det-only --timestamps immediate --warmup 30 --frames 300 \
      --json "$O/${style}_$block.json"
    tools/gpu_lock.sh --heavy target/lab/loft profile "$B02/b02_${previous}_groom.loft" --size 1024x1024 \
      --set scatter_on=1 --set vellus_on=1 --set white_panel=0 \
      --variant det-only --timestamps immediate --warmup 30 --frames 300 \
      --json "$O/${style}_b02_$block.json"
  done
done
"$D/cpu.sh" score_metal.py
```
