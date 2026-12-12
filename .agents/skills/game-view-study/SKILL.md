---
name: game-view-study
description: Evaluate Loft environments and models at gameplay distance and in motion. Use when a game looks flat, cluttered or unstable, or when comparing visual changes against a frame budget.
---

# Judge the player view

Start with the player's actual framing, resolution and movement. Name what must be legible during play and what can disappear with distance. Capture a repeatable approach, turn or interaction. Use the same input trace or camera path for A and B.

1. Freeze a representative frame. Compare the silhouette, cast shadows, foreground occlusion and contrast against the background. Test one change at a time. The [glasshouse example](../../../docs/STUDIES.md#game-view) crosses geometry detail with lighting, then moves the camera.
2. Check the view in motion. Look for sparkling distant detail, shadows that slide, repeated structures, abrupt level changes and silhouettes that merge. A still cannot settle these. For animation and contact timing see [motion-craft](../motion-craft/SKILL.md).
3. For a changing environment, check the same location before, during and after the change. Do exposed surfaces have thickness and a distinct interior? Does debris settle and cast shadows? Is the final state readable from another angle? Confirm that the playable surface agrees with the picture.
4. Measure the same workload twice, baseline and candidate. Record adapter, resolution, overrides, frames, GPU p95 and contention. Check whole-frame pacing separately in the host game, including simulation and input. See `loft docs studies` for the profiling command.

If detail is expensive, keep actual silhouettes, spend shader detail on surfaces the player gets close to, and test repeated parts as instances. Recheck the original camera path before adopting a cheaper version. Report the visible change and timing evidence separately.
