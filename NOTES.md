# Continuum fabrics, Round 2

## $(date '+%Y-%m-%d %H:%M %Z') · Frozen photos and baseline selection

**Hypothesis / direction.** Keep the audited two-bank Continuum publication path, shader-ball chart, and multi-bounce studio from Round 1. A rounded yarn crown with continuous contact-driven over/under height should read as a strand at 6 mm. An asymmetric set of tension ridges should resolve to roughly 4–6 visible folds across 1,800 mm instead of many parallel waves. Keep the camera anchor fixed in cloth coordinates.

**Alternatives considered.** Painting scans into the shader would hide whether the moments, relief, and optics work. A fit to the wool photo's stitch topology would produce a knit. Use that image for the warm ochre/blue contrast, visible ply and fuzz, and keep the specified reversed twill. The Obsidian comparison scene is useful for binding and lighting conventions. Round 1's fabric branch already supplies the matching multi-bounce transport and rest chart.

**Observed baseline.** Opened all five frozen photos alongside Round 1's 6 mm and 1,800 mm captures. Satin shows luminous ivory ridges and a soft rollover. Flax is warm, with irregular thick runs and no checkerboard gaps. Denim shows blue warp with localized pale wear. Velvet alternates crimson highlights with near-black troughs. The wool photo shows fibrous, plied stitches. Round 1's linen has broad rectangular crowns and right-angle seams. Denim's pale ties look stamped. The velvet close-up shows dim grid-like dots. Wool's coarse crossings look flattened, and all five large swatches repeat essentially the same closely spaced fold train.

**Fresh-context onboarding.** `docs/STUDIES.md` correctly called out the split Obsidian paths, `dfg_lut`, binding spelling, persistent live controls, and sRGB readbacks. The working Round 1 fabric path still had to be found in git history (`d5995e1d`) because the category table links to cloth physics. `5be376f9` contains compiler-checked experiments with soft crossings and wider gathers. The audited source is the reproducible baseline. No need to reopen the Rust core or fetch the supplied reference images.

## $(date '+%Y-%m-%d %H:%M %Z') · Continuous crowns and gravity-weighted ridges

**Hypothesis / direction.** Keep each warp and weft centerline continuous and make the underpass sink only where the crossing crown touches it. Use periodic loom-spacing drift and independently seeded width and length envelopes for flax. Predict 9–10 flax warp centers across a 6 mm render (0.64 mm nominal pitch) with elongated caps and no square tile corners. Give denim exactly one weft tie per four picks, with narrower exposed cores and dye loss on raised warp faces. Give wool a broken 8-pick reversal in each 16-end repeat (~17.3 mm). Keep satin's warp tangent after minification, and use tighter velvet tufts with the inherited grazing LTC.

Use five unequal, finite-width ridges hanging from offset supports, with asymmetric curvature and an envelope that opens as the cloth drops. Keep relief in metres and use the same analytic derivative for shading and ray intersection. Predict fewer than seven full-width ridges at 1,800 mm and distinct deep, narrow satin and plush folds versus blunt denim and wool folds. Preserve the two 256² moment chains and exactly two possible continuation vertices. Both banks can use one yarn evaluation where compression only scales relief and shifts the base roughness.

**Alternatives considered.** The unrendered Round 1 envelope blends narrow and broad cosine trains but retains recognizable repeated courses. A physical solver would add a separate offline cloth state and new integration work for stationary plates. The ridge field gives the study irregular spacing and a controlled geometric derivative with a stable chart.

**Observed on the first Metal proof.** All 20 captures passed the finite HDR audit. At 1,800 mm the sine-wave train has given way to unequal diagonal falls and large quiet bays. The cross-section has 3–5 ridge peaks depending on fabric. At 6 mm the flax trajectories follow continuous overs and unders, with obvious asymmetric slubs. The yarns are still too inflated and have little visible split-fiber relief. Denim reads as diagonal twill at 24 mm and has bright little white tie-downs at 6 mm, but their intensity is too uniform. Wool shows a step change at the reversal, and the glossy thick crowns still resemble molded plies. Velvet has a microscopic pile and is too dark to read as plush in the studio view. The single-swatches fill the view vertically and hide the suspension and free edge. Silk reads as ivory at 1,800 mm, with an understated highlight on the close plate.

