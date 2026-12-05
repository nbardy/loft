# Western red cedar · 16 path study

## 2026-12-05T14:53:07+09:00 · Replace the prototype's axial cadence

**Hypothesis / direction.** Model the old bark as staggered, finite tear fronts. Two families with independent drift meet at oblique angles. The larger tears expose 12–40 mm of reddish bast, and short shallow cuts interrupt the edges of the surviving rind. Keep the existing fibre donor, place pigment transitions on the measured recession, and concentrate restrained moss in low, recessed areas. At 780 mm across 600 px, 25–45 mm cuts should cover roughly 19–35 pixels before projection. The inherited 1024² periodic atlas should still provide roughly 6–12 transverse samples per major cut at the bole. Expect visible depth around 36–40 mm, a positive silhouette removal count with near-zero additions, and more local self-shadow than the uncarved control.

**Alternatives considered.** A single shared warp keeps the strips parallel. A generic polygon network reads as brittle chips. Painting diagonals into the finish would leave silhouette and self-shadow untouched. Keep baked height geometry and preserve the calibrated multi-bounce studio lights for a matched comparison.

**Reference and baseline.** Inspected the Wave 1.6 sheet and its Wright Park photograph crop (JPEG coordinates 1810, 550, 2510, 1250, EXIF orientation 6). The prototype has good roots, cut-face rings and deep relief, but the dark grooves run almost uninterrupted in a vertical comb. The photograph shows darker wedge-shaped openings with irregular starts, shoulders of grey rind, tawny paper edges and fissures turning around the branch history. The archived four-path frame has visible grain over the smooth sweep.

**Observed result after rendering.** The 400 px grazing and depth plates show actual forks, recessed crescents and long open flats. The broad rind still looks smooth and the longest cuts bend in a similar direction. The full-turn threshold mask was black across 64,000 pixels.

## 2026-12-05T14:55:26+09:00 · Test bark and a depth-layered forest in the same renderer

**Hypothesis / direction.** Film Studio and Grazing Rake keep the matched lower-bole camera. In the forest, the sawn branch and the lit right shoulder make one warm focal area. The warm opening comes from the upper right at about 21° elevation. It projects through canopy gaps and lands on the cut face and roots. The cool overcast sky fills the recesses. Dark fern and trunk edges frame the near field, the bole sits in the mid-values, and the soft blue-grey air behind it holds the lights. Keep at least 40% of the composition quiet in the mist and shaded duff. Let warm cedar and ochre timber occupy a much smaller area than spruce green and slate blue. Hide the studio soil island beneath a continuous forest floor. Layer distant tapered stems and sword ferns at world depth so the fog separates them.

**Alternatives considered.** Recoloring the studio sweep would preserve its visible plinth and level light. A flat forest backplate would detach shadows and haze from the cedar. Keep the same hero geometry and material, give the setting an independent perspective camera, and integrate air by distance before the display transform.

**Prediction and instrument.** At 1080 px over the 4.28 m focal-plane gate, the bore sees about 4 mm/px before perspective projection. The 6.2 mm annual rings should group into visible bands from this distance and resolve individually on the end-grain plate. At a 0.075 m⁻¹ extinction rate, the base fog transmits about 69% at 5 m and 22% at 20 m. Native previews score those relationships and the reference crop before the full-sized pass.

**Observed result after rendering.** The 480 × 336 forest preview shows the cut branch and the immediately recognisable lower bole. The roots crop into the frame, distant stems read as smooth columns, and cool veiling light mutes the sun. The foreground has little visual separation from the middle distance. The 360 × 400 studio preview retains the matched sweep and existing root form.

## 2026-12-05T14:57:34+09:00 · Break up open faces and pull the light through the mist

**Hypothesis / direction.** Add short offset peel edges and pointed slivers to the shallow-cut family, and separate quiet weathered rind from freshly exposed ochre along those edges. Lower and widen the forest gate to include the root tips. Keep air clearer between camera and hero, but build extinction over the receding stands. Open a wider warm canopy corridor through the sawn wood and right buttress. Give the nearest background stems root flare, side-lit relief and thinner young trees to break their column silhouettes.

**Alternatives considered.** More contrast in the existing grooves would make the same arcs louder. Global highlight gain would brighten the distant fog and wash out the warm/cool difference. The targeted changes should put the branch and right root lights above the haze while retaining dark low foliage and exposing more torn edges in the material detail.

**Prediction and instrument.** The new shallow supports should appear inside the previous broad dark openings and at some ends, with no change to the 40 mm depth cap. Forest transmittance to the cedar should rise to about 81% at 5 m for a mean ground-density factor of 0.43, and far contrast should still fall off with ray distance. Compare both candidates with the same display response.

**Observed result after rendering.** The wider composition contains the root tips, and the cut face sits above the haze. Both widened peel hooks and long diagonal splinters show in the complete progressive grazing plate. Some midground trunks still have smooth, similar silhouettes.

