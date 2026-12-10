---
name: sdf-character-craft
description: >-
  Craft appealing, movie-grade characters, portraits, hair, cloth/hoodies, and atmospheric lighting
  in Loft SDFs (and hybrid SDF/mesh scenes), distilling Inigo Quilez's "Painting a Character with Maths"
  (Selfie Girl) workflow alongside strict Clay-first, filmstrip, and absolute-quality gates. Use whenever
  sculpting characters, creatures, faces, hair, clothing, or hero look-dev shots in Loft.
---

# SDF Character & Look-Dev Craft

Distilled from Inigo Quilez's *"Painting a Character with Maths"* (`8--5LwHRhjk` / Shadertoy `WsSBzh`) and real Loft look-dev postmortems. Pair with `visual-art-direction` (art brief, value plan, quiet budget, subtract-before-adding).

---

## 1. Match Stylization to Your Budget (Kill Uncanny Valley Early)

- Never chase photoreal human anatomy with crude primitives if your lighting/animation budget cannot match it — IQ explicitly stays stylized because *"a mismatch between realism and animation/shading creates a super creepy result."*
- Pick ONE cohesive visual language (Pixar maquette, stylized painterly dark-fantasy, sculpted stone/clay) where clean math forms look intentional and appealing.

---

## 2. C² Continuous Math Everywhere (Lighting Reads Derivatives!)

Because lighting depends on the **surface normal (gradient)** of the SDF, any C¹ kink produces an ugly lighting crease:
- **Never use raw `abs(x)` across a face or nose.** It creates a vertical split crease down the forehead, nose, and chin. Always use smooth symmetry: `sabs(x, k) = sqrt(x * x + k)` (`k ≈ 1e-4..5e-4`).
- **Use cubic polynomial `smin` / `smax` and cubic `smoothstep`** at every anatomical blend so second derivatives stay continuous.
- **Taper primary forms organically** (make ellipsoid radii linear functions of `y` for jaw/skull/torso) rather than stacking disconnected cylinders.
- **Pose with smooth domain twists:** Rotate the whole character slightly off-axis, then rotate the head toward camera using an angle driven by `smoothstep(y)` so the torso stays planted while the head turns seamlessly.

---

## 3. Sculpting Order & Hard Clay-Matcap Gate

Follow IQ's iterative rhythm: **block silhouette → turn on clean 3-point lighting early → sculpt secondary features → oscillate between sculpting, feature-driven coloring, and art-directed occlusion.**

- **Head & Face Anatomy (never harsh sphere holes + sausage lips):**
  1. Continuous cranium + tapered-`y` jaw + neck + shoulders (`smin`).
  2. **Two-stage eye sockets:** Broad soft ellipsoid cutout (`smax` with `-sdf`) for the orbital hollow → smaller ellipsoid for the eyeball pocket → **`smin` a perfect sphere INTO the pocket** to form eyelids wrapping eyeball curvature → slice eyelids cleanly with two rotated planes (also drives blinking!) → subtle torus for lower eye-bag.
  3. **Nose:** Inflated cone + 4 smooth-blended spheres (tip, two wings, carved nostril cavities).
  4. **Mouth & Lips:** Carve mouth cavity (`smax`) → smooth-blend nose-to-mouth cone → carve subtle **philtrum** line depression → sculpt lips from a **3D parabolic curve shaped by a polynomial profile** (never two straight tubes).
- **HARD CLAY & LIVE 4-VIEW SCULPT SHEET GATE:** Before writing ANY material noise, hair ribbons, or physics, start `loft-tools serve scene.loft --port 7742 --size 512x512` (zero-recompile live `param` nudges at **~15 ms/view**) and render a **4-view Sculpt Sheet (`Front | 3/4 | 90° Side Profile | Clay 3/4`)**.
  - **NEVER sculpt 3D facial coordinates from Front view alone.** The **90° Side Profile** instantly reveals buried lips, flat brow ridges, recessed ear bowls, and weak jaw silhouettes that look invisible from the front.
  - Put structural proportions (`nose_proj`, `lip_proj`, `jaw_w`, `eye_sep`, `brow_proj`, etc.) in `param` floats so you can iterate 10+ sculpt rounds in seconds via `POST /render` (`live` overrides) before baking final constants back into the `.loft` file.
  - If the bare untextured Clay sculpt looks blobby, pinched, or uncanny, **STOP and fix the geometry first.** Shaders never rescue bad forms.

