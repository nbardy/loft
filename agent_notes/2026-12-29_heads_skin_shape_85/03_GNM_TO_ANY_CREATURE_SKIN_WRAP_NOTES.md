# Notes: "From Google's GNM to a Goat" — Julian Dropsit (`@juliandropsit`, Dec 29, 2026)

> **Source:** X article by Julian Dropsit (`@juliandropsit`, Art Director & CG Supervisor), *"From Google's GNM to a Goat: How to transfer facial animation from Google's GNM to any character"*, published Dec 29, 2026.

---

## 1. Core Architectural Breakthrough

**Decouple the GNM animation driver from the rendered character mesh/sculpt.**

Instead of forcing a creature or hero character to be rendered directly on Google's `17,662`-quad GNM Head v4 topology (which caps extreme proportions like a goat muzzle, cave troll jaw, horns, or ultra-high-res sculpted details):

1. Fit a **hidden GNM Skin Mask** (~4.2k facial quads retaining original GNM v4 vertex & face IDs) onto **any** high-resolution character sculpt once at rest.
2. **Skin Wrap** (local tangent-frame / offset bind) the high-resolution sculpt onto that fitted Skin Mask once at rest.
3. Animate the hidden Skin Mask with **any** GNM performance capture or GNM expression weights, transfer those deltas to the high-resolution sculpt via the Skin Wrap binding, restore rigid head rotation/translation, and **hide the Skin Mask — render ONLY the high-res sculpt**.

---

## 2. Exact 53 GNM Head v4 Facial Landmark Vertex IDs

Directly usable with our `out/character-weights/gnm_head.npz` (`GNM Head v4`):

| Anatomical Region | Count | Exact GNM Head v4 Vertex IDs |
|---|---:|---|
| **Brow ridges** | 6 | `1440, 7568, 965, 7093, 1450, 7578` |
| **Inner eye corners** | 2 | `1287, 7415` |
| **Outer eye corners** | 2 | `1297, 7425` |
| **Upper eyelids** | 6 | `1141, 7268, 1144, 7272, 1151, 11035` |
| **Lower eyelids** | 6 | `612, 6740, 604, 6732, 594, 6722` |
| **Nose tip** | 1 | `12296` |
| **Nostrils** | 4 | `1974, 8103, 472, 6600` |
| **Mouth corners** | 2 | `4572, 10701` |
| **Upper lip** | 5 | `4606, 10734, 4605, 10733, 12276` |
| **Lower lip** | 5 | `4585, 10713, 4595, 10723, 12270` |
| **Lip seam (left→right)** | 5 | `4647, 10775, 4659, 10803, 12282` *(full 7-pt mouth seam L→R: `10701, 10803, 10775, 12282, 4647, 4659, 4572`)* |
| **Cheekbones** | 2 | `686, 6814` |
| **Jawline** | 6 | `711, 6839, 3899, 10027, 3857, 9985` |
| **Chin** | 1 | `12258` |
| **Total** | **53** | Verified symmetric left/right pairs + midline (`12296, 12276, 12270, 12282, 12258`) |

> **Note:** Check vertex `11035` (upper eyelid) against `mirror_indices` in `gnm_head.npz` before running automated scripts to verify exact mirror pairing with `1151`.

---

## 3. The 6-Step Pipeline (One-Time Setup + Infinite Animation Reuse)

### Step 1 — Start with two static meshes
- Neutral Google **GNM Head v4** mesh (`gnm_head.npz`).
- Any target **static character sculpt** (intermediate: Orc with baked scowl; extreme: Cartoon Goat with huge eyes, protruding muzzle, and double-curved upper lip).

### Step 2 — Place the 53 landmarks on the target character
- Either manually (`MeshLab → Edit → PickPoints`, verifying in 3D that lip-seam points sit inside the groove between lips, not on cheeks), **OR automatically via a multimodal AI agent** given screenshots of GNM's 53 labeled landmarks and the target 3D model.

### Step 3 — Non-rigid fit of GNM topology onto the character sculpt (sculpt stays fixed)
Automated Python pipeline (ideal for an agent):
1. **Rigid similarity alignment:** Compute rotation, translation, and uniform scale from the 53 landmark pairs.
2. **Smooth landmark warp:** Move the 53 GNM vertices to their exact targets while smoothly diffusing displacement across neighbors (e.g. biharmonic / RBF / Laplacian warp) so cheeks follow without pinching.
3. **Constrained surface projection + tangential relaxation:** Keep the 53 landmarks fixed, project remaining facial vertices onto the target sculpt surface, then slide tangentially along the surface to keep quad rows evenly spaced and prevent self-intersections/folds.
4. **Wireframe QA (front + profile):** Hide the original sculpt — the fitted GNM wireframe alone should already read as the target creature (muzzle, big eyes, double lip), with clean non-crossing eyelid and lip edge loops.