## 2026-12-05T14:57:34+09:00 · Capture sixteen paths and filter the remaining variance

**Hypothesis / direction.** Submit the unchanged rotated film as 32 px tiles at sixteen paths per beauty pixel, four paths per AA location. Retry rejected timestamp draws by subdivision on the same pixel grid. Audit the exact path set in a separate pass. Capture bounded linear radiance before filmic display and use albedo and shading-normal guides to filter Monte Carlo noise, retaining the lossless raw and guide frames. A stable 16-path mean should have approximately half the RMS sampling noise of four independent paths, even before the filter. Publish the measured residual and actual tile count with the HDR masks.

**Alternatives considered.** Tone-mapped averaging would bias the bright paths. A broad image blur would remove the shallow flakes and annual rings. The radiance filter should reduce grain more on the smooth sweep than on the high-contrast bark shoulders.

**Observed result after rendering.** The single 16-path draw exposed a readback failure. The upper film was lit as expected, but the bottom cleared during transport. The failed capture is preserved and the tile coverage gate below replaces this attempt.

## 2026-12-05T15:03:05+09:00 · Recover from silently incomplete native readback

**Observed result after rendering.** The first 16-path forest film is rejected. Its upper section brings up the warm cut face and shifts the bole from flat blue to copper against slate. Starting at tile (608, 384), Metal reused identical pass timestamps for later calls while returning partially transparent tiles and then fully transparent readbacks. The renderer had already returned a successful status on those calls. A separately rendered black audit would be ambiguous in the same device state. The archive retains this failed batch.

**Hypothesis / direction.** Render one rotated-grid subpixel at a time, with its original four path indices in the 16-path sequence. Inspect the native alpha on every accepted pixel. Use opaque alpha for finite transported radiance, an explicit intermediate alpha for a non-finite path, and reject clear or partially cleared tile output. Subdivide the rejected tile and restart the warm server to clear any persistent device state. Average the four bounded-linear decoded group means before the display transform. This leaves all 16 path identities and their AA positions fixed.

**Alternatives considered.** Accepting successful HTTP status or valid-looking GPU timings did not protect the pixels. Repeating the previous dispatch in the same GPU context risked reusing cleared images again. Smaller progressive draws and an in-band completion mark test the exact samples that contribute to the output.

**Prediction and instrument.** An uninterrupted 16-path render and the four progressive groups have the same pre-encoding estimator; the bounded 8-bit transport gives a small quantization difference. A failed readback must trip the alpha gate before it can enter the tile cache, and the native non-finite mask must come from the same four groups that feed the beauty.

**Observed result after rendering.** Four groups delivered complete forest and bark intermediates. A later 64 px bark draw rejected its timestamps at (640, 384). Its 32 px children completed in a fresh server and the warm sequence continued.

## 2026-12-05T15:08:56+09:00 · Give the forest air and distant stand their own structure

**Observed result after rendering.** The first progressive group returned a fully opaque 1120 × 800 forest film, including the formerly cleared roots. The branch and amber right flank read against the blue-green recess. The floor now carries visible ferns. At thumbnail scale several midground stems still read as smoothly flared columns, and the haze makes the background too even from left to right.

**Hypothesis / direction.** Keep the cedar camera, material, and surface transport. Break the nearest background trunks with uneven root shoulders, slanted bark relief, younger stems and extra low vegetation. Integrate warm single scatter through two directional canopy openings in the existing distance mist. The broader opening should track from the upper-right half through the middle-distance duff without covering the sawn face with a glow. Muting the brightest background stems should leave the branch as the focal light surface.

**Alternatives considered.** A uniformly brighter ambient grade would lighten the columns without separating their silhouettes. A composited fog streak would be independent of the scene's depth and light direction. The new openings use the same sunlight direction as the tree, and the air integrates only up to the nearest surface.

**Observed result after rendering.** The final 1120 × 800 capture shows more layers of thinner, separately shaped trunks. The left recess sits in a cooler value group and the warm opening falls on the branch and right buttress. Midground ferns add overlap without obscuring the cedar. The distant trunks still read as a simplified stand at native magnification.

**Additional observation before the change.** The four-group denoised intermediate revealed an artifact absent from the raw forest pass. Reapplying a sharply varying duff albedo after filtering brightened the far-floor pigment through the fog and produced false green patches near the horizon. Use the guides for edge weights in the forest while filtering its already composited radiance directly. Keep albedo demodulation on the studio plates where it protects the un-veiled pith and fibre pigment.

## 2026-12-05T15:11:42+09:00 · Resolve the bark facets below the old atlas grid

**Observed result after rendering.** The complete 688 px bark view has visibly more overlapping splits and torn lips. On a matched 400 px resampling of the depth plates, 26.7% of active slopes turn at least 25° away from the axial run, compared with 8.8% in the 4-path prototype. At larger display sizes, several diagonal tips are still visibly stepped by the cut atlas. The close camera shows a 32.78 mm maximum and 80,667 pixels at or beyond 12 mm. The seed-17 CPU atlas mirror reaches 39.45 mm somewhere on the full bole chart.

