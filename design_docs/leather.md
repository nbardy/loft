# Soft hide under a satin finish

**First implementation · 22 December 2026** · [Move the lamp](../scenes/fired_hearth/review/leather.html) · [Saddle and bent strip](../scenes/fired_hearth/review/satin/index.html) · [Scene settings](../scenes/fired_hearth/saddle.json)

**Decision.** Start with a bent strip of the existing chestnut hide. Keep a dark, warm body visible through a broken satin reflection. Polish should follow the raised grain. A loaded bend should lighten between highlights. A cut should show pale fibres and a soft grazing response. The protected leather under the keeper should remain quiet. At riding distance we want a legible separation between the brown straps and blue pad.

## What runs now

[The saddle](../scenes/fired_hearth/lib/rider_materials.wgsl) and [the bench](../scenes/fibre_study/study.wgsl) share [the finish](../stdlib/materials/leather_finish.wgsl). Loft maps bend, work, groove and contact to polish, pull-up, damage and compression in [leather_history](../stdlib/materials/continuum_leather.loft). WGSL reads registered slope moments, computes the optical depth and evaluates the three surface areas. The artist still sets variant, seed, wear and scuff.

- At every distance, the shader reads the same two donor projections. The previous close-up path switched to a differently seeded patch. The outer surface now carries 42% of the donor slope and 0.42² of its unresolved variance. This fitted fraction softened the mottled crowns. The tradeoff at extreme magnification is the 0.1 mm donor resolution.
- GGX and Charlie use Loft’s 64² DFG texture for directional albedo. Small polynomial fits approximate the hemispherical means. The repeated internal return uses normal-incidence absorption as an approximation. The single reflection per area, pressure masks and oil model are artistic choices. They have no measured hide calibration.
- The two tapered supports have separate charts for their seams. The curved bow still uses a local projection. Contact and bend masks stand in for accumulated work. The belt does not yet deform under the tongue.
- The bench divides the full response by a mixture of cosine and two visible-normal densities and traces one secondary ray. The card affects that ray only. The saddle reuses the diffuse probes with weights around the mirror direction of the geometric normal. The sky is a gradient. The sun stays in the direct term. No new field queries or compiler features were needed.

### Measurements from the compiled shaders

These are CPU evaluations of the compiled Loft programs. The close views reuse the same primary hits and shadow depths. The four-sample wind profile traces the full frame. The desktop and phone review uses WebP previews. All energy and component checks precede grading and compression.

| Check | Observed | Scope |
| --- | --- | --- |
| Unit white furnace | Max absolute error 0.001316 | 96 configurations, each integrated on 192 × 384 midpoint directions |
| Dyed furnace | Max channel 0.40951, max absolute error of uniform fill estimate 0.001132 | One chestnut recipe under unit light |
| Light and viewer exchange | Max absolute difference below 0.00000001 sr⁻¹ over 24,576 pairs | Local BRDF, without visibility or normal changes |
| Coverage | Max sum error 0.00000012 | 40,000 fixed points per finish per footprint |
| Mean gloss in unit sky | Polished 0.0288315 → 0.0286980, worn 0.0180496 → 0.0179607 | Footprint 0.08 → 0.32 mm, shifts of 0.46% and 0.49%. This measures the integrated estimate, not the height of a moving glint. |
| Linear channel sums | Max absolute RGB difference 2.39 × 10⁻⁷ | Both body + gloss + nap and lamp + sky + local agree with total. The brightest channel reached 1.441 before display clipping. |
| Open, black, warm | Mean linear RGB (0.111, 0.046, 0.025), (0.098, 0.036, 0.015), (0.144, 0.046, 0.017) | 300 × 212, x in [98,128), y in [62,150), channel 11, 32 samples, fixed lamp and camera |

The furnace sweeps view cosines 0.05, 0.1, 0.2, 0.4, 0.6, 0.8, 0.95 and 1. Each pure area and a 58/27/15 mixture use paired roughnesses (0.40, 0.60), (0.49, 0.72) and (0.58, 0.84). White uses unit pigment and zero absorption. Dyed uses body (0.24, 0.095, 0.036), fibres (0.32, 0.153, 0.065) and optical depths (0.07, 0.19, 0.32). Computing the half-angle cosine as |v+l|/2 fixed a grazing rounding error in the exchange check.

