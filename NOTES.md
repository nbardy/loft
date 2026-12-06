# Face 04: Molten Slag Titan (`face_04_molten_slag_titan`) — Design & Critique Log

**Study:** `obsidian_gorilla_volcano_v4` — Wave 1, Face Archetype 04  
**Material Target:** 82% Quenched Jet-Black Obsidian Glass + 18% Dark Charred Ropy Pahoehoe Volcanic Crust (`albedo < 0.025`, NEVER light grey granite!)  
**Anatomy Target:** Ancient, stoic, colossal silverback elder — heavy weathered brow furrows, wide brutal cheekbones, deep-set solemn eyes, massive battle-chipped chin, roar-only glowing magma cracks emerging strictly from the orbital sockets.

---

## Art Brief (Before Any Shader / Geometry Edits)

- **Subject & Focal Point:** An ancient obsidian silverback titan whose weathered, split-brow volcanic glass visage anchors the frame. The ONE focal point is the deep-set orbital brow-cheek-muzzle triangle: razor-black conchoidal glass cleavage framing dark solemn eye sockets at Rest, igniting into carved ember-orange-to-crimson magma fissures at Roar Peak.
- **Light:** High-contrast studio key and overhead softboxes (`studio_lights.wgsl`) that carve crisp, liquid-black specular ribbons across curved conchoidal obsidian planes, while leaving deep near-black troughs in crevices and recessed sockets. At Roar Peak, internal Planck-curve socket and fissure emission casts real bounced warm fire across the surrounding glossy black glass cheeks and brow overhang.
- **Value Plan (3 Groups):**
  1. **Deep Jet-Black Troughs (Dark, ~60%):** Quenched obsidian glass body (`albedo 0.002–0.006`) + charred pahoehoe crust troughs (`albedo 0.006–0.015`) + deep eye sockets / brow shadows.
  2. **Dark Graphite Specular Glints & Ropy Pahoehoe Crests (Mid, ~30%):** Grazing Fresnel wrap and stepped hackle bands across curved obsidian facets (`roughness 0.055–0.15`), plus ropy dark charcoal basalt ridges (`roughness 0.34–0.46`, `albedo < 0.022`, never chalky grey).
  3. **Razor Specular Highlights & Roar-Only Magma Core (Light, ~10%):** Crisp specular edge catchlights along the brow overhang, flared elder cheekbones, nasal keel, and chipped chin; at Roar Peak, incandescent orange-crimson magma strictly inside the carved orbital fissures.
- **Quiet Budget (~45%):** Broad, unbroken curved obsidian glass cheeks, brow slabs, cranium crown, and shoulder planes carry low-frequency conchoidal wavelets rather than noisy speckle, letting the ropy pahoehoe crust gather naturally along weathered seams and flank edges (~18% area).
- **Palette Relationships:** Cool jet-black volcanic glass with subtle blue-obsidian specular sheen vs. warm-charcoal matte-satin pahoehoe slag ridges (`albedo < 0.022`) vs. dark studio slate backdrop; warm amber-to-crimson Planck fire appears ONLY during rumble/roar inside the eye sockets and carved orbital fissures.

---

## Attempt 0: Baseline Inspection (`rollout/gorilla-face-walk-v4-base`)

**Hypothesis:**  
Inspecting `stdlib/materials/granite_obsidian.wgsl` explains why Grounded v3 read as "grey granite with black streaks":
1. `obsidian_phases()` exposes black glass (`phase.y`) only in a narrow band around `c + 0.11 + 0.13*fold`, leaving huge matte `rind` (`phase.x`, `rough = 0.63`, `albedo ~ 0.019`) and a wide pale `granite` fault band (`phase.z`, `granite_cut_surface` with light grey speckles and `rough` up to ~0.7+).
2. Under bright studio softboxes (`intensity 10–13`), a `roughness = 0.63` dielectric surface scatters broad diffuse-looking white specular across the entire silhouette, washing it out to pale matte grey even when albedo is `0.02`.
3. `head_sculpt()` currently has a generic smooth block brow, moderate cheekbones, and a rounded smooth chin—lacking ancient silverback elder brow furrows, wide brutal zygomatic cheekbones, deep-set solemn brow shadow, and battle-chipped chin character.

## Attempt 1: 82% Quenched Obsidian + 18% Charred Ropy Pahoehoe & Elder Silverback Sculpt

