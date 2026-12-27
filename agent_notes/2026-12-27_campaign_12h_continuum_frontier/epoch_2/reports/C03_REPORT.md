# C03 · Skin under load

[Matched C02 and C03 proof](c03_loaded_skin_proof.webp) · [Measurements and hashes](metrics_c03.json) · [Pose and clay grid](cpu_grid.webp) · [G03 contour plot](sculpt_contours.webp)

**Hold promotion.** The CPU and offline checks passed 28 of 29 gates. The pinned solution removes 6.347 mm at the cheek and 3.293 mm at the jaw. A fixed neck edge leaves **14.028 mm** of projected jaw excess. The full 17.32 mm request cannot be met under those pins. The 6 ms portraits, 4.5 ms F03 actor, device agreement and 7.8/10 blind score remain unmeasured. This lane ran single-core CPU rasterization and offline Loft validation only.

[![Matched C02 and C03 portraits with details of the jaw, shoulder, brow and chalk](preview.webp)](c03_loaded_skin_proof.webp)

## Measured outcomes

| H03 check | C02 | C03 |
|---|---:|---:|
| Projected cheek excess in fitted view | 6.353 mm | 0.006 mm |
| Projected jaw excess in fitted view | 17.321 mm | 14.028 mm at the weld limit |
| Brow / cheek fold depth | 1.3367 / 1.2216 mm | 1.3439 / 1.2132 mm |
| Lit log-chroma RMS above 10 mm | 0.17051 | 0.05731, down 66.4% |
| Shoulder straight-run p95 | 51.89 mm | 20.09 mm, down 61.28% |
| Rooted length / near-square junctions | 100% / 507 | 100% / 411 |
| Shoulder-to-face pitch | 3.087× | 3.143× |
| Serration on the grazing jaw, RMS display Y | 5.134 | 1.503 |
| Lower palm departure from a straight line, RMS | 0.393 mm | 3.579 mm |
| Small enclosed chalk holes | 922 | 79 |
| Subnasal chalk on 54,491 probes | 0% | 0% |
| Median bare Y in the 1024² portrait | 67.64 | 67.56 |

The proof compares both table sets with the C02 lens, pose, key, sky, exposure and display transfer. Each detail uses the same rectangle in both lossless CPU rasters. [Rectangles](plate_metrics.json) are in original 1024² pixels. The fitted G03 measurements use a separate view. All saved plates use WebP quality 95. The CPU witness evaluates the complete narrowed face lists, without the GPU group shortcut. The separate [float32 check](seam_and_cull.json) exercises that shortcut. Triangle coverage, derivative lanes, half-target rounding and the 342-pixel CPU grid rows can differ on Metal.

## Mordor Orc

[Portrait](cpu_mordor_orc.webp) · [Sculpt and contact certificate](SCULPT.md) · [Solver](sculpt.py) · [Screened field](carrier.py) · [Chroma measurements](chroma_metrics.json)

The solver minimizes the two contour residuals plus 0.001 times the squared mass-weighted surface Laplacian. The active set includes all crossings at each registered elevation. At a fixed displacement direction each crossing has a two-weight Jacobian. Recomputing the displaced envelope after packing changed the prediction by less than 0.000015 mm. The same narrowing signs survived a half snarl at 16° turn plus 19° camera, with shifts of −0.929 and −0.568 mm. That is an independent geometric view of the same mesh. G03 supplies one reference photograph.

The vertex pair 23005–23006 lies on both the dressed neck weld and the measured jaw row. Its projection alone establishes the lower bound on the maximum crossing. The result is within 0.000004 mm of this bound. The 194 weld, 1,276 lip and 4,050 lid vertices have zero base and displaced motion relative to C02. The 1,608 inherited internal contact pairs persist. No new contacts or flips appeared at the three poses or on the refined exterior. The four declared local sweeps separated all 119,800 candidate spans. Full jaw correction would require changing the dressed join or revisiting the contour definition.

The glabellar phase bends along the orbital arcs. Among the 4,852 changed loaded triangles, the 10th, 50th and 90th percentiles of local wavelength relative to C02 are 0.841, 1.011 and 1.182. The 600 matched profiles in each region differ from the specified fold depths by +0.51% and −0.72%. Several vertical ridges remain visible in the neutral control.

The new tissue source combines pose-local edge compression, fold load, thin orbital and temporal regions, and two vessel paths. On the indexed exterior the discrete screened equation is `(M + ℓ²K)c = Ms`. M is lumped area, K is the triangle stiffness matrix and ℓ is 4.8 mm. Natural boundaries carry zero flux. The largest relative residual was 1.48 × 10⁻¹⁴ before packing and 2.07 × 10⁻⁶ in the stored field. All three poses use the spare amplitude-gradient word, costing no extra table fetch.

The [spectral check](replay.py) uses the common 613,037 visible exterior samples with lip weight below 0.05 and geometric normal z above 0.15. It subtracts the weighted mean of log R/G and log B/G, tapers the mask over 12 pixels and integrates both Fourier powers for 0 < f < 0.1 cycles/mm at 206/1024 mm per pixel. Exposure gain stays at one.

