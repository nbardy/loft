# Export Formats, Interop & Editable Artifacts

A manipulation pipeline is only as useful as the files it can **export cleanly, let you edit with the best tool for the job, and ingest back without friction**.

This catalog maps every exportable artifact type in `loft-tools`, who edits it, what tools open it, and how it round-trips.

---

## 1. `.loft` Source & Refactor Exports (Edited by LLMs & Engineers)

| Export Artifact | Produced By | What's Inside | How You Edit & Use It |
| :--- | :--- | :--- | :--- |
| **`*.gen.loft`** | `asset-import hero.glb` | `Draw::Mesh` declaration, 8–16 auto-fitted exact `L = 1.00` SDF capsule colliders, named `ANCHOR_*` constants (`CROWN`, `NECK`, `SHOULDERS`, `GRIP`), meter-scale metadata | Do **not** edit directly; import into your hand-authored scene `.loft` so Blender re-exports refresh cleanly |
| **`*_rig.loft`** | `extract-rig` | Converts hardcoded world-space offsets into a clean `@Space` kinematic frame tree (`root -> torso -> neck -> head`) | Edit pose angles, add breathing/idle laws, attach garments relationally |
| **`*.mat.loft`** | `extract-material` | Standalone reusable BSDF/material function + a 20-line material-ball test scene | Share across scenes or graduate into `stdlib/materials/` |
| **Patched `*.loft`** | `set-params`, `snap-ground`, `auto-frame`, `fit-clearance` | AST-span-updated `param` defaults, grounded `emit` Y coords, or fitted `orbit(...)` | Validated atomically by `loft check` before writing; clean 1–5 line `git diff` |

---

## 2. 3D Geometry Exports (Edited in Blender, ZBrush, Houdini, Unreal, Godot)

| Export Artifact | Produced By | Technical Details | Round-Trip / Downstream Use |
| :--- | :--- | :--- | :--- |
| **`.glb` / `.gltf`** | `bake-mesh` | • For `Surface` & XPBD `ClothNodes`: direct exact quad→triangulation with analytical UVs & smooth normals.<br>• For `Traced` SDFs: Dual Contouring / Surface Nets over the derived AABB with sharp-feature normal preservation + optional auto-UV unwrap.<br>• Embeds baked PBR textures (`albedo`, `normal`, `roughness`, `ao`) when `--with-textures` is set. | • Open directly in **Blender** to sculpt organic refinements, paint masks, or pose.<br>• Drop straight into **Unreal / Unity / Godot / Vision Pro**.<br>• Re-import refined sculpt back into Loft via `asset-import`! |
| **`*.cage.json` / `.obj` Lattice** | `export-cage` | Low-res `4×4×4` (or `5×5×5`) FFD control lattice wrapped tightly around a selected `kind`'s AABB | Pull a handful of control points in Blender or JSON to reshape an SDF skull/hood silhouette while keeping 100% live procedural detail underneath |
| **`.usda` (ASCII USD)** *(Wave 3+)* | `export-usd` | Human- and LLM-readable USD scene hierarchy referencing `.glb` assets, transforms, cameras, and light rigs | Studio-standard interchange with Houdini, Blender, Maya, Unreal, and Apple RealityKit (Vision Pro) |

---

## 3. 2D Texture, Mask & Blueprint Exports (Edited in Photoshop, Blender, Procreate, or Vision Models)

| Export Artifact | Produced By | What's Inside | How You Edit & Use It |
| :--- | :--- | :--- | :--- |
| **PBR Texture Pack** (`albedo.png`, `normal.png`, `roughness.png`, `ao.png`, `height.exr`) | `bake-tex` | Seamless tileable 1K/2K/4K maps baked from any `stdlib/noise/pattern.loft` function (`medieval_wool_bump`, `asphalt_bump`, `turf_bump`, `stone_bump`) | • Paint custom mud, blood, embroidery, racing skidmarks, or logos in Photoshop/Procreate/Blender.<br>• Use at runtime for ultra-fast 300 FPS RL rendering instead of heavy multi-octave procedural shader math. |
| **UV Layout + Part-ID Mask** (`uv_guide.png`, `uv_normal.png`) | `uv-template` | Wireframe UV islands + seam borders + tangent-space normal/AO bake for a `Surface` garment or `.glb` mesh | • Paint exact border embroidery, battle scars, or car liveries aligned to exact UVs.<br>• Feed into a 2D image-diffusion / ControlNet paint-over pipeline and re-project directly back onto the Loft surface! |
| **2D Cross-Section Blueprints** (`slice_x0.png`, `slice_y182.png`) | `slice` | Exact orthographic 2D cut through SDFs and `Surface` patches with distinct bright colors per `kind`, 5 cm millimeter grid, and min-clearance callouts | Visual X-ray for both humans and multimodal LLMs — spots floating hoods, nested garment collisions, and awkward skull silhouettes in <100 ms on CPU |
| **Multi-View Contact Sheets & AOV Strips** (`sheet.png`, `aov_strip.png`, `sweep_grid.png`) | `sheet`, `aov`, `sweep` | Labeled grids: `Front / Side / 3Q / Top / Closeup` in Clay Matcap + Beauty; `Clay / Normal / AO / Shadow / Albedo / Beauty`; `M×N` live `param` sweeps | Fast visual review and comparison — turns 12 sequential tweak-and-render iterations into 1 image inspection |

---

## 4. Physics, Animation & ML Dataset Exports

| Export Artifact | Produced By | What's Inside | How You Edit & Use It |
| :--- | :--- | :--- | :--- |
| **Cloth Rest-State / Sim Cache** (`*.clothbin` + `*.pins.json`) | `cloth-rest-bake` | Settled `ClothNode` positions/normals/UVs from GPU XPBD simulation + editable JSON pin constraints | Edit pins or trim masks in JSON; replay settled organic drapery in `.loft` at 80 FPS with zero sine-wave artifacts |
| **Telemetry / Motion Tables** (`*.trace.bin` + `*.meta.json`) | `trace-convert` (e.g., `tools/vir/convert_trace.py`) | Validated, SO(3)-SLERP-resampled pose timelines (`pos, quat, vel, steering, wheel_angles`) | Inspect/slice/filter in Python/DuckDB; replay deterministically in Loft `clip` or `play` |
| **Training Rollout Bundles** (`frame_XXX_{rgb,depth,normal,id}.png` + `poses.jsonl`) | `clip --dataset` | Synchronized multi-AOV frames + exact camera matrices + world state JSONL + `blake3` identity hash | Direct input to RL policies, world models, depth/normal estimators, and neural relighting |

---

## 5. Review & Shareable Exports

| Export Artifact | Produced By | What's Inside |
| :--- | :--- | :--- |
| **H.264 / ProRes Look-Dev Video** (`*.mp4`) | `clip`, `lookdev` | Universal QuickTime/browser H.264 (`yuv420p`, `-crf 17`, `+faststart`) idle clips and 360° light-orbit turntables |
| **Interactive Trail Dashboard** (`trail.html`) | `trail` | Self-contained HTML log of every version: embedded looping videos, AOV tabs, before/after swipe-diff slider, `inspect` & `exposure` telemetry, and git commit hashes |