### Material and AA gates after clay

- **Real PBR first.** Start rock, bark, cloth, and metal with `pbr_pack` using Poly Haven CC0, MaterialX, or fal.ai packs before authoring procedural noise. See [Core Renders and importers](../../../docs/CORE_RENDERS.md).
- **Keep stone and organic skin free of blanket gloss.** For porous stone, use base `roughness` 0.72–0.92, EON `diffuse_roughness` ≈ 0.85, and local damp patches with `coat_rough >= 0.42`. Keep unfiltered sky reflections off faces.
- **Bandlimit fine detail with `bandlimit_lod`.** Use 8× Halton TAA for realtime, edge-aware RGSS for SDF stills, and 2×2 SSAA for dense raster stills. Set `strength = 0.0` for exact filtering bypass and use `aa_none` for raw AA diagnostics. See [Bandlimiting and AA](../../../docs/BANDLIMIT_AND_AA.md).

---

## 4. Real-Time Sculpted Clump Hair (Not 1-Bit Spaghetti Ribbons)

Avoid spraying thousands of uniform 4 mm opaque paper ribbons at a skull unless you have MSAA/alpha-to-coverage + deep opacity shadows. Use a **2-tier sculpted clump hierarchy** (real-time `< 0.5 ms` in Loft via `stdlib::field::pixar_hair_{sim,shadow,draw}`):
- **Cohesive Base Hair Volume First:** Always sculpt a smooth underlying hair crown/bun/nape SDF volume hugging the scalp underneath dynamic strands so back and 3/4 views NEVER reveal bald gaps between ribbons.
- **Tier A — Big Sculpted Clump Locks:** 24–48 **Bishop parallel-transported** scalloped tapered locks (never `ref_up = (0,1,0)` which causes 90° bowtie kinks!) with micro-strand normal grooves (`sin(u * k)`), root-to-tip melanin gradient, and dual-lobe Marschner highlights.
- **Tier B — Flyaway Wisps (Shadow-Excluded!):** 120–288 thin accent wisps tucked along temples, bangs, and crown — **skip Tier-B wisps in the shadow pass** (`vs_pixar_hair_shadow`) so single-texel shadow acne never paints dark wires across the face or neck.
- **Alternative IQ Volumetric SDF Braids:** For pure-SDF hair, build 3–6 quadratic curves multiplied via bounded domain repetition, spinning 2–3 sub-circles in each curve's Bishop frame (`braid_twist_offset`).
- *Hybrid XPBD option:* Keep wave frequencies safely below Nyquist (`< 6–9 rad` over `10–16` segments) and drive collisions directly against `VolField` (zero preset capsule drift).

---

## 5. Plush 3D Cloth & Art-Directed Interior Occlusion

Never stamp loud, high-contrast tiling bump across a 0-mm single-sided sheet — it reads as metallic carbon-fiber or chainmail instead of soft cloth.
- **Real 3D Thickness:** Shell hoods, collars, hems, and cuffs via `abs(d) - thickness` (or solidified 3D hems) so rims catch light and cast soft shadow onto skin.
- **Macro Folds First, Micro Knit Barely-There:** Distort domain with low-frequency `sin`/`cos` in XYZ (or smooth XPBD gravity folds) for macro drape; keep micro knit/weave ultra-subtle so it only whispers at grazing light and close-up.
- **Matte Diffuse + Broad Grazing Fuzz Sheen:** Soft cloth gets a wide, gentle Fresnel peach-fuzz brighten (`pow(1 - N·V, 3..4)`) at silhouette edges — NOT sharp specular highlights.
- **Hand-Paint Deep Interior Occlusion:** Even with physical AO/shadows, hood interiors and face-framing rims rarely look dark enough. Layer **art-directed occlusion** explicitly (darken where surface normal points inward toward hood center × `smoothstep` depth in `z`, and paint soft ambient darkening onto the forehead/cheeks right where the hood frames the face).

---

## 6. Feature-Driven Skin, Eyes, & Living Color (Never Uniform Noise)

### No Soft Vinyl Creatures — Raymarched + Shape/Location-Aware Detail

