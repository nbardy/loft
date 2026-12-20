# Loft RL & Vast.ai Launch Readiness Playbook (2026-12-21)

**Repo:** `~/git/loft` (`main` @ `ab236bd5`, `2026-12-21 02:12:55 +0900`) · **Scope:** Read-only audit + CPU-only `loft check` benchmark (zero GPU renders).

---

## 1. Merged Loft `main` Status

All major December branches are merged onto `main`:

| Milestone | Commit(s) | Status / Highlights |
| --- | --- | --- |
| `serenity-v3-review` | `7eb0f982` | Round 4 A/B upgrades, Serenity Cinema v3 delta hub, audio/sky/study fold-backs |
| `stdlib-radiance-cascades` | `9adc44ab` | Reciprocal HRC, Screen-Space RC, 3D Split Radiance Cascades + 4-scene study |
| `loft-audio-alien` | `0404faf7` | Alien sound study, predictions, analysis & combine scripts |
| `creature_continuum` stdlib | `1ac2cc52` | Clean fold of `creature_continuum`, `hearth_kit`, `lion_fur`, `tapered_lock`, `INDEX.md` |
| Execution v4 Wave 0+1 | `0efbf044`, `ba2f1bf1` | D1–D4 core, 8 `docs/spec_cards/`, `loft spec`, `loft check --json`, `loft.lark` v4, `reciprocal_hrc.loft` `913 → 147 LOC` |
| Anti-bloat LOC trim | `f6cc8902` | `-5,787` net src LOC commit (`crates/*/src/*` diffstat: 53 files, `+3,255 / -9,041 = -5,786` LOC) |
| Execution v4 fixes + Wave 2+3 | `55e1808b`, `2717ab52` | Dual-review soundness fixes; `extras/loft-ipc` (3-slot wait-free `LMBX` POSIX SHM/UDS mailbox, 16 KiB slot align, `tools/loft_ipc.py`), `loft-web`, `loft-tools` L1–L3, `online_nrc`, `solid_pipe.js`, probes |
| Serenity Cinema & Orbital Worlds | `bc33fa62`, `68cd13f4`, `173b156b`, `92f70308`, `3711bb38`, `ab236bd5` | Adaptive confidence sampling, `stdlib/planet/` layered worlds, dual-chair bridge, Cinema trace accumulation, ISS-night review-v3 links |

**Execution v4 / IPC Summary:** Core crates keep `unsafe_code = "deny"` (OS SHM/native HAL isolated in `extras/loft-ipc`). D3 `ReadbackRing` uses a 3-slot async `map_buffer_on_submit` ring with non-blocking `try_consume_latest` (no `wait_indefinitely()` render stalls), and `docs/spec_cards/cli.md` targets `<70 ms` CPU L0+L1 `loft check --json`.

### Measured `./target/lab/loft check` Latency (CPU-only, 3 runs each)

> **Binary note:** Benchmarked against `./target/lab/loft` (`15M`, built `2026-12-16 16:04`, **pre-Execution v4 rebuild**). Rebuild with `tools/dev.sh build --fast loft-cli` to pick up `loft spec`, `loft check --json`, and `ReadbackRing`.

| Seed | Run 1 (Cold) | Run 2 | Run 3 | Median (ms) | rc |
| --- | ---: | ---: | ---: | ---: | :---: |
| `out/seeds_v1/loft_0001/scene.loft` | 10,961.58 ms | 174.30 ms | 174.28 ms | **174.30** | 0 |
| `out/seeds_v1/loft_0011/scene.loft` | 93.07 ms | 77.89 ms | 74.01 ms | **77.89** | 0 |
| `out/seeds_v1_codex_sol/loft_0051/scene.loft` | 1,019.74 ms | 154.37 ms | 138.82 ms | **154.37** | 0 |
| `out/seeds_v2_helium/loft_0101/scene.loft` | 13,362.06 ms | 104.38 ms | 103.15 ms | **104.38** | 0 |
| `out/continuum_scenes/cm_01_celadon_kintsugi/scene.loft` | 81.72 ms | 91.85 ms | 82.06 ms | **82.06** | 0 |

### 10 New Continuum Materials (Currently Untracked in `stdlib/materials/`)

30 untracked files (`.loft`, `.wgsl`, `_deposit.wgsl` per material) plus `out/continuum_scenes/` (`5/10` passed 1024×768 renders at `11.7–17.4 s`; `5/10` hit 300 s render timeout during fanout while all `10/10` passed `loft check` in `40.4–60.4 ms`):

- **Passed 1024×768:** `ceramic` (`cm_01_celadon_kintsugi`), `bronze` (`cm_02_verdigris_bronze`), `travertine` (`cm_03_travertine_aqueduct`), `terracotta` (`cm_04_kiln_terracotta`), `slate` (`cm_05_highland_slate`)
- **Render timeout (check OK):** `driftwood` (`cm_06_silver_driftwood`), `ice` (`cm_07_glacial_ice`), `chitin` (`cm_08_iridescent_chitin`), `damascus` (`cm_09_forged_damascus`), `leather` (`cm_10_weathered_leather`)

