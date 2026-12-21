# Loft trace dataset (pretrain / midtrain SFT for Inkling)

Multi-model agent traces for Loft, collected so the Inkling fine-tune starts
from real Loft work instead of raw chat. This directory is the tracked index.
The raw bytes live under `out/dataset/loft-traces-v1/` (git-ignored, like
`out/rollouts/`), and each index row points at the transcript, its sha256,
and the native session file it came from.

## Layout

- `manifest.jsonl` — one row per trace (`loft.trace.index.v1`): kind
  (`rollout` or `session-bundle`), source store, backend, model, spec/run/
  study ids, transcript path + bytes + sha256, native session file, and the
  `verdict` / `train_include` pair from `training_condition.json` when the
  rollout was scored.
- `out/dataset/loft-traces-v1/serenity-19c9901f-…/` — the copied Claude
  Code session that produced the night-sky research page (see below).
  Rollout transcripts already live in `out/rollouts/<spec>/<run>/<study>/`
  next to their `prompt.md`, `trace_metadata.json` and `NOTES.md`, so they
  are indexed here, not copied again.

## First bundle: serenity night-sky research

- Native log: `~/.claude/projects/-Users-nicholasbardy-git-loft-out-serenity-cinema/19c9901f-e843-4ba8-8ad1-ac109bf38aae.jsonl`
  (main session on `claude-fable-5-2`, cwd `out/serenity-cinema`).
- Opening prompt (`prompt-opening.md` in the bundle): improve the end-sky
  star patterns, firefly timing, embers, jet flare and planet detail
  using four study sub-agents. That spawned the firefly, jet, sky and
  planet study lanes, then round-two and round-three rebuild lanes.
- Research brief (`research-brief.md`): the `opus` sub-agent brief that
  quotes the owner asking for SOTA papers on night-sky shaders because
  the current sky is "pretty basic", and asking for two reusable stdlib
  modules (night sky, orbital clouds).
- Research output: `research/index.html` (copied from
  `out/serenity-studies/research/`), the full note
  `NIGHT_SKY_AND_ORBITAL_CLOUDS.md` (from branch `serenity-study-research`),
  12 reference images with `SOURCES.md`, and `research-report.md` with the
  sub-agent's final report and the main session's summary to the owner.
- `raw/main.jsonl` plus all 14 `raw/subagents/*.jsonl` logs are copied
  verbatim with sha256 entries in the bundle `manifest.json`.
  `conversation.md` is a readable export (tool results truncated; the raw
  log is the source of truth).
- No follow-up rebuild sub-agent exists in the Claude logs after the
  research landed (the session ends with the baseline-merge lane still
  running). The earlier study lanes in the same session are the rebuild
  attempts that came before the research; a post-research rebuild on the
  two new modules is the natural next trace to add here.

## Disk inventory (2026-12-18)

Native agent stores on this machine, counted by `.jsonl` files:

| Store | Path | Files | Bytes |
|---|---|---|---|
| Claude Code | `~/.claude/projects/` | 1,071 | 2.32 GB |
| Codex (Astra, Sol) | `~/.codex/sessions/` | 466 | 5.36 GB |
| Muse | `~/.local/share/muse/sessions/` | 2,284 | 1.42 GB |
| Gemini (Neon) | `~/.gemini/` | 6,750 | 0.89 GB |

Only Loft rollout traces are indexed so far: 51 traces in `out/rollouts/`
(Astra 16, Neon 11, Opus 12, Sol 10, Fable 2) plus the serenity bundle.
Twelve rows are flagged `transcript_missing`: the 11 Neon emerge/face
swarm studies saved only `trace_metadata.json` + `NOTES.md` (no
`transcript.jsonl`, and no live Gemini native log found on 2026-12-18),
plus one Neon challenger whose recorded Gemini path no longer exists.
Those rows are metadata-only until a transcript source is found; the
other 40 rollout transcripts are present with sha256 in the index.
The large native Codex/Muse/Gemini stores hold many non-Loft projects;
filter by `trace_metadata.json` `native_session_file` or by cwd before
adding more rows.

## What is actually inside the raw files

