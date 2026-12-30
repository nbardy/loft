# Quality-conditioned replay for Loft v2.1

Start from the retained mixed-RL step 12, on a new fork. Keep the original checkpoint frozen.
Test whether predicting a finished project directly from the brief helps Generate while preserving
the ability to revise a draft. This is corrective supervised learning on sampled work. The quality
label is an input. No policy gradient, DPO update or judge training happens in this package.

## One loop

1. Sample a new scene with a requested grade of good or great. Save the unconditioned prefix,
   actual sampled prefix, assistant tokens, files and render receipt separately. Keep failures
   in the denominator when reporting render success.
2. Give the critic the brief and image. Ask an expert to fix the largest visible problem. A change
   to shape, layout, materials or lighting should be motivated by the image. Render the revision.
3. Rate both stills using [the rubric](review.md). In blind review, show one card at a time.
   Keep the reviewer identity, strength and limitation in the audit trail. Only the grade and
   optionally the five coarse attributes enter the training system message. Never put a solution
   or the critic's explanation into a Generate prompt.
4. Keep pairs whose revision is good or great and strictly better. Excluded cases remain reviewable.
   Invalid programs need a separate compiler-repair dataset. Never fabricate a bad visual grade for
   a missing image. Group linked rows by project before splitting.
5. Fit one fork per conditioning variant using identical projects, targets, ordering and budget.
   Check new renders on the same previously unseen briefs with the same seeds, timeouts and retries.
   Freeze a new parent only after an independent comparison. Mine failures on training prompts only.

## The five targets for one pair

| View | Visible state | Quality label | Supervised action | Loss share |
|---|---|---|---|---:|
| Finished Generate | Brief, empty project | Observed final | All revised files, render | 50% |
| Draft Generate | Same brief, empty project | Observed draft | All original files, render | 10% |
| Correct | Original Improve session with seed, draft and tool context | Observed final | Repair and render | 20% |
| Iterate, turn 1 | Brief, explicit request to make a rough draft first | Session endpoint | Write draft and render | 5% |
| Iterate, turn 2 | Exact earlier calls, tool replies and real draft image | Same endpoint | Repair and render | 15% |

The two Iterate rows reconstruct one trajectory. Their prefixes align exactly at the action boundary.
The first action is supervised once within that trajectory. These are reconstructed demonstrations,
not verbatim original agent conversations. The draft is a small positive imitation target under its own
grade. This can still teach bad habits. Compare to a draft-free run if validity falls.

For example, the same user brief of a violin submarine accompanies both a head-on draft graded
okay and a side view graded good. Each Generate row starts without images or critique.
A direct sampled success can be labeled with the shared relabel function. Always pass the
untouched prompt and the observed review. Give log probabilities from the behavior policy no
role in relabeled SFT.

~~~python
from loft_quality.conditioning import sampling_prefix, relabel

requested = sampling_prefix(original, path="generate", quality="great", mode="quality")
# Sample with requested, render, then obtain a Review for the actual image.
prefix, targets = relabel(original, "generate", observed, assistant_tokens, mode="quality")
~~~

Use plain for a task-only control, quality for the overall note, axes for the overall note plus
brief, geometry, materials, lighting and composition. All retain the original art direction.
Use quality first. The small pilot has few examples at any particular combination of five grades.
The axes sampler requesting all great is an extrapolation.

## Reproduce the pilot

The data adapter intentionally targets the locked tournament banks, template and Loft receipts.
Run in the existing offline tournament environment. It supplies the Creative controller
(dcc69c00c0f7e8c2a51e173508ae4c302f2bece1 plus the local controller patch), pinned Tinker SDK,
renderer and tokenizer. Do not substitute the current Creative branch. Other banks require a
new split and provenance audit. The adapter is offline and creates no service client.

~~~bash
cd ~/git/loft/out/loft-hill-climb-01/tournament
source environment.sh
O="$L/out/quality-replay-01"
export PYTHONPATH="$L/tools:$PYTHONPATH"
run_python -m loft_quality prepare "$T" "$O/new-cards"
# Use pilot.jsonl for replay. For an independent rating replace it with the new JSONL.
run_python -m loft_quality build "$T" "$M/pinned/stdlib" "$O/pilot.jsonl" "$O/new-build"
run_python -m loft_quality check "$O/new-build"
~~~

Use fresh output paths. Run large jobs under agent-build. The check reconstructs SDK datums,
validates masked loss and project mass, compares the arms, and verifies split disjointness.
It replays file operations against archived render receipts without invoking the GPU.
Legacy draft receipts bind only the entry source and frame. The bank checksum also pins the
stored siblings. No still verifies motion.

For a budgeted training caller with a fresh client and reserved spend, use the grouped iterator.
The generic rollout trainer reads the file format but ignores these per-view weights.
Cross-entropy is averaged over each target, then weighted within project and averaged over
the projects in that step. No loss lands on the prompt or image tokens.

~~~python
from loft_quality.batches import batches, train_step

for names, data in batches(folder, "quality", projects_per_step=4):
    # The calling runner owns budget reservations, telemetry and checkpoints.
    result, update = train_step(fork_client, data, adam)
~~~

