# Stormwall v7 fitting

Use [fit.loft](fit.loft) for the uncovered body and [war_rhino_master.loft](war_rhino_master.loft) for the same animal under load. They share [placements](animal.loft), [motion and proportions](pose.loft). The bare study omits tack, ground and post effects. It retains the original hide indentations so removing props cannot change the baseline contour.

| Control | Metres from zero | Positive direction |
| --- | ---: | --- |
| shoulder_lift | ±0.10 | Raise the withers above the scapula |
| belly_depth | ±0.06 | Lower the abdominal wall between the legs |
| muzzle_length | ±0.07 | Lengthen the nose, carrying the nasal horn |
| cage_lift | ±0.08 | Pull the rump locally at (−1, 2.12, 0) |

Fit the first three before enabling the fourth. **Use set for all four.** Stage 0 derives bounds and Lipschitz certificates from concrete overrides. A live write alone cannot recertify a new shape. A render server request for a 256 × 192 profile is

```json
{"size":"256x192","t":0,"aov":["silhouette","clay"],"set":{"shoulder_lift":0.08,"belly_depth":0.04,"muzzle_length":0.06,"cage_lift":0},"out":"profile.png","audit_hdr":0}
```

The orbit targets (0.30, 1.12, 0), radius 6.30 m, height 0.22 m, vertical field 35°. Time 0 looks from +Z. Times 3, 6 and 21 give +45°, +90° and −45° at the same pose. Use pose_phase ±1 for gait extremes. On a 256 × 192 side view, a 100 mm shoulder lift should move the crest about five pixels. Keep the held-out camera fixed.

## Safety and cost

In rest coordinates the four support interiors are disjoint. Shoulder, belly, nose and rump displacement gradients are bounded by 1.875 times, respectively,

- 0.10 × hypot(1/0.80, 1/0.78)
- 0.06 × hypot(1/0.70, 1/0.46)
- 0.07 / 0.67
- 0.08 / 0.78

The largest is below 0.336 after multiplication. Thus the added deformation is injective, with stretch between 0.664 and 1.336. It vanishes on the hooves. The same inverse map transports every contact, including tack. This preserves existing intersections and cannot repair a broken baseline. Expand the original swept margin by (0.07, 0.10, 0) m.

The compiler's componentwise interval estimate is looser. Edited traces scale distance by 0.45 and scale the custom visible step by the same factor while preserving the hit threshold. The iteration cap rises from 2048 to 4608 for comparable reach. At zero the original distance, step and box are unchanged. Recheck after changing ranges or shapes. Every analytic kind with a 0.20 step needs derived L ≤ 5.

```sh
target/lab/loft check scenes/stormwall_armies_v7/war_rhino_master.loft --offline \
  --set shoulder_lift=0.10 --set belly_depth=0.06 --set muzzle_length=0.07 --set cage_lift=0.08 --set pose_phase=1
```

## Reproducing the recovery test

Run the [silhouette fitter](../../tools/loft-verify/fit_silhouette.py) on
[fit.json](fit.json). The config holds the shape fixed while the camera
orbits. The known target uses one quarter of each allowed parameter span
from neutral. With two search levels, the first sweep should reach those
values if the effects stay separate in projection.

```sh
tools/gpu_lock.sh --gpu-burst --cpu-cores 1 --max-minutes 5 "rhino recovery" \
  uv run --script tools/loft-verify/fit_silhouette.py \
  scenes/stormwall_armies_v7/fit.json --levels 2 --out out/rhino_fit
```

![Three rows of Loft clay renders, with the withheld view on the right](fit_stages.webp)

Rows show neutral, proportions fitted, then the local pull fitted. The
rightmost view exposes the rump most clearly. It was excluded from search.
At 256 × 192 the measured contour errors as percentages of the longest
reference bounding-box side were as follows.

| Stage | Mean of two search views | Withheld view |
| --- | ---: | ---: |
| Neutral | 0.2982% | 0.2900% |
| Proportions | 0.0382% | 0.0884% |
| Local pull | 0% | 0% |

The run used 45 distinct candidate-view evaluations and recovered all four
offsets (+50, +30, +35, −40 mm). The targets came from the same renderer.
Zero contour error here establishes recovery at this resolution for these
controls. Real silhouettes require camera registration, matching poses and
independent checks of hidden surfaces. See the [mask input guide](../../docs/pipeline/LOFT_TOOLS_GUIDE.md#fit-geometry-to-silhouettes).
