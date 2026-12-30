# Loft v0.10 Tools & External Authoring Guide (Including Epic Tree Models)

> **Audience:** Agents and engineers in external repositories (e.g. `car_self_driving` / `loft_race_app`) using **Loft v0.10.0** to design, live-sculpt, look-dev, bake, and verify procedural 3D assets and `.glb` models.
>
> **Start here for stdlib discovery:** [stdlib/INDEX.md](../../stdlib/INDEX.md) (87-line progressive-disclosure catalog — never grep the whole `stdlib/` tree).

---

## 1. Binaries & Build Commands

From the Loft workspace (`/Users/nicholasbardy/git/_wt/v3-vir-integrate`, tag `v0.10.0`):

```bash
# Build fast optimized CLI + look-dev pipeline binaries (one-time per version)
CARGO_BUILD_JOBS=2 tools/dev.sh build loft-cli --fast
CARGO_BUILD_JOBS=2 tools/dev.sh build loft-tools --fast

# Binaries produced:
#   target/lab/loft        — compiler, checker, live viewport, .glb renderer & profiler
#   target/lab/loft-tools  — zero-recompile HTTP sculpt server (`serve`) & multi-shot DAG runner (`run`)
```

Always wrap GPU-heavy commands in `~/.local/bin/agent-build --gpu` (or `tools/gpu_lock.sh` inside Loft) when sharing the host GPU.

---

## 2. Core CLI & Zero-Recompile Look-Dev Loop

### A. Instant Static & GPU-Bundle Check (`loft check`)
```bash
# Typecheck + @Space + interval Lipschitz + CPU GPU-bundle lowering dry-run (catches WGSL/table bugs in milliseconds):
target/lab/loft check my_asset.loft
```

### B. Zero-Recompile Live Sculpt Server (`loft-tools serve` — **~15 ms/view**)
Instead of recompiling shaders on every parameter tweak, keep the compiled `wgpu` pipelines hot in VRAM and nudge `param` floats over HTTP. Auto-releases GPU after `--idle-timeout` seconds (default `180`).

```bash
# 1. Launch once (~1.5s initial compile, warms Beauty + Normal pipelines):
target/lab/loft-tools serve my_tree.loft --port 7742 --size 512x512 --out-dir out/tree_dev --idle-timeout 180
```

**4-View Sculpt Sheet (`Front | 3/4 | Side | Clay 3/4`) in ~60 ms total:**
```bash
curl -s http://127.0.0.1:7742/render -H 'content-type: application/json' -d '{
  "out": "round_01.png",
  "size": "512x512",
  "live": { "trunk_r": 0.62, "bough_spread": 4.4, "crown_r": 5.2, "bark_depth": 0.045 },
  "sheet": [
    { "live": { "cam_yaw": 0.0 } },
    { "live": { "cam_yaw": 0.65 } },
    { "live": { "cam_yaw": 1.57 } },
    { "live": { "cam_yaw": -0.65 }, "clay": true }
  ]
}'
```

**4-Panel Diagnostic AOV Strip (`Silhouette | Clay | Normal | Beauty`):**
```bash
curl -s http://127.0.0.1:7742/render -H 'content-type: application/json' -d '{
  "out": "aov_check.png",
  "size": "512x512",
  "aov": ["silhouette", "clay", "normal", "beauty"]
}'
```

**2D Species / Parameter Sweep Grid:**
```bash
curl -s http://127.0.0.1:7742/render -H 'content-type: application/json' -d '{
  "out": "species_grid.png",
  "size": "480x360",
  "sweep": { "crown_r": [2.8, 4.2, 5.8], "trunk_r": [0.35, 0.58, 0.85] }
}'
```

### Fit geometry to silhouettes

Run the [bounded fitting tool](../../tools/loft-verify/fit_silhouette.py) from
the checkout with a built `loft-tools`. It starts and stops its own local server.

