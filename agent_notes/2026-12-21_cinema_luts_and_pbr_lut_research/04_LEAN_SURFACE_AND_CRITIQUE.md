# Part 4: Lean 4-Piece Surface, First-Principles Critique & Honest Prior-Work Audit

*Editorial synthesis and pruning pass over [01](01_SOTA_DI_AND_LUT_PIPELINES.md), [02](02_FRONTIER_PBR_LUTS_AND_DEEP_LEARNING.md), and [03](03_LOFT_ZERO_CRATES_ROADMAP.md). **Strictly 0 LOC in `crates/`.***

---

## 1. Executive Verdict

The 12-agent research pass produced strong math and caught real bugs in Loft's existing post chain — but it also over-scoped into **five overlapping LUT formats, three neural pipelines, and a `$35+` multi-AOV training campaign** that no production film needs today.

> **Core Thesis:** Keep **~80%** of look-dev in Loft's PBR renderer (lighting geometry, shadows, BSDFs, atmosphere). Ship **one lean 4-piece `stdlib/post/` surface + 2 Python tools + 2 surgical `stdlib/` engine upgrades**. Everything neural, spectral-quadrature, or dataset-scale stays **explicitly deferred** until Mode 1–2 workflows hit a concrete wall.

---

## 2. What Was Cut or Deferred From the 12-Agent Dump

| Cut / Deferred Item | Why It Was Dropped | What Replaced It |
| --- | --- | --- |
| **5 overlapping LUT formats** (`33³`/`65³` `.cube`, `GLUT`, `PBR-GLUT`, `LS-PBR-LUT`, `16³` `StatLUT` residual) | Maintaining 5 parallel schemas, packers, and UI contracts multiplies maintenance and drift with near-zero visual gain for shipping films. | **One unified `stdlib/post/lut.{loft,wgsl}`** supporting `rgba16f` Sakamoto `.cube` + `N=32/64` OKLab `GLUT` + OpenDRT v1.1 analytical DRT. `PBR-GLUT` / `LS-PBR-LUT` deferred. |
| **Pretrained `PBR-GLUTNet` / `PBR-LUTNet` + 10-run H100 ablation (`~$34.50`)** | Premature R&D: directors lock intentional per-shot grades against DI scopes, not black-box predictions averaged over synthetic rigs. | Mode 1 (zero training) + Mode 2 (`1.5–4 s` per-look GLUT fit on CPU/MPS). |
| **`StatLUT` `H-Diffuser` DiT (`~$720–$1,200`, `2 s`/prompt)** | Massive compute cost and 2-second latency to generate text-conditioned color histograms with no open weights. | LLM agents read `tools/loft_scopes.py` JSON and edit OKLab GLUT / lens controls directly at `$0` training cost. |
| **`Ry3nG/SA-LUT` (ICCV 2025, `~208 MB`, `~62 ms` CUDA)** | Uses 2D VGG cross-attention on LDR pixels to guess object regions, causing silhouette halos and temporal shimmer. | Loft already has exact G-buffer/AOV coverage (`CinemaGeometry`, `CinemaAlbedo`, `CinemaF0`) at `<0.15 ms` with zero halos. (`PST50` kept as external eval only.) |
| **`EtonMu/deep-analog` (`arXiv:2608.14702`)** | No open weights **and critical IP blocker** (pending U.S. patent applications, zero patent license / commercial rights). | Clean-room textbook photochemical film optics in `stdlib/post/optics.{loft,wgsl}`. |
| **Pushing BRDF edits into post** (relit shadows, fake specular rotation, post roughness/metalness remaps) | Post-process color transforms cannot satisfy the rendering equation; faking lighting/material changes in post fights real multi-bounce GI, occlusion, and energy conservation. | Fix lighting rigs, BSDFs, and material parameters upstream in the scene. Stage A only applies linear per-stratum trims. |
| **16-band Beer-Lambert spectral emulsion stack (`spectral_film.wgsl`), ICNN / Neural ODE flows, `50 GB` `pack_aov_l2m` capture, WebGL2 hub sliders & `tools/loft-tools` server patches** | Valuable long-term research ideas, zero blockers for shipping current orbital/cinema masters. | Deferred cleanly until measured visual failures demand them (e.g., `557.7 nm` airglow gamut clipping after switching to Rec.2020 + OpenDRT/OKLab). |

