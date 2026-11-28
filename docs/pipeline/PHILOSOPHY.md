# Engine vs. Data Pipeline: A Realistic Philosophy for Hybrid 3D Authoring

[`docs/PHILOSOPHY.md`](../PHILOSOPHY.md) explains why Loft's **core** stays small (~10k LOC) while `stdlib/` holds forkable renderers, physics, and materials. That answers *how the runtime avoids framework lock-in*.

It does **not** answer the harder day-to-day question we actually ran into while trying to make a cloaked heron boss look like a film character and a VIR race track drive smoothly:

> **What belongs in the real-time Engine, what belongs in an offline/interactive Data Pipeline, what belongs in external DCCs (like Blender or 3D generators), and how do LLMs actually get good at 3D work without hallucinating coordinates blind?**

This document answers that question honestly from lived experience — no hype, no pretending pure math replaces sculpting, and no pretending a GUI editor fixes shader programming.

---

## 1. What We Said We Wanted vs. What Happened in Practice

Before theorizing, here is the unvarnished evidence from two real projects built in this repository:

### Evidence A: The Cloaked Heron Boss (13 Iterations, Pure `.loft` + `stdlib/`)
- **What went brilliantly:**
  - In ~450 lines of `.loft`, we got a 77 FPS (at 1024px) / 36 FPS (at 2048px + GTAO) animated boss with 3 GPU-tessellated billowing cloth layers, exact `L = 1.00` rigid saccadic head turns, swinging lantern light, split-sum IBL, volumetric lantern halo, and zero external gigabyte asset packs.
  - When we caught engine-level gaps (two-sided backface normal bug in `surface_geometry.wgsl`, missing `DepthBuf` cloth GTAO in `Pass::Shade`, 5 cm shadow peter-panning in `shadow_soft.wgsl`, missing IQ primitives in `sculpt.loft`), we fixed the engine and `stdlib/` in minutes with tiny, clean diffs.
- **What went painfully wrong (and why we were still far from Weta/Blur VFX quality):**
  1. **Blind 3D proportions:** For 11 iterations, the heron skull looked like a vertical human skull with a chin and a beak glued to its nose, and the hood hovered 8–12 cm in midair above the crown. Why? Because an LLM editing 3D coordinates in text has no sagittal cross-section, no orthographic clay profile, and no reference silhouette overlay.
  2. **Silent geometric bugs burning GPU turns:** In v10, the capelet started 18 cm *inside* the cloak and sliced outward mid-chest. In v13, a `round_cone` dais accidentally created a 2.45 m spherical dome and `MarshGround` blew up the shadow frustum to 35.5 m (`34.7 mm/texel`). When we finally ran `loft inspect` (50 ms on CPU) and a 40-line Python clearance script, both bugs jumped out instantly — *before* rendering a pixel.
  3. **Silent exposure & specular bugs:** In v11, brighter IBL blew out the predator eye to solid white. In v13, glossy puddle clearcoat (`coat_bump`) turned the dark wet marsh into a blinding snow-white plane. One automated exposure histogram + 2D `sweep` grid would have caught both in 0.3 seconds.
  4. **Process & GPU friction:** Rendering 5 stills + 2 videos spawned 7 separate OS processes, recompiled the scene 7 times, and waited sequentially behind training jobs.

### Evidence B: VIR Autonomous Racing (`tools/loft-vir` + `.glb` Porsche + Telemetry)
- **What went brilliantly:**
  - The Porsche 911 GT3 looked immediately recognizable and sharp because it came from a real `.glb` triangle mesh with smooth normals and PBR materials — not 60 hand-typed `round_cone`s.
  - Telemetry replay, RT mirrors, deterministic camera framing, and cockpit glazing were clean engineering problems where an LLM excelled once it could inspect exact data (`convert_trace.py`, `Shot.anchor`, `history_epoch`).
- **What hurt:**
  - Track/terrain realism still needed proper multi-scale road/turf bump+roughness data, and `loft-vir` lived in a separate `RasterPbr` track rather than sharing `Vis64` seamlessly with Loft's SDFs and GPU cloth.

