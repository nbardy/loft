# A02 · Reflected light across the roster

[Proof at 1024² per portrait before layout](a02_light_rig_proof.webp) · [Measurements](metrics_a02.json) · [Live contact sheet](light_rig.loft) · [Surface WGSL](a02_light_rig.wgsl)

These are **nine fixed geometry, pose and rig combinations**. The vertex fields and optical probes are baked. Metal draws the original triangles and evaluates the uncached material, subsurface spread, corneal reflection and groom. The live controls change gaze, shirt reflectance, reflection order and inspection view. Changing the mesh, lamps or pose requires a fresh bake. These scenes make no live deformation or likeness claim.

## Evidence

**CPU Gate A passes. CPU Gate L passes on the five original heads. The four additional portraits also clear their applicable display checks.** Live M4 Metal images, clean timings, likeness and the requested 7.5/10 art judgment remain open. [Optics and root-ID detail](a02_optics.webp) shows the actual gaze sweep, film coverage and post-SSS shirt return.

| Head | Frame p1 | Face Y ≤ 8 | Face median | Cheek span | Furnace max | Key shift in px, left / right globe |
|---|---:|---:|---:|---:|---:|---:|
| Elba | 5.36 | 0.32% | 110.11 | 48.60 | 1.00000 | 3.40 / 3.35 |
| Fair | 4.85 | 0.22% | 139.56 | — | 0.87195 | 3.05 / 2.95 |
| Mordor | 15.37 | 0.48% | 126.19 | — | 0.79565 | -0.10 / 0.62 |
| Uruk-hai | 4.07 | 1.58% | 81.04 | — | 0.77461 | 1.04 / -1.22 |
| Troll | 8.80 | 0.07% | 133.09 | — | 0.93799 | 4.09 / 3.04 |
| Heroine | 4.50 | 0.45% | 118.14 | — | 0.92969 | 3.53 / 3.01 |
| Fair E01 | 5.06 | 0.21% | 137.84 | — | 0.78003 | 3.11 / 2.86 |
| Heroine E01 | 4.50 | 0.40% | 115.15 | — | 0.83627 | 3.68 / 3.70 |
| Elba E01 | 5.57 | 1.17% | 104.99 | 41.58 | 1.00000 | 3.83 / 3.78 |

Thresholds are 3–20 for whole-frame p1, at most 2% dark face pixels (10% for Troll), and at least 40 levels between the 10th and 90th percentiles in the fixed Elba far-cheek crop. Unpainted Uruk measures **68.89** across 59,964 face samples, excluding the handprint and majority hair coverage. Fair shows 0 dental pixels and 0 weak or discontinuous lapel rows. All nine CPU replays have a peak combined furnace response ≤1. The independent diffuse furnace maximum is 1.00000.

| M12.5 crop | Original line pixels | A02 | Reduction | Relative-contrast reduction |
|---|---:|---:|---:|---:|
| Fair | 242 | 49 | 79.75% | — |
| Mordor | 215 | 0 | 100.00% | 96.38% |
| Uruk-hai | 110 | 2 | 98.18% | 94.12% |

[score.py](score.py) fixes the boxes before scoring. A collar line needs brighter shoulders on both sides and a horizontal run. The relative check also catches a line after a black-level change. The moustache test uses paired horizontal shoulders and a six-pixel vertical run after smoothing. Each crop must improve by at least 75%. Counts use lossless CPU replays of the original M12.5 actor and groom. The WebP archive comparison is a separate cross-check. All values precede resizing and proof encoding.

The archived M12.5 WebPs give reductions of 80.24% on the moustache, 100% on Mordor and 99.60% on Uruk. The original WebP collar counts differ substantially from the lossless CPU controls. Compression, precision and rasterization all differ between those sources. Use the paired PNGs from the central capture for a device verdict.