Claude native logs are not mostly assistant text. Measured on the serenity
main log (51.1 MB, 4,961 rows): user rows are 66% of bytes, and inside them
`Read` image results are 75 base64 renders totalling 28.3 MB (55% of the
file). Bash and other text tool results total only ~0.8 MB. The
`api-request-blob` rows are another 25%: verbatim re-sends of the whole
conversation state to the API, images included, so the same bytes appear
twice. Assistant text is 3.4%. The rest is small bookkeeping rows
(data-flow, queue, mode). Codex native logs have the same shape:
`custom_tool_call_output` rows carrying base64 images were 13.1 MB of a
14.6 MB Astra session. Training on raw logs would mostly train on
render pixels and duplicated state, not on decisions. File-read text is
not the problem; image reads are.

System prompts by format: Codex native stores one in `session_meta`
(`base_instructions`, 18,141 chars ≈ 4.5k tokens on the Astra sessions).
Claude native stores no system prompt at all. What it stores is
system-role `attachment` rows the harness injects each turn. For the
serenity main session those dedupe to 113,774 chars ≈ 28.4k estimated
tokens — but that is harness catalog, not a prompt: skill_listing
59,178 chars (the installed-skills catalog, two snapshots), queued
task notifications 12,135, invoked skill bodies 9,522, deferred-tool
catalog 9,518, LSP diagnostics 8,442, MCP instructions 6,657, agent
listing 5,832, environment 1,600, and small remainders. Amount varies
per chat (research sub-agent 48,731 chars; a Nov loft main session
146,101 chars over 100 unique texts; stream-json rollout transcripts
store none). The loader therefore keeps only the stable attachment
types (environment, model, invoked_skills, auto_mode, date) as the
Claude system prefix: 11,887 chars ≈ 3k tokens for serenity main.

## Loaders and chopping

Two loaders exist. `tools/pack_tinker_rollouts.py` (pre-existing) packs
Codex `aaa_sculpt_loop` runs into per-step SFT records with 4,000-char
tool-output truncation; it only understands that loop's layout.
`tools/trace_to_sft.py` (new) is the generic one: it parses Claude
native, Codex native, and Codex exec transcripts, drops browse/state
duplicate rows and reasoning payloads, truncates tool text to
3,000 + 1,000 chars, replaces images with placeholders, recovers the
system prompt where the format stores it, and cuts the turn stream into
segments at turn boundaries.

The cap is **262,144** tokens (upgraded from the earlier 65,536 cap to
match `thinkingmachines/Inkling-2-Small:peft:262144` long-context
training), counted with the real `H200kBaseChatTokenizer` when
available (falling back to `chars/2.5 + 48/turn` without the renderer
stack). Continuation segments carry an **8,192-token masked (`mask=0`)
sliding-window overlap** alongside the system prompt and active user
turn, without ever starting on an orphan tool turn or merging a
`mask=0` overlap assistant turn into a `mask=1` trainable assistant
turn. All 36 indexed `out/tinker_rollouts/` files fit in a single
contiguous 256K window (37 segments total, including both gold rows of
`obsidian_golem_face_critique_rewrite/sft_multiturn_examples.jsonl`).
Legacy 64K segment files under `out/dataset/loft-traces-v1/sft-segments/`
are superseded by the 256K `train-v1` build below.

Not segmented yet: the persistent gpt-6.3-astra Codex TUI session of
2026-12-12 (`01a2695f`, 2.35 GB in `~/.codex/sessions/`). Its cumulative
`total_token_usage` reads 1.15e9 input tokens because cached history is
re-counted every turn; unique content is far less, but it mixes many
tasks in one session, so segment it per task after splitting at user
turns, not as one stream.

## Token total so far

All 40 present rollout transcripts plus the full serenity session (main
and all 14 sub-agents) are segmented. Segment token estimates now use
chars/2.5 + 48/turn overhead, calibrated against the real Inkling
renderer (chars/4 undercounted ~45% on code-heavy text; chars/3 still
overran the 64K cap on many-turn segments). Authoritative token counts
are the real rendered counts in the prepared set below, not estimates. Two early duplicate
segment files at the top of `sft-segments/` (research agent, heist) are
superseded by the copies under `serenity-subagents/` and `rollouts/`.
Excluded: the 12 transcript-missing Neon rows, the persistent 2.35 GB
Astra TUI session, the `out/tinker_rollouts/` packs, and the unindexed
native stores. Tool outputs are kept as truncated text (3,000 head +
1,000 tail chars per block); images become `[image: <source path>]`
placeholders when the preceding tool call named a path (389 in the
canonical set, zero base64 remaining).

