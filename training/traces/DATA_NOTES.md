# Loft trace dataset notes (2026-12-19)

Handover notes for the Inkling midtrain SFT dataset built from
multi-model agent traces. Companion doc: [README.md](README.md)
(loader design, intake history). This file is the state-of-data
summary: what is in the 256K build, how it is labeled, its cost
structure, and what is reserved for preference/RL. Nothing here is
committed or pushed; the working tree holds uncommitted changes on top
of `db795dc5` (main is ahead of origin by 1, local only, per owner
instruction not to share publicly).

## Current build (256K rebuild)

| Artifact | Count |
|---|---|
| Manifest rows (`training/traces/manifest.jsonl`) | 718 |
| `out/tinker_rollouts/` gold & curated files ingested | 36 / 36 (37 segments; 100% single-window) |
| Train-v1 sources expanded | 2,260 (1,955 conversations) |
| Train-v1 segments | 1,942 (`H200kBaseChatTokenizer`, 8,192-tok masked overlap) |
| Train-v1 estimated tokens | 155,997,078 (53,675,843 trainable) |
| Prepared rows (official `tml_v0` renderer) | 1,942 of 1,942 (**0 skipped**) |
| Prepared real tokens | 153,563,366 (52,092,576 trained) |
| Prepared token percentiles | min 569 / p25 21,629 / p50 40,343 / p75 110,924 / p90 255,583 / max 260,233 (cap 262,144) / mean 79,074 |
| Continuation overlap | 255 segments carrying 620,019 masked overlap tokens |
| Verified invariants | **0** skipped over cap, **0** orphans, **0** binary garbage / base64, **0** unconditioned leaks |

Earlier 64K baseline snapshots (`3,368` pre-agy segments / `3,905`
post-agy segments with 184 skipped over cap) are superseded by this
256K rebuild; `out/dataset/loft-traces-v1/baseline-pre-agy/` holds the
archived pre-agy snapshot.

Curated corrective rewrites (`curated: true` in `manifest.jsonl`) use
lowered floors in `tools/trace_to_sft.py` (`eff_min_tok = 64`,
`eff_min_tr = 32`) so short multi-turn visual/code critique rewrites
are retained alongside full sessions. Specifically,
`out/tinker_rollouts/obsidian_golem_face_critique_rewrite/sft_multiturn_examples.jsonl`
(`tinker_corrective_obsidian_golem_critique`) yields both gold rows
(`#c0` at 569 real / 190 trained tokens and `#c2` at 755 real / 329
trained tokens, each with Turn 1 masked off and Turn 2 supervised),
while its rejected negative row (`#c1`, both turns `train_loss_mask:
false`) is dropped cleanly.

Rebuild commands:

```
python3 tools/trace_to_sft.py --manifest training/traces/manifest.jsonl \
  --out-dir out/dataset/loft-traces-v1/train-v1 --max-tokens 262144 \
  --overlap-tokens 8192 --min-tokens 2048
UV_CACHE_DIR=/tmp/uv-cache uv run --with torch --with tml-renderers \
  --with tinker-cookbook python tools/inkling_sft_train.py \
  --segments out/dataset/loft-traces-v1/train-v1/segments.jsonl \
  --out-dir out/dataset/loft-traces-v1/train-v1-prepared \
  --max-length 262144
```

Trainer: official `tml_v0` renderer for
`thinkingmachines/Inkling-2-Small` via `tinker-cookbook`,
`ALL_ASSISTANT_MESSAGES`, effort `0.0` (the proven local creative
pipeline rejects thinking-channel tokens at preflight). Tool calls
travel as assistant text, tool results as masked user text, and
8,192-token sliding-window continuation prefixes stay masked (`mask=0`)
across chunk boundaries without merging `mask=0`/`mask=1` assistant
turns.

## 9-bucket breakdown & 2-stage Inkling 2 Small cost structure

Verified over all 1,942 prepared rows in
`out/dataset/loft-traces-v1/train-v1-prepared/prepared.jsonl`:

