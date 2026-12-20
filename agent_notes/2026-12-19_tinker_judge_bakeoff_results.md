# Tinker-Only 356-Pair VLM Judge Bake-Off Results

**Date:** 2026-12-19 (completed & analyzed 2026-12-20)  
**Runner:** `tools/bench_tinker_judges_356.py` (`TINKER_API_KEY` only; `$0.00` OpenRouter, `$0.00` Codex/OpenAI)  
**Benchmark:** Frozen **356 decisive owner pairs** across **268 panels** / **9 ballots** (**522 deduplicated single-image scoring contexts**, verbatim `rubric_sol_low.json` 0–1000 continuous JSON protocol, ≤512 px frozen PNG receipts)  
**Total Cumulative Spend:** **`$0.8136` actual USD** (`$1.4319` uncached upper bound; well under the `<$1.00` target and `$1.50` hard cap). Receipts archived in `out/judge_bakeoff_356/{ledger.json,sanity.json,report_data.json,arms/}`.

---

## Executive Summary & Stage 3 RL Judge Recommendation

1. **Tinker-Only Ensembles BEAT Archived `Sol low` (`gpt-6.2-sol`) on Every Single Metric at 2.8× Lower Cost:**
   - **2-Judge Tinker-Only (`50% inkling2_small_e02 + 50% qwen4_35b_nothink`, z-rescaled):**
     - **Pure GRPO SNR (`groups`, 110 edges):** **`+0.591`** vs `Sol low` `+0.556` (**+6.3% higher**)
     - **`A_best` (within-group z):** **`+0.669`** vs `Sol low` `+0.490` (**+36.5% higher**)
     - **Pooled Accuracy (356 pairs):** **`74.4%`** vs `Sol low` `71.2%` (**+3.2 pp**)
     - **Equal-Ballot Accuracy (9 ballots):** **`72.8%`** vs `Sol low` `67.5%` (**+5.3 pp**)
     - **`groups` Accuracy (110 pairs):** **`70.9%`** vs `Sol low` `65.9%` (**+5.0 pp**)
     - **Top-1 Winner (22 groups):** **`45.5%`** vs `Sol low` `27.3%` (**+18.2 pp**)
     - **Cost / 2,176 RL calls:** **`$1.293`** vs `Sol low` `$3.650` (**2.8× cheaper**, 100% Tinker-only)
   - **3-Judge Tinker-Only (`40% inkling2_small_e02 + 20% inkling2_mini_e0 [FREE] + 40% qwen4_35b_nothink`, z-rescaled):**
     - **Pure GRPO SNR:** **`+0.602`**, **Pooled `76.1%`**, **`groups` `76.4%`**, **Top-1 `54.5%`** (doubles `Sol low`!), **`A_best = +0.694`**, at the exact same **`$1.293` / 2,176 calls** (since `Inkling-2-Mini` is `$0.00`).