Renders: the base64 in raw logs comes from the harness image tools
(Claude `Read`, Codex exec image outputs), not from Loft code. WebP
stills on disk live in the topic folders (`out/` holds 974 webp and
11,740 png; `out/serenity-studies/` alone has 557 webp), but rollout
archive `renders/` folders are empty — rollout images were written to
`/tmp` and worktree paths named inside the traces, most now gone. The
bytes survive inside the logs: 185 renders were decoded back to files
under `out/dataset/loft-traces-v1/renders-recovered/` (serenity main
42, research 5, heist 19, four Astra natives 119), each with an
`index.jsonl` giving bytes, sha256, media type, and the source path
from the trace (41 of the serenity main paths still exist on disk; the
Astra/heist recovered files are the only copies). Segments reference
renders by path only; pixel training would need a multimodal stage
joining placeholders to these files.

## Train-ready file (train-v1, 256K rebuild)

`python3 tools/trace_to_sft.py --manifest training/traces/manifest.jsonl --out-dir out/dataset/loft-traces-v1/train-v1 --max-tokens 262144 --overlap-tokens 8192 --min-tokens 2048`
builds the training file in one pass from all **718** manifest rows:
it prefers each rollout's native session file over its transcript,
ingests all **36/36** `out/tinker_rollouts/` gold & curated entries
(37 single-window segments; curated rows use a lowered `eff_min_tok=64`
/ `eff_min_tr=32` floor so short multi-turn corrective rewrites are
retained while all-masked rejected negatives drop cleanly), strips
harness noise / buddy-context / binary garbage on load, replaces
images with path placeholders, probes mixed-bucket files for their
true model while filtering out self/weak models and unresolved
unknown-model sources, dedupes segments, carries 8,192-token masked
overlap across continuations, and writes per-turn masks (trainable
assistant turns `mask=1`, system/user/tool/overlap/draft turns
`mask=0`).

Result (`out/dataset/loft-traces-v1/train-v1/report.json`):
**1,942** segments from **2,260** expanded sources (**1,955**
conversations), **155,997,078** estimated tokens (**53,675,843**
trainable) using `H200kBaseChatTokenizer`. Verified independently:
all segments ≤ 262,144 tokens (**0** over cap), **0** orphans,
**0** binary garbage / base64, and **0** unconditioned leaks (307
unknown-model and 9 self/weak-model sources filtered out, including
the `claude-sonnet-5-5` serenity audio sub-agent `agent-a728ee9e`).

## Inkling preparation (official renderer)

`tools/inkling_sft_train.py` renders `train-v1` segments through the
same official path as `~/git/creative/scripts/tinker_data.py`:
`tinker_cookbook` recommended renderer for
`thinkingmachines/Inkling-2-Small` (`tml_v0`),
`build_supervised_examples(..., ALL_ASSISTANT_MESSAGES, effort=0.0)`,
zeroing any leading masked overlap or masked draft assistant turns so
`train_loss_mask: false` turns never receive loss. Effort `0.0`
matches the proven local pipeline, whose preflight rejects
thinking-channel tokens in training rows. Tool calls travel as
assistant text and tool results as masked user text, matching that
pipeline's literal role/content contract. Run it with:

```
UV_CACHE_DIR=/tmp/uv-cache uv run --with torch --with tml-renderers \
  --with tinker-cookbook python tools/inkling_sft_train.py \
  --segments out/dataset/loft-traces-v1/train-v1/segments.jsonl \
  --out-dir out/dataset/loft-traces-v1/train-v1-prepared \
  --max-length 262144
```

Prepared result (`train-v1-prepared/prepared.jsonl`, token ids + mask
per record): **1,942 of 1,942** segments rendered (**0 skipped over
cap**, **0 skipped no assistant**, **0 render errors**),
**153,563,366** real tokens of which **52,092,576** trained; max
**260,233** / 262,144 (p50 40,343, p90 255,583, mean 79,074); **255**
continuation segments carrying **620,019** masked overlap tokens.

### 9-bucket breakdown & 2-stage Inkling 2 Small cost

