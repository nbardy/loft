# C02 · Hide under load

[Full proof sheet](c02_loaded_skin_proof.webp) · [Rest, turn, roar and mirrored key](poses_cpu.webp) · [Measurements and SHA-256](metrics_c02.json) · [Playback scene](loaded_skin.loft)

**27/27 CPU and offline checks passed. M4 Metal validation remains open.** The brief excludes GPU rendering and profiling in this lane. The new images use a one-core software raster of the actual packed tables. Column A uses the supplied M12.5 Metal archive with its original framing and light. Use columns B–D for matched views. The sheet keeps the C02 shading and pose fixed when comparing the two Troll graphs. The other rows use a grey, left-lit comparison.

![Cave Troll neck, Mordor folds and Uruk scar under the mirrored key](preview.webp)

## Findings

| H01 test | Result | Evidence |
|---|---|---|
| Halve near-square junctions | 2,662 → **507**, down 80.95%. Share 100% → 19.31% | Packed degree-three nodes, angle ≥85° |
| Keep the root and close plates | **100%** of 34,568 mm, one component, 521 independent cycles, no collapsed segments | 31,138 vertices, 31,658 segments |
| Limit secondary deviation to 25° | **24.49998°** maximum, 10.45° median | Traced vectors against local transverse stress |
| Keep 3.19× pitch within 10% | **3.087×**, inside 2.871–3.509× | Median completed bridges of 30.262 mm shoulder, 12.201 mm neck and 9.803 mm face |
| Hold seams and unloaded state | **0** jumps and 0 winner mismatches across 11,798 seam samples. Zero-load height **0.0 mm** | Identical graph digest and packed bytes on replay |
| Match the 0.48× snarl | **1.336689 mm** brow and **1.221599 mm** cheek | 600 registered profiles each. **12.59× / 17.73×** C01's reconstructed M12 control |
| Beat live M12.5 by 2× | **Open on device**. CPU replay gives 21.22× / 25.59× on paths with old relief above 10 µm | [Paired device measurement](sections.loft) |
| Preserve reach and contacts | **0 new intersections or flips** at the three poses. All 119,744 swept Mordor candidate spans separated | Existing internal pairs unchanged. [Contact details](FOLDS.md) |
| Unpainted Uruk display Y 60–80 | **67.64** on 626,848 lit CPU portrait pixels. Neutral probe 68.72 | Rest / turn / roar close views 62.93 / 76.20 / 63.10. Device gate open |
| Remove subnasal chalk | **0** maximum coverage on 54,491 probes | Reconstructed Lane 35 pressure exceeded 1% on 6,556 |
| Offline scene limits | **5** storage buffers/stage peak in Loft, **0 B** shared memory, **13/13** deterministic passes | Four WGSL modules, four playback scenes and one measurement scene. No local shader or Loft species tokens, no double-slash comments in Loft |

## What changed

[**Cave Troll portrait**](cpu_cave_troll.webp) · [Growth derivation](ORGANIC.md) · [Packed motion](organic_motion.json)

C02 keeps the C01 principal tracer, seed, branch scheduler and integrated rest distance ξ = ∫ds/p. Later trunks start where their newly deflected parent bridges end. The 1,238 irregular sites use mesh-edge geodesics in ξ. Only attached secondary tips query the nearest forward bisector. The signed response (24.5°) sin(2α) turns toward its tangent. The 0.3p exponential filter carries turn history through triangle crossings. The first collision splits an existing segment and reuses its node. No Voronoi edge enters the output directly.

A hard angular clip had left the median junction at the limit of 65.5°. The smooth response spreads the 10th, 50th and 90th percentiles to 66.43°, 77.41° and 87.29°. The stress direction still shows through as longer parallel runs on the shoulder. The graph is frozen in [face and barycentric coordinates](tables/c02_graph_cave_troll.npz). All incident capsules share the same float32 node coordinates. The runtime queries every indexed candidate in rest space, with a tapered finite radius and footprint-filtered width and depth. The list has 23 candidates at p95 and 255 maximum.

The added paired trapezius volume lifts the surface up to 35.38 mm. The sculpt and jaw adjustment are separate from the membrane load. The original B1 rest positions still drive pitch, aperture and pore scale. All three pose reconstructions had zero disagreements at float32 endpoints and a maximum paired gap below 1.84 × 10⁻¹² mm before rounding. Median physical neck segment length relative to B1 was 1.014 / 1.062 / 1.093. Pose stretch remains visible without any UV reprojection.

