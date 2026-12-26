# 01 — VERA / `glslViewer` MCP Audit vs. Loft Tooling & Meta-Engine

## 1. What Patricio Gonzalez Vivo Built (Dec 2026)

- **VERA** ([patriciogonzalezvivo/vera](https://github.com/patriciogonzalezvivo/vera)): C++14 OpenGL / OpenGL ES / WebGL2 graphics framework with a command-first architecture (`vera/ui/command.h`), native MCP server (`mcpServer.h`), Unix-socket multi-instance registry (`~/.vera/mcp/`), and broker (`vera-mcp`).
- **`glslViewer`** ([patriciogonzalezvivo/glslViewer](https://github.com/patriciogonzalezvivo/glslViewer)): Embeds VERA as a submodule (`deps/vera`) and exposes MCP tools for agents:
  - Broker: `list_instances`, `launch`, `list_tools`, `call_tool`, `read_resource`, `close_instance`.
  - Instance: `run_command`, `set_shader`, `get_shader_errors` (with `GlslSourceMap`), `capture_frame` (including intermediate buffers), `diff_frames` (MAE, RMSE, PSNR, `% changed`, **changed bounding box**, heatmap), `benchmark` (whole-frame `GL_TIME_ELAPSED`), `capture_variants`, `capture_turntable`.
  - Also added `VERA_GPU=amd` to render on Mesa AMD while keeping an NVIDIA GPU free for ML/LLM workloads.

---

## 2. Honest Comparison: Loft vs. VERA / `glslViewer`

### Where Loft is already decisively ahead
1. **Modern GPU architecture (`wgpu` / WGSL / Metal / Vulkan / DX12):** Full compute passes, typed storage tables, indirect dispatch, and hardware TLAS ray queries (`crates/loft-runner/src/ray_query.rs`) vs. legacy OpenGL 3.3 / ES / WebGL2.
2. **True Meta-Engine Compiler:** `@Space` typed coordinates, physical units, interval/Lipschitz soundness checks, Naga-IR pass fusion (`naga_fuse.rs`), and CPU-vs-GPU twin verification (`tools/loft-verify/src/cpu_twin.rs`).
3. **Browser WebGPU + WASM (`extras/loft-web/` + `web/threejs_demo/`):** Runs the exact same `loft-runner` in WebAssembly on real **WebGPU** (with compute passes), packs standalone single-file offline HTML viewers (`pack.py`), and supports **shared-device, depth-composited Three.js WebGPU embedding**. *(Action item: advertise this in `AGENT_CARD.md`, `CORE.md`, and `design_docs/meta_engine.md`, where it is currently unmentioned!)*
4. **Superior Agent Debugging & Profiling (`tools/loft-tools/` + `crates/loft-cli/`):**
   - Warm zero-recompile HTTP server (`tools/loft-tools/src/serve.rs`) with `sheet`, 2D `sweep`, `aov` strips (`silhouette | clay | normal | beauty`), H.264 `clip` + 4×2 filmstrips, `/pick` (world position + row IDs), binary/JSON `/table` upload + `/dump`, `/passes` + `omit_pass` wave ablation.
   - Automatic `FrameAudit` dead-frame/exposure alarms (`pure_black`, `empty_frame`, `blown_out`, `foreground_pct`).
   - **Exploratory per-pass GPU timing already emitted on `POST /render`** (`gpu_ms`, `pass_ms` in `tools/loft-tools/src/render.rs:686–700, 757–764, 1059`).
   - **Contention-guarded formal profiling (`loft profile`):** Before/after calibrated `load_control` checks (`contended: true` never silently passes) + per-pass timestamps + shader SHA-256s.
   - **Wave-bisection NaN/Inf blame (`--blame-nan` in `tools/loft-tools/src/nan_blame.rs`):** Pinpoints exact culprit pass, wave, table, row, and float word.
   - **Multi-domain `stdlib/`:** OpenPBR, Continuum multi-scale materials, `VolField` sculpting + Hessian curvature, R-HRC GI, Marschner hair, physics/ragdoll/crowds, NeDO cloth, GPU MHR correctives, and 3D FDTD physical audio (`av-bake`).

### Where VERA / `glslViewer` still has an edge
- Legacy **WebGL2** fallback and **Raspberry Pi KMS/DRM** embedded reach.
- Live media/installation I/O (webcam/RTSP/FFmpeg textures, live audio FFT input, OSC, Looking Glass holographic quilts, WebXR).
- Native **MCP** inline-image transport and human+agent shared live-window attachment (`--mcp-listen`).
- Out-of-the-box `changed_bbox` spatial localization on live diffs.

---

## 3. Codex 6.3 Astra Adversarial Review Findings & Final Tooling Scope

An independent source-level review (`codex exec -m gpt-6.3-astra`) audited our initial ideas against `tools/loft-tools/src/*`, `crates/loft-cli/src/profile.rs`, and `crates/loft-native/src/lib.rs`, catching four critical traps:

1. **Kill `POST /benchmark`:** `POST /render` *already* returns exploratory `gpu_ms` and `pass_ms`. Adding a formal warm benchmark endpoint on `serve.rs` would contaminate stateful Physics/Motion/Audio sessions (`Session::load` uses `picture_only = true` and persists mutated tables), `Loaded::profile_frames` ignores `omit_pass`, and `load_control` executes 72+ synchronous frames against a fixed `1.10 ms` threshold—duplicating and weakening guarded `loft profile`.
2. **Kill standalone `POST /diff` — fold into `POST /render`:** Comparing two saved PNGs has zero warm-GPU advantage (CLI `loft-tools diff` already does it). Adding optional `"compare": "before.png"` (+ optional `"diff_out"`) directly at `tools/loft-tools/src/render.rs:991–1004` compares pre-encoded RGBA pixels in-memory with **zero new HTTP routes**, zero extra GPU work, and **metrics-only by default** (no 3-panel canvas allocation unless `diff_out` is requested).
3. **Kill in-process `loft-tools mcp` for now:** Mixing blocking stdin JSON-RPC with autonomous idle GPU release (`Session` drop also discards compiled pipelines) creates a second process lifecycle. If an MCP-only client ever genuinely needs MCP later, build a **stateless external adapter** talking to `loft-tools serve`.
4. **Inherited bug found in `tools/loft-tools/src/diff.rs:70–80`:** `max_mae` is currently compared against 4-decimal *rounded* `mae` instead of raw unrounded `mae`, letting tiny regressions slip past a `max_mae: 0.0` gate.

### Approved Minimal Action List (~100 LOC, 0 LOC in `crates/`, 0 new deps, 0 new routes)
- [ ] **Extract shared RGBA slice comparison helper + `changed_bbox`** (`[x0, y0, x1, y1]` exclusive, `null` when unchanged, matching `d_max > 5` threshold, preserving `max_channel_delta`) in `tools/loft-tools/src/diff.rs`.
- [ ] **Fix `max_mae` comparison** to test raw unrounded MAE in `tools/loft-tools/src/diff.rs`.
- [ ] **Add optional `compare` (+ optional `diff_out`)** to still `render` in `tools/loft-tools/src/render.rs:991–1004` (metrics-only by default, lossless PNG baseline only).
- [ ] **Document existing capabilities:**
  - Document `gpu_ms`/`pass_ms` and `compare`/`changed_bbox` in `docs/pipeline/LOFT_TOOLS_GUIDE.md`.
  - Add short pointers to `extras/loft-web/` (WASM+WebGPU + `pack.py`) and `web/threejs_demo/` in `AGENT_CARD.md`, `CORE.md`, and `design_docs/meta_engine.md`.

### Explicit Rejections & Pull-Driven Backlog
- **Hard reject:** `glslViewer` integration, OpenGL path, 3D Gaussian Splatting (`gsplat`), webcam/RTSP/OSC/XR/Looking Glass, `set_shader`, `turntable`, `POST /benchmark`, standalone `POST /diff`, in-process MCP.
- **Defer:** `loft play --listen` (`play --watch` already handles hot-reload without touching `crates/loft-cli/src/play.rs`).
- **Pull-driven `stdlib/` backlog only:** Jump Flood Algorithm (JFA) and Push-Pull / Poisson Fill—write only when a measured bottleneck (e.g., `fit_silhouette.py`) or concrete seam artifact (`impostor.loft`) demands them.
