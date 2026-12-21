# Part 3: Concrete Loft Zero-Crates-LOC Integration Roadmap

*Synthesizes Subagent #12 + cross-team ABI contracts from Subagents #1–#11. Every phase maintains **0 LOC in `crates/`** and 100% backward compatibility with `engines/gates.json`, `corpus/`, `out/spark_pairs/`, and existing scenes.*

---

## 1. Key Architectural Rules (Learned From Codebase Audit)

1. **Zero New Host GPU Resource Types Needed:**
   Loft's `table(...)` → `var<storage,read> array<...>` ABI and `loft-tools render --tables NAME=PATH.bin` (`tools/loft-tools/src/dump.rs:384-390`) **already load raw little-endian binary `.bin` files**, validate stride/capacity, and zero-pad tails. 3D `.cube` LUTs (`rgba16f` `280 KiB` @ `33³`), OKLab GLUTs (`3–6 KiB`), and Neural PBR-LUT weights (`<8 KiB`) all run natively across Metal/Vulkan/DX12/WebGPU with **0 Rust changes**.
2. **Never Hash Post-Only Tables Into `Exposure` Epoch:**
   In `cinema_upgrades/exposure.wgsl` and `cinema_looks/exposure.wgsl`, changing `Lens[13..25]` bumps `Exposure[0].x` and wipes 24–96 spp path-trace accumulation. Keep `Lut3d`, `GlutKernels`, `GlutGlobal`, `PbrGlut`, and `PbrTrim` **outside** `Exposure` epoch invalidation so look switches and live DI nudging cost **~1–2 ms** without re-tracing!
3. **Canonical Scene-Linear-First Post Order (Fix Double-sRGB Round-Trip):**
   Existing `dune_film.wgsl` and `cinema_looks.wgsl` run *after* `forward_film.wgsl` encodes sRGB, forcing `sRGB→lin→sRGB→lin` round-trips and amplifying pre-LUT IGN dither in lifted shadows. Standardize new scenes on:
   `Linear HDR` → `Stage A (AOV/PBR-LUT Trim)` → `Optical Halation & Veiling Glare (Film0..Film8)` → `GLUT / Shaper+LUT3D / OpenDRT or AgX` → `3-Octave Density Grain + TPDF Dither` → `Hardware sRGB Swapchain`.
4. **Cross-Platform GPU Safety:**
   Never call `pow(negative, float)` (guard with `max(x, 1e-6)` or signed `cbrt`); clamp `exp(-clamp(d2, 0.0, 40.0))`; stay inside `(8,8)` workgroups, `<16 KiB` shared mem, and `<=10` storage buffers in `trace`; verify every new pass with `loft check --json` + `loft-tools render --blame-nan`.

---

## 2. Phase 1 — SOTA Parity in `stdlib/post/` & `tools/` (1–2 Days, 0 LOC in `crates/`)