The pilot yields eight updates per epoch at four projects per step. Treat these weights and batch size
as starting points. The small internal dev split checks serialization and loss only. The same source
material may have appeared in earlier experiments. For promotion, count invalid, truncated and no-code
rollouts, blind paired visual wins and losses, and substantive Improve changes at fixed cost.
Resample confidence intervals by prompt. Keep untouched confirmation prompts separate from development.
A lower training loss alone does not establish improvement.

## Private trace preservation

Run loft_quality.preserve with the Loft root and a fresh private destination. It reads local Codex
and Gemini stores and the two receipt-verified cached Loft archives. Run loft_quality inventory with
that vault and a fresh second destination to verify hashes and supplement Gemini calls from SQLite.
Snapshot counts are sessions. Archive counts are files. UUID and exact-content matches are excluded
where identifiable, but converted and native text can still overlap. Never add these counts together.

Keep the vault local. Tool output and historical archive members can contain private content.
They are marked trainable=false. Before training, redact secrets and unrelated material, bind each
project to its Loft version, verify file and frame correspondence, and deduplicate against training
and evaluation prompts, projects and images. This pilot imports no rows from the vault.

## Midtraining from recent agent writes

Use a small code-completion supplement on a separate fork. This data teaches how to fill gaps
in Loft and WGSL files, with surrounding source as context. Keep the artist's visual training
and held-out render comparisons separate. Never concatenate the original logs into training.

The extractor scans literal patches, heredocs and Gemini file edits in the preserved native
sessions plus newly indexed sessions. It never executes the commands. It matches contiguous
runs of at least five lines to a chosen Git revision, ignoring indentation and trailing whitespace.
Only committed source from scenes and stdlib supplies model-visible text. Each example records
the blob, source lines, stdlib tree, session, observed model labels and evidence digest.
This establishes correspondence with a write, not authorship, tool success, compilation,
the exact toolchain originally used or a visual improvement. A multi-model session can contain
work from several contributors. Shell-generated files and heavily rewritten code can be missed.

Run from the same tournament environment as the replay builder, with a fresh output folder.
The commands below use the previously preserved private vault. The scan adds live sessions
missing from that vault. For new turns in existing sessions, take a fresh vault first.

~~~bash
cd ~/git/loft/out/loft-hill-climb-01/tournament
source environment.sh
export PYTHONPATH="$L/tools:$PYTHONPATH"
archive="$L/out/quality-replay-01"
dest="$L/out/chat-midtrain-next"
run_python -m loft_quality.midtrain scan "$L" "$archive" bf9f8438 "$dest"
run_python -m loft_quality.midtrain select "$L" "$dest"
run_python -m loft_quality.midtrain prepare "$dest"
~~~

Use agent-build for bulk scans and tokenization. The stages are offline. For deterministic
reselection copy scan.json and matches.jsonl into a fresh folder and start at select.
Keep additional session captures and evidence receipts private. Only train-prepared/prepared.jsonl
is intended as a training input. Use dev-prepared/prepared.jsonl for code loss only.

Selection excludes substantial five-line matches against the Pass 3 scenes and stdlib at
90cc040d, the 270 seed projects, other targets and cross-split targets in context. Short or
rewritten fragments can still overlap. The scanner checks for common sensitive string patterns.
North Shore versions, botany and textures are reserved for development. Sessions spanning
both sides lose their development rows. The final token check decodes every supervised span
back to the selected source and checks for shared sessions, families, files or target IDs.

For the first comparison, use no more than one pass. Mix by supervised tokens, since the
short infill answers are much smaller than a complete scene. Compare the retained parent
and a fork with this supplement on paired Generate and Improve prompts at fixed budgets.
Track validity, visual wins, material changes and regression on unchanged subjects. A lower
code loss alone is insufficient to replace the parent.

## Direct development conversations

Keep human-led engine and scene discussions separate from both the code infills above and
the corrective training loop. The development extractor takes a private scope JSON file
containing a direct map from verified root session IDs to project labels and an exclude
array of root IDs. Include the corrective thread in exclude. Descendants follow parent
links. Unlinked CLI sessions and expedition workers never become direct examples just
because they ran in the same checkout.

~~~bash
cd ~/git/loft/out/loft-hill-climb-01/tournament
source environment.sh
export PYTHONPATH="$L/tools:$PYTHONPATH"
run_python -m loft_quality.development "$L" "$L/out/quality-replay-01" \
  "$L/out/chat-midtrain-01" "$L/out/loft-development-next" \
  "$L/out/loft-development-01/scope.json"
~~~

Run bulk recovery under agent-build. Supply a new output path. Keep the output and
the scope private. The index refers to earlier vault artifacts by path and SHA-256,
so preserve those vaults as well. The Gemini database supplies visible steps before
the exported transcript starts. When comparing a different Gemini version, cross-check
the message fields against transcript_full before accepting the capture.

Each direct-review.jsonl row includes a request, a visible reply, the source range
and counts of matching tool calls. Ranges are inclusive, with zero-based visible
event indices in the Codex snapshots and original step indices in Gemini. The base
commit is the session or expedition starting point when known. It does not prove
which revision produced a particular image. Matching engine or scene paths can
mean a read, an edit or a test. The row itself omits tool bodies and images.

All rows remain private review candidates. Exclude unsupported claims, logistics
and private material. Match revisions to actual files and frames before teaching
visual critique. Split by related project and thread before generating examples
so a follow-up cannot leak a held-out answer. Never train on an unsupported claim
of having run a tool.