[The bench recipe](../scenes/fibre_study/satin.json) records every displayed light, view, card, scale and channel. Channels 1–5 show pigment, normal, roughness, area weights and optical depth. Channels 6–12 isolate body including thread, gloss, nap, sky, local return, total and lamp on the strap. To measure the card test use its settings with channel 11. Capture floating-point output at the fragment return. WebP and the display target cannot recover values above one.

Across the same 40,999 girth pixels as the [earlier study](../scenes/fired_hearth/review/saddlery/index.html), polished median / p99 display luma changed from 85 / 128 to 92 / 139. Worn changed from 75 / 110 to 85 / 118. The new finish is brighter in these close views. In the [riding profile](../scenes/fired_hearth/saddle_profile.json) both the pad and strap are still very dark. Next isolate the fill in that shot and test physical compression under the buckle. A converged multi-bounce comparison, identical-point adapter test, motion check and native GPU verification remain open. Do not infer native frame time from CPU previews.

### Why side light revealed blotches

[Compare the two lamp positions](../scenes/fired_hearth/review/satin/index.html#grain) with the satin pass at `6fc4b43f`. Broad millimetre-scale noise affected both the dye and the surface tilt. Side light made the variation easy to see. The new finish scales those effects together by 0.18 → 0.84 as the leather ages, with the square of that scale applied to their lost slope variance. The underlying donor grain, pores, contact and scuff masks stay in place. This is a material change shared by both views. No lamp-specific branch or image filtering is involved.

For each 510 × 360 render take the uncompressed display luma between the punch row and seam, x in [164,248) and y in [24,336). Average nonoverlapping 12 × 12 blocks, or about 3.15 mm per block. Subtract a quadratic fit across each row of seven blocks to remove the slow lighting gradient. Measure the RMS residual for broad variation. Measure RMS horizontal second differences on the original pixels for fine contrast. This latter measurement includes sampling noise.

| Lamp | Broad RMS before → after | Fine RMS before → after | Mean luma change |
| --- | --- | --- | --- |
| 1, side light | 2.420 → 0.912 | 8.830 → 8.868 | +0.23% |
| 4, highlight | 1.747 → 0.879 | 9.889 → 10.067 | +3.05% |

### How much simulation the pad needs

[Paint the pad weights](../scenes/fired_hearth/review/satin/index.html#pad). The [browser study](../scenes/fired_hearth/review/satin/pad.js) isolates the compressed felt. The mounted scene still evaluates [an authored field](../scenes/fired_hearth/colossal_rhino_deck.loft). The study uses its 2.04 m span, 0.83 m girth spacing, 123 mm unloaded thickness and 78 mm loaded thickness at the default settings. Curvature, contact bevels and stiffnesses are illustrative.

The 65 unknowns d are changes in thickness in millimetres, spaced 31.875 mm apart. D² takes the second difference over each consecutive triple. M takes the mean of each consecutive 13-point window. A regional mean penalty encourages nearby material to rise as the band compresses the pad. Felt can still lose volume. Solve the following constrained quadratic from the compressed carrier with 40 alternating projected Gauss–Seidel sweeps.

```text
2 E(d) = ||d||² + 0.65 ||D² d||² + 4 ||M d||²
roof = −girth_depth + 180 smoothstep(105, 180, distance_to_strap_centre)
carrier = min(0, roof)
max(16 − 123, carrier − 70 weight) ≤ d ≤ min(roof, carrier + 70 weight)
```

A dark pixel pins the pad to the carrier. A bright pixel permits 70 mm of displacement, subject to the hard stops. This follows the authoring idea of a [Chaos maximum distance map](https://dev.epicgames.com/documentation/unreal-engine/API/Plugins/ChaosClothAssetEngine/FClothEngineTools/GetMaxDistanceWeightMap). No UE assets are loaded.

A fixed map needs just two moving inputs. Bake 17 depths per girth from 0 to 97.5 mm into signed 16-bit displacements in 1/256 mm units. Bilinearly interpolate four profiles and project back onto the same bounds. The result costs 37,570 bytes per section and 260 scalar fetches for all 65 heights. Editing the map invalidates the bake. The review also runs the full solve to display the error.

Run `node tools/loft-verify/saddle-pad.cjs` for 66 depths × 21 load shifts × 65 points per map. For the default map the cache differs by 0.057 mm RMS and 1.383 mm max. Pinning nodes 12–25 gives 0.039 mm RMS and 1.395 mm max. Neither map violated its travel limits or the contact plane at sampled points. These are interpolation errors, independent of the unknown physical error of a 1D model.

**Next use the solved height as a function of distance across the girth and stride load.** The contact distance in the geometry, the rest chart and the lighting pass have to agree. Keep buckle and strap offsets on the same surface. Compare against the current folds for a full stride. For free hems or sideways sliding, test a moving sheet using [Loft's existing contact and tether functions](../stdlib/physics/xpbd.loft). [The cloth demo](../stdlib/physics/cloth_drape.wgsl) has its own garment pins and colliders. It does not read the rhino.

[NeDO](https://zhoujingyu.com/nedo.pdf) learns an iterative update from energy gradients and recent updates. A learned step becomes attractive if the sheet needs many iterations with changing contact. It would still need a force model, a way to enforce contact, and validation on the moving mount. The [reference implementation](https://github.com/zhojyu/nedo) lists a Linux CUDA test environment. This study uses no trained model and makes no GPU speed claim.

## Original design and baseline at `cae58155`

The audit and targets below describe the starting shader and design intent. The implementation and results above take precedence where the approximations differ.

The CPU preview at the girth camera gives us a control. Over 40,999 strap pixels where both primary samples hit the strap, median display luma moved from 76 to 75 on an 8-bit scale. The 99th percentile fell from 166 to 110. With the revised surface held fixed, enabling the nearby light calculation moved that percentile from 111 to 110. Median buckle luma moved from 78 to 72 in the same lighting comparison. These are graded pixels. Use linear radiance to measure energy.

In the baseline `harnessFinish`, the sun got the full BRDF. The entire indirect term was `finish.albedo * fill`. A bright patch of sky cannot move across the polished strap when the camera moves. Multiplying that fill by a larger blue value would brighten the entire strap.

| Part of Loft | Already here | What this shot still needs |
| --- | --- | --- |
| [Continuum leather](../stdlib/materials/continuum_leather.wgsl) and [bake](../stdlib/materials/continuum_leather.loft) | Four hides, two registered donors, pores, scuffs, pressure, wear, seams, GGX and sheen. Chestnut has 0.1 mm texels over 25.6 mm. | Keep the donor generator. Expose the finish state before colour, roughness and sheen collapse into a single surface. Separate polishing, oil movement and damage. |
| [Saddle adapter](../scenes/fired_hearth/lib/rider_materials.wgsl) and [study](../scenes/fibre_study/study.wgsl) | Both call the same base evaluator. The saddle then changes colour, normals, roughness, F0 and sheen. The study uses its own stitches and a pigment-only return. | One finished surface for both consumers. Leave buckle distance, thread, pose and part identity in the scene. Test the same point under the same incident light. |
| [Continuum filtering](../stdlib/materials/continuum.wgsl) | Metric footprints, raw slope moments, pullback, positive covariance, ray cones. | Register the extreme close-up with the bake. The current exact branch uses a part-salted seed on one dominant plane. The [deposit](../stdlib/materials/continuum_leather_deposit.wgsl) uses the recipe seed, then sampling shifts three tiles per active plane. These can show different pores on zoom. Scene-added slopes also need a variance budget. |
| [BSDFs](../stdlib/materials/bsdf.loft), [layers](../stdlib/materials/layers.loft), [OpenPBR](../stdlib/materials/openpbr.wgsl) and [DFG](../stdlib/materials/dfg_lut.loft) | GGX, film, porous response, Charlie sheen, coat, diffuse transport, directional albedos, sampling and PDFs. | Reuse these primitives. The present leather diffuse uses view Fresnel alone. Swapping the two directions changes it. Give the finished stack a reciprocal response and validate its directional energy. |
| [Mounted lighting](../scenes/fired_hearth/standing_rider_finish.wgsl) and [sculpt pass](../scenes/fired_hearth/colossal_rhino_studio.loft) | Direct shadow, six cones with three probes each, representative diffuse return and a scalar opening for metal. | Keep the angular distribution through the leather evaluation. The opening alone cannot describe a window reflected in a curved strap. Bind the lookup on mounted paths and preserve the existing unmounted path. |
| [Meta-engine](../docs/META_ENGINE_ARCHITECTURE.md) | Retained bakes, realtime IBL, history, cinema transport, [furnace probes](../stdlib/probes/white_furnace.loft) and study schedules. | Wire the same finish into direct lighting, indirect lighting and a reference sampler. Add controlled material and light outputs for the same hit. The default cinema material call only has ID and point. The adapter needs a rest chart, footprint and frame too. |

## 1 · Define the geometry of one sample

Author one set of values per hide. An artist should still be able to select chestnut, a seed, wear and scuff. The study exposes extra variables to diagnose them. The shot supplies a rest chart in metres, grain direction, bend, pressure, distance to a cut and abrasion history. A patch on a boot and a patch on the saddle with the same inputs should match.

Use signed arc length along a strap and signed distance across it. Fold the distance with absolute value only for symmetric edge masks. Use arc length and periodic circumference on round supports. Give each support a stable part key. Part 39 currently receives a dummy transverse coordinate. Transport the grain tangent with the deformation gradient, the normal with its inverse transpose, and reproject the tangent onto the final normal plane. Keep the chart fixed to the hide as the deck rocks.

A first bend estimate uses consecutive centreline samples with spacing Δs. Let t be the unit tangent, n the outward normal of the visible face and h the actual leather thickness. For pure bending the outside stretches when curvature points away from n.

```text
κ = n · (t_next − t_prev) / (2 Δs)                        [1/m]
ε = max(0, length_now / length_rest − 1 − h κ / 2)       [strain]
P = smoothstep(0.01, 0.07, ε)                             [pull-up]
B = 1 − exp(−work / work_scale)                           [burnishing]
A = 1 − exp(−abrasion / abrasion_scale)                   [exposed nap]
```

Use a pressure × sliding-distance integral for work, with separate thresholds for abrasive sliding. Start with the existing authored contact, edge and tongue masks as proxies. Persist history only if actual rubbing must accumulate. Rest lengths and work are unavailable from a single SDF hit. Derive them along the centreline or label them as proxies. Neither camera distance nor current sky visibility belongs in the wear state.

For the first patch use polish C in [0,1] on intact leather, supplied by B and a filtered grain-crown mask. Use A for missing leather finish. Combine by **area**.

```text
w_polished = (1 − A) C       w_dry = (1 − A)(1 − C)       w_nap = A
f = Σ w_j f_j
```

The weights sum to one. If a donor is already compressed, use its reduced slopes directly. Do not flatten them by the same pressure a second time. Keep wax on high points and dry fibres in cuts. Do not apply the existing pull-up colour shift again when modelling the same displaced oil as absorption.

## 2 · Light entering and leaving each patch

All directions point away from the surface. Use a common normal for the first experiment. Let u = n·l, v = n·ω for lamp and viewer, H = normalize(l + ω), z = n·H. Return zero outside the upper hemisphere. All colours are linear RGB. BRDF values have units of inverse steradians. Multiply by incident cosine once at integration.

**Starting parameters for the sketch.** These are hypotheses for a fitting exercise. They are not measurements of a particular leather.

| Patch | Top response | Perceptual roughness | Substrate reflectance ρ | One-way RGB optical depth τ |
| --- | --- | ---: | --- | --- |
| Polished | GGX, η = 1.46 | 0.46 | (0.240, 0.095, 0.036) | (0.07, 0.19, 0.32) × (1 − 0.70 P) |
| Dry grain | GGX, η = 1.42 | 0.70 | same | 0 |
| Open fibres | Charlie × 0.12 | 0.68 | (0.320, 0.153, 0.065) | 0 |

Use **one interface per patch**. A surface lobe S above a dyed body accounts for its own reflection. The exposed-fibre patch replaces that lobe. Keep metallic zero. For polished and dry patches use Loft's existing [correlated GGX](../stdlib/materials/continuum.wgsl), following the [microfacet model](https://pbr-book.org/4ed/Reflection_Models/Roughness_Using_Microfacet_Theory).

```text
α = max(0.001, r²)                         F₀ = ((η − 1)/(η + 1))²
F = F₀ + (1 − F₀)(1 − l·H)⁵               q(x) = √(α² + (1 − α²)x²)
D = α² / (π [1 + (α² − 1)z²]²)
S_GGX = D F / [2 (u q(v) + v q(u))]
S_nap = 0.12 (2 + 1/r) (1 − z²)^(1/(2r)) / [8π (u + v − uv)]
```

The nap branch matches the Charlie/Neubelt form of [eval_sheen](../stdlib/materials/openpbr.wgsl). Define directional reflectance R(x) as the integral of S(x,l) times incident cosine over the hemisphere. Define a cosine average ⟨h⟩ = 2 ∫₀¹ h(x) x dx. For isotropic GGX, R = F₀ DFG.r + DFG.g. For nap use 0.12 DFG.b. Check the table against direct integration before trusting its grazing edge. If the lobe changes, its table must change too.

**The proposed approximation.** Use [Beer attenuation](https://pbr-book.org/4ed/Volume_Scattering/Transmittance) on the way in and out. Fit optical depth τ = σₐ d, with absorption in inverse metres and depth in metres. A photograph cannot independently determine both. This is an effective local scattering model inspired by [layered transport](https://pbr-book.org/4ed/Light_Transport_II_Volume_Rendering/Scattering_from_Layered_Materials). It does not solve refraction through individual pores.

```text
m(x) = √(1 − (1 − x²)/η²)                 [internal cosine]
T(x) = exp(−τ / m(x))                      [use 1 when τ = 0]
g(x) = (1 − R(x)) T(x)                     [available passage]
b = ⟨R⟩ exp(−2τ)                           [approximate internal return]
f_j(l,ω) = S_j(l,ω) + ρ g(u) g(v) / [π (1 − ρ b)]
```

The denominator sums repeated diffuse returns with ratio ρb. The internal return b is a bounded modelling choice. It ignores internal angular detail and total internal reflection. Use a measured or traced reference to decide if it earns its cost. Match RGB absorption first. Spatial diffusion across the surface is a separate experiment, justified only by a visible edge-spread error.

**Why the budget closes.** Each factor is nonnegative. For R ≤ 1, ⟨g⟩ ≤ 1 − ⟨R⟩ ≤ 1 − b. Thus ρ⟨g⟩/(1 − ρb) ≤ 1 in each channel. Under unit uniform illumination the outgoing result is

```text
E(v) = R(v) + ρ g(v) ⟨g⟩ / (1 − ρ b) ≤ R(v) + g(v) ≤ 1.
```

For a white body with zero absorption E = 1. Handle a perfectly reflecting top by skipping the body. Reciprocity follows by swapping u and v. Both results carry over to the weighted patch mixture. The proof assumes the same projected measure for all lobes. With perturbed normals test the geometric hemisphere separately, reject light from below it and verify any shading-normal correction in both transport directions.

**Predictions before fitting.** For a white lamp at normal incidence, the isolated top peak πS equals F₀/(4r⁴). This gives 0.1952 polished and 0.0314 dry. At equal 35° incidence and view, displacing all the oil in the sketch raises the sealed green two-pass transmission by about 1.34×. The surface peak stays fixed. At fixed R and coverage the body brightens wherever P rises. This is the visual distinction between a lighter bend and a travelling reflection.

### What the numerical sketch actually did

The baseline leather diffuse term multiplies by 1 − F(view) alone. For a view cosine of 0.2 and a lamp at normal incidence, swapping directions changes that factor by 32.768% relative to its normal-view value, even before cosine weighting. This is a useful regression case. Test the BRDF itself, excluding incident cosine.

With 65% polish on intact grain, 6% exposed fibres, and the viewer at +35°, the sketch produced the following linear luminances relative to a white card facing the lamp.

| Lamp | Oil displaced | Dyed body | Surface reflection | Fibre sheen |
| --- | ---: | ---: | ---: | ---: |
| −35° | 0% | 0.08256 | 0.15681 | 0.00000 |
| +35° | 0% | 0.08256 | 0.00510 | 0.00117 |
| +35° | 100% | 0.09239 | 0.00510 | 0.00117 |

The reflection fell about 31-fold as the lamp crossed the normal. At fixed lamp angle, oil displacement brightened the body by 11.9% with the reflection unchanged. This isolates one mechanism. Real bends also change the normal and may change surface coverage.

The browser tabulates R at 129 view cosines with 80 × 160 midpoint samples over cosine and azimuth. A second calculation integrated the top at 256 × 512 and the transmitted body at 2,048 cosine samples. Across three lobes and eight view cosines from 0.05 to 1, the largest absolute deviation from one for a lossless white body was 0.00513. The largest absolute BRDF mismatch over 1,152 direction swaps was below 10⁻¹⁵ sr⁻¹ in JavaScript double precision. These checks cover the local equations and numerical quadrature. Repeat them with the shader, DFG table, production frames and f32 precision.

## 3 · Filter grain and finish together

Fix registration before adding detail. Evaluate the same donor seed, tile shifts, blend weights and projected bases on both sides of the 0.28–0.85 texel transition. Alternatively remove the unrelated exact branch in the test and carry only registered residuals. At 1200 pixels across 12 / 96 / 480 / 1800 mm the footprints are 0.010 / 0.080 / 0.400 / 1.500 mm per pixel. A 0.4 mm pore spans 40 / 5 / 1 / 0.27 pixels. It must stop drawing a discrete pit on the way to the last two views.

For a slope s, filter its mean μ, raw second moment Q and r⁴. Transform slopes through the chart Jacobian J before combining moments. Include the mean difference between patches by mixing raw moments first.

```text
μ' = Jᵀ μ                    Q' = Jᵀ Q J
C = PSD(Q' − μ' μ'ᵀ)         C_lost = Σ (1 − gain_k²) C_k
r_eff = [mean(r⁴) + trace(C + C_lost)/2]^(1/4)
```

Use this Continuum approximation once per represented band. C_k describes an independent analytic residual, never one already in Q. A coherent slope scale k acts as k on the mean and k² on Q. Move finish adjustments before the variance fold. Keep distinct polished and dry lobes through minification if a single fitted lobe loses the highlight. Filter the joint weights ⟨(1−A)C⟩ when crowns and abrasions correlate. Measure the error of multiplying filtered means before allocating a new channel.

## 4 · Deliver light to the material

The target integral is Lₒ(ω) = ∫ f(l,ω) Lᵢ(l) V(l) u dΩ. Include visibility in incoming radiance or in V, exactly once. Use one radiometric convention throughout. A white Lambert surface returns L under a uniform sky of radiance L. The current key multiplies the BRDF by π. Calibrate that key on a white card before reusing it.

1. **Reference.** Sample the actual sun or studio lamp separately from the sky. Trace the bent strap, blue felt and a bright neighbouring card. Compute direct, sky, first return and further returns separately. Advance the cone at each hit with `continuum_advance_cone`. Begin with cosine sampling for a correctness baseline. For convergence mix cosine and GGX visible-normal proposals. At each continuation evaluate the entire mixture, not only the selected patch.

   ```text
   p(l) = q₀ u/π + Σ q_j p_visible_j(H | ω)/(4 |ω·H|)
   throughput_next = throughput × f(l,ω) u / p(l)
   ```

   Keep q₀ positive to cover nap and body, with all q summing to one. Invalid reflected directions contribute zero under the original proposal. Do not silently resample. If both lamp and BSDF sampling can reach the emitter, combine their solid-angle PDFs with the power heuristic or exclude that contribution from one estimator. Double the sample count until two independent estimates agree to within 1% on the chosen bright patch.

2. **Mounted approximation.** Keep the current six azimuths, three distances and central AO weight for a first comparison. Record incoming RGB before summing. Use the same directions for the body with normalized cosine weights (centre ¼, ring ⅛ each). For a uniform sky use the analytic E above as a control. A six-direction ring undersamples the glossy peak. For specular use a roughness-prefiltered sky around reflect(−ω,n), scaled by directional reflectance. Estimate blocked sky in that direction and replace the blocked fraction with a filtered nearby return. Check a black card followed by a warm card at the same position. Keep the sun out of the sky map if it is already evaluated directly. Avoid applying ambient occlusion again.

3. **Cost ceiling for the first version.** Preserve the existing maximum of 18 near-field probes per shaded sample. Reuse their angular visibility first. If directionality fails, redistribute taps toward reflection and compare with the reference. Reuse the two 256² donor chains (3,495,240 bytes at 20 bytes per texel) and existing 64² RGBA16F DFG (32 KiB logical size). Hypothesis for ⟨R⟩ is one 64×1 RGBA16F strip of cosine-averaged DFG bases, 512 bytes before alignment. A constant per fitted roughness is sufficient for the swatch. No per-hit angular integration, persistent full-frame layer buffer or extra donor bank in the first pass. If an unresolved lobe must be merged, prove the energy bound below. Measure native p95 separately in a clean reservation. Current CPU previews give no GPU timing estimate.

## 5 · Where the work belongs in Loft v2.1

**First implement one finish with two consumers.** The proposed data flow below is pseudocode. Keep the existing recipe, seed and live controls as the author interface.

```text
rest chart + footprint + pressure / pull / abrasion
    → existing registered donor samples and residual slopes
    → patch weights, normals, roughness, pigment, optical depth
    → evaluate the same response for any pair of directions
    → study lamp | mounted sun and sky | sampled reference
```

| Stage | Change | Boundary |
| --- | --- | --- |
| 0 · Retained data | Keep [the leather bake](../stdlib/materials/continuum_leather.loft). Wire [DfgLut](../stdlib/materials/dfg_lut.loft) on mounted and study paths. Cache any measured mean response by roughness. | Changing seed or recipe invalidates donors. Moving a light, changing pressure or adjusting wear leaves them intact. |
| 1 · Material | In `stdlib/materials/continuum_leather.loft` put the pure wear mapping, optical-depth math and directional budget. Reuse the existing GGX and sheen conventions. Preserve the old signatures as the control until the study and mount agree. | Keep bank reads, derivative-sensitive sampling and packed moment access in WGSL. A shared function should see physical inputs, never a rhino ID, camera, visibility or sun colour. |
| 2 · Transport | In [the mounted schedule](../scenes/fired_hearth/colossal_rhino_studio.loft) and [fibre study](../scenes/fibre_study/main.loft) bind the same response. Preserve the unmounted, wind and crowd binding layouts. Test a narrow reference adapter with an explicit BRDF, sampler and PDF. | New stages can use [v2.1 imports and binding aliases](../docs/spec_cards/schedule.md). Keep existing template boundaries where necessary. Pointwise fusion belongs on compatible display transforms. Ray queries and neighbourhood filters need their own passes. |
| Verification | Use the current punched strap (`specimen=3`), add a bent section and two cards, then compare the rider. Export linear pigment, roughness, normals, coverage, optical depth, body, reflection, nap, sky and local return separately. | Use sequential diagnostic views at locked sample indices. The current study channels show pigment, normal and roughness and its beauty result is displayed. Capture floats before the display transform. Keep test tools under `tools/loft-verify/`. |

**Meta-engine decision.** No compiler or runner change is needed for the first pass. Stage 2 needs a common way to pass angular illumination and a footprint to a material. Start with ordinary functions and explicit bindings. If another material needs the same information, extract the common adapter in the library. Avoid loading the anisotropic OpenPBR integration loop into every distant saddle sample. A spatial scattering solver, cloth simulation and a port of the entire mounted SDF to the cinema engine can wait.

## 6 · Build order and acceptance

| Order | Experiment | Advance when |
| --- | --- | --- |
| 1 | Match the current study strip and the girth at one rest point. Compare before and after finish overrides. Sweep the lamp independently of wear. | Under identical input vectors the linear patch values agree to 0.001 per channel. Lighting changes do not move the pigment, grain or oxide masks. |
| 2 | Fit dry grain, then polished coverage, then pull-up, then exposed nap. Keep an uncoated control. Use one calibrated bend under a soft source and a grazing source. | The glint moves past a fixed crease. A stretched ridge stays lighter away from it. The covered keeper and raw cut remain distinct. No full-width white rail. |
| 3 | Test unit sky, direction swaps and registration at 12 / 96 / 480 / 1800 mm. Compare native and 4× coarser integrations over equal physical area. | No nonfinite values. White lossless E within 0.01 of 1, dyed E in [0,1.01] per channel. Reciprocal BRDF difference below 0.0001 sr⁻¹. Integrated specular energy shift below 1.5% where the signal is measurable. No crawling pores or part seams. |
| 4 | Compare sky only, blocked sky, coloured return and the full reference on the curved strap. Sweep the viewer, then the lamp, then move the card. | Blocking removes the reflected strip locally. A warm card returns warm light. Aim for within 5% of the converged reference on the selected linear patch mean. Reject any visible angular stepping. |
| 5 | Reuse [the six saddle frames](../scenes/fired_hearth/saddle.json) and four-sample riding profile at locked grade. Check a stride and a camera move. Inspect the 25% silhouette and 1:1 buckle. | Strap and pad stay distinct in backlight. No travelling texture, flickering pores or loss of eye and horn glints. Preserve the prior shots and measure the native cost before replacing the control. |

The first artistic review is the bent strip beside the existing buckle. If it still looks plastic under the reference lighting, fix the finish. If it works there and fails on the rider, inspect directional fill, light units and the cylindrical supports before retuning the leather.
