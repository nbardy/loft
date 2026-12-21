# Loft branch review · 21 December 2026

## What was separate

At the start, local main was `0687425d`. Origin was at `dcd726b1` on its main branch. The local and remote counts share names and commits.

| At the first inventory | Names | In local main | Outside local main |
| --- | ---: | ---: | ---: |
| Local branches | 405 | 249 | 156 |
| Heads published on origin | 25 | 2 | 23 |

Seven origin names had no local namesake. The 179 outside references led to **124 distinct tips**, **98 independent tips** after removing ancestors, and **544 commits** absent from the original main. This counts commits, including merges. The review checked the remote heads with `git ls-remote --heads origin`. The starting inventory and the searchable receipt are local outputs in `out/fired_hearth/rhino_review_2026-12-21/` under `refs.tsv` and `branches.html`.

The animal and its commander were on different branches. The initial main already had other Stormwall rhinos and some of the shared material kit. Neither rendered the mounted pair. The Fired Hearth animal split from `6dc4c67f`. Another 253 commits reached main between that common ancestor and the starting inventory.

### Which work was new to the animal

| Already available at the split | Reached main during the separation | Brought together during this review |
| --- | --- | --- |
| Stormwall's crowd and blade reactions, the twelve-node solver and contact audio (`d4a55c33`, `d969c9fa`, `95ff590d`) | Shared material and creature libraries (`1ac2cc52`, `d9bcb028`), browser depth (`0286e433`) and posed triangle tracing (`843561df`) | The preserved pair, the finite landing surface (`cd853a99`), gorilla gait checks (`398f11db`), world-pinned motion (`ea9edbf9`) and the film schedules (`a1ea1504`) |

