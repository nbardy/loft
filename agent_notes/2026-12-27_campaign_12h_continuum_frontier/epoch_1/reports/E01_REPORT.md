# E01 · Identifiable inverse sculpting

**Gate E stays OPEN.** The three meshes pass the predeclared same-photo lid test and the neutral and closed contact checks. There is one real photograph per subject and no independent view. Two raw landmark scores regress. Keep these as sculpt candidates pending independent evidence of likeness.

[CPU proof sheet](e01_identifiable_sculpt_proof.webp) · [Scores and table hashes](metrics_e01.json) · [Replay checks](verification.json) · [Loft scene](identity_holdout.loft) · [Method](METHODS.md)

## What changed

All numbers in this table describe geometry on the carrier. The before column uses the M12.5 Fair lip correction, the unchanged Elba geometry and the last available Heroine control from M12. The candidate uses the B2 seated chart. The [metrics](metrics_e01.json) also give all measurements on B1 and B2.

| Subject and measure | B1 | Before | E01 |
|---|---:|---:|---:|
| Fair · face length / cheek width | 1.360 | 1.360 | 1.397 |
| Fair · jaw width, mm | 126.99 | 126.99 | 119.84 |
| Fair · cheek hollow behind malar plane, mm | 14.18 | 14.32 | 15.47 |
| Fair · brow height above pupil, mm | 8.46 | 8.46 | 8.23 |
| Fair · brow slope | 11.16° | 11.16° | 6.88° |
| Heroine · jaw width, mm | 113.01 | 113.01 | 97.63 |
| Heroine · jaw / cheek width | 0.789 | 0.789 | 0.703 |
| Heroine · inner brow height, mm | 6.46 | 6.46 | 10.05 |
| Heroine · brow projection, mm | 7.43 | 7.43 | 6.42 |
| Elba · brow slope | 14.00° | 14.00° | 19.04° |
| Elba · signed upper-lid fold depth, mm | −0.147 | −0.147 | 0.545 |
| Elba · detrended forehead relief RMS, mm | 0.087 | 0.087 | 0.207 |

Fair's main brow change is straightening. The 0.22 mm drop is small compared with the positional uncertainty. Beard and microphone coverage prevent a direct chin fit. The Heroine's jaw lies entirely outside her crop. Her taper and softer shelf depend heavily on the design priors. Elba's carrier pupil spacing changes from 68.79 to 62.28 mm on moving to B2. Compare angles and ratios in preference to absolute lengths across those controls.

## Held-out landmarks and contact

The [protocol](PROTOCOL.md) reserved 20 manually marked lid positions across five eyes. The aperture was masked before sampling for DINO and shading. The control is A2 PCA-only with the same B1 stencil. Both arms use the same nominal camera. Profiling aligns the eye center and central opening using older A2 anchors. It leaves horizontal span free to be tested. Values are in equivalent mm at a 63 mm pupil distance. The one-eye scale is estimated.

| Subject | Marks | Profiled PCA → E01 | Raw PCA → E01 | Vertical only, profiled | Peak closed gap | New pairs |
|---|---:|---:|---:|---:|---:|---:|
| Fair | 8 | 1.626 → 1.441 | 3.156 → 2.735 | 1.221 → 1.139 | 0.1562 | 0 |
| Heroine | 4 | 0.943 → 0.683 | 2.777 → 2.919 | 0.588 → 0.574 | 0.1541 | 0 |
| Elba | 8 | 2.050 → 1.827 | 3.212 → 3.925 | 1.100 → 0.965 | 0.1571 | 0 |

**What the held-out gain measures.** B2 alone scored 1.884, 1.042 and 2.382 mm in row order. Applying just the fitted orbital similarity to B2 recovered all three E01 scores within 0.000003 mm. The joint solve enlarged each orbit, including the globe and contacting liner, by 10.15%, 8.66% and 10.75%. The aperture markers therefore test orbital span and alignment. They give no independent evidence for the other sculpt fields. The vertical-only column removes the benefit of predicting x at a known fraction of the canthal span. The Heroine's vertical gain is only 0.014 mm. [Inspect the original marks and both projections](lid_audit.html).

