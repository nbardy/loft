# Disagreement and selection audit

Run from the Loft root with the local Creative archive and two judge panel manifests described in [judge_panel.md](judge_panel.md). The scripts only read existing run data. Set the destination to a dedicated output directory.

```sh
d=tools/loft-verify
o=out/judge_risk
mkdir -p "$o"
uv run --no-project python "$d/judge_timeline.py" "$o" > "$o/timeline.md"
uv run --no-project --with numpy python "$d/judge_risk.py" "$o" > "$o/risk.md"
```

## Selection versus training

For each pair within a prompt, form the vector of judge score differences. The baseline uses the weighted mean. Shrink scales that margin by its square divided by its square plus 0.25 times weighted variance. Half SD subtracts half the judge spread from the absolute margin and stops at zero. The KL variants tilt the judge mixture toward the opposing result within a fixed KL radius and abstain when the sign can flip. These are sensitivity parameters. Correlated judges and genuinely different tastes can disagree even with no sampling noise.

This borrows the uncertainty penalty and KL ambiguity set from the basketball model's physical_flow/eval_wc_dro_backtest.py and joint_kelly.py. Here the distribution is over judges. No betting probabilities or fitted sports parameters transfer. Reconstruct each candidate's centered score by averaging signed margins against every candidate including itself. This preserves the centered baseline and lets us replay GDPO. The mean-to-SD ratio is an advantage proxy. A rule that helps pick one winner can still reduce useful advantage spread.

The selection audit chooses with the current panel and checks the pick with four other judges and the recorded human extremes. The four other judges were excluded from selection but can share errors. All multi-way votes are crab studies. These results are exploratory. Freeze the rule before testing on new subjects.

## Local Improve head

Download [ViT Tiny](https://huggingface.co/timm/vit_tiny_patch16_224.augreg_in21k_ft_in1k) to the destination. The script checks the weights and archived image hashes.

```sh
curl -fL https://huggingface.co/timm/vit_tiny_patch16_224.augreg_in21k_ft_in1k/resolve/main/model.safetensors -o "$o/model.safetensors"
~/.local/bin/agent-build --light --cpu-cores 1 --mem 1 uv run --no-project --python 3.12 --with timm==1.0.32 --with safetensors python "$d/judge_vit.py" "$o"
uv run --no-project --with numpy python "$d/judge_risk.py" "$o" > "$o/risk.md"
```

The backbone stays frozen. Each candidate feature concatenates its unit embedding, the absolute change from its reference and a scaled elementwise product. A linear ridge head learns a target margin of one on winner-minus-loser features with unit regularization. Leave out each connected reference and render family. Only those held-out predictions enter vit.json. The full-data refit is head.npy. The votes tell which revision won. They do not establish whether either beat the original.

## Online audit

The timeline reconstructs this specific run's 40 matched slots from saved steps 0, 2 and 4. It checks task, axis and environment consistency and stores slot summaries in slots.jsonl. Data from a resumed segment can repeat earlier evaluations. Never count those as independent draws.

Open review.html locally. Rate each attribute independently. Save ratings before closing and join them to the hidden scores with the command below. Leave unobservable attributes unrated. The review pairs come from step 4 only. Each compares the highest rewarded available valid render with a random other valid render. This estimates selection quality on the saved checkpoint. It cannot establish a longitudinal human improvement.

```sh
uv run --no-project python "$d/judge_ratings.py" "$o/key.json" ~/Downloads/step4-votes.json "$o/labels.jsonl"
```

For future checkpoints, keep stable task IDs, original images, per-attempt renders, candidate code hashes, model identities, all raw judge axes and repeated scoring seeds. Retain invalid and dropped attempts. Blindly compare randomly sampled valid attempts on the same task across checkpoints separately from winner selection. Hold out whole prompt families when fitting. Reserve fresh online prompts to detect drift.