The [shot review](../scenes/fired_hearth/SHOT_REVIEW.md#what-the-other-work-buys-this-shot) distinguishes the parts the mounted view already uses from the ones worth porting next.

### Where the work landed

| Source | Where to look now |
| --- | --- |
| `fired-hearth/colossal-rhino` at `ca1a54c5` → `f435c69d` | [Unmounted animal](../scenes/fired_hearth/colossal_rhino.loft), moving hide and cedar rig |
| `wip/main-training-2026-12-20` at `7a241bb1` → `ef15a126` | [Commander](../scenes/fired_hearth/lion_commander.loft), Stormwall v11 and training changes |
| `96e5a4c5`, `72764792`, `6adc786c`, `7b033d64` | [Five independent cameras](../scenes/fired_hearth/portraits.json). The ranks and sovereign keep separate light tables. The camera sample count belongs to the camera pass. |
| `1780dac0`, `6d1ce6fe` | The combined v7 carries the v6 experiments. [Wet-weather v7](../scenes/stormwall_armies_v7_polish/war_rhino_master.loft) remains separate from the fitted v7. |
| `7a0020a0`, `8cf70e54`, `3664ea16`, `437f14a7`, `64148433` | New work in this review. [The standing rider](../scenes/fired_hearth/standing_rider.loft), line lengths, moving deck, dust, print and [first-contact study](../scenes/fired_hearth/contact_study.loft) |

## How competing branches were resolved

Ancestry records every reviewed tip. The working tree uses a selected implementation where experiments conflict. Local uncommitted files in other checkouts are outside that inventory. No push is part of this integration.

- `4238ddd4`, `7fa13957`, `34b47a6c` and `f4ab5305` carry the camera shutter, texture atlas, film callbacks, asset overrides, WebP writer and compute batching through the current v4 execution path. The untimed path preserves dispatch offsets. Timing requests still delimit waves.
- `9624b32a` reconciles finite landing surfaces with the current reach and balance constraints. `69ce3210` adds gait measurements. `bfdbacbb` and `14291c69` carry wireframe and performance comparisons. The [Monolith notes](../scenes/monolith_golem/STUDIES.md) identify which head, lighting and movement studies are live.
- `e851151a`, `25eaad56`, `31f7b29d`, `c32b7832`, `b0f73b6f` and `0ce850a3` preserve the Reefback, Salt Maw, hair, volume and print comparisons. `afe0df28` keeps the roar comparisons. `54268c17` and `237af4fd` include later Serenity studies that arrived during integration.
- `9de500b9` joins equivalent Helium cherry-picks. `51c02131`, `72b97117` and `fbca9e4a` preserve alternatives in history. See the [engine decisions](2026-12-21_engine_history.md) and [text export](2026-12-21_review_snapshot.md). Applying the export verbatim would remove 878 paths. Main keeps those assets and omits a machine-local dependency symlink.

## Two findings from verification

The native suite exposed two order problems on the standalone compute path. An on-load texture and its mip chain ran after the first consumer. A fixed-point conversion also gave its three top-level passes a single wave. In `48f90252`, [standalone lowering](../crates/loft-passes/src/bundle.rs) now uses the same top-level numbering and ID mapping as the frame path. [The readback](../crates/loft-cli/tests/escape_gpu.rs) expects exactly 0.375 from the first frame. [The repeat check](../crates/loft-passes/tests/repeat_and_readback.rs) verifies pass order, children and buffer ranges.

The existing ragdoll solver accepted static contacts after a wake. A moving body could pass a posed figure without triggering the transition. `994d3692` adds optional interpolated colliders and `6ac70f8f` reads the same poses into the [mounted camera](../scenes/fired_hearth/first_rank_camera.loft). The first test exposed a delayed reaction at the weapon tip. `1f3ff5cd` fixed it. `3f549263` compares the two sets of tables and restores the same pose into both cameras. The [shot review](../scenes/fired_hearth/SHOT_REVIEW.md#what-happened-in-the-take) describes the limits of the test.

## What arrived while the review was running

- `b7ed4b4e` arrived through two cinema branches. The [display scopes](../tools/loft_scopes.py) now compare the mounted wide, the profile and the supplied photograph in the [shot review](../scenes/fired_hearth/SHOT_REVIEW.md#what-the-new-scopes-tell-us). The separate light channels in [grade_aov](../stdlib/post/grade_aov.loft) still need a producer in the analytic camera.
- `fe5e11bf` corrected the two fur examples whose capitalized controls failed the author grammar. `29ac0f19` connected Salt Maw’s two explicit sensor offsets. Both archived 15-shot plans now regenerate, including the centred final sample. All six earlier exposure error tables compare equal.
- The first `--band-rows` implementation in `fd98b410` produced a damaged control during system-wide GPU resets. Main picked up `520b17f5` concurrently. It drains each band and rejects a still on a detected recovery. The [incident notes](2026-12-21-metal-recoveries.md) distinguish the small scissor test from a production render.

## How to verify the history

Run these from the repository root. The first command names any currently outstanding references. The second checks the original inventory even if a branch later moves or disappears. It should print zero. The third checks for files lost from the original main.

```sh
git for-each-ref --no-merged main --format='%(refname)' refs/heads refs/remotes
cut -f2 out/fired_hearth/rhino_review_2026-12-21/refs.tsv | git rev-list --count --stdin --not main
git diff --name-status --diff-filter=D 0687425d main
```

See the [shot review](../scenes/fired_hearth/SHOT_REVIEW.md) for what the merged work changes on screen.

## 2026-12-21 Final Consolidation Addendum (Unified HEAD `855ca5b2`)

Unified integration commit `855ca5b2` on `feat/loft-v2-integrate` joins the four tips below and is ready to fast-forward local `main`.

### Merged into `855ca5b2`

| Commit | Source | Summary |
| --- | --- | --- |
| `f9d0f175` | `main` | Includes `8c754bdd` (base v2.1), `520b17f5` (`--band-rows` and Metal recovery), `3ee08ea1` (template types), and `a502927b` (Fired Hearth / Rhino Anatomy + Salt Maw). |
| `71a65318` | `feat/loft-v2-integrate` | Fused `stdlib/post/pipeline_fused.loft`; fused `stdlib/engines/{film_readout_fused,forward_film_fused}.loft`; `use wgsl` lighting `{xegtao,froxel_fog,gtao_v2}` + `stdlib/core/frame_uniform.wgsl`; Serenity fused look-dev `cinema_fused.loft`; Metal A/B bench `bench_fuse_ab.py` + `tests/gpu_fuse_parity.wgsl`; `frame_pass.rs`/`naga_fuse.rs` fixes; `loft.lark` `IDENT:`; soft-deprecation lints `W514`/`W515`; updated `AGENT_CARD.md`/spec cards; additive 10-seed `corpus/seeds_v2/`; safe core diet `25,234 / 25,500`. |
| `96010be4` | `feat/serenity-astra-v3` | Moonlit coast, bridge, sight glass, staged burn, and `stdlib/planet/*`. |
| `af5a4ac5` | `study/salt-marsh-maw` | Low-ray bank screening, 88 cuts, and five-band light test. |

### Active neighbor worktrees (intentionally left untouched)

Live Codex `agent-build` jobs are still running on these neighbor checkouts, so none were removed or modified:

| Worktree | Branch | Status |
| --- | --- | --- |
| `/Users/nicholasbardy/git/_wt/serenity-astra-v3` | `feat/serenity-astra-v3` | Committed tip `96010be4` merged; live `batches.py` running. |
| `/Users/nicholasbardy/git/_wt/loft-rhino-anatomy` | `fired-hearth/rhino-anatomy` | Base `a502927b` merged; 31 uncommitted WIP files + active sim/heavy jobs. |
| `/Users/nicholasbardy/git/_wt/salt-maw` | `study/salt-marsh-maw` | Committed tip `af5a4ac5` merged; 8 uncommitted WIP files + active GPU jobs. |
| `/Users/nicholasbardy/git/_wt/salt-types` | `fix/loft-template-types` | `1c1d4b65` already in `main`; 0 dirty, left untouched. |

### Preserved `main` checkout WIP

Uncommitted changes in `/Users/nicholasbardy/git/loft` were preserved untouched across landing:

- Modified: `crates/loft-passes/src/cache.rs`, `crates/loft-passes/src/lib.rs`, `scripts/clean_out.py`
- Untracked: `agent_notes/` and `tools/` judge/audit scripts

### Follow-ups and audit

- [Wrap-up insights and follow-ups](2026-12-21_WRAPUP_INSIGHTS_AND_FOLLOWUPS.md) (`agent_notes/2026-12-21_WRAPUP_INSIGHTS_AND_FOLLOWUPS.md`)
- [Final merge audit](2026-12-21_v2_1_rollout_handoffs/FINAL_MERGE_AUDIT.md) (`agent_notes/2026-12-21_v2_1_rollout_handoffs/FINAL_MERGE_AUDIT.md`)
