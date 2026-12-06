# Face 03: Volcanic Wizard Crown (`face_03_volcanic_wizard_crown`) — Design & Iteration Notes

## Study Brief & Hard Requirements
- **Archetype:** 90% stratified jet-black volcanic obsidian slabs + 10% dark columnar volcanic basalt crevices (ZERO pale grey granite!).
- **Visage:** Iconic "Obsidian Gorilla Wizard" — dramatic swept-up obsidian brow horns / jagged tectonic crown plates framing the cranium, intense sunken eyes, sculpted cheekbones, bold gorilla nasal keel & flared nostrils, massive prognathic jaw, and deep geometric carved orbital magma rune-channels.
- **Audio-Reactive / Roar Magma:** 100% cold pitch-black carved obsidian at Rest (`rumble=0, peak=0`), igniting blazing amber->crimson strictly inside carved geometric orbital rune-channels & eye sockets on Roar Peak (`rumble=1, peak=1`), with 0 body seam leak and 0 nonfinite HDR pixels.
- **Engine Constraints:** 0 LOC in `crates/`, zero `cargo build`, prebuilt `./target/lab/loft` + `./target/lab/loft-tools`, all GPU renders serialized via `agent-build --gpu-burst --gpu-util 50 --max-wait 10`, explicit `"audit_hdr": 0` on beauty renders.

---

## Attempt 1 Plan (Written Before Code Edits)

### Root Cause Diagnosis of v3 "Grey Granite" Failure
Inspecting `stdlib/materials/granite_obsidian.wgsl` and `scenes/monolith_golem/capture_grounded.py`:
1. `obsidian_phases()` allocated large areas to matte grey `rind` (`phase.x`, albedo `0.017-0.020`, `roughness = 0.63`) and wide bands of pale `granite` fault fill (`phase.z`, `albedo ~ 0.03-0.06` with granite mica flakes), leaving glossy black volcanic glass (`phase.y`) as narrow streaks.
2. Under bright studio softboxes (`intensity 10-13`), matte `roughness = 0.63` rind spreads diffuse light evenly, reading unmistakably as grey matte granite with black streaks.

### Hypothesis for Attempt 1
1. **Material (`stdlib/materials/granite_obsidian.wgsl`, `scenes/monolith_golem/composite_part.wgsl`, `scenes/continuum_obsidian_sheet/composite_studio.wgsl`):**
   - Flip the surface budget to **~88-90% stratified jet-black volcanic obsidian glass** (`phase.y`: albedo `0.0022-0.0058`, glossy conchoidal fracture ripples + volcanic flow-strata banding, `roughness = 0.048-0.135`, crisp specular `f0 = 0.045`), **~2-3% dark quenched obsidian edge bevel** (`phase.x`: albedo `0.005-0.007`, `roughness = 0.24-0.30`), and **~9-11% dark columnar volcanic basalt crevices** (`phase.z`: deep charcoal-black basalt albedo `0.007-0.012`, `roughness = 0.40-0.52`, zero pale grey granite, zero bright mica speckle).
   - Add tilted flow-band stratification (`strata` planes with micro-terrace normal perturbations) combined with curved conchoidal Wallner ripples so every obsidian plate catches razor-sharp dark-glass specular ribbons.
2. **Sculpt (`scenes/monolith_golem/main.loft`, `scenes/monolith_golem/ray_bounds.wgsl`):**
   - Expand head `VolField` bounds (`HEAD_MIN = [-0.88, 1.38, 0.04]`, `HEAD_MAX = [0.78, 3.04, 1.46]`) so tall jagged crown plates and swept-up obsidian brow horns never clip even at maximum `look_up`.
   - Rebuild `head_sculpt()` with:
     - Dramatic **swept-up obsidian brow horns** (fierce downward glabella V-frown sweeping out and up into razor-beveled obsidian horn fins).
     - **Jagged tectonic crown plates** (tall central sagittal obsidian spire + stepped asymmetric lateral crown blades radiating from the cranium like a volcanic wizard diadem).
     - **Intense sunken eye sockets** shadowed beneath the brow visor, aligned accurately with `ember_center`.
     - **Sculpted angular obsidian cheekbones** and temporal side-plates.
     - **Bold gorilla nasal keel with flared nostrils** and carved dark nostril cavities, above a heavy faceted prognathic jaw that gapes cleanly on roar.
