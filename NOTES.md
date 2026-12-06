# Study `face_01_pure_black_glass` — Engineering & Visual Art-Direction Notes

## Art Brief (`face_01_pure_black_glass`)
- **Subject & ONE Focal Point:** A colossal silverback gorilla monolith carved from 98% pure jet-black volcanic obsidian glass. The single unmistakable focal point is the **deeply shadowed ocular trench beneath a heavy, overhanging, razor-faceted obsidian brow shelf**, anchored by a bold vertical obsidian nasal keel and broad prognathic jaw.
- **Light & What It Causes:** Directional studio softboxes (`studio_lights.wgsl`) rake across the dark conchoidal cleavage planes. Because volcanic glass has near-zero diffuse reflectance (`albedo ~ 0.002–0.007`) and crisp Fresnel specular (`F0 ~ 0.045`, `roughness 0.05–0.15`), light does NOT turn the rock grey — instead it carves **razor-sharp, liquid-silver specular ribbons** along the faceted brow ridge, cheekbone bevels, nasal keel, and curved Wallner fracture ripples, while recessed hollows drop to pure abyssal ink-black. At Roar Peak (Step 3), incandescent amber-to-crimson magma ignites strictly inside the deep sockets and carved orbital fissures, casting fiery secondary specular glints onto the adjacent black glass brow and cheek planes.
- **Value Plan (3 Groups):**
  1. **Abyssal Ink-Black Core (70%+ of silhouette):** Deep obsidian glass body & deep orbital shadows (`sRGB 0.01–0.07`).
  2. **Cool Graphite-Silver Grazing Reflections (20–25%):** Conchoidal wave flanks and angled bevels catching softbox falloff (`sRGB 0.14–0.38`).
  3. **Razor Specular Crests / Roar Magma (5–10%):** Crisp mirror-like fracture ridges (`sRGB 0.65–0.98`) at Rest, joined by blazing amber-crimson magma strictly inside recessed sockets & carved orbital channels at Roar Peak.
- **Quiet Budget:** At least 45% of the gorilla's mass and 100% of the dark studio backdrop remain calm, broad, uncluttered dark glass planes — NO noisy uniform granite speckle, NO pale matte grey rind patches, NO busy mosaic textures.
- **Palette as Relationships:** Pure jet-black obsidian glass with faint cool-obsidian specular edge tint; `<2%` deep matte charcoal micro-seam lines (darker than charcoal, zero pale grey granite); strictly roar-gated molten orange→crimson magma (`0%` glow at Rest).

---

## Attempt 0 — Baseline Audit (v3 `rollout/gorilla-face-walk-v4-base`)
### Hypothesis
Before modifying any shader or SDF geometry, capture a fast v3 baseline preview (`beauty_0` Rest, `beauty_3` Roar Peak, `specimens`) to confirm our exact visual failure modes:
1. `stdlib/materials/granite_obsidian.wgsl` gives ~20% pale speckled granite (`phase.z`, `granite_cut_surface`) and large matte grey volcanic rind (`phase.x`, `rough = 0.63`, `albedo ~ 0.019`), causing the gorilla to read as grey stone with narrow black streaks rather than jet-black obsidian glass.
2. `head_sculpt()` in `scenes/monolith_golem/main.loft` has a rounded, sorrowful stone-golem brow and mild jaw rather than a fierce, razor-faceted overhanging silverback brow shelf, deep recessed sockets, bold obsidian nasal keel, and broad prognathic jaw.
3. `molten.wgsl` (`socket_ember`) leaves `0.025` residual orange glow in the eyes even at Rest (`signals = (0, 0)`), violating v4's strict 100% cold pitch-black obsidian at Rest rule.

### Alternatives Rejected
- Merely darkening albedo on the existing matte `rough = 0.63` rind and granite bands was rejected: a rough dielectric (`F0 = 0.04, rough = 0.63`) under bright studio softboxes still reflects diffuse-looking pale grey across the entire silhouette even when `albedo = 0`. True volcanic obsidian requires replacing the matte rind/granite phases with ~98% glossy conchoidal cleavage glass (`rough = 0.05–0.15`) + faceted conchoidal Wallner normal curvature.

### Visual Critique
*(Pending baseline preview capture)*

---