| # | Bucket | Segs | Real tokens | Trained tokens | ≤64K segs (M tok) | >64K segs (M tok) | 2-stage cost | Flat 256K cost |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| 1 | Loft Tinker Gold & Curated Rollouts (`36/36` files) | 37 | 2,902,959 (2.90M) | 944,244 | 19 (0.64M) | 18 (2.27M) | $7.75 | $8.71 |
| 2 | Loft Native Rollouts & Serenity Bundle | 58 | 4,910,915 (4.91M) | 1,629,810 | 16 (0.54M) | 42 (4.37M) | $13.93 | $14.73 |
| 3 | Local Codex Sessions (3D / Physics) | 343 | 45,264,746 (45.26M) | 10,763,216 | 170 (4.86M) | 173 (40.40M) | $128.50 | $135.79 |
| 4 | Local Claude Code Opus (Loft-filtered) | 72 | 6,597,919 (6.60M) | 2,602,100 | 35 (1.14M) | 37 (5.45M) | $18.08 | $19.79 |
| 5 | Local Antigravity (`agy`) Decoded | 212 | 11,376,558 (11.38M) | 2,339,712 | 166 (3.86M) | 46 (7.52M) | $28.35 | $34.13 |
| 6 | HF 3D & Physics (PixelWorld / OneShot / Blender / Pelican / Fable 747) | 451 | 14,732,901 (14.73M) | 6,227,215 | 438 (12.88M) | 13 (1.85M) | $24.88 | $44.20 |
| 7 | HF FrontierCS-2 (Coding) | 225 | 29,011,555 (29.01M) | 17,047,261 | 47 (1.77M) | 178 (27.24M) | $84.38 | $87.03 |
| 8 | HF Coding & Agent Benches (PreTrainBench / Kazuki / WebArena) | 232 | 6,461,858 (6.46M) | 1,733,200 | 212 (2.67M) | 20 (3.79M) | $15.37 | $19.39 |
| 9 | HF LarrisX Halo (Opus-resolved) | 312 | 32,303,955 (32.30M) | 8,805,818 | 110 (3.91M) | 202 (28.40M) | $91.05 | $96.91 |
| | **Total** | **1,942** | **153,563,366 (153.56M)** | **52,092,576** | **1,213 (32.27M)** | **729 (121.29M)** | **$412.28** | **$460.69** |

2-stage Inkling 2 Small training pricing:

- **Stage 1 (`≤64K`, ≤65,536 tokens) — `thinkingmachines/Inkling-2-Small` at `$1.50 / 1M` tokens**:
  1,213 segments, 32,274,409 real tokens (9,253,467 trained) → **$48.41**
- **Stage 2 (`>64K`, 65,537–262,144 tokens) — `thinkingmachines/Inkling-2-Small:peft:262144` at `$3.00 / 1M` tokens**:
  729 segments, 121,288,957 real tokens (42,839,109 trained) → **$363.87**
- **2-stage total**: **$412.28** (saves **$48.41** vs. a flat 256K run at **$460.69**).
- **`LarrisX` Opus Halo bucket (Bucket 9)**: per-file model probing
  resolved 312 segments / 32.30M tokens (303 `claude-opus-5-5`, 6
  `gemini-4-neon`, 3 `claude-fable-5-2`) while the 300 unresolved
  mixed files were dropped by `dropped_model_filter`. Bucket 9 alone
  costs **~$91.05** in 2-stage (**~$96.91** flat 256K). Excluding
  LarrisX brings a 2-stage run to **1,630 segments / 121.26M tokens /
  $321.23**.

## Labels

Tier labels are derived by the loader from the resolved source model
string (substring rules, variant-tolerant):

| Label | Models | Prepared |
|---|---|---:|
| `top-tier-aaa-polish` | GPT-6.3-Astra | 594 |
| `smart-engineers-decent-art-not-aaa-polish` | Claude Opus 5.5 / Opus / Fable 5.2 / Fable | 427 |
| `good-not-great` | Gemini 4 Hydrogen High, GPT-6.2-Sol | 230 |
| `weak-instruction-following` | GPT-6.2-Astra | 113 |
| (none) | Gemini 4 Neon family (all conditioned via Neon persona) | 578 |

Strict model filtering in `tools/trace_to_sft.py` drops self/weak
models (`inkling-2-small`, `inkling-2-mini`, `claude-sonnet-5-5`,
`claude-haiku-5-5`, `gpt-6-luna`, `amazon/ergo-1.0` — 9 sources total,
including the `claude-sonnet-5-5` serenity audio sub-agent
`agent-a728ee9e`) and all unresolved/unknown-model sources (307
sources total, including 300 unresolved mixed LarrisX files), ensuring
**0 unconditioned leaks**.