| Status | Path | Exact Contract & Deliverable |
| :---: | --- | --- |
| **Built in `_wt`** | `stdlib/post/cinema_looks.wgsl` | Promote from `_wt/serenity-cinema-looks` to `main` (8 procedural cinema looks incl. de-golded Clean Kodak 2383 Orbital & Refined Teal-Copper, bit-exact `Lens[21].y <= 0` bypass). |
| **Built in `_wt`** | `tools/loft_scopes.py` | Standalone `uv` headless DI Scope Plate PNG (RGB Parade, Luma Waveform, Rec.709 Vectorscope w/ `123°` copper/skin line, ARRI False-Color) + `scopes.json`. Upgrade with `--transfer linear_pq`, `--false-color el_zone`, `--cie` 1976 `u'v'`, `--mask` FG/BG separation, and 3 gate presets (`neutral_rec709`, `serenity_chiaroscuro`, `dune_orbital`). |
| **Next** | `stdlib/post/lut3d.{loft,wgsl}` + `tools/import_cube_lut.py` | Adobe `.cube` (red-fastest) `rgba16f` packed `Lut3dNodeRow { rg: u, ba: u }` (`280.8 KiB` @ `33³`, `2.10 MiB` @ `65³`), 4-tap Sakamoto tetrahedral interpolation, verified ACEScct / DaVinci Intermediate / Cineon / AgX shapers, MIT `spectral_film_lut` + ACES 2.0 OCIO bakers + `--identity` CI check (`<1e-6`). |
| **Next** | `stdlib/post/opendrt.wgsl` & `stdlib/post/color_spaces.wgsl` | Look-neutral OpenDRT v1.1 analytical DRT (Michaelis-Menten, 0 RAM) + exact Rec.2020↔XYZ, signed-`cbrt` `OKLab`, BT.2100 PQ-`ICtCp`, and `JzAzBz` helpers. |
| **Next** | `stdlib/post/glut.{loft,wgsl}` + `tools/fit_glut.py` | `GlutPrim` (`96 B`, `N=32 → 3.06 KiB`, `N=64 → 6.06 KiB`) in OKLab with bounded `exp2` + `a0` fallback + semantic `role_bits` (cool steel shadows, copper mids, `557.7 nm` airglow guard); `<5 s` `.cube`/image-pair PyTorch fitter with `det(J) > 0` verification. |
| **Next** | `stdlib/post/optical_film.{loft,wgsl}` | Zero-new-target linear exponential halation over `Film1..Film6` (`(1.00, 0.24, 0.03)`), anisotropic veiling glare, zero-pass `Film1` MTF rolloff, radial TCA, 3-octave (`50/33/17%`) Gaussian grain with Beta density envelope, 24 fps micro-gate-weave, and 35mm 250D / 500T Anamorphic / 65mm presets. |
| **Next** | `stdlib/INDEX.md` | Register all new `stdlib/post/` modules in one table block. |

---

## 3. Phase 2 — Headless AI DI Colorist Loop & Interactive HTML Scopes (3–5 Days, 0 LOC in `crates/`)

1. **Zero-Recompile Closed-Loop Agent Protocol:**
   - Warm `loft-tools serve` once; `N=64` GLUT is only `1,024` floats (`4 KiB`), so JSON `POST /table` takes `<0.5 ms` over localhost (zero Rust edits needed).
   - Loop: `POST /render` (beauty + normal mask) → `tools/loft_scopes.py --ref-json looks/targets/<preset>.json` → inspect 4-up Scope Plate PNG + `scopes.json` → apply bounded knob/GLUT edit → re-verify until `verdict == "PASS"` (max 6 iters).
   - Store target DI specs in `looks/targets/{orbital_chiaroscuro_2383,serenity_chiaroscuro,neutral_rec709}.json`.
2. **Client-Side Interactive DI Review Hubs (`tools/build_di_hub.py`):**
   - Extend our `out/serenity-studies/cinema-looks/index.html` pattern with live HTML5 `<canvas>` scopes (Waveform, RGB Parade, Vectorscope, False-Color IRE recalculated live on wipe drag / look switch, ~8 ms @ `1200×520`), WebGL2 `33³` `.cube`/GLUT preview sliders (`EV`, `Strength`, `Halation`, `Grain`), and a "Copy Loft Preset JSON" button for authoritative GPU re-render.
   - *(Optional outside `crates/`: ~15 LOC in `tools/loft-tools/src/{trail,serve}.rs` to embed `.webp` in `trail` and allow raw `.bin` uploads on `POST /table` for `65³` cubes.)*

---

## 4. Phase 3 — Frontier PBR-LUT, LUT-Coupled Transport & Neural PBR-LUT Stack (1–3 Weeks, 0 LOC in `crates/`)

### 4.1 Immediate High-ROI Transport & PBR-LUT Wins (Week 1)
1. **Fix `stdlib/lighting/online_nrc.wgsl` Shadow Dead-Zone Bug:** Switch output to shifted-log `exp(clamp(z3,-8,4)) - 1e-3` with stop-gradient `j_log` loss weighting + `E_anchor` exposure normalization (`60,000×` shadow dynamic range gain on portable `tier default` `atomic<i32>`).
2. **Add `stdlib/post/lut_jacobian.wgsl`:** Analytical `T_ACES'`, `OETF'`, `dune_print_jac`, `studio_lut_jac`, and mip `glare_bleed_floor` (0 new bindings). Wire opt-in hooks into:
   - `stdlib/sampling/adaptive_confidence.wgsl` (`adaptive_step_lut`, `adaptive_raw_relax_lut` + `DfgLut` cold-start)
   - `stdlib/render/atrous_split.wgsl` & `stdlib/engines/film_atrous.wgsl` (bind `CinemaKey`, remodulated display-JND edge-stopping & Wiener `keep`, plus `(1-metal)` conductor diffuse bleed guard)
   - `stdlib/post/forward_film.wgsl` + `display.wgsl` (move IGN dither *after* print LUT).
