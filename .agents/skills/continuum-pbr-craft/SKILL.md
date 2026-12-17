---
name: continuum-pbr-craft
description: >-
  Author, upgrade, and verify Loft Continuum Materials and physically-grounded multi-bounce PBR
  surfaces (0.2 mm to 20 m, 0 LOC in crates/). Use whenever building, wrapping, debugging, or
  evaluating procedural/hybrid materials, textures, or PBR lighting in Loft. Includes
  image-free finishes, layered wear, scoring, rolled edges, leather, rubber, glaze and wood.
---

# Loft Continuum Materials & PBR Craft Playbook

Use this skill whenever you author a new material, upgrade an existing shader to **Loft Continuum Materials**, wire PBR into a 3D scene/hero sculpt, or run a material/lighting critique.

Before touching any Rust code, read [design_docs/meta_engine.md](../../../design_docs/meta_engine.md) and [design_docs/continuum_materials.md](../../../design_docs/continuum_materials.md). **Every material system and renderer in Loft belongs in `stdlib/` (`0 LOC` in `crates/`).** Also read [docs/STUDIES.md](../../../docs/STUDIES.md) for the exact multi-bounce study layout, category catalog of forkable examples, WGSL include/binding contract, and `loft-tools serve /render` rules.

## Start an image-free finish

Read [Procedural finishes](../../../docs/PROCEDURAL_FINISHES.md) and open the [finish study](../../../scenes/finish_study/main.loft). For dimensions, starting roughness, linked marks and filter math, use [six worked recipes](references/procedural-finishes.md). Pick the substrate before choosing a generator. A generated mip pyramid needs no source image. A smooth fired glaze may need only a thickness field, a body and a clear lobe.

- [ ] Name the part, substrate, forming process and one event in its history. Mark the exposed zone and the sheltered control.
- [ ] Specify the size of a landmark, a recurring feature and the smallest visible mark. Predict their pixel spans at the closest and farthest views.
- [ ] Assign each cue to geometry, height, pigment, coverage or scattering. Keep tangent direction tied to manufacture or growth. Let the same physical event drive related channels.
- [ ] Pick the receiving material when the outer layer breaks. Paint may reveal steel, ceramic glaze reveals clay, and polished rubber remains rubber. Use the corresponding optical response.
- [ ] Predict the highlight under a moving source and the response to minification. Verify with [matched studies](../multi-scale-material-study/SKILL.md). Show one clear control and one close crop to explain the choice.

Run `loft render scenes/finish_study/main.loft --size 1440x720 --out out/finish.png`. Use `--live amount=0` as a control and `--live channel=3` for roughness. In a new recipe, call `wear_chart(uv,period,fp)` for a metric chart or `wear_detail(p,n,period,fp)` for a 3D rest frame. Feed the mark to `wear_finish(intact,mark,bed,lip,strength)`. Preserve zero metalness in every dielectric layer. For stock with a directional grain, rotate the tangent back onto the final normal plane before evaluating the lobe.

---

For a moving hard surface, bind [packed alloy](../../../stdlib/materials/pack_alloy.js) and read [the WGSL material](../../../stdlib/materials/rolled_alloy.wgsl). Use rest positions, normals and a chart measuring distance to manufactured edges. Evaluate `rolledAlloy`, `wearCoat` and `scoreAlloy` before divergent fragment exits so their derivatives have valid neighbors. The filtered slopes already carry unresolved variance into roughness. Transform the normal by the inverse transpose, transform the brushing tangent by the deformation itself and reproject it on the new normal. Verify a glint crosses a fixed scratch as the light moves. Use [the fitted example](../../../scenes/orbital_burn/fitted-lighting.md) for the binding and the two-exposure resolve.

