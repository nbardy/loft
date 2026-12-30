# E · Skin and hair at different distances

The full-tier hairline crops in `out/tier_pyramid_v1/metal_live` show texture inside forehead highlights. In the portraits, broad glossy patches remain. Subject 0 has a heavy dark hairline and subject 1 has parallel silver strands. I suspect the distance filter discards useful information about fine surface slopes. A competing explanation is that viewers respond mainly to how hair covers skin. Neither still image establishes flicker.

Compare each change alone against the full tier. Lock exposure, light, expression and strand seeds. At each of the three camera scales, translate the crop across one pixel in eight equal steps. Track the same surface points. Use a 4×4 subpixel average in linear light as a reference, evaluating each sample at the finer footprint.

## E1 · Measure texture on the face

The relief bake measures gradients on a 400 mm square. Compare the current tangent mapping with gradients transformed by each triangle's physical dimensions. Leave the rest-space skin cells alone. Test an oblique temple beside a frontal forehead. Expect a crease of equal physical slope to catch similar light under matched illumination. Drop the correction if it fails to reduce slope error against finite differences on the mesh.

## E2 · Preserve unresolved slopes

At portrait distance the dome contribution vanishes even head-on. Compare the fade with a version that retains the variance of unresolved slopes in the sharp reflection. Keep the broad lobe and pigment fixed. Predict a softer, steadier forehead highlight with similar integrated brightness. Reject if the peak merely dims or the moving crop sparkles more than the control.

## E3 · Isolate diffuse scattering

The skin shader wraps light around the terminator, then the finish pass mixes nearby diffuse samples. Test each independently and together with the same specular plate. Measure the red and blue transitions beside the nose and across the lower lid. Predict that removing one operation restores cheek shape while preserving a warm shadow edge. Stop if the waxy patch follows only the isolated reflection.

## E4 · Separate hair coverage from shine

Compare the existing additive hair resolve with depth-sorted subpixel coverage on small hairline and beard patches. First use constant gray fibers over white, then restore shading and the scalp undercoat independently. Predict steadier gaps between roots during translation. If gray coverage already matches but silver wires persist, abandon the resolve change and test strand grouping at fixed total fiber length.

## Ten equations

| ID | Equation | What it tells us |
|---|---|---|
| E01 | `q = 400(u,v)` | Normalized atlas coordinates u and v give bake coordinates q in nominal mm. |
| E02 | `J = ∂x/∂q` | On each triangle J maps atlas steps to surface steps at mesh position x in mm. |
| E03 | `g = J(JᵀJ)⁻¹∇q h` | For full-rank J, the tangent gradient g reproduces height h changes along both atlas axes. |
| E04 | `p = 2H/(1024 max(abs(n·v),0.15))` | Half-height H and unit normal and view n and v give the shader footprint in mm. |
| E05 | `p₀ = 316/1024 ≈ 0.309 > 0.225` | Even the minimum portrait footprint exceeds the dome cutoff. Hairline and eye minima are 0.113 and 0.086 mm. |
| E06 | `σ² = mean(‖s‖²)−‖mean(s)‖²` | Within a pixel, bounded detail slopes s retain spread even when their mean cancels. |
| E07 | `a² = r⁴ + 0.0036 + kσ²` | Trial GGX width for perceptual roughness r. Keep the source term and fit k on one patch. Zero recovers baseline. |
| E08 | `D = Σ(wᵢ Lᵢ)/Σwᵢ` | Accepted ring weights w and diffuse light L must preserve a constant field per channel, including the center. |
| E09 | `T = exp(Σ log(1−αᵢ))` | Independent fragment coverages α below one predict background transmission T. Overlapping fibers can violate independence. |
| E10 | `F = rms(Δ(Y−Yref))` | Frame differences Δ of tracked luminance error against the sampled reference isolate excess shimmer. |

## Decision

Start with E2 on subject 0's forehead. Reserve subject 1 at 35° yaw through a smile and a camera translation. Require at least 20% less luminance error against the reference, no increase in F and a blind portrait win. Stop tuning if only the macro improves.
