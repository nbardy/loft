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
