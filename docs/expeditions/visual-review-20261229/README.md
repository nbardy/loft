# Loft visual expedition · Should we keep going this way?

**Decision on 29 December 2026 — keep the engineering, reopen the art direction.** Fern Bank is the strongest approach shot. Wave 3 is a better base for the other nature views than Stage A. Keep the older wood as a visual control. Both heads improve with the full tier, but neither portrait holds up as a photograph. The claim that four polish items will finish the job has no supporting comparison.

[Interactive review](../../../out/studies/expedition-review-20261229/index.html) · [Blind ballots, material tests and limitations](RECEIPTS.md) · [Run the Ravine challenge](#run-the-ravine-challenge) · [Original handoff](../../../agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/FINAL_NATURE_HANDOFF.md)

## The six competing directions

Each page gives four interventions, ten equations, the rival explanation and a stopping rule. They are a pool of alternatives. Running every combination would spend most of the budget disproving the same idea.

| Direction | The bet | Start or change course | Key equations |
| --- | --- | --- | --- |
| [A · Frame the falls](A.md) | The opening competes with the waterfall | Two small fixes failed their predicted effects. Try a new camera against a distant, irregular background. | A04, A07 |
| [B · Grow the bank](B.md) | The eye wants wood that bends around damage and meets the ground | The mask trial improved color. Test real root contact or the wound in gray. | B04, B08 |
| [C · Place the light](C.md) | Changed donor directions can masquerade as poor materials | Recover explicit scene lighting before expanding the directional basis. | C04, C07, C10 |
| [D · Give faces an expression](D.md) | Eyelid, lip and tooth contact dominate identity at portrait distance | Recover the twelve input tables and first separate eye visibility from source size. | D03, D08 |
| [E · Keep detail stable](E.md) | Footprint and coverage erase detail or create sparkle | Isolate cheek highlights and hair coverage under a moving camera. | E05, E06 |
| [F · Replace the representation](F.md) | Explicit geometry or a different visual target may outperform more procedural tuning | An authored three-object set competes with a generator under the same time and triangle caps. | F05, F09 |

For a ten-equation first read use **A04, A07, B04, B08, C04, C07, D03, E06, F05 and F09**. They trace one path from composition through physical construction and transport to held-out testing. All sixty are explained locally. Experimental thresholds are our proposed allocation rules. They are not universal perceptual thresholds.

## Where I would spend the next 90 minutes

| Time box | Work and decision |
| --- | --- |
| 0–15 min | One person owns reproducibility. Test the native Metal constructor issue, check the revised fixture coverage, inventory the missing Tier inputs. If a control fails, report it and keep unrelated lanes moving. |
| 15–45 min | Two disjoint visual tests. For nature, put a rough, receding ridge behind the gorge and compare it with A4 at fixed exposure. For heads, if inputs exist, cross unchanged vs broad key with current vs independent corneal visibility. Four combinations on each face. If unavailable, use the second slot for B3 versus a sculpted F1 control. |
| 45–65 min | One shared render batch. Lock inputs and render the control twice. Inspect beauty and masks for the lip, iris, enamel and silhouette. Submit one deliberately unseen view or light. If the branch only wins in the tuning view, label it shot-specific. |
| 65–80 min | Fresh image-only reviewer records first read, failure location and ties. Opportunity-cost reviewer separately names the cheapest competing explanation. A challenger sees the images independently only where they disagree. |
| 80–90 min | One editor unmasks, appends the result and selects the next test. Preserve dissent. Release GPU slots before deliberation. A research result cannot approve a new default or frozen image. |

This is a proposed next budget. The work completed in this review is recorded below. The time box does not authorize paid capacity or an unattended run.

## How the expedition stays adaptive

1. **Before the run**, write a camera, input revision, alternative, numeric forecast and the result that would reverse the bet. Include a repeat and freeze the held-out case.
2. **Run one cheap discriminator.** A measured effect must match a visible cause. The lowest gray count lost to the combined bark change. The smallest sky gap lost at water level.
3. **Choose a consequence.** Missing inputs mean recover evidence. Two identical controls judged differently mean rerun the review with new labels. If metrics and pictures disagree, fix the instrument. A failure on a second camera blocks generalization. Two unsuccessful attempts at the same mechanism redirect the next slot to a competing category. A single repeatable win earns a controlled transfer test.
4. **Keep one physical description.** Share metric charts, shape and damage fields, raw slope moments and radiometric units. Fork schedules for cheap bakes, directional transport and a reference integrator. Promote a module only after two consumers preserve the look with explicit costs. A film treatment and a specific hero asset can remain local.
5. **Reopen the board on evidence.** A new image, failed device, missing input or credible counterexample triggers re-ranking. Adding people by the clock increases duplicate work. Keep parallel ownership disjoint and serialize integration on the actual target revision.

## Decision log

| Round | Evidence | Disposition | Next claim at risk |
| --- | --- | --- | --- |
| 0 · Masked frames | 25 distinct saved nature and head captures. All six nature pairs favor Wave 3. Fern Bank still leads G0. Full tier wins six portrait comparisons. | Keep those controls. Reject a release score. | Do small material and canopy fixes solve the defects? |
| 1 · Material and light | Two cameras, two treatments and their combination. Restoring donor constants affects both scenes. Stock Ravine fails Metal. | Preserve the combined bark trial as a control. Isolate the device problem. | Do shape and contact beat another color change? |
| 2 · Rival compositions | Four compositions, two cameras. The larger closure wins one view and loses another. | Pivot away from vine count. | Can a different camera or a receding background protect the waterfall in both views? |
| 3 · Head and shared tech | Missing live inputs. Existing code shows camera-relative lights and deliberate fourth-power width. | Recover inputs before changing skin physics. Park cavity transport and glint papers. | Does separately visible eye reflection or broader studio lighting restore expression? |

## Run the Ravine challenge

The [Ravine Buddies file](../../../tools/loft-verify/visual_expedition/ravine.workflow.ts) runs the strategic review, competing builds and blind comparison in one launch on the checked-out Loft commit. It writes one verdict for the round. It uses [Fern Bank](../../../scenes/fern_bank/README.md) because that scene won the initial approach comparison, runs on the local Metal path and already supports a second view. [Ravine](../../ravine/figures/approach.webp) is a 960 × 540 capture of the external WebGPU application. Loft's own ravine_loft scene cannot stand in for it.

Run from the primary Loft checkout. The installed Buddies CLI resolves a live plan against its current Git directory. The preview snapshots the plan and summarizes the first step. It does not dispatch agents or render.

```sh
cd "$HOME/git/loft"
runner="$HOME/git/buddies/bin/expedition.mjs"
plan="$PWD/tools/loft-verify/visual_expedition/ravine.workflow.ts"
node "$runner" check "$plan" --repo "$PWD" --out "$PWD/out/studies/beat-ravine/preview"
```

A live run uses the installed Codex models. The round shares a two-hour, $14 reservation budget. Up to six review calls reserve $1 each. Two builders reserve $4 each. An early pivot uses two or three reviews and skips both builds. Buddies checks reservations before calls. Provider billing can differ from those estimates. No cloud GPU is provisioned. The live command takes a fresh snapshot and pins HEAD at launch.

```sh
id="ravine-$(date +%Y%m%d-%H%M%S)"
node "$runner" run "$plan" --id "$id" --detach
node "$runner" status "$id"
```

Use `node "$runner" stop "$id" --why "End visual study"` to stop the run. A held run waits for intervention. Check the step reason before starting a fresh round. Keep board messaging off to separate the reviews. The [capture helper](../../../tools/loft-verify/visual_expedition/capture.mjs) must be committed at the launch revision. It expects Git with Cambium, an existing primary `target/lab/loft`, the shared Mac agent-build gate, tar, cwebp and dwebp. No photographs, ignored prior images, portrait inputs or shader patches need to be staged.

### How to interpret the result

1. The local control renders before the first model call. Two reviewers see the real reference and unchanged Loft independently. One diagnoses the pictures. The other reads the prior evidence and challenges whether the two builds are worth doing. A disagreement gets a third read. A decision to pivot records the alternative and ends the round before any builder starts. Missing evidence holds the run.
2. If the test goes ahead, each isolated builder gets its visual diagnosis, the strongest objection and a measurable stopping condition. Each makes one scene-local commit. They cannot change the camera schedule, image postprocess, compiler or capture script. One changes form and the other light or surface response. The host reads their WGSL from Git. No builder executes a render.
3. The host repeats the opening and checks the lossless image and binary hashes. It renders two views per fork with the same nine eye samples, seed, resolution and exposure controls. Loft images go through q95 WebP and back to PNG. The captured WebP is decoded once. The saved source views have different histories. No GPU speed comparison follows from this test.
4. New judges receive no diagnoses, strategy reviews, or builder reports. Two independent image-only calls rank four openings and three separately shuffled waterline frames. The latter protect against a camera-specific trick. There is no matched external waterline. Only a unique first-place challenger on the opening that at least ties unchanged Loft at water level earns a vote. When the first two support different choices, a third judge sees the frames in another order. Two abstentions end the vote. Each judge gets a detached evidence commit with masked PNGs, separate from the candidate commits. Masking hides names and version history. Familiar scenes may still be recognizable.
5. Read `out/studies/beat-ravine/round-*/verdict.json` in the primary checkout for the vote details, keys, competing explanation, candidate hashes and next step. The run also keeps raw inputs, captures and manifests. Check the stage field to distinguish a direction change before building from a rejected comparison. Two supporting votes earn **HUMAN_REVIEW**. Otherwise the result is **PIVOT**. In both cases Buddies can report `met`, meaning the experiment finished. Missing pixels, malformed ranks, out-of-scope edits, identical openings or a changed control put the run on hold. Nothing automatically merges or pushes. Motion, actual human preference and performance still need their own evidence.

## Historical evidence

The [December 29 replay](../../../tools/loft-verify/visual_expedition/archive/review-20261229.ts) preserves the old review for reproducibility. The live expedition does not launch it. It reviews 43 masked files across 16 rows, including portraits and hidden duplicates. It depends on the original ignored archive at `~/git/loft/out/studies/expedition-review-20261229`. It can request one more review on disagreement and writes `decision-<step>.json` in that archive. It does not build or render. Missing evidence or a bad citation holds the run. It has a separate two-hour, $14 reservation budget.

From Loft, use these provider-free tests with the installed Buddies package. The first simulates the Ravine decisions at the dispatch boundary. The second runs the Buddies engine with synthetic turns. Neither test establishes live model access or image quality.

```sh
node tests/visual_expedition/ravine.mjs
node tests/visual_expedition/review.mjs
```