The full root walk and early-termination walk agreed on every nearest ID. Across all eight groomed heads, zero crown roots lack an opaque support triangle. The source draw omits some triangles below the crown. Each Elba pose has 513 attached roots on such triangles and each Fair pose has 24. They account for 29, 0, 6 and 16 nearest pixels on Elba, Elba E01, Fair and Fair E01 respectively. I retained the authored attachments below 263 mm to avoid moving the beard. Review those pixels in the central mode 9 captures. All three E01 welds had zero displacement and the reseated lashes had zero globe contacts. The largest changes to lower-lid relief were 0.229 mm on Fair, 0.242 mm on Heroine and 0.301 mm on Elba.

The tightest margins are Fair's moustache, 4.75 percentage points above threshold, and E01 Elba's cheek, 1.58 levels above threshold. Some glint centroids move less than a pixel or reverse direction as the lids and surrounding surfaces occlude the source. Inspect those in the device gaze sweep. The area measurement below is an isolated double-precision filter test. It does not certify subpixel stability of the Metal geometry.

The maximum per-lamp mean absolute error against sampled disc irradiance was 0.001953 and the worst per-head p95 was 0.007915. The 129-phase tear sweep measured a maximum centroid error of 0.0268 px and maximum relative variation in integrated area of 7.506e-16.

Loft checked 18 scenes and 4 WGSL modules. All 241 declared passes have `det: true`. The maximum is seven storage buffers per stage and zero bytes of workgroup memory. The identifier scan found zero species tokens. The contact sheet has 77 passes and 571.87 MiB of declared tables.

### The shirt experiment

Before scoring, I expected a positive jaw return, a weaker socket response, unchanged direct diffuse skin and less than 10% error against paired paths. Each row below uses the same registered skin samples in both arms. Each region has 131,072 Monte Carlo paths, paired across tee reflectances 0.04 and 0.82. Units are linear luminance before the fine pigment residual and SSS.

| Head | Jaw lift | MC jaw | Relative error | Socket lift | Jaw / socket | Direct change |
|---|---:|---:|---:|---:|---:|---:|
| Elba | 0.028195 | 0.028044 | 0.54% | 0.002510 | 11.23× | 0 |
| Elba E01 | 0.018877 | 0.018820 | 0.30% | 0.002989 | 6.32× | 0 |

The original Elba jaw gets +0.027192 from the first return and +0.001003 from later returns. Substituting the equilibrated patch for the final receiver would give +0.031685, 12.98% away from MC. Replaying the two reflectances through the finished material and SSS gives +0.027981 and +0.018739 before foreground hair. Those errors are 0.23% and 0.43%. A01’s reported 9.27× and 0.22% refer to its own measured material and pose. A02 recomputes the ratios after seating and integrating the diffuse finish.

## What changed