| Bucket | Segs | Real tokens | Trained | 2-stage cost |
|---|---:|---:|---:|---:|
| 1. Loft Tinker Gold & Curated (`36/36` files) | 37 | 2.90M | 0.94M | $7.75 |
| 2. Loft Native Rollouts & Serenity Bundle | 58 | 4.91M | 1.63M | $13.93 |
| 3. Local Codex Sessions (3D / Physics) | 343 | 45.26M | 10.76M | $128.50 |
| 4. Local Claude Code Opus (Loft-filtered) | 72 | 6.60M | 2.60M | $18.08 |
| 5. Local Antigravity (`agy`) Decoded | 212 | 11.38M | 2.34M | $28.35 |
| 6. HF 3D & Physics (PixelWorld / OneShot / Blender / Pelican / Fable 747) | 451 | 14.73M | 6.23M | $24.88 |
| 7. HF FrontierCS-2 (Coding) | 225 | 29.01M | 17.05M | $84.38 |
| 8. HF Coding & Agent Benches (PreTrainBench / Kazuki / WebArena) | 232 | 6.46M | 1.73M | $15.37 |
| 9. HF LarrisX Halo (Opus-resolved: 303 Opus, 6 Neon, 3 Fable) | 312 | 32.30M | 8.81M | $91.05 |
| **Total** | **1,942** | **153.56M** | **52.09M** | **$412.28** |

2-stage Inkling 2 Small cost structure:
- **Stage 1 (`≤64K`)** via `thinkingmachines/Inkling-2-Small` at `$1.50/1M`: 1,213 segs / 32.27M tokens → **$48.41**
- **Stage 2 (`>64K`)** via `thinkingmachines/Inkling-2-Small:peft:262144` at `$3.00/1M`: 729 segs / 121.29M tokens → **$363.87**
- **Total**: **$412.28** (saves **$48.41** vs. flat 256K **$460.69**). Dropping Bucket 9 (`LarrisX` Opus Halo: 312 segs / 32.30M tok / ~$91–97) cuts a 2-stage run to **1,630 segs / 121.26M tok / $321.23**.

**Reserved for preference / RL (not in SFT):** **27 human-voted DPO
pairs** live in `out/tinker_rollouts/war_rhino_preference_pairs_v1/voting_pairs.jsonl`
(23 War-Rhino pairs) and
`out/tinker_rollouts/audio_failed_to_gold_dpo_pack/dpo_audio_pairs.jsonl`
(4 failed-to-gold Loft audio pairs).

Model-tier labels derived by the loader from the resolved source model
string (variant-tolerant):
`top-tier-aaa-polish` on GPT-6.3-Astra segments (594 prepared),
`smart-engineers-decent-art-not-aaa-polish` on Fable/Opus segments
(427 prepared), `good-not-great` on Gemini 4 Hydrogen High and
GPT-6.2-Sol segments (230 prepared), `weak-instruction-following` on
GPT-6.2-Astra segments (113 prepared). Gemini 4 Neon segments (578
prepared) carry no tier label yet but carry the Neon persona below.
System prompts are preserved where the format stores them (Codex
`base_instructions`, Claude stable attachments, pi system messages)
and synthesized where it does not (ATIF and Gemini CLI exports carry
none). On load the loader appends the source model's name and
owner-written behavioral description to the system prompt for every
retained segment (Gemini 4 Neon, GPT-6.3-Astra, GPT-6.2-Astra, Gemini
4 Hydrogen High, GPT-6.2-Sol, Claude Opus, and Claude Fable);
unresolved mixed/unknown rows are dropped so there are zero
unconditioned leaks. System tokens are masked, so this conditions
behavior without training the model to recite the description.
Readable thinking text trains as out-loud assistant reasoning:
PreTrainBench reasoning steps (Neon rich, Astra sparse), non-redacted
Claude thinking blocks, and Gemini `thoughts` where present (2,158
turns in this build). Codex reasoning items are encrypted in the
source and yield nothing (103,556 dropped); true thinking-channel
training still needs an effort>0 experiment, which the proven
pipeline's preflight currently rejects.
Inference steering: because every segment's system prompt carries its
source model's persona, manner and capability are separately
conditioned during training. Opus trajectories (including their
pushback) train only under the Opus persona text, so conditioning
quarantines the behavior instead of contaminating the default. At
inference, compose the prompt you want: the Neon manner (friendly,
scoped, persistent, scientific method) with the Astra 6.3 capability
target (exceptional at math, best 3D artist so far, extremely
capable) aims at AAA-quality work in Neon style, without Opus
pushback or Astra frustration. The composition is an inference-time
choice the labeling enables; validate it by sampling the fine-tuned
model under Neon-only, Astra-only, and composed prompts on the same
task before relying on it.
Submission of a paid run stays with the creative pipeline's
ledgered trainer; this tool is the formatting and validation stage.

