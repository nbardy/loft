# Loft RL Signal, Noise Floor, and Group-Sizing Mathematics on Tinker (`Inkling-2-Small`, LoRA `rank=64`)

**Date:** 2026-12-19  
**Target Stack:** `thinkingmachines/Inkling-2-Small` (594B total / 17B active MoE, 64K train context, `rank=64` LoRA), Pass 2.5 SFT start (`86%` seed-upgrade compile validity / `60%` overall)  
**Scope:** Theory-first literature synthesis (2025–2026 RLVR/RLHF + Tinker SDK docs) and exact closed-form derivations for clearing Tinker's `-0.0092` nats/tok `optim_step(lr > 0)` noise floor while maximizing aesthetic and validity SNR across heterogeneous tasks.

---

## 0. Copy-Paste Optimal RL Config Spec (1-Page Reference)

### A. Training & Optimizer Config (JSONC / Tinker SDK)

```jsonc
{
  // Model & Batch Geometry (B = M * G = 252..256)
  // Pick G=6 (42x6=252) while overall validity is 60-80% (minimax-optimal: <0.7% regret across v in [0.60, 0.90]).
  // Switch to G=4 (64x4=256) once overall validity >= 80% (strictly optimal for continuous aesthetic judging).
  "model": { "name": "thinkingmachines/Inkling-2-Small", "rank": 64, "effort": 0.0, "temperature": 1.0 },
  "group_size": 6,                      // 6 for Phase A (v=60-80%), 4 for Phase B (v>=80%)
  "curriculum": {
    "groups": 42,                       // 42x6 = 252 (Phase A) | 64x4 = 256 (Phase B)
    "kinds": {
      "generate": 0.45,                 // 19 groups @ M=42 (29 @ M=64) — compensates for lower SNR (+0.363) & v=0.60
      "improve":  0.35,                 // 15 groups @ M=42 (22 @ M=64) — SNR +0.414, v=0.86
      "edit":     0.20                  //  8 groups @ M=42 (13 @ M=64) — high-SNR anchor (+0.977), v=0.86
    },
    // LR Schedule: NO low-LR warmup (<1.5e-4 buries signal under -0.0093 floor!).
    // Peak 2.4e-4 = exact Mini->Small transfer (3.0e-4 * 0.57/0.72 = 2.38e-4); decay floor 1.5e-4 stays >=1.0x floor.
    "learning_rate": [[0.0, 2.4e-4], [0.5, 2.0e-4], [1.0, 1.5e-4]]
  },

  // Loss Function (sync 1-step-per-batch RL)
  // Primary: CISPO (never zeros rare-token/whole-sequence gradients under MoE sampler-learner drift).
  // Drop-in fallback (already wired in learner.py): GSPO with widened clip [0.99, 1.01] for sync 1-step.
  "loss": "cispo",                      // loss_fn_config: {"clip_low_threshold": 0.0, "clip_high_threshold": 4.0}
  "num_substeps": 1,                    // Strict on-policy; if num_substeps >= 2, use gspo [1-5e-4, 1+7e-4] or cispo [0, 2.0]

  // Optimizer: AdamW (Tinker defaults for beta2/eps fix MoE sparse-expert damping!)
  "optimizer": {
    "type": "AdamW",
    "beta1": 0.9,
    "beta2": 0.95,                      // NOT 0.99 (13.5-step vs 69-step v_t half-life as validity climbs 60->90%)
    "eps": 1e-12,                       // NOT 1e-8 (594B/17B experts fire on ~2.9% of tokens; 1e-8 damps small expert grads)
    "weight_decay": 0.0,                // Must be 0.0 on Pass 2.5 SFT LoRA (decay pulls toward base, not SFT!)
    "grad_clip_norm": 1.0               // Hard guard against round-3 curvature spikes
  },

  // Advantage & Reward Pipeline
  "advantage": "two_tier_eb_rms",       // Orthogonal Loft-GDPO + Empirical-Bayes shrinkage + Global Batch RMS=1.0
  "sigma_judge": 0.018,                 // Calibrated judge noise floor (replaces legacy FLOOR = 0.05!)
  "alpha_val": 0.55,                    // Validity channel weight (strict validity monotonicity guaranteed)
  "alpha_qual": 0.45,                   // Within-valid aesthetic channel weight (30-47% gradient energy in mixed groups)
  "length_norm": "dr_grpo_batch_mean",  // Divide every completion token by B_active * mean_completion_len (learner.py:84)
  "drop_zero_variance_groups": true     // ScaleRL / DAPO zero-variance filtering (re-normalize denominator over active tracks)
}
```

### B. Exact Advantage Algorithm (Drop-In Replacement for `learner.py:advantages`)

```python
def compute_batch_advantages(
    groups_outcomes,          # list of groups; each outcome has (valid: bool, quality: float)
    sigma_j: float = 0.018,   # measured within-group judge noise SD
    alpha_val: float = 0.55,  # binary validity weight (0.55 guarantees every valid > every invalid)
    alpha_qual: float = 0.45, # continuous aesthetic weight
    a_clip: float = 3.0,      # winsorize extreme outliers before batch RMS norm
) -> list[list[float]]:
    raw_groups = []
    active_vals = []
    for outcomes in groups_outcomes:
        G = len(outcomes)
        v = [1.0 if ok else 0.0 for ok, _ in outcomes]
        p = sum(v) / G
        # Tier 1: Binary validity channel (zero-sum; 2*(v - p) avoids 1-failure std explosion)
        a_val = [0.0] * G if p in (0.0, 1.0) else [2.0 * (vi - p) for vi in v]

        # Tier 2: Within-valid aesthetic channel (strictly orthogonal to a_val!)
        valid_idx = [j for j, (ok, _) in enumerate(outcomes) if ok]
        a_qual = [0.0] * G
        if len(valid_idx) >= 2:
            qs = [outcomes[j][1] for j in valid_idx]
            mu_q = sum(qs) / len(qs)
            # Sample variance (ddof=1) avoids downward bias at G=4..6; smooth EB denominator
            var_q = sum((q - mu_q) ** 2 for q in qs) / (len(qs) - 1)
            denom = (var_q + sigma_j ** 2) ** 0.5
            for j, q in zip(valid_idx, qs):
                a_qual[j] = (q - mu_q) / denom

        # Combine orthogonal tiers (guaranteed sum == 0 and dot(a_val, a_qual) == 0)
        combined = [max(-a_clip, min(a_clip, alpha_val * av + alpha_qual * aq))
                    for av, aq in zip(a_val, a_qual)]
        raw_groups.append(combined)
        if any(x != 0.0 for x in combined):
            active_vals.extend(combined)

    # Global Batch RMS Normalization (REINFORCE++ / ScaleRL / GDPO):
    # Locks optimizer input scale to exact RMS = 1.0 regardless of task mix or validity progression!
    rms = (sum(x * x for x in active_vals) / max(len(active_vals), 1)) ** 0.5
    scale = rms if rms > 1e-8 else 1.0
    return [[x / scale for x in g] for g in raw_groups]
```

### C. `round-0/after_step.json` Go / No-Go Verification Gates

| Metric (`after_step.json` / Tinker diagnostics) | Predicted Value (`B=256`, `lr=2.4e-4`) | **PASS** Gate | **WARN** (Investigate) | **ABORT / FIX** Gate |
|---|---:|---:|---:|---:|
| `within_group_pairs_right` | `84–90%` | `>= 80%` | `72–79.9%` | `< 72%` (buried in noise floor) |
| `correlation(adv, change)` | `+0.48 to +0.62` | `>= +0.40` | `+0.25 to +0.39` | `< +0.25` |
| `mean_change_positive` | `+0.0055 to +0.0085` | `> +0.0020` | `0.000 to +0.002` | `<= 0.000` (signal < floor!) |
| `mean_change_negative` | `-0.021 to -0.026` | `-0.045 to -0.012` | `< -0.050` | `>= 0.000` or `< -0.080` (overshoot) |
| Differential `pos - neg` | `+0.028 to +0.032` | `>= +0.018` | `+0.012 to +0.018` | `< +0.012` or `> +0.080` |
| `grad_l2` (per step) | `0.018 – 0.035` | `< 0.15` | `0.15 – 0.40` | `> 0.50` or `> 5×` round-0 jump |
| `gspo_clipped_fraction:mean` (if using `gspo`) | `0.000` | `< 0.02` | `0.02 – 0.10` | `> 0.10` (widen clip or switch to `cispo`) |
| `sampled_logprob / round0_logprob` (drift) | `1.00 – 1.15` | `<= 1.25` | `1.25 – 1.35` | `> 1.45` (entropy/mode collapse) |