### The Core Lesson From Practice
**Loft's runtime and language were rarely the bottleneck.** The bottleneck was **missing data-manipulation and visual-inspection tooling around the engine**, plus trying to force hand-typed SDF math to do jobs where a `.glb` sculpt, a physics rest-bake, or a 2D cross-section tool is 10× better.

---

## 2. Two Distinct Systems: The Engine vs. The Data Pipeline

Stop lumping everything under "the engine." Real studios (Pixar USD/Presto, Weta, Houdini + Karma/Unreal) succeed because they separate **execution** from **data manipulation**:

```
┌──────────────────────────────────────────────────────────────────────┐
│                     THE DATA PIPELINE (loft-tools)                   │
│  Offline & interactive graph: Inspect · Slice · Sweep · LookDev ·    │
│  AST-Edit .loft · Import/Export .glb · Bake Physics/Textures/Meshes  │
│  Optimizes for: Fast feedback, truth, non-destructive composition    │
└───────────────────────────────┬──────────────────────────────────────┘
                                │
             Verified, readable artifacts on disk:
        .loft source · typed tables · .glb meshes · .png/.exr maps
                                │
                                ▼
┌──────────────────────────────────────────────────────────────────────┐
│                       THE ENGINE (crates/ + stdlib/)                 │
│  Compiler (AST -> IR -> WGSL) · @Space / L=1 / AD proofs ·           │
│  Generic wgpu Runner · Real-time rendering, physics laws, RL steps   │
│  Optimizes for: Frame time (ms), determinism, minimal core (~10k LOC)│
└──────────────────────────────────────────────────────────────────────┘
```

### What Belongs in the Engine (`crates/` + `stdlib/`)
- **Compiling `.loft` → fast GPU passes** (VisBuffer, Shadow, Shade, Compute, Post, PathTrace).
- **Static guarantees:** `@Space` affine checking, sound interval/Lipschitz bounds (`L = 1.00`), forward-mode AD (`jvp`), `writes` ownership, deterministic `det_*` stepping.
- **Real-time runtime execution:** drawing `Traced` SDFs, `Surface` grids, `Mesh` `.glb`s, and `@compute` physics/RL laws at 30–500 FPS.
- **Reusable shader/math/physics modules in `stdlib/`:** BSDFs, IBL, atmosphere, XPBD cloth step, noise patterns, sculpt primitives, render schedules.
- **Rule:** If it runs every frame at 60 FPS (or proves soundness of what runs every frame), it belongs in the **Engine**.

### What Belongs in the Data Pipeline (`tools/loft-tools/`)
- **Geometric & visual X-rays:** `inspect` (bounds, shadow texels, screen fill), `slice` (2D colored sagittal/horizontal cross-sections), `clearance` (exact surface-to-surface gap), `exposure` (crushed-black / blown-white histograms), `probe` (exact CPU SDF/ray queries).
- **Multi-shot look-dev capture:** `sheet` (ortho front/side/3/4/top in clay matcap + beauty), `aov` (clay/normal/ao/shadow/albedo/beauty strip), `sweep` (`M×N` parameter contact sheet in one GPU load), `lookdev` (360° light-rig turntable), `trail` (HTML evolution dashboard with swipe diffs).
- **AST-safe `.loft` data transforms:** `set-params` (write winning sweep/fit numbers back into `.loft`), `snap-ground` (seat feet/dais at `y = 0`), `auto-frame` (compute clean camera orbits), `fit-clearance` (nudge shell offsets to clear colliders).
- **Heavy asset & simulation baking:** `asset-import` (`.glb` → normalized scale + auto-fitted `L = 1` SDF capsule colliders + semantic anchor constants + `.loft` stub), `cloth-rest-bake` (run XPBD drape for 240 steps and save resting cloth state), `bake-mesh` (SDF/`Surface` → `.glb` for Blender/Unreal), `bake-tex` (procedural noise → seamless 2K PBR PNGs).
- **Rule:** If it **analyzes, visualizes, imports, bakes, optimizes, or transforms `.loft` / asset data** to help a human or LLM converge faster, it belongs in the **Data Pipeline** — NEVER hardcoded into the compiler or frame loop.