**Hypothesis / direction.** Pack three unorm16 depth channels in two u32 words and raise both grid axes from 1024 to 1440. The atlas remains about 16 MiB. The bole's lattice pitches shrink from 3.90 × 5.13 mm to 2.77 × 3.65 mm. Use a 3.6 mm central-difference span for carved wood normals, so normal reconstruction covers roughly one texel without changing intersections or actual shadow surfaces. Quantization is under 0.61 µm and should stay negligible against the .12 mm hit tolerance.

**Alternatives considered.** A foggier grade or dense bump would hide the step without addressing the spatial cause. Sixteen hot-path bicubic reads per field evaluation would increase transport cost and require a new overshoot bound. Packed bilinear reads keep the number of neighbors and scalar relief range unchanged.

**Observed result after rendering.** The final native crop largely removes the rectangular stair steps along diagonal tears. Its matched oblique-slope fraction rises to 27.4%, with 81,282 close-up hits at or beyond 12 mm and a 32.78 mm visible maximum. The packed CPU atlas mirror reaches 39.45 mm on the full bole, with measured transverse and axial secants below 1.942 and 2.481 m/m across all charts. One rejected Metal timestamp in the bark view recovered after subdivision and a server restart.

## 2026-12-05T15:15:49+09:00 · Retain annual rings through the forest finish

**Observed result after rendering.** The packed-atlas forest film has four complete finite groups. The far green lattice disappears when filtering radiance directly. The raw branch image keeps several readable growth bands, while the cleaned forest crop loses them under the wider passes. The comparison uses the same 230 × 260 pixel crop with its upper-left at (570, 80).

**Hypothesis / direction.** Use partial demodulation only where the albedo guide carries warm wood. The red–green separation of fresh cedar heartwood should retain the narrow rings, while green duff and blue air should receive direct radiance filtering.

**Alternatives considered.** Restoring all albedo guidance as a multiplier would bring back the distant floor lattice. Keeping raw radiance on the branch would also restore its sampling grain. The guided blend adjusts only the finish and reuses the same audited path samples.

**Observed result after rendering.** A partial albedo multiplier revealed a few bright specks because the guide is a single-hit sample. The chosen finish retains the first filtered radiance pass selectively in warm wood. The same crop shows concentric growth groups without those specks, and the distant floor keeps continuous veiling light. The surface and path audit are unchanged by this post-render choice.

## 2026-12-05T15:20:13+09:00 · Final archived evidence

The Film Studio and Grazing Rake views share a 704 × 784 camera. The 688 × 688 grazing close-up shows transverse peel hooks tapering into the deeper dark tears. The 640 × 640 end-grain plate resolves latewood rings and drying checks around a single pith. The photo carries more knot-level disorder and colour variation than the authored bark. In the forest, the branch face is the warm focal point, the upper roots show a second soft rake, and the less detailed stand recedes into the cooler air. The skinny ferns and distant stems still read as stylized scene geometry at full magnification.

I decoded and inspected both delivered q95 WebPs in colour and at 25% grayscale. I inspected both studio panels and the three detail cells at their delivered pixel pitch, plus a native forest crop from the branch face through the forward root. The Film Studio smooth sweep crop [460, 735, 650, 766] dropped from 5.03 to 0.26 display-code luminance RMS after cleanup. The matching rake crop dropped from 4.37 to 0.22. The score is the centre luminance minus the mean of its four axial neighbours in a quiet sweep area.

The five beauty films used 16 paths per pixel across four AA positions, with up to three transported vertices. The four uncombined group films supplied the finite check at the exact exported pixels. All **2,882,816** final pixels had zero non-finite HDR paths detected. All **256,000** seam probes passed the cut, finish and normal thresholds. The 780 mm bark detail reached **32.78 mm** visible recession, with **81,282** sample pixels at or beyond 12 mm. The local shadow control found **56,518** carved self-shadow pixels and zero on base wood. The silhouette masks recorded **440** removals and one apparent addition at pixel **(191, 587)**. This remains a sampled mask discrepancy. The authored depth field adds nonnegative recession everywhere it is evaluated.

The final native scene is `703197e3`. The CPU finishing pass is `bc74fe0c`. The archive keeps the source snapshot, raw path groups, guides, audit masks, rejected native batch and compared candidates. The 4,605 accepted native tiles ran on Apple M4 Metal under shared allocations. GPU timestamps in the metrics describe those draws.

The prebuilt Loft checker passed `scenes/continuum_cedar_tree/main.loft`, the only modified Loft entry point. Earley and llguidance both accepted that scene in the focused grammar check. The repository's static wrapper verified host pins and corpus provenance before stopping on the existing 1,400-token author card limit, which requires fewer than 1,400. No Cargo build was run. Both the working-tree and baseline diffs under `crates/` are empty.