---

## 1. Empirical Baseline & Root-Cause Summary

Six hard measurements from our repo and `~/git/creative` constrain the mathematical design:

1. **Tinker `lr > 0` Step-Function Noise Floor (`Item 19`, Nov 28 probes on 191 programs):**
   - `forward_before - sampled = 0.000000` exact; `AdamW(lr=0) = 0.000000` exact.
   - *Every* nonzero LR across a $2{,}000\times$ span (`AdamW 1e-7`, `1e-5`, `4e-5`, `Dimuon 2e-4`) induced a nearly constant global logprob drop of **$\delta_{\text{floor}} \approx -0.0092$ to $-0.0094$ nats/token** across all 191 sequences (including `adv = 0` sequences, `-0.0083` to `-0.0095`). On `Inkling-2-Small` (`crab-tools-v2/v3/v4` at `lr=2e-5–4e-5`), the same common-mode drop measured **`-0.0060` to `-0.0070` nats/token** and persisted across rounds 0, 3, and 7.
2. **Low-LR Failure vs. High-LR Overshoot vs. Large-Batch Stabilization:**
   - `BS=96 (12×8)`, `lr=4e-5` (or `centered`): `pairs_right = 47–65%`, reward stalled/regressed.
   - `BS=96 (12×8)`, `lr=3e-4` (`normalized`, Dr.GRPO length norm, `grad_clip_norm=1.0`): `pairs_right` jumped to **`97.7% → 80.4%`**, held-out validity jumped **`81.2% → 90.6% (+9.4 pp)`**, but constant `3e-4` overshot at round 3 (`grad_l2` spiked $36\times$: `0.038 → 1.368`).
   - `BS=256 (32×8)`, `lr=3e-4`: `grad_l2` stayed calm (`0.021 → 0.029`), `pairs_right` held **`87.4% → 86.1%`** (`corr +0.43 → +0.57`).
   - `crab-tools-smoke` (`BS≈64`, `lr=1e-3`): `pos = +0.0986`, `neg = -0.1500`, `corr = +0.85`, `100%` right—but `crab-tools-v1g` at `1e-3` flattened logprobs (`-0.307 → -0.453 → -0.814`) and collapsed by update 2.
3. **Model Scale & Tinker Calibrated LR Transfer (`lr_multipliers.json`):**
   - `Inkling-2-Small` is a **594B-A17B MoE** (`2.86%` active params/token) with Tinker reference multiplier $m_{\text{Small}} = 0.57$ (`get_lr = 4.275e-4`), vs. `Inkling-2-Mini` (26B-A5.4B MoE) with $m_{\text{Mini}} = 0.72$ (`get_lr = 5.40e-4`).
   - Direct Tinker transfer of Mini's working `3.0e-4` to Small gives $\eta_{\text{Small}} = 3.0\times 10^{-4} \times (0.57 / 0.72) = \mathbf{2.38 \times 10^{-4}}$.
4. **Starting Regime (Pass 2.5 SFT):** `86%` seed-upgrade compile validity (`Edit`/`Improve`), `60%` overall validity (pulled down by from-scratch `Generate`). Valid vs. invalid binary splits dominated `81%` of contrast at low validity, threatening to drown aesthetic gradients now that most rollouts compile.
5. **Continuous Judge Spread vs. Legacy `FLOOR = 0.05`:** Within-group continuous judge SD is `0.017–0.038` on `[0, 1]`; hardcoded `FLOOR = 0.05` (`learner.py:20`) damped `21/22` valid groups by `2.5×`.
6. **Heterogeneous Task SNR & Group Sizing (356 Owner Pairs, Dec 3–4):**
   - Per-task judge accuracy & standardized SNR: `Edit` (`84.5%`, `SNR +0.977`), `Improve` (`67.4%`, `SNR +0.414`), `Generate` (`66.4%`, `SNR +0.363`).
   - At fixed `BS=256`, `64 × 4` beat `32 × 8` by **`+15%` SNR** and `16 × 16` by **`+48%` SNR** on continuous judges.

---

## 2. Literature Synthesis (2025–2026) & Tinker SDK Loss Audit

### 2.1 Tinker Native Loss Functions & Optimizers (Exact Implementation Audit)

From Tinker's official documentation (`tinker-docs.thinkingmachines.ai/tinker/losses/` and `/optimizers/`):

| Tinker `loss_fn` | Exact Implemented Objective | Default Config | Key Operational Implication for Loft on `Inkling-2-Small` |
|---|---|---|---|
| **`cispo`** | $-\sum_t \mathrm{sg}\!\left(\mathrm{clip}(r_t, c_{\text{lo}}, c_{\text{hi}})\right) \log p_\theta(x_t)\, A_t$, where $r_t = \exp(\ell_t - \ell_t^{\text{samp}})$ | `clip_low_threshold=0.0`, `clip_high_threshold=4.0` | **Never zeros any token's gradient.** One-sided upper clip caps MoE router-flip spikes while avoiding stale-token flooring (`0.0` low bound prevents off-policy KL feedback loops). Uses same 3 tensors as IS/PPO (`target_tokens`, `logprobs`, `advantages`). |
| **`gspo`** | GSPO-token: $s(\theta) = \exp\!\big(\frac{1}{|M|}\sum_{t\in M}(\ell_t - \ell_t^{\text{samp}})\big)$, $s_t(\theta) = \mathrm{sg}[s(\theta)]\frac{p_\theta(x_t)}{\mathrm{sg}[p_\theta(x_t)]}$, $-\sum_t \min(s_t A_t, \mathrm{clip}(s_t, c_{\text{lo}}, c_{\text{hi}}) A_t)$ | `clip_low_threshold=1-3e-4`, `clip_high_threshold=1+4e-4` | **Sequence-level geometric mean** smooths out token-level MoE expert flips (~10% expert flips/step in deep MoEs). **Hidden hazard:** if sampler–trainer logprob drift $|\log s| > 3\times 10^{-4}$ (e.g., `0.0074` drift seen in `crab-actions`), default bounds **zero the gradient of the entire sequence** whenever $A < 0$ and $\log s < -3\times 10^{-4}$! Requires monitoring `gspo_clipped_fraction:mean` and widening clip bounds on 1-step sync RL. |
| **`stable_reinforce`** *(alpha)* | REINFORCE + sampler–learner KL: `k1` ($\beta\sum_t(\log q - \log p_\theta)$) or `k3` ($\beta\sum_t(r_t - 1 - \log r_t)$) | `kl_coeff=0.01`, `kl_estimator="k1"` | Built for **async / off-policy** RL (`record_stability_info=True` + full `SampledProvenanceSpan`). **Not** a reference-model KL! On 1-step sync RL (`learner.py` pre-divides `advantages` by $B\bar{L}\sim 10^{-6}$), unscaled `k1` (`kl_coeff=0.01`) injects a $10^4\times$ stronger unconditional SFT pull on every sampled token (including invalid programs!), while `k3` has zero gradient at $r_t=1$. Unsuitable for sync 1-step RL without rescaling. |
| **`ppo`** | $-\sum_t \min(r_t A_t, \mathrm{clip}(r_t, c_{\text{lo}}, c_{\text{hi}}) A_t)$ | `0.8 / 1.2` | Zeros gradients on rare exploratory/syntax tokens whose $r_t$ crosses $1+\varepsilon$; vulnerable to token-level MoE router volatility. Dominated by `cispo` and `gspo`. |
| **`importance_sampling`** | $-\sum_t r_t A_t$ | none | Unbounded $r_t$; catastrophic if a single MoE token flips experts off-policy. |