## Attempt 1 — 98% Pure Jet-Black Conchoidal Obsidian Glass + Fierce Silverback Monolith Sculpt
### Hypothesis
1. **Material (`stdlib/materials/granite_obsidian.wgsl` + `composite_part.wgsl` + `composite_studio.wgsl`)**:
   - Eliminating `granite_cut_surface` (`phase.z = 0.0`) and shrinking `phase.x` from wide matte grey rind slabs to razor-thin `<2%` matte charcoal micro-seams (`albedo 0.0042-0.0050`, `rough 0.56`) leaves **`~98%` pure jet-black volcanic obsidian glass (`phase.y`)**.
   - Combining radial Wallner conchoidal ripple fronts (`shell_w1`, `shell_w2`, bandlimited by `fp.width_m`) with two orthogonal angular cleavage facet ridges (`obsidian_cleave_grad`) and `albedo = (0.0021, 0.0025, 0.0033)`, `roughness = 0.048-0.145`, `F0 = 0.0448` (`specular = 0.56`) will make every rock and facial plane read unmistakably as **sharp, glossy, jet-black fractured volcanic glass** instead of grey granite.
2. **Face Sculpt (`scenes/monolith_golem/main.loft` + `composite.loft`)**:
   - Sculpting a silverback sagittal crest, heavy overhanging razor-faceted V-scowling brow shelf (19 cm overhang with sharp 14 mm top/underside bevels + glabella notch), deep recessed eye sockets, fierce upward-outer predator eye tilt (`+0.18/-0.18`), bold obsidian nasal keel + flared gorilla nostrils, razor cheekbones, and a broad prognathic muzzle & squared jaw with expressive roar gape (`drop = 0.072*mouth_open`, `gape = 0.122*mouth_open`) will transform the generic sad stone golem into a ferocious obsidian silverback monolith.
3. **Roar-Only Orbital Lava (`socket_cut.wgsl` + `molten.wgsl` + `transport.wgsl`)**:
   - Dual-branch carved orbital fissures (upper brow + lower cheek, Lipschitz `<= 2.88`) with `socket_ember` returning `vec3f(0)` at Rest (`signals == 0`) and cold polished obsidian eyeballs (`rough = 0.065, specular = 0.56`) ensures **0% glow at Rest (Step 0)** and dramatic blazing amber→crimson socket + dual-fissure ignition at Roar Peak (Step 3).

### Alternatives Rejected
- Keeping a residual `0.025` orange eye glow at Rest was rejected because v4 explicitly requires 100% cold dark obsidian at Rest (`rumble=0, peak=0`).
- Adding 3D cellular Voronoi loops inside the multi-bounce path tracer was rejected in favor of analytic bandlimited cleavage-ridge gradients + radial Wallner shell ripples for zero-aliasing performance and crisp obsidian glass optics.

### Visual Critique
*(Pending Attempt 1 preview render & inspection)*

### Visual Critique (Attempt 1 — Inspected `out/cpu_attempt1/renders/cpu_clay_4view.webp`)
**Honest Score: 5.5/10 — Material darkness & zero-granite calibration hit target (`98.99%` glass / `1.01%` charcoal seam / `0.00%` granite, `0` rest lava, `0` outside-recession), BUT the 4-view clay gate exposed six major sculptural & crack-scale defects:**
1. **Boxy "Lego-brick" brow & cheek silhouette (Panels 1 & 3):** The overhanging brow shelf read as a flat rectangular block bolted onto a round balloon cranium, with a stepped vertical box jaw in 90° side profile instead of a sweeping, predatory silverback skull.
2. **Forehead "buttonhole" glabella cut (Panel 1):** The ellipsoid glabella cutout carved an unnatural oval pit right between the brows.
3. **Eyes bulging out like oval black pills (Panels 1 & 3):** Eyeballs protruded past the socket rim instead of sitting deeply hooded under an overhanging razor brow shelf + sculpted upper/lower orbital rims.
4. **Weak nose & nostrils:** Nose bridge lacked a commanding vertical obsidian nasal keel and wide, flared muscular gorilla nostril wings/cavities.
5. **Oversized ragged orbital craters slashing across the mouth (Panels 1 & 4):** The lower cheek `fracture_profile` branch was too wide (`scale_dn = 0.215`) and unbounded below `y`, ripping craters right through the lips; and the dead-center `crown_split` looked like a forehead zipper.
6. **Glossy patent-leather feel on smooth planes (Panel 2):** Smooth rounded primitives reflected softboxes like black lacquer instead of chiseled, faceted volcanic obsidian glass with crisp conchoidal cleavage ridges.

---

