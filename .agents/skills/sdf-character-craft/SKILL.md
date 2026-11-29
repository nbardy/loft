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
- **HARD CLAY GATE:** Before writing ANY material noise, hair ribbons, or physics, render **Silhouette + Clay Matcap** from front, 3/4, and profile. If the bare untextured Clay sculpt looks blobby, pinched, or uncanny, **STOP and fix the geometry first.** Shaders never rescue bad forms.

---

## 4. Volumetric Hair Masses (Not 1-Bit Spaghetti Ribbons)

Avoid spraying thousands of opaque, jagged 1-bit flat paper ribbons at a skull unless you have MSAA/alpha-to-coverage + deep opacity shadows. Instead, use IQ's volumetric lock hierarchy:
- **Big → Medium → Small:** Build cohesive, bold 3D lock volumes from **3–6 strategic quadratic curves** multiplied via **bounded domain repetition** (e.g., `3 × 2 = 24` locks for the price of 3–4 curve evaluations).
- **True 3D Strand Volume:** Distort the domain with a vertical cosine wave, then in each curve's local frame spin **2–3 circles along the curve parameter `t`** (forming 3D twisted/braided hair tubes) and add subtle radius noise to evoke individual hairs.
- **Accent & Color Variation:** Hash the curve/tube index (`sin(id * k)`) to vary melanin tint or dye accent strands organically.
- *Hybrid XPBD option:* When simulating hair/fur on GPU, drive **thickened volumetric lock tubes** (or tapered root-embedded strands with `min_aa_w` scaled by `root_taper`) from simulated guides, and keep wave frequencies safely below Nyquist (`< 6–9 rad` over `10–16` segments).

---

## 5. Plush 3D Cloth & Art-Directed Interior Occlusion

Never stamp loud, high-contrast tiling bump across a 0-mm single-sided sheet — it reads as metallic carbon-fiber or chainmail instead of soft cloth.
- **Real 3D Thickness:** Shell hoods, collars, hems, and cuffs via `abs(d) - thickness` (or solidified 3D hems) so rims catch light and cast soft shadow onto skin.
- **Macro Folds First, Micro Knit Barely-There:** Distort domain with low-frequency `sin`/`cos` in XYZ (or smooth XPBD gravity folds) for macro drape; keep micro knit/weave ultra-subtle so it only whispers at grazing light and close-up.
- **Matte Diffuse + Broad Grazing Fuzz Sheen:** Soft cloth gets a wide, gentle Fresnel peach-fuzz brighten (`pow(1 - N·V, 3..4)`) at silhouette edges — NOT sharp specular highlights.
- **Hand-Paint Deep Interior Occlusion:** Even with physical AO/shadows, hood interiors and face-framing rims rarely look dark enough. Layer **art-directed occlusion** explicitly (darken where surface normal points inward toward hood center × `smoothstep` depth in `z`, and paint soft ambient darkening onto the forehead/cheeks right where the hood frames the face).

---

## 6. Feature-Driven Skin, Eyes, & Living Color (Never Uniform Noise)

- **Subsurface Terminator Red:** Inject warm red/orange right when `dot(N, L)` dips slightly negative (`exp` / `smoothstep` around `N·L ∈ [-0.35, 0.15]`) so shadows look fleshy, never charcoal grey.
- **Grazing Fleshy Brighten:** Gently lift skin luminance where `N` turns away from the camera (`1 - N·V`).
- **Feature-Distance Coloring:** Compute color masks from **actual SDF distance to anatomical features** (nose, cheeks, lips, eyes) — warm blush on cheeks/nose tip, **warm red translucency inside nose/nostril shadows**, makeup/eyeliner from exact lip & eye SDFs, sparse tiled Gaussian freckles.
- **Expressive Eyes:** White sclera darkened softly around the outer boundary (seats the eyeball into the socket!) + iris with **radially stretched polar noise** + crisp `smoothstep` catchlight dot + **brightened iris arc diagonally opposite the catchlight** (corneal lens refraction!).

---

## 7. Complete Lighting, Atmosphere, & Finishing Stack

Never ship a hero character floating on an empty grey pancake under one cold directional light:
1. **Warm Sun Key + Smooth Penumbra Shadows** (start contact shadows at `~0.004 m`, not `2.5 cm`!).
2. **Cool Sky Dome Fill (`N.y`) + Normalized Multi-Scale AO:** Always normalize AO by total weight sum (`1.0 - k * occ / w_sum`) with micro facial taps (`0.005..0.15 m`) — NEVER clamp mild crevices to `0.0` black soot! Tint skin AO slightly warm.
3. **Directional Environment Bounce Light:** Inject warm/colored bounce on the shadow side from a named world surface (e.g., red bridge/ground/lantern bounce along `-X` or `-Y`).
4. **Evocative Defocused Background:** Even simple procedural ground/pillars/trees look painterly when pushed into depth-of-field defocus + atmospheric perspective.
5. **Color Grade + Parabolic Vignette:** Subtle warm-key / cool-shadow color grade and gentle parabolic border darkening (`pow(16 * uv.x * uv.y * (1 - uv.x) * (1 - uv.y), p)`).

---

## 8. Coordinated Animation & Ruthless Verification Gates

- **Linked Facial Muscles:** Drive secondary muscles from the same curve (e.g., blinking simultaneously rotates eyelids, lowers brow, lifts cheek/nose slightly, thickens eye bag; use `max` of two coprime periods + small constant cosine so motion never freezes; use `cos^3` for snappy organic head motion and `smoothstep` attack + `exp` decay for glances).
- **Mandatory Filmstrip Gate:** NEVER ship or claim success on an animated clip without extracting a **4×2 contact-sheet filmstrip** and visually inspecting EVERY frame for clipping (eyes through hood, limbs through rock, hair explosions).
- **Absolute Visual Bar (No Delta Inflation):** Grade every render 1–10 against real Pixar/FromSoftware/IQ reference — never call a 4/10 "AAA" just because it improved over a broken v1.

For exact Loft-ready math recipes for every section above, read [references/iq_patterns.md](references/iq_patterns.md).
