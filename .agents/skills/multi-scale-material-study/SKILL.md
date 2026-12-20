---
name: multi-scale-material-study
description: >-
  Run Loft procedural finish, image-free surface, wear and lighting studies,
  including 4×3 comparisons for Forest, Heron, and Hairy, Leafy, or Pixar Golems. Use for material or finish comparisons across physical
  scales, native-crop review, and 3D verification under calibrated scene light.
---

# Multi-scale material study

For a quick ball, bevel and lighting comparison, start with [Visual studies](../../../docs/STUDIES.md) or `loft docs studies`. Use the larger matrix below when the decision depends on physical scale.

Start with the feature and finish decision the showcase needs. Name one focal cue,
a clean control or reference crop and its scale, the light that should reveal it, and the quiet
areas around it. Define the form in clay before adding surface detail. Read the
[Texture Craft Guide](../../../docs/TEXTURE_CRAFT_GUIDE.md) and pair with
`visual-art-direction` and [SDF Character Craft](../sdf-character-craft/SKILL.md)
for composition and character forms.

## Diagnose a flat metal panel

1. Hold the lens, pose and exposure fixed. [Slide between normals and roughness](../../../design_docs/screen_studies/serenity-closeups/index.html#surface-Hinge). Pick a screw seat and a cut. Look for their boundaries in both passes. The slope describes direction and the roughness describes the remaining spread. A bright rolled edge can be smoother than the bed of a cut.
2. [Remove the local lighting](../../../design_docs/screen_studies/serenity-closeups/index.html#light-Cover) on the same frame. In the live example, turn off nearby reflection and diffuse return separately. Look for the warm side of a neighboring part, the dark underside of its lip and the width of the clear highlight. Compare the final shaded pixels as well as the incoming light channels.
3. [Check the wider shot](../../../design_docs/screen_studies/serenity-closeups/index.html#compare-Flight). If the outline and openings disappear, check the shape and depth of the parts first. If glints sparkle or vanish as the view moves, test slope filtering and projected feature size. If the uncompressed camera stays sharp, check the decoded movie at the same time before editing the material.

## Image-free comparison

Read [Procedural finishes](../../../docs/PROCEDURAL_FINISHES.md) and start with the [Loft finish study](../../../scenes/finish_study/main.loft). Use [these substrate recipes](../continuum-pbr-craft/references/procedural-finishes.md) to select a real feature size, placement rule and expected light response. A clean seeded specimen is the reference. Keep the same physical landmark centred throughout the zoom.

For a quick decision, render the control and one treatment at the intended view and the closest useful crop. For a full comparison, use the four rows below at each of the three widths. Keep any unsupported layers disabled. For example, test a pressed grain and then a thumb path on rubber. Save blade scratches for an object with a reason to have them.

| Row | Hold the seed and geometry fixed | Expected change |
| --- | --- | --- |
| 1 | Clean substrate with its broad finish | The form and main return read without detail. |
| 2 | Add formed grain, pores or tool marks | A rake reveals local direction. A broad source still reads as a continuous shape. |
| 3 | Add one local event such as compression, dampness or a chip | The exposed patch changes more than its protected neighbour. The substrate remains identifiable. |
| 4 | Change one quantity from row 3, such as doubling cut depth or halving coverage | Depth changes the normal response. Coverage changes the area affected. Predict which row will survive the pullback. |

At 1200 pixels across the widths below, a 12 mm thumb path occupies 150, 30 and 8 pixels. A recurring 0.4 mm pore pitch occupies 5, 1 and 0.27 pixels. Expect distinct pores in the first view and a stable broader reflection in the other two. A 256² tile across 96 mm would already sample that pitch at only 1.07 texels per period. A larger output cannot recover it. Shorten the donor span or evaluate this band separately.

When a close-up works and the wide shot looks polished, freeze the time and light. Check whether the camera scales material strength before the shader filters the same detail again. A mark that still spans a pixel should survive on a face turned toward the camera. At grazing angles, inspect the long and short axes of the local pixel footprint separately. Let unresolved slope variation broaden the reflection. For sparse damage, keep a share of the original highlight from intact material. Test a moving glint through the transition.

Compare a protected area and a worn one in both shots. Measure the area of very bright highlights alongside mean brightness so a darker exposure alone cannot pass. If all the fine marks are already below a pixel, add a larger feature with a physical cause such as a rubbed margin or a recessed clamp. See the [drive joint and matched crops](../../../scenes/orbital_burn/fitted-lighting.md#matched-crops).

### Review with the user

- [ ] Show two labelled frames at equal exposure and physical width. Name the single changed input and give its values. Include a native crop at the same landmark.
- [ ] Check colour, normal, roughness, coverage and beauty where available. Under opposite rakes a ridge should reverse its bright side. A stain stays on the same side. Inspect the quiet patch for accidental repeated marks.
- [ ] Turn the object under a fixed light, then move only the light. A mark follows the object. The highlight travels across it. Check a curved surface, chart boundary and silhouette for stretching, false seams and flat edges.
- [ ] Pull back through the transition in small steps. Look for a jump in highlight width, brightness drift or sparkling. Review the final framing at native size and as a thumbnail. Separate measurements from visual judgements and list any missing diagnostic passes.
- [ ] For a movie, verify that the production camera sees the same parts, finish and light sources as the close-up. Check the native render size before any scaling. Hold the exact same time in the raw render and the decoded movie. Pause, scrub and change finishes to catch a player silently switching back to preview geometry. Compare a silhouette, a narrow reflection and a small patch of texture separately. See the [flight check](../../../tools/loft-verify/serenity-fitted.cjs) and [compression study](../../../tools/loft-verify/serenity-compression.cjs).
- [ ] State which variant to keep, why, and where its extra memory or shading cost becomes worthwhile. Recheck under the actual scene lights.

For a moving mesh, compare the [Live](../../../scenes/orbital_burn/fitted.loft) and [Cinema](../../../scenes/orbital_burn/cinema.loft) schedules with the same geometry, clock, lens and stock. Match the renderer and table hashes between the material crop and the wide shot. Check one grazing seam, one whole assembly and the delivery framing. Separate direct, glossy and diffuse contributions at the same sample count with the [exposure check](../../../tools/loft-verify/serenity-cinema-check.cjs). Turning the light alone must leave the pigment, normal and roughness captures identical. Inspect the actual movie frame after encoding as well.

For working examples, the [WebGL studio](../../../tools/loft-verify/serenity-stock-study.cjs) tests a material on simple forms and probes texture wrap. The [packed stock check](../../../tools/loft-verify/serenity-stock.cjs) compares reconstructed and terminal roughness. The [macro study](../../../tools/loft-verify/serenity-macro.cjs) shows fixed cameras and diagnostic captures. See [lighting notes](../../../scenes/orbital_burn/lighting.md) for invocation and interpretation. Borrow the test setup. Replace the ship scale, material IDs and exposure with the target's.

## Material and AA gates

- **Select the source from the brief.** Build image-free studies from authored fields or seeded generated tables. For imported materials use `pbr_pack` with a supplied or licensed pack. See [Core Renders and importers](../../../docs/CORE_RENDERS.md).
- **Keep stone and organic skin free of blanket gloss.** For porous stone, use base `roughness` 0.72–0.92, EON `diffuse_roughness` ≈ 0.85, and local damp patches with `coat_rough >= 0.42`. Keep unfiltered sky reflections off faces.
- **Bandlimit fine detail with `bandlimit_lod`.** Use 8× Halton TAA for realtime, edge-aware RGSS for SDF stills, and 2×2 SSAA for dense raster stills. Set `strength = 0.0` for exact filtering bypass and use `aa_none` for raw AA diagnostics. See [Bandlimiting and AA](../../../docs/BANDLIMIT_AND_AA.md).

## 4×3 flat-slab matrix

Use four distinct rows (four material recipes, finish settings, or light
treatments on one locked material). Write a prediction for each row. Compare
every row in all three columns with the same calibrated
[`micro_studio`](../../../stdlib/engines/micro_studio.loft) relief,
horizon, transport and photograph passes. Approve a material only after
inspecting all three widths.

| Column | Physical subject width | What must read |
| --- | ---: | --- |
| Macro | 96 mm | Grain boundaries, cleavage, cut fibres, coat edges, relief shadows |
| Prop / Character Mid | 480 mm | Fracture planes, feather groups, locks, drape or sculpted bevels |
| Scene / Boulder Distance | 1800 mm | Large masses, quiet areas and coherent highlights |

Keep the chart origin, seed, evaluator, aspect ratio, camera, exposure and
sampling policy fixed across cells. Change only the row variable and physical
framing. Pass position, height and pixel footprint in metres to
`evaluate(p_m, n, treatment, fp_m) -> MicroSurface`. Keep feature wavelengths
fixed in world units. At 1200 pixels across, the predicted pitches are
0.080, 0.400 and 1.500 mm/pixel.

Pass the optional `window` callback to [`micro_studio`](../../../stdlib/engines/micro_studio.loft) (as in [`smoke_granite_study.loft`](../../../scenes/smoke_granite_study.loft)) returning `vec2(width_mm, max_relief_mm)` for 96 / 480 / 1800 mm — no study-local copy of `micro_studio` is needed. The studio scales sample coordinates, footprint, and the 1.25× bake span automatically while keeping slopes exact. Record both mm/texel and mm/pixel. Resizing a 96 mm render leaves the physical study at 96 mm.

## Three spatial-frequency budgets

The numerical contrast and repetition gates below target landscape and character studies. For a deliberately periodic weave, turning marks or a quiet glaze, declare expected peaks and contrasts from the construction instead. Check for unwanted tile repeats separately from intended spacing.

| Band | Author and measure |
| --- | --- |
| Meso-structure, 30–250 mm | Require **≥65%** of band-limited linear luminance contrast energy at **both** 480 and 1800 mm. Build fracture planes, plumage layers, fur locks, cloth folds, Pixar bevels or moss cushions into the form and relief. |
| Surface fabric, 1–8 mm | Harmonize weathered albedo. Budget **Δ ≤ 0.15–0.22** in linear reflectance over this band for outdoor and character materials. Use the tight end for quiet areas. Carry detail through relief, normal cleavage, anisotropic specular and sheen in the target material. |
| Micro-roughness, <1 mm | Filter using the physical pixel footprint. Attenuate resolved slopes and fold rejected analytic slope variance σ² into perceptual OpenPBR GGX roughness `min(1, (r⁴ + σ²)^(1/4))` once. Compare light elevation with the relief horizon for self-shadowing. Require **<1.5%** shift in integrated linear specular energy at 4× minification. |

On an interior crop, remove DC and window the edges. Integrate squared linear
luminance over the 30–250 mm wavelength band and divide by energy over all
resolved non-DC bands. Keep the crop rule, exposure and masks fixed. Compare
the specular-only linear result at native pitch with a four-times-coarser
render of the same physical area, weighting pixels by covered area. Record
`abs(E_coarse - E_native) / E_native`. Use a measurable specular signal for
this test. Inspect roughness against the predicted folded value, compare coat
on/off at fixed base roughness, and bracket SSS weight and radius against
geometric thickness with a zero-SSS control. Use diagnostic channels in
study-local outputs, before display encoding.

### Anti-repetition and periodicity-spike gate

At **480 mm** and **1800 mm**, use the same windowed linear-luminance crop
and inspect the 2D power spectrum in radial and azimuthal coordinates over
**30–250 mm**. For each local peak, divide its power by the median power of
neighboring bins at comparable wavelength, excluding the peak and its
window skirt. Record the largest ratio and require **<12×** at both widths.
Check paired peaks and their harmonics for a directional lattice even when
the integrated meso-energy budget passes. Inspect the **1800 mm** plate at
**25%** specifically for repeating brick courses, corduroy waves and square
tile cadences. Reject visible repetition.

Set `MicroSurface.thickness_mm` for thin materials. Start with **0.20–0.45 mm**
for leaf lamina, **1.0–1.8 mm** for midribs and veins, **2+ mm** for opaque
overlaps, and **0.30–0.60 mm** for linen or feather vanes. Author the absorption
tint and length with `sss_color` and `sss_radius_mm`. Compare lamina, vein and
overlap samples under rear light and repeat with `sss_weight = 0`. Leave
`thickness_mm` at zero for solid wax, horn, stone or jade.

## Iterate natively on Metal with warm `loft-tools` + `--gpu-burst`

For the full Forest, Heron or Golem study, run **4–7 visual refinement rounds** natively on Apple M4 Metal using warm
single-compile batching (`loft-tools run GRAPH.json` with `sweep`/`sheet`, or
`loft-tools serve`) wrapped in **`agent-build --gpu-burst`** (`<= 90 s`,
1-at-a-time, automatically verifies host memory floor and live hardware GPU
headroom `<= 85%` so short renders never stall behind long ML training runs).
Do **not** spawn 12 cold `loft render` processes in a loop or hack CPU
SwiftShader wrappers. Open the matrix and examine full-size, grayscale and 25%
views each round. Save the case, physical pitch, overrides, diagnostic results
and one concrete visual correction per round. Subtract dense detail before
adding another layer. Use **`agent-build --zero-contention --timing-json`**
strictly when measuring contention-free `loft profile` frame times.

Reject the study if any native crop shows one of these failures:

1. **Voronoi rubber dots.** Rounded islands repeat across a smooth host without a physical fracture, fold or exposed layer.
2. **Smooth wax gaps.** Quiet material loses its fabric under grazing light or reads as melted filler between marks.
3. **Uniform comb hatching.** Fibres, feather barbs, knit or tool marks run in equally spaced lines with identical ends.
4. **Spot-coloured noise.** Pigment becomes isolated flecks rather than tracking the grain, wear or surviving layer.
5. **Salt-and-pepper distance static.** Fine detail sparkles or breaks up the form at 480 or 1800 mm.
6. **Flat SSS.** The thin edge looks painted. It shows no increase in transmission as thickness falls under a rear light, or still glows with SSS disabled.
7. **Uninspected renders.** Open every final image and its native crops. Compare with an unresized control or reference crop and log its pixel rectangle.

## Verify the finalist in 3D

Follow every flat matrix with
[`lighting_study`](../../../stdlib/engines/lighting_study.loft).
Keep the evaluator, physical feature sizes and winning finish. Check curved
highlight travel and anisotropy on the sphere, normal and coat separation
across the beveled ridge, and thickness-dependent transmission in the wedge.
The 3D specimens keep analytic silhouettes and use surface charts and relief
horizons for shadowing. Use the flat pass to inspect deeper view-ray displacement.
The 18% grey floor exposes exposure drift and gives a contact-shadow reference.
Use the target showcase's exact key, fill, rim, bounce and exposure. Start with
the matching stock rig and match scene values in the study-local rig definition
when the target differs.

| `light_rig` | Rig | Inspect |
| --- | --- | --- |
| 0 | Rainforest Overcast + Warm Lantern Bounce | Zenith skybreak, warm 2400 K lower-left bounce and damp canopy-floor separation |
| 1 | Golden-Hour Marsh Rim | 12° sun on Heron feather rims, hair silhouettes and the thin backlit wedge |
| 2 | Pixar / Film 3-Point Character Studio | 40° azimuth / 35° elevation soft key, 1:3 cool fill and overhead/back rim |
| 3 | Harsh Grazing Raking Inspector | 14° key across relief, roughness transitions, coat boundaries and anisotropy |

Use the [jade smoke scene](../../../scenes/smoke_lighting_study.loft) as a wiring
example. Bundle the matrix, native crops, the winning 3D view, the measured
diagnostics and the selected settings in the handoff.
