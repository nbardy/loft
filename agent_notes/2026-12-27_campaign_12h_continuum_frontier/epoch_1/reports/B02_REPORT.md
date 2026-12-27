# B02 · Ordered transport on Groom v5

**The CPU checks pass. Device Gate B remains open.** No GPU commands ran in this lane. The 3.92 ms figure is the H01 allocation, with 0.08 ms of headroom to the whole-groom ceiling. There is no measured speedup.

[Four-panel scene](fiber_transport.loft) · [CPU proof sheet](b02_fiber_transport_proof.webp) · [Measurements](metrics_b02.json) · [Pre-run predictions](DESIGN.md)

## Measurements

| Gate | CPU or static result | Criterion |
|---|---|---|
| Silver-first minus dark-first ΔY | +0.0389784, 0.790% relative error | Within 5% of +0.038673 |
| Moving exterior opacity MAE | 0.09677% pooled, 0.15747% worst style and time | <1% |
| Retained geometry | 573,172 of 573,172 M12 links, 0 missing swept mask bits | 0 lost spans |
| Dense receiver coverage | 0 zero-alpha samples in 437,616 tests | 0 holes |
| Graded 10–90% width | 3.9212 mm accumulated, 4.8672 mm per root | 2–6 mm |
| White furnace | Maximum reflection plus transmission including ballistic 1.000000 | ≤1 |
| Static | 3 WGSL files, 6 Loft scenes, 40/40 deterministic passes, peak 6 declared storage buffers, 0 B shared, 0 shader species tokens | ≤7 storage buffers including live parameters |
| Whole groom | Open on M4 Metal | ≤4.00 ms |

The [offline checks](checks/) include the standalone shots, the four-way showcase and the reversal probe. Both ablations are live parameters in the same schedules. [The verifier](verify_b02_groom.py) independently audits every saved tile page against the swept bound in double precision. All 118 spans with no candidate remain in the span table. Four wave tips and 114 lock segments stay outside the registered camera even at maximum displacement.

The three poses use times 0, 0.41 and 1.09 s. Each style uses a fixed seeded sample of 4,096 pixels drawn from its swept exterior. The score compares 128 against 2,048 staggered subrays on the union of occupied pixels at each time. It measures integration error under motion. The reference shares the geometry and root model. Another 4,096 opaque receiver pixels per style test the beard, moustache, waves and locks against double precision. Worst mean absolute difference there was 0.00000763. The dense test exhausts the registered M12 scalp selectors at all three times.

| Full arm, 1024² | Occupied columns at rest | Replayed | Peak root events | Minimum dense α across motion |
|---|---:|---:|---:|---:|
| Elba | 158,766 | 78,826 (49.65%) | 171 | 82.08% |
| Fair | 138,525 | 83,979 (60.62%) | 157 | 73.89% |
| Heroine | 349,476 | 222,311 (63.61%) | 127 | 81.35% |
| Uruk-hai | 107,107 | 87,363 (81.57%) | 131 | 6.20% |

**Coverage counts any nonzero opacity.** The weakest Uruk-hai pixel transmits 93.80% of the background, even though mean dense opacity stays above 97.70%. Inspect that scalp in motion. The [first run](checks/pre_fix.json) had 1,073 holes. The [root trace](checks/crown_before.log) showed Elba root 26,211 at (455, 204) had a 3.03 px fitted support reduced to 0.56 px by strand taper. Preserving the spacing between anchored fibers fixed the holes using identical masks. No screen repair is applied.

The 3.9212 mm result measures B01's seeded offset comb with the live grading function, 7–35 µm radii and 128 samples per pixel. All 67,584 dense comb subrays were covered. The 4.8672 mm result measures the raw occupancy curve at actual authored roots in each style. The portrait crops show matched image-plane projections, with a 4 mm scale bar. Neither width is a fit to a photographed edge. Beard crops reorder the two optical beds at fixed per-pixel material depths and light, separately from the Gaussian oracle test.

The [shader tests](shader_test.py) translate the production WGSL `resolve` entry, its callees and the probe's `seed` to NumPy operations. The ΔY above comes from the two texture stores before conversion to rgba16f. Each pixel gets five unsorted hits in one slab, with total silver and dark optical depths 2 and 1. The single-collision control gives +0.0085063. A second fixture exercises four pages, depth ties, one duplicate and seven sort windows. Its status records 98 span visits, 97 root events and all 97 replayed. In a third fixture 17 roots cover the same 64 of 128 subrays. The expected opacity is ½(1−0.875¹⁷), including the rescan. Moving the opaque receiver in front rejects every event. The shader tests do not simulate Metal fusion, driver scheduling or synchronization.

