# Ravine 8.5+ Visual Art-Direction Brief (Wave 1 — Neon-1)

**Mission:** Close the 2.0-point visual gap between `ravine_loft` Epoch 4C (**6.5 / 10**) and the WebGPU Ravine baseline (**8.5 / 10**), targeting **≥ 8.5 overall** (`cam0 ≥ 8.6`, `cam1 ≥ 8.3`, `cam2 ≥ 8.5`) across all three camera views while preserving zero `crates/` LOC and clean, physically grounded transport.

**Primary Visual References Analyzed:**
- Hero establishing shot: [approach.webp](file:///Users/nicholasbardy/git/loft/docs/ravine/figures/approach.webp)
- Canopy backlight & sky-gap grammar: [rise.webp](file:///Users/nicholasbardy/git/loft/docs/ravine/figures/rise.webp), [swim.webp](file:///Users/nicholasbardy/git/loft/docs/ravine/figures/swim.webp)
- Underwater bank, rock/flora anchoring & water optics: [bank.webp](file:///Users/nicholasbardy/git/loft/docs/ravine/figures/bank.webp), [pool.webp](file:///Users/nicholasbardy/git/loft/docs/ravine/figures/pool.webp)
- Current Epoch 4C baseline & crops: [RAVINE_SIDE_BY_SIDE.webp](file:///Users/nicholasbardy/git/loft/out/astra_4h_ravine_ns/final_plates/RAVINE_SIDE_BY_SIDE.webp)
- Epoch 4C audit & scorecard: [opus_final_audit.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_astra_4h_ravine_ns_campaign/final_audit/opus_final_audit.md), [GOAL_SCORECARD.md](file:///Users/nicholasbardy/git/loft/out/astra_4h_ravine_ns/final_plates/GOAL_SCORECARD.md)
- Proven Loft gorge transport & geometry findings: [loft-fern-bank.md](file:///Users/nicholasbardy/git/loft/docs/ravine/loft-fern-bank.md), [light.md](file:///Users/nicholasbardy/git/loft/docs/ravine/light.md), [fern_bank read plate](file:///Users/nicholasbardy/git/loft/out/studies/fern-bank-20261229/read/bank.webp)

---

## 1. Executive Visual Diagnosis: Why Epoch 4C Stalled at 6.5

Epoch 4C fixed mist color (cool grey haze instead of dusty brown), waterfall strands, and the `cam2` boulder silhouette, yet regressed in luminance (`0.237 → 0.215`) and color temperature (`Warm 32.3% → 20.6%`, `Emerald 7.5% → 13.4%`).

**Core Art-Direction Verdict:** Stop trying to tune color curves in post. The missing 2.0+ points come from **four structural visual deficits** visible across `RAVINE_SIDE_BY_SIDE.webp`:

1. **No Glowing Canopy Gap & No Backlit Leaf Translucency:** In `approach.webp`, `rise.webp`, and `swim.webp`, the top-center sky slot is the luminous heart of the frame—pouring pale misty daylight over the gorge and lighting bordering foliage from behind into glowing **chartreuse-gold translucent silhouettes**. In `ravine_loft`, the `18.05 m` rear wall and dense matte overhead cap seal off the sky; the mist floats as a disconnected grey wedge with no luminous sky opening above it.
2. **Cold Emerald / Teal Shift Instead of Olive-Gold Tropical Warmth:** Reference `approach.webp` is **33.3% warm, 2.5% emerald**. `ravine_loft` sits at **13.2–20.6% warm, 11.5–18.3% emerald**—driven by blue-biased shadow/moss tinting (`moss_tint` low-end `vec3(0.40, 0.72, 1.62)`), flat teal broadleaf cutouts, dim grey-beige sand lacking warm bounce `(1.14, 0.94, 0.66)`, and a cold uniform pool missing warm ochre shallows.
3. **Smooth SDF/Texture Rock & Moss (Especially `cam1` at 5.9/10):** At close and mid range, rocks read as blurred clay pillows with smeared moss blotches, an unnatural hard crease in `cam1`, circular "leopard-spot" dapple shadows, and a pale waterline sliver instead of stratified karst rock, **3D protruding moss cushions breaking grazing silhouettes**, wet capillary dark rock bands, and crisp leaf-distance penumbrae.
4. **Crushed Overhang Shadows & Disconnected Waterfall Reflection (`cam2`):** `cam2` crushes **15.1%** of pixels to near-black (the entire right third and left boulder underside), while the waterfall reflection reads as a bright white pasted strip inside dark glass because the **reflected mist/humid-air leg** and plunge-pool foam cushion are missing.

---

## 2. Quantitative & Perceptual Target Contract (8.5+ Gate)

All values measured on sRGB 0–1 (and 0–255 display luminance `Y = 0.2126R + 0.7152G + 0.0722B`) at fixed exposure with zero highlight clipping (`White > 97% <= 0.2%`).

| Metric | Ref (`approach`) | Epoch 4C `cam0` | **Target `cam0`** | Epoch 4C `cam1` | **Target `cam1`** | Epoch 4C `cam2` | **Target `cam2`** |
|---|---:|---:|---:|---:|---:|---:|---:|
| **Mean Luma** | 0.267 | 0.215 | **0.250–0.280** | 0.209 | **0.240–0.275** | 0.181 | **0.225–0.260** |
| **Dynamic Range (`p95−p05`)** | 0.600 | 0.519 | **0.575–0.630** | 0.488 | **0.540–0.600** | 0.489 | **0.550–0.610** |
| **Near-Black (`<3%`)** | 4.8% | 4.5% | **3.0–5.5%** | 5.5% | **2.5–5.0%** | 15.1% | **3.5–6.0%** |
| **Warm Pixels (%)** | 33.3% | 20.6% | **29.0–36.0%** | 19.6% | **26.0–33.0%** | 13.2% | **23.0–30.0%** |
| **Emerald Pixels (%)** | 2.5% | 13.4% | **2.5–5.5%** | 18.3% | **3.0–6.5%** | 11.5% | **3.5–7.0%** |
| **Mean Saturation** | 0.599 | 0.580 | **0.56–0.62** | 0.467 | **0.50–0.58** | 0.473 | **0.50–0.58** |
| **Entropy (bits)** | 4.45 | 3.88 | **≥ 4.35** | 3.60 | **≥ 4.20** | 3.30 | **≥ 4.10** |
| **Sharpness (ref scale)** | 0.154 | 0.118 | **≥ 0.140** | 0.064 | **≥ 0.125** | 0.062 | **≥ 0.115** |

**Regional Luminance Anchors (`cam0`, 0–255 Y scale, matching [loft-fern-bank.md §4.2](file:///Users/nicholasbardy/git/loft/docs/ravine/loft-fern-bank.md#L106-L108)):**
- **Left wall `(3%, 17%)–(30%, 61.2%)`:** Median `Y = 34–40`, `Y₉₅ = 105–118` (rich dark crevices punctuated by bright sunlit moss & fern tips—never flat or evenly lit).
- **Right arch & sand bay `(55%, 55.5%)–(70.3%, 73.4%)`:** Median `Y = 58–66` (legible sunlit sand return beneath and beyond the arch).
- **Upper-center canopy gap `(40%, 6.8%)–(54.6%, 43%)`:** Median `Y = 115–135`, peak sky slivers `Y = 205–238` (clear glowing sky breakthrough driving the upper mist and backlit foliage rim).

---

## 3. Global Look Pillars (Binding Across All Shots)

### 3.1 Five-Tier Value Hierarchy
Every shot must read cleanly in grayscale thumbnail before color is even evaluated:
1. **Tier 1 — Radiant Focal Anchors (`Y 185–240`):** Open sky slivers inside the jagged upper-center canopy gap (`rise.webp`, `swim.webp`), sunlit mist veil directly below the gap, slender silver-white waterfall core, and specular water/wet-leaf sun glints.
2. **Tier 2 — Warm Sunlit Story Planes (`Y 125–180`):** Translucent backlit chartreuse-gold leaves rimming the canopy gap and right cliff edge, warm cream-ochre sunlit sandbar (foreground right + second strip visible through the arch), and sun-kissed olive-gold moss cushion crests on the foreground left bank.
3. **Tier 3 — Illuminated Body & Warm Bounce (`Y 55–120`):** Stratified warm-buff karst ledges, sunlit mid-bank ferns and bamboo culms, warm sand-bounced rock soffit under the right arch, and olive-emerald translucent pool surface.
4. **Tier 4 — Sculpted Shadow Volumes (`Y 20–50`):** Shaded cliff beds, interior foliage layers, underside of overhangs, and wet dark shoreline rocks. **Rule:** Directional sky fill + warm sand/foliage bounce must keep bedding planes, leaf silhouettes, and rock facets legible here.
5. **Tier 5 — Crisp Occlusion Anchors (`Y 5–16`, strictly `<5.5%` of frame):** Deep karst fissures, rock-to-sand pebble contacts (`sphere_occlusion`), dark undercut framing immediately flanking the waterfall plunge, and deep foliage pockets behind sunlit foreground ferns.

### 3.2 Glowing Backlit Canopy Gap & Two-Sided Translucent Leaves
Distilled directly from `rise.webp`, `swim.webp`, `approach.webp`, and `loft-fern-bank.md` §3.1–3.2:
- **Physical Sky Breakthrough:** Open the upper-center canyon rim (`x ∈ [-1.6, 1.8]`, high `y` above the waterfall shelf) so the sky dome—pale warm-white near the sun disk transitioning to crisp misty sky blue (`SKY ~ (0.72, 0.84, 0.96)` overhead, warm solar forward glow `g = 0.53`)—is **directly visible** through layered, overlapping branches and serrated leaf clusters. Never let the rear cliff slab seal the top of the frame.
- **Two-Sided Translucency (`backlit glow`):** Every thin leaf, fern pinna, and moss tip must evaluate **both** front reflection and rear solar transmission:
  - Use a two-layer sun shadow depth test (`z ≤ z₁` clear sun; `z₁ < z ≤ z₂` tinted leaf-transmitted beam) plus a tight forward-scattering view lobe (`sat(-v·l)^5`, matching `light.md` §3.2) and opposite-side ambient query.
  - **Color of transmitted light:** Backlit leaves shift decisively **warmer and more luminous**—from medium olive (`#5A7624`) to glowing **chartreuse-gold (`#BBD93E` / `#DCE55A`)** with visible dark midribs/venation and occasional warm amber/rusty tips (`rise.webp`, `swim.webp`).
  - **Wet Cuticle Sheen:** Retain anisotropic wax specular across leaf ribs (`light.md` §3.2: cross-fibre lobe ~2.6× wider than along-fibre) so dark shaded blades still catch cool sky glints from the overhead gap instead of reading as flat matte green cards.
- **Anchored Sunbeams:** Volumetric mist shafts must originate *from* the bright canopy gap and angle along the sun vector, brightening the upper ravine air (`approach.webp`, `swim.webp`) and terminating cleanly *behind* foreground leaf silhouettes (foreground occlusion before mist composite).

### 3.3 Olive-Gold vs. Emerald Color Temperature Discipline
Restore the exact chromatic harmony of `approach.webp`:
- **Kill the Cold Blue-Teal Bias:** Remove blue-boosted moss/foliage shadow tinting (e.g., `moss_tint` blue `1.62` in `ravine_common.wgsl`), cool blue-green broadleaf albedos, and uniform cyan-green ambient fill.
- **Warm Organic Palette (`29–36%` of frame):**
  - *Sunlit moss & backlit crown leaves:* Olive-gold to chartreuse-yellow (`#9EB62E`–`#CED842`).
  - *Foliage accents (essential entropy & naturalism):* Scatter 3–5% dry golden-tan palm fronds/tips (`#B89A63`), fallen russet-brown leaf litter (`#6E4323`) on foreground moss & sand, and delicate clusters of small warm-pink wildflower petals (`#E89FB5`) tucked into the left mossy ledges (`approach.webp`).
  - *Karst rock:* Warm weathered buff-taupe limestone (`#84745E` sunlit, `#4A463C` shaded, `#2C2B25` wet splash zone), never sterile neutral grey.
  - *Sandbar & warm bounce:* Sunlit cream-ochre stream sand (`#D6BE92` lit, `#7A6546` wet edge) injecting warm upward bounce `(1.14, 0.94, 0.66)` onto adjacent rock overhangs, ferns, and the arch ceiling.
- **Disciplined Emerald/Jade Zone (`2.5–6%` of frame):**
  - Restrict deep emerald-jade (`#1A5C46`–`#286E52`) to the **deeper central pool water column** (via physical depth absorption `exp(min(y,0) * (0.71, 0.28, 0.40))`, matching `bank.webp` and `light.md` §1.1.1).
  - Toward the right shallows and sandbar toe, refracted warm ochre sand + reflected sunlit golden foliage must shift the pool seamlessly from **deep jade center → warm olive-ochre shallows** (`approach.webp`).

### 3.4 Silhouette Rhythm Across Foreground / Midground / Background
Enforce clear **3-plane depth separation** with crisp, varied silhouette frequency at every scale:
- **Foreground (0.8–5 m) — Framing & Tactile Relief:**
  - *Left bank & cliff:* Dark shadowed karst ledges heavily draped with **3D volumetric moss cushions**, radiating fern fronds, creeping vines, and slender hanging roots that protrude in crisp dark-over-light silhouettes against the misty midground.
  - *Right foreground edge:* Curved sandbar toe graded from wet dark-grey cobbles (`8–20 cm`) down to fine sand & submerged pebbles, framed on the far right by varied-angle bamboo culms and arching feathery palm fronds.
- **Midground (5–13 m) — Spatial Journey & "Route Around the Rock":**
  - *Right rocky arch / crossing:* Must read unmistakably as a **3D hollow passage**—moss-capped sunlit shoulder on the left abutment, cool shaded underside soffit warmed by sand bounce, and a **bright sunlit second strip of sand + distant foliage** glowing *through* the opening (`approach.webp`, `fern_bank/read/bank.webp`).
  - *Left gorge wall:* Asymmetric tilted karst strata stepping inward to pinch the view toward the falls, tufted with nested bird's-nest ferns and overhanging sunlit branches.
- **Background (13–22 m) — Luminous Atmospheric Recession:**
  - *Gorge pinch & waterfall:* Slender, airy plunging sheet launching from a recessed lip, flanked by dark cool recessed cliffs that create maximum figure-ground contrast around the bright water, while the upper background cliffs dissolve progressively into pale misty aerial perspective and glowing backlit canopy crowns.

---

## 4. Shot-by-Shot Art Direction Breakdown

### Shot 1: `cam0` — Hero Ravine Approach (Weight: 50% | Target: ≥ 8.6 / 10)
**Camera:** `eye = (-0.10, 1.40, 4.35)`, `aim = (0.71, 2.63, -14.8)`, `FOV = 49°`.

| Frame Zone (Normalized XY) | Current Epoch 4C Defect | 8.5+ Art-Direction Prescription |
|---|---|---|
| **Upper-Center Canopy Gap** `x: 0.36–0.58, y: 0.00–0.36` | Closed dark murky olive canopy; zero sky breakthrough; grey fog column floats without a light source. | **Open a ragged, sunlit sky slot** directly above the gorge neck (`Y 205–238` pale sky peeking through overhanging skeletal branches). Border the left and right edges of the gap with dense clusters of **backlit chartreuse-gold translucent leaves** (`rise.webp`/`swim.webp`) so the top center glows and feeds warm-cool misty sunbeams downward toward the falls. |
| **Upper-Left Cliff Wall** `x: 0.00–0.34, y: 0.00–0.52` | Smooth blurry smeared grey-brown rock mass; lacks geological strata and plant anchorage. | Sculpt crisp oblique **bedded karst ledges** (warm buff-taupe stone with sharp dark bedding seams and micro-pitting). Anchor cascading hanging vines, bird's-nest ferns, and dark shadow pockets directly onto the ledge lips so silhouettes interlock crisply against the rock. |
| **Lower-Left Mossy Fore-bank & Ferns** `x: 0.00–0.52, y: 0.52–1.00` | Flat teal plastic broadleaf cutouts; smooth painted "pillow" rock profile with smeared moss. | **Delete/replace flat teal broadleaves** with multi-veined, slightly cupped, olive-green translucent blades showing wet cuticle glints. Break the rock crest silhouette with **lumpy 3D moss cushions/tufts** (sunlit yellow-olive tops, deep shadowed bases), crisp serrated fern fronds, scattered dry russet leaves, and 2–3 tiny clusters of pale **warm-pink blossoms** (`approach.webp`). |
| **Center Gorge, Waterfall & Pool** `x: 0.38–0.56, y: 0.36–0.92` | Waterfall slightly wide/opaque at top; dark flat background cliff; pool is cool uniform jade with dim reflection. | Keep the waterfall **slender, feathery, and translucent at its outer edges** with soft plunge mist at the base. Frame it with darker shadowed recessed gorge walls left and right. Give the pool delicate wind/capillary micro-ripples catching **bright warm-gold & sky-white canopy reflections** in the center-left, transitioning to clear olive-ochre over the shallow right bar. |
| **Mid-Right Arch & Passage** `x: 0.52–0.74, y: 0.44–0.74` | Squashed, dark, nearly unreadable behind muddy foliage; no visible space behind the rock. | **Carve a clear, heroic open rock arch** with a sunlit mossy left pillar, a curved shaded soffit warmed by golden sand bounce, and an unmistakable **bright sunlit sand strip + sunlit foliage visible through the arch** (creating the "route around the rock" read from `approach.webp` & `loft-fern-bank.md`). |
| **Lower-Right Sandbar & Cobbles** `x: 0.56–1.00, y: 0.68–1.00` | Dim cool-beige sand with harsh circular shadow blobs; rubbery smooth pebbles; hard waterline cut. | Warm the sunlit sand to **luminous cream-ochre** with crisp multi-scale fern/bamboo dappled penumbrae. Grade cobbles from wet glossy dark river stones along the scour toe to smaller gravel with crisp **contact occlusion** (`sphere_occlusion`). Add a darkened wet-sand meniscus and clear shallow-water refraction showing submerged stones. |
| **Upper-Right Bamboo & Palm Canopy** `x: 0.62–1.00, y: 0.00–0.68` | Overly parallel, uniform green picket-stick bamboo; monotonous green hue; low leaf frequency. | **Organic clump rhythm:** vary bamboo culm angles, diameters, internode rings, and clustering (leaning gently inward over the gorge). Layer arching feathery **palm fronds** across the bamboo, including **one weathered golden-tan dead frond** at mid-right (`approach.webp`) to break green monotony and inject high-value warm contrast. |

---

### Shot 2: `cam1` — Close-Up West Bank, Moss/Rock Depth & Unified Waterline (Weight: 25% | Target: ≥ 8.3 / 10)
**Camera:** `eye = (0.68, 0.92, 2.05)`, `aim = (-1.28, 0.42, -1.85)`, `FOV = 43°` (primary score lever: currently weakest at **5.9/10**, Sharpness `0.064`, Emerald `18.3%`).

1. **Eliminate Smooth SDF Rock & Hard Crease (`rock(0)..rock(4)`):**
   - Replace the smooth rounded foreground rock profile and eliminate the visible hard diagonal crease crossing the lower-left rock.
   - Author **3-scale karst rock detail** that holds up at 1.5–4 m camera distance: macro stepped bedding ledges, meso angular fracture facets & weathering pits, and high-frequency mineral grain micro-normal + horizon self-shadowing (`light.md` §3.1: `rockHorizon`) so raking sunlight reveals crisp tactile stone relief.
2. **Real 3D Moss Cushion Depth (Not Painted/Smeared Texture):**
   - The Epoch 4C close-up fails because moss is a stretched surface shader on a smooth boulder. At `cam1` distance, moss MUST have **physical volumetric silhouette & micro-tuft depth**:
     - Displace and scatter overlapping **cushion mounds and fine fibrous moss shoots/tufts** (`2–6 cm` relief) along upward-facing rock crests and ledges so the **grazing rock outline visibly breaks into ragged, velvety cushions** against the water and background.
     - Shade moss with a velvet rim lobe (fourth-power grazing scatter, `light.md` §3.2), warm **olive-gold sunlit tips (`#A6BE30`)**, rich dark olive-umber roots (`#263014`), and **zero specular gloss** (suppress rock gloss by 85–90% under moss)—completely eliminating the cold teal/blue cast (`Emerald% 18.3% → ≤ 6%`).
   - Root crisp, delicately serrated **pinnate ferns, creeping ivy stems, and small brown fallen leaves** directly onto the displaced rock triangles (using the exact barycentric support rule from `loft-fern-bank.md` §2 so zero stems float or clip).
3. **Kill Circular "Leopard-Spot" Shadow Dapple:**
   - The soft round dark shadow discs stamped across the `cam1` foreground rocks look synthetic. Replace with true blocker-distance penumbra filtering (`penumbra ≈ 0.00465 * h`) from actual overhanging fern fronds and compound canopy leaves so nearby fronds cast sharp lacy shadows while high canopy casts soft organic dappled light.
4. **Unified Waterline & Submerged Bank Continuity (Kill the Pale Sliver):**
   - Eliminate the thin white/pale waterline artifact along the mid-left rock base. Ensure rock geometry extends continuously below `y = 0` into the submerged bank (`bank.webp`).
   - Add a physically grounded **capillary wet-rock dark band** extending `8–16 cm` above the waterline: darken rock albedo by **40–45%**, drop roughness to **`0.07–0.14`** so the wet stone catches crisp sky/foliage reflections right down to the meniscus, and smoothly transition into dark wet moss/algae at the splash line.
   - **Submerged Read (`bank.webp` & `pool.webp`):** Let grazing refracted rays reveal submerged dark-olive stones, subtle dappled sunlight caustics dancing on shallow rocks, and deep emerald-teal water absorption with depth—while breaking the distant waterfall reflection with fine capillary wave normals so it reads as water, not a pasted vertical strip.

---

### Shot 3: `cam2` — Low Pool, Waterfall Plunge, Warm Lighting & Reflection Unity (Weight: 25% | Target: ≥ 8.5 / 10)
**Camera:** `eye = (0.16, 0.25, -5.50)`, `aim = (0.05, 1.52, -16.80)`, `FOV = 52°` (currently **6.5/10**, `Black<3% = 15.1%`, `Warm% = 13.2%`, Sharpness `0.062`).

1. **Rescue the Crushed Right Third & Under-Boulder Shadows (`Black<3%: 15.1% → ≤ 5.5%`):**
   - Lift the pitch-black right third (overhang, cliff wall, hanging ferns above the sandbar) and the crushed underside of the big foreground-left boulder (`rock(6)..rock(8)`):
     - Inject **warm golden-ochre upward bounce light** (`(1.14, 0.94, 0.66)`) from the sunlit right sandbar up onto the right cliff overhang, arch soffit, and underside of overhanging ferns (mirroring the localized sand projection in `loft-fern-bank.md` §3.2).
     - Increase directional sky-opening fill inside gorge shadows so rock strata, wet stone faces, and hanging fern silhouettes stay richly legible at `Y 22–48` without washing out crisp crevice occlusion (`Y 8–16`).
2. **Warm Lighting & Sandbar-to-Pool Harmony (`Warm%: 13.2% → 23–30%`):**
   - Transform the dim flat tan wedge on the right into a **sun-warmed cream-ochre sandbar** studded with dark wet cobbles at the waterline, catching bright dappled sunlight.
   - Let warm ochre light from the right sandbar and warm **backlit chartreuse canopy foliage** above the waterfall enter BOTH the water's diffuse/refraction path (warming the right shallows) and its Fresnel reflection—ending the sterile dark-green-only palette.
   - Open a luminous **backlit sky & sunlit-mist crown** directly above the waterfall cliff so the eye is drawn up a radiant vertical column: *shimmering reflection → plunge foam → sunlit mist & falls → glowing backlit foliage & sky slit*.
3. **Waterfall & Reflection Unity (Eliminate the "Pasted Strip"):**
   - Implement the exact **two-leg mist + reflection unity** documented in [loft-fern-bank.md §3.3](file:///Users/nicholasbardy/git/loft/docs/ravine/loft-fern-bank.md#L76-L78):
     - **Reflected Leg First:** Integrate the waterfall spray, illuminated humid gorge air, and sunlit misty cliff *along the reflected ray (pool → falls/bank)* **before** weighting by Fresnel reflectance—then integrate the near eye-to-pool air leg once afterward. This surrounds the reflected waterfall with the same luminous misty veil seen above the water, permanently fixing the "bright white sticker on dark glass" artifact.
     - **Plunge-Pool Transition Bridge:** Build a soft, aerated **whitewater foam collar, concentric expanding ripple rings, and low mist spray cushion** right at the waterfall impact (`y = 0`), softening the harsh dark horizontal boundary between falling sheet and reflected image.
     - **Progressive Wave Break-Up:** Modulate the reflected column with radial plunge waves (tight near the plunge, broadening toward the camera) + fine capillary ripples so the reflection gently widens, breaks into horizontal silver-white ribbons, and blends organically with dark olive-emerald pool depth and subtle shallow caustics.
4. **Foreground-Left Boulder Tactility (`rock(6)..rock(8)`):**
   - Upgrade the big left boulder from a smooth blotchy oval into **bedded, weathered warm-taupe karst** with: (a) glossy darkened wet splash band along its waterline base (`roughness 0.08–0.15`), (b) crisp stratified rock facets & micro-pitting catching directional bounce light on its lower belly, and (c) **3D protruding olive-gold moss cushions & rooted fern tufts** breaking its upper silhouette against the bright sunlit mist behind it.

---

## 5. Verification & Look-Gate Protocol (For Wave 3/4 Builders & Auditors)

Before claiming any visual milestone, every candidate build MUST pass these five inspection gates (following [loft-fern-bank.md §1 & §5](file:///Users/nicholasbardy/git/loft/docs/ravine/loft-fern-bank.md)):

1. **Clay Silhouette Gate (Neutral Albedo, Zero Texture):**
   - `cam0`: The right-hand rocky arch shows a clean open passage with ground visible behind it; the upper-center canopy opens cleanly to sky; foreground rock crests show ragged 3D moss cushions rather than smooth curves.
   - `cam1`: Zero hard SDF creases on `rock(0)..rock(4)`; protruding moss cushion geometry visibly breaks the foreground rock profile at grazing incidence.
2. **Direct vs. Indirect Isolation Gate:**
   - **Backlit transmission check:** Filtered/transmitted sun pass is visibly active on canopy-gap bordering leaves (`cam0` top-center, `cam2` upper crown) and shifts foliage toward warm chartreuse-gold.
   - **Bounce fill check:** With direct sun off, `cam2`'s right overhang and `cam0`'s arch soffit show unmistakable warm ochre lift from the sandbar, keeping `Black<3%` below `6%`.
3. **Waterline & Reflection Unity Check (Native 1280×720 Crops):**
   - Zero pale/white sliver along any rock-to-water contact in `cam0`, `cam1`, or `cam2`; visible dark wet capillary band (`8–16 cm`) hugging every shore rock and cobble.
   - `cam2` waterfall plunge flows continuously into a misty foam collar and a misty, ripple-broken reflection with zero hard dark seam or "pasted strip" edge.
4. **Color Temperature & Value Histogram Gate:**
   - All three views hit the Section 2 target table (`Warm% ≥ 23–29%`, `Emerald% ≤ 5.5–7.0%`, `Mean Luma 0.225–0.280`, `DR ≥ 0.54`, `Sharpness ≥ 0.115–0.140`, `White>97% ≤ 0.2%`).
5. **Hard "Do Not Ship" Fail Conditions:**
   - Any closed/dark canopy ceiling with no glowing sky breakthrough in `cam0`.
   - Flat untextured teal broadleaf cards or circular "leopard-spot" dapple blobs on `cam0`/`cam1` rocks.
   - Any smeared/texture-only moss on `cam1` foreground boulders (`Sharpness < 0.11`).
   - Any `cam2` render with `Black<3% > 8%` or a bright rectangular waterfall reflection lacking the reflected mist halo.