- Put silhouette relief in a raymarched `Traced` SDF or `VolField`. Use `stdlib::sdf::shape_detail` for flexion creases at joints, stepped hide and armor plates, and nodules at anatomical landmarks. Verify the profile in clay and check the derived `L` for `Traced` fields.
- Tie the finish to the same geometry. Use curvature for edge wear and crevice grime, exact contact distance for tack chafe and patina, ground height and upward normals for mud and dust, and arc-aligned growth rings and flutes for horn and bone. Reserve procedural noise for variation within those masks. Uniform tiling on smooth `surface(u,v)` patches reads as soft vinyl.

- **Subsurface Terminator Red:** Inject warm red/orange right when `dot(N, L)` dips slightly negative (`exp` / `smoothstep` around `N·L ∈ [-0.35, 0.15]`) so shadows look fleshy, never charcoal grey.
- **Grazing Fleshy Brighten:** Gently lift skin luminance where `N` turns away from the camera (`1 - N·V`).
- **Feature-Distance Coloring:** Compute color masks from **actual SDF distance to anatomical features** (nose, cheeks, lips, eyes) — warm blush on cheeks/nose tip, **warm red translucency inside nose/nostril shadows**, makeup/eyeliner from exact lip & eye SDFs, sparse tiled Gaussian freckles.
- **Expressive 2-Layer Eyes (Kill the Dead Doll Stare):** Use `stdlib::lighting::pixar_eye::pixar_eye_bsdf` paired with real geometry:
  1. **Physical corneal bulge** (`smin` subtle front dome onto the eyeball sphere) so specular highlights curve cleanly across the cornea.
  2. **Refracted iris parallax** (ray-refract view `V` by cornea IOR `1.376` onto a recessed concave iris plane), crisp dark **limbal ring**, radial collarette fibers, **opposite corneal caustic glow**, soft **upper-lid cast shadow**, pink inner **caruncle**, wet `coat(0.95, 0.032)`, and crisp twin catchlights.
  3. **Solid wrapped eyelid shells + 2-segment curved winged lashes** (never flat black paint lines on spheres).

---

## 7. Complete Lighting, Atmosphere, & GPU Guardrails

Never ship a hero character floating on an empty grey pancake under one cold directional light:
1. **Warm Sun Key + Smooth Penumbra Shadows** (start contact shadows at `~0.004 m`, not `2.5 cm`!).
2. **Cool Sky Dome Fill (`N.y`) + Normalized Multi-Scale AO:** Always normalize AO by total weight sum (`1.0 - k * occ / w_sum`) with micro facial taps (`0.005..0.15 m`) — NEVER clamp mild crevices to `0.0` black soot! Tint skin AO slightly warm.
3. **Directional Environment Bounce Light:** Inject warm/colored bounce on the shadow side from a named world surface (e.g., red bridge/ground/lantern bounce along `-X` or `-Y`).
4. **Evocative Defocused Background + Dual-Ring HDR Bloom (`stdlib::post::bloom::bloom_present`):** Pair subtle bloom + warm-key / cool-shadow grade + gentle parabolic vignette (`pow(max(16 * uv.x * uv.y * (1 - uv.x) * (1 - uv.y), 1e-5), p)`).
5. **Loft / Apple Metal Shader Guardrails (Zero Black-NaN Surprises):**
   - **NEVER write `pow(x, 2.0)` if `x` can be negative** — Apple Metal returns `NaN` (renders pitch black!). Always compute `let u = ...; u * u` and guard `pow(max(base, 1e-5), exp)`.
   - **In custom `light` callbacks (like `lookdev_shade`), always call `eval_bsdf(b, n, v, [0.0, 0.0, 0.0])`** to collect `emit_lobe` radiance, and **horizon-clamp `v`** (`dot(n, v) >= 0.08`) so grazing SDF creases don't trigger GGX pitch-black collapse.
   - **Portable compute kernels:** Keep 3D workgroups at `(4, 4, 4)` (`64 <= 384`), 2D tiles `(8, 8)`, and workgroup shared memory `< 16 KiB` (default WebGPU/Metal limit).

---

## 8. Coordinated Animation & Ruthless Verification Gates