## Public HF traces intake

Trace Commons (`trace-commons/agent-traces`, 30 Claude Code rows,
70 MB Parquet) contains zero three.js/GLSL/WGSL/Babylon traces under
the obvious patterns (1 wgpu mention, 2 shader mentions); its schema
(`harness, session_id, prompt, messages, tools, metadata, sent_at,
num_tool_calls, trace, file_path`) is the normalized shape our loader
emits. Downloaded and segmented 2026-12-19 (all under
`out/dataset/hf-traces/`, indexed as `external-trace` rows; the loader
gained ATIF, Gemini CLI, pi, generic-messages, and chat-export formats
for these):

- `techfren/pelican-astra-trace`: gpt-6.3-astra Blender session,
  1 segment, prepared at 61,871 real tokens.
- `WebArena-Pro/traces_gemini_cli_gemini-4-neon_high`: SUBSET only,
  archive `selected-03` (50 of 300 tasks, ATIF steps); full set is
  6 archives / 7.3 GB upstream. 58 segments.
- `Kazuki1450/pb-traj-gemini_4_neon_medium`: 165 program-bench
  `traj.json` traces via agy. 165 segments.
- `andrewting/halo-workspace-auditor-trajectories`: one long Gemini
  chat export. 5 segments.
- `naazimsnh02/blender-bpy-trajectories` +
  `ShubhamRasal/halo-blender-bpy-trajectories`: Claude Code Blender
  sessions. 30 segments combined.
- `LarrisX/halo-nemotron-trajectories`: 298 donated Claude Code logs
  plus pi Gemini natives. This dominates the corpus (763 of 1,153
  segments; 8.46M of 11.65M trained tokens) and quality/relevance is
  unverified — halo competition sessions across mixed projects, not
  curated Loft work. Consider filtering it by project before a run.

PixelWorld (`HuggingFriends/PixelWorld`) yielded the 3D volume:
agents write Python that emits RGB video frames directly (software
physics renderers) across Physics-IQ, RBench, PhyGenBench, and PCVE
suites at 720p/24fps. Main roster: GPT-6.2-Sol, GPT-6.1-Sol, GPT-5.6
Sol/Terra/Luna, DeepSeek-V4.1-Flash, Seed-2.1-Pro, and Gemini 4
Hydrogen High; GPT-6.2-Astra runs as a separate native cohort and
GPT-6-Astra TRAEX results are historical. Latest-models filter
(2026-12-19): PixelWorld training intake keeps GPT-6.3-Astra,
Gemini 4 Neon, and Gemini 4 Hydrogen High only. Downloaded:
GPT-6.3-Astra Physics-IQ cohort (186 attempts; 193 prepared with our
prior 6.3 work, 2.52M trained tokens), TRAEX GPT-6-Astra bundles
across PCVE/Physics-IQ/PhyGenBench/RoboJudge (226 attempts extracted;
EXCLUDED from training via `train_include=false` — historical Codex
0.169 route, files retained on disk), Neon-high live cohorts
(10 attempts, 10 prepared — Neon 3D volume upstream is still
smoke-scale), Gemini 4 Hydrogen High cohorts (316 tarballs, 219
rollouts, 130 distinct; 92 prepared, 1.27M trained tokens), townbox
ergo Blender-747 pi trace, and ShubhamRasal halo-blender SFT pairs
(56 segments, teacher model unverified in-file). OneShot-3D-Bench
traces (`cfahlgren1/oneshot-3d-bench-traces`): latest-lineage files
only — GPT-6.3-Astra, GPT-6.2-Astra, GPT-6.2-Sol, and native
Inkling-2-Small/Mini pi sessions building a Boeing 747 and a steam
locomotive in Blender (10 files, 15 prepared segments). Codex
tool-use trajectory corpora were content-checked and excluded: one
passing three.js mention in 403 lines, no Blender/WGSL.

FrontierCS-2 runs (`FrontierCS2/FrontierCS-2-runs`, not 3D but
latest-model coding traces): replay bundles reconstructed by the
loader's FrontierCS parser (latest request + streamed final response;
Responses route for Astra63, hashed chat route for Neon pi/agy,
gateway-traffic route for Hydrogen). 192 tasks across GPT-6.3-Astra,
Gemini 4 Neon (pi and Antigravity), and Gemini 4 Hydrogen. Also
PixelWorld GPT-6.2-Sol cohorts (441 attempts across Claude Code,
OpenCode, and RBench routes) and GPT-6.2-Astra native Codex cohorts
(73 attempts, distinct from the excluded TRAEX bundles).

