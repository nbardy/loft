# B · Trees that grew on this bank

The right trunk reads as a pole in both mottled N2B and streaky N2A. Test whether wood bending around obstacles makes it feel alive, from roots meeting stone to fibres enclosing a wound.

Bright pigment boundaries could overwhelm adequate geometry. Repeat each comparison in matte gray with normals and shadows intact. If four of five viewers find the original gray trees convincing, stop adding geometry.

## B1 · Follow the bank

The [redwood relief](../../../stdlib/botany/trunk_relief.wgsl) already flares at the foot. Extend two lobes of tree 16 into tapering roots, each 1.5 basal radii long. Wrap one around a stone and seat both in the triangulated bed. Compare with the untouched flare.

Expect daylight under one arch and contact shadows at the tips. Reject floating tips, exposed intersections with stone or two hidden toes in N2.

## B2 · Grow toward a gap

[branch_fork](../../../scenes/north_shore_v7/planting.wgsl) already tests five headings. Among headings preserving the light opening, favor tips seeing more sky. Rotate whole forks with sprays against the clearance-only control. Hold branch counts, heights and lengths fixed.

Expect longer silhouettes in open air. Reject gains below ten percentage points in tip exposure or any branch crossing the flame in N0.

## B3 · Carry a wound through the grain

Use the existing [healed_knot](../../../scenes/north_shore_v7/world_passes.wgsl) on tree 16. Divert the two closest large grooves around its shoulders and reunite them above it. Match groove depth and keep the wound, pigment and mesh resolution fixed. Compare with the current continuous flutes under left and right raking light.

Expect highlights to exchange sides around the same scar. Reject if the grooves cross the exposed center, vanish under reversed light or leave fewer than four sectors per cycle.

## B4 · Expose the fallen trunk

Replace the lower-left log’s toothed cap with three uneven splinters following the end tangent. Split the upper strip back 0.4 m. Keep axis, bark colors and water level fixed against the original.

Predict a readable forked end with a dark gap between pale fibres. Reject if the gap projects below three pixels in N2 or a splinter looks detached in a side view.

## Ten equations

Work in metres on the [site](../../../scenes/north_shore_v7/site_common.wgsl). R is basal radius, u runs from 0 at the root shoulder to 1 at the tip and y points up. Subscript 0 denotes control.

| ID | Equation | What it tells us |
| --- | --- | --- |
| B01 | `L = 1.5 R` | Root reach for tree 16 with R = 0.46 is 0.69 m. |
| B02 | `r(u) = R (0.25 − 0.20u)` | Taper from a broad shoulder to a 23 mm tip radius. |
| B03 | `b = Σᵢ λᵢ yᵢ` | Bed height from triangle heights yᵢ and horizontal barycentric weights λᵢ. |
| B04 | `g = y − r − b` | Vertical clearance for root center y and vertical half-depth r. Require negative g at each tip. |
| B05 | `a = Σⱼ openⱼ / 32` | At each tip cast 32 fixed, equal-area upper hemisphere rays. Each openⱼ is 1 if it misses other crowns, else 0. |
| B06 | `Δa = mean(a − a₀)` | Exposure gain across corresponding branch tips against control a₀. |
| B07 | `p = 2πR / 96` | Nominal basal spacing on the redwood mesh, about 30 mm. |
| B08 | `k = 96 / m` | Samples per cycle for highest angular harmonic m, currently 4.36 at 22. |
| B09 | `t = v / norm(v)` | Fibre direction from end derivative v of the bowed centerline. |
| B10 | `w = H D / (2z tan(θ/2))` | Projected width of a front-facing gap D at depth z, image height H and vertical field θ. |

## Decision

Start with two gray crops of tree 16 in N2, [cam 2](../../../scenes/north_shore_v7/north_shore_v7.loft), changing only B1. Require four of five blind viewers to judge B1 more firmly rooted. Restore color and check the full N2 frame and held-out N0 once. Stop if B1 gets fewer than four votes in N2 or three prefer the original N0.
