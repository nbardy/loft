# Non-Codex VLM Judge Audit & 356-Pair Owner Benchmark Plan

**Date:** 2026-12-19  
**Scope:** Read-only audit (`$0.00` spent; zero paid API calls; only free metadata endpoints queried: Tinker `get_server_capabilities()`, Tinker `models.json`, OpenRouter `/api/v1/key` and `/api/v1/models`).  
**Goal:** Identify the highest-SNR, lowest-cost **non-Codex** VLM judge to replace `openai/gpt-6.2-sol` (`Sol low`) on the frozen **356-pair owner benchmark** and Loft RL training runs.

---

## 1. Anatomy of the 356-Pair Owner Judge Benchmark

### 1.1 Exact Artifact Locations on Disk & in Git

| Artifact | Location | Contents |
|---|---|---|
| **356-pair Drex & Gemini Decision report + runner** | `~/git/_artifacts/creative/judge-drex-gemini-356/` (and git branch `research/judge-drex-gemini-356` @ `5a472b4ab`) | `REPORT.md`, `benchmark.py`, `report.py`, `preflight.json`, `usage.json`, `blocked.json`, `raw/{drex-max,gemini-decision-1}/*.{json.gz,row,sent,error.gz}` |
| **Top-off 67 pairs + unified 356-edge table** | `~/git/_artifacts/creative/sol-judge-topoff/` (and git branch `research/sol-judge-topoff` @ `73bda739f1e3`) | `panels.json` (67 panels), `jobs.json`, `edges.json` (all 356 deduplicated pairs), `usage.json` (full 2,468-call Sol ledger), `duplicates.json`, `media/` (197 PNGs, 30.5 MB), `raw/` (compressed Sol requests/responses) |
| **Base 289 pairs (`sol-judge-screen`)** | **Git-only right now:** `~/git/creative` branch `research/sol-judge-screen` @ `320d6f1f94ee` (`agent_notes/2026-11-30-sol-judge-screen/`) | `panels.json` (201 panels), `jobs.json`, `ballot-scores.json` (402 rows), `results.json`, `usage.json`, `raw/batch-01..14.tar.zst` (exact frozen 512 px PNG bytes embedded inside `.request.json.gz`). **Note:** `benchmark.py` expects this extracted at `~/git/_artifacts/creative/sol-judge-screen/agent_notes/2026-11-30-sol-judge-screen/`, which is currently absent from `~/git/_artifacts/creative/` and must be materialized from git commit `320d6f1f9` before running a new sweep! |
| **Verbatim `rubric_sol_low.json` & wiring** | `~/git/_artifacts/creative/wire-sol-low-judge/commit.patch` (and git branch `research/wire-sol-low-judge` @ `e668c246e`, file `training/loft/rubric_sol_low.json`) | Frozen 5-axis `NOV13` rubric (`gist`, `readability`, `commitment`, `mood`, `intrigue`) + Edit `command` axis on continuous `0–1000` JSON schema + configurable `advantage_floor: 0.01`. |

### 1.2 Exact Dataset Composition (356 Pairs → 522 Unique Score Calls)

- **356 distinct decisive owner pairs** across **268 panels** and **9 ballots**:
  `groups` (110 pairs from 22 4-candidate ranked groups: 8 Generate + 14 Edit/Improve), `Nov24` (48), `modeled-form` (45), `8785` (43 chain-repairs, edit won 42/43), `Nov17` (35), `8768` (33), `8771` (20 starter stills), `fork-votes` (18), `form-only` (4).
- **522 deduplicated single-image scoring contexts** (reconstructed deterministically from the frozen 512 px PNG bytes in `sol-judge-screen` + `sol-judge-topoff`):
  - **161 `Generate`** (1 image: `Result`, 5 axes)
  - **130 `Fork`** (1 image: `Result`, 5 axes, frozen ballot comparison question in context JSON)
  - **75 `Improve`** (2 images: `Original` + `Result`, 5 axes)
  - **156 `Edit`** (2 images: `Original` + `Result`, **6 axes**: 5 `NOV13` + `command`)
  - **Total images across 522 calls:** `291 × 1 + 231 × 2 = 753` PNGs (all `≤ 512 px` max edge, RGB PNG).