3. **Geometric Orbital Magma Rune-Channels (`scenes/monolith_golem/socket_cut.wgsl`, `scenes/monolith_golem/molten.wgsl`):**
   - Replace organic meandering cracks with **deep, chiseled geometric orbital magma rune-channels** built from exact 2D line-segment SDFs (guaranteed Lipschitz slope `<= 2.50 < 2.90 = FRACTURE_LIP`):
     - Upper brow-horn rune spine + inward crown chevron fork + outer temple lightning step + cheekbone tear-rune & angular glyph ticks.
     - Crisp beveled walls (`~18-24 mm` deep) with subtle volcanic edge chipping.
   - Keep `socket_lava` strictly `0` at Rest (`drive = 0`) and dim sleeping `socket_ember` at Rest (`0.0015` linear -> visually pitch-black cold obsidian sockets at Rest), igniting to blazing amber -> deep volcanic crimson strictly inside carved orbital channels & eyes on Roar Peak (`signals = (1, 1)`).

### Alternatives Rejected
- **Painting runes purely as albedo/emission masks without geometric carving:** Rejected because `capture_grounded.py` verifies 1:1 depth-vs-emission overlap (`recess > 1 mm`) and true carved 3D trenches catch real specular rim highlights when cold black at Rest.
- **Adding separate `Basalt` blocks for crown horns instead of sculpting into `head_sculpt`:** Rejected because `head_sculpt` is rigidly coupled to `look_up` pitch rotation in `composite.loft` and shares the `socket_cut` orbital rune frame seamlessly.
- **High metallic factor to fake obsidian gloss:** Rejected because real volcanic obsidian is dielectric glass (`IOR ~ 1.52`, `F0 ~ 0.043-0.046`, metallic `0.0`); Fresnel grazing reflections over near-zero jet-black diffuse albedo produce authentic obsidian glass without looking like painted chrome.

### Visual Critique
*(Pending baseline comparison and Attempt 1 preview render inspection.)*

---

## Attempt 1 Visual Critique & Monte Carlo Audit (`073a952e`)

### Monte Carlo & Geometric Audit Results (`out/face_03_cpu_a1/cpu_audit.json`)
- **Material phases (60,000 samples):** `obsidian_fraction = 92.67%` (`glass = 91.20%`, `quenched_edge = 1.46%`), `basalt_crevice = 7.33%`, `pale_grey_granite = 0.0%`.
- **Albedo & Roughness:** `albedo_luma_mean = 0.00356`, `albedo_luma_max = 0.00787` (true jet-black volcanic obsidian!), `glass_roughness_mean = 0.0856`.
- **Rune Lipschitz & Containment:** `socket_cut_max_grad = 2.495 < 2.90`, `max_carved_travel = 0.395 m < 0.624 m` (100% Roar Peak fill guaranteed), `bbox_zero_clipping = true` (`0.133 m` rest margin, `0.096 m` look-up margin).

### Honest Visual Critique of `out/face_03_cpu_a1/cpu_clay_4view.webp` (Score: 5.0 / 10)
1. **Blunt flat-topped crown blocks:** The crown spire, lateral plates, and brow horns terminate in flat horizontal box tops — reading like Lego bricks / castle battlements instead of razor-chiseled volcanic obsidian shards.
2. **Flat vertical face & bowling-ball skull/chin in 90° Side Profile:** The rear cranium and lower chin read as smooth balls, and the muzzle lacks classic forward-projecting prognathic silverback gorilla depth.
3. **Disconnected Lego brow + awkward forehead coin-slot:** The brow shelf shows a boxy horizontal step on the outer temple and the central `crown_split` reads like a vertical coin-slot rather than a volcanic glabella V-cleft.
4. **Weak Roar Peak gape:** The mouth aperture at Roar Peak reads as a narrow downturned slit rather than a ferocious wide roaring gorilla maw.
5. **Phase ratio tuning:** Basalt crevices measured `7.33%` vs target `~10%` (90% stratified obsidian / 10% dark columnar basalt crevices).

---

## Attempt 2 Plan (Written Before Code Edits)