Across 228 panel and 78 disc lookups, maximum absolute differences against a separate double-precision interpolation were 7.33×10⁻⁹ and 5.37×10⁻⁸. Four replay cases agreed with the double-precision version of the same two-port model within 3.50×10⁻⁷. These errors measure implementation agreement. They do not establish the accuracy of arbitrary layer sequences against Monte Carlo.

**Resolve is the main timing risk.** The counts above are derived from full CPU columns at rest. Replay is frequent. The largest column needs eleven traversals of a 16-event window. The 128 exterior accumulators, private sort storage and divergent rescans must all be included in the device budget. The harness below measures them together.

## Runtime contract

The four 1024² profiling scenes are [Elba](b02_elba_groom.loft), [Fair](b02_fair_groom.loft), [Heroine](b02_waves_groom.loft) and [Uruk-hai](b02_locks_groom.loft). The showcase repeats all four schedules and presents them in reading order at 2048². Render at the native square sizes for 1:1 comparisons. All five scenes expose `scatter_on` and `vellus_on`, default 1. Zero disables later collisions or grading independently. `white_panel=1` switches hair to B01's unit-peak, front Gaussian for diagnostics. The carrier retains its studio exposure.

This is live fiber animation over frozen opaque M12 seats. The camera and opaque geometry stay fixed. [carrier.py](carrier.py) rasterizes the actual M12 fine body, garment, face materials, scalp and two opaque shadow maps on CPU. The resulting hair-free RGBZ plate is an illustrative receiver. It does not claim full A02 skin shading, live actor deformation or a hair shadow cast onto the skin. The time-dependent roots, intersections, ordered transport and final composite run in [b02_fiber_transport.wgsl](b02_fiber_transport.wgsl). Do not move a camera or change the carrier under the swept directory. Repack geometry, carrier and shadows together for such changes.

### Coverage and sorting

* [prepare.py](prepare.py) matches all M12 links to their low-half root ID and knot index. It preserves the barycentric binding and repacks each pose into its registered camera coordinates. The high half of Link.x never determines a hit. An 8×8 tile shares 32-span pages ordered by root and knot. Each page has 64 per-pixel bitsets and 32 IDs. The support bound is the larger endpoint radius plus 1.04 times the larger wind displacement amplitude plus 0.69 px. The largest transverse displacement is at most the amplitude and the extreme lattice point is 0.663 px from center. No bin atomics or workgroup memory are necessary.
* Bind once per root. The original B3 scalp chart supplies signed depth relative to the cut. The graded band is centered 3 mm inside the original guide boundary so existing edge guides reach the sparse end. Each constituent radius goes from 7 to 35 µm. The edge strands have multiplicity one. Free M12 bundles scale with the same radius ratio. Taper uses normalized arclength. The wind envelope is zero at the seat and rises to at most 2 mm. Four-knot fitted scalp chords stay fixed, measure signed distance at their parent face centroid and add the graded physical radius to their anchored core spacing. Disabling grading uses the mature diameter and full root occupancy, preserving tip taper.
* The deep pass tests the actual opaque maps for key and rim. There is no legacy hair attenuation, ad hoc bounce or prelight shoulder. The angle pass evaluates one tangent per span shared by every pixel, using 32 directed azimuth bins and linear interpolation in tangent elevation sine between seven camera rows. Values beyond ±0.8 use the extreme row.
* Reduce overlapping knots to one event per root using the closest valid interpolated depth and maximum marginal optical depth. The opaque case uses M12 analytic footprint and near-cap clipping. At the silhouette the exact 8×16 staggered masks are ORed per root before multiplying transmittance per subray. A centerline through a packet has projected optical thickness max(1, diameter in pixels). The area and occupancy weight p gives marginal transmission (1−p)+p exp(−thickness). This closure approximates spatial density within a tuft.
* Sort the actual events by 4 mm slab, then depth, then root. The first 16 live in private scratch. A larger column rescans the entire retained directory using the last accepted key as an exclusive lower bound. No opacity exit. Only adjacent matching optical codes merge. Per-pixel Status holds candidate visits on the first traversal, distinct accepted events, flags (bit 0 replay, bit 1 scratch overflow), and replayed event count.

### Lighting and full replay

The immutable [B01 table](../B01_volumetric_fiber_scattering/tables/b01_dual_scatter_luts.bin) provides the panel samples, optical depth axes and normal reflection/transmission moments. The angular response for a different source cannot be obtained by just scaling a Gaussian. [discs.py](discs.py) reintegrates the B01 paths against the A01/A02 camera-relative key and rim discs, slopes 0.415 and 0.39, plus the two halves of the sky. For the backlight study all four views use Elba's lamp directions, the same camera-relative sky, and 4× rim power. The additional 2,322,432-byte table is charged to each standalone scene. See [disc measurements](discs.json). Withheld tilt rows gave 7.24% relative RMS error compared with 32.12% using a projected normal view. At optical depths 0.78 and 1.35, relative RMS error was 2.97%. These are interpolation tests against the angular solver.

