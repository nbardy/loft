# Case 5: Human Blender Artist + LLM Co-Authoring Round-Trip

> **The realistic studio workflow: let the human sculpt by eye, let the LLM engineer the shaders, physics, rigs, lighting, and verification.**

---

## 1. The Premise (No False Dichotomy)
"Blender vs. Code" is a false choice:
- **A skilled human artist in Blender/ZBrush** can sculpt an expressive creature head, tweak a dramatic silhouette curve, or block out a composition by eye in 20 minutes — work that takes an LLM 15 awkward coordinate guesses.
- **An LLM in Loft** can write a custom GGX+Charlie wool BSDF, wire XPBD GPU cloth drape over fitted body colliders, build a 3-point chiaroscuro lighting rig with volumetric mist, add a saccadic idle animation, prove `L = 1` collision bounds, and run a 12-variant look-dev sweep in 5 minutes — work that takes a solo artist days of node graphs and Python scripting.

The Data Pipeline (`loft-tools`) is the **lossless handshake** between the two.

---

## 2. The Concrete Round-Trip Workflow

### Step 1: Human Artist Sculpts / Blocks Out in Blender (20 min)
- Artist sculpts the hero head, hands, and weapon in Blender (or grabs/refines a 3D-gen base mesh) and exports `assets/heron_hero.glb`.
- Artist does **not** waste time rigging complex Blender cloth modifiers, baking Cycles lightmaps, or wrestling with shader node spaghetti.

### Step 2: Data Pipeline Ingests Into Loft (`loft tool asset-import`)
```bash
loft tool asset-import assets/heron_hero.glb --capsules 12 --out assets/heron_hero.loft
```
- Normalizes scale and snaps pivot to `y = 0`.
- Auto-fits 12 exact `L = 1.00` SDF capsule colliders for cloth & physics.
- Extracts named semantic anchors (`ANCHOR_CROWN`, `ANCHOR_NECK`, `ANCHOR_SHOULDER_L/R`, `ANCHOR_BROOCH`, `ANCHOR_GRIP`).
- Emits a clean, human-readable 25-line `assets/heron_hero.loft`.

### Step 3: LLM Builds World, Physics Cloth, Shaders, Idle Animation & Look-Dev
- LLM imports `assets/heron_hero.loft`, attaches `stdlib/physics/cloth` hood/capelet/cloak to `ANCHOR_CROWN` / `ANCHOR_SHOULDERS` colliding against the auto-fitted capsule chain, adds procedural sanctuary ruins + wet marsh + storm-cloud chiaroscuro lighting + predatory idle animation.
- LLM runs `loft tool run lookdev_graph.json`:
  - CPU `inspect` + `slice` + `clearance` verify zero clipping.
  - GPU `aov` + `exposure` verify zero blown-out pixels.
  - GPU `sweep` + `lookdev` produce a visual contact sheet and 360° light-rig turntable in `out/trail/index.html`.

### Step 4: Human Artist Reviews & Directs Tactilely (`loft play --watch --hud`)
- Artist opens `loft play scenes/boss.loft --watch --hud` (60 FPS live preview):
  - Drags auto-generated sliders for exposed `param`s (`lantern_warmth`, `mist_density`, `hood_droop`, `wind_gust`) in real time and clicks **Save** (invoking `set-params` safely).
  - `Shift+Clicks` exact spots on the mesh to copy world coordinates + UVs (`[0.012, 1.754, 0.256]@World`) and tells the LLM: *"Move the brooch clasp right here and add a scorch stain radiating 8 cm from this point."*
  - Needs a deeper sculptural silhouette edit on the skull? Opens `assets/heron_hero.blend`, pushes two brush strokes, hits Export `.glb`, and re-runs `loft tool run` — **all Loft shaders, cloth drape, lighting, and idle animation re-apply automatically without losing a line of work!**

### Step 5: Optional Round-Trip Back to Blender (`loft tool bake-mesh` / `bake-tex`)
- If the artist wants to sculpt *on top of* a Loft-generated procedural rock arch or draped cloth mesh, `loft tool bake-mesh` exports the SDF/`Surface` to `.glb` and `bake-tex` exports 2K PBR maps — closing the loop in both directions.

---

## 3. Why This Actually Works in the Real World
- **Zero lock-in:** Both sides keep their best tools (Blender brushes for tactile organic form; `.loft` + `stdlib/` + `loft-tools` for programmable rendering, physics, verification, and rapid iteration).
- **Non-destructive:** Re-exporting a `.glb` from Blender never destroys the LLM's lighting/physics/animation code, and editing `.loft` code never destroys the artist's sculpt.
- **Compounding studio library:** Every shader, lighting preset, cloth solver, and pipeline tool built for one character stays in `stdlib/` and `tools/loft-tools/` for every future project.