## $(date '+%Y-%m-%d %H:%M %Z') · Supple profiles, visible edge and filament detail

**Hypothesis / direction.** Bring three of the support ridges into the small 3D specimen, retain the two broader outer gathers, and let the small specimen's free hem flare and hang asymmetrically. Increase the solo framing from 292 mm to 360 mm with a slight camera roll. Predict visible upper edge and hem, at least two distinct highlight breaks, and 3–5 unequal ridges on the wide panel. Lower the flax yarn relief from 61 µm to 35 µm and add a second, more longitudinal filament band so the surface reads as spun flax. Reduce and vary pale denim ties; add more ply definition and fine fibers above the wool crowns. Bring velvet normals into the grazing lobe using the tighter local ridges, and raise red pile response on their flanks.

**Alternatives considered.** A silhouette-only crop would hide polyester-like gloss without correcting the material. Painting specular light into pigment would defeat the AOV comparison. Retain the four-card rig per light mode, lower its cool fill only in Grazing Rake, and keep all photo pixels outside the renderer.

**Observed on the second Metal proof.** All 20 HDR masks passed. The free upper edge is visible and the perspective reads as a hanging sample. The lower edge comes too close to the crop, and velvet's low mids still hide its wider lobe. The five broad folds are more structured, with narrow silk/velvet ridges and broad quiet wool/denim faces. At seed 1 the old zoom anchor is on the unlit flank: calculated chart slope across the warp ranges from −0.66 to −1.37. The resulting 6 and 24 mm views understate the cleaner flax relief and the adjusted pale picks. The two-scale texture cue should be judged with the fold and light left in place, using a better anchored chart position.

## $(date '+%Y-%m-%d %H:%M %Z') · Light the anchored shoulder and resolve the twill

**Hypothesis / direction.** Move the fixed seed-1 anchor by about 60 mm in the weft direction, to the shoulder of the same central fold. The predicted across-warp slope there is positive for all five fabrics and the left card should illuminate the micro relief. Use a lower and slightly wider solo camera framing so the hem fits, move the grazing key toward the camera to reveal the velvet response, and keep the overhead and fill cards shared. At 6 mm expect to see individual high flax filaments and the narrowed pale denim crescent; at 24 mm expect wool's short reversed runs to be readable in both normal and albedo. Give plied wool two unequally raised strands so it reads less like glossy molded bumps.

**Alternatives considered.** A separate exposure or a light selected by fabric would make the comparisons weaker. Compositing close-ups from unrelated chart positions at different scales would hide the transitions. Keep one film, one rake, and the same anchored position across the full ladder.

**Observed on the third Metal proof.** The new anchor exposes the cream satin filaments, linen's finer slubs, the blue 3/1 denim wale, and the broken dark/gold wool course. Velvet has richer red on the lit flanks and a convincing dark fold under the rake. Its rolloff still stays softer than the theater curtain. The solo crop now shows the whole swatch including the curled lower edge and contact shadow. At 1,800 mm the center reads as cloth tension, but the outer fields remain too empty around the central fold, especially for denim and wool. All 20 HDR masks passed.

## $(date '+%Y-%m-%d %H:%M %Z') · Finite secondary drape gathers

**Hypothesis / direction.** Keep the tight group under the supports and let four weaker gathers open into the outer bays at unequal heights and angles. Each ridge has a finite vertical envelope and a tapered onset below the local clamp. The 6 mm anchor and studio shell are inside the support, so their geometry should stay register-identical. A directional diffuse forecast predicted roughly +0.05 to +0.08 absolute 30–250 mm energy at 1,800 mm and a stronger sense of weight in the outer bays. Peak-over-neighbor ratios can stay elevated for a narrow directional fold even when the plate no longer shows a repeated wave train.

**Alternatives considered.** More repeating cosines would bring back the Round 1 wave train. Randomly rotating the yarn field across the large swatch would break the cloth chart. Put the loose folds into the continuous height field instead and bound them outside the small studio specimen.

### $(date '+%Y-%m-%d %H:%M %Z') · Retain validated Metal frames

The final server returned a stale end tick on the third shot and rejected it. The completed film and rake frames passed their audit and are preserved. Reuse the existing Obsidian study's bounded identical-request retry for this specific error. Each newly accepted shot still requires valid native timing and a successful HDR audit. Changing sample count or accepting a partial timing record would make the result harder to reproduce.