PreTrainBench traces (`PreTrainBench/traces`, 24-hour pretraining
benchmark runs, not 3D): GPT-6.3-Astra seeds 1-3 and persistent
(2,040 steps) plus Gemini 4 Neon seeds 1-3, converted from the
dataset's steps parquet (messages to assistant turns, command/edit/
tool/web/read steps to tool-call and tool-result turns, reasoning
steps dropped). The source stores no system or user prompt rows, so
converted segments begin at the first assistant message. Scores
34.0-38.7; see the manifest notes per run.

Local disk harvest (2026-12-19): 238 Codex sessions from
`~/.codex/sessions` whose turn model is GPT-6.3-Astra (215 files) or
GPT-6.2-Astra (22 files; sets overlap), indexed in place by absolute
path. By working directory: wave_sim 182, gsplats_browser 33,
basketball_model 16, loft 2, git root 2, car_self_driving 2,
meta_project 1. Most mention Loft only via global agent instructions;
the value is Astra doing sustained 3D/physics project work. Also
indexed two previously missed repo rollouts (16 transcript rows):
`obsidian_golem_grounded_v3` (GPT-6.2-Astra) and
`reefback_lineup_faithful_port` (Claude Opus 5.5 fan-out). Also indexed
57 previously unindexed local Claude Code Opus sessions (of 174 on
disk) passing the same Loft-marker filter, trained under the Opus
persona; outcome quality is not scored in the logs, so exclusion is
by `local_opus_*` study_id if a session went badly.

Antigravity (agy) conversations decoded 2026-12-19: all 588 SQLite
databases under `~/.gemini/antigravity-cli/conversations/` carry
protobuf step payloads (14=user input, 15=model output, 132=tool
result, 101=subagent prompt; 17/23 skipped as error/usage steps).
v5-schema tool results often store status only, so full outputs were
recovered from brain artifacts
(`brain/<id>/.system_generated/steps/<idx>/output.txt`) where the
payload lacked them: 5,316 results recovered, 1 missing corpus-wide.
198 conversations pass the Loft filter (at least 2 strong content
markers: `/git/loft`, `.loft`, `loft-v0`, `capsules.loft`); none has a
Loft workspace. By workspace: creative 161, car_self_driving 18,
wave_sim 10, basketball_model 3, cleanup_tools 2, agy swarm worktrees
3, unknown 1. Models by generation metadata: 195 Gemini 4 Neon,
3 Gemini 4 Hydrogen tiered-high. Converted chat-export files live
under `out/dataset/hf-traces/Antigravity__agy-local/converted/`;
source databases stay in place. No native Gemini CLI chat logs were
found on disk.

Still not downloaded: the remaining five WebArena archives,
`stacx-lab/kinex-traces` (astra62 robotics, 100k siblings), and the
other audio sub-agents from the serenity session (engine rework,
Use 2, fire-roar diagnosis).

## Which harness, and the skill catalog

The `skill_listing` attachment is Claude Code's. It builds the catalog
from every skill root it can see: user skills (`~/.claude/skills`, 33
SKILL.md files; `~/.agents/skills`, 3), Codex skills (31), project
skills (loft `.claude/skills` 5 + `.agents/skills` 9), plugin skills
under `~/.claude/plugins` (68 SKILL.md files), and its bundled set. One
serenity snapshot lists 67+ names in 29,589 chars, and sessions carry
two snapshots. Trimming personal skills therefore does not shrink the
catalog much; plugins dominate it. For training data this is handled
in the loader (catalogs and other harness noise never enter segments).
For live sessions the lever is plugin/skill-root management in the
harness config, not the data pipeline.

## Adding a trace

1. Copy the native log(s) into `out/dataset/loft-traces-v1/<name>-<session-id>/raw/`
   (or keep the rollout layout under `out/rollouts/`).
2. Append one `loft.trace.index.v1` row to `manifest.jsonl` with the
   transcript sha256, model, backend and native session file.
3. Set `train_include` only from a scored `training_condition.json`
   verdict, never by eyeballing the transcript.