---

## 3. Honest Prior-Work Breakdown on "PBR-LUTs"

Stripping away hype, three separate ideas get conflated under the phrase "PBR-LUT":

1. **Real-Time BRDF / DFG LUTs (Standard since 2013 — zero novelty):**
   Karis split-sum, Kulla-Conty, and OpenPBR multiscatter tables indexed by `(NoV, roughness)` (already shipped in `stdlib/materials/dfg_lut.wgsl` and `openpbr.wgsl`). These are pre-integrated microfacet energy integrals, **not** artistic color grading LUTs.
2. **Hollywood VFX / Nuke / Baselight / Resolve AOV Compositing (Decades-old industry standard — zero novelty):**
   Linear per-asset / per-lobe trims (`diffuse`, `glossy`, `emit`, `bg`) combined with Cryptomatte/coverage masks *before* shared whole-frame bloom, halation, DRT, and Show LUT is everyday feature-film DI. Stage A AOV grading is simply bringing Loft up to standard film comp hygiene.
3. **Display-Referred Neural LUTs & Relighting Models (Adjacent, mismatched):**
   - *Neural LUTs* (`Image-Adaptive 3DLUT`, `AdaInt`, `SepLUT`, `CLUT-Net`, `NILUT`, `SA-LUT`, `Deep Analog`, `StatLUT`, `GLUT`) operate on collapsed RGB pixels with no access to BRDFs, normals, or split lobes.
   - *Diffusion & 3DGS/NeRF Relighting* (`IC-Light`, `TC-Light`, `Light4D`, `DiffusionRenderer`, `TensoIR`, `R3DG`) are `860M–2B+` param or per-scene-locked pipelines that trade speed and determinism for hallucinated geometry/shadows.
4. **The Genuinely Unclaimed Academic Gap (Real, Narrow, Not Yet Urgent):**
   Nobody has unified **(a)** compact explicit continuous LUT primitives (`<4–6 KB` OKLab/log-EV `PBR-GLUT`), **(b)** zero-spatial-entanglement statistical conditioning, **(c)** exact split-lobe PBR G-buffers (`diffuse`, `glossy`, `emit`, `bg`, `albedo`, `F0`, `NoV`, `roughness`, `metal`), and **(d)** an upstream differentiable lighting-rig solver that commits *one real ray-traced light change* instead of painting fake shadows in post. That gap is publishable — and **completely unnecessary** to ship great Loft films right now.

---

## 4. Honest Renderer-vs-LUT Boundary

A 3D LUT is a pure pixel-wise map $(R, G, B)_{\text{in}} \mapsto (R, G, B)_{\text{out}}$. It **cannot move shadows, rotate specular highlights, carve 3D relief, or change multi-bounce color bleed**.

As demonstrated directly by `Golden Terminator`, the dramatic look came from **changing the renderer's lighting rig** — moving the raking solar terminator (`Lens[23].xy = (-0.55, -0.26)`), tightening the solar disk (`r = 0.018`), stripping flat studio fill cards, and tuning `3700K` sunrise warmth — *not* from the print curve alone.