### 1.3 Baseline Metrics & GRPO Z-Score SNR Recomputed Directly from Frozen Receipts

Definitions verified against `report.py` and the 22 four-candidate ranked groups (`groups`, 110 directional edges, 5 edges per group):
- **Pooled accuracy:** fraction of 356 pairs where `score(winner) > score(loser)` (exact tie = `0.5`).
- **Equal-ballot accuracy:** unweighted macro-mean across the 9 ballot percentages.
- **Within-group GRPO z-score:** for each 4-candidate group $g$, $z_i = (s_i - \mu_g) / \sigma_g$ (population SD $\sigma_g$).
- **Pairwise GRPO z-score SNR (`groups`):** $\text{SNR}_{\text{pair}} = \frac{\text{mean}(z_{\text{win}} - z_{\text{lose}})}{\text{sd}_{\text{sample}}(z_{\text{win}} - z_{\text{lose}})}$ across all 110 owner edges. (Group-level SNR across the 22 groups is also listed.)
- **$A_{\text{best}}$ / $A_{\text{worst}}$:** mean within-group z-score of the owner's chosen best / worst candidate across the 22 groups. Also shown with Loft's normalized advantage floor `0.01` vs legacy `0.05` (`(s - μ) / max(σ, floor)` on `[0,1]`).

| Judge Arm | Pooled (356) | Equal Ballot (9) | `groups` (110) | Top-1 (22 / 8 Gen) | Within-Group SD (0–1) | **Pair GRPO SNR** (`groups`) | Group SNR (22) | **`A_best`** (z / fl `.01` / fl `.05`) | **`A_worst`** (z) | Actual 522-Call USD | **USD / 2,176 Calls** |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **Sol low score** (`gpt-6.2-sol`) | 71.2% | 67.5% | **65.9%** | 27.3% / 25.0% | 0.0204 (20.42/1k) | **+0.556** | **+1.011** | **+0.490** / +0.450 / +0.180 | **−0.861** | $0.875 | $3.65 |
| **Sol high score** (`gpt-6.2-sol`) | 70.4% | 68.3% | 61.8% | **40.9%** / **50.0%** | 0.0175 (17.53/1k) | +0.256 | +0.372 | +0.182 / +0.207 / +0.101 | −0.519 | $1.376 | $5.73 |
| **Sol low swapped A/B** | 66.6% | 69.4% | 50.9% | 4.5% / 0.0% | — | — | — | — | — | $1.485 (712 calls) | $4.54 |
| **`nace-ai/drex-max`** (Decisions) | 68.5% | 65.8% | 64.5% | 36.4% / 25.0% | **0.0377** | **+0.325** | +0.559 | +0.259 / +0.259 / +0.166 | −0.583 | **$0.057** | **$0.24** |
| **`google/gemini-decision-1`** | **71.3%** [1 blk] | **74.9%** | 61.8% | 31.8% / 37.5% | 0.0239 | +0.186 | +0.294 | +0.135 / +0.146 / +0.052 | −0.363 | $0.150 (521 calls) | $0.63 |

**Critical diagnostic takeaways from this table:**
1. **Why Sol low dominates RL despite lower top-1 (27.3% vs Drex 36.4%):** Sol low's GRPO pairwise z-score SNR (`+0.556`) is **1.71× Drex (`+0.325`)** and **2.99× Gemini Decision (`+0.186`)**, with `A_best = +0.490` and `A_worst = −0.861`. It consistently puts large negative advantage on bad candidates and cleanly separates winners from losers, whereas Gemini Decision achieves the best equal-ballot accuracy (`74.9%`) mostly by winning small/easy cross-ballot pairs (`form-only`, `fork-votes`, `Nov17`) while having weak within-group separation (`SNR +0.186`).
2. **Why `rubric_sol_low.json` + low/zero reasoning wins over high reasoning:** Sol `low` (`0` reasoning tokens on topoff, `~36` JSON output tokens) beat Sol `high` (`~91` reasoning tokens) by **2.17× on GRPO SNR (`+0.556` vs `+0.256`)** and `+4.1 pp` on `groups`. Excessive CoT *hurt* continuous calibration!
3. **Floor sensitivity:** Any judge with within-group SD `~0.02` requires `advantage_floor = 0.01` (not `0.05`), otherwise `A_best` is crushed by ~2.5× (Sol low drops `+0.490 → +0.180`).