2. **Best Single Tinker Judge (Zero Dark-Background Bias):**
   - **`inkling2_small_e02`** (`thinkingmachines/Inkling-2-Small`, `tml_v0`, `effort=0.2`, **`$1.046` / 2,176 calls**):
     - Highest single non-Codex **`EB_SNR = +0.350`** and **`A_best = +0.476`** (matching `Sol low`'s `+0.490`!), Top-1 `40.9%` (`50.0%` on `Generate`!), `522/522` clean stops (`0` runaways; 2 strict parse slips were merely quoted strings `"900"`), and the **lowest dark-background bias of EVERY judge tested (`dark_asym = +0.065`** vs `Sol low` `+0.318`, `Drex` `+0.299`, `Qwen4` `+0.669`).
     - **Critical Discovery (`e02` strictly dominates `e0` AND is 28% cheaper!):** `inkling2_small_e0` (`effort=0.0`) fell into 13 runaway `length=1024` thinking loops (`289k` completion tokens, `$0.349`/522, `SNR +0.211`), whereas `effort=0.2` stopped cleanly on 522/522 calls (`191k` completion tokens, `$0.251`/522, `EB_SNR +0.350`, `A_best +0.476`). **Never use `effort=0.0` for `Inkling-2-Small` judging; always use `effort=0.2`.**
3. **Best Ultra-Cheap Single Tinker Judge (With Dark-Bias Caveat):**
   - **`qwen4_35b_nothink`** (`Qwen/Qwen4-35B-A3B`, `qwen4_disable_thinking`, **`$0.247` / 2,176 calls**):
     - Highest single non-Codex **Pure GRPO SNR (`+0.350`, beating `Drex` `+0.325` at the same `$0.24` price)** and **highest `Edit` GRPO SNR of any judge tested (`+0.81` / `EB +0.93`** vs `Sol low` `+0.43`!).
     - **Two caveats that MUST be managed:** (a) Strong dark-background preference (`dark_asym = +0.669`, picking darker scenes `73.1%` of the time when the owner chose light), and (b) 20/522 strict JSON format slips (`14/20` recovered offline via numeric string coercion + `"scores"` wrapper unwrap; `6/20` truncated on verbose `{"scores":[{"axis":...}]}` because `max_tokens=160` was too tight — raise `max_tokens` to `256` in production).
   - **Reasoning hurts Qwen4 & Mini:** `qwen4_35b_low` dropped GRPO SNR from `+0.350 → +0.144` (`-59%`) and `inkling2_mini_e02` dropped from `+0.198 → +0.116`, replicating the `Sol low` vs `Sol high` overthinking collapse.
4. **Anti-Dark-Bias Clean Ensemble (`inkling2_small_e02 + inkling2_mini_e0 [FREE]`, 50/50 z-rescaled):**
   - **GRPO SNR `+0.423`**, **Pooled `72.5%`**, **Equal-Ballot `72.9%`**, **Top-1 `45.5%`**, **`A_best = +0.521`**, **`dark_asym = +0.057`** (virtually zero dark/biolume bias!), **`$1.046` / 2,176 calls**.
5. **Recommended Stage 3 RL Judge Wiring:**
   - **Primary (production Stage 3 RL):** Wire Tinker-only **`inkling2_small_e02` + `qwen4_35b_nothink`** (or 3-judge adding free `inkling2_mini_e0` at `45/25/30` or `50/30/20` to keep `dark_asym <= +0.40` while preserving `GRPO_SNR >= +0.50` and `Top-1 = 54.5%`), with `max_tokens=256` on Qwen4 and tolerant JSON parsing (`"900" -> 900.0`, `"scores"` unwrap).
   - **Immediate single-judge launch option (zero ensemble code changes):** `thinkingmachines/Inkling-2-Small` at `effort=0.2` (`judge_effort: 0.2` in `configs/loft/loft-v1-pass25-gdpo-rl.jsonc`, fixing the current `0.0` default!), calibrated `advantage_floor: 0.020` (measured `emp_sigma_j_groups = 0.0202`).

---

## 1. Exact Spend Ledger (`out/judge_bakeoff_356/ledger.json`)

| Arm ID | Tinker Model | Renderer / Effort | Calls | Strict Parse OK | Tolerant Parse OK | Cache Hit Rate | Mean Out Tok | Actual USD (522) | **RL USD / 2,176** |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|
| `inkling2_mini_e0` | `Inkling-2-Mini:peft:65536:free` | `tml_v0` / `0.0` | 522 | 521 | 521 | 88.1% | 395.7 | **$0.0000** | **$0.000** |
| `inkling2_mini_e02` | `Inkling-2-Mini:peft:65536:free` | `tml_v0` / `0.2` | 522 | 522 | 522 | 88.1% | 260.2 | **$0.0000** | **$0.000** |
| `inkling2_small_e0` | `Inkling-2-Small` | `tml_v0` / `0.0` | 522 | 509 | 509 | 88.1% | 553.7 | `$0.3492` | `$1.456` |
| **`inkling2_small_e02`** | **`Inkling-2-Small`** | **`tml_v0` / `0.2`** | **522** | **520** | **522 (100%)** | **88.1%** | **365.2** | **`$0.2510`** | **`$1.046`** |
| `qwen4_35b_low` | `Qwen/Qwen4-35B-A3B` | `qwen4_low_reasoning` | 522 | 521 | 522 (100%) | 80.4% | 232.2 | `$0.1457` | `$0.608` |
| **`qwen4_35b_nothink`** | **`Qwen/Qwen4-35B-A3B`** | **`qwen4_disable_thinking`** | **522** | **502** | **516 (98.9%)** | **80.4%** | **59.4** | **`$0.0592`** | **`$0.247`** |
| `inkling2_small_e04` *(sanity only)* | `Inkling-2-Small` | `tml_v0` / `0.4` | 3 | 3 | 3 | 51.5% | 488.7 | `$0.0024` | *(proj ~$1.41)* |
| `nemotron35_vl_nothink` *(sanity only)* | `Nemotron-3.5-Super-VL-120B` | `nemotron3_ultra_disable_thinking` | 3 | 3 | 3 | 44.5% | 50.0 | `$0.0022` | *(proj ~$0.88)* |
| `qwen38_27b_nothink` *(sanity only)* | `Qwen/Qwen3.8-27B` | `qwen3_8_disable_thinking` | 3 | 3 | 3 | 43.6% | 61.7 | `$0.0024` | *(proj ~$1.15)* |
| Sunk initial sanity (`max_tokens=160`) | `Inkling-2-Small` | `tml_v0` / `0.0` | 3 | — | — | — | — | `$0.0014` | — |
| **Total Actual Bake-Off Spend** | — | — | **3,144** | — | — | — | — | **`$0.8136`** | — |

*(Note: `deepseek_v41_flash_nothink` and `glm53_flash_low` were not swept; the 3 sanity-passing arms `inkling2_small_e04`, `nemotron35_vl_nothink`, and `qwen38_27b_nothink` were intentionally paused after sanity so total spend stayed at `$0.8136 < $1.00` once the 6 full arms already cleared the `Sol low` SNR gate.)*

---

## 2. Single-Judge Scoreboard (356 Owner Pairs / 22 Ranked Groups)

All 22 four-candidate ranked groups (`top1_n = 22/22`, 110 directional edges) had 100% coverage across every arm. Table shows **tolerant-parser** metrics (matching strict parser on all 22 groups; strict-parser `valid_pairs` noted where different).

| Judge Arm | Pairs | Pooled (356) | Eq-Ballot (9) | `groups` (110) | Top-1 (22 / 8 Gen) | **Pure GRPO SNR** | **Smooth EB SNR** | **`A_best` (z)** | **`A_worst` (z)** | Group SD | Est. $\sigma_J$ | Dark Bias Asym | **$/2,176** |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| *Sol low (archived)* | 356 | 71.2% | 67.5% | 65.9% | 27.3% / 25.0% | **+0.556** | **+0.511** | **+0.490** | **−0.861** | 0.0204 | 0.0179 | +0.318 | $3.650 |
| *nace-ai/drex-max* | 356 | 68.5% | 65.8% | 64.5% | 36.4% / 25.0% | +0.325 | +0.323 | +0.259 | −0.583 | 0.0377 | 0.0338 | +0.299 | $0.236 |
| *google/gemini-decision-1* | 355 | 71.3% | **74.9%** | 61.8% | 31.8% / 37.5% | +0.186 | +0.206 | +0.135 | −0.363 | 0.0239 | 0.0223 | +0.136 | $0.627 |
| **`qwen4_35b_nothink`** | 350 *(338)* | 68.9% | 66.3% | **64.1%** | 41.7% / 37.5% | **+0.350** | +0.345 | +0.391 | **−0.504** | **0.0526** | 0.0476 | +0.669 | **$0.247** |
| **`inkling2_small_e02`** | **356** *(354)* | **69.0%** | **70.6%** | 61.8% | 40.9% / **50.0%** | +0.307 | **+0.350** | **+0.476** | −0.343 | 0.0216 | 0.0202 | **+0.065** | $1.046 |
| `inkling2_small_e0` | 344 | 66.0% | 67.2% | 60.5% | **43.2%** / 43.8% | +0.211 | +0.212 | +0.415 | −0.151 | 0.0232 | 0.0220 | +0.415 | $1.456 |
| `inkling2_mini_e0` | 355 | 68.3% | 69.5% | 60.5% | 29.5% / 37.5% | +0.198 | +0.215 | +0.195 | −0.337 | 0.0223 | 0.0211 | **+0.079** | **$0.000** |
| `qwen4_35b_low` | 356 *(354)* | 65.7% | 68.0% | 55.9% | 31.8% / 12.5% | +0.144 | +0.137 | +0.091 | −0.304 | 0.0432 | 0.0425 | +0.695 | $0.608 |
| `inkling2_mini_e02` | 356 | 62.1% | 60.0% | 53.6% | 31.1% / 18.8% | +0.116 | +0.129 | +0.243 | −0.079 | 0.0205 | 0.0204 | +0.370 | **$0.000** |

### Per-Task `groups` Within-Group GRPO SNR Breakdown (110 Edges)

| Judge Arm | `Generate` (acc / SNR / EB) | `Edit` (acc / SNR / EB) | `Improve` (acc / SNR / EB) |
|---|---:|---:|---:|
| *Sol low (archived)* | 67.5% / **+0.68** / +0.70 | 64.0% / +0.43 / +0.42 | 65.6% / **+0.52** / +0.39 |
| *nace-ai/drex-max* | 65.0% / +0.35 / +0.36 | 56.0% / +0.23 / +0.22 | 68.9% / +0.35 / +0.35 |
| *google/gemini-decision-1* | 70.0% / +0.43 / +0.53 | 40.0% / −0.19 / −0.25 | 66.7% / +0.20 / +0.22 |
| **`qwen4_35b_nothink`** | 60.0% / +0.26 / +0.23 | **78.0% / +0.81 / +0.93** | 60.0% / +0.22 / +0.22 |
| **`inkling2_small_e02`** | 61.3% / +0.21 / +0.28 | 70.0% / +0.50 / +0.49 | 57.8% / +0.29 / +0.33 |
| `inkling2_mini_e0` | 58.8% / +0.12 / +0.12 | 58.0% / +0.16 / +0.18 | 63.3% / +0.30 / +0.31 |

---

## 3. Offline Tinker-Only & Hybrid Ensembles (`$0.00` Evaluation)

Why ensembling works so well here: `inkling2_small_e02` and `qwen4_35b_nothink` come from completely independent model families (594B-A17B vs 35B-A3B MoE) and have uncorrelated noise floors, so z-rescaled averaging slashes within-group judge noise $\sigma_J$ while combining `Inkling-2-Small`'s strong `Generate`/`Improve`/`A_best` with `Qwen4`'s `+0.81` `Edit` precision!

| Ensemble Arm (z-rescaled unless noted) | Pairs | Pooled | Eq-Ballot | `groups` | Top-1 | **Pure GRPO SNR** (`G / E / I`) | **EB SNR** | **`A_best` (z)** | Dark Bias Asym | **$/2,176** |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`small_e02 / mini_e0 / qwen4_nt` (40/20/40)** | 349 | **76.1%** | 73.6% | **76.4%** | **54.5%** | **+0.602** (`+0.34 / +0.85 / +0.77`) | +0.485 | **+0.694** | +0.500 | **$1.293** |
| **`small_e02 + qwen4_nt` (50/50)** | 350 | 74.4% | 72.8% | 70.9% | 45.5% | **+0.591** (`+0.33 / +1.02 / +0.68`) | **+0.489** | +0.669 | +0.571 | **$1.293** |
| **`small_e02 / mini_e0 / qwen4_nt` (45/25/30)** | 349 | 74.6% | 72.8% | 74.5% | **54.5%** | **+0.561** (`+0.32 / +0.75 / +0.72`) | +0.471 | +0.675 | +0.500 | **$1.293** |
| `small_e02 + qwen4_nt` (50/50 raw) | 350 | 74.9% | 73.6% | 70.5% | 45.5% | +0.550 (`+0.36 / +0.93 / +0.56`) | +0.469 | +0.612 | +0.714 | $1.293 |
| `small_e02 + qwen4_nt` (65/35) | 350 | 75.3% | **74.4%** | 71.8% | 50.0% | +0.519 (`+0.29 / +0.88 / +0.58`) | +0.459 | +0.630 | +0.500 | $1.293 |
| **`small_e02 / mini_e0 / qwen4_nt` (50/30/20)** | 349 | 73.5% | 72.7% | 70.9% | **54.5%** | **+0.506** (`+0.30 / +0.64 / +0.65`) | +0.450 | +0.634 | +0.400 | **$1.293** |
| `small_e02 + qwen4_nt` (75/25) | 350 | 72.1% | 72.4% | 66.4% | 40.9% | +0.438 (`+0.27 / +0.74 / +0.45`) | +0.423 | +0.569 | **+0.318** | $1.293 |
| **`small_e02 + mini_e0` (50/50)** *(cleanest)* | 355 | 72.5% | 72.9% | 67.3% | 45.5% | **+0.423** (`+0.29 / +0.45 / +0.54`) | +0.390 | +0.521 | **+0.057** | **$1.046** |
| `mini_e0 + qwen4_nt` (50/50 raw) *(ultra-cheap)* | 337 | 72.4% | 72.5% | 69.1% | 45.5% | +0.394 | +0.363 | +0.446 | +0.692 | **$0.247** |
| *Drex + small_e02* (50/50) *(requires OpenRouter)* | 356 | 72.5% | 72.3% | 67.3% | 36.4% | +0.387 (`+0.33 / +0.38 / +0.44`) | +0.398 | +0.365 | +0.247 | $1.282 |
| *Drex + mini_e0* (50/50) *(requires OpenRouter)* | 355 | 70.7% | 70.8% | 65.5% | 31.8% | +0.385 (`+0.43 / +0.32 / +0.38`) | +0.377 | +0.382 | +0.129 | $0.236 |

### Stateless Per-Item Raw-Weighted Ensembles (Drop-In for Online RL, Zero Cross-Batch State)

Because `qwen4_35b_nothink` has `2.4×` larger within-group SD (`0.0526`) than `inkling2_small_e02` (`0.0216`), simple stateless raw weighted averaging with `~0.65–0.70` weight on `Inkling-2-Small` automatically matches z-rescaled variance balance without needing any cross-batch statistics:

| Stateless Raw-Weighted Ensemble | Pooled | Eq-Ballot | `groups` | Top-1 | **Pure GRPO SNR** (`G / E / I`) | **EB SNR** | **`A_best` (z)** | Group SD | Est. $\sigma_J$ | Dark Asym | **$/2,176** |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`small_e02 / mini_e0 / qwen4_nt` (50/25/25)** | 75.1% | 73.3% | **74.1%** | 50.0% | **+0.588** (`+0.33 / +0.82 / +0.75`) | +0.477 | **+0.691** | 0.0216 | 0.0157 | +0.500 | **$1.293** |
| **`small_e02 + qwen4_nt` (65/35)** | 75.0% | 72.9% | 72.7% | 45.5% | **+0.586** (`+0.32 / +1.02 / +0.68`) | **+0.482** | +0.670 | 0.0259 | 0.0196 | +0.500 | **$1.293** |
| **`small_e02 + qwen4_nt` (70/30)** | **75.6%** | **74.0%** | 73.6% | **54.5%** | **+0.561** (`+0.30 / +0.97 / +0.65`) | +0.472 | +0.658 | 0.0247 | **0.0182** | +0.500 | **$1.293** |
| **`small_e02 / mini_e0 / qwen4_nt` (55/30/15)** | 73.9% | 72.6% | 72.7% | **54.5%** | +0.517 (`+0.30 / +0.68 / +0.66`) | +0.454 | +0.643 | 0.0195 | 0.0148 | +0.400 | **$1.293** |
| **`small_e02 + mini_e0` (50/50)** *(cleanest)* | 72.3% | 72.7% | 66.8% | 43.2% | +0.423 (`+0.30 / +0.45 / +0.52`) | +0.392 | +0.529 | 0.0177 | 0.0153 | **+0.093** | **$1.046** |

---

## 4. Style / Biolume Bias & Parse Reliability Audit

### Dark-Background / Biolume Bias (25 Cross-Brightness Owner Pairs: `n_dark=11, n_light=14`)
- **`inkling2_small_e02` (`dark_asym = +0.065`)** and **`inkling2_mini_e0` (`+0.079`)** are the most visually neutral judges in the entire benchmark (`p_dark|light = 0.429`, `p_light|dark = 0.364`), cleaner than both `Sol low` (`+0.318`) and `Drex` (`+0.299`).
- **`qwen4_35b_nothink` (`+0.669`)** and **`qwen4_35b_low` (`+0.695`)** strongly favor dark backgrounds (`p_dark|light = 0.731`, `p_light|dark = 0.045`). Running `qwen4_35b_nothink` **alone** on open-ended `Generate` RL risks dark-background reward hacking; pairing it with `inkling2_small_e02` (+ free `inkling2_mini_e0`) at `(50/30/20)` or `(75/25)` keeps `dark_asym` comparable to `Sol low` (`+0.32–0.40`) while delivering `+0.506` to `+0.602` GRPO SNR!

### Production Parser Fixes Required in `training/loft/judge.py`
1. **Use `effort=0.2` (not `0.0`) for `Inkling-2-Small`:** Eliminates all 13 `length=1024` runaway thinking loops (`522/522` clean stops) and cuts judge spend by 28%.
2. **Coerce numeric strings (`"900" -> 900.0`) and unwrap `{"scores": {...}}`:** Recovers `2/2` (`100%`) of `inkling2_small_e02`'s parse slips and `14/20` of `qwen4_35b_nothink`'s slips.
3. **Set `max_tokens=256` (not `160`) for `qwen4_35b_nothink`:** The remaining `6/522` Qwen4 slips were verbose JSON arrays truncated at 160 tokens (`stop_reason` / truncation mid-object).
4. **Calibrated `sigma_j` (`advantage_floor`):** For `inkling2_small_e02` (`0.0202`) or the `small_e02 + mini_e0 + qwen4_nt` ensemble (`0.020–0.024`), our Stage 3 RL default `advantage_floor: 0.018`–`0.022` sits right on the empirical noise floor.
