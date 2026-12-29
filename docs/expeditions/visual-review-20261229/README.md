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

The [Ravine Buddies workflow](../../../tools/loft-verify/visual_expedition/ravine.workflow.ts) asks whether one change can beat both [the external WebGPU opening](../../ravine/figures/approach.webp) and unchanged [Fern Bank](../../../scenes/fern_bank/README.md) without making the second Loft view worse. Fern Bank won the earlier approach comparison and already has a waterline camera. The plan runs once per launch. Its timers, feedback loops and shared ledger live inside that one workflow.

### Preview and launch

Run from the primary Loft checkout. Preview snapshots the plan and reports the first step without rendering or dispatching models.

```sh
cd "$HOME/git/loft"
runner="$HOME/git/buddies/bin/expedition.mjs"
plan="$PWD/tools/loft-verify/visual_expedition/ravine.workflow.ts"
node "$runner" check "$plan" --repo "$PWD" --out "$PWD/out/studies/beat-ravine/preview"
```

**Budget.** The live file interprets 40k as Buddies' USD reservation ceiling of $40,000. Verify the unit before dispatch. The two-hour window limits new work. Admitted calls can finish later. The current attempt limits give at most 79 model calls and $115 of declared reservations in one uninterrupted run. That includes three opening reviews, twelve trials at up to $8 each, four theory calls, eight challenges and four director decisions. A builder reserves $4 and each other call reserves $1. Pauses and relaunches can add calls. Buddies has no price entries for the configured Codex models in the inspected version. Reservations cannot guarantee a provider billing limit.

The live command pins HEAD and uses local GPU capture. It requires the committed [capture helper](../../../tools/loft-verify/visual_expedition/capture.mjs), Git with Cambium, an existing primary `target/lab/loft`, the shared Mac agent-build gate, tar, cwebp and dwebp. Keep board messaging disabled so the reviews stay separate. No cloud GPU is provisioned.

```sh
id="ravine-$(date +%Y%m%d-%H%M%S)"
node "$runner" run "$plan" --id "$id" --detach
node "$runner" status "$id"
```

To stop an active run, use `node "$runner" stop "$id" --why "End visual study"`.

### What runs together

The control render comes first. If it fails, no model call starts. A visual diagnosis and a challenge to the strategy then run independently. Disagreement gets a third opinion. An early **PIVOT** stops before any build. Missing evidence holds the run.

After that decision, each visual lane researches, builds, renders, receives a blind critique and can start another experiment as soon as its own result arrives. Six Codex slots serve the whole plan. One local capture slot serializes GPU batches. A slow geometry build leaves the other lanes free to advance. There is no recurring job outside the expedition.

| Chain | Work | When it repeats |
| --- | --- | --- |
| Geometry | Banks, cliffs and growth | Each visual lane gets up to two attempts. |
| Lighting | Openings, shaft, spray and light transport | A failed comparison informs a different mechanism. |
| Materials | Surface response and pool | Researchers can inspect their prior opening, patch and feedback. |
| Composition | Fringe, riparian plants and valley staging | A win ends that lane. The director can authorize a third attempt after a loss. |
| Theory | Derive a quantitative prediction, then independently check it | At launch of the lanes and again after an hour if work remains. Rejected claims are marked. |
| Red team | Challenge the weakest causal claim and name a cheaper test | First result or 15 minutes, then every two results or 15 minutes. Eight visits maximum. |
| Director | Continue, redirect, retire or grant an extra experiment in one lane | First result or 30 minutes, then every three results or 30 minutes. Four visits maximum. |

Observer timers run while visual work remains. A visit waits for its own predecessor. Decisions apply to future attempts and leave active work alone. The scheduler stops when work runs out, even if time remains.

### What counts as a win

Each builder makes one isolated shader commit on the frozen base. The host checks its parent and file scope, repeats the opening losslessly and checks control and executable hashes. It renders two 960 × 540 views with nine eye samples per pixel. Loft frames pass through q95 WebP before PNG review. The external reference is a saved WebP with a different capture history.

Two fresh judges see three shuffled openings and two independently shuffled waterline frames. They receive no intervention, ledger or label key. A vote requires a credible opening that uniquely beats both controls and at least ties unchanged Loft at the waterline. There is no matched external waterline. Split votes go to a third judge. Two votes shortlist a candidate. The comparison establishes neither motion quality nor speed.

### Reading and recovering a run

In the primary checkout, inspect `out/studies/beat-ravine/round-*/`.

- `ledger.json` records dispatched inputs, completion order, findings and steering. A paused evaluation can replay pending work with the original prompts. Completed entries retain their decisions.
- `capture-*/manifest.json` records each batch, hashes, image labels and candidate revision. Raw frames stay in that capture's `raw/` folder.
- `verdict.json` records the stopping stage, votes, shortlist and next step. **HUMAN_REVIEW** leaves multiple winners unranked. A sole winner gets a recommended commit. **PIVOT** can be a completed experiment, so Buddies status `met` alone says nothing about visual quality. No candidate merges or pushes automatically.
- An incomplete lane leaves siblings running and blocks a full verdict with **NEED_EVIDENCE**. Check Buddies status first if capture or initial review failed before a ledger or verdict existed. Correct the cause and launch a fresh round for cached failures.

## Historical evidence

The [December 29 replay](../../../tools/loft-verify/visual_expedition/archive/review-20261229.ts) preserves the old review for reproducibility. The live expedition does not launch it. It reviews 43 masked files across 16 rows, including portraits and hidden duplicates. It depends on the original ignored archive at `~/git/loft/out/studies/expedition-review-20261229`. It can request one more review on disagreement and writes `decision-<step>.json` in that archive. It does not build or render. Missing evidence or a bad citation holds the run. It has a separate two-hour, $14 reservation budget.

From Loft, use these provider-free tests with the installed Buddies package. The first simulates the Ravine decisions at the dispatch boundary. The second runs the Buddies engine with synthetic turns. Neither test establishes live model access or image quality.

```sh
node tests/visual_expedition/ravine.mjs
node tests/visual_expedition/review.mjs
```