**Hypothesis:**
1. **Material (`stdlib/materials/granite_obsidian.wgsl`):**
   - Eliminate pale granite (`phase.z = 0.0`) completely so `volcanic_fraction = 1.0`.
   - Partition surface area into **~82% quenched jet-black obsidian glass** (`phase.y`, `albedo 0.0022–0.0048`, `roughness 0.05–0.13`, concentric Wallner conchoidal fracture ribs + band-limited hackle micro-facets) and **~18% dark charred ropy pahoehoe volcanic crust** (`phase.x`, parabolic festooned ropy folds with pinched ink-black valleys, `albedo 0.005–0.017 < 0.025`, satin-vitreous charred slag `roughness 0.27–0.44` so bright studio softboxes NEVER wash it out to pale chalky grey!).
   - Carved fracture beds (`depth > 0.001 * scale`) always expose 100% freshly cleaved obsidian glass; a subtle stepped quench-lip normal perturbation seats the pahoehoe crust physically into the glass margin.
2. **Anatomy (`scenes/monolith_golem/main.loft` `head_sculpt`):**
   - Sculpt an unmistakable ancient silverback elder titan:
     - Towering sagittal cranium crest + hollowed temples so the brow and cheekbones command the silhouette.
     - Heavy overhanging supraorbital brow shelf with two weathered horizontal/arched elder furrows + deep central glabellar cleft casting solemn shadow over the deep-set eyes.
     - Wide brutal chiseled zygomatic cheekbones with carved sub-malar/buccal hollows underneath.
     - Broad silverback nasal keel with sculpted nostril wings and recessed dark nostril apertures.
     - Massive squared prognathic elder jaw with an asymmetric **battle-chipped chin spall** on the lower-right mandible and weathered scar notch on the left jaw rim.
3. **Roar-Only Orbital Magma (`scenes/monolith_golem/socket_cut.wgsl`, `molten.wgsl`):**
   - Lower rest `socket_ember` baseline from `0.025` to `0.003` so Rest (0) reads 100% pitch-dark obsidian coal inside the shadowed sockets (while preserving `eye_source_px > 0` support audit) and explodes to incandescent amber→crimson at Roar Peak (3).
   - Slightly broaden orbital fissure reach (`scale = 0.275`, bold angled propagation across brow furrows and brutal cheekbones) while maintaining exact `FRACTURE_LIP = 2.90` and 1:1 carved-depth-to-emission registration (`IoU = 1.0`, `0` body seam leak).

**Alternatives Rejected:**
- *Keeping a 5–10% darkened granite mineral phase (`phase.z > 0`):* Rejected because even darkened `granite_cut_surface` introduces high-frequency feldspar salt-and-pepper grain and `0.69` roughness that reads as matte speckled grey stone instead of volcanic glass + pahoehoe slag.
- *High-roughness matte ash (`roughness 0.65–0.85`) on the 18% pahoehoe crust:* Rejected because under `studio_lights.wgsl` (`intensity 10–13`), high roughness spreads broad white dielectric reflection across the whole crust, recreating the rejected v3 grey-granite look. Satin-vitreous charred slag (`roughness 0.27–0.44`) with deep pinched ropy troughs stays unmistakably charcoal-black.
- *Uniform noisy displacement across the whole skull:* Rejected per quiet-budget art direction; keeping broad conchoidal glass cheeks/brow planes quiet lets the elder furrows, brutal cheekbones, battle-chipped chin, and ropy pahoehoe bands read immediately at both full-body and 2.5x close-up scales.

**Visual Critique of Attempt 1 (CPU 4-View Clay Gate + Phase Monte Carlo while GPU queue was blocked by `pid 60363`):**
- Rendering an exact 4-view CPU clay sheet (`Front | Hero 3/4 | Side Profile | Roar Peak 3/4`) immediately caught FIVE major geometry flaws in Attempt 1 (~4.5/10):
  1. `temp_hollow` and `buccal` ellipsoid subtractions carved ugly circular ice-cream-scoop craters out of the side profile and mid-cheek.
  2. `right_chip` (`round_box`) looked like a rectangular Lego cutout stamped onto the chin, and `left_scar` (`capsule`) looked like a tiny wormhole.
  3. `furrow_hi` and `furrow_lo` read as harsh dark black grill-vent slits across a visor rather than organic elder brow folds.
  4. The cranium read too round/bowling-ball behind the brow, and the right eye front sat at `-4.1 mm` inside the brow margin.
  5. 60k-sample Monte Carlo on `obsidian_phases()` showed Attempt 1's `half_w = 0.165` + `far_crust = 0.105` yielded `~24.5%` crust / `~75.5%` glass (too much crust vs. our `82% / 18%` target).

