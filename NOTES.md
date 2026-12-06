# Study Notes: `face_02_flared_nostril_king` (Obsidian Gorilla v4)

- **Worker:** `neon-face-2` (`gemini-4-neon-high`)
- **Branch:** `swarm/neon-face-v4-face_02_flared_nostril_king`
- **Base:** `rollout/gorilla-face-walk-v4-base`
- **Target:** 92% deep jet-black volcanic obsidian + 8% chipped charcoal-black basalt bevel/rim edges (ZERO pale grey granite!), sculpted as the **Flared-Nostril Silverback King** (prominent sculpted flared nostrils matching our GOLD 3D FDTD nostril grunts, massive squared prognathic jaw, high sagittal crest, fierce shadowed eyes, 0 rest lava leak, blazing orange->crimson carved orbital fissures at Roar Peak).

---

## Visual Art Brief

- **Subject & Focal Point:** The monumental sculpted face of a colossal volcanic-glass silverback gorilla king. The single focal zone is the central facial triangle: **overhanging fierce brow shelf -> deep shadowed eyes -> broad obsidian muzzle with prominent flared nostrils -> massive squared prognathic jaw**.
- **Light:** Four calibrated studio softboxes (overhead broad card, warm left-front key, cool right-back rim strip, right-front specular strip). On jet-black volcanic obsidian (`albedo 0.002-0.008`), **light does not wash the surface flat — it writes sculptural form strictly through crisp, curved conchoidal specular ribbons and grazing Fresnel rims.** During Roar Peak, secondary incandescent orange->crimson magma radiance inside the eyes and carved orbital fissures paints real bounced warm light onto adjacent glossy obsidian cheeks and brow undersides.
- **Value Plan (3 Groups):**
  1. **Deep Abyssal Obsidian Black (Dark, ~65% of body/face):** Jet-black glass faces in shadow and ambient fill (`sRGB ~5-22`), anchored by deep shadowed eye sockets and carved nostril cavities.
  2. **Charcoal-Graphite Specular Gradients & Chipped Basalt Rims (Mid, ~28%):** Grazing Fresnel reflections of the studio fill, subtle flow-banded volcanic glass sheen, and 8% matte-charcoal knapped bevel edges (`albedo ~0.010`, never pale grey!).
  3. **Razor Conchoidal Specular Highlights & Roar Magma Accents (Light, ~7%):** Crisp liquid-dark specular ribbons curving across the high sagittal crest, brow ridge, flared alar nostril wings, cheekbones, and squared chin; plus blazing orange->crimson orbital fissures strictly during roar states.
- **Quiet Budget (~45%):** Broad sweeping conchoidal obsidian planes on the forehead, cranium flanks, deltoids, and chest stay clean and liquid-dark without noisy grain; chipped charcoal basalt concentrates deliberately along fracture lips and angular edge spalls (~8% total area).
- **Palette Relationships:** Deep obsidian black with ultra-subtle cool blue-smoke depth; dark charred charcoal-black basalt edges; neutral-cool slate dais/backdrop for silhouette separation; incandescent orange->crimson Planck magma reserved exclusively for roar ignition.

---

## Attempt 1 — Pre-Flight Plan & Hypothesis

### Root Cause Diagnosis of v3 ("Grey Granite with Obsidian Streaks")
Inspecting `stdlib/materials/granite_obsidian.wgsl` revealed why v3 read as pale grey granite:
1. `phase.z` (`mineral`) carved a wide fault fill (`half_width = 0.17 ± 0.055`) calling `granite_cut_surface()` with high linear albedo (`~0.08-0.15`, bright mid-grey in sRGB) and mica flakes.
2. `phase.x` (`rind`) covered huge uncut faces with matte grey rind (`albedo 0.017-0.020`, `roughness 0.63`), washing out specular contrast under 12.8-intensity softboxes.
3. `head_sculpt()` in `scenes/monolith_golem/main.loft` had a rounded skull with no sagittal crest, "sorrowfully falling outer corners" on the brow & eyes (inverted tilt sign), a plain rectangular nose block with zero flared nostrils, and a rounded chin instead of a massive squared prognathic jaw.
4. `socket_ember()` in `molten.wgsl` kept a `0.025` rest emission floor instead of 100% cold pitch-black obsidian at Rest.