---

## 2. Inventory of Configured Non-Codex Judge Providers on This Machine

*(Secret values were never printed; only variable names, lengths, and free metadata status were checked.)*

| Provider / Key | Present? | Location | Account / Live Capability Status | Verdict |
|---|---|---|---|---|
| **`TINKER_API_KEY`** | **YES** (len 73) | `~/git/creative/.env` | **LIVE** (`tinker==0.43.0`, free `get_server_capabilities()` returned **45 supported models**). `ServiceClient.create_sampling_client(base_model=...)` supports direct base-model sampling on all vision models below. | **Ready** — ideal for `Inkling-2-Mini` (`$0.00` free!), `Inkling-2-Small` (`effort=0.0/0.2/0.4` + exact logprobs), and native Tinker VLMs. |
| **`OPENROUTER_API_KEY`** | **YES** (len 73) | `~/git/creative/.env` (also `~/git/web_agency/.env`) | **LIVE & FUNDED** (free `GET /api/v1/key`: **`$941.94` remaining**, `is_free_tier: false`, monthly spend `$0.21`). Supports both Chat Completions (`/api/v1/chat/completions`, strict `structured_outputs`/`json_schema`!) AND Decisions API (`/api/alpha/decisions`). | **Ready — HUGE FIND:** OpenRouter routes `thinkingmachines/inkling-2-small`, `qwen/qwen4-35b-a3b`, `z-ai/glm-5.3-flash`, `deepseek/deepseek-v4.1-flash`, `anthropic/claude-haiku-5.5`, `google/gemini-3.7-flash`, `google/gemini-4-hydrogen`, `google/gemini-4-neon`, and `nace-ai/drex-max` — **often 2×–10× cheaper than Tinker** AND with native strict `json_schema`! |
| `GEMINI_API_KEY` / `GOOGLE_API_KEY` | **NO** | Not in env / `.env` (`~/.config/gcloud` exists, no API key) | Not needed: `google/gemini-3.7-flash`, `google/gemini-4-hydrogen`, `google/gemini-4-neon`, `google/gemma-4-*`, and `google/gemini-decision-1` are all live on `OPENROUTER_API_KEY`. | Route via OpenRouter |
| `ANTHROPIC_API_KEY` | **NO** | `~/.config/anthropic/` is empty | Not needed: `anthropic/claude-haiku-5.5` (`$0.10/$0.50/M`!) and `anthropic/claude-sonnet-4.6` are live on `OPENROUTER_API_KEY`. | Route via OpenRouter |
| `NACE_API_KEY` / `DREX_API_KEY` | **NO** | Not in env / `.env` | Not needed: `nace-ai/drex-max` is live on OpenRouter Decisions API (`OPENROUTER_API_KEY`). | Route via OpenRouter |
| `OPENAI_API_KEY` (Codex/Sol) | Other repo only | `~/git/ai_researcher/.env` (owner has **no Codex credits**) | Excluded by owner constraint (avoid Codex / OpenAI BYOK). | **Skip** |
| **Local M4 24 GiB (SigLIP2 / Qwen-VL)** | **YES** | Apple M4, 24 GiB RAM (`arm64` macOS 15.5) | No ML packages in system `python3`, but `uv run --with torch --with transformers --with pillow` works out of the box (`$0.00` inference). | **Ready (`$0.00`)** |

### Verified Tinker Vision Models (from live `get_server_capabilities()` + `models.json`)