[**Mordor Orc portrait**](cpu_mordor_orc.webp) · [Arc length, phase, reach and contacts](FOLDS.md)

The B1 mouth is already open. Rest has zero added snarl, turn uses 0.24× snarl and 16° yaw, roar uses the protected 0.48× upper-face solution. The bake checks exact agreement with C01. The welded phase φ and bounded arc-length amplitude A drive h = A cos(2πφ) in millimetres. The light and camera both displace the same vertices. A lumped projection of ∇A and ∇φ smooths the shading normals while preserving the unsmoothed positions. The material profile measurement evaluates the continuous field between vertices. Actual depth rasterization uses the displaced triangles.

The 1,608 inherited internal contact pairs persisted. None involved moved faces. The refined exterior check covers 270,408 triangles. The additional sweep covers the declared piecewise-linear local vertex paths before rigid yaw. Float32 packing took the projected bound to 0.760014 and the maximum reach excess to 2.98 × 10⁻⁸ mm. The probe tolerances are 10⁻⁴ and 10⁻⁶ mm respectively. Contacts under other expression curves remain untested.

A coarse rest-space warp and finer broken patches restore muted slate variation. On 272,500 visible samples, 21.79% exceed half slate response and 14.96% have blue above red. The mottling is independent of the compression field.

[**Uruk-hai portrait**](cpu_uruk_hai.webp) · [Pigment and chalk probes](PIGMENTS.md)

Dark crimson and charcoal replace the brighter substrate. The audit's 114 and reference 69 are historical face values. C02 measures display Y = 0.2126 R + 0.7152 G + 0.0722 B in 8-bit sRGB before WebP encoding on visible exterior pixels with under 5% chalk. The archived face mask and lighting differ. The separate neutral material probe uses under 1% chalk.

The bent palm and wrist contacts flake with pore depth, the signed Laplacian of the 3D pore field and the two scar banks. The deposit fades to zero at rest y ≤ 270 mm to exclude the sliver. Right-edge RMS distance from a fitted line rises from 0.416 to 0.730 mm at the palm and 0.872 to 1.046 mm on the lower track. The earlier arm uses reconstructed Lane 35 pressure before wear. The exterior test for both Uruk and Troll found zero contacts and flips on all three 67,602-triangle surfaces.

## Playback and relief controls

[Loaded grid](loaded_skin.loft) · [Troll](c02_cave_troll.loft) · [Mordor](c02_mordor_orc.loft) · [Uruk](c02_uruk_hai.loft) · [Shader](relief.wgsl)

The grid rows follow the portrait order above. Columns show rest, turn, roar, then roar with a mirrored key and uniform grey reflectance. Standalones open on roar. These are deterministic **pose-table playback** scenes. Growth, stress and the three carrier poses are baked. The GPU program selects the pose and evaluates displacement, shadow depth, material, surface normals and light each frame. These close studies use a shared key and sky rig and omit the production groom, costume and A02 transport.

| Live parameter | Values |
|---|---|
| `pose` | −1 keeps the layout. 0 rest, 1 turn, 2 roar |
| `relief` | 0–1 scales displacement and normal detail |
| `mode` | 0 authored layout, 1 neutral left, 2 neutral right, 3 neutral right with detail removed |
| `mode` diagnostics | 4 unpainted exterior mask, 5 height encoded as 0.5 + 0.19 h in linear light, 6 coverage and secondary mask in red and green |

The two neutral arms use the same grey reflectance, roughness, base geometry and geometric occlusion. They disconnect pigment, chalk colour, eye glints and the darkening inside cracks. Reversing the key flips its horizontal component. Mode 3 keeps the reversed key and removes the relief. With this lamp fixed, the CPU RMS change in display Y on affected pixels was **22.25 / 12.41 / 16.17** for Troll / Mordor / Uruk. These masks use absolute crack height >0.03 mm, fold amplitude >0.2 mm and scar response >0.12 respectively. Changes include fine grain. Troll banks, pores, chalk and scar use height-derived normals. Mordor folds also change mesh positions and cast shadows. This distinction matters at silhouettes.