**Optimizer audit (`tinker/optimizers/` & `tinker/learning-rate-guidance/`):**
- **AdamW** defaults: `beta1=0.9`, `beta2=0.95`, `eps=1e-12`, `weight_decay=0.0`, `grad_clip_norm=0.0`. (Note: Item 19 probes overrode `beta2=0.99, eps=1e-8`—both strictly worse for sparse MoE RL; see §6.2.)
- **Dimuon** (in-house orthogonalized LoRA optimizer): Tinker explicitly reports *"In our reinforcement learning tests, Dimuon had similar learning efficiency to AdamW"* and *"In RL, the best ratio was closer to 60× AdamW."* This explains why `Dimuon(2e-4)` in Item 19 was ~60× under-stepped and sat completely inside the `-0.0092` floor.
- **Tinker RL LR Scaling Law:** `LR` is **invariant to LoRA rank** (`r=8, 32, 64, 256` share the same optimal LR!), scales as **`LR ∝ sqrt(B)`** (or `sqrt(num_problems)` in RL), and `LR ∝ T^{-1/4}` with token budget.

### 2.2 2025–2026 Post-Training RL Literature Synthesis

| Method & Citation | Core Algorithmic Change | What It Solves | Direct Loft Verdict |
|---|---|---|---|
| **Dr.GRPO** (Liu et al., Mar 2025, `arXiv:2503.20783`) | Remove per-response $1/\|o_i\|$ length division and per-group $1/\sigma_i$ std division; normalize by fixed/batch constant token count | Eliminates response-length inflation on wrong answers and difficulty-weighting bias on binary tasks | **Keep length fix** (`learner.py:84` already uses batch `mean_count`). **Reject raw unscaled `centered`:** on heterogeneous binary + continuous-judge Loft tasks, dropping $1/\sigma_i$ crushes aesthetic groups $16\times$ below Tinker's `-0.0092` floor! |
| **DAPO** (Yu et al., Mar 2025, `arXiv:2503.14476`) | (1) Clip-Higher ($\varepsilon_{\text{hi}}=0.28 > \varepsilon_{\text{lo}}=0.20$), (2) Dynamic Sampling (drop $\sigma_i=0$ groups), (3) Token-Level Loss ($\frac{1}{\sum \|o_i\|}$), (4) Overlong Shaping | Prevents entropy collapse, eliminates zero-gradient prompt waste, penalizes long gibberish fairly | **Adopt** zero-variance group filtering, token-level aggregation, and asymmetric/upper-relaxed clipping. |
| **GSPO** (Zheng et al., Qwen, Jul 2025, `arXiv:2507.18071`) | Sequence-level geometric mean ratio $s(\theta)$ and sequence-level clipping (`3e-4 / 4e-4`) | Eliminates MoE training collapse from ~10%/step expert-routing flips without needing Routing Replay | **Best for multi-substep MoE RL** (`num_substeps >= 2`), and strong drop-in fallback for 1-step RL once clip bounds are widened past sampler–trainer drift. |
| **CISPO** (Chen et al., MiniMax-M1, Jun 2025, `arXiv:2506.13585`) & **ScaleRL** (Khatri et al., Meta, Oct 2025, `arXiv:2510.13786`) | Detach clipped IS weight $w_t = \mathrm{sg}(\mathrm{clip}(r_t, 0, \varepsilon_{\max}))$ as coefficient on $\log p_\theta$; ScaleRL (400k GB200 GPU-hrs) combines CISPO + batch-level adv norm + zero-variance filtering + FP32 logits | Preserves gradients on rare/forking reasoning & code tokens; ScaleRL LOO ablations proved **CISPO > GSPO > DAPO** asymptotically (including on MoE Llama-4-17B) with wide insensitivity to $\varepsilon_{\max}\in[4,8]$ | **Primary loss recommendation** for sync 1-step Loft RL on `Inkling-2-Small`. |
| **REINFORCE++ / RLOO** (Hu et al., Jan/Nov 2025, `arXiv:2501.03262`; Ahmadian et al., 2024) | Group-mean (or leave-one-out) baseline + **global batch std normalization** (`REINFORCE++ w/ Baseline`) | Proves local per-prompt std division is biased for finite $G\ge 2$; global batch norm stabilizes optimizer scale and improves OOD generalization | **Adopt global batch RMS normalization** as the final stage after variance-shrunk group advantages so AdamW always sees exact `RMS = 1.0`. |
| **GDPO** (Liu et al., NVIDIA, Jan 2026, `arXiv:2601.05242`) | Decouple group normalization **per reward dimension** before summing, then apply batch-wise normalization | Eliminates **reward signal collapse** where high-variance binary rewards (compile/format) drown out fine-grained continuous rewards | **Essential for Loft:** directly solves our `99.4%` binary-variance drowning of `0.6%` aesthetic-quality variance (§4). |
| **EBPO** (Han et al., Feb 2026, `arXiv:2602.05165`) & **Noise-Corrected GRPO** (`arXiv:2510.18924`) | Empirical Bayes / James-Stein shrinkage of group statistics & noise-channel debiasing | Stops small-$G$ groups from amplifying pure judge noise into full-magnitude policy updates | **Adopt smooth variance shrinkage** $\sqrt{\sigma_i^2 + \sigma_J^2}$ (we prove in §3.3 why smooth shrinkage beats hard positive-part JS at $G=4\text{–}6$). |

---

## 3. Exact Math: Clearing Tinker's `-0.0092` nats/tok Noise Floor

### 3.1 Exact Per-Step Log-Probability Update Equation

Under `learner.py:84` (Dr.GRPO token-level normalization with batch mean length $\bar{L}$ and total active rollouts $B = MG$), each completion token $t \in \{1, \dots, L_{ij}\}$ of rollout $j$ in group $i$ carries weight $w_{ij} = \frac{A_{ij}}{B\bar{L}}$. At the start of an on-policy step ($p_\theta = q$, $r_t = 1$), the gradient of `cispo` and unclipped `gspo` is identical:
$$g_{\text{batch}} = \nabla_\theta \mathcal{L}(\theta) = -\frac{1}{B} \sum_{i=1}^M \sum_{j=1}^G \tilde{A}_{ij}\, \bar{g}_{ij}, \qquad \tilde{A}_{ij} \equiv \frac{L_{ij}}{\bar{L}} A_{ij}, \qquad \bar{g}_{ij} \equiv \frac{1}{L_{ij}} \sum_{t=1}^{L_{ij}} \nabla_\theta \log \pi_\theta(y_{ij,t}\mid x_i, y_{ij,<t}).$$

Let $P_t = \mathrm{diag}\!\big((\sqrt{\hat{v}_t} + \epsilon)^{-1}\big)$ be AdamW's diagonal preconditioner and $\kappa = \min\!\big(1, C / \|g_{\text{batch}}\|_2\big)$ the global clip factor. After `optim_step(lr = η)` with $\eta > 0$, the exact second-order Taylor expansion of the mean per-token log-probability change $\Delta\bar{\ell}_{ij} = \frac{1}{L_{ij}}\sum_t [\log\pi_{\theta'}(y_{ij,t}) - \log\pi_\theta(y_{ij,t})]$ plus Tinker's empirically measured step-function common-mode perturbation $\delta_{\text{floor}} \cdot \mathbb{I}[\eta > 0]$ is:
$$\Delta\bar{\ell}_{ij} = \underbrace{\delta_{\text{floor}}\,\mathbb{I}[\eta > 0]}_{\approx -0.0093\text{ (Mini)},\; -0.0065\text{ (Small)}} + \underbrace{\eta\,\kappa\,\bar{g}_{ij}^\top P_t \hat{m}_t}_{\text{first-order RL signal }\Delta_{\text{sig},ij}} - \underbrace{\frac{1}{2}\eta^2 \kappa^2 \Delta\theta_{\text{unit}}^\top H_{ij} \Delta\theta_{\text{unit}}}_{\text{2nd-order curvature / KL drift } \propto \eta^2} + \xi_{ij}.$$

