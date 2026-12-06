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