The retry recovered the silk solo still at its original 96 SPP. The subsequent transition from 640×440 to 420×280 repeatedly returned all-zero required timestamps. Group the pending shots by resolution and start each warm server with that exact target size. The batch can retain previously validated frames and does not need to change sample counts for this test.

### $(date '+%Y-%m-%d %H:%M %Z') · Finish the solo row at a common sample count

Fixed-size sessions recovered the full scale ladder, both 3D studio rigs, all channels, and the five seam probes. The 91 accepted captures so far have zero non-finite pixels over 12,632,320 audited pixels. The 640×440, 96-SPP linen solo repeated stale GPU timing on its separate audit even after a server restart. Use 580×400 at a uniform 64 SPP for all five solo shots, the same operating point as the accepted film frames. Preserve the already valid 96-SPP silk shot as an alternate.

### $(date '+%Y-%m-%d %H:%M %Z') · Validate that each captured attachment was written

The 64-SPP solo row finished. Visual review of the composed hero found an empty wool rake panel. Auditing RGBA bytes across the 95 beauty and audit pairs located three transparent readbacks: the wool rake beauty and audit, and the velvet rake audit. The other 187 outputs have fully opaque alpha, as written by the presentation pass even for a flat zero-error audit. Require that same coverage for every accepted pair. Preserve the rejected files and recapture both rake pairs with identical controls.

## Final visual review

The four outer gathers resolve as unequal, finite branches at 1,800 mm, with quiet faces between them. The new field has a visible central pull, and the regular wave train from Round 1 is gone. The finest satin has a directional highlight on the draped specimen and ball. The linen crown and albedo show uneven continuous slubs and longitudinal fibrils. Denim's 3/1 diagonal is clearest at 24–96 mm and its pale tie-downs have visible pick-to-pick variation. The velvet sphere's red grazing rim separates clearly from the subdued red albedo. Wool's opposing diagonals read at 96 mm and on the solo specimen. At 6 mm the broad wool crowns remain smoother than the loose fibers in the knit photograph. Velvet's swatch sheen is softer than the theatrical curtain.

The saved-beauty fold spectrum reaches the 65% meso energy target at 480 mm for all five fabrics (71–90%). At 1,800 mm silk reaches 74%, and linen, denim, velvet, and wool land at 54%, 40%, 60%, and 41%. Peak ratios exceed the 12× target in nine of ten windows. At 25% in grayscale, the strongest bands follow individual creases and the broad shoulders. These spectral misses constrain the visual verdict. The zoom strips use the studio lights with unoccluded transport, while the two 3D rigs and the solo row trace the sheet, floor, and sphere. The separate specular minification energy threshold was outside this capture.

## Verification and provenance

- Apple M4 Metal captured 95 final frames and audited 13,510,720 linear HDR pixels. All 190 paired PNGs were opaque, with **0 non-finite HDR pixels**. All 15 studio and solo beauty frames recorded two continuation hits. The accepted 64-SPP solo row uses uniform 580×400 framing.
- The standalone packed moment gate passed all three frames. Clean-frame sentinels held across all eight mip levels. Opposite-slope covariance was 0.18005371 on both axes, with zero wrap error. Minimum flat projection normal dot was 0.99999994.
- All five ball seam probes cleared their thresholds. The largest linear RGB error bound was 0.0000451 and the minimum normal-dot bound was 0.99999978.
- Wear changed the roughness bytes while the published generation held at 1. A seed edit advanced it to 2 and a new fabric advanced it to 3. Profile data came from a shared slot and is recorded without a contention-free performance claim.
- Visually checked all three intermediate WebPs plus both final sheets. Inspected the anchored 6, 24, and 1,800 mm panels in native crops, including grayscale 25% views at 1,800 mm. The native reference crop rectangles, original source hashes, and shader file hashes are in `renders/metrics.json`.
- Warmed `loft check` and both grammar recognizers passed both authored Loft files. The branch diff against `253d6ac9` under `crates/` is empty. The study used the warmed executables throughout.
- The static suite passed, including dependency pins, corpus provenance, and 750/750 inputs with the expected results in Earley and llguidance. The first static attempt found the baseline author card exactly at its strict token limit. Shorter capture wording resolved it on the rerun.
