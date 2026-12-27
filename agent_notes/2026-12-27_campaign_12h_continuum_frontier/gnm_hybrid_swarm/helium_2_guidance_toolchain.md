# Helium #2 — CLIP / Diffusion / Diff-Render Toolchain Recon (Apple M4)

**Date:** `2026-12-27` · **Mode:** Read-only reconnaissance · **Scope:** Offline inventory & executable pipeline design for optimizing `(β_GNM, θ_ContinuumShape, θ_ContinuumSurface, θ_Groom)` on this host. Zero tracked files or `crates/` modified; zero downloads performed.

---

## 1. Host & Scheduler Telemetry

| Resource | Measured Value | Operational Impact |
|---|---|---|
| **SoC / OS** | Apple M4, 10 CPU cores, `arm64`, macOS 15.5 (`24F74`) | Native Metal, PyTorch MPS, and MLX all available |
| **Unified RAM / Swap** | `24 GiB` RAM (`25%` avail, pressure `normal`), **`7.1 GiB` swap** | Over `gpu-share` 4 GiB soft line; avoid multi-GB resident diffusion UNets/DiTs (keep active model ≤ 1–2 GiB) |
| **Disk Free** | `54.8 GiB` free on `/System/Volumes/Data` (`87%` used) | Headroom exists for a single 0.4–0.8 GiB CLIP/SigLIP checkpoint if approved, not a large diffusion zoo |
| **Live Load / GPU** | Load `3.8 (1m)`; `pid 76151` holding `gpu-burst` (`14%` GPU, `0.9 GiB` RSS); `pid 4075` (`inference_server.py`, `2.0 GiB` RSS) outside `agent-build` | Do not contend with exclusive benchmarks; serialize short GPU bursts properly |
| **Scheduler Gotcha** | `tools/gpu_lock.sh` rejects `--gpu-burst` / `--cpu-cores` (it unconditionally prepends `--gpu`) | Use `~/.local/bin/agent-build --gpu-burst --cpu-cores 1 -- ...` for burst renders; `tools/gpu_lock.sh` only for exclusive `--gpu` |

---

## 2. Exact Local Inventory (Works Offline TODAY vs Needs Small Download)

### 2.1 Python & ML Runtimes

> **Skip `/opt/homebrew/bin/python3` (`3.14.6`):** completely bare (no `numpy`, `scipy`, `torch`, `mlx`, or `PIL`).

| Environment | Status Offline | Key Verified Packages | Missing |
|---|---|---|---|
| **`~/.local/share/uv/tools/mflux/bin/python`** (`3.12.13`, `1.1 GiB`) | **READY TODAY** | **`torch 2.15.0` (`mps_avail=True`)**, **`mlx 0.32.4` + `mlx_metal 0.32.4`**, `mflux 0.24.0`, `transformers 5.22.2`, `safetensors 0.8.0`, `huggingface_hub 1.33.0`, `numpy 2.5.4`, `PIL 13.0.0`, `cv2 5.0.0`, `matplotlib 3.11.2` | `scipy`, `torchvision`, `timm`, `diffusers`, `open_clip`, `optuna`, `cma`, `kornia`, `einops`, `skimage`, `trimesh` |
| **`~/.cache/uv` (`7.1 GiB`, `wheels-v6/pypi/`)** | **CACHED WHEELS** (`dirs≥1`, arm64 cp312) | `scipy 1.17.1`, `numpy 1.26.4`, `pillow 12.2.0`, `torch 2.10.0`, `torchvision 0.29.2`, `mlx 0.33.0`, `mlx-metal 0.33.0`, `timm 1.0.32`, `transformers 5.27.1`, `optuna 4.8.0`, `scikit-image 0.26.0`, `opencv-python-headless 5.1.0.95`, `trimesh 5.2.6`, `wgpu 0.31.1`, `safetensors 0.7.0`, `huggingface-hub 1.11.0` | `diffusers 0.37.1` is **metadata-only** (`dirs=0`, not cached); `open-clip-torch`, `cma`, `kornia`, `einops` are absent |
| **CUDA diff-renderers** (`nvdiffrast`, `pytorch3d`, `kaolin`, `drjit`) | **NOT PRESENT / NON-VIABLE** | — | Do **not** install; use pure PyTorch-MPS / MLX soft-rasterizer or `wgpu` on M4 |