- **Head registration.** [seat.py](seat.py) starts from the five M12.5 poses and M12 Heroine. It seats E01's 43,580-vertex heads on the original neck seams. E01 exports geometry without a separate bag control. The core retains 60% of the depth residual against a 16-step local smoothing pass. A smooth shoulder protects the lid margin, globe and neck seam. Root attachments use posed triangles. Lashes are reprojected, and depth slabs are rebuilt. The opaque scalp remains in the actor depth draw. The transparent eye shell is excluded from visibility.
- **Light transport.** [transport.cpp](transport.cpp) traces first hits against the assembled body, wardrobe and finite floor. [transport.py](transport.py) keeps A01's measured gather G separate from reciprocal area exchange F. It uses 160 cosine rays per vertex on original Elba and 96 on the other heads. A symmetric rescaling preserves blocked mass. The discrete RGB solve E = D + F R E stops at an infinity-norm error bound below 1e−11. Only Eobs = D + G R E reaches the diffuse finish. The tee response is exact to solver tolerance at the white endpoint before packing. Live interpolation uses powers of tee reflectance through order three plus a fourth-power tail matched at 0.82. The black and intermediate errors are in each solve record.
- **Material.** [material.py](material.py) integrates diffuse stock, rest-chart pigment, circulation, weather and paint with three positive samples per triangle, area-weighted across chart seams. The carrier approximates footprint reflectance. The finer stochastic surface is a local residual. The metric file reports the difference. First and second pore moments share the same footprint. The mean slope perturbs the tangent frame, and max(0, ⟨|s|²⟩ − |⟨s⟩|²) contributes once to roughness at the squared slope gain. The oil taper, wet mix, folded lobe and 16-tap SSS remain. Each coat draws from the remaining channel budget before illumination. There is no power-22 highlight or extra AO multiplier.
- **Visibility.** Key and rim use 24 spokes with analytic positive-cosine integration over visible radial intervals and bisection at blocker changes. The receiver offset along its normal is 0.008 + 0.042(1 − μ²) mm. The finite quadrature can miss a blocker between samples. The reference checks 384 partially visible vertices per head against 1,024 samples per source. The key alone receives the deep hair attenuation. Distal fibers keep a separate filtered blocker lookup. Surface shading never samples a hard shadow map.
- **Eyes.** A moving corneal cap reflects the two discs, open sky, opaque body, tee and floor. Two 128² octahedral first-hit probes and 32² GGX-filtered returns carry the same radiometric powers and shirt dependence. The tear film follows the projected distance to the 18-segment lower lid. The shader integrates its 0.13 mm Gaussian across each pixel using a normal CDF approximation. It continues the same profile onto the visible lid. Eye motion is measured over gaze offsets −0.08 to +0.08. A hidden source has no centroid. Phase sweeps test the filter in isolation. Live edge quality still needs device inspection.
- **Groom.** [a02_groom.wgsl](a02_groom.wgsl) retains Groom v5's guarded early transmittance exit. A full CPU walk with early exits disabled checks the nearest visible root and mode 9 encoding. The eight [B02 comparison scenes](tables/b02/manifest.json) replace the visible fiber prelight and resolve with ordered column scattering, integrated for A02's physical discs. They share the actor's v5 deep shadow for a paired comparison. Mordor uses the nearest available B01 pigment pair. Troll has no groom. B02 performance and appearance remain open.

### Changes after the initial replay

The [first frozen reference](reference_1/metrics_a02.json) measured 36.2 and 24.9 levels of far-cheek contrast on original and E01 Elba. I turned the common key 16° toward camera, changed its slope from 0.415 to 0.325 and lowered the open-dome power to 82%. I kept the key integral, camera and exposure fixed. Uruk's unpainted median was 90.0 on the first pass. The new mineral scattering stock is (0.077, 0.016, 0.014) with mineral fraction 0.78. The paint stock stays fixed. All three combinations have fresh transport and probe bakes.

Mordor and Troll first measured frame p1 of 24.4 and 26.5 respectively. The old backdrop added display-encoded sky into a linear radiance buffer. The revised shared backdrop drops that term and narrows the light on the sweep. Every head uses the same display curve, x(x + 0.036)/(x² + 0.74x + 0.105), and its inherited exposure. No retouching, crop adjustment or per-image grade enters the scores.

F02 registered the first Elba transfer and the revised shader. All 11 shared input hashes in its registered manifest match the retained controls. Its Elba fields remain in `tables/00/`. The current Elba scenes use `tables/09/`. The [earlier shader](reference_1/a02_light_rig.wgsl) and first measurements are available separately. F02’s comparison does not establish parity for the new Elba transfer.

## Scene map and controls

| Row | Left | Center | Right |
|---|---|---|---|
| 1 | [Elba](a02_elba.loft) | [Elba E01](a02_elba_e01.loft) | [Mordor](a02_mordor.loft) |
| 2 | [Fair](a02_fair.loft) | [Fair E01](a02_fair_e01.loft) | [Uruk-hai](a02_uruk.loft) |
| 3 | [Heroine M12](a02_heroine.loft) | [Heroine E01](a02_heroine_e01.loft) | [Troll](a02_troll.loft) |