| Signal | C02 | C03 | Reduction |
|---|---:|---:|---:|
| Linear material reflectance, measured directly | 0.09327 | 0.02672 | 71.3% |
| Lit signal after robust degree-two log illumination fit | 0.09721 | 0.02836 | 70.8% |
| Lit signal with single-layer reflection | 0.17051 | 0.14429 | 15.4% |
| Final lit signal before display transfer | 0.17051 | 0.05731 | 66.4% |

**Diffusion alone leaves the colored fill visible.** The final material assigns 67% of its diffuse return the screened tissue hue at identical diffuse Y. Direct specular and the additive rim term retain the lamp colors. This is an artistic local approximation of the deeper layer. It leaves the key, sky, clay and exposure unchanged. These measurements use native CPU images and known geometry, distinct from G03’s inverse estimates on photo chips.

## Cave Troll

[Portrait](cpu_cave_troll.webp) · [Growth](organic.py) · [Packed graph](tables/c03_graph_cave_troll.npz) · [Weld and cull checks](verify.py) · [F03 motion pair](F03.md)

C02’s 1,238-site geodesic diagram supplies the bisector tangents. Both principal trunks and attached branches now respond by 25° sin(2α), with an exponential memory of 0.3 local pitch in integrated rest distance. Two halves share a birth tangent. The first hit splits the older segment once. The packed graph has 34,930 segments, one component, 511 cycles from 511 first contacts, 34,453.51 mm rooted length and zero collapsed segments or proper unwelded crossings. Repeated construction produced the same graph and float32 endpoints.

Along principal arms at rest y < 160 mm the meter launches every millimetre. It tracks the initial stress line through triangle hinges until the segment direction leaves ±10°. A launch already outside that cone scores zero. Restricting to positive runs gives 51.89 to 25.90 mm, still a 50.1% reduction. Measuring against the actual launch tangent instead gives 51.89 to 35.31 mm, a 32.0% reduction. The latter is a different criterion. Total primary shoulder length rose from 3,895.94 to 4,007.32 mm. Directional bias is still visible.

The visible serration lies partly inside a chart. The indexed pose already shares XYZ across both corner streams. C03 smooths the common normal and occlusion on the lateral jaw, assigns identical candidate addresses to both incident triangles and filters unresolved normal slopes at grazing incidence. Height and coverage stay active. The check follows a material path on both sides from the ears to the chin, plus every actual split in the UV stream. Across 148 jaw edges and 694 chart edges, 17 samples per edge gave zero position, normal, opening, occlusion, page or winner discrepancies in rest, turn and roar. The independent image statistic uses 8,322 grazing pixels in a fixed C02 corridor and the RMS of the 2×2 alternating difference divided by four. It measures the visible sawtooth separately from the weld.

The [page builder](fractures.py) narrows conservative sphere lists by separating-axis lower bounds against the triangle. The margin is 0.003 mm beyond three widths. Shared page unions leave 281,701 references, 279,856 stored, with 14 at p95 and 45 maximum. Each five-capsule box encloses the float32 endpoints, pads each side by 0.001 mm and rounds outward to 1/64 mm. The shader rejects only if squared box distance exceeds the incumbent squared normalized distance times the inflated maximum width squared. Equal scores retain the original lower ID. This fixed-point format avoids the half-unpack capability issue and the hash uses scalar kx, ky, kz.

| F03 pose sample | Original C03 sphere tests | Narrowed candidate tests | With box guard | Winner errors |
|---|---:|---:|---:|---:|
| 0 | 22,488,995 | 6,383,571 | 3,389,172 | 0 |
| 40 | 17,986,967 | 5,448,075 | 2,928,181 | 0 |
| 147 | 20,209,687 | 6,089,672 | 3,216,464 | 0 |

This compares the same new graph across all three searches. The original F03 cold count used C02’s graph. The check covers 2,127,752 active raster queries plus every segment endpoint and midpoint. Counts do not imply a timing gain. [F03](F03.md) also rejects procedural branches by a conservative depth ceiling. Including all box bytes against the cached arm gives 29,338,688 bytes, 21,440 bytes under 28 MiB. The integrated pair uses the A02 body and F03 optics. Its registration includes the C03 graph and opening endpoints, while the close portrait has a different pose and light rig.

## Uruk-hai

[Portrait](cpu_uruk_hai.webp) · [Pressure comparison](chalk_pressure.webp) · [Pressure and scar measurements](CHALK.md)

Separate heel contacts and curved finger pads release at different heights. Two trailing strokes narrow down the bridge. Contact pressure drives optical thickness. Scar banks, pore depth, signed pore curvature, flexion cracks and drag marks affect the deposit. The projected area over 35% coverage changed from 1,664 to 1,648 mm². The small-hole count uses connected enclosed holes under 1 mm² at that same diagnostic level. The neutral bare Y standard deviation fell from 5.93 to 2.58. The lit median over exterior pixels below 5% chalk is 63.43 / 75.47 / 63.48 in the close rest, turn and roar views.

