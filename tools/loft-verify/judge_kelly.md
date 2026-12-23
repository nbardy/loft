# Human preference head and judge portfolios

Run from the Loft root. The two experiments below share no training labels from LLMs. The DINO head uses only the owner's strict Improve votes. The portfolio experiment uses cached LLM scores as inputs and human preferences as targets.

## DINOv2-S/14

Use the [facebook/dinov2-small checkpoint](https://huggingface.co/facebook/dinov2-small). The MLX implementation checks its SHA-256 and loads frozen weights. It uses 224 px center crops, bicubic position interpolation and a unit-normalized 384-dimensional CLS vector. Run the training stage only when local training is enabled under the shared scheduler policy.

```sh
d=tools/loft-verify
o=out/judge_risk/dino
mkdir -p "$o"
curl -fL https://huggingface.co/facebook/dinov2-small/resolve/main/model.safetensors -o "$o/model.safetensors"
~/.local/bin/agent-build --gpu-burst --gpu-util 15 --cpu-cores 1 --mem 1 uv run --no-project --python 3.12 --with mlx==0.33.0 --with pillow --with numpy python "$d/judge_dino.py" extract "$o"
~/.local/bin/agent-build --training --gpu-burst --gpu-util 10 --cpu-cores 1 --mem 1 uv run --no-project --python 3.12 --with mlx==0.33.0 --with pillow --with numpy python "$d/judge_dino.py" train "$o"
```

Each training row is winner minus loser. Minimize summed logistic loss plus half the squared norm of the linear weights. A shared bias cancels. Reference images determine the splits, not the input. Each connected reference or candidate family stays together. Predictions in dino.json are held out. The single 1×384 weight in head.safetensors uses all votes. A score is the dot product with the normalized embedding, with no absolute quality interpretation. The data contain one subject and cannot measure generalization beyond it.

## Judge portfolio

```sh
uv run --no-project --with numpy python "$d/judge_kelly.py" "$o" > "$o/kelly.md"
```

For each model and axis, estimate a typical pair gap from training components with equal mass per component. Pool 25% of its second moment across models on that axis and add 0.018² for stability. The bounded return is 0.8 tanh(gap / scale). Choose a nonnegative unit-sum allocation maximizing average log(1 + portfolio return) minus 0.15 times KL to the prior. The prior mixes 80% of the current weights with 20% uniform weight and divides model mass equally among axes. Shared errors directly interact inside the logarithm. The fitted weights describe usefulness for predicting overall preference. The votes do not separately identify axis quality or repeat noise.

A candidate's score averages its signed portfolio margins against the whole group including itself. The KL variant stresses whole judges with a 0.02 KL budget. The winner penalty subtracts a leave-one-judge-out sensitivity multiplied by an estimate of the expected maximum of independent standard normals. This is a heuristic stress test, not a statistical guarantee. See judge_risk.md for the earlier judge-level analysis.

Five folds hold out entire prompt and shared-image components. The seven-model analysis explicitly holds out original references within the same crab prompt. The baseline and alternatives share a complete-case intersection within each experiment. Temperature for Brier scores and margin scaling for GDPO use training folds. Agreement intervals resample prompt components. RL sensitivity intervals resample four-way sets within the same subject with fits held fixed. They do not measure generalization to other prompts.

To replay new groups, pass the JSON report and a list of candidate dictionaries to judge_kelly.score_group. Each dictionary maps model setting names to normalized axis scores. Use the exact roster and rubric in the report. It returns centered scores for the three rules. Keep these offline until fresh groups and a live shadow run confirm them. The stored refits are trained on all votes and must be evaluated on new data.

## Pair probabilities

The DINOv2 head outputs P(A preferred to B) = sigmoid(w · (CLS(A) − CLS(B))). The two probabilities sum to one. Identical inputs give 0.5. The held-out p_winner field always puts the recorded winner first. Brier and log loss use these held-out probabilities. The model has no separately trained calibration stage. Use the following command with two local renders after fitting.

```sh
~/.local/bin/agent-build --gpu-burst --gpu-util 15 --cpu-cores 1 --mem 1 uv run --no-project --python 3.12 --with mlx==0.33.0 --with pillow --with numpy python "$d/judge_dino.py" compare "$o" first.webp second.webp
```

## Replacements for the two Inkling judges

The challengers subdirectory contains the full DeepSeek and GLM caches under arms/deepseek_v41_flash_nothink and arms/glm53_flash_low. The script also uses the three cache directories from judge_panel.json. It requires completed cache rows for every image and drops a group from every method if any judge failed to parse it.

```sh
uv run --no-project --with numpy python "$d/judge_challengers.py" "$o/challengers" > "$o/challengers/comparison.md"
```

Replacements inherit the removed judge's weight. Two-judge, all-external and five-judge panels start with equal weights. The same reference RMS from training examples fixes the units for every variant before the noise floor. A panel without Inkling has no Inkling votes at inference. Refit parameters in comparison.json use all eligible data. score_group accepts the panel object selected from panels by name. Signal is a proxy from cached comparisons, with no learning curves or optimizer updates. Separate four-way selection from two-way non-crab checks. Picking a winner after this many comparisons needs independent validation.