### 2.2 Local Model Weights & Assets

| Asset / Path | Size | SHA-256 (prefix) | Status | Role in Optimization Pipeline |
|---|---|---|---|---|
| `out/judge_risk/dino/model.safetensors` | `84 MiB` | `ae1e99fc…4be1` | **OFFLINE READY** | **`facebook/dinov2-small`** (ViT-S/14, 384-d, 12L, 224×224). Native **MLX encoder already exists** at [`tools/loft-verify/judge_dino.py`](file:///Users/nicholasbardy/git/loft/tools/loft-verify/judge_dino.py) |
| `out/judge_risk/dino/head.safetensors` | `1.6 KiB` | `80ab2f84…1637` | **OFFLINE READY** | Pre-fit Bradley–Terry **human-preference head** on DINOv2-S/14 CLS (zero-shot aesthetic reward!) |
| `out/judge_risk/model.safetensors` | `22 MiB` | `fecf81b4…87ed` | **OFFLINE READY** | `vit_tiny_patch16_224.augreg_in21k_ft_in1k` ([`judge_vit.py`](file:///Users/nicholasbardy/git/loft/tools/loft-verify/judge_vit.py)) |
| `~/.cache/huggingface/hub/models--sentence-transformers--all-MiniLM-L6-v2` | `87 MiB` | cached snapshot | **OFFLINE READY** | Text-only embeddings (no vision tower) |
| `out/character-weights/gnm_head.npz` | `53.8 MB` | pinned in `weights.json` | **OFFLINE READY** | GNM v4: `17,821` verts, `35,324` tris, **`253` identity PCA**, **`383` expression PCA**, `46` vertex groups, `4`-joint skinning, `36×53,463` pose correctives |
| `out/character-weights/gnm_openxr_head.npz` | `33.6 MB` | pinned | **OFFLINE READY** | `126` identity PCA, `68` OpenXR facial drivers |
| `out/character-weights/identity_decoder_model.npz` | `1.23 MB` | `8fea4043…a309` | **OFFLINE READY** | 5-layer ReLU MLP: `(z ∈ R^64, cond ∈ R^6) → β_GNM ∈ R^253` — **exact differentiable generative prior** |
| `out/character-weights/BioSkin{,AO,RGB}.pt` | `2.35 / 1.73 / 0.09 MB` | pinned | **OFFLINE READY** | Differentiable 5-D skin MLP (`melanin^(1/3), Hb^(1/4), thickness_norm, HbO2, scattering` → 310-band spectrum or RGB) |
| `out/gnm_frontier_12/exp07_v3_v4_bridge/expression_decoder_model.npz` | local | — | **OFFLINE READY** | Local expression decoder checkpoint |
| `~/.cache/mlx-taef/converted/madebyollin_taef2…safetensors` | `5.36 MB` | — | **TINY DECODER ONLY** | No diffusion UNet/DiT/VAE weights exist on disk |
| `~/.cache/huggingface/hub/models--{Qwen,DeepSeek,Kimi,Nemotron,GLM}*` | `32K–6.1M` ea | — | **METADATA STUBS** | Zero weights cached |
| `~/.cache/flux-klein-fast/` | `0 B` | — | **EMPTY** (`.prepare.lock` only) | `mflux` tool installed, **no diffusion weights cached** |
| `~/.cache/torch/hub/checkpoints/` | `0 B` | — | **EMPTY** | Only `facebookresearch_vjepa2` repo code (`5.6 MiB`) |

### 2.3 What Needs a Small Download (Optional — NOT Required to Start Today)

- **Text-to-Image Alignment (CLIP / SigLIP):** `0 B` cached locally. If text-prompt steering is needed beyond DINOv2 image-to-image + aesthetic head, the smallest clean options via already-installed `transformers 5.22.2` are `openai/clip-vit-base-patch32` (~`600 MiB`) or `google/siglip-base-patch16-224` (~`800 MiB` FP32 / `400 MiB` FP16). Neither requires `open_clip` or `diffusers`.
- **Diffusion (SDS / Portrait Target Generation):** No local weights. With `7.1 GiB` swap already in use on a `24 GiB` M4, **do NOT run live SDS backprop through SDXL/FLUX locally**. If diffusion synthesis is wanted, generate canonical reference sheets **once offline** (external API or single-shot `mflux` outside tight loops) and optimize GNM + Continuum against them.

---

## 3. Existing Forward Rendering & Parameter Interfaces in Loft

### 3.1 Three Forward-Render Loops Already in This Repo

1. **`target/lab/loft render`** (`17 MiB` binary, Dec 21): One-shot CLI headless Metal render (`--table NAME=FILE.bin --size WxH --out FRAME.webp --variant fastest|portable|det-only`). Recorded M4 timings ([`CAMPAIGN_LEDGER.md`](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/CAMPAIGN_LEDGER.md)): Elba `15.82 ms` min / `17.27 ms` p50 (`actor 8.87 ms`, `resolve 2.79 ms`); Troll `actor 21.77 ms`; Continuum C3 `8.30 ms` min (`1536×1024`). **Subprocess launch + pipeline compile dominates** — use only for final verification shots, not inner optimization loops.
2. **`target/lab/loft-tools serve`** (`16 MiB` binary, Dec 21 — [`serve.rs`](file:///Users/nicholasbardy/git/loft/tools/loft-tools/src/serve.rs)): **Persistent zero-recompile hot-param HTTP server** keeping `wgpu` pipelines resident in VRAM (**~30–100 ms per nudge** per `serve.rs` docstring). Proven in [`fit_silhouette.py`](file:///Users/nicholasbardy/git/loft/tools/loft-verify/fit_silhouette.py).
   - Endpoints: `GET /health`, `GET /tables`, `GET /passes`, `POST /table?table=NAME&replace=true` (raw binary upload!), `POST /render`, `POST /clip`, `POST /pick`, `POST /dump`, `POST /reload`, `POST /quit`.
   - **Critical gotcha (`fit_silhouette.py`):** `set` overrides persist until `POST /reload` and force recompile when Stage-0 bounds change. For zero-recompile inner loops, mutate **`live` uniforms** or push compact binary tables via `POST /table?table=NAME&replace=true`!
3. **`tools/loft_ipc.py` + `extras/loft-ipc`** (zero-copy `LMBX` shared-memory mailbox + `LIPC` UDS doorbell, `PARAM_STRUCT <If>` + RGB8 readback): Lowest possible overhead (eliminates HTTP + WebP encode/decode) if wired for Stage-2 continuous loops later; requires no extra Python deps.

### 3.2 Exact Unified Parameter ABI (from [`m08_unified_hero/REPORT.md`](file:///Users/nicholasbardy/git/loft/out/astra_ultra_cook_6/m08_unified_hero/REPORT.md))

| Block | Where It Lives | Dim | Hot-Swap Payload Size | Differentiable in Proxy? |
|---|---|---:|---:|---|
| **`β_GNM` / `z_id`** | `identity_decoder_model.npz` → `gnm_head.npz` → `Rest_*.bin` | `64` → `253` | `835 KiB` (`Rest`) | **Yes (exact linear + ReLU)** |
| **`ψ_expr`** | `gnm_head.npz` / `gnm_openxr_head.npz` → `Expr_*.bin` | `68` or `383` | `1.5 KiB` (`Expr`) | **Yes (exact linear)** |
| **`θ_ContinuumShape`** | Low-rank SDF sculpt warp (proven in [`lane_24_inverse_ref_shape_fit`](file:///Users/nicholasbardy/git/loft/out/overnight_continuum_shape_3x4/wave_a/lane_24_inverse_ref_shape_fit/REPORT.md): PCA+SDF raised landmark capture from `71.6–94.0%` → `88.8–99.6%`, dark RMS `8.83 → 1.20 mm`) | `16–64` | baked into `Rest_*.bin` (`835 KiB`) | **Yes (exact analytic warp)** |
| **`θ_ContinuumSurface`** | `FrameData.bin` (`277` rows): `FD[275]` `(age_n, asym_seed, phototype_n, orc_hide)`, `FD[276]` `(sun_damage, grime, stubble_density, relief_scale)`, plus `Style_*.bin` (`FD[0..11]`: lip/tusk/tint/SSS) & `BioSkin*.pt` 5-D vector | `8 + ~8` | `4,432 B` (`FrameData`) + `288 B` (`Style`) | Partial (`BioSkin` RGB albedo = **exact**; procedural `ContinuumFacePriors` 34 MiB folds/SSS = **Loft-only**) |
| **`θ_Groom`** | `FD[274]` `(wind_x_mm, lag_x_px, lag_y_px, hair_palette_id)` (`0/1/2`); optional `groom_roots_uv.bin` / `FiberOffsets.bin` | `4` (+roots) | `4,432 B` (`FrameData`) (+`103–128 KiB`) | Coarse card proxy only; Chiang hair LUT & fringe = **Loft-only** |

---

## 4. Feasibility & Throughput Comparison (Apple M4, `24 GiB`)

*Estimates for proxy/SPSA throughput are analytical from M4 GPU/VRAM specs and recorded Loft Metal timings (`15.82 ms` min Elba, `30–100 ms` `loft-tools serve` HTTP round-trip); benchmark once in `agent-build --gpu-burst` before scaling sweeps.*

| Pipeline Option | Gradient Type | Est. Throughput (M4) | Practical Param Dim `d` | Real Loft Optics Gap? | Offline Ready TODAY? | Best Use |
|---|---|---|---|---|---|---|
| **(a) Diff PyTorch-MPS / MLX Forward Proxy** (`z_id → β_GNM → BioSkin → soft-rast/Phong → DINOv2-S/14`) | **Exact backprop** (autograd) | ~`25–150` steps/s (single-view `224px` + frozen DINOv2-S/14, est. `7–40 ms/step`) | **High** (`d = 64–500+`: `z_id`, `β_GNM`, `ψ_expr`, `θ_SDF`, `BioSkin[5]`) | **Yes** — misses 24-ring Burley SSS, Chiang hair LUT, `ContinuumFacePriors` buckling/folds, PBR Neutral tonemap | **YES** (`mflux` venv + `gnm_head.npz` + `identity_decoder_model.npz` + `BioSkinRGB.pt` + `dinov2-small`) | Global shape/identity/albedo inversion & expression fitting |
| **(b) Black-Box (`SPSA` / `NES` / `Optuna-TPE`) on Live `loft-tools serve`** + DINOv2/CLIP/photometric | Zero-order (2 evals/step for SPSA; `O(d)` for FD) | ~`8–25` evals/s single-view (`30–100 ms` HTTP+WebP); ~`2.5–8` multi-view/s (3 views) | **Low** (`d ≤ 16–24`; stalls on raw `β_GNM ∈ R^253`) | **NONE** — optimizes actual Loft M4 Metal pixels (exact SSS, hair fringes, folds, tonemap) | **YES** (`target/lab/loft-tools serve` + `judge_dino.py` MLX + 25-line NumPy SPSA; `optuna` cached in `~/.cache/uv`) | Surface, groom, lighting, relief, lip/tusk/specular calibration |
| **(c) Hybrid 2-Stage (Proxy → Live Loft Fine-Tune)** | Exact backprop → SPSA/NES | **~`5–15 s` Stage 1 + ~`15–60 s` Stage 2** per hero (`~1 min` total!) | **Full stack** (`d=500+` geometry + `d=16–20` real Loft look-dev) | **Closed in Stage 2** | **YES — 100% offline TODAY** | **Production pipeline for this 12h campaign** |

*Note on `SPSA` vs `CMA-ES`:* `cma` is not installed locally, whereas simultaneous-perturbation stochastic approximation (**SPSA** / Adam-SPSA) takes ~25 lines of NumPy, needs **2 renders/step regardless of `d`**, and handles noisy perceptual scores cleanly.

---

## 5. Recommended Executable Pipeline for TODAY (12-Hour Campaign)

**Adopt Option (c): Hybrid 2-Stage, 100% Offline First, Zero `crates/` Edits.**

```text
[Optional Stage 0: Offline Target Portrait / Multi-View Reference (existing ref or single-shot API/mflux)]
                                    │
                                    ▼
[Stage 1 — Exact Diff-Render Proxy (MLX or PyTorch-MPS, ~5–15 s/hero)]
  Inputs : z_id (64) → identity_decoder_model.npz → β_GNM (253)
           + ψ_expr (68) + θ_SDF (16–48) + BioSkin (5)
  Forward: GNM mesh (17,821 v) → BioSkinRGB.pt albedo → differentiable Lambert+GGX soft-rasterizer (3 views, 224×224)
  Loss   : w_dino * (1 - cos(DINOv2(cand), DINOv2(ref)))      [local out/judge_risk/dino/model.safetensors]
         + w_pref * (-head_BT(DINOv2(cand)))                  [local out/judge_risk/dino/head.safetensors]
         + w_lmk  * L_landmark + w_sil * L_silhouette         [from Lane 24 RefShapeTargets.json]
         + w_reg  * (||z_id||^2 + λ_sdf * ||θ_SDF||^2)        [keeps shapes inside valid human/creature manifold]
  Output : Rest_opt.bin (835 KiB) + Expr_opt.bin (1.5 KiB) + BioSkin-seeded Style_opt.bin (288 B)
                                    │
                                    ▼  (atomic POST /table?table=...&replace=true — ZERO recompile!)
[Stage 2 — Live Loft M4 Metal Calibration (`target/lab/loft-tools serve` + NumPy SPSA, ~15–60 s/hero)]
  Params : ONLY the 12–18 real-Loft-only knobs:
             FD[275] = (age_n, asym_seed, phototype_n, orc_hide)
             FD[276] = (sun_damage, weathering_grime, stubble_density, relief_scale)
             FD[274] = (wind_x_mm, lag_x_px, lag_y_px, hair_palette_id)  [palette discrete sweep: 0,1,2]
             Style   = lip ratio / specular roughness / SSS scale / tusk_yellow
  Scorer : DINOv2-S/14 MLX cosine + Bradley–Terry head (local, fast)
         + Lane 3 photometric ratio check (e.g., dark lower/upper lip luminance 2.468×)
         + (optional, 1-time 400–800 MiB download) SigLIP/CLIP text-prompt margin
  Output : Final FrameData_*.bin (4,432 B) + Style_*.bin (288 B) + verified M4 Metal shots
                                    │
                                    ▼
[Stage 3 — Final Gate]
  `target/lab/loft render` (full 1024×1024, det-only check) + `claude -p --model opus` ruthless visual audit.
```

### Concrete First 3 Commands / Steps to Run Next

1. **Use the ready interpreter directly (zero installs, zero network):**
   `~/.local/share/uv/tools/mflux/bin/python` — already has `torch 2.15.0 (MPS)`, `mlx 0.32.4`, `transformers 5.22.2`, `numpy`, `cv2`, `PIL`. (If `scipy`/`optuna` is needed, invoke `uv run --offline --no-project --with scipy --with numpy --with optuna python ...` using the cached wheels.)
2. **Start a warm Loft server under `agent-build --gpu-burst` (never `tools/gpu_lock.sh --gpu-burst`):**
   ```bash
   ~/.local/bin/agent-build --gpu-burst --cpu-cores 1 -- \
     target/lab/loft-tools serve out/astra_ultra_cook_6/m08_unified_hero/m08_hero_human.loft \
     --size 256x256 --port 7796
   ```
   *(Push `FrameData`, `Style`, `Rest`, `Expr` via `POST /table?table=NAME&replace=true` to guarantee zero shader recompiles.)*
3. **Optional one-time upgrade (only if text-prompt guidance is approved):** fetch `google/siglip-base-patch16-224` (or `openai/clip-vit-base-patch32`, ~`0.4–0.6 GiB` FP16) into HF cache for prompt-conditioned guidance in Stages 1–2. Leave diffusion UNets/SDXL/FLUX off the live M4 optimization loop.