### Hypothesis
1. **Razor-Pointed Obsidian Crystal Crown (`obsidian_blade` helper in `main.loft`):** Replace all blunt flat-topped crown boxes with diamond-faceted, steeply roof-beveled volcanic obsidian crystal blades that taper to razor-sharp arrowhead peaks and sweep aggressively BACKWARD in 90° Side Profile, plus facet the rear cranium into stratified tectonic plates.
2. **Authentic Prognathic Silverback Gorilla Anatomy:** Push the gorilla muzzle and flared obsidian nostrils boldly forward in `+Z` (`z ~ 0.46–0.50`) with a strong recessed nasal bridge, carve dramatic angular masseter/jawline cleavage planes to eliminate the bowling-ball chin, weld the furrowed V-brow smoothly into razor swept-up brow horns, and expand the Roar Peak maw aperture with subtle upper canine fang ridges.
3. **Tapered Sacred Geometric Orbital Magma Rune-Channels (`socket_cut.wgsl`):** Taper rune channel widths smoothly from bold socket roots (`14 mm`) to razor tips (`5.5 mm`) aligned directly along the swept brow horns, forehead wizard chevron, and angular cheekbones, while staying `< 2.90` Lipschitz safe and `< 0.44 m` travel.
4. **Exact 90% / 10% Material Calibration (`granite_obsidian.wgsl`):** Widen the dark columnar basalt crevices slightly (`bank_hw 0.044 -> 0.056`, `joint_d 0.024 -> 0.034`) to land squarely on **~90% stratified jet-black volcanic obsidian + ~10% dark columnar basalt crevices** (0% pale grey granite).

### Alternatives Rejected
- **Using curved organic devil horns:** Rejected because Face 03 is *stratified obsidian plates / jagged tectonic crown* — faceted angular crystal blades read unmistakably as fractured volcanic glass rather than organic keratin horns.
- **Over-exaggerating crown height beyond `y_local > 0.85`:** Rejected so the full crown stays framed inside both `VolField` bounds (`HEAD_MAX.y = 3.04`) and `face_crop` (`crop_uv`) without clipping during `look_up = 1.0`.

### Visual Critique
*(Pending Attempt 2 CPU 4-view clay + Monte Carlo audit inspection.)*

---

## Attempt 2 Visual Critique & Monte Carlo Audit (`7dabb6c8`)

### Monte Carlo & Geometric Audit Results (`out/face_03_cpu_a2/cpu_audit.json`)
- **Material phases (60,000 samples):** `obsidian_fraction = 90.03%` (`glass = 88.75%`, `quenched_edge = 1.29%`), `basalt_crevice = 9.97%`, `pale_grey_granite = 0.0%` — exact 90/10 target!
- **Albedo & Roughness:** `albedo_luma_mean = 0.00368`, `albedo_luma_max = 0.00787`, `glass_roughness_mean = 0.0856`.
- **Rune Lipschitz & Containment:** `socket_cut_max_grad = 2.374 < 2.90`, `max_carved_travel = 0.393 m < 0.624 m`, `bbox_zero_clipping = true` (`0.147 m` rest margin, `0.119 m` look-up margin).
- **Compiler checks:** `loft check` passed with 0 errors across `main.loft`, `composite.loft`, `continuum_obsidian_sheet/composite.loft`, and `epic_movie.loft`.

### Honest Visual Critique of `out/face_03_cpu_a2/cpu_clay_4view.webp` (Score: 7.8 / 10)
- **Major Wins:** Swept tectonic crown blades, fierce furrowed gorilla brow, forward-projecting prognathic silverback muzzle with flared nostrils, faceted jaw, crisp tapered geometric orbital magma rune-channels, and gaping roar maw with obsidian fangs read clearly across Front, 3/4, Side Profile, and Roar Peak.
- **Remaining Flaws to Fix in Attempt 3:**
  1. **Tiny raymarch speckle on outer-left crown shard tip** caused by linear Z-shear (`pz + lean_z * yp`) slightly exceeding unit Lipschitz (`~1.13`) on sharp bevels.
  2. **Crown blades slightly stubby/crowded:** Sharpening the arrowhead bevel angles and raising the central sagittal spire + inner diadem tips with cleaner V-notches will make the Gorilla-Wizard crown silhouette dramatically more regal and unmistakable.
  3. **Rear cranium still slightly smooth-spherical in 90° Side Profile:** Adding faceted occipital cleavage planes and a rear tectonic ridge eliminates the smooth sphere curve behind the crown.
  4. **Roar Peak maw & lower canines:** Deepening the roaring jaw cavity slightly and adding crisp lower obsidian canine silhouettes completes the ferocious roar expression.