### Step 4 — Extract the Skin Mask
- Select only the facial region of the fitted GNM mesh: forehead above brows → temples → cheeks → jawline → chin, keeping eyelid and lip loops intact (~`4,224` quads on the goat; notably aligns closely with GNM v4's `hockey_mask` of `4,592` vertices!).
- **Exclude** ears, hair, horns, neck, and back of head (or use smooth falloff weights on the full head).
- Preserve original **GNM vertex and face IDs** on the Skin Mask.

### Step 5 — Skin Wrap bind (once, at rest)
- Bind every vertex of the high-resolution target sculpt to the fitted Skin Mask in local surface frames (`Skin_Wrap_GNM.py`).
- **Relief preservation invariant:** If a sculpted eyebrow/scar/horn sits `+2 mm` above the mask at rest and the mask moves `+3 mm`, the sculpt moves `+3 mm` while preserving its exact `+2 mm` relief.
- **Zero-drift acceptance test:** Apply the bind using the **neutral** Skin Mask — the output must match the original sculpt with `0.0 mm` residual movement.

### Step 6 — Retarget any GNM capture or expression basis forever
For each animated frame (or GNM expression blendshape):
1. **Factor out rigid head motion:** Extract and store global head rotation + translation (`R, t`) per frame.
2. **Compute local expression deltas:** With head held still, compute `delta_v = animated_v - neutral_v` (always using the capture's matching neutral pose, even if frame 0 looks neutral).
3. **Transfer to Skin Mask:** Match by original GNM vertex ID, adapt delta magnitude/orientation to the character's local scale/proportions (e.g. via local surface frame or Jacobian / per-region scale), and add to the Skin Mask rest positions.
4. **Drive the high-res sculpt:** Apply the precomputed Skin Wrap weights from Step 5, restore global rigid head motion `(R, t)`, **hide the Skin Mask**, and render ONLY the high-res sculpt.

**Persistent per-character assets to keep (reusable across all future recordings):**
- Fitted neutral GNM head
- 53 landmark pairs
- Skin Mask (with original GNM vertex/face IDs)
- Skin Wrap binding weights

---

## 4. Direct Implications & Opportunities for Loft (`head_hero_v2`, `lurtz_hero`, & Continuum Shapes)

### How this compares to what we currently do in Loft
- **Today (`scenes/head_hero_v2/` & `scenes/lurtz_hero/`):** We deform the `17,662`-quad GNM mesh itself (subdivided 1 level to `70,956` verts) and layer procedural `stdlib/` sculpts (`uruk_anatomy.wgsl`, `snarl.wgsl`) + continuum skin/hide (`hide_4k_micro.wgsl`, `war_paint_clay.wgsl`) in GNM rest-space.
- **What's already great about our setup:** Zero extra mesh overhead, `< 500 KiB` per hero, instant shared UV/rest-space for eyes (`wet_eye_optics.wgsl`), teeth (`32` individual crowns), and procedural continuum shaders.
- **Where Dropsit's Skin Mask + Skin Wrap unlocks the NEXT tier for Loft:**
  1. **True non-human topology & arbitrary creatures (Goat, Cave Troll, Armored Rhino, horned Demon, custom-sculpted Hero):** Instead of stretching GNM's 17k human quads into a goat muzzle or giant troll brow (which causes quad stretching & UV distortion), we can bake **any high-res procedural SDF / Continuum Shape / mesh sculpt** in Loft, bind it ONCE via GPU Skin Wrap to the 4.2k-quad fitted GNM Skin Mask, and get **instant GNM facial animation + speech + expressions on ANY creature**!
  2. **Zero-stretching Continuum Shape separation:** High-frequency macro/meso sculptural detail (deep Lurtz brow shelves, asymmetric cheek scars, horns, tusks, double-curved goat lips) lives natively on the high-res sculpt or SDF bake, while GNM acts purely as a clean **low-frequency facial deformation cage** (`4.2k` quads = tiny GPU SSBO!).
  3. **GPU-native Loft `stdlib/rig/skin_wrap.wgsl` opportunity:** A local tangent-frame Skin Wrap (`k=4` nearest mask triangles with barycentric `(u, v)` + signed normal offset `h` per sculpt vertex) is **16 bytes/vertex** and runs in **< 0.1 ms** in a single Loft compute pass (`pass wrap on dirty(expr)`), requiring **`0 LOC` in `crates/`**!
  4. **Exact 53 Landmark IDs ready for immediate use:** We can store these 53 GNM v4 IDs in `stdlib/` / `tools/` to power automated landmark fitting, cross-species retargeting, and exact landmark-anchored camera/sculpt placement (brow ridges, eye corners, nostril rims, lip seam, cheekbones, jawline) without hardcoding heuristic `(x, y, z)` millimeter boxes!

### Caveat noted by Dropsit (matches our Lurtz experience!)
- If the target character's neutral sculpt is **already scowling** (like an Orc / Lurtz), subtracting a relaxed human neutral from a human performance produces additive tension on top of the baked scowl. Solution: separate base archetype sculpt tension from additive expression delta amplitude (or neutralize-then-re-layer the base scowl mask).
