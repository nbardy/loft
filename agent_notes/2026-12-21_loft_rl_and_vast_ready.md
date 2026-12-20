# Loft RL & Vast.ai Launch Readiness Playbook (2026-12-21)

**Repo:** `~/git/loft` (`main` @ `d9bcb028`) · **Training repo:** `~/git/_wt/creative-loft-rl-v1` (`feat/loft-v1-gdpo-rl` @ `a64c6545b` + preflight fixes) · **Status:** 250-seed catalog unified, 16-round preflight & Vast host suite passing (`20/20`).

---

## 1. Merged Loft `main` Status

All major December branches and the 10 new Continuum Materials are merged/committed onto `main`:

| Milestone | Commit(s) | Status / Highlights |
| --- | --- | --- |
| `serenity-v3-review` | `7eb0f982` | Round 4 A/B upgrades, Serenity Cinema v3 delta hub, audio/sky/study fold-backs |
| `stdlib-radiance-cascades` | `9adc44ab` | Reciprocal HRC, Screen-Space RC, 3D Split Radiance Cascades + 4-scene study |
| `loft-audio-alien` | `0404faf7` | Alien sound study, predictions, analysis & combine scripts |
| `creature_continuum` stdlib | `1ac2cc52` | Clean fold of `creature_continuum`, `hearth_kit`, `lion_fur`, `tapered_lock`, `INDEX.md` |
| Execution v4 Wave 0+1 | `0efbf044`, `ba2f1bf1` | D1–D4 core, 8 `docs/spec_cards/`, `loft spec`, `loft check --json`, `loft.lark` v4, `reciprocal_hrc.loft` `913 → 147 LOC` |
| Anti-bloat LOC trim | `f6cc8902` | `-5,787` net src LOC commit (`crates/*/src/*` diffstat: 53 files, `+3,255 / -9,041 = -5,786` LOC) |
| Execution v4 fixes + Wave 2+3 | `55e1808b`, `2717ab52` | Dual-review soundness fixes; `extras/loft-ipc` (3-slot wait-free `LMBX` POSIX SHM/UDS mailbox, 16 KiB slot align, `tools/loft_ipc.py`), `loft-web`, `loft-tools` L1–L3, `online_nrc`, `solid_pipe.js`, probes |
| Serenity Cinema & Orbital Worlds | `bc33fa62`..`ab236bd5` | Adaptive confidence sampling, `stdlib/planet/` layered worlds, dual-chair bridge, Cinema trace accumulation, ISS-night review-v3 links |
| Continuum Materials + 250-Seed Tools | `d9bcb028` | Committed all 10 `stdlib/materials/continuum_*` materials (30 files), `tools/unify_loft_seeds.py`, `training/seeds/environments_v3_250.jsonl` — **`stdlib/` is now clean in git** |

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

### 10 Continuum Materials (Now Committed in `stdlib/materials/` @ `d9bcb028`)

30 files (`.loft`, `.wgsl`, `_deposit.wgsl` per material) plus `out/continuum_scenes/` (`5/10` passed 1024×768 renders at `11.7–17.4 s`; `5/10` hit 300 s render timeout during fanout while all `10/10` passed `loft check` in `40.4–60.4 ms`):

- **Passed 1024×768:** `ceramic` (`cm_01_celadon_kintsugi`), `bronze` (`cm_02_verdigris_bronze`), `travertine` (`cm_03_travertine_aqueduct`), `terracotta` (`cm_04_kiln_terracotta`), `slate` (`cm_05_highland_slate`)
- **Render timeout (check OK):** `driftwood` (`cm_06_silver_driftwood`), `ice` (`cm_07_glacial_ice`), `chitin` (`cm_08_iridescent_chitin`), `damascus` (`cm_09_forged_damascus`), `leather` (`cm_10_weathered_leather`)

### Cloud SFT vs. Vast.ai GPU RL (`tools/cloudflare_tinker_runner/`)

- **Cloud SFT (branch `wip/main-training-2026-12-20` @ `7a241bb1`):** 13 files (`+4,422` LOC) implementing a private **Cloudflare Worker + `standard-2` Container + R2** runner (`loft-training-data`) for detached pure-Python Tinker SFT (`inkling_sft_run.py`). On `main`, only empty `__pycache__` subdirs remain.
- **RL / Eval:** `inkling_loft_rl.py` and `training.loft` require a native `loft` binary and GPU rendering, so live RL belongs on **local Mac (Round-0 Go/No-Go)** or **Vast.ai GPU (multi-round RL)** rather than the CPU-only Cloudflare container.

---

## 2. Preflight Blockers & Chief-Architect Audit Status