### Cloud SFT vs. Vast.ai GPU RL (`tools/cloudflare_tinker_runner/`)

- **Cloud SFT (already built on branch `wip/main-training-2026-12-20` @ `7a241bb1`):** 13 files (`+4,422` LOC) implementing a private **Cloudflare Worker + `standard-2` Container + R2** runner (`loft-training-data`) for detached pure-Python Tinker SFT (`inkling_sft_run.py`). On `main` (`ab236bd5`), only empty `__pycache__` subdirs remain.
- **RL / Eval:** `inkling_loft_rl.py` and `inkling_persona_eval.py` require a Linux `loft` binary (`LOFT_LINUX_BIN=...`) and GPU rendering, so live RL belongs on **Vast.ai GPU** (or local Mac for Round-0 Go/No-Go) rather than the CPU-only Cloudflare container.

> **Preflight Blockers Before Live RL:**
> 1. **Dirty `stdlib/` tree:** `library.load_library('loft_v15')` refuses uncommitted `stdlib/` files so receipts pin an exact Git tree SHA. Commit/stash the 30 untracked `stdlib/materials/continuum_*` files (or point `library.root` at a clean worktree).
> 2. **Stale binary:** Rebuild `target/lab/loft` from `main` @ `ab236bd5` before running Execution v4 RL/check paths.

---

## 2. 250-Seed Pool Status

Target unified layout: `out/seeds_v1_unified/` (**`230` train / `20` eval** — not yet materialized in this checkout; pending `tools/unify_loft_seeds.py`). Raw on-disk seed directories:

| Directory | Harness / Model | `scene.loft` | `frame_512.png` | Manifest Counts |
| --- | --- | ---: | ---: | --- |
| `out/seeds_v1` | `agy` / Gemini Helium (High) | 100 | 21 | `passed=90`, `train=70`, `eval=20`, `with_frame_512=18` |
| `out/seeds_v1_codex_sol` | `codex` / `gpt-6.2-sol` | 50 | 0 | `passed=50`, `train=44`, `eval=6` |
| `out/seeds_v2_helium` | `agy` / Gemini Helium (High) | 150 | 0 | `passed=150`, `train=150`, `eval=0` |
| `out/seeds_v1_pilot` | `agy` / Gemini Neon (High) | 10 | 10 | `passed=10`, `train=6`, `eval=4`, `with_frame_512=10` |

**Batch-render remaining `frame_512.png` files** (run locally, or automatically inside the Vast.ai launch):

```bash
python3 tools/unify_loft_seeds.py --render-missing --jobs 2
```

---

## 3. Local vs. Vast.ai RL Launch Comparison

> **Repo note:** The RL configs and Vast launcher live in the `creative` training checkout (`~/git/_wt/creative-loft-rl-v1`, branch `feat/loft-v1-gdpo-rl`), not inside `~/git/loft`.

| Target | Config | Concurrency (`renders` / `checks` / `judges`) | Cost / Speed |
| --- | --- | --- | --- |
| **Local MacBook Air** (Round-0 Go/No-Go) | `configs/loft/loft-v1-pass25-gdpo-rl.jsonc` | `renders=2, checks=4, judges=16` | `$0` GPU rental; slower, contends with laptop GPU |
| **Vast.ai RTX 4090 / L40S** (Multi-round RL) | `configs/loft/loft-v1-pass25-gdpo-rl-vast.jsonc` | `renders=8, checks=16, judges=24` | `~$0.35–$0.60/hr` GPU; `~4–6×` faster rounds, zero laptop GPU contention |

**Local MacBook Air — Round-0 Go/No-Go:**

```bash
cd ~/git/_wt/creative-loft-rl-v1
python -m training.loft --config configs/loft/loft-v1-pass25-gdpo-rl.jsonc
```

**Vast.ai RTX 4090 / L40S — Production RL:**

```bash
cd ~/git/_wt/creative-loft-rl-v1
bash scripts/vast_loft_rl_launch.sh --config configs/loft/loft-v1-pass25-gdpo-rl-vast.jsonc
```

*(Both default to safe dry-run unless explicit `--execute` / positive `budget_usd` and final `judge_model` are set.)*

---

## 4. Exact Round-0 Go/No-Go Checklist

Inspect `round-0/after_step.json` before scaling past Round 0:

- [ ] `within_group_pairs_right >= 0.80`
- [ ] `corr >= +0.40`
- [ ] `mean_change_positive > +0.0020`
- [ ] `grad_l2 < 0.15`
- [ ] `advantage_rms == 1.0`
- [ ] `tracks_per_session == 1.0`
- [ ] **Dark-sky bias watch:** monitor `qwen4_35b_nothink` (`dark_asym = +0.500`) — verify reward/ranking is not systematically gaming dark/twilight skies before committing multi-hour Vast.ai spend.