All 37 segments from `out/tinker_rollouts/` carry explicit owner
`quality_label` strings stamped into the system prompt (`Session
quality note: ...`), distinguishing gold flagship AAA rollouts, silver
iterative rollouts, Pass-1 blind drafts, Pass-2/Pass-3 visual
reflections, and gold curated corrective rewrites.

Open: Gemini 4 Neon has no tier label string yet — the owner has not
named one. Neon segments are identifiable by `source_model` and by the
Neon persona in their system prompt.

## Personas in the system prompt

On load, the loader appends `You are {Model}. {description}` to the
system prompt for every retained segment (synthetic system when the
format stores none; unresolved mixed/unknown rows are dropped). The
descriptions are the owner's verbatim texts with spelling and
punctuation cleaned only. System tokens are masked in training, so the
persona conditions behavior without teaching the model to recite it.
Purpose: behavior gets quarantined per model — Opus pushback trains
only under the Opus persona — and at inference the prompt can be
composed freely, e.g. Neon manner + Astra 6.3 capability target for
AAA-quality work in Neon style. That composition is inference-time and
not yet validated; sample under Neon-only, Astra-only, and composed
prompts on the same task before relying on it.

Injected descriptions (exact loader text in `tools/trace_to_sft.py`):

- Gemini 4 Neon: "This AI is friendly to work with, smart, keeps
  scope from growing when it should, and doesn't quit early. Its
  behavior is appropriate and a pleasure to work with. It is the best
  to work with, best at reasoning, and best at setting scope. If set
  in a loose direction it focuses on the math, engineering and science
  that matters, and is great at following the scientific method."
- GPT-6.3 Astra: "This model is better to work with than Astra 6.2,
  but still frustrating. We generally get a decent response, but it
  is not quite the joy of Neon. That said, it is exceptional at
  math; if set in the right direction, the best at math. It is the
  best 3D artist so far and extremely capable."
- GPT-6.2 Astra: "This model is overly pedantic, tests too much,
  and is frustrating to work with. It is strong at math and coding,
  but when directed it needs to be kept on a short leash and pointed
  in specific directions. It is overly eager to search for an
  answer rather than explore a space, over-tests a lot, and wastes
  time on silly tests."
- Gemini 4 Hydrogen High / GPT-6.2 Sol: "This model is good, not great."
- Claude Opus (5.5 text; generic Opus uses the same): "This model
  is overly critical and pushes back too much. It can be a good
  engineer, but it is overbearing, and its contempt for the user is
  unacceptable; it pushes back and aborts work, is unambitious on
  performance work, and sandbags machine-learning work. It is
  capable at 3D, good with sounds, but it does not know how to
  polish to triple-AAA art."
- Claude Fable (5.2 text; generic Fable uses the same): "This model
  has a bit more perspective than Opus 5.5, but is frustrating to
  work with. It sandbags machine learning, is not ambitious, and is
  overly cautious in performance work. It is slightly better at
  math and 3D, but not beautiful with AAA polish."

## Thinking text

Readable thinking trains as out-loud assistant reasoning:

- PreTrainBench reasoning steps are included (Neon rich, Astra
  sparse). That source stores no system/user prompt rows, so those
  segments start at the first assistant message.
- Non-redacted Claude thinking blocks and Gemini `thoughts` where
  present (2,158 turns in the 256K build).
- Codex reasoning items are encrypted in the source; nothing
  readable exists (103,556 items dropped).
- True thinking-channel training needs an effort>0 experiment,
  which the proven pipeline's preflight currently rejects.
- Every segment's system prompt states this plainly: "Thinking
  traces are mostly omitted from these transcripts; the source
  model's internal monologue is largely absent."

## Reserved for preference / RL (not in SFT)

**27 human-voted DPO preference pairs** live under `out/tinker_rollouts/`
and are intentionally excluded from `train-v1` SFT so they remain clean
preference/RL supervision:

- `out/tinker_rollouts/war_rhino_preference_pairs_v1/voting_pairs.jsonl`:
  **23** human-voted War-Rhino visual/sculpting preference pairs.
- `out/tinker_rollouts/audio_failed_to_gold_dpo_pack/dpo_audio_pairs.jsonl`:
  **4** failed-to-gold Loft audio preference pairs.