### Remaining Open Items Before Live `--execute`

1. **[Local + Execution v4] Stale local binary:** `./target/lab/loft` is still from `2026-12-16 16:04`. Rebuild before local Round-0:
   ```bash
   cd ~/git/loft && tools/dev.sh build --fast loft-cli
   ```
2. **[Local only] 229/250 seed frames not yet rendered:** `data.load_seeds()` requires every seed in `seeds.jsonl` to have a pinned `frame_512.png`. Run `python3 tools/unify_loft_seeds.py --render-missing --jobs 2` before local RL (on Vast.ai, `vast_loft_rl_launch.sh` renders missing frames AND re-exports `seeds.jsonl` automatically on the remote GPU).
3. **[Commit pending]** Commit the readiness swarm's changes in `~/git/_wt/creative-loft-rl-v1` (and `~/git/loft`) BEFORE running `vast_loft_rl_launch.sh --execute`, because `vast_loft_rl_launch.sh` packages `git archive HEAD`!

### Resolved / Fixed in Preflight Audit

- **Resolved:** `stdlib/` is clean on `main` @ `d9bcb028` (`library.load_library('loft_v15')` passes).
- **Resolved (Linux native confinement):** `_loft_confine_linux()` in `training/loft/render.py` is now wired to `training/loft/host/confine.py` (Landlock + seccomp + `loftrender` + sanitized env + NVIDIA Vulkan ICD/devices when `gpu=True`), and `loft_v15_host_setup.sh` grants `o+x` traversal on `~/.cache/creative/loft-snapshots` and `/workspace/runs` so `loftrender` can exec snapshotted Loft binaries under `/root/.cache`.
- **Fixed in `scripts/vast_loft_rl_launch.sh`:**
  - `--budget-usd` now patches `"budget_usd"` in the unpacked remote config copy (validated via `json5`) before preflight and `--execute` (`training/loft/__main__.py` has no `--budget-usd` CLI flag and reads `budget_usd` strictly from JSONC).
  - Step 6 (`--render-missing`) now invokes `tools/unify_loft_seeds.py` (`render_missing_frames` + `export_unified_catalog`) instead of raw `loft render`, updating `seed_meta.json`, `seeds.jsonl` (`frames`), and `manifest.json` so `data.load_seeds()` passes.
  - Remote `python -m training.loft` now runs with `UV_NO_SYNC=1 uv run --no-sync --python .venv/bin/python` (preventing `uv run` from syncing against `uv.lock` and uninstalling `tinker` / `tinker-cookbook` / `pillow`) and exports `VK_ICD_FILENAMES` / `VK_DRIVER_FILES`.
  - Added git-`HEAD` tracking check so `git archive HEAD` never silently omits an uncommitted config.
- **Fixed in `scripts/loft_v15_host_setup.sh`:**
  - Added `zstd` (required by `archive_rounds: true` in `round_archive.py`), `ffmpeg` (motion clips), and `python3` to `apt-get install` (still strictly excluding `mesa-vulkan-drivers`).
  - Added `$REPO/.venv` provisioning (`uv venv --python 3.12`) installing `tinker>=0.43.0`, `tinker-cookbook>=0.7.1`, `tml-renderers>=0.4.2`, `pillow`, `numpy`, `json5`, `typing-extensions` plus an import smoke check (required for `Inkling-2-Mini:peft:65536:free` and `Qwen/Qwen4-35B-A3B` in the 3-judge Tinker-VL ensemble).
  - Added `o+x` traversal setup on `${HOME}/.cache/creative/loft-snapshots` and `/workspace/runs` for `loftrender`.
- **Verified (`20 passed`):** `training/loft/test_250_seed_preflight.py` + `training/loft/test_vast_v15_host.py` prove zero train/eval leakage across all 250 environments and 690 tasks, full 16-round `config.load_config` + `learner.plan` (`16 × 42 × 6 = 4,032` rollouts) on both local and Vast configs, and end-to-end `REMOTE_RENDER_PY` + `REMOTE_BUDGET_PY` execution.

---

## 3. 250-Seed Pool Status

Unified layout materialized at `~/git/loft/out/seeds_v1_unified/` (**`250` passing seeds: `230` train / `20` eval**, `21/250` with `frame_512.png`, `229` remaining to render; bundled with `environments_v3_250.jsonl`, `seeds.jsonl`, `manifest.json`).