---

## Attempt 3 Plan (Written Before Code Edits)

### Hypothesis
1. Replace Z-shear in `obsidian_blade` with exact **orthonormal 2D pitch rotation (`cos/sin`)** so `|grad(obsidian_blade)| <= 1.000` everywhere — zero tip artifacts in both GPU `VolField` and CPU raymarcher.
2. Elevate and sharpen the 5-blade tectonic crown hierarchy (tall razor central sagittal spire `h=0.39`, outward-fanned sharp diadem blades `h=0.34`, fierce swept brow horns) with steeper arrowhead cleavage planes (`0.90*abs(px) + 0.44*py`).
3. Facet the occipital rear skull with angled volcanic cleavage planes + a lower jaw masseter bevel so the 90° Side Profile is 100% carved monolithic obsidian from crown tip to jaw.
4. Deepen the Roar Peak maw opening slightly and add paired upper + lower obsidian canines, plus render accurate Planck volcanic crimson-orange emission in `cpu_verify_face03.py` matching `molten.wgsl`.

### Alternatives Rejected
- **Adding thin needle-like spikes (`w < 0.025 m`):** Rejected because the `128³ VolField` voxel spacing is `~12.5 mm`, so obsidian blades must stay thick enough at their core (`w >= 0.055 m` tapering sharply via planar cuts) to preserve crisp normals in the baked voxel volume.

### Visual Critique
*(Pending Attempt 3 CPU 4-view clay inspection.)*

---

## Attempt 3 Visual Critique & Final CPU Gate Verification

### Honest Visual Critique of `out/face_03_cpu_a3/cpu_clay_4view.webp` (512px/panel — Score: 8.8 / 10)
- **Silhouette & Crown:** The orthonormal pitch-swept `obsidian_blade` hierarchy produces a commanding, razor-sharp 5-point jagged volcanic obsidian Gorilla-Wizard crown (tall central sagittal obsidian spire + outward-fanned sharp diadem blades + fierce swept-up brow horns) with clean V-separation between every shard.
- **90° Side Profile:** Chiseled occipital cleavage planes completely eliminated the spherical back-of-head artifact; the profile now reads from crown peak to angular jaw as sculpted monolithic volcanic glass with a bold overhanging supraorbital visor and authentic forward-thrust prognathic silverback gorilla muzzle.
- **Facial Anatomy & Roar Expression:** Flared obsidian nostrils, deep brooding eye sockets, high sculpted cheekbones, and a wide ferocious Roar Peak maw revealing paired upper and lower obsidian canine silhouettes read cleanly across all 4 views.
- **Geometric Orbital Magma Rune-Channels:** 100% pitch-black cold chiseled channels at Rest (`drive = 0`, 0 emitting pixels); blazing molten-orange-to-volcanic-crimson runes strictly inside carved geometry on Roar Peak (`socket_cut_max_grad = 2.374 < 2.90`, `max_carved_travel = 0.393 m < 0.624 m` guaranteeing 100% carved-to-emission overlap `IoU = 1.0`).
- **Material Budget (60,000-sample Monte Carlo):** `90.03%` stratified jet-black volcanic obsidian (`88.75%` mirror-gloss conchoidal/flow-banded glass + `1.29%` dark quenched volcanic edge) + `9.97%` dark columnar volcanic basalt crevices, `0.0%` pale grey granite, `albedo_luma_mean = 0.00368` (`max = 0.00787`), `glass_roughness_mean = 0.0856`.
- **GPU Batch-Render Readiness:** All four scenes (`scenes/monolith_golem/main.loft`, `scenes/monolith_golem/composite.loft`, `scenes/continuum_obsidian_sheet/composite.loft`, `scenes/monolith_golem/epic_movie.loft`) pass `./target/lab/loft check` with 0 errors and `0 LOC` touched in `crates/`. Ready for final multi-bounce HDR GPU plate capture once `the_bazaar_sim` releases the exclusive `gpu` lock.