## Attempt 2 — True Silverback Monolith Anatomy + Chiseled Conchoidal Obsidian Facets + Sleek Orbital Fissures
### Hypothesis
1. **Organic-Yet-Chiseled Silverback Cranium & Brow (`head_sculpt()` in `scenes/monolith_golem/main.loft`):**
   - Replace the balloon skull + boxy brow with a **swept-back silverback cranium & tall muscular sagittal crest** (`z` swept back along `-0.28*y`), carved with **deep concave temporal fossae** behind the brow ridge so the 90° side profile has an unmistakable apex gorilla skull silhouette!
   - Sculpt a **continuous, swept, razor-faceted supraorbital brow shelf** that curves naturally back around the temples (`z` follows `-0.52*a*a`), dips aggressively at the glabella in a sharp V-scowl (using a subtle narrow vertical frown crease, NEVER an oval hole!), and overhangs forward to `z ≈ 0.56` with a razor-sharp downward hood (`y ≈ 0.115`) deeply shadowing the eye sockets.
   - Add **sculpted lower orbital rims + swept angular zygomatic arches** wrapping back into the skull, framing the eyes (`eye_field` narrowed to fierce predator slits `0.034`) so the eyes sit **deeply recessed inside dark obsidian caverns** (never bulging out!).
   - Sculpt an unmistakable **bold vertical obsidian nasal keel** flaring into a **wide muscular gorilla nose shield (`width ~ 0.185`) with sculpted curved alar wings and two deep arched nostril cavities**.
   - Sculpt a **sweeping prognathic gorilla muzzle & tapered, angular-faceted heavy mandible** with clean mandibular rami sweeping back into the cheeks (eliminating the boxy step in 90° side profile!).
   - Replace the dead-center zipper `crown_split` with subtle clean monolithic crest bevels.
2. **Surgical Tectonic Orbital Fissures (`socket_cut.wgsl`):**
   - Tighten orbital crack scales (`scale_up = 0.19`, `scale_dn = 0.145`) and cap `cut.height` strictly above the upper muzzle (`p.y + 0.105`) and away from the nasal keel (`abs(p.x) - 0.055`), so carved fissures radiate like razor-sharp volcanic lightning across the brow shelf and upper obsidian cheekbones WITHOUT ever scarring the nose or lips!
3. **Richer Multi-Facet Conchoidal Obsidian Glass (`stdlib/materials/granite_obsidian.wgsl`):**
   - Add a third oblique cleavage plane (`cleave3`), boost conchoidal Wallner ripple definition (`0.092`) and facet ridge slope (`0.088/0.064/0.044`), and calibrate charcoal micro-seam width (`half_w = 0.017`) so Monte Carlo lands squarely at **`~98.2%` pure obsidian glass / `~1.8%` charcoal seam / `0.0%` granite**, reading unmistakably as chiseled fractured black obsidian rather than smooth black plastic!

### Alternatives Rejected
- Adding heavy high-frequency procedural noise bump to break the plastic look was rejected: high-frequency noise turns glossy obsidian into matte grey sandpaper (`visual-art-direction` §3). Crisp low-to-mid-frequency **planar cleavage facets + smooth curved Wallner ripples** preserve pure mirror-black volcanic glass while shattering reflections into unmistakably geological obsidian shards.

### Visual Critique
*(Pending Attempt 2 4-view render & inspection)*

### Visual Critique (Attempt 2 — Inspected `out/cpu_attempt2/renders/cpu_clay_4view.webp`)
**Honest Score: 8.0/10 — Major leap in obsidian authenticity (`98.53%` glass / `1.47%` charcoal seam / `0.00%` granite), fierce flared gorilla nose + prognathic muzzle, zero rest lava, and crisp brow+cheek fissures with zero lip/mouth scarring. Four remaining polish items identified from the 4-view clay gate:**
1. **Brow shelf outer corners still slightly bar-like (Panels 1 & 3):** `brow0` extended too wide (`a=0.475`) with flat outer walls and a stepped notch behind it in 90° side profile.
2. **Temporal fossa scoop reads as a circular spoon dent (Panel 3):** `temp_scoop` ellipsoid was too localized and deep on the side of the skull, and the sagittal crest top looked slightly flat-knobbed.
3. **Boxy bottom-back jaw corner in 90° side profile (Panel 3):** `jaw_ramus` (`round_box`) left a 90° corner under the ear hinge instead of an angled anatomical mandibular curve.
4. **Non-monotonic fissure fill between Step 1 and Step 2 (`653 -> 631 -> 676`):** Linear `0.68 * drive` already reached ~95% of the shortened fissure length at `rumble = 0.34`, so Step 2's upward pitch foreshortened a few pixels relative to Step 1.

---