- **~80% stays in the PBR renderer:** geometry, micro-relief, BSDF energy conservation, key/rim/fill placement and shadow sculpting, earthshine, multi-bounce GI, clouds, and atmosphere.
- **The 4 exact things Stage A AOV grading + LUTs genuinely add:**
  1. **`~1 ms` look iteration** — Keeping grade/LUT tables outside the `Exposure` epoch hash lets colorists and AI agents tweak contrast, palette, and toe/shoulder live without wiping 24–96 spp path-trace accumulation.
  2. **Cinema-specific lobe rolloff before the DRT** — Separating shadow diffuse lift, conductor specular rolloff, and self-emissive plasma *before* OpenDRT / AgX / 2383 compresses them into one sRGB curve prevents bleached neon plasma and muddy steel.
  3. **Zero-halo asset separation** — Exact multi-sample AOV/coverage un-premultiply (`hero` vs. `bg` vs. `emit`) trims subjects cleanly before shared whole-frame bloom, halation, and Show LUT unify the image.
  4. **One-shot movie-still look transfer** — Compressing a reference film frame's tonal density and palette into a deterministic, shot-locked `.cube` or OKLab `GLUT` with zero per-frame neural nets and zero temporal pumping.

---

## 5. Honest Pretraining & Data Answer

| Mode | Data & Compute Required | Runtime Artifact | When to Use |
| --- | --- | --- | --- |
| **Mode 1: Zero training** *(ship today)* | None (`$0`, 0 GPUs, 0 datasets). Uses analytical OpenDRT / AgX / 2383 curves, permissive measured `.cube`s (MIT `spectral_film_lut`, Apache-2.0 ACES 2.0 OCIO), and LLM/artist-authored OKLab GLUTs guided by `tools/loft_scopes.py`. | `3–6 KiB` GLUT or `280.8 KiB` `33³` `rgba16f` `.cube` | **Default for all current films.** Maximum control, zero IP risk. |
| **Mode 2: `~3 s` per-look GLUT fit** *(CPU/MPS)* | One target `.cube` or paired before/after frames (`0` pretraining corpus). `1.5–4 s` AdamW fit with monotonicity & `det(J) > 0` regularization. | `3–6 KiB` OKLab GLUT (or baked `.cube`) | Matching a single reference grade or compressing an expensive custom look chain. |
| **Mode 3: Pretrained zero-shot `PBR-LUTNet`** *(deferred)* | Synthetic lockstep Loft multi-AOV renders (`10k` train + `1k` val + `600` test + clips, `~50 GB` zstd, local Metal) **plus** unpaired permissive cinema stills (Blender Open Movies CC-BY, Prelinger PD 35mm, `PST50`, `PhotoNAS`, `FiveK` — commercial ShotDeck/FilmGrab strictly excluded) via OKLab Sliced-Wasserstein-2 OT, `~$5–$35` H100. | `<4 KiB` uniform `PBR-GLUT` (`0` runtime neural net) | Only if Loft later needs zero-shot automatic grading across thousands of unseen scenes. |

**Why Modes 1–2 suffice for shipping cinema films today:** Real cinema looks are **shot-locked and director-intentional**, verified numerically against DI scopes (`RGB Parade`, `Waveform`, `Vectorscope`, `EL-Zone`) and visually on key frames. Mode 3 only automates the initial guess — and still outputs a Mode 1/2 lookup table at runtime.

---

## 6. Exact Lean 4-Piece Surface (+ 2 Surgical Engine Upgrades)

Everything below keeps **0 LOC in `crates/`**, follows the **canonical scene-linear-first post order** (fixing the legacy `forward_film` double-sRGB round-trip and moving IGN/TPDF dither *after* the print LUT), and stays **outside `Exposure` epoch invalidation** with bit-identical bypass when look strength `<= 0`.

### 6.1 The Lean 4-Piece `stdlib/post/` Surface + 2 `tools/`