---

## 3. When to Use Each (No-Hype Decision Matrix)

A major failure mode in custom engines is ideological purity ("everything must be pure SDF!" or "everything must be a Blender mesh!"). Use the representation that actually wins for each sub-problem:

| Task | Best Choice | Why | Avoid |
| :--- | :--- | :--- | :--- |
| **Hero organic anatomy** (realistic faces, creatures, hands, vehicles, ornate props) | **External `.glb` sculpt / 3D-gen** → `loft tool asset-import` → Engine `Draw::Mesh` + auto-fit SDF collider | A 20-minute Blender sculpt or 3D-gen mesh beats 500 lines of hand-typed `round_cone`s on silhouette fidelity every time. | Hand-typing 40 blind `round_cone`s in text and hoping it looks like Weta VFX. |
| **Stylized / iconic / parametric creatures & props** (IQ-style characters, robots, procedural variants) | **Pure `.loft` SDF (`sculpt.loft`)** + **`slice` + `sheet --clay`** | Exact `L = 1` collision, analytic derivatives, infinite parametric variations, tiny KB source files. | Iterating purely on dark beauty renders without clay matcap or cross-section slices. |
| **Cloth, capes, hoods, chains, foliage** | **Pipeline `cloth-rest-bake` + Engine GPU XPBD (`stdlib/physics/`)** or **`Surface` with 3D rolled hems** | Real gravity tension folds and moving-body collision beat hand-tuned sine-wave ripples. | 0 mm open sheets with uniform `sin(u * 49)` pleats and `ao = 1.0`. |
| **Architecture, ruins, arenas, roads, tracks, terrain** | **Pure `.loft` SDF + `stdlib/noise/`** (optionally baked via `bake-tex` for ultra-fast runtime) | Infinite seeds, exact ground/wall collision, crisp parametric editing (`snap-ground`, `clearance`). | Importing 200 MB static environment meshes when 40 lines of `.loft` generate better variations. |
| **Lighting, shadows, atmosphere, stylized shaders** | **Engine `stdlib/`** + **Pipeline `aov` / `sweep` / `lookdev`** | Shader code is where LLMs are strongest; `sweep` + `aov` + `lookdev` close the visual loop in seconds. | Tweaking one float per turn and waiting for 5 separate full renders. |
| **RL / robotics / physics simulation** | **Engine headless runtime** + **Pipeline `inspect` / `asset-import` collider fitting** | Determinism, exact SDF contact, 80–500 FPS throughput, and shared shaders with visual playback. | Running slow GUI DCCs inside training loops. |

---

## 4. How the Engine and Data Pipeline Compose Cleanly

Four simple invariants keep this architecture clean instead of turning into a fragile Rube Goldberg machine:

1. **Readable, diffable files at every boundary.**
   Every pipeline step reads and writes ordinary files on disk: `.loft`, `.json`, `.glb`, `.png`, `.mp4`. No proprietary binary project database. Both `git diff` and an LLM can inspect every intermediate stage.
2. **Compile once, gate on CPU first.**
   A pipeline graph (`loft tool run`) runs fast CPU tools (`inspect`, `slice`, `clearance`) *before* requesting the GPU. If geometry clips or bounds explode, the pipeline halts in <100 ms with actionable JSON + 2D slice blueprints — zero GPU time wasted.
3. **Every mutating tool passes through `loft check`.**
   When a tool edits or generates `.loft` code (`set-params`, `snap-ground`, `asset-import`), it writes to a staging buffer and runs the Engine's own `loft check` (type checker, `@Space`, `C2` AD, Lipschitz proof). If anything fails, the original file is untouched.