Render individuals at 1024×1024. The 1536×1536 gallery draws nine 512×512 panels. It has its own pixel footprints and is for inspection only. The B02 arms use the same names with `b02_` in place of `a02_`.

| Live control | Meaning |
|---|---|
| `bounce_order` | 0 direct, 1 through first return, 2 all orders |
| `shirt_albedo` | 0–0.82, default 0.82 |
| `gaze_x`, `gaze_y` | Offsets within ±0.18 and ±0.12 respectively |
| `view_mode` 0–3 | Beauty, carrier R·Eobs, first return, higher returns |
| 4–8 | Dome aperture, key body visibility, 16× skin lift, rim visibility, hair transmission |
| 9–12 | Nearest root + 1 in little-endian RGB with zero for empty, bias / 0.05 mm, unpainted skin, tear coverage |
| 13–16 | Combined material furnace, reflected environment, visible dental mask, fiber coverage above 50% |

## Reproduction

From the repository root, use the existing lab CLI. The CPU runner takes one shared light slot and one core, loads NumPy, SciPy and Pillow with uv and places its intermediates inside this directory. Run the first three generation steps when replacing baked inputs. Run the fourth to reconstruct the lossless M12.5 controls. The verifier checks source and binary agreement, compiles the CPU translation of the WGSL and regenerates the proof. It uses F01's Clang vector lowering and a CPU triangle rasterizer with analytic derivatives. It rounds intermediate attachments to half precision. Driver rasterization, contraction and derivatives can differ.

```bash
D=out/campaign_12h_continuum_frontier/epoch_1/A02_roster_multibounce_light_rig
bash "$D/cpu.sh" transport.py
bash "$D/cpu.sh" scenes.py
bash "$D/cpu.sh" b02.py
bash "$D/cpu.sh" controls.py
bash "$D/cpu.sh" verify_a02_rig.py
target/lab/loft wgsl-check --forbid-holes --json "$D/a02_light_rig.wgsl"
target/lab/loft check "$D/light_rig.loft" --offline --json
```

## Central Apple M4 Metal handoff

Only the orchestrator runs these commands. [metal.sh](metal.sh) contains the exact invocations for the roster, controls and diagnostics. It keeps PNG comparisons and Metal measurements under `renders/`. The CPU proof is preserved separately.

```bash
D=out/campaign_12h_continuum_frontier/epoch_1/A02_roster_multibounce_light_rig
bash "$D/metal.sh" capture
bash "$D/metal.sh" fiber
bash "$D/metal.sh" timing
bash "$D/metal.sh" timing b02_elba b02_fair b02_mordor b02_uruk b02_heroine b02_fair_e01 b02_heroine_e01 b02_elba_e01
```

The equivalent single-frame and single-block commands below illustrate the exact settings. The driver above also takes before and after contention records and retries rejected blocks.

```bash
mkdir -p "$D/renders"
tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$D/a02_elba.loft" \
  --size 1024x1024 --time 0 --variant det-only --out "$D/renders/elba.png"
tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$D/light_rig.loft" \
  --size 1536x1536 --time 0 --variant det-only --out "$D/renders/gallery.png"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$D/renders/gate.json" -- \
  target/lab/loft profile "$D/a02_elba.loft" --size 1024x1024 --time 0 \
  --variant det-only --timestamps immediate --warmup 30 --frames 300 --json "$D/renders/profile.json"
```

Require Apple M4 (Metal), half precision, three uncontended blocks per arm and the median of their 285th sorted samples. [timings.py](timings.py) uses F01's timestamp validation, last end minus first start for elapsed frame, and separate query spans. The groom sum includes key depth and all binding, binning, deep, prelight and resolve work. Targets are actor ≤4.5 ms, groom ≤4 ms, frame ≤12 ms. No performance credit transfers from an earlier lane.