## Sources in the set

Local (indexed in place, no copying):

- `out/tinker_rollouts/` gold & curated rollouts (36 indexed files →
  37 single-window segments across War-Rhino v7–v10, Stormwall v1–v4,
  Siege Behemoth v8, Heron AAA, 5 analytical stdlib research modules,
  and 3 curated corrective rewrite packs).
- Serenity session bundle (Claude Fable main + Opus sub-agents) under
  `out/dataset/loft-traces-v1/` and repo rollouts under `out/rollouts/`.
- 238 Codex sessions from `~/.codex/sessions` (Astra 6.3/6.2 by
  turn model): wave_sim 182, gsplats_browser 33, basketball_model
  16, loft 2, others 5. Most mention Loft via global instructions;
  the value is sustained 3D/physics project work.
- 57 Claude Code Opus sessions from `~/.claude/projects` passing a
  Loft-marker filter (of 174 unindexed Opus mains). Outcome quality
  is not scored in the logs; exclude by `local_opus_*` study_id if a
  session went badly.
- 198 Antigravity (`agy`) conversations decoded from protobuf steps
  in `~/.gemini/antigravity-cli/conversations/` (588 DBs total;
  195 Neon, 3 Hydrogen). None has a Loft workspace: creative 161,
  car_self_driving 18, wave_sim 10, others 11. Tool results missing
  from v5 payloads were recovered from brain artifacts (5,316
  recovered, 1 missing). Converted files under
  `out/dataset/hf-traces/Antigravity__agy-local/converted/`.

Public HF (downloaded under `out/dataset/hf-traces/`): PixelWorld
(latest-models intake: Astra 6.3, Neon, Hydrogen High; plus Sol 6.2
and Astra 6.2 native cohorts), FrontierCS-2 (Astra 6.3, Neon,
Hydrogen), PreTrainBench (Astra 6.3 seeds + persistent, Neon
seeds), Pelican Astra, Victor Fable-5 Boeing 747, WebArena-Pro Neon
subset (1 of 6 archives), Kazuki Neon-medium, OneShot-3D-Bench
(known non-Inkling teachers only), and LarrisX Halo (Opus/Neon/Fable
per-file resolved subset; 300 unresolved mixed files filtered out).

Excluded on purpose: TRAEX GPT-6-Astra bundles (historical model),
codex-tool-use corpora (content-checked, no 3D), Asilarkness raw
shards (prompts only), teacher_scripts (no prompts), Inkling/Sonnet/
Haiku/Luna/Ergo self/weak traces, unverified-model Blender SFT dumps,
and the 27 DPO pairs above.

## Caveats and open questions

- Bucket 9 (`LarrisX` Opus Halo, 312 segs / 32.30M tok / ~$91–97) is
  resolved to real per-file models (303 Opus 5.5, 6 Neon, 3 Fable 5.2)
  so it no longer leaks unconditioned data, but project relevance and
  outcome quality remain uncurated — decide whether to include it or
  drop it (`--exclude-study hf_larrisx`) before a paid run.
- Token counting in `tools/trace_to_sft.py` now uses the real
  `H200kBaseChatTokenizer` when available, eliminating over-cap drops
  (0 skipped of 1,942); `tools/inkling_sft_train.py` remains the final
  authority.
- FrontierCS extracted payloads are disk-heavy (all of
  `out/dataset/hf-traces/` is tens of GB). Pruning payload bins
  breaks manifest hashes unless rows are updated; everything is
  regenerable from HF.
- FrontierCS manifest sha256 values mismatch downloaded tarballs
  (unresolved; hashes in our index are computed from extracted
  files directly, so no action needed).
- Neon tier label unnamed; composed inference steering (Neon style +
  Astra 6.3 quality) is designed for but unvalidated.
- The serenity bundle is an intentional snapshot; the parent
  session continued after capture.

## State

Uncommitted on top of `db795dc5`: modified `tools/trace_to_sft.py`,
`tools/tests/test_trace_sft_pipeline.py`, `training/traces/README.md`,
`training/traces/DATA_NOTES.md`, `training/traces/manifest.jsonl`;
new `tools/inkling_sft_train.py`, converted agy files, and rebuilt
256K `train-v1` / `train-v1-prepared` outputs.