4. **Non-destructive layering (Blender Modifier Stack meets Code).**
   Generated or sculpted data (an imported `.glb` skull, a baked XPBD cloth rest-state table, a baked normal map) is referenced cleanly by `.loft` code rather than pasted as 50,000 raw numbers. Re-running the pipeline updates the data layer cleanly without destroying hand-authored shaders, idle animations, or lighting.

---

## 5. Realistic Assessment: Can This Actually Unleash LLMs on 3D & Art?

Let's be brutally honest — no AI hype.

### Where LLMs Are Genuinely Pro-Level Today
1. **Systems & shader programming:** Writing GGX/Charlie BSDFs, split-sum IBL, closed-form exponential height mist, screen-space GTAO, XPBD compute solvers, and Naga-valid WGSL. An LLM writes in 5 minutes what used to take a graphics engineer days.
2. **Mathematical verification & constraint reasoning:** Writing exact `L = 1` SDF primitives, proving clearance inequalities, building kinematic idle curves, diagnosing numerical/quaternion bugs (like SO(3) SLERP vs. linear matrix averaging).
3. **Tool-graph orchestration:** Designing multi-step pipelines, running sweeps, reading structured JSON reports (`shadow_mm_per_texel`, `clipped_edges`, `min_clearance_m`, `blown_white_pct`), and iterating systematically without getting bored.
4. **High-level art direction & look-dev synthesis:** Translating cinematography principles (Rembrandt chiaroscuro, silhouette clarity, warm-vs-cool contrast, weathering, storytelling props) into concrete lighting, material, and composition changes — *when it can actually see clearly*.

### Where LLMs Genuinely Still Struggle Today
1. **Blind 3D organic sculpting in raw coordinates:** Asking an LLM to type 3D coordinates from memory for a photoreal heron face or human hand will almost always look awkward on the first 5 tries. LLMs lack a built-in 3D spatial mental canvas at millimeter resolution.
2. **Judging dark, noisy, single-angle renders:** When a render is dark black wool in moonlight from one 3/4 view, vision models miss subtle floating gaps, surface-normal flips, and proportion errors that a human Blender artist catches instantly in orthographic clay view.
3. **Micro-aesthetic taste without comparison grids:** Given one image in isolation, an LLM easily rationalizes mediocre lighting or slightly plastic roughness. Given a `4×3` parameter `sweep` or a `clay | normal | ao | beauty` AOV strip next to a reference photo, the exact same LLM makes dramatically sharper aesthetic choices.

### The Honest Verdict
**Pure text-to-SDF alone will NOT make LLMs consistently produce movie-VFX organic characters.** It will plateau around "impressive technical demo / stylized indie boss" unless an enormous number of visual turns are burned.

**Engine + Data Manipulation Pipeline + Hybrid Assets CAN genuinely cross the bar.** Here is why:
- **Imported/generated `.glb` meshes + baked XPBD cloth** eliminate the #1 LLM weakness (blind hand-typing of organic anatomy and accordion cloth folds).
- **`inspect`, `slice`, `clearance`, and `exposure`** convert 3D spatial bugs into crisp, exact signals that trigger the LLM's #1 strength (pro coding & systematic debugging).
- **`sheet --clay`, `aov`, `sweep`, and `lookdev`** give the LLM the exact same visual diagnostic modes a senior Blender/Weta look-dev artist relies on every hour.
- **AST-safe transform tools (`set-params`, `snap-ground`, `auto-frame`, `asset-import`)** let the LLM manipulate 3D scenes cleanly at a semantic level instead of brittle line-by-line float surgery.

It is not magic, and a skilled human artist with a tablet still wins on bespoke organic hero sculpting — which is why Case 5 explicitly makes **Blender Artist + LLM Co-Authoring** a first-class workflow rather than pretending humans disappear. What this architecture *does* unlock is a real, practical studio multiplier: one artist + one LLM operating a single unified Engine + Pipeline where every technical barrier melts away and every iteration compounds in `stdlib/` and `loft-tools/`.
