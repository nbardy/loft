# November engine integration

This is a crosswalk from the November experiments to the current implementation. All revisions below are immutable Git objects. The date on a historical measurement identifies the code that was measured.

| Experiment | What survived |
| --- | --- |
| Context and affine offsets · `98d4efac`, `41281de7`, `0fe7ea09` | Context support also landed via `fa0ac8b0`. [The checker](../crates/loft-check/src/check.rs) accepts a literal displacement next to a vector, rejects point addition, and still checks the spaces of two typed operands. The [size experiment](2026-11-20_v1/design/lean2_spike.md) recorded a no-go. |
| Timestamp repair · `b2dd43c3` | [The native clock](../crates/loft-native/src/lib.rs) already checks each required pair and spans the earliest start through the latest end. [The clip contract](../crates/loft-cli/tests/clip_contract.rs) checks 16 values in the timing array directly. An exact ten-key limit would reject later metadata. |
| Recording and traversal · `d89c2895` | Dirty inputs landed in `a284e041` and live in [Inputs](../crates/loft-std/src/inputs.rs). The [current encoder](../crates/loft-runner/src/encode.rs) groups adjacent untimed work and observes pass boundaries for timing. The older hardwired BVH and embedding changes stay in the source revision. |
| Typed host · `f286b028`, `1afd3cd6` | Keep the [recorded K6 decision](2026-11-20_v1/design/metaengine.md#9-results-25-nov-2026-s0-s1-and-s3-are-not-merged). The old host and parser remain available for comparison. |
| Image laws · `41ffb4e7` | [Hatched capsules](../scenes/styles/hatch_capsules.loft) now uses an ordinary [presentation pass](../stdlib/styles/hatch.loft). It preserves the two shadow thresholds and silhouette edges with no new grammar. |
| Native, replay and compiler trials | [Phase 2](2026-11-20_meta/phase2.md) and the [lane reports](2026-11-20_v1/lanes) recover the previously missing measurements. C1b and C1d come from `bb7e43cd`, C1c comes from `ed263792`. D2's explicit whole-buffer binding probe `eee53f00` is historical. |
| Material and print trials · `1d6323a6`, `68bcb7a3` | [Lineup](../scenes/crab_lineup.loft), [hermit](../scenes/hermit.loft), the sea-print library and the independent [lighting control](../scenes/showcase/std1d/controls.py) are live. The older table reader fails the current drawn-row check. The harbor estimator syntax and the provisional host are preserved at their original revisions. |

To compare the old compiler, read a scoped diff such as `git diff f858d61f d89c2895 -- crates/loft-runner/src/encode.rs`. To inspect the harbor studies, run `git archive --format=tar 68bcb7a3 scenes/showcase/std1c stdlib | tar -tf -`. These comparisons leave the current checkout alone. Old timing tables and the standalone furnace control do not measure the standing rider.