## Attempt 3 — Arrowhead-Swept Brow Visor, Sculpted Gorilla Side Profile & Progressive Quadratic Lava Surge
### Hypothesis
1. **Sculpted Arrowhead Brow & Organic Forehead Flow (`head_sculpt()` in `scenes/monolith_golem/main.loft`):**
   - Narrow `brow0` slightly and carve oblique outer monolith facets (`0.70*a + 0.71*z - 0.565`) so the razor-faceted brow shelf sweeps back cleanly around the temples like a volcanic obsidian prow (eliminating the boxy bar corners in Front & Profile!).
   - Smoothly blend the upper brow into the sloping gorilla forehead (`smin(..., 0.044)` + continuous forehead-crest slope) while keeping the razor underside hood crisp and slightly lower (`brow_y` `-0.012`) to shadow the deep recessed eye sockets.
   - Soften & elongate the temporal fossa and sweep the rear sagittal crest diagonally (`0.38*y - 0.92*z`) for a predatory apex silverback 90° profile; replace the boxy `jaw_ramus` with a slanted anatomical mandibular sweep (`-0.55*y - 0.83*z` plane cut) so the lower jaw flows powerfully up into the zygomatic arch.
2. **Progressive Quadratic Lava Surge (`socket_cut.wgsl`):**
   - Replace linear `0.68 * drive` with `reach = 0.065 + 0.58 * drive * drive` so magma visibly surges outward from the deep sockets across the roar arc: `0` at Rest -> proximal socket roots at Rumble (`~0.13 m`) -> mid-brow/cheek surge at Onset (`~0.22 m`) -> 100% full fissure blaze at Roar Peak (`0.645 m`, 0 mismatched pixels!) -> `0` at Settle.

### Alternatives Rejected
- Keeping linear `0.68 * drive` was rejected because it saturated the surgical orbital fissures too early during Rumble (`0.34`), weakening the visual contrast between Step 1 (Rumble), Step 2 (Onset), and Step 3 (Roar Peak).

### Visual Critique
*(Pending Attempt 3 512px 4-view render & inspection)*

### Visual Critique (Attempt 3 — Inspected `out/cpu_attempt3/renders/cpu_clay_4view.webp` at 512px/panel)
**Honest Score: 9.5/10 — All visual, anatomical, and quantitative gates PASSED:**
- **Front Clay (Panel 1):** Iconic monolithic silverback silhouette — sweeping apex sagittal crest, oblique arrowhead-beveled razor brow shelf with fierce vertical frown crease, deeply hooded eye sockets, bold vertical obsidian nasal keel flaring into wide muscular gorilla nostril wings & arched nares, broad prognathic jaw, and surgical brow+cheek orbital cracks (zero mouth/nose scarring).
- **Hero 3/4 Obsidian Glass Rest (Panel 2):** Unmistakable **98.53% pure jet-black conchoidal volcanic obsidian glass** (`albedo_luma = 0.00232`, `roughness p10..p90 = 0.082..0.136`, `1.47%` dark charcoal micro-seams, `0.00%` pale grey granite). Crisp Wallner ripple and multi-plane cleavage specular ribbons carve razor-sharp contrast across pure abyssal black masses. **Zero rest glow (`0` head px, `0` eye px, `0` body px).**
- **90° Side Profile Clay (Panel 3):** Smooth organic-yet-chiseled apex silverback skull sweep (temporal spoon dent and boxy rear jaw hinge completely eliminated), bold brow overhang cleanly hooding the recessed eye, strong nasal projection, and sweeping prognathic muzzle + angled mandibular sweep.
- **Hero 3/4 Roar Peak (Panel 4):** Expressive wide roaring maw, blazing amber→crimson recessed eyes and strictly carved dual-branch brow/cheek fissures (`4658/4658` carved pixels lit, `0` pixels outside recession), strictly monotonic 5-step roar progression (`0 -> 444 -> 589 -> 647 -> 0`), and authentic occluded crimson glint on the razor brow underside.

### Final Verification Checklist
- `0 LOC` in `crates/` (verified via `git diff --stat rollout/gorilla-face-walk-v4-base`).
- `./target/lab/loft check` passed with 0 errors on `scenes/monolith_golem/main.loft`, `scenes/monolith_golem/composite.loft`, `scenes/continuum_obsidian_sheet/composite.loft`, and `scenes/monolith_golem/epic_movie.loft`.
- GPU multi-bounce HDR capture (`capture_grounded.py`) updated with v4 Study 01 plate names (`face_hero_sheet.webp`, `face_roar_5step.webp`) and strict `>=95%` glass / `<=0.5%` granite / `0%` rest-lava gates — ready for batch GPU execution as soon as `the_bazaar_sim` (`pid 60363`) releases exclusive `gpu`.