Where the model already has folded lips and real screws, pass `true` as the final argument to `formedAlloy` to suppress the duplicate sockets. Give a triangulated cap one continuous chart across the whole blank. Use `scourAlloy` between coating and scoring for marks large enough to read at working distance. Inspect geometry under two key directions and compare the same pose with local return off. A polished burr can be steeper and *smoother* than the oxidized bed of the same scratch. At distance, check that cancelled slopes widen the highlight. The [lighting study](../../../scenes/orbital_burn/fitted-lighting.md#nearby-surfaces) shows how to include reflectors outside the camera frame.

When moving a raster finish to a path tracer, preserve the physical stock and change how it receives a footprint. In a fragment shader take derivatives before divergent flow. At a ray hit project two footprint axes onto the triangle plane, solve for their barycentric offsets and apply the offsets to **rest** position, normal and chart. Pass the resulting `AlloyFootprint` to `formedAlloyAt`, `scourAlloyAt`, `scoreAlloyAt` and `brushAlloyAt` as needed. [A worked projection](../../../scenes/orbital_burn/fitted-world.wgsl) feeds the [same evaluator](../../../scenes/orbital_burn/fitted-finish.wgsl) as rasterization. Rotate the resolved normal and draw direction into the posed frame. Carry subpixel slope variance into the roughness axes. A scratch disappearing at distance should still widen the reflection.

For a weak fitting inspect direct, glossy and diffuse light at identical exposure and sample indices. [Trace the indexed mesh](../../../scenes/orbital_burn/cinema.loft) when the reflecting part is small or hidden from the camera. Keep baked indirect illumination out of that estimate. Verify a moving reflection with the lamp held fixed, then lock the camera and move the light. A normal or roughness pass changing with the light points to a material bug.

To test a small lamp, pick a point on a fitting and trace to the emitter to check the path is clear. Let `n` be the surface normal and `l` the unit vector toward the lamp. Place the camera along `2 * dot(n,l) * n - l` from that point. Check for intervening geometry, then turn a few degrees to either side. A ridge should catch and release the light while the pigment stays put. [Form the lip and mount](../../../stdlib/mesh/pressed_sheet.js) and [integrate the source](../../../scenes/orbital_burn/fitted-lighting.md#lighting-a-small-fitting) if a point sample drops the glint. As a control, hold the camera still and turn the lamp off.

When a surface emits light, sample its emission function for the nearby reflectors too. A mesh can carry a cool pigment beneath a hot source. Check the reflected color on a neutral sleeve with a clear view of that source. Change its power while leaving the other lights alone. If a transfer bake already tests the source direction, an extra ambient visibility factor can black out a narrow opening. See [moving emission and coverage](../../../scenes/orbital_burn/fitted-lighting.md#light-leaving-the-drive).

## 1. Choose the Right Material Tool First

| Need | Use this `stdlib/` module | Do NOT do this |
| --- | --- | --- |
| **Hero stone, volcanic glass, granite, bark, metal (0.2 mm → 20 m)** | **`stdlib/materials/continuum.{loft,wgsl}`** (`2×256²` linear-moment pyramid, 3.33 MiB, `< 25 ms` Metal bake) + material recipe (`continuum_obsidian`, `continuum_granite`, `continuum_bark`) | Do NOT tile a single static scan at 1.8–20 m or write un-prefiltered live noise that shimmers at distance. |
| **Upgrading an existing winning shader (e.g. `bark_wood_study.wgsl`, `granite_study.wgsl`)** | **WRAP** its proven high-res micro/meso evaluator directly into Continuum's `256²` deposit pass + add a causal macro layer to fix *only* the broken far scale! | **NEVER rewrite a proven photo-matched shader from scratch** — you will regress close-up craft into procedural slop (see `design_docs/meta_engine.md` Mistake 8). |
| **Quick imported CC0 / photogrammetry pack (small patch)** | `stdlib/materials/pbr_pack.{loft,wgsl}` + `tools/fetch_cc0_packs.py` | Do NOT rely on offset-only Heitz–Neyret untiling to hide high-saliency knots/arches on directional bark or veined stone at `1,800 mm+`. |
| **Individual leaves, ferns, grass blades** | `stdlib/textures/foliage_study.wgsl` (`leaf_chart_tissue`) + `stdlib/materials/foliage.{loft,wgsl}` + `stdlib/textures/bandlimit_lod.wgsl` | Do NOT paste a repeating leaf-litter texture across distinct leaf blades. |
| **Hair, woven cloth, dielectric glints, general BSDF** | `stdlib/materials/{openpbr,hair_marschner,woven_cloth,glint_ggx}.wgsl` | Watch the far-hit loops in `openpbr_prepare` & `glint_ggx` (§5). |

---

## 2. The Causal 3-Scale Continuum Contract

Never cross-fade two unrelated patterns across zoom levels — cracks will drift and pop. For surfaces spanning several orders of magnitude, couple the following scales using `stdlib/materials/continuum.{loft,wgsl}`:

1. **Macro (`0.5 m – 20 m`, always live in 3D rest/world metres):**
   - Models the surface's physical history: quarry joints, cooling fissures, conchoidal impact basins, flow strata, sparse hard-core branch wounds (`≥ 0.5 m` separation), gravity-advected runoff.
   - Useful recipe-local fields include `d_seam_m`, `seam_tangent`, `plate_id`, `flow_dir`, `wear_mask`, `albedo_mean`, `r_base`, `facies_mix`, `macro_normal_ws`, `macro_height_m`.
   - For the fractured stone studies, start with **45–60% quiet faces** so real reflections and forms breathe; cap stationary isotropic noise at `< 25%` of macro pigment variance.
2. **Meso (`5 mm – 500 mm`, GPU-prebaked `2×256²` linear-moment pyramid = `3.33 MiB`):**
   - Pack 5×`u32` words/texel (`ContinuumRow`): linear RGB residual + coverage, `(s_u, s_v, height_mm, r⁴)`, and raw second moments `(s_u², s_u·s_v, s_v², secondary_mask)`.
   - Run the 8 ordered f32 2×2 box reductions (`continuum_reduce_and_publish`). Because raw moments `(μ, Q)` are linear, ordinary box mips are **mathematically exact**.
   - Sample via `continuum_tri_sample_meso` with `plate_id` offset so grain breaks cleanly across macro seams (`allow_rotate = true` for isotropic rock; `false` for directional bark/grain).
   - Reconstruct covariance `C = Q − μμᵀ` in f32 (PSD clamped) and fold into `r_eff = (r⁴ + tr(C)/2)^(1/4)` in a **single ledger** (never double-fold Toksvig + moment variance!).
3. **Micro (`< 5 mm` / `< 20 mm`, analytic infinite-res — skipped when unresolved!):**
   - Gate strictly by projected pixel bandwidth (`continuum_band_active(fp.min_axis_m, f_min_cpm)`), **never** by hardcoded distance labels.
   - Align micro detail causally to `d_seam_m` (chipped bevel lips, bright mineral infill, fine crazing right along the macro crack!) and `flow_dir`.
   - Fold rejected micro slope variance smoothly via `continuum_fold_residual_variance`.

---

## 3. Multi-Part 3D Objects: Per-Rock Seeds & True 3D Projection

A flat `480 mm` slab centered on one hero scar hides 3D model failures. Whenever attaching a Continuum material to a multi-part 3D sculpture or asset (like the 66-stone Monolith Golem):
- **Give every part its own deterministic seed AND part-local coordinate frame** (e.g. `rock_seed = base_seed ^ continuum_hash(hit.id * 2654435761u + 17u)` + local basis from `RayBlocks[hit.id]`), sharing the exact same `3.33 MiB` `ContinuumBank` (**0 extra VRAM**!).
- **Use true 3D orientation-aware projection** (triplanar/box basis or cylindrical `(u, v)` with periodic `0/2π` wrap for trunks) — **never** project macro fractures onto a single 2D XY plane that smears across curved forearms and flanks!
- **Design 3-tier interest density** so no boulder looks like blank plastic and none looks cluttered:
  - ~45–55% quiet sculpted mirror/clean facets,
  - ~30–35% frequent delicate medium detail (fine veins, chamfer chatter, Wallner ripples, fibrous grain),
  - ~15–20% sparse hero events (impact scars, major healed fissures, branch wounds).
- **Couple multi-phase boundaries causally:** When mixing two phases (e.g., Basalt + Obsidian, Granite + Quartz vein), drive emergence directly from shared fissures, quarry seams, and broken fracture rims — **never** scatter disconnected random camo splotches!

---

## 4. Physical Cause > Noise Clichés (Banned Patterns)

Reject these on sight — even if automated FFT or autocorrelation metrics pass:
- Uniform **Voronoi polygon cobwebs** outlining every cell border.
- **Concentric fingerprint bullseyes** or stamped radial **`*` stars**.
- **Perlin cotton-ball mottling** covering `1,800 mm` rock faces.
- **Geometric terrazzo confetti pills** for mineral crystals (use domain-warped jagged interlocking cleavage contacts + internal twinning).
- **High-contrast painted zebra stripes** for subtle flow-banded minerals (*Obsidian Veil* must be whisper-quiet dark smoke inside deep glass).
- **Smooth airbrushed woodgrain** or stacked uniform wavy horizontal lines on close-up bark.
- **87% contrast crush into flat recolored clay** when trying to reduce noise (fix *aliasing* with bandlimiting/moments, never kill physical micro-contrast!).

---

## 5. Physically-Grounded Multi-Bounce PBR & GPU Hot-Path Rules

1. **Always judge hero materials in multi-bounce HDR PBR studio lighting** (softboxes, grazing rake, real reflections, contact bounce) and a locked control. Use a matched reference crop when available. For image-free work compare the specified physical dimensions, light travel and protected areas directly.
2. **Calibrate physical optics honestly:**
   - Dielectric Fresnel from real IOR: `F₀ = ((η − 1)/(η + 1))²` (obsidian `η = 1.50 → F₀ = 0.04`).
   - Keep AO and shadows strictly **out** of diffuse albedo.
   - Respect each scene's value budget (never drop bright studio-calibrated albedos into dark-fantasy scenes without re-grading, and never map mm-scale textures onto 9 m floor boxes!).
   - Advance ray-cone width across every secondary bounce (`continuum_advance_cone`) instead of reusing primary `fp`.
3. **Avoid hidden far-hit GPU traps in Loft's stdlib:**
   - `openpbr_prepare` calls a **128-sample `op_aniso_dfg`** whenever GGX axes differ.
   - `glint_ggx` runs a **64-sample directional-albedo loop** even on its smooth shortcut.
   - For unresolved far hits (`fp.min_axis_m >= donor_width_m`), route directly to the smooth isotropic GGX + terminal level-8 moment summary!
   - Keep dielectric mica glints strictly energy-conserving: `f = (1 − a) * f_host + a * f_flake` (never add positive sparkle on top of a complete host lobe, and never set `metallic = 1` on mica!).

---

## 6. Verification and pairwise archiving

For a finish study, inspect the rendered images and native crops and report measured results separately from predictions. Use the following extended protocol for the standardized Monolith Golem pairwise archive. For image-free studies substitute the clean procedural control for a photo.

1. **Compile & Grammar (`0 LOC` in `crates/`):** `./target/lab/loft check` + `tools/check_loft_grammar.py` (Earley + llguidance) + empty `git diff --stat crates/`.
2. **HDR & Seam Audit:** `0` non-finite HDR pixels across all frames; `0/2π` cylindrical seam error `< 0.001`; `3-way` triplanar normal tie continuous (`dot > 0.99999`).
3. **Standardized Material Study Sheet (Same Layout Across Materials):**
   - Multi-scale (`12 mm / 96 mm / 480 mm / 1,800 mm / 10 m`), Multi-seed (`Seed 1–3`), Anchored Zoom (`1,800 mm → 6 mm`), Multi-bounce HDR 3D Sphere + Beveled Block (+ Trunk Cylinder for bark) under Film Studio & Grazing Rake, PBR AOVs (`Albedo · Normal · Roughness · Beauty`), and side-by-side Real Photo comparison.
4. **Standardized 3D Hero Object ("Sets of Golems"):** Exact same Monolith Golem camera, 66-part geometry, and multi-bounce HDR rig (Full Hero + `2.5×` Face/Shoulder Close-Up) so materials compare apples-to-apples for pairwise aesthetic voting.
5. **Inline Comments & Motivated Commits:** Comment every tuned physical choice in `.wgsl`/`.loft` explaining *why*, and commit with a `Motivation:` body recording what broke before and what gate passed.
6. **Archive Both Wins & Regressions:** Preserve renders, frozen `.loft`/`.wgsl` sources, and `pair/*` tags under `out/pairwise_*` so every iteration trains future pairwise aesthetic models.
