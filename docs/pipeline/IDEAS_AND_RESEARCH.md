# Deep Cuts & Exploration Notes: High-Leverage Tooling Ideas (and Traps to Avoid)

Brainstorming notes on what else we can add to the **Engine + Data Pipeline** stack as it matures — each rated honestly by **real-world leverage vs. complexity**, plus a clear list of tempting traps to skip.

---

## High-Leverage Ideas Worth Building

### 1. Editable FFD Deformation Cages Over Procedural SDFs (`export-cage` + `eval_cage`) — *Very High Leverage*
- **The problem:** Sometimes a procedural SDF creature (like our Heron skull) is 85% right, and you just want to pull the cheekbone out 8 mm, narrow the jaw 5 mm, and sweep the occiput back 2 cm — without converting the whole thing into a 100k-triangle mesh or untangling 15 overlapping `round_cone` coordinates.
- **The trick:** Wrap a `4×4×4` Free-Form Deformation lattice (`64` `vec3` offsets = ~2 KB of JSON) around the local head space.
  - **In Loft (`stdlib/sdf/cage.loft`):** Smooth tricubic B-spline warp `q' = q - eval_cage(q)` (Lipschitz bound computed automatically from max Jacobian norm of the 64 control points!).
  - **In Blender:** A tiny 40-line Blender addon imports/exports `*.cage.json` as a native Blender Lattice over a preview mesh. An artist pulls 3 points in 30 seconds, hits save, and Loft hot-reloads with 100% live procedural feathers, eyes, beak seams, and animations intact!
  - **For LLMs / Optimizers:** 64 smooth regional control points are vastly easier to optimize against a reference silhouette than 30 entangled primitive equations.

### 2. Automated Exposure, Contrast & Silhouette Quality Gates (`exposure` + `diff-scene`) — *Very High Leverage, Tiny Cost*
- **Real bug we just hit in v13:** `MarshGround` puddle clearcoat blew out to 100% snow-white, and `eye_mat` cornea reflection painted a white half-moon over the slit pupil.
- **How a 60-line tool prevents this forever:**
  - Read `ColorHdr` + `Vis64` (`part_id`) after 1 frame and emit per-kind stats:
    - `median_luma`, `p95_luma`, `crushed_black_pct (< 0.005)`, `blown_white_pct (> 0.98)`
    - `pixel_count`, `screen_bbox`, `edge_clip_warning`
  - **Visual regression diff (`diff-scene`):** Given `commit A` vs `commit B`, renders side-by-side beauty + false-color pixel delta heatmap + table of metric deltas (`FPS`, `L_max`, `shadow_mm`, `blown_white_pct`). Catches accidental regressions (like a lighting tweak blowing out the ground or an eye!) automatically.

