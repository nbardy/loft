# A · A quiet opening around the falls

G0A draws the eye upstream. In G0B and G0C a bright skylight sits directly above the falls, flattening the gorge. Breaking that alignment should help viewers spot the drop in a thumbnail.

Alternatively, open sky gives the gorge scale and the pool needs more space. Fix lights, time, exposure and material tier. Recompute shadows and reflections after geometry changes.

## A1 · Cross two crowns

In [fork_at](../../../scenes/ravine_loft/ravine_botany.wgsl), shift tip 5 left and tip 10 right by 0.6 m after the gap adjustment. Keep depths, vines and spray counts fixed against the original forks.

Expect overlapping silhouettes to halve the largest sky patch while leaving 95% of the drop visible. Reject if either target fails or a branch touches the lip during a 30 cm lateral move.

## A2 · Move the skyline

Keep every plant fixed. Shift the dip in [rear_height](../../../scenes/ravine_loft/ravine_common.wgsl) from x = 0.55 to 2.05 m. Compare with the original crest at equal dip depth and width.

The saddle should pull daylight toward the sandy bank. Reject shifts below one waterfall width or changes in sky area exceeding 20% of control.

## A3 · Give the pool more room

Leave the sky open. Slide foreground rock 1 left by 0.30 m, carrying its moss and rebuilding the bank contact. Keep the camera, water and rock size fixed. Compare against the original shoreline.

Predict a wider dark wedge leading from the bottom edge toward the reflection. Reject if the median open channel gains less than 8% of frame width, or if the extra water exposes a hard reflection boundary.

## A4 · Look past the bank

Shoot from behind the left bank. Move the eye 0.5 m left, reduce vertical field of view from 49° to 36° and aim to put the drop on the right third. Compare with a centered 36° view from that same eye to isolate framing.

Expect a dark foreground shoulder framing a glimpse of the pool. Reject if the bank hides over 15% of the drop or the centered shot wins three of five blind comparisons.

## Ten equations

At W × H = 1280 × 720, outline sky S, falling sheet F and pool. Count pixels with n. Require nonempty masks. Subscript 0 denotes control.

| ID | Equation | What it tells us |
| --- | --- | --- |
| A01 | `f = H / (2 tan(θ/2))` | Pinhole focal length in pixels for vertical field θ. |
| A02 | `Δx = f ΔX / z` | Screen shift for lateral travel ΔX at fixed camera depth z in metres. |
| A03 | `s = n(S) / (WH)` | Total sky fraction, including small gaps. |
| A04 | `b = maxᵢ n(Sᵢ) / (WH)` | Largest sky patch using four-connected components Sᵢ. |
| A05 | `q = b / b₀` | A1 targets at most 0.5. |
| A06 | `d = abs(xₛ − xₛ₀) / w₀` | Horizontal shift of the largest patch centroid xₛ in control sheet widths w₀. |
| A07 | `v = n(F) / n(U)` | Visible share of unobstructed sheet U at the same pose. |
| A08 | `c = medianᵧ L(y) / W` | Longest contiguous pool run L per row across the bottom fifth. |
| A09 | `g = c − c₀` | Absolute gain in open channel width for A3. |
| A10 | `e = abs(x_F / W − 2/3)` | Horizontal error of sheet centroid x_F for A4. Aim within 0.03. |

## Decision

A1 and A2 both missed their numerical targets in the [initial screen](RECEIPTS.md). Next compare A4 with a distant irregular ridge at [cam 0](../../../scenes/ravine_loft/ravine_loft.loft). Give separate groups of five one second per thumbnail at 320 × 180. Require four to name the falls first, beating control. Then require four of five blind preferences for realism at full size. Check G2, the held-out waterline view, once without tuning. Stop if it loses the lip or three viewers prefer control there. For A4, preserve G2 and test the new shot at both dolly endpoints.