- **Linked Facial Muscles:** Drive secondary muscles from the same curve (e.g., blinking simultaneously rotates eyelids, lowers brow, lifts cheek/nose slightly, thickens eye bag; use `max` of two coprime periods + small constant cosine so motion never freezes; use `cos^3` for snappy organic head motion and `smoothstep` attack + `exp` decay for glances).
- **Mandatory Filmstrip Gate:** NEVER ship or claim success on an animated clip without extracting a **4×2 contact-sheet filmstrip** and visually inspecting EVERY frame for clipping (eyes through hood, limbs through rock, hair explosions).
- **Absolute Visual Bar (No Delta Inflation):** Grade every render 1–10 against real Pixar/FromSoftware/IQ reference — never call a 4/10 "AAA" just because it improved over a broken v1.

---

## 9. Live Headless ZBrush Sculpting & Automated AAA Resume Loop (`tools/aaa_sculpt_loop.py`)

For high-craft hero creatures, bosses, and portraits, combine Loft's zero-recompile live sculpting studio (`128³ VolField` + `C¹` tricubic B-spline normals + shared world-unit `ShadowMap` shadows + `VolHairLocks` + `POST /pick` + `POST /table` + 3×3 `"burn_labels": true` brackets + `"crop"` 4× zoom tiles) with the reusable multi-step Codex resume harness:

```bash
# Adaptive self-choosing router mode (defaults --scene to scenes/<name>/main.loft):
python3 tools/aaa_sculpt_loop.py \
  --name golem_aaa \
  --brief /path/to/brief.md \
  --port 7756 \
  --out-dir /path/to/out/golem_aaa \
  --model gpt-6.2-astra --effort xhigh \
  --auto-steps 5

# Fixed deterministic plan mode (single-file --scene scenes/foo.loft also supported):
python3 tools/aaa_sculpt_loop.py \
  --name golem_aaa --scene scenes/golem_aaa/main.loft --brief /path/to/brief.md \
  --port 7756 --out-dir /path/to/out/golem_aaa \
  --plan concept:2,sculpt:2,shader:2,reflect:2,sculpt:2,shader:1,final:1
```

- **Multi-file component directory convention (`scenes/<name>/`):** By default, `--scene` resolves to `scenes/<name>/main.loft` and grants the worker write scope strictly inside `scenes/<name>/*` and `--out-dir` (keeping single-file `--scene scenes/foo.loft` 100% backward-compatible). Split complex assets into composable sibling modules instead of one giant monolithic file:
  - `scenes/<name>/main.loft` — entry `camera`, `build`, and `schedule Main` importing siblings via `use self::<module>::{...}` (e.g., `use self::head::{head_sdf}`, `use self::materials::{hero_shade}`).
  - `scenes/<name>/{head,body,props,materials}.loft` (or domain-specific modules like `skull.loft`, `wings.loft`, `dais.loft`) — export shared items with `pub fn`, `pub kind`, `pub struct`, or `pub schedule helper(arg = ...)` (inlineable `pub schedule` helpers must declare at least one parameter, even a defaulted one).
  - `scenes/<name>/*.wgsl` — sibling custom groom/cloth/effect shaders; `draw("groom.wgsl", ...)` and `dispatch(...)` resolve automatically next to the owning `.loft` file, and both `loft check` and `loft-tools serve` (`POST /reload`) compile the entire module graph cleanly.
  - `scenes/<name>/strokes.json` — locked `VolSculptOps` / `VolHairLocks` + `live` parameter recipe (`scenes/<stem>_strokes.json` in single-file mode).
- **Adaptive router (`--auto-steps N`):** After `concept`, runs `N` lightweight structured-JSON router turns (`--router-effort low`, `--output-schema`) with the latest PNG attached so the model chooses ONE of the 4 steps (`sculpt`, `shader`, `reflect`, or `final`), render count (`1..3`), honest score estimate, and exact visual bottleneck before running that step at `--effort xhigh`.
- **Step archetypes:** `concept` (study brief + skills/docs + modular clay base), `sculpt` (live `POST /pick` + `VolSculptOps` / `VolHairLocks` + 3×3 brackets + 4× crops), `shader` (materials, grooming, shared shadows & lighting brackets), `reflect` (brutal art-director critique + failure log in `NOTES.md` + targeted fixes), and `final` (768px hero, 4-view, diff-geom, 4× crops, grayscale gate).
- Persists `session_id` and router rationale to `loop_state.json` (resumable via `--resume-state`) and auto-builds `gallery.html` + cumulative `NOTES.md` after every step.

For exact Loft-ready math recipes for every section above, read [references/iq_patterns.md](references/iq_patterns.md).
