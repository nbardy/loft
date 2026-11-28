# Case 2: Digital-Twin Simulation & RL Training (VIR Autonomous Racing)

> **Grounded in reality:** `tools/loft-vir`, `tools/vir/convert_trace.py`, Porsche 911 GT3 `.glb` mesh, RT mirrors, and headless RL training rollouts.

---

## 1. The Goal
Run a physically faithful digital twin of Virginia International Raceway (VIR) that serves **three radically different consumers from one source of truth**:
1. **Headless RL policy training** (`60–500 FPS` batched observation rendering, zero UI, deterministic frames).
2. **Engineering & replay inspection** (deterministic cockpit/chase/TV-cam MP4s from real or simulated telemetry, crisp RT mirrors, zero camera jitter).
3. **Interactive stereo XR / cockpit driving** (head-tracked stereo views, realistic road/curb/grass PBR).

## 2. Why Engine vs. Data Pipeline Separation Is Mandatory Here

In racing and robotics, mixing offline data conditioning into the real-time renderer causes subtle, catastrophic bugs (like the telemetry yaw-wrap stutter we tracked down when linear matrix averaging replaced SO(3) SLERP during trace downsampling!).

### What Belongs in the **Data Pipeline (`loft-tools` + `tools/vir/`)**
1. **Telemetry Conditioning (`trace-convert`):** Downsamples high-rate physics logs using exact SO(3) quaternion SLERP, validates monotonic timestamps and origin anchors, and emits a compact binary/JSON replay table + sanity report (catching NaNs, velocity spikes, and coordinate frame mismatches before a single frame renders).
2. **Track & Vehicle Asset Prep (`asset-import`):**
   - Imports the Porsche 911 GT3 `.glb` (preserving interior cockpit glass, smooth normals, tangent frames, and wheel pivots).
   - Validates wheel-to-asphalt grounding (`snap-ground` / `clearance`) so tires neither float nor sink into the track mesh.
3. **Procedural-to-Texture Surface Baking (`bake-tex`):**
   - Evaluates `stdlib/noise/pattern.loft`'s `asphalt_bump` (aggregate micro-gravel + rubber racing groove + tar cracks) and `turf_bump` (directional mowed grass + worn verge) offline into seamless 2K albedo/normal/roughness maps — giving photoreal road/grass grip readability at **near-zero per-frame ALU cost** during 300 FPS RL training!
4. **Automated Determinism & Framing Audit (`inspect` + `diff`):**
   - Verifies cockpit camera sits cleanly behind the windshield (`clear_fov`, mirror visibility coverage `%`, `history_epoch` reset on camera cuts) and compares frame hashes across driver/platform runs.

### What Belongs in the **Engine (`crates/` + `stdlib/`)**
- **One shared GPU scene, multiple forkable schedules:**
  - `RasterPbrRt`: full cockpit glazing + 2-cascade CSM + hardware TLAS ray-traced side/rearview mirrors + FXAA/TAA for interactive driving and showcase videos.
  - `RasterRlFast`: stripped-down schedule dropping RT mirrors, glass refraction, and post bloom while keeping identical geometry, camera projection, and lighting contrast — maximizing RL rollout throughput on Metal (M4) or NVIDIA Vulkan/CUDA!
- **Deterministic stepping:** `history_epoch` resets temporal state cleanly on shot/episode resets so RL observations never bleed across episode boundaries.

## 3. Where LLMs Excel vs. Real Limits Here
- **LLMs are superhuman here:** Almost every bottleneck in digital-twin sim/RL is a **systems, math, coordinate-frame, or shader-optimization problem** (SO(3) SLERP downsampling, CSM cascade splits, `wgpu::Limits` for NVIDIA Vulkan, deterministic camera anchors, zero-copy Vulkan→CUDA DLPack design). An LLM paired with `inspect` + automated replay diffs can debug and optimize this stack faster than most human teams.
- **Real limit:** Track geometry fidelity (exact VIR elevation camber, curbing profiles, treeline placement) still depends on real LiDAR / photogrammetry / CAD source data ingested through the Data Pipeline — procedural guesses cannot invent a real racetrack's millimeter bumps.