```sh
tools/gpu_lock.sh --gpu-burst --cpu-cores 1 --max-minutes 3 "rhino fit" \
  uv run --script tools/loft-verify/fit_silhouette.py \
  scenes/stormwall_armies_v7/fit.json --out out/rhino_fit
```

The [example](../../scenes/stormwall_armies_v7/fit.json) renders known
synthetic targets. For real references remove `target` and give each view a
`mask` path relative to the JSON file. Use opaque dark foreground on light
background, at the requested resolution. Register each camera and pose first.
Use distinct `t` values for views and hold out a genuinely different angle.
Ensure the scene's Normal AOV has a black background and no ground plane.

Each `params` or optional `sculpt` entry is a scalar with
`[minimum, initial, maximum]` inside its declared range. The tool uses `set` for each candidate so the compiler recomputes bounds.
It reuses a compiled candidate across views. It searches one axis at a time, first in quarter-span
steps, then halving the step per level. The optional second stage freezes
the global fit while searching local sculpt controls. The objective averages
the two directed mean nearest-contour distances, divided by the longest side
of the reference bounding box. Per view, optional `landmarks` add mean
distance from annotated boundary points to the candidate contour. Optional
`inside` and `outside` constrain pixel occupancy. All three take lists of
integer `[x,y]` coordinates from top left. These checks cannot certify 3D
contact or anatomical correctness.

Inspect the stage clay WebPs and `fit.json` in the output directory.
A null held-out error records a violated occupancy constraint. Compare all
held-out scores manually before adopting settings. No source is rewritten.
Keep the input spec and reference masks separate from the output directory.

**Hot-Reload Structural Edits & Clean Shutdown:**
```bash
curl -s -X POST http://127.0.0.1:7742/reload   # after editing SDF structure in .loft
curl -s -X POST http://127.0.0.1:7742/quit     # release GPU immediately
```

### C. Single-Session Multi-Shot DAGs (`loft-tools run`)
For reproducible look-dev trails, run one JSON DAG with `inspect`, `slice`, `render` (`still`/`aov`/`sheet`/`sweep`), `clip` (H.264 MP4 + automatic 4×2 contact-sheet filmstrip), `diff`, and `trail` (self-contained HTML report):
```bash
target/lab/loft-tools run my_pipeline.json
```

### D. Native `.glb` Visual Parity Check (`loft still` / `play` / `bench`)
Verify any exported `.glb` directly on Loft's `RasterPbr` engine (the exact same `loft-runner` + `loft-gltf` stack linked by `loft_race_app`):
```bash
target/lab/loft still path/to/oak_hero.glb out/oak_check.png --size 1280x800
target/lab/loft play  path/to/oak_hero.glb --watch
target/lab/loft bench path/to/oak_hero.glb --warmup 8 --frames 60
```

---

## 3. Making Epic Tree Models for the Car Game (`loft_race_app` / VIR)

`loft_race_app` places Virginia Piedmont trees from `assets/vir_lidar_trees.json` (`[x, y, z, height, crown_r, lean_x, lean_z, species_id, seed]`) across White Oak, Red Oak, Red Maple, Loblolly Pine, and the iconic **VIR Oak Tree**. Loft v0.10 gives you four composable subsystems to jump straight past blobby spheres into unmistakable hero & forest trees:

### Step 1 — Parametric Branching Skeleton + Organic Bark (`stdlib/foliage/trees.loft` + `stdlib/field/`)
Start from `stdlib::foliage::trees` (`tapered_trunk`, `tree_branches`, `foliage_crown`, `tree_sdf`, `tree_bark`, `foliage_leaf`) and layer Loft v0.10's **`VolField` residual sculpting** (`stdlib/field/`) on the trunk, root flare, and primary boughs:

1. **Bake base tree trunk + buttress roots + primary boughs into a `96³` `VolField` on Frame 0 (~1.5 ms)** via `vol_build_custom(field, sculpt_fn, bmin_*, bmax_*, pde_smooth, pde_erode)`.
2. **Carve gnarled bark & ancient oak character with pure-`.loft` brushes (`stdlib/field/brushes.loft`):**
   - `brush_flute_ribs` — deep vertical bark furrows twisting organically up the trunk and flaring into root buttresses.
   - `brush_voronoi_fracture` — blocky fissured plates for mature White Oak / Red Oak bark.
   - `brush_crease_spline` — deep root-crotch creases and fork scars where primary boughs split off the leader.
   - `brush_clay_buildup` / `brush_scar_gouge` — gnarled burls, healed branch knots, and lightning/weather scars.
   - Pair with `stdlib::frames::transport::{frame, transport}` (**Bishop parallel transport**) when sweeping curved limbs/roots so vertical trunks and arched boughs NEVER suffer 90° gimbal-flip twists!
3. **Shade UV-free with the O(1) Hessian Shape Operator (`vol_draw_custom`):**
   - `vol_draw_custom` passes `(mean_h, gauss_k, cavity, thickness)` + principal curvature direction `d1` directly into your `.loft` `shade_fn`:
     - **`cavity` (concave crevices)** → dark moist bark fissures + Virginia forest-floor moss/lichen settling into deep root hollows and upward-facing (`n.y > 0.35`) branch forks.
     - **`mean_h > 0` (convex ridges)** → sun-bleached silver-grey bark highlights along outer ridge crests.
     - **`d1` (principal curvature flow)** → aligns micro-bark grain and woodpecker/weather streaks automatically along curved branches with **zero UV seams**.

### Step 2 — Iterate Proportions Live (`Silhouette` & `Clay` Gate First!)
Follow the strict visual craft gate before touching leaf colors or textures:
1. Start `loft-tools serve` on your species archetype `.loft` file (`oak_hero.loft`, `maple.loft`, `loblolly_pine.loft`).
2. Render a **4-view Sculpt Sheet** (`Front | 3/4 | 90° Side | Clay`) and a **`silhouette | clay | normal | beauty` AOV strip**.
3. Check the **Silhouette** first:
   - Does a White Oak have a wide spreading crown (`crown_r ≈ 0.45 * h`), low stout trunk, flared buttress roots, and visible negative-space sky pockets between major leaf clusters?
   - Does a Loblolly Pine have a tall straight bare lower trunk, high tiered horizontal needle pads, and a jagged spire silhouette?
   - Never ship uniform round lollipop blobs — carve asymmetric negative-space sky gaps between 5–9 distinct canopy bough clusters!
4. Run a `sweep` contact sheet across `(height, crown_r)` or `seed` to verify 6–9 silhouettes simultaneously.

### Step 3 — Two-Sided Subsurface Foliage & Game-Ready Baking (`mesh_bake` + `impostor`)
For **120 FPS** across thousands of `vir_lidar_trees.json` trees in `loft_race_app` (`RasterPbrInstanced`):

| Distance Tier | Representation | Loft v0.10 Building Block |
|---|---|---|
| **Hero / Trackside (0–60 m, e.g. VIR Oak Tree)** | Sculpted trunk + primary boughs mesh + layered alpha-tested/clustered leaf cards | `stdlib/geometry/mesh_bake.loft` (`BakeMeshSurfaceNets` + `surface_nets.wgsl` → `MeshVertexRow` / `MeshTriRow` with finite-diff normals) + `stdlib::foliage::trees::foliage_leaf` (chlorophyll SSS translucency + waxy GGX + grazing sheen) |
| **Midfield Grove (60–220 m)** | Low-poly tapered trunk + ruffled multi-lobe cluster mesh (`FoliageInstanceRow`) | `stdlib/foliage/trees.loft` (`FoliageInstanceRow`, 64 B) + `stdlib/cull/cull.loft` (GPU frustum + Hi-Z LOD culling) |
| **Far Forest & Horizon (220 m+)** | **8×8 Octahedral Hemisphere Impostor Atlas** (64 baked views, 3-view barycentric blend, full 3D parallax & dynamic sun lighting!) | `stdlib/geometry/impostor.loft` (`BakeImpostorAtlas`, `oct_hemi_encode/decode`, `oct_bary_weights`, `ImpostorInstanceRow` 64 B) |

