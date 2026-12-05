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

**Observed result after rendering.** Pending the native Metal captures below.