| Tinker Model ID | Type / Size | Prefill / 1M | Cached Prefill / 1M | Sample / 1M | Recommended Renderer |
|---|---|---:|---:|---:|---|
| `thinkingmachines/Inkling-2-Mini:peft:65536:free` | Hybrid + Vision MoE (26.4B-A5.4B) | **$0.00** | **$0.00** | **$0.00** | `tml_v0` |
| `thinkingmachines/Inkling-2-Small` | Hybrid + Vision MoE (594B-A17B) | $0.30 | $0.03 | $1.00 | `tml_v0` |
| `Qwen/Qwen4-35B-A3B` | Hybrid + Vision MoE (35B-A3B) | $0.12 | $0.012 | $0.96 | `qwen4_high_reasoning` |
| `Qwen/Qwen3.8-27B` | Hybrid + Vision Dense (27B) | $0.50 | $0.10 | $3.50 | `qwen3_8` / cookbook |
| `deepseek-ai/DeepSeek-V4.1-Flash-1214:peft:262144` | Hybrid + Vision MoE (552B-A16B) | $0.35 | $0.035 | $1.40 | `deepseekv4_1` |
| `nvidia/NVIDIA-Nemotron-3.5-Super-VL-120B-A12B-BF16` | Hybrid + Vision MoE (120B-A12B) | $0.57 | $0.114 | $1.44 | — |
| `zai-org/GLM-5.3-Flash:peft:262144` | Reasoning + Vision MoE (320B-A18B) | $0.60 | $0.12 | $1.40 | `glm5_3_max_reasoning` |
| `moonshotai/Kimi-K2.6` / `Kimi-K3.1-Pro:peft:262144` | Vision MoE (1T-A32B / 2.8T-A104B) | $2.21 / $4.00 | $0.44 / $0.80 | $5.49 / $15.00 | — |

*(Note: `thinkingmachines/Inkling-2-Mini:peft:65536:free` is blocked as an RL policy trainer due to optimizer noise, **not** as a frozen inference-only judge! Evaluating it as a `$0.00` zero-cost judge baseline is completely safe.)*

---

## 3. Exact Cost Analysis on the 356 Owner Pairs (522 Calls) & 2,176-Call RL Horizon

### 3.1 Exact Measured Token Budget (`rubric_sol_low.json` + 512×512 PNGs)

Measured locally using the official `tml_v0` renderer (`tinker_cookbook` + `tml_renderers`, zero API calls) and cross-checked against archived `sol-judge-topoff` receipts (`prompt_tokens` mean 1,589 on 5-axis 1-img, 2,131 on 6-axis 2-img; `completion_tokens` mean 35.6 on 5-axis, 45.5 on 6-axis):

- **Generate / Fork** (`291` calls, 5-axis, 1× 512 px PNG): `1,510` text + `169` image + `1` = **`1,680` input tokens** (`~1,465` shared system prefix).
- **Improve** (`75` calls, 5-axis, 2× 512 px PNGs): `1,518` text + `338` image = **`1,856` input tokens** (`~1,465` shared system prefix).
- **Edit** (`156` calls, 6-axis, 2× 512 px PNGs): `1,660` text + `338` image = **`1,998` input tokens** (`~1,605` shared system prefix).
- **Exact 522-call totals:** **`939,768` total input tokens** (`1,800.3` tokens/call), of which **`783,500` (83.4%)** is the shared 5-axis or 6-axis system prompt (`156,268` uncached image + task tokens).
- **Output tokens by reasoning effort:**
  - `effort=0.0` / no-think (JSON only): **`40` tokens/call** (`20,880` tokens / 522 calls)
  - `effort=0.2` / low reasoning: **`150` tokens/call** (`78,300` tokens / 522 calls)
  - `effort=0.4` / medium reasoning: **`350` tokens/call** (`182,700` tokens / 522 calls)

*(Gemini models tokenize 512×512 images at 258 tokens instead of 169, adding `67,017` input tokens across 522 calls — `+$0.05` uncached on Gemini 3.7 Flash, `+$0.10` on Gemini 4 Hydrogen, `+$0.20` on Gemini 4 Neon. All OpenRouter models below support `structured_outputs` + `reasoning`.)*

### 3.2 Complete Candidate Cost Table (Exact USD)