| Component | Exact Role | Key Constraints |
| --- | --- | --- |
| **`stdlib/post/grade_aov.{loft,wgsl}`** | **Stage A** linear scene-referred per-stratum/lobe trim (`hero` / `bg` / `emit` exact coverage un-premultiply + closed-form quadratic `(metal, base)` de-mix on existing `CinemaAlbedo`/`CinemaF0`). | Zero new buffers in Tier 0; runs *after* `atrous_split` and *before* bloom/halation/DRT; strict linearity and passivity. |
| **`stdlib/post/lut.{loft,wgsl}`** | **Stage B** unified color transform: verified gamut/shaper conversions (ACEScct, DaVinci Intermediate, Cineon, signed-`cbrt` OKLab, BT.2100 PQ-`ICtCp`), OpenDRT v1.1 analytical DRT, `rgba16f` Sakamoto 4-tap tetrahedral `.cube` (`280.8 KiB` @ `33³`), and OKLab `GLUT` (`N=32/64`, `3–6 KiB`, bounded `exp2`, identity-canceling hue guards). | Single LUT abstraction; safe `max(x, 1e-6)` `pow` / clamped `exp2`; `neutral_rec709` / `0`-strength bit-exact bypass. |
| **`stdlib/post/optics.{loft,wgsl}`** | **Stage B** shared whole-frame photochemical optics reusing `Film1..Film6`: exponential Vision3 base-bounce halation `(1.00, 0.24, 0.03)`, anisotropic veiling glare, zero-pass `Film1` MTF rolloff, radial TCA, 3-octave (`50/33/17%`) Gaussian silver-halide grain with Beta density envelope, 24 fps micro-gate-weave, and post-LUT TPDF dither. | 0 new render targets, 0 extra mip passes; clean-room textbook math (no `deep-analog` IP). |
| **`stdlib/post/lut_jacobian.wgsl`** | Stop-gradient Display Chain Jacobian `||J_D||` (exact `T_ACES'`, `OETF'`, `dune_print_jac`, mip-pyramid `glare_bleed_floor`) coupling display sensitivity back to sampling and denoising. | 0 new storage buffers; keeps light transport & accumulation strictly linear. |
| **`tools/loft_scopes.py`** *(built in `_wt`)* | Headless `uv` DI Scope Plate PNG (RGB Parade, Luma Waveform, Rec.709 Vectorscope w/ `123°` copper line, ARRI False-Color / EL-Zone) + `scopes.json` on unified BT.709/PQ/OKLab. | Zero GPU lock; drives closed-loop `Observe → Diagnose → Edit → Verify` grading. |
| **`tools/import_lut.py`** | Unified offline CLI: validates/packs Adobe `.cube` (`rgba16f` `Lut3dNodeRow` `.bin`, `--identity` `<1e-6` check) and hosts Mode 2 `1.5–4 s` OKLab `GLUT` fitting (`det(J) > 0` check). | Only permissive LUT sources (`spectral_film_lut` MIT, ACES 2.0 Apache-2.0, OpenDRT MIT). |

### 6.2 The 2 Surgical Engine Upgrades (Pure `stdlib/`, 0 LOC in `crates/`)

1. **`stdlib/lighting/online_nrc.wgsl` — Shadow Dead-Zone Bug Fix:**
   In portable `tier default` (`atomic<i32>` scale `65536`), `nrc_pos_act_deriv(z3)` collapses to `0.002494` at deep shadow radiance `pred = 0.005`, truncating shadow gradients to exact `i32(0)` so the cache stops learning shadows. Switching the MLP output to shifted-log `pred = max(0, exp(clamp(z3, -8, 4)) - 1e-3)` with stop-gradient `j_log = L · ∂D/∂L` recovers **`60,000×` shadow dynamic range**, eliminates `f16` subnormal underflow, and leaves transport unbiased.
2. **`stdlib/sampling/adaptive_confidence.wgsl` & `stdlib/render/atrous_split.wgsl` — Jacobian Hooks:**
   Wire opt-in `lut_jacobian.wgsl` hooks to (a) stop adaptive tracing on display-JND `max(j_main, j_glare) * sem_L <= tol_jnd` (with `DfgLut` cold-start scaling and post-LUT raw-relax gating so clipped cores yield rays to lifted shadow toes), and (b) evaluate `atrous_split` (and `film_atrous`) remodulated edge-stopping and Wiener shrinkage in display-JND units — plus `(1 - metal)` conductor diffuse-bleed suppression to prevent neighbor diffuse leaks onto brushed metal.
