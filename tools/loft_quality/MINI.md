# Clean Inkling 2 Mini experiment

The isolated run directory is `out/mini-conditioned-01`. It holds the scripts, pinned sources, private manifests, budget receipts, checkpoints and logs. Run `status.sh` there for progress. Creating `STOP` in that directory asks the supervised loop to stop at a checkpoint and blocks provisioning. The trainer restores the last saved optimizer state when run again. An interrupted segment can leave orphan update logs, so follow the state files to count retained steps.

## Test

Start a new rank-32 adapter on the 64K free variant of Inkling 2 Mini. Hold out the original validation keys and historical groups. De-duplicate exact supervised target sequences with validation taking precedence. Build the five earlier schedules and the later development pass. Report incomplete media separately. Long rows are windows with 8,192 preceding positions of overlap, adjusted at image boundaries. Context across distant windows is lost. Image chunks are indivisible, and no target receives loss twice within a row.

With the frozen December inputs, the expected result is 4,521 training rows, 5,860 windows, 140,141,016 input positions and 50,849,115 supervised positions. Match the first-order prediction that the mean supervised-token loss on the fixed 11-window development probe falls from fresh Mini to update 593. The full 133-window development split stays out of training. An increase of more than 15% over fresh Mini pauses the run. This guard catches large regressions and cannot establish visual success.

The schedule packs at most 262,144 positions per Adam update. Each request has at most 131,072 positions across independent examples. Scale all microbatches together so total supervised mass is one. Warm up for 12 updates to 0.00008, then decay to 0.00002. Continue the same optimizer for ten updates at 0.00002, each with three projects. Use the five existing quality-conditioned artist actions with 90% combined mass and two image-to-review examples with 5% each. Judges receive the brief, taste and still. Their targets are the stored pilot reviews, including the visible strengths and weaknesses. The artist receives an overall grade, without the written review. Keep the same final grade for both turns of an iterative session.

Compare matched first actions before and after corrective training, with the grade absent or set to great. Save all tokens and tool names for the six calls per checkpoint. These first-action probes have no render or reward. They use a small internal development set. The stored pilot reviews came from paired inspection.

## Online check

The Linux pilot uses the frozen Loft v2.1 renderer and the mixed RL learner. Evaluate the clean midtrained and corrected policies and the resulting RL policy under the same great-grade request, on four held-out environments with both Generate and Improve and two draws each. Compare valid delivery and matched reward over all attempts. Treat the panel as a diagnostic given the small number of environments. Keep Mini separate from the retained Small policy even on a win.

Plan three online updates of six groups of six samples. Use the existing GDPO advantages, CISPO loss, teacher distillation and historical replay coefficients. Small and Qwen4 are the external judges. The live adapter has no vote. Check that the policy writes files, that advantage and log-probability changes agree, and that the old no-write and gradient gates remain active. Keep failures in the denominator. A missing panel, an early hold or flat prediction loss cannot establish improvement.

The online stage is separately guarded by completion and verification receipts, a spend hold, a fresh instance inventory, a preflight, and the existing bounded worker watchdog. The hold covers up to $8 of estimated usage, $1.25 of time-limited checkpoint storage and $2.50 for the temporary worker. The worker has a 140-minute limit. No GPU is rented during the supervised stages.

## Controlled self-distillation trial

The running cloud baseline remains unchanged. Its receipts are on the Modal volume
`loft-mini-01-receipts`. The original local STOP and RL_HOLD files disable the old Mac
launcher. They do not stop an already running cloud app.

The experiment uses the same 30 reviewed projects, shuffle, Adam moments from update
593, learning rate 0.00002 and ten updates per arm. No arm starts from another arm’s
corrective weights. Each update has three projects. Artist mass is split across the
existing final, draft, correction, rough and revision examples. Critic mass is split
equally between the two reviews of each project.

| Arm | Conditioned artist | Critic | Historical replay | Sampled JS |
| --- | ---: | ---: | ---: | ---: |
| Baseline, already scheduled | 90% | 10% | 0 | 0 |
| Replay control | 80% | 10% | 10% | 0 |
| Hybrid | 60% | 10% | 10% | up to 20% |