[The optical kernel](b02_optics.wgsl) addresses one of six ordered B01 pairs per supported column. Singleton odd materials occupy the far axis with near depth zero. The first hit supplies the local light frame on the supported route. An unsupported pair, a third run, a run over four optical units or a sort overflow routes the **whole** column to ordered replay. Every run uses its own front tangent. Thick runs are partitioned into depth-four chunks and the final remainder. Replay uses scalar RGB two-port adding on the B01 normal moments. It is an approximation to the full angular matrix replay in B01. No tail material is averaged.

For prefix reverse reflectance Q and transmission T, a new homogeneous layer with R and U gives denominator D = 1 − QR, new reverse reflectance R + U²Q/D and transmission TU/D. D sums interface returns. With front and back white responses R and U minus the unscattered atom, the replay recurrence reproduces the composed reflection plus transmission minus the product of the two ballistic atoms. Single-event mode separately propagates the attenuated first collision. On the interior the output is premultiplied scatter + exp(−Στ) times background. On the exterior the conditional response uses the explicitly integrated opacity and its complement. The sole display transform is Reinhard, followed by the output transfer function.

## Reproduction

Run from the repository root. The local wrapper keeps uv, Python and lock state in the lane, takes the host light lock and runs `~/.local/bin/agent-build --light --cpu-cores 1 -- uv run --no-project --with numpy --with scipy --with pillow python -B`. The first three commands inside the subshell regenerate the shipped tables. The verifier runs the two Loft checks and rebuilds the metrics and proof.

```sh
D=out/campaign_12h_continuum_frontier/epoch_1/B02_live_groom_dual_scatter
(
  set -eu
  cd "$D"
  ./cpu.sh carrier.py
  ./cpu.sh discs.py
  ./cpu.sh prepare.py
  ./cpu.sh verify_b02_groom.py
)
```

### Orchestrator only · Apple M4 Metal

Use an exclusive block. All paths below are relative to the repository root. The timing arm uses `--set` because the profile command compiles scene defaults. The render arm uses live parameters. The time argument is seconds. Additional motion frames use the same poses as the CPU check.

[The reversal probe](b02_reversal_probe.loft) runs the production resolve with a five-root fixture on two pixels in a shared tile. Both material orders are unsorted within one slab. Green requires five spans, five events, no replay, equal opacity within 0.001 of 1−exp(−3) and ΔY within 5% of +0.038673. The scatter-off negative control must turn red. Inspect both independently of the timing score.

```sh
set -eu
D=out/campaign_12h_continuum_frontier/epoch_1/B02_live_groom_dual_scatter
O="$D/renders"
mkdir -p "$O"
tools/gpu_lock.sh target/lab/loft render "$D/b02_reversal_probe.loft" --size 64x64 --out "$O/probe.png"
tools/gpu_lock.sh target/lab/loft render "$D/b02_reversal_probe.loft" --size 64x64 \
  --live scatter_on=0 --out "$O/probe_negative.png"
for t in 0 0.41 1.09
do
  tools/gpu_lock.sh target/lab/loft render "$D/fiber_transport.loft" \
    --size 2048x2048 --time "$t" --out "$O/showcase_$t.webp"
done
for style in elba fair waves locks
do
  scene="$D/b02_${style}_groom.loft"
  for arm in on single off
  do
    s=1
    v=1
    if [ "$arm" = single ]; then s=0; fi
    if [ "$arm" = off ]; then v=0; fi
    tools/gpu_lock.sh target/lab/loft render "$scene" --size 1024x1024 --time 0 \
      --live "scatter_on=$s" --live "vellus_on=$v" --out "$O/${style}_$arm.webp"
    for block in 1 2 3
    do
      tools/gpu_lock.sh --heavy target/lab/loft profile "$scene" --size 1024x1024 \
        --set "scatter_on=$s" --set "vellus_on=$v" --timestamps immediate \
        --warmup 30 --frames 300 --json "$O/${style}_${arm}_$block.json"
    done
  done
done
"$D/cpu.sh" score_metal.py
```

[score_metal.py](score_metal.py) rejects contended, unmatched or incomplete blocks. Rerun any discarded block on the exclusive host. Each block uses sample 285 in sorted order. The reported p95 is the median of the three ranks. Use latest end minus earliest start for elapsed frame time. Report pass timestamp spans separately and charge presentation to resolve. The score includes replay, with no borrowed timing credit from M12. The limits are bind 0.74 ms, deep 1.03 ms, prelight 0.35 ms, resolve including presentation 1.80 ms and whole elapsed 4.00 ms. The four-panel layout is for inspection only. GPU numerical equivalence and moving device coverage require separate readback before promotion.