| Candidate Model | Route | Pricing ($/1M: in / cache / out) | Mode (est. out tok) | **522 Calls (Uncached)** | **522 Calls (Cached)** | **2,176 Calls (Uncached)** | **2,176 Calls (Cached)** |
|---|---|---|---|---:|---:|---:|---:|
| **`Inkling-2-Mini` (free)** | Tinker | $0.00 / $0.00 / $0.00 | `e=0.0` / `0.2` / `0.4` | **$0.000** | **$0.000** | **$0.000** | **$0.000** |
| **`Inkling-2-Small`** | **OpenRouter** | **$0.15 / $0.03 / $0.50** | `e=0.0` (40) | **$0.151** | **$0.057** | **$0.631** | **$0.239** |
| **`Inkling-2-Small`** | **OpenRouter** | **$0.15 / $0.03 / $0.50** | `e=0.2` (150) | **$0.180** | **$0.086** | **$0.751** | **$0.359** |
| **`Inkling-2-Small`** | **OpenRouter** | **$0.15 / $0.03 / $0.50** | `e=0.4` (350) | **$0.232** | **$0.138** | **$0.968** | **$0.577** |
| `Inkling-2-Small` | Tinker | $0.30 / $0.03 / $1.00 | `e=0.0` (40) | $0.303 | $0.091 | $1.262 | $0.380 |
| `Inkling-2-Small` | Tinker | $0.30 / $0.03 / $1.00 | `e=0.2` (150) | $0.360 | $0.149 | $1.502 | $0.620 |
| `Inkling-2-Small` | Tinker | $0.30 / $0.03 / $1.00 | `e=0.4` (350) | $0.465 | $0.253 | $1.937 | $1.055 |
| **`Qwen4-35B-A3B`** | **OpenRouter** | **$0.02 / n/a / $0.15** | no-think / low | **$0.022 / $0.031** | **$0.022 / $0.031** | **$0.091 / $0.127** | **$0.091 / $0.127** |
| `Qwen4-35B-A3B` | Tinker | $0.12 / $0.012 / $0.96 | no-think / low | $0.133 / $0.188 | $0.048 / $0.103 | $0.554 / $0.783 | $0.201 / $0.431 |
| **`GLM-5.3-Flash`** | **OpenRouter** | **$0.042 / $0.041 / $0.184** | low (150) / med (350) | **$0.054 / $0.073** | **$0.053 / $0.072** | **$0.225 / $0.305** | **$0.221 / $0.301** |
| `GLM-5.3-Flash` | Tinker | $0.60 / $0.12 / $1.40 | low (150) / med (350) | $0.674 / $0.820 | $0.297 / $0.444 | $2.808 / $3.417 | $1.240 / $1.849 |
| **`DeepSeek-V4.1-Flash`** | **OpenRouter** | **$0.05 / $0.018 / $0.48** | no-think / low | **$0.057 / $0.085** | **$0.032 / $0.060** | **$0.238 / $0.353** | **$0.133 / $0.248** |
| `DeepSeek-V4.1-Flash-1214` | Tinker | $0.35 / $0.035 / $1.40 | no-think / low | $0.358 / $0.439 | $0.111 / $0.192 | $1.493 / $1.828 | $0.464 / $0.799 |
| **`Claude Haiku 5.5`** | **OpenRouter** | **$0.10 / $0.01 / $0.50** | no-think / low | **$0.104 / $0.133** | **$0.034 / $0.063** | **$0.435 / $0.555** | **$0.141 / $0.261** |
| **`Gemma-4-26B-A4B-IT`** | OpenRouter | $0.056 / $0.028 / $0.169 | no-think / low | $0.056 / $0.066 | $0.034 / $0.044 | $0.234 / $0.275 | $0.143 / $0.183 |
| **`Gemma-4-31B-IT`** | OpenRouter | $0.20 / n/a / $0.40 | no-think / low | $0.196 / $0.219 | $0.196 / $0.219 | $0.818 / $0.914 | $0.818 / $0.914 |
| **`Qwen3.8-27B`** | OpenRouter | $0.06 / $0.059 / $1.96 | no-think / low | $0.097 / $0.210 | $0.097 / $0.209 | $0.406 / $0.875 | $0.402 / $0.872 |
| **`Gemini 3.7 Flash`** | OpenRouter | $0.75 / $0.075 / $3.75 | no-think / low | $0.833 / $1.049 | $0.305 / $0.520 | $3.473 / $4.371 | $1.269 / $2.166 |
| **`Gemini 4 Hydrogen`** | OpenRouter | $1.50 / $0.075 / $7.50 | no-think / low | $1.667 / $2.097 | $0.550 / $0.981 | $6.947 / $8.742 | $2.294 / $4.089 |
| **`Gemini 4 Neon`** | OpenRouter | $3.00 / $0.15 / $15.00 | no-think / low | $3.334 / $4.195 | $1.101 / $1.962 | $13.89 / $17.49 | $4.588 / $8.178 |
| **`nace-ai/drex-max`** *(already run)* | OpenRouter Dec | Decisions API | 5/6-axis score | **$0.057** *(actual)* | — | **$0.236** *(actual)* | — |
| **Local SigLIP2 + BT/HL-Gauss RM** | Local M4 MPS | `$0.00` | frozen emb + head | **$0.000** | **$0.000** | **$0.000** | **$0.000** |

