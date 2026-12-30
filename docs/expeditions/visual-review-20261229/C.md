# C · Where the light comes from

A change to the shader settings also moved the suns used to light surfaces that feed indirect bounce. At the same time, a portrait camera orbit rotates the key and rim with it. Both can make a shading improvement look better from one angle and inexplicably worse from another. My counterargument is that the light already explains the large shapes. If a neutral clay pass still looks like stacked balls and tubes, spend the next hour on form.

## C1 · Put the light back in the scene

Compare the [current gather](../../../stdlib/lighting/canopy_bake.wgsl) with the two direction vectors and weights in each scene at `c8f6259b`. Keep direct light, shaders, camera, exposure and material tier fixed. In North Shore the strongest donor direction switches sides. Predict a larger change there than in the gorge. The [first experiment](RECEIPTS.md) measured that change. Separate direction from transmission next by toggling them independently. Stop at a documented lighting choice if the difference disappears in the indirect pass.

## C2 · Keep the first directional moment

Reuse the existing eight opposite pairs of rays. Store the mean and three signed RGB moments of incoming **bounce**. Keep the existing sky-opening term separate. Put gray cards on both sides of a trunk. Equal gray values under a bright bank on the left and a dark bank on the right would falsify this implementation. Test a symmetric two-window room too. If its first moment cancels as expected, use C3 to ask whether that loss matters.

## C3 · Spend directionality where it matters

Use the [nine-term diffuse basis](../../../stdlib/lighting/directional_irradiance.wgsl) from [Fern Bank](../../../scenes/fern_bank/transport.wgsl) on a small fixed lattice. Compare mean, first order and second order from the same 48 directions, then vary sample count separately. Compare against converged cosine-weighted integration on held-out receiver normals. Predict a visible gain under overhangs. Reject if negative ringing or grid leakage dominates. The quadrature integrates products of basis functions exactly. Sharp shadows exceed its bandwidth.

## C4 · Turn the light without turning the camera

For heads render a fixed key, then an equal-illuminance rectangle subtending 10°, 25° and 45° at the nose. Lock the rim, camera, skin and exposure. In a second test, orbit the camera under world-fixed light. Track one mole and the highlight beside it. A highlight that sticks to the mole with changing half-vector calls for a specular or coordinate audit. A readable gaze at all three angles with unchanged skin favors light placement before another scattering model.

## Ten equations

Let L be linear RGB radiance, ω a unit direction toward a source, n a unit normal and ⟨ ⟩ an equal-weight mean over the full sphere. Compare linear quantities before grading.

| ID | Equation | What it tells us |
| --- | --- | --- |
| C01 | `μ = n·ω` | Positive cosine faces the source. Flip the normal as a sign test. |
| C02 | `h = max(μ,0) + τ max(−μ,0)` | The canopy donor admits rear light with weight τ. This is an approximation for occupied cells. |
| C03 | `s = Σⱼ wⱼ Vⱼ (0.28 + 0.72 hⱼ)` | Current two-direction donor gain, weights summing to one and transmittances V. Direct sun uses a different path. |
| C04 | `E/π = 4 ⟨L max(μ,0)⟩` | Diffuse irradiance E divided by π. A uniform environment gives its own radiance. |
| C05 | `m = ⟨L⟩` | A scalar per color has no orientation. Rotating the receiver cannot change this term. |
| C06 | `v = ⟨Lω⟩` | One 3-vector per color captures imbalance. Equal opposing sources cancel here. |
| C07 | `E₁/π = m + 2 n·v` | First-order Lambert convolution. Check signed values before any negative clamp. |
| C08 | `E₂/π = E₁/π + (15/8)⟨L(μ²−1/3)⟩` | The second-order term distinguishes an opposing pair from uniform light. |
| C09 | `Eₐ = ∫ₐ L V max(n·ω,0) max(−nₐ·ω,0) / r² dA` | A one-sided panel of normal nₐ at distance r. Scale panel radiance to match the gray card before comparing softness. |
| C10 | `e = Σ‖E−Eref‖₂ / max(ε,Σ‖Eref‖₂)` | Relative error over held-out cards. Supply a positive dark floor ε in irradiance units. Report dark cards separately. |

## Decision

Run C1 before C2. For C2 and C3 require at least 20% less relative error and wins on two of three masked cameras. The threshold is a proposed spending rule. At 384 × 480 a single RGBA16F plane costs 1.40625 MiB. A simple four-plane layout adds 4.22 MiB over one, nine planes add 11.25 MiB. Count reads and time on a quiet device separately. If neither wins, test [A](A.md) or [B](B.md).
