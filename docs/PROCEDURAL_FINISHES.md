# Design a finish without reference images

[Relight the four samples](../design_docs/screen_studies/finish-study.html) · [Compare the clean and detailed renders](../design_docs/screen_studies/index.html#finishes) · [Fork the scene](../scenes/finish_study/main.loft)

Choose **Brass** and slide **Light position** across the surface. The long highlight crosses the draw marks. Set **Surface detail** to zero. The cylinder and the anisotropic highlight remain. Choose **Stoneware** and inspect **Metallic**. Both the glaze and the exposed clay stay black in this channel. No texture files, downloaded photographs, generated stills or image model are involved. The HTML embeds the three passes emitted by Loft and runs them on WebGPU.

## Specify what happened to the surface

A useful brief includes dimensions, manufacturing or growth direction, contact history and one protected area. For instance, imagine a 70 mm leather handle with a waxed crown, narrow creases and a daily thumb path. Make the protected half a bit rougher. Run a strip light across both halves before touching pigment. If the thumb path only reads in base colour, the finish is still missing the effect of compression.

1. Decide which changes deserve geometry. Give the handle its bend, welt, holes and shadow gap. A drawn black line cannot cast the welt's shadow. Test the silhouette under plain clay.
2. Measure each remaining feature. A 0.2 mm pore spans four pixels in a 38 mm crop rendered 768 pixels wide. In a 320 mm view rendered 1440 wide it spans 0.9 pixels. Keep the crease location fixed. Trade its resolved slopes for wider reflections as the footprint grows.
3. Put the pattern where it can happen. Abrasion follows exposed edges and repeated motion. Dust settles in recesses. A sheltered region is a control. A rolled sheet has a tool axis, wood has a growth field and a thrown bowl has circumferential ridges.
4. Tie the optical responses to the event. A dragged tool cuts a bed and pushes up a lip. The bed may be dull oxide and the lip polished steel. A flake of glaze exposes diffuse clay. Leather compression changes the lobe and crease depth. None requires colour noise in every channel.
5. Test the prediction. Lock geometry and exposure. Compare detail off/on, move one lamp, inspect the base, normals, roughness, metal and access separately, then change the footprint. A highlight travels. A dent stays put. If distant ridges sparkle, examine the missing slope variance before increasing camera samples.

## Build a fifth material

Copy [the example](../scenes/finish_study/) and replace one branch of `sample_finish` in [recipes.wgsl](../scenes/finish_study/recipes.wgsl). The [study schedule](../stdlib/engines/finish_study.loft) takes a WGSL library, a settings function and a channel function. It supplies four 68 mm wide curved blanks, a 2.4 mm edge roll, two strip lights, the camera and display transform. UV measures distance along the **unrolled** surface in metres. +Z points out of it. This example models a rubber grip with a rubbed crest and softer recesses.

```wgsl
fn grip(uv:vec2f, f:FormedSurface, fp:f32, k:f32)->Finish {
    let contact=smoothstep(.004,.019,uv.x)*(1.-f.shelter);
    let rubber=WearSurface(vec3f(.022,.024,.027),f.normal,.69-.20*contact*k,0.,1.);
    let hollow=WearSurface(.62*rubber.base,f.normal,.78,0.,.74);
    let top=WearSurface(rubber.base,f.normal,.48,0.,1.);
    let mark=wear_chart(uv,.018,fp);
    let a=wear_finish(rubber,mark,hollow,top,k*(.83-.48*contact));
    return Finish(a,0.);
}
```

Run from the checkout. Substitute the path to your fork as needed. Use the machine's GPU wrapper where required.

```sh
loft render scenes/finish_study/main.loft --size 1440x720 --out out/finish.png
loft render scenes/finish_study/main.loft --size 768x640 --live sample_id=1 --live width_mm=38 --live light=0.6 --out out/macro.png
LOFT="$(command -v loft)" node scenes/finish_study/build.cjs
node tools/loft-verify/finish-study.cjs
```

The last command checks the four stock recipes using Chrome and Playwright. Run it before substituting your own material. At the first checkpoint, peak metallic display bytes measured inside the blanks were 195, 251, 0 and 0 on Apple Metal. This catches a stray steel response leaking into a dielectric.

Open `out/finish_study/index.html`. The build only emits code and the parameter layout. The GPU computes the table once when the viewer opens. Moving a slider redraws the last pass. Use `sample_id=-1` to compare or 0–3 for enamel, brass, stoneware and leather. `amount=0` keeps the formed blank, lighting and base lobe. `channel=0..5` selects beauty, base, normal, roughness, metallic or occlusion. Only beauty gets AgX. The display attachment encodes sRGB, so measure linear data before display.

## Reuse the parts in another engine

| Need | Shared Loft code | Contract |
| --- | --- | --- |
| Filter a physical edge | [formed_surface](../stdlib/materials/formed_surface.wgsl) | Pass inward distance, outward direction, signed curvature, footprint, roll radius and grain in a common frame. Zero outward skips the edge. Add its variance once to roughness⁴. |
| Scratches with tapered ends | [scored_detail](../stdlib/materials/scoring.wgsl) | Use an orthonormal chart and a physical pitch. The analytic filter integrates both slope moments. A 12 mm pitch gives 24–50 mm cuts. No sampling table is needed for this function. |
| Correlated pitting | [weathered_coat](../stdlib/materials/weathered_coat.loft) and [wear_detail](../stdlib/materials/weathered_coat.wgsl) | Bind the packed table by supplying `fn wear_load(i:u32)->u32`. Use the geometric normal to choose projections. `wear_chart` uses three independently shifted and rotated samples on an unrolled chart. It carries the slope vectors back into a common frame before mixing. |
| Orange peel, draw marks or fine grain | [stock_grain](../stdlib/materials/stock_grain.wgsl) | Supply chart spacing along each axis, height and footprint in the same units. Include [value3](../stdlib/noise/value3.wgsl), [grad_deriv](../stdlib/noise/grad_deriv.wgsl) and the wear types. Use the returned height, resolved slopes and unresolved variance together. |
| Change what a mark exposes | [wear_finish](../stdlib/materials/weathered_coat.wgsl) | Pass the intact, bed and lip responses in linear colour with perceptual roughness. The mark supplies the slope, so target normals are ignored. The metal-specific `wear_coat` retains the original enamel response. |
| Shape the reflection | [ggx_strip_dv](../stdlib/materials/bsdf.loft) | Reproject the tangent after perturbing the normal. Use a common tangent frame and angular half extents in radians. This function evaluates the lobe. The [field renderer](../stdlib/render/field_transport.wgsl) additionally traces visibility and the first reflected hit. |

The ten-level 512² wear table stores signed mean slopes, mean squared slope length and loss coverage in 1,398,100 bytes, plus 65,552 bytes of reduction storage. Filter the raw moments before quantization. For mean slope μ and second moment Q, recover `max(0, Q − μ·μ)`. Independent layers contribute variance with squared weights. A spatial mixture first averages the raw moments. For isotropic GGX, add **half** the missing two-axis variance to mean roughness⁴, taking the fourth root at the end. This approximation conserves unresolved slope energy. It cannot represent two distinct lobes. Use [OpenPBR](../stdlib/materials/openpbr.loft) for a thick clear layer, transmission or sheen. For a long zoom with correlated relief, use [Continuum](CONTINUUM_MATERIALS.md) and its full covariance.

## What came from the close-ups

The rivets separated three jobs. Real fasteners change silhouettes and cast shadows. The curved plate steers a long highlight. Thin tool damage breaks the highlight locally. In the first four-way study, ceramic chips repeated at a fixed interval and the hide looked like a grid. The next pass used smaller irregular cells for leather and gave brass its own directional grain. The fixed views reveal different failure modes from the moving light.

The rubber grip exposed a limit of that pass. A smooth distortion left a recognisable cluster every 18 mm. The new chart sampler uses a triangular lattice with half-period spacing. Shared corners keep the transitions continuous. Each sample rotates only the isotropic pits. The machining direction and other authored marks stay on the part.

Check for a repeat by comparing the same channel one nominal period apart. At 86 mm across 800 pixels, that is 167 rows. The [CPU check](../tools/loft-verify/finish-chart.mjs) executes the WGSL with the packed JS table. On 744 pairs of points in the grip chart, coverage correlation fell from 0.595 to 0.019. The new mean exposure was 8.7%. These measurements are for pit coverage, independent of lighting. Run `node tools/loft-verify/finish-chart.mjs` with `wgsl_reflect` 1.6.0 available to Node. Check the rendered material too. The [gallery](../design_docs/screen_studies/index.html#finishes) preserves the earlier stills and the [live study](../design_docs/screen_studies/finish-study.html) contains the revised sampler.

The field film uses the same cached coating, analytic scores and secondary light evaluation. The live WebGL viewer still owns its mesh attachment charts, cropped sun shadow map and depth-based aperture gather. A distance-field hit has neither those charts nor the raster depth buffer. [The film notes](../scenes/orbital_burn/lighting.md#field-film-beta) describe the corresponding field solutions and remaining differences.

For a new brief, read `loft docs continuum-pbr-craft` and `loft docs multi-scale-material-study`. [Six starting recipes](../.agents/skills/continuum-pbr-craft/references/procedural-finishes.md) include turned aluminium, moulded rubber and oak. These dimensions and optical values are hypotheses for a study. They are not measurements of a particular physical sample.