Across the three portraits I also softened the eye and gum contact using posed distances, varied enamel color, darkened the limbal ring and added a small sky reflection. The teeth still have the inherited regular spacing. These close studies do not include production groom, costume or full A02 light transport.


## Playback and validation

| Scene | View | Default |
|---|---|---|
| [c03_loaded_skin.loft](c03_loaded_skin.loft) | 1536 × 1024 | Three rows of rest, turn, roar and mirrored neutral clay |
| [c03_cave_troll.loft](c03_cave_troll.loft) | 1024² | Roar |
| [c03_mordor_orc.loft](c03_mordor_orc.loft) | 1024² | Roar |
| [c03_uruk_hai.loft](c03_uruk_hai.loft) | 1024² | Roar |

The live parameters are `mode`, `pose`, `relief`. Pose −1 keeps the layout. Values 0, 1 and 2 select one of the three baked states. Relief scales from zero to one. Mode 0 keeps the layout, 1 and 2 show uniform clay under opposite keys, 3 removes detail under the reversed key, 4 isolates unpainted exterior, 5 encodes height and 6 displays coverage and secondary response. The GPU displaces the camera and shadow geometry, filters the rest-space fractures and evaluates tissue, normals, shadows and lighting each frame. Growth, pose solves and the screened field are offline.

All four local WGSL modules and four scenes passed [offline checks](checks/), with **12/12 deterministic passes**, five storage buffers per stage at peak, 0 B shared memory, zero species tokens and sorted parameters. All eight playback binaries were [byte-identical on a full rebake](checks/rebake.log). The optional F03 pair and its two linear probes add 20 deterministic passes, peaking at seven buffers and 0 B shared memory. [Integration evidence](integration/metrics.json) includes the registration and memory checks.

From the repository root, use the existing C01, C02, G03, F03 and original carrier data. The CPU wrapper sets lane-local temporary and package paths. The full measurement run writes the evidence before returning status 2 for the unmet jaw target. A different validation failure returns a separate error. The independent offline check succeeds.

```bash
L=out/campaign_12h_continuum_frontier/epoch_2/C03_loaded_skin_polish
"$L/offline.sh"
"$L/reproduce.sh"
```

[offline.sh](offline.sh) invokes `target/lab/loft wgsl-check --forbid-holes --json MODULE` and `target/lab/loft check SCENE --offline --json`. The [CPU wrapper](cpu.sh) invokes `~/.local/bin/agent-build --light --cpu-cores 1 -- uv run --no-project --with numpy --with scipy --with pillow python`. The [full replay](reproduce.sh) needs no Metal access.

## Orchestrator only · M4 Metal

These commands have **not** run here. From the Loft root, [metal.sh](metal.sh) captures the default grid, all portraits and their diagnostic arms. Its timing run rotates the three portrait scenes and the F03 motion scene over three blocks, retaining raw profiles and lock records in a new directory per invocation. [device.py](device.py) writes the results alongside the captures.

```bash
L=out/campaign_12h_continuum_frontier/epoch_2/C03_loaded_skin_polish
"$L/metal.sh" capture
"$L/metal.sh" timing
```

For direct calls without the scorer, the equivalent beauty and profile commands are below. Run from Bash outside any other GPU holder.

```bash
set -euo pipefail
export WGPU_BACKEND=metal PATH="$HOME/.local/bin:$PATH"
command -v agent-build >/dev/null
L=out/campaign_12h_continuum_frontier/epoch_2/C03_loaded_skin_polish
mkdir -p "$L/metal" "$L/.tmp"
export TMPDIR="$PWD/$L/.tmp"
R=$(mktemp -d "$L/metal/manual.XXXXXX")
tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$L/c03_loaded_skin.loft" \
    --size 1536x1024 --variant det-only --out "$R/grid.webp"
for s in c03_cave_troll c03_mordor_orc c03_uruk_hai integration/motion; do
    id=${s##*/}
    tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$L/$s.loft" \
        --size 1024x1024 --variant det-only --out "$R/$id.webp"
    for k in 1 2 3; do
        tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$R/$id-$k-gate.json" -- \
            target/lab/loft profile "$L/$s.loft" --size 1024x1024 --variant det-only \
            --warmup 30 --frames 300 --timestamps immediate --json "$R/$id-$k.json"
    done
done
```

Confirm Apple M4 (Metal). Discard blocks with contention, overlapping PIDs or either load-control median above 1.10 ms. Use the 285th sorted elapsed duration from each block after 30 warmups and take the median of three clean blocks. Report the latest end minus earliest start for each entire frame and the actor query span separately. Apply 6.00 ms to each standalone frame and 4.50 ms to F03 visibility through shading. The grid is a separate diagnostic. [F03.md](F03.md) gives the paired linear readback commands for the 0.100% relative RMS gate and exact ID check through roll and jaw motion. No frame-time or blind-score claim follows from offline validation.