**Two crucial architectural findings from the pricing comparison:**
1. **OpenRouter beats Tinker by 2×–12× for inference-only judging** on the *exact same open-weight models* (`Inkling-2-Small`: `$0.15/$0.50` vs `$0.30/$1.00`; `Qwen4-35B-A3B`: `$0.02/$0.15` vs `$0.12/$0.96`; `GLM-5.3-Flash`: `$0.042/$0.184` vs `$0.60/$1.40`; `DeepSeek-V4.1-Flash`: `$0.05/$0.48` vs `$0.35/$1.40`) **AND** gives native `structured_outputs` (`json_schema` strict mode) matching `judge.py`'s `_sol_request()` protocol almost byte-for-byte!
2. **When Tinker `SamplingClient` IS uniquely valuable:**
   - **`Inkling-2-Mini:peft:65536:free` (`$0.00`)** — zero-cost smoke & baseline sweep across `effort=0.0, 0.2, 0.4`.
   - **Fine-tuning a dedicated VLM judge LoRA later** on Tinker (e.g., training a `Qwen4-35B-A3B` or `Inkling-2-Small` judge adapter on the 356 owner pairs + future owner votes), OR pulling continuous **expected-value logprob scores** via `topk_sample_logprobs` (eliminating JSON integer quantization noise!).

---

## 4. Assessment of Local Frozen VLM (SigLIP2 / Qwen-VL) + Bradley–Terry / HL-Gauss RM

- **Hardware:** Apple M4, 24 GiB unified memory — extracting `google/siglip2-so400m-patch14-384` embeddings on all 753 PNGs takes ~15 seconds at `$0.00`.
- **Prior failure mode (`2026-11-27-v2-reward-model/REPORT.md`):** The earlier 6-feature pixel-stat Bradley–Terry baseline scored only **65% (11/17)** vs Drex **88% (15/17)** because it had **zero semantic/prompt alignment**.
- **What a SigLIP2 RM can and cannot do on 356 pairs:**
  - Feature vector per context: `[e_res, e_res - e_orig (0 for Generate/Fork), cos(e_res, e_prompt), cos(e_res - e_orig, e_instr)]` → L2-regularized Bradley–Terry or HL-Gauss pairwise head.
  - **Mandatory anti-leakage protocol:** Because 63.5% of the 356 pairs are crabs (`8768`, `Nov24`, `groups`, `Nov17`) and `8785` has 42/43 edit wins, **never report in-sample accuracy**. Evaluate strictly via **Leave-One-Ballot-Out (LOBO)** and **prompt-grouped 5-fold CV**, and report `groups` GRPO z-score SNR + `A_best` on held-out groups only.
  - **Best role:** Not a standalone replacement for a reasoning VLM judge on novel Edit instructions, but a **`$0.00` fast pre-filter / hybrid ensemble feature** (e.g., `0.7 × VLM_judge + 0.3 × SigLIP2_BT` or `Drex + Inkling-2-Small` ensemble!).

---

## 5. Recommended `$1–$3` Non-Codex Judge Bake-Off Plan

### Why This Exact Lineup (~`$1.50`–`$2.50` Total Ceiling!)

We can benchmark **10 strong non-Codex arms** across all 522 contexts (356 owner pairs) for **under `$2.00` total** (uncached upper bound `~$2.15`, realistic cached spend **`~$1.10`**), plus a `$0.00` local SigLIP2 RM and `$0.00` `Inkling-2-Mini` baseline:

