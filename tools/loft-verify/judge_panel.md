# Visual judge benchmark

Run from the Loft root. These commands replay cached scores locally without credentials or training. Choose a fresh output directory each time.

```sh
d=tools/loft-verify
uv run --no-project --with numpy python "$d/judge_panel.py" "$d/judge_panel.json" out/judges/broad --export fitted
uv run --no-project --with numpy python "$d/judge_panel.py" "$d/judge_panel_seven.json" out/judges/seven --export current
```

Open `index.html`. The first panel in the manifest is the baseline and the prior for fitting. Every named judge runs alone, alongside the requested blends and an equal mix. Weights are relative and positive. Only groups complete for **every selected judge** count. Compare rows within a run. Keep a broad baseline manifest separate from experiments on partially scored data.

## New models and examples

Add a judge to `paths` with a list of cache directories, one per independent repeat. Paths resolve from the working directory. Each directory holds one JSON file per image job named `KEY.row`. Use stable job keys that identify the render, reference, prompt and rubric. Each cache must represent one model, renderer and effort. Set parse_ok to false for rejected calls. The optional usd field records historical cost.

```json
{"key":"k1","model":"provider/model","renderer":"renderer_name","effort":0,"parse_ok":true,"axes":{"gist":0.8,"mood":0.4}}
```

Replace `historical` in `panels_file` with a path to a JSON array to use new votes. The historical shortcut reads the original Creative Git archive and the local sol-judge-topoff artifact. Example input follows.

```json
[{"context":{"kind":"Generate","prompt":"a paper kite","taste":"POPULAR"},"scores":{"low":[["k1"],["k2"]]},"preferred":[[1,0]]}]
```

Each side contains one or more frame job keys. Each preferred edge gives zero-based winner and loser indices. Supply optional `candidates` as parallel arrays of frame objects with `file_sha256` to group reused images across prompts. Keep task, taste, preprocessing and rubric consistent across judges. Use the same base prompt for variations that must stay together. Repeat SD is the square root of mean within-job sample variance across accepted repeats. It needs genuinely independent draws.

## Interpretation

- `report.json` includes unavailable keys for backfill, failed calls, weight fits, score spread, raw preference gaps, split votes, per-task and per-taste metrics. Axis agreement compares each axis to the overall vote. Axis-specific human labels would be needed to assess that axis directly.
- Ties get half credit. Best and worst share credit across tied predictions when the votes imply a unique extreme. Prompt mean gives each normalized prompt equal weight. RL ratio divides the mean human-oriented advantage gap by its sample SD on multi-way groups assuming all candidates valid and using `floor` (default 0.018). It cannot measure actual gradient variance.
- Fitting holds out connected components of normalized prompts, image keys and available candidate hashes in up to five folds. Below three components fitting and intervals are skipped. Each component gets equal training mass. Minimize pairwise logistic loss on 20 times the weighted score gap, plus half of `penalty` (default 0.25) times squared distance from baseline, subject to nonnegative weights summing to one. Bootstrap intervals condition on predictions and do not adjust for trying many panels.
- `--export` writes `candidate.json` in Creative judge_ensemble format and `merged.jsonl` with keys, weighted per-axis scores and their mean. Repeats and frames are averaged before merging. The fitted export uses all eligible data. Its in-sample scores must stay separate from held-out performance. Verify renderer and image support before deployment, especially for models evaluated through custom image adapters. No live configuration is changed.
