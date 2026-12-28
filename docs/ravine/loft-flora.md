[Ravine guide](README.md) · [Vegetation evidence](vegetation.md) · [Fern Bank controls](../../scenes/fern_bank/main.loft)

# What Loft should keep and change in its plants

In the [approach](figures/approach.webp), follow the left bank from the pink flowers down to the water. Small fern tips interrupt the moss, larger blades overlap the stone and thin stems hang across both. On the right, an ochre frond sags below a green one against upright poles. In the [upward view](figures/rise.webp), a dark fork carries light through the crown in patches. **The useful target is the difference between neighbouring plants sharing one patch of light.**

Keep Loft’s growing geometry. The first study compared the 00:50 local builds with the reference captures. Both local scenes continued to change. The updated [Fern Bank](loft-fern-bank.md) uses shorter shoots at colony edges, two lighting samples on opposite sides of a leaf, and a distinct film normal. The final wide scene marks the outer palm's long fronds as senescent. New leaves at the exposed ends of shoots get a younger pigment than sheltered whorls. The small ferns still share a recognisable pattern.

## Keep the attachment, change how much reaches the screen

| What to keep | Where it loses its effect |
|---|---|
| [North Shore’s fern](../../scenes/north_shore_v6/prototypes.wgsl#L10) and [the reusable version](../../stdlib/botany/pnw_prototypes.wgsl#L7) integrate a gravity-loaded stem. Each pinna has a root, roll and taper. | The [v6 live mesh](../../scenes/north_shore_v6/coverage.wgsl#L45) keeps three bands per near pinna. The [blade outline](../../stdlib/botany/cambered_leaves.wgsl#L12) asks for four tooth cycles. Sampling at thirds aliases those four cycles into one. |
| [V6 colonies](../../scenes/north_shore_v6/geometry.wgsl#L382) sample the actual support patch and cap density per square metre. [Shoots](../../stdlib/botany/forest_litter.wgsl#L2) have 6–22 mm stems before instance scaling. | The [first moss range](../../scenes/north_shore_v6/coverage.wgsl#L56) tries one site per 48 candidates on average. Three quads survive from one shoot. A close lip loses almost its entire profile. |
| [Fern Bank](../../stdlib/botany/understory.wgsl#L99) anchors each blade on a drawn stem edge, even as a young tip curls. Two folded wings and eight bands form each pinna. [Moss](../../stdlib/botany/understory.wgsl#L171) has rosettes, feathers and fruiting stalks. | Every crown starts with the same twelve age ranks. Change a whole plant’s stage and shelter first. Let one crown have a missing outer frond, another two opening tips, a third a spent lower skirt. Check the silhouettes together in clay. |

**Retire endpoint-only tapered cards near the camera.** In the initial local `ravine_loft` experiment, `ravine_botany.wgsl` passed only the four corners to `stdlib/botany/gorge_flora.wgsl` for moss, litter and canopy sprays. In `gf_eval_frond_blade` the width envelope peaks at `t = 0.5^(1/0.8) ≈ 0.420`. Its endpoint factors are 0.00779 and 0.00076. With 100 mm half-width and no serration, the 1 mm floor leaves a **2 mm strip** at both ends of a nominally 200 mm blade. A cutout can only remove coverage. The same experiment samples 14 cosine teeth on six fern intervals, giving exactly two apparent cycles because `14 = 2 × 6 + 2`. The local North Shore v7 fern already samples interior stations and a midrib. Its pinnae still share one folded sheet. Both experiments were untracked at review time.

## Spend the same moss area on a softer edge

Ravine’s [rock and rosette](../../out/studies/ravine-20261228/index.html#20-2763) share a growth field. Its bed factor scales height from 0.212 to 1.121 and vitality from 0.259 to 1.018. The [moss shader](../../out/studies/ravine-20261228/index.html#20-2786) keeps the support axis for sky access and the blade normal for local incidence. These are separate decisions.

The first [Fern Bank sampler](../../scenes/fern_bank/grow.wgsl) accepted a root with probability `H` from [the rock habitat](../../stdlib/materials/karst.wgsl#L115). Accepted tufts got 12–36 mm regardless of habitat. At the margin a rare survivor can be as tall as the richest growth.

* Fern Bank now uses acceptance `√H` and height `h₀ H^¼`. For similar shapes, projected area scales with height squared. Expected summed area stays proportional to `√H × H^½ = H` before overlaps. At `H = 1/16` that gives four times as many survivors, each half as tall.
* Check for density seams at face boundaries. For `N` trials, face probability `p` and area per unit UV `J`, trial density is `Np/J`. The [anchor](../../stdlib/domains/bedded_rock.wgsl#L205) already has the three corners, so `J = res² |(P₁−P₀) × (P₂−P₀)|`. Multiply acceptance by `min(1, ρJ/(Np))` to cap the pre-habitat density at `ρ` shoots/m². Compare the habitat view with the silhouette at grazing incidence.

## Make the opening visible in the leaf

[Ravine](../../out/studies/ravine-20261228/index.html#20-2480) faces the shadow query toward the sun and the visible sheet toward the eye. It gathers light on opposite sides. Loft’s [slab lighting](../../stdlib/materials/foliage.wgsl#L80) and [Fern Bank](../../scenes/fern_bank/surface.wgsl) already separate reflected and transmitted light. [Fern Bank tissue](../../stdlib/botany/understory.wgsl#L282) returns tinted transmission directly.

1. Isolate one frond with `subject=3`. Fix exposure and move the sun behind it. For age and longitudinal UV both 0.5, with no damage or spores, green transmission is `0.52 exp(−4.15 × 0.2165) ≈ 0.212`. A fully resolved midrib adds 0.35 mm, reducing that coefficient to 0.050. The rib should turn dark in transmitted light while remaining pale in reflected light. These coefficients precede visibility, incidence and display mapping.
2. In the indirect view (`channel=7`), look for leaks through a frond close to a dark wall. [Fern Bank](../../scenes/fern_bank/surface.wgsl) gathers at `P ± 0.052n` in the small scene. The 104 mm separation is nearly one probe interval. In the gorge the separation is `2 × 0.726 × 0.24 ≈ 0.348 m`. Each trilinear query reads eight probes. If one offset crosses a wall, interpolation can import its far-side light.
3. [Surface shading](../../scenes/fern_bank/surface.wgsl) preserves the mesh normal before turning the sheet toward the eye. Age, printed veins and the [cuticle](../../stdlib/botany/cuticle.wgsl) affect diffuse and transmitted pigment. The sign of the original normal selects the underside treatment. Anisotropic GGX uses the measured tangent with axis widths `r²a` and `r²/a`. At full cuticle strength the aspect parameter is 1.51, so the ratio of widths is about 2.28. Ravine’s [cuticle](../../out/studies/ravine-20261228/index.html#20-2109) uses a ratio of `4.46/1.734 ≈ 2.57`.
4. Step back to the whole bank. A 16 mm pitch with 10 mm blades leaves about 2.7 pixels of clear gap at 1,200 pixels across 2.67 m, face-on. Triple that field width and the gap drops below one pixel. Compare coverage against a downsampled close view before sharpening. Keep [distant sprays](../../scenes/north_shore_v6/coverage.wgsl#L73) where the gaps merge.

The present wide set uses authored boughs and folded foliage. A procedural extension could use [branch competition](../../stdlib/botany/colonization.wgsl), [pipe sizing](../../stdlib/botany/pipe_model.wgsl) and [fork collars](../../stdlib/botany/branch_weld.wgsl) to let one heavy limb frame the opening. Judge it against the sky before adding leaves. The [captured WGSL](../../out/studies/ravine-20261228/wgsl/gpu20.wgsl) receives ordinary canopy vertices already built. The host’s branch construction remains unknown.

## Tracing an individual stem back to its shelf

In the final [gorge](../../scenes/fern_bank/banks.wgsl) eight wet ledges each have a face and a pair of coordinates in that face. The moss tips, ferns, broader leaves and hanging stems nearby sample offsets around those coordinates. Follow the new trailers midway up the left wall. Each cluster starts at a point on the submitted mesh and each leaf meets a particular node. The tip moves with time while the root stays fixed.

The [trailing stems](../../scenes/fern_bank/grow.wgsl) use the same vertex allowance as the coarser vines. Twenty three-sided intervals require 20 × 18 vertices, and three folded blades use 3 × 72. Four such stems fit exactly into one 2,304-vertex vine. Sixteen former vine sites carry up to 64 finer stems. Replanting the left shelves used space previously assigned to scattered growth on the opposite bank. A view across the whole gorge can expose that trade.