3. **Add `stdlib/post/pbr_lut.{loft,wgsl}` (Tier 0 Drop-In + Tier 1 Exact Split):**
   - **Tier 0 (zero buffer changes):** Drop into `cinema_pathtrace(..., develop: pbr_lut_develop)` using our Exact Closed-Form Quadratic `(metal, base)` De-Mixer on existing `CinemaAlbedo`+`CinemaF0` + `<4 KB` `PBR-GLUT` (`var<uniform>`) or baked `154 KB` `LS-PBR-LUT`.
   - **Adapter for `studio_pathtrace_4k.loft`:** `pbr_lut_studio_4k` routes `FilmB*FilmGuide` into diffuse + `NormalDepth` into geometry, sharing the exact same `pbr_lut.wgsl` kernel.
   - **Tier 1 (exact split, still 0 LOC in `crates/`):** Add `CinemaEmit` + `CinemaBg` + explicit `metal` unpacking in `stdlib/render/cinema_accumulate.wgsl` and split primary direct light into `Diffuse`/`Glossy` so zero heuristics remain.
4. **Add `stdlib/post/spectral_film.wgsl`:** 16-band (`<1.6 KiB` `const`) Beer-Lambert Vision3/2383 + DIR coupler shader; update `atmosphere_limb.wgsl` & `planet_clouds.wgsl` to stop pre-desaturating `557.7 nm` / `630.0 nm` into sRGB.

### 4.2 Neural PBR-LUT Training & Inverse Look-Dev Research Track (Weeks 2–3)
1. **Lockstep Multi-AOV Dataset Exporter (`stdlib/post/pack_aov_l2m.wgsl` + `tools/capture_pbr_dataset.py`):** Uses `ReadbackRing::for_buffer` + `tools/loft_ipc.py` to export 24-ch `fp16` aligned AOVs (`10k` train + `1k` val + `600` test + `156` clips, ~50 GB zstd, `$0` local Metal).
2. **Stage A Inverse Look-Dev Solver (`tools/pbr_lutnet/inverse_rig.py`):** Closed-form `<1 ms` linear AOV solver for `(Kelvin, key/fill, earthshine, EV)` + 3–8 SPSA sun-angle probes → 1 true Loft path trace.
3. **`tools/train_pbr_lut.py` (`~$34.50` on 1× H100):** Trains `StatLUT` repro (`0.38M`), `PBR-StatLUT` (`0.62M`), `PBR-GLUTNet` (`1.25M` + JBU), and the 10-run ablation matrix (`A0–A9`); exports `<4 KB` `.bin` uniform tables + 6-Kuhn-tetrahedron `det(J)>0` certificate + Python↔WGSL `<1e-4` parity test.

---

## 5. Verification & Gate Checklist Before Promoting Any Phase to `main`

- [ ] `git status` confirms **0 files modified in `crates/`**.
- [ ] `loft check --json` + Naga validation pass with 0 errors across all modified/new `.loft` & `.wgsl` modules.
- [ ] `loft-tools render --blame-nan` confirms `finite_ok: true` on all beauty & AOV passes.
- [ ] Backward compatibility: with look/LUT bypass (`strength == 0`), RGBA hashes remain bit-identical to `main` (`engines/gates.json`).
- [ ] Physical gates: Passivity ($\tilde{\rho}_d + \tilde{R}_s \le 1$), Relighting material-channel invariance (0 changed pixels in `Albedo/F0/Geometry`), `0.00%` folded Kuhn tetrahedra ($\det J > 0$), `f16` vs `f32` `PSNR >= 45 dB`, and paired 6-pair p95 GPU timing under `agent-build --zero-contention`.
- [ ] Visual honesty: Open and inspect every rendered hero frame + 4-up DI Scope Plate PNG directly before claiming look-dev progress.