| Priority | Arm | Route | Effort / Mode | Est. 522-Call USD (Cache / Uncache) | Est. RL 2,176-Call USD (Cache) | Why Test It |
|---:|---|---|---|---:|---:|---|
| 0 | **`Inkling-2-Mini:peft:65536:free`** | Tinker | `e=0.0` & `e=0.2` | **$0.00 / $0.00** | **$0.00** | Free Tinker `SamplingClient` smoke + zero-cost baseline |
| 0 | **SigLIP2-SO400M + BT RM** (LOBO + 5-fold CV) | Local M4 | Frozen emb | **$0.00 / $0.00** | **$0.00** | Zero-cost semantic RM & ensemble ingredient |
| **1** | **`thinkingmachines/inkling-2-small`** | OpenRouter | `e=0.0` (no-think) | **$0.06 / $0.15** | **$0.24** | Top candidate! 594B-A17B MoE VL, same `0.24`/2,176 cost as Drex! |
| **2** | **`thinkingmachines/inkling-2-small`** | OpenRouter | `e=0.2` (low) | **$0.09 / $0.18** | **$0.36** | Tests whether brief reasoning lifts `groups` SNR toward Sol low (`+0.556`) |
| **3** | **`thinkingmachines/inkling-2-small`** | OpenRouter | `e=0.4` (med) | **$0.14 / $0.23** | **$0.58** | Tests the Sol low→high inversion hypothesis on Inkling-2-Small |
| **4** | **`anthropic/claude-haiku-5.5`** | OpenRouter | low (`150` tok) | **$0.06 / $0.13** | **$0.26** | Wildcard sleeper! Prior Haiku 4.5 hit 75% on Nov24; Haiku 5.5 is **10× cheaper** (`$0.10/$0.50/M`)! |
| **5** | **`qwen/qwen4-35b-a3b`** | OpenRouter | low (`150` tok) | **$0.03 / $0.03** | **$0.13** | Ultra-cheap (`$0.13`/2,176 calls — **2× cheaper than Drex!**), also trainable on Tinker |
| **6** | **`z-ai/glm-5.3-flash`** | OpenRouter | low (`150` tok) | **$0.05 / $0.05** | **$0.22** | Strong 320B-A18B multimodal reasoning MoE at Drex pricing |
| **7** | **`deepseek/deepseek-v4.1-flash`** | OpenRouter | low (`150` tok) | **$0.06 / $0.08** | **$0.25** | 552B-A16B native vision MoE at Drex pricing |
| **8** | **`google/gemini-3.7-flash`** | OpenRouter | no-think (`40` tok) | **$0.31 / $0.83** | **$1.27** | Fast frontier Google VLM with `rubric_sol_low` JSON (vs Gemini Decision `+0.186` SNR) |
| **9** *(opt.)* | **`google/gemini-4-hydrogen`** | OpenRouter | no-think (`40` tok) | **$0.55 / $1.67** | **$2.29** | Frontier Gemini 4 reference ceiling (half the price of Neon!) |

- **Core 7-arm bake-off (Arms 0–7, no Gemini 3.7/4):** **`$0.49` cached / `$0.85` uncached**!
- **Extended 8-arm bake-off (+ Gemini 3.7 Flash):** **`$0.80` cached / `$1.68` uncached**!
- **Full 9-arm bake-off (+ Gemini 4 Hydrogen ceiling):** **`$1.35` cached / `$3.35` uncached**! *(Add `gemini-4-neon` no-think only if Hydrogen clears `+0.50` SNR: `+$1.10` cached / `+$3.33` uncached.)*
- **Zero-cost bonus analysis after the sweep:** Evaluate **2-judge ensembles** (e.g., `z(Drex) + z(Inkling-2-Small)` or `z(Haiku-5.5) + z(Drex)`, total RL cost **`$0.48–$0.60` / 2,176 calls** — still 6× cheaper than Sol low!) on the 356 pairs and `groups` SNR for free!

---

## 6. Exact Step-by-Step Execution Plan (Ready to Run When Approved)