The B2 finite replay agrees with the source to within 1.8 × 10⁻¹³ mm before seating. Peak gap is the maximum 3D distance at equal lateral position over both piecewise linear lid rims. All three meet 0.20 mm. At neutral and full closure there are zero new disjoint triangle pairs relative to B2 and zero projected orientation reversals. Previously present liner contacts remain. These checks cover the two exported states only. Intermediate motion has no continuous collision certificate.

## Image fit and uncertainty

The optimizer uses the real frozen DINOv2-S/14 checkpoint, a 64-dimensional GNM code decoded to 253 coefficients, 17 shape controls, and a Schur complement over 19 camera, expression and lighting variables. The neutral export omits these nuisance variables. The before and after images receive the same two calibration starts. Every score below uses the fitting photograph. Higher cosine and lower errors are better.

| Subject | DINO cosine | Shading RMSE | Log gradient RMS | Side contour RMS, mm |
|---|---:|---:|---:|---:|
| Fair | 0.8044 → 0.8059 | 0.0788 → 0.0802 | 0.0954 → 0.0994 | 1.760 → 1.850 |
| Heroine | 0.7517 → 0.7135 | 0.0912 → 0.0863 | 0.0908 → 0.1047 | No visible outline |
| Elba | 0.7282 → 0.7771 | 0.1159 → 0.1082 | 0.1206 → 0.1302 | 2.493 → 2.611 |

Mean DINO cosine rose by 0.0041 and shading RMSE fell by 0.0037. Elba accounts for most of the improvement. **Fair's shading and the Heroine's DINO score regressed.** Both visible side contours and all three gradient errors worsened. The held-out and image measurements do not establish a general likeness improvement.

After nuisance projection the data constrain about 8.04, 8.59 and 9.74 effective dimensions of 81 under the assumed priors. Estimated variance fell by 28% for Fair's brow tilt but just 2.4% for his jaw control, 0.0045% for the Heroine's jaw and 0.85% for Elba's forehead stroke. These edits remain largely art-directed. Median 3D uncertainty norms on supported vertices are 1.85, 1.63 and 1.78 mm. Weakly supported regions are near 4.74 mm. The per-vertex maps are conditional estimates under the model, with no scan calibration.

## Reproduce from the Loft root

The CPU replay uses the installed offline mflux environment. Each Python process runs through `agent-build --light --cpu-cores 1`. The replay writes only inside this lane, including temporary files and the local launcher directory.

```sh
L=out/campaign_12h_continuum_frontier/epoch_1/E01_identifiable_inverse_sculpting
"$L/replay.sh"
```

For the exported scene alone, both offline checks passed. All three passes are deterministic and read 2, 3 and 1 storage buffers respectively. The four tables occupy 14.8 MiB. The [WGSL check](wgsl_check.json) accepted all six entry points and the [Loft check](loft_check.json) reported no diagnostics.

```sh
target/lab/loft wgsl-check --forbid-holes --json "$L/identity_holdout.wgsl"
target/lab/loft check "$L/identity_holdout.loft" --offline --json
"$L/cpu.sh" verify_e01.py
```

The M4 Metal command below is provided for a later authorized render. This lane ran no GPU render or profile. The proof sheet uses a separate one-core triangle renderer at 0°, 35° and 90°. Loft displays front clay, uncertainty and the closed endpoint.

```sh
L=out/campaign_12h_continuum_frontier/epoch_1/E01_identifiable_inverse_sculpting
tools/gpu_lock.sh target/lab/loft render "$L/identity_holdout.loft" \
  --size 1536x1024 --variant det-only --out "$L/identity_holdout_m4.webp"
```

