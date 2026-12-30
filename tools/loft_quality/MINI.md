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