### 3. Lightweight Semantic Part Tags (`@part("beak")`, `@part("eye")`, `@part("hood_cuff")`) — *High Leverage*
- Right now `Vis64` identifies `kind` + `row` (`WardenHead`), so exposure and clearance reports can't distinguish the **eye** from the **beak** inside `WardenHead`.
- Adding an optional lightweight material/union tag (packed into the `ID` AOV pass only, zero beauty-frame cost!) lets `loft tool inspect` and `loft tool exposure` report:
  - `"part eye: 64% pixels clipped > 0.98 (blown specular)"`
  - `"part beak vs hood_cuff: min clearance +0.024 m"`
  - `"part brooch: 0.0% visible from front camera (occluded by collar!)"` *(would have instantly caught v10's buried brooch!)*

### 4. Differentiable / Derivative-Free Parameter Fitting (`loft tool fit`) — *High Leverage for Look-Dev & Framing*
- Many painful iteration loops are actually **low-dimensional continuous optimization problems** (`3–10` exposed `param`s):
  - **Geometric fit:** *"Adjust `capelet_rx_top` and `collar_r` to minimize gap variance while keeping `clearance >= 0.020 m`."*
  - **Framing & exposure fit:** *"Adjust `lantern_gain`, `rim_gain`, and `marsh_rough` so hero face p90 luma is `0.65`, marsh p90 luma is `0.18`, and `blown_white_pct < 0.5%`."*
  - **Reference silhouette fit:** *"Adjust 8 skull/beak `param`s (`culmen_slope`, `crown_flat`, `beak_len`, ...) to maximize IoU against `ref/great_blue_heron_side_mask.png`."*
- Because Loft renders a headless `320×180` silhouette/frame in ~2 ms, 100 CMA-ES or Nelder-Mead evaluations take **~0.2 seconds** inside one GPU session!

### 5. UV Paint-Over & Diffusion Texture Bridge (`uv-template` ↔ 2D Painter / ControlNet) — *High Leverage for Rich Surface Storytelling*
- Procedural noise (`warped_fbm`, `medieval_wool_bump`, `stone_bump`) is amazing for micro-grain and physical roughness, **but weak at storytelling artwork**: Celtic/gothic embroidery patterns along a hem, battle-damaged heraldry on a shield, painted track signage/curbs on VIR, or realistic feather plumage markings.
- Pipeline loop:
  1. `loft tool uv-template` exports `uv_guide.png` + `uv_normal.png` + `uv_ao.png`.
  2. Artist paints in Procreate/Photoshop — **or** a 2D texture-generation/diffusion tool generates a seamless tile or UV-aligned paint-over conditioned on `uv_normal.png` + `uv_ao.png`.
  3. Loft loads the resulting `albedo`/`mask` texture and blends it with live procedural micro-detail and dynamic lighting!

### 6. Reusable Named Pipeline Presets (`presets/*.json`) — *High Ergonomics*
- Instead of writing a 40-line JSON graph every time, ship 5 composable standard recipes:
  - `@fast-gate` — CPU-only `inspect` + `slice` + `clearance` (<100 ms, zero GPU)
  - `@char-lookdev` — `@fast-gate` + `aov` + `exposure` + `sheet --clay` + `lookdev` turntable + `trail`
  - `@material-sweep` — `sweep` grid + `exposure` + `trail`
  - `@blender-sync` — `asset-import` + `clearance` + `slice` + `sheet`
  - `@world-audit` — `inspect` + `snap-ground --dry-run` + shadow texel check + 4-corner `sheet`

### 7. Human-in-the-Loop Interactive HUD (`loft play --watch --hud`) — *High Leverage for Co-Authoring*
- Keep it radically minimal (NOT a Blender clone — <500 LOC overlay or local WebSocket web panel):
  - Auto-generated sliders for every `param` in the `.loft` file (live uniform update at 60 FPS + "Save to `.loft`" button calling `set-params`).
  - **Click-to-pick 3D world point (`Shift+Click`):** copies `[x, y, z]@World`, `kind`, `row`, `uv`, and `normal` straight to clipboard so a human can point at a pixel and tell an LLM *"put the lantern hook here"*.
  - Toggle buttons for `Beauty / Clay / Normal / AO / Shadow / Depth` AOVs + live `Orbit Sun` drag!

---

## Tempting Traps to Explicitly Avoid (YAGNI)

1. **Building a full 3D sculpting / keyframing GUI inside Loft:** Blender has 30 years of brush/retopo/rigging polish and is free. Round-trip `.glb` + `.cage.json` + `.png` masks cleanly instead of reinventing a worse Blender.
2. **Letting an LLM directly edit raw vertex arrays or 50,000-line `.obj` files:** Huge token waste, zero semantic meaning. Keep meshes binary (`.glb`) and expose semantic anchors, cages, capsules, and `param`s to the LLM.
3. **Baking pipeline tools into the core Rust compiler (`crates/`):** Keep `crates/` tiny (~10k LOC). Every pipeline tool lives in `tools/loft-tools/` (or `stdlib/`).
4. **Regenerating whole human-edited `.loft` files:** Always use `.gen.loft` imports, external delta data (`.cage.json`, `.png` masks, `.clothbin`), or strict AST-span patches on `param`/`emit`/`orbit`.
5. **Over-hyping pure-SDF photoreal humans/creatures:** Use pure `.loft` SDFs where they dominate (worlds, architecture, stylized characters, physics/collision proxies, parametric props); use hybrid `.glb` + XPBD cloth + Loft shaders when photoreal organic hero fidelity is the goal.