### Step 0 — Materialize `sol-judge-screen` Archive Locally (`$0.00`, offline)
`benchmark.py` requires `~/git/_artifacts/creative/sol-judge-screen/agent_notes/2026-11-30-sol-judge-screen/`, which is archived in git branch `research/sol-judge-screen` (`320d6f1f9`):
```bash
mkdir -p ~/git/_artifacts/creative/sol-judge-screen
git -C ~/git/creative archive 320d6f1f9 agent_notes/2026-11-30-sol-judge-screen \
  | tar -x -C ~/git/_artifacts/creative/sol-judge-screen
RAW=~/git/_artifacts/creative/sol-judge-screen/agent_notes/2026-11-30-sol-judge-screen/raw
for f in "$RAW"/batch-*.tar.zst; do zstd -dc "$f" | tar -xf - -C "$RAW"; done
```
Verify existing 356-pair readout reproduces cleanly offline:
```bash
cd ~/git/creative && PYTHONPATH=. uv run --no-project --with numpy --with pillow --with typing-extensions \
  python ~/git/_artifacts/creative/judge-drex-gemini-356/report.py
```

### Step 1 — Run Free Baselines First (`$0.00`)
1. **Local SigLIP2-SO400M + Bradley–Terry / HL-Gauss RM** on the 522 extracted PNGs (`~/git/_artifacts/creative/judge-non-codex-356/siglip2_rm.py`), reporting LOBO CV, 5-fold prompt-grouped CV, `groups` pair SNR, and `A_best`.
2. **`thinkingmachines/Inkling-2-Mini:peft:65536:free`** via Tinker `ServiceClient().create_sampling_client(base_model=...)` at `effort=0.0` and `effort=0.2` using verbatim `rubric_sol_low.json` (`$0.00`), verifying prompt construction, strict JSON parsing (`0` parse errors), and end-to-end SNR reporting before spending a single cent.

### Step 2 — 2-Context Preflight Smoke (`~$0.01`, hard cap `$0.05`)
Run 1 Generate + 1 Edit context per paid OpenRouter model (`inkling-2-small` at `e=0.0/0.2/0.4`, `claude-haiku-5.5`, `qwen4-35b-a3b`, `glm-5.3-flash`, `deepseek-v4.1-flash`, `gemini-3.7-flash`), checking:
- Exact `usage.cost` receipt (confirming cache hit rate and non-BYOK billing)
- Strict `json_schema` compliance (`0` parse errors, `0` refusals/blocks)
- Projected 522-call total `≤ $2.00` hard budget cap.

### Step 3 — Full 522-Context Sweep & Unified Scoring Readout (`~$0.80–$1.70`)
Run all approved arms concurrently (12 workers, same atomic `.sent`/`.json.gz`/`.row` receipt pattern as `judge-drex-gemini-356/benchmark.py`), then score every arm + top 2-judge ensembles on:
1. **Pooled accuracy (356)** & **Equal-ballot accuracy (9)**
2. **`groups` accuracy (110)** & **Top-1 winner (22 groups / 8 Generate)**
3. **Within-group GRPO z-score SNR (`groups`)**, **`A_best`**, **`A_worst`**, and **within-group SD** (with `floor=0.01` vs `0.05`)
4. **Parse errors, provider blocks, tie rate, and exact receipt USD / 2,176 calls**

**Go / No-Go Promotion Gate to Replace `Sol low` (`+0.556` SNR, `$3.65`/2,176) and `Drex` (`+0.325` SNR, `$0.24`/2,176):**
- **Promote single non-Codex judge** if it achieves **Pair GRPO SNR `≥ +0.45`**, **`A_best ≥ +0.35`**, **Pooled `≥ 70%`**, **`0` parse errors**, **`≤ 1` block**, at **`≤ $0.60` / 2,176 calls**.
- **Promote 2-judge ensemble** (e.g., `Drex + Inkling-2-Small` or `Drex + Haiku 5.5`) if the pair clears **Pair GRPO SNR `≥ +0.50`** at **`≤ $0.60` / 2,176 calls**.
- **Fallback:** Keep `nace-ai/drex-max` (`+0.325` SNR, `$0.24`/2,176) if no single or ensemble non-Codex arm beats `+0.40` SNR, and consider LoRA-finetuning `Qwen4-35B-A3B` / `Inkling-2-Small` on Tinker as a dedicated reward model.
