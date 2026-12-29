# D · Where a smile begins

The full tier won both portraits, both eye crops and both smiles in my blind comparisons. Yet the far eyes look dry, the teeth nearly vanish and the second smile reads as a slit. My hypothesis is that a viewer judges expression by how the eyelid, cheek, lip and incisor move against their neighbors. The strongest rival is lighting. A shared shadow calculation can extinguish both eye reflections, and the mouth receives little fill.

Start each trial from the same full tier in `out/tier_pyramid_v1`. Hold exposure, groom, pigmentation and 17° camera fixed. Compare both subjects at five equally spaced smile settings. Record linear light and visible component IDs before judging the finished portraits blind.

## D1 · Follow the lid

The tear highlight in `tier3_caustic_eye.wgsl` follows a parabola in globe coordinates. Replace only that path with a narrow wet strip following the posed lower lid. Match its neutral width and peak brightness. I expect a small moving reflection where lid meets globe, tapering into the corner. Drop this if the original path stays within half a portrait pixel of the lid throughout, or if the strip floats in profile.

## D2 · Separate the light sources

Freeze geometry. Give the reflected rim its own visibility toward its source, then separately test oral fill at twice its current strength. Include unchanged and combined controls. Predict a readable far pupil beside a small reflection and distinct upper incisors against dark gums. Reject fill if it lifts the entire cavity equally. If the rim misses the visible cornea even without shadowing, investigate source placement.

## D3 · Roll the upper lip

The geometry manifest gives center openings of 8.63 and 3.88 mm at full smile. Preserve that individuality. Rotate the inner upper lip around its outer edge while pinning both corners and the central opening. Keep the upper teeth fixed. Expect curved tooth exposure toward the corners with a visible lip thickness. Reject if neutral closure changes, surfaces cross or the teeth look pasted on.

## D4 · Carry the cheek into the lower lid

Test a smooth cheek lift peaking at half smile against the existing linear pose. Keep both endpoints, lip contours and eye globes fixed. Compare under flat clay shading first. Predict a continuous turn from cheekbone to lower lid and earlier narrowing of the eye. If the crease instead follows triangle edges, test shared vertex normals before changing the sculpt again.

## Ten equations

| ID | Equation | What it tells us |
|---|---|---|
| D01 | `p = 2H/1024` | Orthographic half-height H gives 0.309 mm per portrait pixel or 0.086 in the eye crop. |
| D02 | `e = 16.223 y/12.6` | Invert the globe scale for optical height y to obtain mesh height e in mm before comparing lids. |
| D03 | `d = median(‖t−l‖)/p` | Compare corresponding projected tear and lid points t and l in mm along the visible margin. |
| D04 | `R = 2(n·v)n−v` | Unit corneal normal n and view v predict the reflection direction R to test against each box. |
| D05 | `ΔL = k b (Vᵣ−Vₖ)` | With rim strength k and box response b fixed, separate rim and key visibility V to predict recovered light. |
| D06 | `g = yᵤ−yₗ` | Upper and lower lip heights at center give frontal gaps g of roughly 28 and 13 portrait pixels. |
| D07 | `f = Aₜ/Aₘ` | Visible enamel area divided by open mouth area isolates exposure from brightness. Skip closed mouths. |
| D08 | `C = (T−G)/(T+G)` | Positive median tooth and gum luminances T and G measure separation independent of common gain. |
| D09 | `P(s) = P₀+sΔP+4s(1−s)u` | A cheek offset u peaks at smile fraction s of ½ while preserving the original endpoint displacement ΔP. |
| D10 | `θ = acos(clamp(n₁·n₂,−1,1))` | Neighboring unit shading normals at a shared edge expose jumps across a smooth cheek. |

## Decision

First inspect rim visibility and tooth IDs on subject 0. Reserve −30° yaw on both faces, neutral and smiling. Keep a change only if it wins three of four blind portrait comparisons there with no new contact failures. Stop after one pass through the four trials if none clears that bar.