| Directory | Harness / Model | `scene.loft` | `frame_512.png` | Unified Contribution |
| --- | --- | ---: | ---: | --- |
| `out/seeds_v1` | `agy` / Gemini Helium (High) | 100 | 21 | **90** seeds (`70` train, `20` eval) |
| `out/seeds_v1_codex_sol` | `codex` / `gpt-6.2-sol` | 50 | 0 | **10** seeds (filled `seeds_v1` gaps) |
| `out/seeds_v2_helium` | `agy` / Gemini Helium (High) | 150 | 0 | **150** seeds (`loft_0101..0250`, all train) |
| `out/seeds_v1_unified` | unified (`loft-seeds-v1`) | **250** | **21** | **250 total** (`230` train / `20` eval, `0` failed) |

**Batch-render remaining 229 `frame_512.png` files locally** (or let `vast_loft_rl_launch.sh` render + re-export them automatically on the Vast.ai GPU):

```bash
cd ~/git/loft
python3 tools/unify_loft_seeds.py --render-missing --jobs 2
```

---

## 4. Local vs. Vast.ai RL Launch Comparison

> **Repo note:** The RL configs and Vast launcher live in the `creative` training checkout (`~/git/_wt/creative-loft-rl-v1`, branch `feat/loft-v1-gdpo-rl`), not inside `~/git/loft`. Both 250-seed configs use `configs/loft/loft-v1-250.tasks.jsonl` (`690` train tasks), `configs/loft/system-composed-neon-astra.txt`, `rounds=16`, `groups=42`, `group_size=6`, Loft-GDPO + CISPO + 3-judge Tinker-VL ensemble, and default to `budget_usd: 0`.

| Target | Config | Concurrency (`renders` / `checks` / `judges`) | Cost / Speed |
| --- | --- | --- | --- |
| **Local MacBook Air** (Round-0 Go/No-Go) | `configs/loft/loft-v1-pass25-gdpo-rl-250.jsonc` | `renders=2, checks=4, judges=16` | `$0` GPU rental; macOS confinement ready today |
| **Vast.ai RTX 4090 / L40S** (Multi-round RL) | `configs/loft/loft-v1-pass25-gdpo-rl-vast.jsonc` | `renders=8, checks=16, judges=24` | `~$0.35–$0.60/hr` GPU; `~4–6×` faster rounds, Landlock+seccomp confinement wired |

**Local MacBook Air — 250-Seed Dry-Run Preflight (free, no provider calls):**

```bash
cd ~/git/_wt/creative-loft-rl-v1
uv run --python .venv/bin/python \
  --with 'tinker>=0.43.0' --with 'tinker-cookbook>=0.7.1' --with 'tml-renderers>=0.4.2' --with pillow \
  python -m training.loft --config configs/loft/loft-v1-pass25-gdpo-rl-250.jsonc
```

**Vast.ai RTX 4090 / L40S — Dry-Run Plan & Deploy (requires `--host` and `--port`):**

```bash
cd ~/git/_wt/creative-loft-rl-v1
# 1. Dry-run (prints exact archive/scp/ssh/render-missing/preflight plan; zero network calls)
scripts/vast_loft_rl_launch.sh \
  --host root@<VAST_IP> --port <VAST_PORT> \
  --config configs/loft/loft-v1-pass25-gdpo-rl-vast.jsonc

# 2. Deploy + host setup + GPU render-missing + Round-0 dry-run preflight (budget_usd=0, no paid training)
scripts/vast_loft_rl_launch.sh \
  --host root@<VAST_IP> --port <VAST_PORT> \
  --config configs/loft/loft-v1-pass25-gdpo-rl-vast.jsonc \
  --execute

# 3. Paid RL launch (after committing HEAD & reviewing Round-0 ceiling_usd)
#    TINKER_API_KEY is read from env and streamed over SSH stdin (never printed or put in argv).
scripts/vast_loft_rl_launch.sh \
  --host root@<VAST_IP> --port <VAST_PORT> \
  --config configs/loft/loft-v1-pass25-gdpo-rl-vast.jsonc \
  --budget-usd <USD_CEILING> --execute
```

---

## 5. Exact Round-0 Go/No-Go Checklist

Inspect `round-0/after_step.json` (`summary` object) before scaling past Round 0:

- [ ] `within_group_pairs_right >= 0.80`
- [ ] `correlation >= +0.40`
- [ ] `mean_change_positive > +0.0020`
- [ ] `grad_l2 < 0.15`
- [ ] `advantage_rms == 1.0`
- [ ] `tracks_per_session == 1.0`
- [ ] **Dark-sky bias watch:** monitor `Qwen/Qwen4-35B-A3B` (`qwen4_disable_thinking`, `dark_asym = +0.500`) — verify reward/ranking is not systematically gaming dark/twilight skies before committing multi-hour Vast.ai spend.
