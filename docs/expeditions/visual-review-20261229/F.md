# F · Compete on how the scene is built

What if a general procedural renderer is an expensive way to get this particular shot? Treat the same subject as an authored asset, a calibrated procedural model, a sampled lighting field and a deliberately simplified graphic design. This is a competition between products a viewer could actually choose. Comparisons within a product still need matched controls.

## F1 · Build a tiny set by hand

Give an artist or agent 45 minutes to replace the nearest three repeated forms with asymmetric geometry. A root bridges a stone, a mossy boulder loses a corner and a fallen trunk sheds bark into the shallows. A second author gets the same time and triangle allowance to improve the generator instead. Re-render the identical camera path with frozen lights. Predict a large foreground win for explicit geometry and a cost in reuse. Reject the set if it only works head-on. Promote the three assets locally if they win. Two unrelated placements must benefit before exporting a generator.

## F2 · Fit a cause from several views

Calibrate a sparse field of broad displacements on a fixed mesh against two consented or synthetic reference angles. Begin with a tree collar or the transition from cheek to eyelid. Fit silhouettes under neutral light first, then normals under a changing light, then color. Reserve a third view and a light from the opposite side. Compare with hand tuning under the same time limit. Reject a solution that needs painted shadows, folds over the mesh, or reduces training error while increasing held-out error. Without calibrated views, use a synthetic teacher with known ground truth.

## F3 · Trade generality for measured light

For an immobile set, save six incident-light responses on the two hero surfaces and interpolate under changing lighting. Keep moving leaves and eyes on the live path. Compare a coarse response field with [C2](C.md) and an offline reference at equal memory. Predict a gain at fixed geometry and a loss around moving occluders. Reject at the first visible detached shadow under a moving branch, or if warm loads dominate the intended shot. This experiment measures the price of static lighting assumptions.

## F4 · Change the visual target openly

Render the same timed turn through a two-band diffuse treatment with drawn edge accents and through the realistic look. Keep camera, silhouette and performance identical. Test recognition of expression or identification of the waterfall at 240 px before asking which shot people would keep. A win in legibility supports a separate stylized branch. It cannot certify realism. Stop if viewers can only tell the poses apart by skin color or the sky gap.

## Ten equations

These are proposed instruments for comparing different representations. Use one fixed evaluation mask per task. Subscripts t and u denote training and unseen views. Distances use the same coordinate system on both sides.

| ID | Equation | What it tells us |
| --- | --- | --- |
| F01 | `IoU = area(M ∩ R) / area(M ∪ R)` | Compare predicted and reference silhouette sets M and R. Skip empty unions. |
| F02 | `d = medianₓ minᵧ ‖x−y‖₂` | Edge distance in pixels from prediction x to reference y. Report both directions to catch missing parts. |
| F03 | `P′ᵢ = Pᵢ + nᵢ Σⱼ bᵢⱼ cⱼ` | Move point i along its original normal by weighted control offsets c in mm. Check for inverted triangles. |
| F04 | `J = mean‖I−Rrgb‖₁ + λ mean‖∇c‖²` | Fit linear-light image I to target Rrgb with a smoothness penalty. Scale λ for mesh spacing and units. |
| F05 | `g = (eᵤ − eᵤ₀) − (eₜ − eₜ₀)` | A positive gap means larger gains on training than unseen views against control 0. Require unseen error to actually fall. |
| F06 | `L = Σⱼ aⱼ Lⱼ` | Add linear responses for source intensities a at fixed visibility and material. Recompute after motion changes transport. |
| F07 | `B = N K C b` | Bytes for N samples, K lighting responses, C channels, b bytes per channel. Six RGB half responses at 512² cost 9 MiB before mips. |
| F08 | `T = Tload + Nf Tframe` | Simple nonoverlapping shot budget for Nf frames. Use measured end-to-end time when load overlaps rendering. |
| F09 | `Δ = Q11 − Q10 − Q01 + Q00` | Interaction in a two-factor test on a common scalar Q. Use a continuous measurement such as linear error, never ranks. |
| F10 | `p = (wins + 0.5 ties) / trials` | Descriptive preference over valid comparisons. Report counts and identities of views alongside p. Correlated votes do not imply statistical significance. |

## Decision

Run F1 against B if the second structural attempt still reads as molded wood. Single-camera wins may survive in the shot directory. Prefer the cheaper method if a held-out angle and the motion test tie. Reserve F2 for calibrated references. Allow F4 to compete for an art direction, never to lower the realism bar retroactively.
