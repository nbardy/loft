---
name: visual-studies
description: Iterate on Loft art with matched renders. Use for comparing silhouettes, angles, shader balls, lighting rigs, parameter variations or alternative designs before committing to a final shot.
---

# Compare a visible change

Pick the question the picture needs to answer. For example, will a bevel catch the light at playing distance? Predict where a highlight should appear. Keep the current render as A.

From the Loft root, see [Studies](../../../docs/STUDIES.md) or `loft docs studies`. Copy the relevant step from [the runnable graph](../../../docs/studies.json). Replace its scene, controls and output location. Run with `tools/gpu_lock.sh target/lab/loft-tools run path/to/graph.json`.

- **Form** — Check a three-quarter view and a profile in clay. For an orbit, `aaa_plate` samples three times plus clay. Freeze the pose separately if time drives motion. For a custom camera, use explicit `sheet` entries.
- **Surface** — Compare the same patch on a ball and a beveled block under soft and grazing light. A highlight that stays in the color channel suggests painted lighting. Use [multi-scale-material-study](../multi-scale-material-study/SKILL.md) for scale and filtering.
- **Variation** — Bracket a live parameter around the baseline. Add a second axis only to test interaction, such as relief under two lights. Use per-view `set` for changes affecting build rows or certified geometry.
- **Composition** — Compare the same pose with several crops or camera positions. Check the winner at display size and from one angle you didn't tune.

Read the labels and inspect the actual tiles. If two extremes look identical, verify that the scene reads the parameter and that the report has no warnings. Describe the visible tradeoff, keep the stronger version or revert, then check it in the intended shot. Stop when the comparison answers the question. A full gallery is optional.