The scene tables occupy 25.78 MiB with a largest binding of 15.96 MiB. The three pass counts are 3, 5 and 1 storage buffers, plus the runner's parameter storage where referenced. The four local modules and five Loft sources are scanned directly. The separate probe imports the original Lane 35 shader read-only. Its legacy identifiers are outside the local source count.

## Reproduction on CPU

Run from the repository root with the supplied C01, B1 and Lane 35 inputs in place. The scripts change into the lane and isolate temporary files. `reproduce.sh` bakes the tables, verifies playback, runs the offline suite, recreates the q95 WebP plates and assembles the metrics. The smaller `offline.sh` step alone reruns `target/lab/loft wgsl-check --forbid-holes --json` for each module and `target/lab/loft check SCENE --offline --json` for each scene. Individual records are under [checks](checks/).

```bash
L=out/campaign_12h_continuum_frontier/epoch_1/C02_organic_loaded_skin_creatures
"$L/reproduce.sh"
```

CPU work goes through `~/.local/bin/agent-build --light --cpu-cores 1 -- uv run --no-project --with numpy --with scipy --with pillow python` via [cpu.sh](cpu.sh). The proof raster reconstructs triangle coverage, the material derivative quad and lamp depth from the exported data. It uses NumPy precision and 342-pixel grid rows. Device rounding, derivative choice, triangle-edge conventions and the 1024-pixel grid height can change pixels. No image identity or runtime timing is inferred.

## M4 Metal handoff

The following commands are for the orchestrator on an Apple M4, from the repository root. They have **not** run here. PNG files are lossless numerical inputs. Confirm the selected adapter and backend in the capture log. Keep all live parameters at defaults except for the indicated override.

```bash
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"
export WGPU_BACKEND=metal
L=out/campaign_12h_continuum_frontier/epoch_1/C02_organic_loaded_skin_creatures
mkdir -p "$L/metal"
capture_c02() {
    tools/gpu_lock.sh target/lab/loft render "$L/$1.loft" \
        --size 1024x1024 --variant det-only --live "mode=$3" \
        --out "$L/metal/$2.png"
}
tools/gpu_lock.sh target/lab/loft render "$L/loaded_skin.loft" \
    --size 1536x1024 --variant det-only --out "$L/metal/loaded_skin.webp"
for scene in c02_cave_troll c02_mordor_orc c02_uruk_hai; do
    capture_c02 "$scene" "$scene" 0
    capture_c02 "$scene" "${scene}_left" 1
    capture_c02 "$scene" "${scene}_right" 2
    capture_c02 "$scene" "${scene}_flat" 3
done
capture_c02 c02_uruk_hai unpainted 4
tools/gpu_lock.sh target/lab/loft render "$L/sections.loft" \
    --size 600x4 --variant det-only --out "$L/metal/sections.png"
"$L/cpu.sh" assess.py --device
```

[sections.wgsl](sections.wgsl) measures the archived and new fold terms on the same paths. The old arm subtracts two calls to the original `site_at` with the secondary fault disabled in both. Integrate the resulting tangent slopes along the baseline geometry using trapezoids. The new arm calls the same height function as the visible pass. Rows are old/new brow then old/new cheek. Red and green encode peak-to-trough relief in 0.0001 mm units, low byte first. Blue holds the path length in samples to catch crop, transfer and codec errors.

[assess.py](assess.py) with `--device` records readback in [metrics_c02.json](metrics_c02.json) and fails on bad dimensions or counters, gain below 2× on all paths or the old-active subset, Uruk Y outside 60–80, or identical control arms. The device RMS covers the full frame. Inspect the mirrored pair and flat arm visually as well. A nonzero difference alone cannot certify convincing relief.

**Still open** are device execution, visible relief and appearance review, live baseline gain, device luminance and exclusive timing. For H01, reject contended blocks. Use 30 warmups per block, then three blocks of 300 frames per arm. Take the median of the three 285th sorted durations. Use latest end minus earliest start for elapsed frames and report query spans separately. Record the adapter, size, scene, overrides and contention. The 1024² actor target is 4.5 ms and elapsed frame target is 12 ms. Keep the 1536×1024 12-panel study separate from the 12 ms campaign triptych. The 4 ms groom gate belongs to the integrated groom run.
