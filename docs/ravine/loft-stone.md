[Ravine guide](README.md) · [Terrain](terrain.md) · [Materials](materials.md) · [Light](light.md)

# Which parts of a rock should Loft rebuild?

**Keep Loft’s plane cuts, filtered slope statistics and separate water film. Rebuild the connection between them.** In the [opening view](figures/approach.webp), follow the right bank from the overhang to the sand. The broad lip hides part of the wall, smaller breaks catch light inside the lip, and growth interrupts its edge. Moving the eye, turning the sun and lifting the water each reveal a different part of that structure. Exposure or more camera samples cannot supply a missing ledge.

This is a source audit of the 28 December Ravine capture and the primary Loft checkout on 29 December 2026. The numbers below describe the original submissions, equations or predictions. See [Fern Bank](loft-fern-bank.md) for the subsequent measurements and the new scene.

## 1. Where Ravine spends detail

| Scale | Evidence | Implication for Loft |
|---|---|---|
| Bank and overhang | [Frame 3, P44](architecture.md#13-what-the-visible-shapes-cost-in-submitted-geometry) submits 49,468,587 terrain index references in 104 draws. The capture exposes submitted surfaces and [vertex attributes](terrain.md#12-carry-more-than-a-material-id). The upstream mesher is unknown. | Judge the outline, negative space, shadow and reflected view first. Index counts include reuse and say little about the budget for one stone. |
| Loose stone | [M20, 1502–1568](../../out/studies/ravine-20261228/index.html#20-1502) builds a bedding frame from a cobble key. It cuts the mineral volume in three bands and transforms slopes back through that frame. | A fracture can run across one piece and stop at its rim. Keep moisture and gravity in world space while the rock carries its own fabric. |
| Crust | [M20, 1345–1391](../../out/studies/ravine-20261228/index.html#20-1345) searches a height field along the eye ray with 22 steps and four refinements. [Nearby bare carbonate](terrain.md#41-two-searches-with-different-geometry) gets 21–55 mm of relief, four local horizon probes and nine solar probes. | Grain can hide grain inside a face. Its local sky and sun visibility can differ. The triangle outline stays fixed. |
| Grain and veins | [Fifteen field layers and five slope layers](materials.md) span 1024² texels each, about 106.67 MiB including mips. A separate 128³ carbonate volume supports cuts in depth. | Reuse the same mineral boundaries for several channels. Whether a cache beats direct evaluation depends on area, reuse and view. |

One diagnostic is a filled fracture. In [page 14](materials.md#21-an-open-joint-or-a-raised-seam), hold the deposit fixed and fracture strength at one. Raising fill from zero to one changes normalized relief by `+.18 − (−.26) = .44` and visibility by `+.74`. In [the volume](materials.md#32-a-cut-through-carbonate), the corresponding changes are `.35 + .159 × .59 = .44381` and `+.64`. These are pre-clamp field values. Converting either number directly to metres would be a scale error.

## 2. What to keep from Loft

- **North Shore v6 shape.** [`mantle_point`](../../scenes/north_shore_v6/geometry.wgsl#L121) intersects directions with fracture planes, keeps a wide foot, varies flaking along slanted beds and closes the poles. It preserves the obstacle profile on selected creek stones. [`stone_cover`](../../scenes/north_shore_v6/colonies.wgsl#L2) serves both surface shading and placement.
- **North Shore v6 surface.** [The rock bake](../../scenes/north_shore_v6/craft_bake.wgsl#L95) maps 512 texels over 1.8 m, about 3.52 mm per base texel, using a scan when present or procedural granite. [Sky visibility](../../scenes/north_shore_v6/craft_filter.wgsl#L17) samples four directions at seven radii. [`chart_map`](../../scenes/north_shore_v6/surfaces.wgsl) blends mip levels, shifts by height once and recovers slope spread. The creek film uses IOR 1.333 and only 8% of substrate tilt. Keep the independent film normal. One height lookup cannot resolve competing ridges.
- **Standard library.** [Granite](../../stdlib/materials/continuum_granite.wgsl#L9) supplies finite joints and chipped margins. [Travertine](../../stdlib/materials/continuum_travertine.wgsl#L279) preserves bed orientation and transports moments into a common tangent frame before mixing. [Continuum](../../stdlib/materials/continuum.wgsl#L166) reconstructs slope covariance `C = E[ssᵀ] − μμᵀ` and folds unresolved energy into `r_eff⁴ = r⁴ + ½ tr(C)`. For mixed coverage, averaging two already resolved variances loses `w(1−w)|μ₁−μ₂|²` from the trace.

## 3. What to replace in the other scene experiments

These line numbers refer to the opening review on 29 December. The other scenes continued to change during the study. Use these examples as failure cases when reviewing a new build.

These paths identify working-copy sources in the primary checkout. They may be absent from a clean checkout.

1. **Check the caps.** `scenes/north_shore_v7/world_passes.wgsl` lines 86–105 and 304–320 build each boulder from 16 × 12 radial quads. `scenes/ravine_loft/ravine_gorge.wgsl` lines 104–119 and 228–243 use 24 × 16. Their end rings retain respectively `sin(.02π) ≈ 6.28%` and `sin(.02) ≈ 2.00%` of the undeformed equatorial radius. Those grids leave holes. Check an overhead mask before attributing any particular dark patch to them.
2. **Give each piece its own cut.** The same files at lines 509 and 318 pass scaled or unscaled world position to `ravine_karst_detail`. In `stdlib/materials/wet_habitat.wgsl` lines 218–283 the four analytic bands share bedding, opening and calcite signals. Keep that correlation. The finest band uses 48 lattice intervals per input unit with no pixel footprint. Its normal uses separately weighted derivatives, so the reported height and tilt describe different profiles.
3. **Separate pigment from visibility.** At line 323 the mineral colour includes `.24 + .76 c` for cavity visibility `c`. Gorge line 409 multiplies the entire lit result by `.38 + .62 c`. At `c = 0` the uncovered limestone diffuse term retains just `.24 × .38 = .0912` before other factors. The last multiplier also dims film highlights and moss. Inspect direct light, indirect light and pigment separately.

## 4. What Fern Bank is testing

[`bedded_rock`](../../stdlib/domains/bedded_rock.wgsl#L81) inclines a warped bed by about 7.55° on average. A shared opening, fill and wear field controls the recess and the mineral seam. Full fill leaves 9% of the main opening factor. The [hero](../../scenes/fern_bank/site.wgsl) uses six 80² grids, 76,800 triangles. [Roots](../../scenes/fern_bank/grow.wgsl) sample the submitted triangles and use the same habitat as the moss bed.

[`karst`](../../stdlib/materials/karst.wgsl#L131) filters a vein of width parameter `w` using `W² = w² + fp² |∇d|² / 12` and coverage `(w/W) exp(−d² / (2W²))`. The lost slope variance broadens roughness. This assumes a scalar footprint, locally linear distance and the mean dip. [The surface reader](../../scenes/fern_bank/surface.wgsl) traces a separate crust along the view ray over a 30 mm interval in the tangent plane. It tests four points toward the sun at 3.9, 7.8, 15.6 and 31.2 mm, then measures cross-slope shelter. The finer mineral heights affect shading and roughness. The mesh still owns the silhouette. All pieces share the same nominal dip in their local frames. Check for repeated bands on small cobbles.

[The lighting pass](../../scenes/fern_bank/surface.wgsl) applies cavity once to diffuse fill. The wet coat has its own smoother normal and residual slope variance. Local visibility in this model can miss an occluder between the four taps. Inspect the diagnostic film mask and the direct-only image before attributing glints to sampling variance.

### Controlled readings

Use [the scene controls](../../scenes/fern_bank/main.loft) with seed 17, fixed exposure and a fixed camera per comparison. On the section set yaw, pitch and all aim coordinates to zero. [Channel 10](../../scenes/fern_bank/surface.wgsl) puts film, moss and **one minus cavity visibility** in RGB before display.

| Isolate | Intervention | Prediction or failure signal |
|---|---|---|
| Hull | `subject=1, finish=0, growth=0`. Sweep `form=0,1,2` in mask and clay. | The shoulder and recess should read without pigment. Look for cap holes and inspect both sides of the lip. |
| Deposit | `subject=4, finish=1`. Sweep `fill=0,.5,1` through the section centre. | As footprint tends to zero, seam contributions are −2.8, −1.0 and +0.8 mm. Cavity visibility goes .50, .75, 1. These are function predictions. The fill override affects shading only. |
| Filtering | Frame a normal-facing section 96, 480 and 1800 mm wide at 1200 pixels. Compare to a downsampled reference during a slow pan. | A nominal 2.51 mm socket spans 31.3, 6.3 and 1.7 pixels. Look for flashing, disappearing mean colour or abrupt changes in highlight width. |
| Water and growth | At fixed form 2, step `finish=1,2,3` with shoots off, then reveal shoots. | The film weight reaches zero 39 mm below water. Moss should suppress the film. Check roots against habitat and the silhouette under grazing light. |