Each fork uses one historical window per update from each of v2, Pass 2 VL and Pass 3
code. Thirty distinct training keys are selected with a fixed seed. The replay control
measures the effect of replacing artist supervision with replay. Comparing the hybrid
against that control measures the effect of replacing another 20% of artist supervision
with sampled feedback. These weights specify loss coefficients, not gradient norms.

For each hybrid update, generate one action each for a blank project, an archived
Improve state and a revision after an archived draft. The states are offline. Actions
are fresh draws at temperature 1 under the requested great grade. Every sampled action
counts, including unfinished ones. Keep failed actions out of expert targets.

The same pre-update snapshot supplies ordinary sample log probabilities and rescoring
of those tokens with both reviews, both frames and the verified alternative. The
privileged inputs are scoring-only. Allow 16,384 action tokens plus one scoring slot.
When space is tight first omit old edit text, then retain just the reviews and images.
Record the form and actual limit for every action. The frozen December archive fits
all 30 horizons with 29 full alternatives and one compact edit.

For sampled token probability p and informed probability q, detach the mixture
t = (p + q)/2. The signed cross-entropy coefficient before scaling is
0.5 log((p + t)/(2p)). This is the sampled JS gradient at a fixed prefix. Scale by
32 divided by the number of action tokens. Use full strength after a tool decision
boundary and within tool JSON, and 1/16 elsewhere. Only earlier tokens determine
this mask. Limit absolute coefficient mass per action to 0.20/3. An indifferent
teacher contributes zero. The cap and mask deliberately modify the pure JS estimate.
All microbatches accumulate before one Adam update. Track positive and negative
coefficient mass, action lengths, stop reasons and unclipped gradient norms.

### Running the cloud fork

Use the workspace with the frozen driver and encrypted training archive. No Tinker
training runs locally. From the Loft root run the following for a CPU-only preflight.

```sh
export R="$PWD/out/mini-conditioned-01"
uv run --no-project --python 3.12 --with modal==1.7.1 modal run tools/loft_quality/mini_cloud.py
```

After the baseline completes and passes its guard, the explicit training invocation is

```sh
uv run --no-project --python 3.12 --with modal==1.7.1 modal run --detach tools/loft_quality/mini_cloud.py --execute
```

A single three-hour reservation covers both forks. The driver caps saved optimizer
lifetimes at 240 checkpoint-hours total. Each intermediate state lasts six hours and
the two final states last 48 hours. The app ID is printed at submission. Use
`uvx --python 3.12 --from modal==1.7.1 modal app stop APP_ID --yes` for an immediate stop.
A repeat submission within the same reservation requires a verified failed or
terminated call and uses the last committed state for each arm. Never resubmit
an active call. The baseline volume remains separate from `loft-mini-01-hybrid`.

The latter volume contains step receipts and `comparison.json`. Check historical
NLL and held-out corrective NLL on the frozen probe sets across all four checkpoints.
The three development briefs have matched seeds, plain and great prompts and
first-action tools. These diagnostics cannot establish visual wins.

### Optional matched RL comparison

Use `--export` in place of `--execute` on the cloud driver to pack the comparison,
three baseline receipts and pinned pilot sources in `$R/fork/rl-inputs.tar.gz`.
The archive grants no spending authority. On a prepared Linux worker, unpack at the
creative root alongside the pinned trial panel. Run `python -m loft_quality.mini_online mini --arm baseline`
and `python -m loft_quality.mini_online mini --arm hybrid` in the worker environment
for the two preflights. Each independent execution requires its own
`mini/online-ARM-hold.json` with arm, checkpoint path, prior cumulative upper bound
and reserved USD. Keep these runs disabled unless their combined cost fits the
remaining ledger. The older three-update pilot is unchanged when no arm is specified.

Each arm uses four updates with four groups of six, equally balanced Generate and
Improve. Use GDPO with CISPO, judge distillation, replay and the same external
judges as the pilot. The fixed four environments have two tasks and two draws
per task. Compare valid deliveries, pooled reward including failures, and blind
visual preference on shared deliveries. A shorter response, a lower training loss
or more tool calls alone do not demonstrate an improvement. Keep the original
checkpoint until a larger independent panel confirms transfer.