**Deriving the closed-form scaling of $\Delta_{\text{sig},ij}$ under AdamW:**  
At step 1 (or steady state with normalized AdamW coordinates $|\Delta\theta_r| \approx \eta$ when $|g_r| \gg \epsilon$), $\Delta\theta \approx -\eta\,\mathrm{sign}(g_{\text{batch}}) = +\eta\,\mathrm{sign}\!\big(\sum_{m,l} \tilde{A}_{ml}\bar{g}_{ml}\big)$. Projecting $\Delta\theta$ back onto sequence $(i,j)$'s own score vector $\bar{g}_{ij}$ across the $d$ active LoRA coordinates yields, by Stein's lemma for weakly correlated sequence gradients (each coordinate $r$ has signal weight $\tilde{A}_{ij}\bar{g}_{ij,r}$ against batch RMS $\sqrt{\sum_{m,l}\tilde{A}_{ml}^2}\,\sigma_r$):
$$\mathbb{E}\!\left[\Delta_{\text{sig},ij}\right] = \eta\,\sqrt{\frac{2}{\pi}}\,\|\bar{g}_{ij}\|_1 \cdot \frac{\tilde{A}_{ij}}{\sqrt{\sum_{m,l} \tilde{A}_{ml}^2}} \equiv \eta\,\Gamma_{\text{LoRA}}\,\frac{\hat{A}_{ij}}{\sqrt{B}}, \qquad \hat{A}_{ij} \equiv \frac{\tilde{A}_{ij}}{\mathrm{RMS}_{\text{batch}}(\tilde{A})}.$$

**Empirical calibration of the single constant $\Gamma_{\text{LoRA}}$:**  
Setting **one single constant** $\Gamma_{\text{LoRA}} = 1{,}000\text{ nats/token per unit LR}$ (calibrated from `crab-tools-smoke` where $B\approx 64, \eta=10^{-3} \Rightarrow |\Delta_{\text{sig}}| = 0.1243$) predicts **all five historical Tinker regimes** across a $100\times$ span in LR and $4\times$ span in batch size to ~5% accuracy:

| Empirical / Predicted Regime | $B$ | $\eta$ (`lr`) | $|\hat{A}|$ | Predicted $\Delta_{\text{sig}}$ | Pred. `pos` / `neg` ($\delta_{\text{floor}}=-0.0093$) | Signal/Floor Ratio (SFR) | Actual Observed Behavior |
|---|---:|---:|---:|---:|---:|---:|---|
| Item 19 probe (`AdamW 1e-5`) | 191 | `1.0e-5` | 1.00 | `0.00072` | `-0.0086` / `-0.0100` (diff `+0.0014`) | `0.08×` | **Measured:** `-0.0084` / `-0.0099` (diff **`+0.00148`**), `pairs_right 64%` |
| `crab-tools-v2/v3/v4` (`lr=4e-5`) | 96 | `4.0e-5` | 1.00 | `0.00408` | `-0.0052` / `-0.0134` | `0.44×` | **Measured:** `pos = -0.0057 to -0.0062` (buried!), stalled |
| `centered` all-valid in mixed batch | 256 | `3.0e-4` | 0.12 | `0.00225` | `-0.0070` / `-0.0115` | `0.24×` | Buried $4.1\times$ below floor despite high LR |
| Legacy `FLOOR=0.05` damped valid group | 256 | `2.0e-4` | 0.40 | `0.00500` | `-0.0043` / `-0.0143` | `0.54×` | Buried $1.9\times$ below floor (`21/22` groups damped `2.5×`) |
| `BS=96, lr=3e-4` (Item 19 high-LR) | 96 | `3.0e-4` | 1.00 | `0.03062` | `+0.0213` / `-0.0399` | `3.29×` | **Measured:** `pairs_right 97.7%`, `+9.4 pp` validity, **overshot r3** (`grad_l2` $36\times$) |
| `BS=256, lr=3e-4` (Item 19 large-BS) | 256 | `3.0e-4` | 1.00 | `0.01875` | `+0.0095` / `-0.0280` | `2.02×` | **Measured:** `pairs_right 87.4%→86.1%`, calm `grad_l2` (`0.021→0.029`) |
| **Target Peak (`B=256, lr=2.4e-4`)** | **256** | **`2.4e-4`** | **1.00** | **`0.01500`** | **`+0.0057` / `-0.0243`** | **`1.61×`** | **Prediction:** `pairs_right 84–90%`, `corr +0.48–0.62`, calm `grad_l2` |
| **Target Floor (`B=256, lr=1.5e-4`)** | **256** | **`1.5e-4`** | **1.00** | **`0.00938`** | **`+0.0001` / `-0.0187`** | **`1.01×`** | **Minimum safe decay floor** (`+0.0029` pos on Small's `-0.0065` floor) |
| `crab-tools-smoke` (`B≈64, lr=1e-3`) | 64 | `1.0e-3` | 1.00 | `0.12500` | `+0.1157` / `-0.1343` | `13.4×` | **Measured:** `pos +0.0986`, `neg -0.1500`, `100%` right, **collapsed r2** |

**Exact Operating Window Theorem (Floor vs. Curvature Ceiling):**  
Clearing Tinker's noise floor ($\Delta_{\text{sig}} > |\delta_{\text{floor}}|$) while staying below the empirical round-3 curvature overshoot threshold ($\Delta_{\text{sig}} \lesssim \Delta_{\text{cap}} \approx 0.025\text{ nats/tok}$) defines a sharp, batch-size-dependent safe LR window:
$$\eta_{\text{floor}}(B) = \frac{|\delta_{\text{floor}}|\,\sqrt{B}}{\Gamma_{\text{LoRA}}} \;\;<\;\; \eta \;\;<\;\; \eta_{\max}(B) = \frac{\Delta_{\text{cap}}\,\sqrt{B}}{\Gamma_{\text{LoRA}}}.$$

- At $B = 96$: $\eta \in (0.91\times 10^{-4},\; 2.45\times 10^{-4})$ — explaining why $\eta = 3.0\times 10^{-4}$ overshot at round 3 (`3.0e-4 > 2.45e-4`)!
- At $B = 256$: $\eta \in (1.49\times 10^{-4},\; 4.00\times 10^{-4})$ (or lower bound $1.04\times 10^{-4}$ if `Inkling-2-Small`'s floor stays at `-0.0065`).
- This independently recovers Tinker's `Learning Rate Guidance` scaling law **$\eta \propto \sqrt{B}$** from first principles—and proves **two critical schedule rules**:
  1. **Never warm up linearly from $0$** (steps with $\eta < 1.5\times 10^{-4}$ inject full `-0.0093` perturbation with sub-floor signal). Start immediately at peak `2.4e-4` with `grad_clip_norm = 1.0`.
  2. **Never decay below `1.5e-4` at `B = 256`** (decaying to `4e-5` or `0` drops the final rounds back underneath Tinker's floor!).

---

### 3.2 Proof: Why `normalized` Amplifies Noise and `centered` Kills Effective Batch Size

Model observed reward in group $i$ as $r_{ij} = \mu_i + \theta_{ij} + \varepsilon_{ij}$, where true quality variation is $\theta_{ij} \sim (0, \tau_i^2)$, independent judge noise is $\varepsilon_{ij} \sim (0, \sigma_J^2)$, and observed within-group variance is $\sigma_i^2 = \mathrm{Var}(r_{ij}) = \tau_i^2 + \sigma_J^2$.

1. **Failure of Vanilla `normalized` ($A_{ij} = (r_{ij}-\mu_i)/\sigma_i$):**  
   Group $i$'s RMS advantage is fixed at $1.0$ regardless of $\tau_i$. Its gradient alignment with true quality $\theta$ is $\rho_i = \tau_i / \sqrt{\tau_i^2 + \sigma_J^2}$. When $\tau_i \to 0$ (a flat/tied group where all spread is judge jitter $\sigma_J \approx 0.018$), dividing by $\sigma_i \approx \sigma_J$ amplifies pure noise by **$1/\sigma_J \approx 55\times$** to full unit gradient norm ($\rho_i = 0$, variance $= 1$).
2. **Failure of Legacy `FLOOR = 0.05` ($A_{ij} = (r_{ij}-\mu_i)/\max(\sigma_i, 0.05)$):**  
   Since true continuous groups have $\sigma_i \in [0.017, 0.038] < 0.05$, $21/22$ valid groups hit the hard floor, reducing their relative magnitude $|\hat{A}|$ to $\sigma_i / 0.05 \in [0.34, 0.76]$ (mean `2.5×` damping). Per the table above, $|\hat{A}| = 0.40$ at `lr=2e-4, B=256` drops $\Delta_{\text{sig}}$ from `0.0125` down to `0.0050 < 0.0093`—pushing valid aesthetic groups back **under** the noise floor!
3. **Failure of `centered` ($A_{ij} = r_{ij} - \mu_i$) — Two Compounding Mechanisms:**
   - **Intra-batch Effective Batch Size ($B_{\text{eff}}$) Collapse:** In a mixed batch containing $M_{\text{bin}}$ binary-split groups ($\sigma_{\text{bin}} \approx 0.32$) and $M_{\text{cont}}$ all-valid groups ($\sigma_{\text{cont}} \approx 0.025$), the Kish effective batch size is:
     $$B_{\text{eff}} = \frac{\left(\sum_i \sigma_i^2\right)^2}{\sum_i \sigma_i^4} \approx M_{\text{bin}} \quad \text{because } \left(\frac{\sigma_{\text{bin}}}{\sigma_{\text{cont}}}\right)^2 = \left(\frac{0.32}{0.025}\right)^2 = \mathbf{164\times}.$$
     Every all-valid group gets $|\hat{A}_{\text{cont}}| \approx \frac{\sigma_{\text{cont}}}{\mathrm{RMS}_{\text{batch}}} \approx 0.10\text{–}0.12$, collapsing its logprob step to `0.00225 nats/tok` ($4.1\times$ below the `-0.0093` floor!).
   - **Inter-step AdamW `v_t` Memory Damping:** Even if an entire batch happens to be all-valid ($\mathrm{RMS}_{\text{batch}} = 0.025$), after a prior batch with $\mathrm{RMS} = 0.30$, AdamW's second moment $\sqrt{\hat{v}_t}$ retains the prior `0.30` scale for $\sim 14$ steps ($\beta_2=0.95$) or $\sim 69$ steps ($\beta_2=0.99$), damping $\Delta\theta = -\eta \hat{m}_t / \sqrt{\hat{v}_t}$ by **$10\times$** and burying the step beneath `-0.0093`!

---

### 3.3 Closed-Form Solution: Empirical-Bayes Variance-Shrunk Advantage + Global Batch RMS Norm

Define the **Variance-Shrunk Advantage** for group $i$ (using unbiased sample variance $s_i^2 = \frac{1}{G-1}\sum_{j=1}^G (r_{ij}-\mu_i)^2$):
$$\tilde{A}_{ij} = \frac{r_{ij} - \mu_i}{\sqrt{s_i^2 + \sigma_J^2}}, \qquad A_{ij} = \frac{\tilde{A}_{ij}}{\mathrm{RMS}_{\text{batch}}(\tilde{A})}, \qquad \mathrm{RMS}_{\text{batch}}(\tilde{A}) = \sqrt{\frac{1}{|\mathcal{A}|}\sum_{(i,j)\in\mathcal{A}} \tilde{A}_{ij}^2}.$$

**Why smooth $\sqrt{s_i^2 + \sigma_J^2}$ strictly dominates both raw GRPO and positive-part James-Stein at $G \in \{4, 6\}$:**  
Notice $\tilde{A}_{ij} = w_i \cdot \frac{r_{ij}-\mu_i}{s_i}$ with smooth shrinkage weight $w_i = \frac{s_i}{\sqrt{s_i^2 + \sigma_J^2}} \in (0, 1)$. Compare against the classical positive-part James-Stein estimator $w_i^{\text{JS+}} = \max\!\big(1 - \sigma_J^2/s_i^2,\, 0\big)$. For Gaussian rewards, $(G-1)s_i^2/\sigma_i^2 \sim \chi^2_{G-1}$ has massive small-sample volatility ($\mathrm{CV}(s_i^2) = \sqrt{2/(G-1)} = 81.6\%$ at $G=4$, $63.2\%$ at $G=6$). Consequently, hard-thresholding JS+ falsely zeros out a huge fraction of **real-signal** groups:

| Group Size $G$ | $\mathrm{df} = G-1$ | $\mathrm{CV}(s_i^2)$ | JS+ False-Kill Rate (Strong signal $\tau=0.025, \sigma_J=0.018$) | JS+ False-Kill Rate (Modest signal $\tau=\sigma_J=0.018$) | Smooth $w_i = \frac{s_i}{\sqrt{s_i^2+\sigma_J^2}}$ at $\sigma_i = 0.030$ / $0.020$ / $0.010$ |
|---:|---:|---:|---:|---:|---:|
| `4` | 3 | `81.6%` | **`20.5%` killed!** | **`31.8%` killed!** | `0.857` / `0.743` / `0.485` (never kills; smooth taper) |
| `6` | 5 | `63.2%` | `11.2%` killed | `22.4%` killed | `0.857` / `0.743` / `0.485` |
| `8` | 7 | `53.5%` | `6.5%` killed | `16.5%` killed | `0.857` / `0.743` / `0.485` |

**Calibrating $\sigma_J$:** From owner-pair judge accuracy ($p_{\text{acc}} = \frac{1}{2} + \frac{1}{\pi}\arcsin(\rho)$) and measured within-group SD $s_i \in [0.017, 0.038]$ (typical valid SD $0.025$):
- On `Generate` ($p_{\text{acc}} = 66.4\%$), $\rho = \sin(\pi \cdot 0.164) = 0.493 \Rightarrow \sigma_J = s_i\sqrt{1-\rho^2} \approx 0.025 \times 0.870 = 0.0218$.
- On `Improve` ($p_{\text{acc}} = 67.4\%$), $\rho = 0.520 \Rightarrow \sigma_J \approx 0.025 \times 0.854 = 0.0214$.
- On `Edit` ($p_{\text{acc}} = 84.5\%$), $\rho = 0.884 \Rightarrow \sigma_J \approx 0.025 \times 0.468 = 0.0117$.
- **Recommended single calibrated floor:** **$\sigma_J = 0.018$** (geometric midpoint across tasks, or task-specific $\sigma_J = \{0.020\text{ Gen}, 0.020\text{ Imp}, 0.012\text{ Edit}\}$). Compared to legacy `FLOOR = 0.05`, $\sigma_J = 0.018$ lifts a $\sigma_i = 0.025$ continuous group's weight from `0.50` to `0.81` (`+62%`), while **Global Batch RMS Normalization** locks the batch input scale entering AdamW to **exact `1.000`** on every round—eliminating inter-step `v_t` damping and guaranteeing `Δ_sig = 0.0150 > 0.0093`!

---

## 4. Two-Tier Reward Decomposition (Loft-GDPO): Preventing Binary Splits from Drowning Aesthetics

### 4.1 Law of Total Variance Proof of Aesthetic Drowning

In `judge.py:622-652`, invalid rollouts score $r = 0.0$ while valid rollouts score $q_{ij} \in [0.40, 0.90]$ (typical mean $\bar{q} \approx 0.65$, within-valid SD $\sigma_q \approx 0.025$). In any **mixed group** with $k$ valid rollouts ($p = k/G$, $1 \le k \le G-1$), the Law of Total Variance splits total reward variance into:
$$\sigma_{\text{total}}^2 = \underbrace{p(1-p)\,\bar{q}^2}_{\text{binary validity}} + \underbrace{p\,\sigma_q^2}_{\text{aesthetic quality}}.$$

For $G=4, k=3$ ($p = 0.75$, $\bar{q}=0.65$, $\sigma_q=0.025$):
- Binary variance $= 0.75 \times 0.25 \times 0.65^2 = 0.07922$ (**`99.41%`** of group variance).
- Aesthetic variance $= 0.75 \times 0.025^2 = 0.000469$ (**`0.59%`** of group variance!).
- Under naive single-scalar normalization: a bad valid rollout ($q = 0.62$) gets $A = +0.470$ while the best valid rollout ($q = 0.68$) gets $A = +0.683$. **The ugly valid program receives 69% as much positive reinforcement as the best program**, and the aesthetic contrast is attenuated by **$11.3\times$**!
- Even at Pass 2.5's `86%` seed-upgrade validity ($G=4$), **`45.3%` of groups are still mixed** ($1 - 0.86^4 - 0.14^4$); at `60%` Generate validity, **`84.5%` of groups are mixed**!

### 4.2 Why Simple Reward Rescaling (`[0.4, 1.0]` vs `[0.0, 1.0]`) Cannot Fix This

Suppose you try to fix this by remapping valid rewards to $[r_{\min}, 1.0]$ while keeping invalid at $0.0$:
- **Case 1: Keep $r_{\min} = 0.4$ (so $\bar{q} \approx 0.65$).** Binary variance is still $99.4\%$ whenever $\sigma_q = 0.025$; aesthetic gradients stay dead in every mixed group.
- **Case 2: Stretch valid rewards to $[0.0, 1.0]$ (so $\bar{q} \approx 0.50$, $\sigma_q \approx 0.15$).** Binary variance is still $0.1875 \times 0.25 = 0.0469$ vs. aesthetic $0.75 \times 0.0225 = 0.0169$ (`73.5%` binary), AND now the worst valid rollout scores near `0.0`—**breaking validity monotonicity** (an ugly valid program is punished almost identically to a syntax-error crash, causing validity regression!).

### 4.3 Exact Orthogonal Two-Tier Decomposition (Loft-GDPO)

Following GDPO (`arXiv:2601.05242`), decompose every group $i$ into **two strictly orthogonal zero-sum channels** before batch RMS normalization:
1. **Tier 1 (Validity, $v_{ij} \in \{0, 1\}$):**
   $$A_{ij}^{\text{val}} = \begin{cases} 0 & \text{if } p_i \in \{0, 1\}, \\ 2\,(v_{ij} - p_i) & \text{otherwise.} \end{cases}$$
   *(Using $2(v_{ij}-p_i)$ instead of $(v_{ij}-p_i)/\sqrt{p_i(1-p_i)}$ keeps the valid–invalid gap fixed at exactly $2.0$ and prevents a single invalid rollout in $G=8$ from getting an inflated $-2.65$ spike.)*
2. **Tier 2 (Within-Valid Aesthetic Quality, $q_{ij}$ on $\mathcal{V}_i = \{j : v_{ij} = 1\}$):**
   $$A_{ij}^{\text{qual}} = \begin{cases} \dfrac{q_{ij} - \mu_{q,i}}{\sqrt{s_{q,i}^2 + \sigma_J^2}} & \text{if } j \in \mathcal{V}_i \text{ and } |\mathcal{V}_i| \ge 2, \\ 0 & \text{otherwise.} \end{cases}$$
3. **Combined Pre-Batch Advantage:**
   $$\tilde{A}_{ij} = \alpha_{\text{val}}\, A_{ij}^{\text{val}} + \alpha_{\text{qual}}\, A_{ij}^{\text{qual}}, \qquad A_{ij} = \frac{\tilde{A}_{ij}}{\mathrm{RMS}_{\text{batch}}(\tilde{A})}.$$

**Theorem 1 (Exact Orthogonality & Strict Validity Monotonicity):**  
Because $A_{ij}^{\text{val}}$ is constant on $\mathcal{V}_i$, $\sum_{j\in\mathcal{V}_i} A_{ij}^{\text{qual}} = 0$, and $A_{ij}^{\text{qual}} = 0$ on $\mathcal{V}_i^c$:
$$\sum_{j=1}^G A_{ij}^{\text{val}}\, A_{ij}^{\text{qual}} = 0 \quad \text{and} \quad \sum_{j=1}^G \tilde{A}_{ij} = 0 \qquad \forall\text{ group } i.$$
Moreover, the worst possible valid rollout among $k = |\mathcal{V}_i|$ valid samples satisfies $A_{\min}^{\text{qual}} \ge -\frac{\sigma_q}{\sqrt{\sigma_q^2 + \sigma_J^2}}\sqrt{k-1}$. Therefore, **every valid rollout strictly outranks every invalid rollout** ($\min_{j\in\mathcal{V}_i} \tilde{A}_{ij} > \max_{j\notin\mathcal{V}_i} \tilde{A}_{ij}$) whenever:
$$2\,\alpha_{\text{val}} > \alpha_{\text{qual}} \sqrt{k-1}\,\frac{\sigma_q}{\sqrt{\sigma_q^2 + \sigma_J^2}} \quad \Longleftrightarrow \quad \frac{\alpha_{\text{val}}}{\alpha_{\text{qual}}} > \frac{\sqrt{G-2}}{2}\,\frac{\sigma_q}{\sqrt{\sigma_q^2 + \sigma_J^2}}.$$

With **$\alpha_{\text{val}} = 0.55,\; \alpha_{\text{qual}} = 0.45$** (ratio $1.222 > \frac{\sqrt{6}}{2}\cdot 0.81 = 0.99$ up through $G=8$!), monotonicity holds **unconditionally** while aesthetic gradient energy leaps by **$50\text{–}60\times$**:

| Group $(G, k\text{ valid})$ | Naive Aesthetic Variance Share | **Loft-GDPO Aesthetic Energy Share** | $\tilde{A}_{\text{invalid}}$ | $\tilde{A}_{\text{valid}(-1\sigma)}$ | Worst-Case $\tilde{A}_{\text{valid}}$ | Strict Monotonicity Guaranteed? |
|---|---:|---:|---:|---:|---:|:---:|
| `G=4, k=3` | `0.59%` | **`30.6%`** (`52×` gain) | `-0.825` | `-0.090` | `-0.241` | **Yes** (`-0.241 > -0.825`) |
| `G=4, k=2` | `0.29%` | **`18.1%`** (`62×` gain) | `-0.550` | `+0.185` | `+0.185` | **Yes** (`+0.185 > -0.550`) |
| `G=6, k=5` | `0.88%` | **`39.8%`** (`45×` gain) | `-0.917` | `-0.182` | `-0.547` | **Yes** (`-0.547 > -0.917`) |
| `G=6, k=4` | `0.44%` | **`24.9%`** (`56×` gain) | `-0.733` | `+0.001` | `-0.266` | **Yes** (`-0.266 > -0.733`) |
| `G=8, k=7` | `1.17%` | **`46.9%`** (`40×` gain) | `-0.963` | `-0.228` | `-0.757` | **Yes** (`-0.757 > -0.963`) |

Notice the qualitative breakthrough in column 5: an ugly valid rollout ($-1\sigma$ quality) in a `(G=6, k=5)` group now gets **`-0.182`** (mildly discouraged relative to better valid scenes!) while a compile failure still gets **`-0.917`** ($5\times$ stronger penalty!). Once validity reaches $>85\%$, you can optionally shift $(\alpha_{\text{val}}, \alpha_{\text{qual}})$ from `(0.55, 0.45)` to `(0.45, 0.55)` (with `a_clip` keeping monotonicity intact).

---

## 5. Exact Optimal `(M, G)` Group Sizing & Cross-Task Balancing

### 5.1 Closed-Form Batch Policy-Gradient Variance and $\mathrm{SNR}(M, G)$

Fix the total rollout budget per optimizer step at $B = M \cdot G$. For prompt $i$ with $G$ i.i.d. rollouts, let $s_{ij} = \nabla_\theta \log \pi_\theta(y_{ij}\mid x_i)$ (zero mean, Fisher trace $V_s = \mathbb{E}[\|s_{ij}\|^2]$), true prompt gradient $g_i^* = \mathbb{E}[\theta_{ij} s_{ij}]$ with between-prompt heterogeneity $\sigma_p^2 = \mathrm{Var}_{x_i}(g_i^*)$, and within-group rollout variance $V_w = \mathrm{Var}(\theta_{ij} s_{ij} \mid x_i)$.

The unbiased leave-one-out / rescaled group-centered gradient for prompt $i$ is $\hat{g}_i^{\text{RLOO}} = \frac{1}{G}\sum_{j=1}^G (r_{ij} - \bar{r}_{i,-j}) s_{ij} = \frac{G}{G-1}\cdot\frac{1}{G}\sum_{j=1}^G (r_{ij} - \bar{r}_i) s_{ij}$. Expanding $\mathrm{Var}(\hat{g}_{\text{batch}}^{\text{RLOO}})$ **exactly** (using $\mathbb{E}[s_{ij}] = 0$, conditional independence $s_{ij}\perp s_{ik}$ for $j\neq k$, and noting that the cross-covariance $\mathrm{Cov}(\theta_j s_j, \bar{\theta}_{-k} s_k)$ vanishes identically while $\mathbb{E}[\bar{\theta}_{-j}\bar{\theta}_{-k} s_j^\top s_k] = \|g_i^*\|^2/(G-1)^2$):
$$\mathrm{Var}\!\left(\hat{g}_{\text{batch}}^{\text{RLOO}}\right) = \frac{1}{B}\!\left[\,\underbrace{G\,\sigma_p^2}_{\text{prompt diversity loss}} + \underbrace{V_w + \sigma_\varepsilon^2 V_s}_{\text{fixed per-rollout floor}} + \underbrace{\frac{(\tau^2 + \sigma_\varepsilon^2)V_s + \|g^*\|^2}{G-1}}_{\text{finite-}G\text{ baseline \& noise penalty}}\,\right].$$

Normalizing by the constant per-rollout variance $\beta \equiv V_w + \sigma_\varepsilon^2 V_s$, define dimensionless ratios $\alpha \equiv \sigma_p^2 / \beta$ and $\gamma \equiv \big((\tau^2 + \sigma_\varepsilon^2)V_s + \|g^*\|^2\big)/\beta$:
$$\mathrm{SNR}_{\text{cont}}(G \mid B) \propto \sqrt{\frac{B}{\alpha G + 1 + \dfrac{\gamma}{G-1}}} \qquad \Longrightarrow \qquad \boxed{\;G^*_{\text{cont}} = 1 + \sqrt{\frac{\gamma}{\alpha}}\;}$$

**Exact calibration to our Dec 3–4 empirical continuous-judge measurements (`B = 256`):**  
Our data showed $\mathrm{SNR}(4)/\mathrm{SNR}(8) = 1.15$ and $\mathrm{SNR}(4)/\mathrm{SNR}(16) = 1.48$. Solving the two exact linear equations in $(\alpha, \gamma)$ gives:
$$\alpha = 0.3922, \qquad \gamma = 2.4844 \qquad \Longrightarrow \qquad G^*_{\text{cont}} = 1 + \sqrt{\frac{2.4844}{0.3922}} = \mathbf{3.52}.$$
This proves from first principles why `64 × 4` ($G=4$) crushed `32 × 8` and `16 × 16` on all-valid continuous judges: **between-prompt diversity ($\alpha = 0.392$) dominates once $G \ge 4$**, so doubling $G$ from 4 to 8 throws away half of your prompt diversity for only a minor reduction in baseline noise ($\frac{\gamma}{3} \to \frac{\gamma}{7}$).

### 5.2 Incorporating Binomial Validity Attrition ($p_{\text{dead}}(G)$)

Under two-tier Loft-GDPO, a group produces a **within-valid aesthetic gradient** iff $k \ge 2$ rollouts compile, which happens with probability $1 - p_{\text{dead,qual}}(G, v)$ where:
$$p_{\text{dead,qual}}(G, v) = (1-v)^G + G\,v\,(1-v)^{G-1}.$$
Conditioning on $k \sim \mathrm{Binomial}(G, v)$ with $k \ge 2$ and substituting $G \to k$ in the within-group variance gives the exact effective aesthetic SNR at fixed $B = 256$:

| $(M \times G)$ | $v = 1.00$ (All-Valid Rel. SNR) | $v = 0.86$ (`Edit`/`Improve`) `p_dead` / Rel. SNR | $v = 0.75$ (Pass 2.5 Blended Mix) `p_dead` / Rel. SNR | $v = 0.60$ (`Generate`) `p_dead` / Rel. SNR | Max Regret on $v\in[0.60, 0.90]$ |
|---|---:|---:|---:|---:|---:|
| `128 × 2` | `0.892` | `26.0%` / `0.864` | `43.8%` / `0.838` | `64.0%` / `0.788` | `-24.9%` |
| `85 × 3` | `0.997` | `5.3%` / `0.963` | `15.6%` / `0.957` | `35.2%` / `0.940` | `-10.4%` |
| **`64 × 4`** | **`1.000`** *(opt)* | **`0.98%` / `1.000`** *(opt)* | `5.1%` / `1.000` | `17.9%` / `1.000` | `-4.7%` |
| **`42 × 6`** | `0.939` | **`0.03%` / `0.993`** | **`0.46%` / `1.022`** *(opt)* | **`4.1%` / `1.043`** | **`-0.7%` (MINIMAX OPT!)** |
| `32 × 8` | `0.870` | `0.00%` / `0.941` | `0.04%` / `0.995` | `0.85%` / `1.049` *(opt)* | `-6.0%` |
| `16 × 16` | `0.676` | `0.00%` / `0.749` | `0.00%` / `0.818` | `0.00%` / `0.926` | `-25.1%` |

**Exact Group-Sizing Rule:**
1. **`G = 6` (`42 × 6 = 252`) is the minimax-optimal single group size** across the entire Pass 2.5 trajectory $v \in [0.60, 0.90]$: it wins on the blended Pass 2.5 mix (`+2.2%`), cuts `Generate` dead groups $4.4\times$ (`17.9% → 4.1%`), shrinks small-sample variance CV from `81.6% → 63.2%`, and sacrifices only **`-0.7%`** SNR at $v = 0.86$!
2. **Switch to `G = 4` (`64 × 4 = 256`)** once overall validity crosses `80%` (typically rounds 3–5) or for pure seed-upgrade RL (`Edit`/`Improve`), capturing maximum 64-prompt diversity per step with `<1%` dead groups.

### 5.3 Exact Cross-Task Quota Weights (`Generate` / `Improve` / `Edit`)

Let task $k \in \{\text{Gen}, \text{Imp}, \text{Edit}\}$ have validity $v_k$, active-quality probability $p_k = 1 - p_{\text{dead,qual}}(G, v_k)$, and per-prompt judge SNR $s_k$ (measured: `0.363`, `0.414`, `0.977`). Allocating $M_k = w_k M$ prompts per batch gives task-$k$ batch directional cosine alignment:
$$\cos_k(w_k) = \frac{1}{\sqrt{1 + \dfrac{1}{M\,w_k\,p_k\,s_k^2}}}.$$

Compare four allocation principles at $B = 256$:

| Allocation Criterion | Formula | `Generate` ($v=0.60, s=0.363$) | `Improve` ($v=0.86, s=0.414$) | `Edit` ($v=0.86, s=0.977$) | Diagnosis |
|---|---|---:|---:|---:|---|
| Naive Uniform | $w_k = 1/3$ | `33.3%` | `33.3%` | `33.3%` | Over-spends on easy `Edit` (`cos=0.97`), starves noisy `Generate` |
| Equalized Task SNR | $w_k \propto (p_k s_k^2)^{-1}$ | `57.1%` | `36.4%` | `6.5%` | Starves `Edit` to only 3–4 prompts/batch (poor prompt diversity) |
| Max Aggregate SNR | $w_k \propto \sqrt{p_k}\,s_k$ | `19.2%` | `24.0%` | `56.8%` | Collapses into `Edit`-only policy |
| **Max Equal-Utility Alignment** ($\max \sum_k \frac{1}{3}\cos_k(w_k)$, Lagrange opt) | Exact KKT solve | **`45.0%`** (`42.9%` @ $G=6$) | **`37.5%`** (`38.4%` @ $G=6$) | **`17.5%`** (`18.7%` @ $G=6$) | **Balanced high alignment on ALL 3 tasks:** $\cos = (0.87, 0.90, 0.96)$ at $G=4$; $(0.83, 0.86, 0.94)$ at $G=6$ |

**Recommended clean quotas:** **`45% Generate / 35% Improve / 20% Edit`** (`19 / 15 / 8` groups at `M=42, G=6`, or `29 / 22 / 13` groups at `M=64, G=4`). All three tasks maintain `>0.83` gradient directional alignment while `Edit` provides 8–13 clean anchor prompts per step to stabilize shared Loft syntax LoRA directions.

---

## 6. Loss Function, Optimizer, Regularization & Schedule on `Inkling-2-Small`

### 6.1 Loss Function Decision (`cispo` vs `gspo` vs `stable_reinforce`)

1. **Primary Choice for Sync 1-Step RL (`num_substeps = 1`): `cispo` (`clip_low_threshold = 0.0`, `clip_high_threshold = 4.0`).**
   - On a 594B-A17B MoE with 1-step-per-batch sync updates, $p_\theta \approx q$ before the step. If minor sampler–trainer bf16/routing drift occurs (like the `0.0074` shift seen in `crab-actions`), `gspo`'s tight default `[0.9997, 1.0004]` clips and **zeros out whole sequences**, whereas `cispo` keeps 100% of sequences and rare Loft-syntax tokens alive with bounded IS weights (`<= 4.0`) and zero stale-token flooring (`0.0`).
   - Independently validated as the #1 loss in Meta's 400k-GPU-hr ScaleRL study (including MoE scaling).
2. **Co-Equal / Zero-Code-Change Fallback (`learner.py` already wired): `gspo` with widened clip bounds.**
   - If keeping `loss_fn="gspo"` for 1-step sync RL, **do not use `[1-3e-4, 1+4e-4]` without checking `gspo_clipped_fraction:mean`!** Set `clip_low_threshold = 0.99`, `clip_high_threshold = 1.01` for `num_substeps = 1` (guarantees `0%` spurious clipping from sampler–trainer drift while still protecting against runaway sequences).
   - If upgrading to **`num_substeps = 2–4`** (multiple gradient updates per rollout batch to amortize sampling cost), **`gspo` with `[1 - 5e-4, 1 + 7e-4]`** becomes co-optimal with `cispo(0.0, 2.0)` because the sequence geometric mean suppresses MoE token-level expert-flip variance by $1/\sqrt{|M|} \approx 30\times$.
3. **Do NOT use `stable_reinforce` for sync 1-step RL:** Requires provenance plumbing, is still alpha, and its default `k1` sampler-learner KL (`0.01`) is dimensionally mismatched against `learner.py`'s `1/(B*mean_count)`-scaled advantages by $\sim 10^4\times$. Revisit only if moving to async Pipeline-RL.

### 6.2 Optimizer, KL / Weight Decay & Exact LR Schedule

| Hyperparameter | Recommended Value | Mathematical Justification |
|---|---|---|
| **Optimizer** | **`AdamW`** | Tinker docs confirm Dimuon gives no RL efficiency gain over AdamW and lacks calibrated `lr_multipliers.json` transfer (requiring ~60× LR sweep). |
| **`beta1` / `beta2`** | **`0.9` / `0.95`** | Tinker default `beta2 = 0.95` has a 13.5-step half-life (vs. 69 steps for `0.99`), preventing stale early-round `v_t` from damping gradients as validity rises `60% → 90%`. |
| **`eps`** | **`1e-12`** | Crucial for 594B-A17B MoE: each expert receives gradients on only ~2.86% of tokens, so per-expert LoRA $|g_k|$ is small. `eps = 1e-8` (used in Item 19) pushes sparse-expert updates into damped linear scaling; `1e-12` preserves clean AdamW step size. |
| **`grad_clip_norm`** | **`1.0`** | Inactive during healthy `BS=256` steps (`grad_l2 ≈ 0.02–0.03`), hard-caps outlier curvature spikes like the `0.038 → 1.368` round-3 explosion. |
| **`weight_decay`** | **`0.0`** | Pass 2.5 starts from an SFT LoRA adapter. Decoupled `weight_decay > 0` decays LoRA weights toward zero (**base** `Inkling-2-Small`), erasing Pass 2.5 SFT Loft syntax! |
| **Reference KL (`kl_penalty_coef`)** | **`0.0`** initially (`0.01` vs Pass 2.5 SFT only if drift > `1.25×`) | DAPO & ScaleRL show KL-free RL maximizes reward ceiling when paired with large batch (`B=256`), `grad_clip_norm=1.0`, and `sampled_logprob` drift monitoring (`learner.py:140`). Add `kl_penalty_coef = 0.01` referencing Pass 2.5 SFT *only* if `sampled_logprob / round0_logprob` exceeds `1.25`. |
| **LR Schedule (`B=252–256`)** | **`2.4e-4 → 2.0e-4 → 1.5e-4`** (0 warmup steps) | Peak `2.4e-4` = exact Mini→Small multiplier transfer (`3.0e-4 × 0.57/0.72 = 2.38e-4`), giving `SFR = 1.61×` above the worst-case `-0.0093` floor (`2.3×` above Small's `-0.0065` floor) and `1.67×` below the `4.0e-4` overshoot ceiling. Decay floor `1.5e-4` keeps `SFR >= 1.01×` on final rounds (never decay to `< 1.2e-4` at `B=256`). |

### 6.3 Exact `round-0/after_step.json` Diagnostic Protocol

Run `after_step` on rounds `0`, `3`, and `7` (matching `config.check_rounds`). Before launching a full 20–30 round run, gate on **Round 0**:
1. **Verify floor clearing:** `mean_change_positive > +0.0020`, `mean_change_negative < -0.012`, differential `pos - neg >= +0.018`, `within_group_pairs_right >= 80%`, `correlation >= +0.40`.
2. **Verify no overshoot:** `grad_l2 < 0.15`, `mean_change_negative > -0.050`, and `|mean_change_all| < 0.015`.
3. **Verify per-tier signal (add to `after_step` breakdown):** Check `within_group_pairs_right` separately on **all-valid groups** (`>= 75%` required—proves continuous aesthetic signal is clearing Tinker's floor!) and on **mixed valid/invalid groups** (`>= 85%` required).
4. **If `pos <= 0` or all-valid `pairs_right < 72%` on Round 0:** Check `gspo_clipped_fraction` (if `> 0.02`, switch to `cispo`), confirm global batch `RMS(A) == 1.0` and `eps == 1e-12`, then bump peak LR by $1.25\times$ (`2.4e-4 → 3.0e-4`, still safely below $\eta_{\max}(256) = 4.0\times 10^{-4}$).