### Hypothesis
1. **Material (`stdlib/materials/granite_obsidian.wgsl` + `scenes/monolith_golem/composite_part.wgsl`):**
   - Eliminate `phase.z` granite completely (`phase.z = 0.0`).
   - Re-architect `obsidian_phases` so **~92% (`phase.y`)** is pure jet-black volcanic obsidian glass (`albedo 0.0020-0.0055`, `roughness 0.048-0.135`, volcanic glass `F0 = 0.0464`) with multi-scale asymmetric **conchoidal Wallner ripple shells + faceted cleavage steps + hackle edge striations**, and **~8% (`phase.x`)** is dark chipped charcoal-black volcanic basalt (`albedo 0.009-0.013`, `roughness 0.56-0.68`, `F0 = 0.0288`) concentrated strictly along carved fracture rim collars and broken knapped edge spalls.
2. **Face Sculpt (`scenes/monolith_golem/main.loft` + `scenes/monolith_golem/composite.loft`):**
   - Sculpt a monumental **Flared-Nostril Silverback King** in `head_sculpt()` using C² smooth symmetry (`a = length([x, 0.015])`):
     - High domed **sagittal skull crest** (`y` rising to `+0.61`) flanked by concave temporal hollows.
     - Fierce, commanding **overhanging royal brow shelf** with lowered glabella frown and strong outer supraorbital bosses, plus a crisp **supranasal furrow**.
     - Flip eye tilt (`+0.11` left / `-0.11` right) so eyes read fierce and hooded inside deep sockets rather than sad/droopy.
     - Broad forward-thrust obsidian **muzzle** with **prominent sculpted flared alar nostril wings** (`a ≈ 0.142`) and **deeply carved upward-flared nostril cavities** (`a ≈ 0.096`, expanding slightly with `gape`) separated by a crisp obsidian septum above a heavy upper-lip shelf.
     - Wide angular zygomatic cheekbones + **massive squared prognathic silverback jaw** + heavy chin block that drops cleanly into a wide dark roar maw at Peak Roar.
3. **Roar-Only Orbital Magma (`scenes/monolith_golem/molten.wgsl` + `scenes/monolith_golem/socket_cut.wgsl` + `scenes/monolith_golem/transport.wgsl`):**
   - Return exact `vec3f(0)` emission on eyes & orbital fissures at Rest (`rumble=0, peak=0`) while allowing cold glossy jet-black obsidian specular catchlight on the eyes when unlit.
   - Ignite intense incandescent orange->crimson strictly inside eyes and carved orbital fissures across Rumble -> Roar Onset -> Roar Peak (`0` body seam leak!).

### Alternatives Rejected
- *Using Continuum's `obsidian_part.wgsl` (preset 6) instead of `composite_part.wgsl` (preset 9):* Rejected because preset 9 (`composite.loft`) directly integrates `socket_cut.wgsl` carved orbital fissures, `socket_lava`, `obsidian_phases` facies auditing, and the matched Film Studio specimens (`scenes/continuum_obsidian_sheet/composite.loft`).
- *Adding high-frequency uniform rock noise over the whole face:* Rejected per `visual-art-direction` and `sdf-character-craft` — uniform noise kills the liquid conchoidal obsidian glass read and turns faces muddy/grey. Keeping 92% clean sweeping conchoidal glass + 8% edge-concentrated chipped charcoal basalt preserves quiet budget and sharp specular form readability.
- *Sculpting nostrils via `VolSculptOps` brush strokes instead of analytical SDF in `head_sculpt()`:* Rejected because analytical C² SDF primitives in `head_sculpt()` stay parametrically coupled to `gape` (dynamic nostril flare during roar!) and preserve exact Lipschitz bounds inside the 128³ `VolField`.