**Starter Minimal Tree Sculpt Scene (`tree_oak_hero.loft`):**
```loft
use stdlib::engines::realtime::Realtime
use stdlib::foliage::trees::{tapered_trunk, tree_branches, foliage_crown, tree_bark, foliage_leaf}
use stdlib::lighting::lookdev::{lookdev_shade}
use stdlib::post::bloom::bloom_present

param cam_yaw: f = 0.55
param trunk_h: f = 4.2
param trunk_r: f = 0.58
param crown_r: f = 4.6
param seed: f = 1.7

kind PiedmontOak @World (at: p3@World) {
  shape(q, n) {
    let lean = [0.06, -0.04]
    let fork = at + v3(lean.x * trunk_h * 0.85, trunk_h * 0.85, lean.y * trunk_h * 0.85)@World
    let crown_c = at + v3(lean.x * trunk_h, trunk_h + crown_r * 0.45, lean.y * trunk_h)@World
    let bark = tree_bark([0.22, 0.18, 0.14], 0.88)
    let leaves = foliage_leaf([0.16, 0.30, 0.10], 0.65, 0.52)
    union(0.14) {
      tapered_trunk(q, at, trunk_h, trunk_r, trunk_r * 0.44, lean) with bark
      tree_branches(q, fork, crown_r * 0.78, crown_r * 0.62, trunk_r * 0.38, trunk_r * 0.10, seed) with bark
      foliage_crown(q, crown_c, crown_r, 0.78, seed) with leaves
    }
  }
}

build { emit PiedmontOak(at: [0.0, 0.0, 0.0]@World) }
camera {
  at: [sin(cam_yaw) * 16.0, 6.2, cos(cam_yaw) * 16.0]@World,
  look: [0.0, 5.2, 0.0]@World,
  fov: 38deg,
}
```
*(To add sculpted deep bark fissures & Hessian moss, replace the wood branch with `vol_build_custom` + `stdlib::field::brushes::{brush_flute_ribs, brush_voronoi_fracture}` + `vol_draw_custom`, as demonstrated in [scenes/hero_astra62.loft](../../scenes/hero_astra62.loft) and [scenes/frontier_tool_smoke.loft](../../scenes/frontier_tool_smoke.loft).)*

---

## 4. Cross-Platform GPU Guardrails (Apple Metal + Vulkan + DX12)

1. **NEVER write `pow(x, 2.0)` if `x` can be negative:** Apple Metal evaluates `pow(neg, float)` to `NaN` (renders pitch black). Always square explicitly (`let u = ...; u * u`) and clamp `pow(max(base, 1e-5), exp)`.
2. **Custom `light` callbacks:** Always include `eval_bsdf(b, n, v, [0.0, 0.0, 0.0])` to collect `emit_lobe` radiance, and horizon-clamp `v` (`dot(n, v) >= 0.08`) to avoid GGX grazing collapse.
3. **Workgroup & Shared-Memory Portability:** Keep 3D compute workgroups at `(4, 4, 4)` (`64 <= 384`), 2D tiles at `(8, 8)`, and workgroup shared memory `< 16 KiB` (default WebGPU/Metal limit).
4. **Canonical Reference Scenes in Loft v0.10.0:**
   - `scenes/frontier_tool_smoke.loft` — minimal `vol_build_custom` + `brushes.loft` + `vol_draw_custom` smoke test.
   - `scenes/hero_astra62.loft` / `scenes/hero_neon.loft` — full `VolField` + Hessian PBR + 2-layer cloth + Bishop hair look-dev showcases.
   - `scenes/pixar_hero.loft` — live `loft-tools serve` 4-view Sculpt Sheet + `pixar_eye_bsdf` + `pixar_hair_*` showcase.
