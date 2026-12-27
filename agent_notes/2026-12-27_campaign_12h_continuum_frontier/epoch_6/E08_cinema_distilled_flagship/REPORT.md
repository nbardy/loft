# E08 · At seventy-eight

[Proof plate](dry_wet.webp) · [Live scene](e08_cinema_distilled_flagship.loft) · [Measurements](metrics_e08.json) · [Ablations](term_ablation.json)

**CPU evidence only.** Apple M4 Metal p95 and blind clay / dressed scores remain unmeasured. Hold promotion until all quiet blocks pass 10 ms at 1024² and the frames meet the audit's independent review criteria.

Default is the elder at +17°. Set `subject=1 speech=1` for Elba’s v. Speech stops at 0, .33, .66 and 1 give smile, m, oo and v. Use `clay=1 wetness=0` for bare relief under a more lateral key. Mode 0 applies E07 lighting to the revised geometry, pigments, optics and hair deposition, so archived pixels differ. Mode 1 uses [E08 lighting](stdlib/continuum/portrait_light.wgsl).

## Evidence

[WGSL](wgsl_check.json) and [offline scene checks](loft_check.json) pass. All 18 passes declare deterministic execution. The scene uses at most six storage buffers per stage, 0 B of workgroup memory and 205.07 MiB of tables. The species scan returned zero hits. The 1024² `rgba16f` Fiber target remains separate from skin and water.

The [sculpt](sculpt.json) moved the elder’s cheeks 3.59 mm inward and 3.79 mm back, lowered the jowl 3.93 mm, silvered 91% of jaw guides and added 929 temple strands. Wrinkles use mesh and normal relief. Across all speech blends, none of the 3,673 elder or 933 Elba exterior fold triangles reversed. Both subjects have two exact lower-lip contacts with the incisors at v.

The [bake](bake.json) traced 57,996,288 rays against eight posed meshes including eyes, mouth and collar. All 196 exhaustive checks matched. Each 56-byte record stores nine RGB SH coefficients and open fraction for 3–40 mm visibility and one diffuse bounce. First-hit colors are approximate. The field rotates with the neck, so twist-induced visibility changes remain approximate.

Two 64-slice density grids shadow key and rim. The shader combines approximate Marschner R, TT and TRT with density-dependent multiple scattering. Skin uses two GGX lobes, a reflected window, up to 11.125 mm of penumbra and two diffusion scales reaching 4.83 mm.

## CPU results

Mean display-linear luminance in fixed anatomical regions, before sRGB encoding. The last column gives the darkest fold pixel across six key positions per subject with depth held fixed.

| Clay frame | Cheek | Nostril | Lid | Under lip | Fold | Sweep minimum |
|---|---:|---:|---:|---:|---:|---:|
| [Elder +17°](proof/bare.webp) | .348 | .162 | .076 | .228 | .181 | .090 |
| [Elba v](proof/elba_clay.webp) | .372 | .137 | .111 | .238 | .312 | .114 |

No clay fold pixel fell below .015 in the sweep or the [full smile](proof/clay_smile.webp). The elder’s first repair left a dark stripe despite valid triangles. Fitting the cheek in the smiling pose raised the fifth percentile of forward-facing normal Z from .451 to .823. The analytic bound in `clay_fold_bound` excludes exact black on the sampled fold triangles under the fixed sky, but is too loose to guarantee .015 at every angle.

With the elder’s mid-range occlusion and bounce disabled, lid luminance rose to .089. With only the bounce removed it fell to .071. The under-lip shadow comes mainly from local shape and direct lighting. Its open fraction was .965 versus .955 on the cheek, missing the [prediction](DESIGN.md). All ten lighting and water ablations changed pixels with identical underlying depth.

At wetness 0, .5 and 1 the elder shows 0, 108 and 143 visible drops. At full supply 49 merged into 35 others, with radii from .082 mm at p10 to 1.893 mm maximum after merging. [Wet Elba](proof/elba_wet.webp) has 146 visible drops and 46 mergers. Relative volume error stayed below 1e−8 in both. The wet replay repeated bit for bit.

Across 19 views, no hair list overflowed. Reversing 1,748,845 lists preserved every half-float result. Elba shows 1,203 enamel pixels at [v](proof/elba_v.webp). Both subjects show zero at closed m at ±50°.

**Visual limits.** The elder’s [catchlights](proof/dry.webp) are visible, and the fold fades toward the lip. At [large turns](proof/right.webp), temple hair remains softer than the crown and the upper lids can hide the glints. The forehead folds are quite regular. Some of [Elba’s stubble](proof/turn_a.webp) still reads as isolated pale tips. Apparent age and likeness need independent review.

## Reproduce from the checkout root

```bash
D=out/campaign_12h_continuum_frontier/epoch_6/E08_cinema_distilled_flagship
bash "$D/verify.sh" rebuild
```

Use `static` for validation alone or no argument for cached replay. The [wrapper](cpu.sh) uses uv Python 3.12 and cached arm64 SciPy 1.18.1. F01 CPU replay uses half-float attachments and double-precision edges. Device coverage may differ. Sources include E07 speech and ribbons, C05 anatomy, M05 neck mechanics and S02 flow. [Geometry license](../../../character-weights/GNM-LICENSE.txt).

## Metal orchestrator only

```bash
D=out/campaign_12h_continuum_frontier/epoch_6/E08_cinema_distilled_flagship
bash "$D/metal.sh" capture
bash "$D/metal.sh" profile
```

[Capture](metal.sh) writes [fixed views](views.json), a separate plate and RGB8 `pixel_comparison.json` under `metal/capture.*`. Keep or rebuild the lossless CPU cache. Shared policy currently disables exclusive profiling. The [scorer](score_metal.py) requires Apple M4 Metal, complete timestamps, matching shaders, no contention and load controls ≤1.10 ms. Each dry and wet subject needs three passing blocks of 30 warmups and 300 measured frames, with rank 285 ≤10 ms.