---

## Attempt 2: CPU-Verified Clay Sculpt v3 + Calibrated 82%/18% Obsidian-Pahoehoe Ratio

**Hypothesis:**
1. **Elder Silverback Sculpt (`scenes/monolith_golem/main.loft`):**
   - Replace circular scoop holes with clean swept cranial facet planes (`smax`), a towering peaked silverback sagittal crest, and a strong outer orbital pillar bridging the heavy brow to wide brutal zygomatic cheekbones.
   - Replace harsh black brow slots with organic sculpted weathered brow furrows (`furrow_wave` smooth sinusoidal relief across the beveled brow shelf + deep central glabellar cleft + twin subtle medial frown creases).
   - Replace the boxy chin cutout with sweeping double-cleaved oblique volcanic spall planes (`chip_plane1`, `chip_plane2`) shearing the lower-right mandible corner like real struck obsidian glass.
   - Add an explicit inner eye-clearance pocket (`eye_clear`) guaranteeing unobstructed deep-set solemn eyes across all views (`Front: 417 px`, `Hero 3/4: 371 px`, `Roar Peak 3/4: 371 px` on 192px clay sheet).
2. **Material Calibration (`stdlib/materials/granite_obsidian.wgsl`):**
   - Narrow `half_w` to `0.125 + 0.045 * sin(...)` (centered at `c - 0.55`) and `far_crust` to `0.080` (at `c + 0.90`), bringing Monte Carlo surface area to **82.1% quenched jet-black obsidian glass / 17.9% dark charred ropy pahoehoe crust** (`0.0%` pale granite).

**Alternatives Rejected:**
- *Waiting idly on the blocked GPU queue without auditing geometry:* Rejected; the 13-second CPU 4-view clay gate caught 5 huge anatomical flaws and raised clay sculpt quality from ~4.5/10 to ~9/10 before spending a single GPU burst.

**Visual Critique of Attempt 2 (`renders/cpu_clay_4view.webp` + 100k Monte Carlo Calibration):**
- Inspected `renders/cpu_clay_4view.webp` (`Front (Rest) | Hero 3/4 (Rest) | 90° Side Profile | Roar Peak 3/4`):
  - **Sculpt silhouette & anatomy (~9/10):** The towering silverback sagittal crest, heavy overhanging elder brow shelf with organic weathered furrows and central glabellar cleft, wide brutal chiseled zygomatic cheekbones, flared gorilla nostrils, and sweeping oblique double-cleaved battle-chipped chin read cohesively across all 4 angles. Zero circular holes, zero boxy cutouts, zero midline pinch.
  - **Carved orbital fissures & Roar-only glow:** Both eyes remain deeply shadowed yet cleanly visible (`Front: 1405 px`, `Hero 3/4: 1231 px`, `Roar Peak 3/4: 1232 px`). At Rest, carved orbital cracks sit 100% cold dark (`0` lit head pixels, `0` lit body pixels; rest `socket_ember` scale lowered to `0.003`). At Roar Peak, carved fissures ignite amber→crimson strictly inside the carved recession (`1348 / 1348 px`, `IoU = 1.0`, `0 px` outside recession) while the jaw drops wide into a roaring maw.
  - **100,000-sample Material Calibration (`stdlib/materials/granite_obsidian.wgsl`):**
    - `obsidian_glass_fraction = 0.8181` (81.8% vs 82.0% target) — albedo luma `0.0023–0.0042` (mean `0.0032`), glossy conchoidal roughness `0.048–0.108` (mean `0.075`).
    - `pahoehoe_crust_fraction = 0.1819` (18.2% vs 18.0% target) — albedo luma `0.0035–0.0153` (mean `0.0114`, strictly `< 0.025`, ZERO light grey!), satin-vitreous charred ropy slag roughness `0.25–0.47` (mean `0.313`).
    - `granite_fraction = 0.0000`, `volcanic_fraction = 1.0000`.
  - **Verification:** `./target/lab/loft check` PASS across `main.loft`, `composite.loft`, `continuum_obsidian_sheet/composite.loft`, and `epic_movie.loft`; `VolField` wall clearance `+0.0669 m` at full Roar Peak; `0 LOC` in `crates/`.
  - **GPU Status:** Multi-bounce HDR GPU capture (`capture_grounded.py ... all --size 820 --spp 16`) is wired and ready to run in one single warm burst as soon as `pid 60363` releases the exclusive GPU lock.
