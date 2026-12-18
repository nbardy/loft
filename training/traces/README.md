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

The cap is 65,536 estimated tokens (chars/4), the Inkling-2-Small
context limit hard-checked as `CONTEXT = 65_536` in
`~/git/font_maker/tinker_font_paths/train_tinker_sft.py`. Later segments
repeat the system prompt and first user turn as prefix, counted against
the cap. Long traces are chopped, not dropped: the serenity main session
became 5 segments, its research sub-agent 2, the four gpt-6.3-astra
native sessions 1–2 each, and the largest Claude rollout (heist, Fable)
1. Segment files live in `out/dataset/loft-traces-v1/sft-segments/` and
are indexed as `kind: "sft-segments"` rows (7 so far, all ≤ cap by
estimate, zero base64 remnants verified).

Not segmented yet: the persistent gpt-6.3-astra Codex TUI session of
2026-12-12 (`01a2695f`, 2.35 GB in `~/.codex/sessions/`). Its cumulative
`total_token_usage` reads 1.15e9 input tokens because cached history is
re-counted every turn; unique content is far less, but it mixes many
tasks in one session, so segment it per task after splitting at user
turns, not as one stream.

## Token total so far

All 40 present rollout transcripts plus the full serenity session (main
and all 14 sub-agents) are segmented. Canonical segment set: 85 segments,
3,341,362 estimated tokens (chars/4, system prefixes included per
segment; trimmed from 3,939,702 / 93 segments when the loader stopped
repeating the full attachment catalog per segment, and by a further
~42k when it began stripping `<system-reminder>` blocks, skill-body
turns, task-notification turns, and Codex developer turns from chat
text — 23 `<system-reminder>` wrappers remain, all in kept system
prefixes around invoked-skill bodies). Two early duplicate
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

## Train-ready file (train-v1)

`tools/trace_to_sft.py --manifest training/traces/manifest.jsonl
--out-dir out/dataset/loft-traces-v1/train-v1 --min-tokens 2048` builds
the training file in one pass: it prefers each rollout's native session
file over its transcript, segments the serenity bundle (main + 14
sub-agents) included, strips harness text on load, replaces images
with path placeholders, dedupes segments, drops segments under 2,048
estimated tokens, and writes per-turn masks (assistant turns trainable,
all context masked 0, matching the Tinker trainer convention).
Result: 74 segments from 55 sources, 3,133,649 estimated tokens of
which 1,067,731 are trainable assistant tokens; 440 embedded images
(186.8 MB base64) replaced, 7.68M tool-output chars truncated, 62 task
notifications, 2 skill bodies, and 109 Codex developer turns dropped.
Verified independently: all segments ≤ 65,536 est. tokens, zero base64,
zero non-system `<system-reminder>` turns. Per-model totals are in
`train-v1/report.json`; the set is indexed as the `train-set` row.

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
