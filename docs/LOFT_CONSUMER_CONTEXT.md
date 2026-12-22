# Loft Agent & Library Consumer Context Guide

A single-page map of Loft's flagship `stdlib/` capabilities, what to **import directly vs. fork**, how to run **visual-reflection iteration and unified A/V bakes**, and **where the lean Meta-Engine core lives in `crates/`** when you need to inspect compiler or runtime behavior.

> **Core rule:** Keep `crates/` lean and generic (**zero** hardcoded scenes, materials, renderers, or audio presets). Author and fork everything in `stdlib/` and `scenes/`.

---

## 1. Flagship Systems — What to Use vs. What to Fork

Run `loft docs engines` or open [Choosing a Loft renderer](ENGINE_SELECTION.md) for the scene inputs, examples and North Shore compatibility notes. For indexed meshes, compare [Cinema](../scenes/orbital_burn/cinema.loft) for traced specular and diffuse light with [Live](../scenes/orbital_burn/fitted.loft) for motion. They evaluate the same metal and rest charts. [Run both on the same part](../scenes/orbital_burn/README.md#run-the-fitted-loft-scene). For procedural fields, try `field_cinema` with `quality=1, samples=4` while editing lighting and `quality=2, samples=8` for adaptive film. `loft docs bandlimit` gives the callback contract and matching fixed control.

### A. Raymarched Shape- & Location-Aware Surface Detail (`stdlib/sdf/shape_detail.loft`)
Never ship soft "smooth clay / vinyl" creatures or uniform tileable noise. Pair raymarched `Traced` SDFs (or `VolField`) with **`stdlib::sdf::shape_detail`** so silhouette displacement *and* PBR shading are driven by anatomy, joints, contacts, curvature, and gravity:

| Function (`stdlib/sdf/shape_detail.loft`) | Purpose & Lipschitz Budget | Typical Use |
| --- | --- | --- |
| `joint_crease_fold[S](p, joint, bend_axis, radius, depth, freq) -> m` | Flexion wrinkles perpendicular to `bend_axis`, tapering smoothly to 0 outside `radius`. Amplitude-capped so `base + crease` stays `L <= 2.5`. | Neck collars, shoulder creases, elbow/knee/hock folds |
| `plate_step_fold(d_body, d_seam, step_h, lip_w) -> m` | Raises a beveled overlapping plate over a recessed groove along `d_seam < 0`, physically breaking the raymarched silhouette. | Rhino armor hide shields, basalt carapace ribs, lamellar plates |
| `dermal_tubercle_bump(p_local, region_mask, scale, depth) -> m` | Subtract from base SDF for raised knobby nodules/calluses strictly inside `region_mask in [0,1]`. | Flank/knee/brow hide tubercles fading on soft underbelly |
| `growth_flow_pattern(s, theta, ring_freq, flute_freq, tip_wear) -> v2` | Returns `[signed_relief, groove_mask]` along curve fraction `s in [0,1]` & azimuth `theta`, smoothly worn smooth toward `s -> 1`. | Keratin horn rings, bone tusks, claws, antlers, fluted crests |
| `contact_seam_mask(d_other, width_m, warp) -> f` | Exact `[0,1]` proximity mask at the signed-distance zero crossing of straps, tack, saddles, or chains. | Girth-strap chafe, leather indent, bronze verdigris bleed |
| `ground_weather_masks[S](p, n, mud_h, noise_v) -> v2` | Returns `[mud_splash, dorsal_dust]` (`+y` up, ground `y = 0`). | Cracked dried mud on hooves/ankles/belly; dust on `n.y > 0.45` shelves |
| `sdf_curvature_masks(d0, dxp, dxm, dyp, dym, dzp, dzm, eps) -> v2` | Cheap 6-tap Laplacian returning `[convex_wear, concave_grime]` in `[0,1]`. | Polished/abraded convex ridges vs. dark oil/grime & AO in folds |
| `dynamic_join(da, db, k_soft, k_sharp, sharp_mask) -> m` | Spatially varying blend sharpness (`k_soft` → `k_sharp`) using point-invariant `smin` bounds. | Smooth muscle-to-muscle flow transitioning to razor-crisp bony seams |
| `overlap_apron_join(d_under, d_over, attach_mask, k_attach, lip_r, crease_depth, crease_w) -> m` | Asymmetric flap join: smooth dorsal hinge (`attach=1`) transitioning to crisp beveled overhang + recessed undercut trench (`attach=0`). | Rhino shoulder shield, neck collar, haunch armor skirt |
| `flexion_joint_join(d_upper, d_lower, fold_mask, k_taut, k_pinch, roll_h, band_w, pleats) -> m` | Physics-aware limb joint along exact medial seam `d_upper - d_lower`: taut outer bone (`fold=0`) vs. pinched crease + buckled stacked skin rolls (`fold=1`). | Knees, elbows, hocks, wrists, neck flexion |
| `chisel_plane(d, plane_d, k_edge, mask, reach) -> m` | Localized IQ planar bevel cut via shifted `smax` without `mix()` SDF smear. | Scapular spine, mandible jaw, zygomatic cheek, pelvic iliac crest, shin bone |
| `gravity_drape_fold(d_body, u_seam, height, lip_w) -> m` | Asymmetric gravity-hanging fold: broad upper apron → sharp overhanging lower lip → tight undercut trench. | Neck dewlaps, jowls, rhino flank folds, heavy cloth/hoodie drapes |
| `strap_pinch_join(d_body, d_strap, indent, bulge, band_w) -> m` | Indents tissue under `d_strap <= 0` and raises pinched displaced bulges flanking both edges of the strap. | Leather girth straps, belts, iron siege collars, rope & chain bindings |
| `chamfer_union` / `chamfer_sub` / `chamfer_inter` (`stdlib/sdf/solid.loft`) | Hard-surface 45° Mercury-style beveled joins (`L = 1.0`, zero roundness). | Riveted iron brow chamfrons, armor plates, buckles, fractured basalt |
| `cracked_dermis_normal` / `fractured_rock_normal` / `hammered_metal_normal` (`stdlib/materials/surface_relief.loft`) | Calibrated tangent-projected 3D Voronoi hide, cleaved rock, and forged-metal peen micro-normals. | Tactile matte cracked hide (never smooth clay), cleaved basalt, forged war-bronze |
| `stdlib/sdf/soft_tissue.loft` | `gravity_blubber_sag`, `hanging_dewlap_wattle`, `junction_blubber_folds`, `subcutaneous_weight_pocket` | Visceral belly sag, pleated chin/throat dewlap, armpit/groin/hip blubber rolls |
| `stdlib/sdf/gear_fit.loft` | `conformal_strap_sdf`, `catenary_bridged_strap`, `conformal_armor_plate`, `contact_load_mask`, `loaded_flesh_response` | Non-clipping body-hugging collars/straps, catenary throat bridging, flesh indentation under tension |
| `stdlib/sdf/continuum_skin.loft` | `skin_deformation_strain` (2×2 Cauchy–Green eigen-decomp), `incompressible_skin_bulge`, `compression_buckle_relief`, `material_space_dermis_normal` | Generic 4D volumetric skin stretch, incompressible thickening & Euler buckling during motion (`0` swimming) |
| `stdlib/materials/anisotropic_dermis.loft` & `dermal_color.loft` | Strain-warped Voronoi scales + branching crease normals (`morph_dermis_*`) and fold vascular colorization + Voronoi pigment/mortar breakup (`voronoi_hide_mottle`, `fold_vascular_colorize`, `anatomical_hide_palette`) | Non-uniform living hide: elongated outer plaques, tight inner creases, warm dark fold dermis |

**Minimal Loft pattern** (full verified smoke: [scenes/smoke_shape_detail.loft](../scenes/smoke_shape_detail.loft), `derived L = 2.5288`):
```loft
use stdlib::sdf::solid::{capsule, sphere, smin}
use stdlib::sdf::shape_detail::{
  joint_crease_fold, plate_step_fold, dermal_tubercle_bump,
  growth_flow_pattern, contact_seam_mask, ground_weather_masks, sdf_curvature_masks
}

fn body_sdf(q: p3@World) -> m {
  let base = smin(capsule(q, [0, 1.0, -0.8]@World, [0, 1.1, 0.8]@World, 0.55m), sphere(q - [0, 1.2, 1.1]@World, 0.36m), 0.18m)
  let d_plate = plate_step_fold(base, q.z - 0.15m, 0.032m, 0.045m)
  let crease  = joint_crease_fold(q, [0, 1.05, 0.65]@World, normalize([0.0, 0.25, 0.96])@World, 0.42m, 0.018m, 34.0)
  let flank   = smoothstep(0.35m, 0.95m, q.y) * smoothstep(0.15m, 0.48m, abs(q.x))
  d_plate + crease - dermal_tubercle_bump([q.x, q.y, q.z], flank, 14.0, 0.008m)
}
```
- **What to use directly:** Import `stdlib::sdf::shape_detail::*`, `stdlib::sdf::solid::*`, `stdlib::sdf::sculpt::*`, `stdlib::sdf::creature::*`.
- **Full hero showcase:** [scenes/stormwall_armies_v6/war_rhino_hero.loft](../scenes/stormwall_armies_v6/war_rhino_hero.loft) (`15` pure analytic `Traced` SDF kinds, zero `VolField`, `L = 1.00..4.45`, `179 ms` GPU, using `flexion_joint_join`, `overlap_apron_join`, `dynamic_join`, `chisel_plane`, and all `shape_detail` masks) + earlier 2-beast baseline [scenes/stormwall_armies_v4/war_animals_astra.loft](../scenes/stormwall_armies_v4/war_animals_astra.loft).
- **When to fork:** Copy a macro rig or create a new `scenes/<asset>/` module; keep `shape_detail.loft` generic.

---

### B. 4D Geometry-Aware Continuum Materials (`stdlib/materials/continuum*.{loft,wgsl}`)
Continuum Materials bake a compact `2×256²` linear-moment pyramid (`ContinuumBank`, 8 mip levels = `3.33 MiB`, **0 ms/frame after frame 0**, `0 LOC` in `crates/`) across 2–3 physical donor states (intact vs. chipped, relaxed vs. compressed, smooth glass vs. conchoidal fracture).

**Making any Continuum Material 4D Geometry-Aware (zero donor rebake):**
Feed the outputs of `shape_detail` + live motion/time (`t`, joint strain `ε(p,t)`, impact history) directly into the runtime evaluation controls:
- `convex_wear` + `contact_seam_mask` → drive live `wear` / chipped-donor blend at ridges, horn tips, and chafed strap seams.
- `concave_grime` + `ground_weather_masks.x` (mud) → drive dark damp crevice/ankle weighting & roughness shifts.
- `bend_axis` / `growth_flow` / `gravity` → orient anisotropic slope moments and runoff streaks along the 3D form.
- Expose live `param` controls (`fold_depth`, `mud_height`, `patina_wear`, `obsidian_finish`) so every instance morphs cleanly without rebaking.

**Ready-to-import Continuum modules (and best files to fork for new materials):**
- **Obsidian (volcanic glass + basalt fissures):** `stdlib/materials/continuum_obsidian.{loft,wgsl}` + binding-agnostic `continuum_obsidian_core.wgsl` (`variant 0` Tumbled/Fractured, `1` Whisper Veil, `2` Basalt-Obsidian Fissures). Hero ref: [scenes/monolith_golem/epic_movie.loft](../scenes/monolith_golem/epic_movie.loft).
- **Granite / Basalt Masonry:** `stdlib/materials/continuum_granite.{loft,wgsl}` (used on the 640 m fortress & canyon cliffs in [scenes/stormwall_100k/world.wgsl](../scenes/stormwall_100k/world.wgsl)).
- **Cedar Bark:** `stdlib/materials/continuum_bark.{loft,wgsl}` (cylindrical `0/2π` seam closure; ref: [scenes/continuum_cedar_tree/main.loft](../scenes/continuum_cedar_tree/main.loft)).
- **Woven Fabrics:** `stdlib/materials/continuum_fabrics.{loft,wgsl}` (5 recipes: silk satin, slubbed linen, denim, velvet, herringbone wool; ref: [scenes/continuum_fabrics/main.loft](../scenes/continuum_fabrics/main.loft)).
- **BSDF & Micro-Glints:** `stdlib/materials/openpbr.{loft,wgsl}` (always pair with `dfg_lut.wgsl`), `stdlib/materials/glint_ggx.{loft,wgsl}`, `stdlib/materials/woven_cloth.{loft,wgsl}`, `stdlib/materials/hair_marschner.{loft,wgsl}`.
- **To fork a new Continuum material** (e.g. `continuum_hide` or `continuum_bronze`): copy `continuum_fabrics.{loft,wgsl}` + `continuum_fabrics_deposit.wgsl`, keep `continuum_reduce_and_publish`, and swap the donor deposit shader + surface blend.

---

### C. 100k Crowds, Melee Clash Physics & XPBD Ragdolls (`stdlib/crowd/`, `stdlib/physics/`)
- **Use directly:**
  - `stdlib/crowd/combat_sim.loft`: `crowd_sim` (100k agents + 2 m spatial grid + tier culling), `crowd_pressure` (bilinear relaxation), `crowd_debris_draw`, `crowd_fx` (flickering torch cores + velocity-stretched combat sparks).
  - `stdlib/crowd/clash_physics.loft`: `clash_physics` (front-rank real sword-clash impulse solver + spark emissions).
  - `stdlib/crowd/mesh_crowd.loft`: `mesh_crowd_near` (real triangles) + `mesh_crowd_far` (8×8 hemi-octahedral baked impostor atlas).
  - `stdlib/physics/ragdoll.loft`: `ragdoll_tables` → scene collider pass → `ragdoll_advance` → `ragdoll_draw` (full XPBD articulated bodies colliding with live crowd).
- **Fork for your scene:** Supply your own `battlefield.wgsl` (muster, terrain, camera spline, `crowd_lit`) and unit rig (`rig: ".../rig_units.wgsl"`). Reference scenes: [scenes/stormwall_100k/main.loft](../scenes/stormwall_100k/main.loft) and [scenes/stormwall_clash/main.loft](../scenes/stormwall_clash/main.loft).

---

### D. Unified 3D Audio–Motion–Render (`stdlib/audio/` + `loft-tools av-bake`)

For a moving source with known obstruction, import [`arrival_path`](../stdlib/audio/spatial/propagation.loft) for ear delays, gain and cutoff. [Try the Loft example](../scenes/smoke_audio_arrival.loft). For offline PCM and browser output, see [Serenity’s mixer and example](../scenes/orbital_burn/sound.md). For geometric occlusion use the spatial pipeline below.

One scene graph drives kinematics/physics → 3D spatial audio → reactive visual polish with **0.000 ms A/V lock** and **+12 net LOC in `crates/`**:
1. **Bus (`stdlib/audio/bus.loft`):** `audio_bus_tables` → `audio_bus_begin_pass` → scene/crowd/clash/ragdoll emitters (`stdlib/audio/crowd_bus.loft`) → `audio_bus_commit` (deterministic 1-WG 64-bit bitonic sort).
2. **Real-SDF 3D Spatializer & Speaker Safety (`stdlib/audio/spatial/spatial_pipeline.loft`):** `spatial_caldera_audio` / `spatial_stormwall_audio` (<= 52 voices, `d(t)/343` Catmull-Rom Doppler, Woodworth ITD, Brown-Duda ILD, 16-tap Fresnel SDF occlusion, `CAM_FLAG_CUT` 12 ms crossfade, 144-sample lookahead smooth `tanh` true-peak limiter `<= -1.11 dBTP`).
3. **Reactive Visuals (`stdlib/audio/signal.loft`):** `sample_audio_track` reads `AudioSignals` into `CurrentAudio[0..1]` (`rumble`, `peak`, `impact_shock`, `hf_crackle`) for camera tremor, eye/fissure glow, and blast flash.
4. **Single-Command Two-Phase Bake & QA:**
   ```sh
   ./target/lab/loft-tools av-bake scenes/monolith_golem/epic_movie.loft \
     --out out/movie.mp4 --size 1280x720 --frames 205 --fps 24 \
     --audio-table AudioOutBlock --audio-rate 48000 --audio-channels 2 \
     --trim-leading-samples 144 --postroll-frames 1 --signal-table AudioSignals \
     --tables out/emerge_01_hero/emerge_01_tables.json --omit-audio-pass 'audio_*'

   uv run --offline --with numpy --with scipy python3 tools/audio_qa/math_critic.py \
     out/movie.wav volcano --events-json out/events.json --camera-json out/camera.json

   # General speaker-safety, characterization & reference audit (v2, 0 LOC in crates/; see tools/audio_qa/README.md):
   uv run --offline --script tools/audio_qa/audit_audio.py --profile blast --characterize \
     --ref out/references/volcano_study/stromboli_eruption_48k.wav --ref-mode style out/takeoff.wav
   uv run --offline --script tools/audio_qa/audit_audio.py --ref out/takeoff.wav --ref-mode codec out/movie.mp4
   uv run --offline --script tools/audio_qa/audit_audio.py --sections 0:5,5:12.5,12.8:17.8 out/movie.wav
   ```
   - **To fork for a new world or engine SDF:** copy `stdlib/audio/geo/caldera_scene_air.wgsl` (world spatializer) or `stdlib/audio/geo/serenity_bell_{air.wgsl,3d.loft}` (3D FDTD engine bell IR), and run `audit_audio.py --profile voice|blast|engine|ambient` on all exported WAVs & MP4s (pass multiple stems together to flag `shared_cavity_mode` resonances).

---

### E. Edge filtering, glass and light wrap

Use these opt-in WGSL libraries from linked passes. The Loft modules expose only the scalar helpers and records declared there. See the [audit and measured limits](../design_docs/ASTRA_GATE2_CODE_AUDIT.md).

- For a [machined tube](../scenes/optics_library/metal_edges.loft), import `//@import "../../stdlib/materials/edge_optics.wgsl" as eo`. Pass GGX **alpha** axes, a full footprint width in metres and a shape operator in the supplied tangent frame to `eo::edge_ray_cone_footprint`. Use its rotated frame and both widths together. In raster code call `edge_spec_aa_frag` from `edge_optics_frag.wgsl` before divergent exits. Fold unresolved slope variance once.
- For isotropic multiple scattering bind `stdlib::materials::edge_dfg::{EdgeDfg}`. Cache `edge_dfg_mean(EdgeDfg, rough)` outside the light loop, then add `edge_ggx_kulla_conty_dfg(EdgeDfg, mu_o, mu_i, rough, mean, f_avg)` to the BRDF. Here `rough` is perceptual roughness. The legacy DfgLut has a different layout. See the [furnace](../tools/loft-verify/optics/furnace.wgsl).
- For [traced glass](../scenes/optics_library/prism_lens.wgsl), import `glass.wgsl`. In a unit frame with `wo.z > 0`, use `sample_glass_bsdf(wo, eta_o, eta_i, alpha_xy, GLASS_TRANSPORT_RADIANCE, xi3)`. Multiply throughput by `weight` directly. Terminate nulls. Only transmission changes the medium. Keep the wavelength fixed across events and apply Beer before each hit. `prob` is a mass for delta events and a solid-angle density for rough events.
- The [raster pane](../scenes/optics_library/glass_pane_raster.loft) validates every reconstruction tap and its fallback against exit depth. Use `glass_incoherent_slab` once and replace the covered pixel with opaque blending.
- For scene-linear wrap import `stdlib::post::light_wrap::{light_wrap_linear}`, then call `light_wrap_linear(Beauty, Guide, Wrapped, gain: 0.18)`. Supply positive axial metres in Guide.w, zero for sky and negative for invalid. Hardware depth needs camera coefficients. Vis64 range gives approximate slope rejection. In `post_pipeline_fused_wrap_linear` the threshold is in graded units. The [oracle](../scenes/optics_library/light_wrap_oracle.loft) exercises both paths.

---

## 2. Visual Reflection Loop & Dataset Trace Workflow

Never trust blind zero-iteration drafts alone — run **`tools/aaa_sculpt_loop.py`** against a live `loft-tools serve` session (supports both **Codex `gpt-6.2-sol`/`gpt-6.2-astra`** and **Claude `claude-opus-5-5`** via `--backend auto|codex|claude`):

```sh
# Start from a frozen Pass-1 blind draft (copies --ref-scene -> --scene, starts at `reflect`):
python3 tools/aaa_sculpt_loop.py \
  --name hero_v2 --model gpt-6.2-sol --effort high --port 7762 \
  --scene scenes/my_asset_v2/hero.loft \
  --ref-scene scenes/my_asset/hero.loft \
  --ref-image out/my_asset/pass1.png \
  --brief scenes/my_asset/BRIEF.md \
  --out-dir out/my_asset_v2 \
  --start-from-draft --auto-steps 3
```
- Writes `gallery.html`, `NOTES.md`, `loop_state.json`, 4-view `final_sheet.webp` (Front / Hero 3/4 / Profile 90° / Resin Clay), `final_crops.webp` (4× focal close-ups), and `final_inspect.webp` (Mean H / Darboux d1 / Residual Delta).
- Archive & label rollouts in `out/tinker_rollouts/CORPUS_INDEX.json` (respecting the `tos_guardrail`: Codex/Gemini/Loft-native = `training_eligible: true`; Claude Opus/Fable = archived `eval_reference_only`).

---

## 3. Where the Meta-Engine Core Lives (`crates/` & `tools/`)

Consult these files only when inspecting compiler diagnostics, ABI layouts, pass scheduling, or CLI tooling — **do not add scene/material/audio special cases here**:

| Crate / Tool | Responsibility & Key Entry Files |
| --- | --- |
| **`crates/loft-parse`** | Lexer, `.loft` AST parser, grammar (`crates/loft-parse/src/parser.rs`) |
| **`crates/loft-check`** | Typechecker, `@Space` unit/coordinate checking, auto-diff (`surface(u,v)` smoothness rules E307/E405), Lipschitz bound derivation (`crates/loft-check/src/`) |
| **`crates/loft-ir` + `crates/loft-emit`** | Lowering `.loft` functions/kinds/schedules into WGSL & `{{HOLE}}` template splicing (`crates/loft-emit/src/`) |
| **`crates/loft-passes`** | Schedule compilation, resource/target/table binding, `Prepared::pass_waves` DAG (`crates/loft-passes/src/bundle.rs`, `schedule.rs`) |
| **`crates/loft-runner` + `crates/loft-native`** | Single generic `wgpu` runner: `Loaded::{pass_waves, try_frame_omitting}`, compute/render dispatch, table upload/readback (`crates/loft-native/src/lib.rs`, `crates/loft-runner/src/`) |
| **`crates/loft-cli`** | `target/lab/loft check|build|docs|context|profile` CLI (`crates/loft-cli/src/main.rs`) |
| **`tools/loft-tools`** | `serve` (live HTTP `/render`, `/pick`, `/table`, `/dump`, `/reload`), `run` (DAG graphs), `render`, `clip`, `dump` (`StreamingWavWriter`, `--skip-render`, `--omit-pass`), `av-bake`, `export` (`.glb`) (`tools/loft-tools/src/{main,dag,render,dump,serve}.rs`) |

Run `loft docs` to list all embedded guides and skills. Start with [Studies](STUDIES.md) or `loft context --guide studies`.

- Architecture & Red Lines: [docs/PHILOSOPHY.md](../docs/PHILOSOPHY.md) · [design_docs/meta_engine.md](../design_docs/meta_engine.md) · [docs/spec/README.md](../docs/spec/README.md)
- Agent Skills (read before authoring in each domain):
  - Characters & Raymarched Shape-Aware Detail: [.agents/skills/sdf-character-craft/SKILL.md](../.agents/skills/sdf-character-craft/SKILL.md)
  - Continuum Materials & Multi-Bounce PBR: [.agents/skills/continuum-pbr-craft/SKILL.md](../.agents/skills/continuum-pbr-craft/SKILL.md)
  - Visual Look-Dev & Art Direction: [Visual studies](../.agents/skills/visual-studies/SKILL.md) · [Game views](../.agents/skills/game-view-study/SKILL.md)
  - Locomotion & Acting: [.agents/skills/motion-craft/SKILL.md](../.agents/skills/motion-craft/SKILL.md)
  - 3D Volumetric Audio & Sound Direction: [.agents/skills/audio-sound-direction/SKILL.md](../.agents/skills/audio-sound-direction/SKILL.md) · [.agents/skills/physical-3d-audio-craft/SKILL.md](../.agents/skills/physical-3d-audio-craft/SKILL.md)
