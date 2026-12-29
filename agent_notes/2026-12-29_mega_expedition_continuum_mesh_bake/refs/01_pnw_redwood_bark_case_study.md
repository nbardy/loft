# PNW Old-Growth Bark Case Study: Coast Redwood (*Sequoia sempervirens*) & Western Red Cedar (*Thuja plicata*)

> **Scope:** Botanical, ecological, and PBR look-dev reference for multi-scale procedural/continuum bark (`5 mm` macro, `50 cm` mid, `15 m` far) with zero-tile seam discipline. Where botanical literature gives qualitative descriptors rather than strict millimeter tolerances, **modeling targets** are explicitly labeled as *look-dev estimates* derived from sourced morphology.

---

## 1. Species Morphology Matrix

| Trait | Coast Redwood (*Sequoia sempervirens*) | Western Red Cedar (*Thuja plicata*) |
| :--- | :--- | :--- |
| **Lower-bole bark thickness** | **15–30 cm** (6–12 in), up to **~35 cm** (14 in) on massive basal buttresses; tapers to a few mm–1 cm on upper canopy branches *(UC Berkeley, Wikipedia, Conifer Society, VT Dendrology, MDPI)* | **1.0–2.5 cm** (0.4–1.0 in) on mature trunks; peels in thin layered sheets *(Wikipedia, Oregon.gov, Budburst, 10000ThingsOfThePNW)* |
| **Furrow depth** | Several cm up to **10–15+ cm** (4–6+ in) on old-growth lower boles *(ecological furrow-depth studies; UC Nature)* | Shallow to moderate longitudinal fissures (typically **0.5–2 cm**, limited by thin total bark) *(Burke Herbarium, *look-dev estimate*)* |
| **Ridge / strip pattern** | **Broad, rounded, continuous vertical columns** with interlacing fibrous furrows; soft and spongy *(Wild Things Guide, Trees & Shrubs Online)* | **Narrow, flat, connected/interlacing vertical ridges** forming a tight net-like pattern; sheds in **long, continuous peeling ribbons** *(Oregon.gov, WOU, Budburst, NCSU)* |
| **Basal form & twist** | Massive **3–7+ m** DBH; flared buttress base, deep vertical fluting, frequent **helical spiral grain/twist** *(Save the Redwoods League, NPS, NCSU)* | Heavily flared/buttressed base in wet soils with pronounced **deep basal fluting** running into root buttresses *(USDA Silvics, BC Gov)* |
| **Tannin & fire ecology** | Resin-free, **~4–4.5% dry-weight extractable tannins** (higher total phenolics); acidic, rot/insect-resistant, thermally insulating; chars externally, forms basal **catface** scars *(PFAF, Sempervirens Fund, NPS, USDA)* | Acidic, high-tannin fibrous bark; rot-resistant; susceptible to internal fungal decay behind poorly compartmentalized old wounds *(Oregon State, KPU, Northern Woodlands)* |
| **Fresh inner / crevice color** | Rich **cinnamon-brown, orange-brown, or dark reddish-brown** *(Conifer Society, NCSU, UC ANR, Van den Berk)* | Warm **cinnamon-brown, amber, reddish-brown, or deep burgundy** *(NCSU, Liberty Cedar, Benton SWCD)* |
| **Weathered outer ridge color** | Desaturated **weathered brown, gray-brown, or dark charcoal-gray** (black/char on fire-scarred zones) *(UC ANR, Conifer Society, NPS)* | Oxidized **silver-gray or light gray**, yielding high-contrast alternating red-brown / silver-gray vertical stripes *(Native Plants PNW, NCSU, Liberty Cedar)* |

---

## 2. Multi-Scale Reference Specification (`5 mm` / `50 cm` / `15 m`)

### A. Macro Scale (`5 mm` — Cellular & Fiber Bundle Structure)

* **Microscopic anatomy (*S. sempervirens*):** Phloem/bark fibers occur in tangentially arranged bands. Individual fiber cells measure **800–1,300 µm** long, **20–30 µm** wide, with thick walls (~**25 µm**) *(ResearchGate bark anatomy)*.
* **Macro-fiber bundles (visible at `5 mm`):** Individual cells aggregate into stringy, vertically aligned cellulose strands (*look-dev estimate:* **0.2–1.5 mm** wide frayed strands packed into **2–8 mm** cohesive ribbon tufts), with loose cross-interlocking fibril wisps bridging adjacent bundles.
* **Color separation:**
  * **Tannin-saturated bast / freshly torn edges:** Deep cinnamon-orange-red; visible inside fresh splits, peeling undersides, and deep furrow interiors sheltered from UV.
  * **UV-oxidized outer skin:** Bleached, dusty silver-gray (*T. plicata* more pronounced) to muted warm gray-brown (*S. sempervirens*).
* **Micro-optical feel:** Dry outer fibers are porous and spongy with a directional **vertical "nap" / fuzz** that scatters light softly at grazing angles rather than showing crisp plastic specular glints *(MaterialX / OpenPBR fiber notes)*.

### B. Mid Scale (`50 cm` — Ridges, Peeling Strips, Knots & Micro-Ecology)

* **Vertical ridge / flute spacing & relief:**
  * ***S. sempervirens* (*look-dev target consistent with massive boles & broad ridges*):** Primary ridges **~8–25 cm** wide between deep V/U-profile vertical fissures (`10–15+ cm` max relief on old-growth bases), anastomosing/bifurcating slowly every `0.5–2 m` vertically with a slight helical bias.
  * ***T. plicata*:** Much tighter, flatter, **interlacing vertical strips** (*look-dev target:* **~1.5–5 cm** wide primary flat bands splitting into **~0.5–2.5 cm** curling, frayed outer ribbons that peel vertically and partially detach at bottom/side edges). Note: culturally modified harvest strips are conventionally 1–2 hand-widths (~8–20 cm) and leave healed callus rolls *(SFU, WildCraft)* — avoid placing those randomly unless modeling CMT scars.
* **Oblique healed knots, self-pruning scars & burls:**
  * Lower branches die in shade and **self-prune**; branch insertion is often **oblique** (slanted), so trunk expansion gradually engulfs the stub, leaving **elongated almond/chevron bark-ridge deflection patterns** and smooth-rolled callus seams over healed wounds *(Northern Woodlands)*.
  * ***S. sempervirens*:** Frequent woody **burls** (lignotubers packed with dormant bud primordia) and occasional **epicormic sprouts** emerging from bole disturbances *(HAL, ResearchGate)*.
  * **Fire scars / catface borders:** Carbonized matte-black outer char flakes bordering rolled, cinnamon-brown living cambium callus margins *(NPS, USDA)*.
* **Damp crevice bryophyte & lichen colonization:**
  * Deep vertical furrows act as **sheltered, nutrient-laden stemflow gutters** trapping dust, humus, moisture, and spores *(USDA, Oregon State)*.
  * **Fissure residents:** Weft/mat-forming pleurocarpous mosses (*Isothecium myosuroides* / *I. stoloniferum*, *Leucolepis acanthoneuron*, *Neckera douglasii*), leafy liverworts (*Porella navicularis*, *Frullania*), and sheltered cyanolichens (*Lobaria* spp.) + fruticose lichens (*Sphaerophorus globosus* / *S. tuckermannii*) *(Williams & Sillett 2007, Oregon State, UBC, ResearchGate)*.
  * **Placement rule:** Bryophytes anchor **inside damp lower/inner furrows, under slight overhangs, and on shaded flanks** — never as uniform green spray paint over dry outer sun-exposed ridge crests.

### C. Far Scale (`15 m` — Bole Silhouette, Twist & Zonation)

* **Silhouette & basal architecture:**
  * Heavily flared buttresses transitioning into **deep, continuous vertical basal fluting** (long concave channels climbing several meters up the lower trunk to distribute wind/compression load) *(NPS, USDA Silvics, BC Gov)*.
  * ***S. sempervirens* helical twist:** Subtle left- or right-handed **spiral twist** of flutes and primary fissures running up the full bole *(Save the Redwoods League, NPS History)*.
* **Bark thickness taper:** Thick, deeply chiseled bark at ground level transitions upward into noticeably **shallower, tighter, thinner ridges** toward the mid/upper crown *(MDPI, Wikipedia)*.
* **Vertical & aspect zonation:**
  * **Height 0–2 m (base):** Darkest moisture/stemflow staining, thickest furrows, heaviest continuous mats of *Isothecium* and basal humus/fern debris *(Oregon State, Williams & Sillett 2007)*.
  * **Height 2–15 m (mid-bole):** Stronger bark color rhythm (red-brown crevices vs weathered gray ridges); *Neckera douglasii* pale-green flattened/pendulous mats and *Porella* / *Lobaria* clustered on **cool, shaded North/East aspects** or fog-swept flanks; **South/West aspects** dry out and skew toward bleached gray ridges and drought-tolerant crustose/alectorioid lichens *(Oregon State, UBC, USDA)*.
* **Stemflow streaks:** Irregular vertical darkening channels following deep concave flutes where fog drip and rain drain down the acidic, tannin-rich bark *(MSState, UC ANR, ResearchGate)*.

---

## 3. Optical, Color & PBR Parameter Guide

> **Dielectric baseline:** Bark is strictly non-metallic (`metallic = 0.0`, dielectric base specular `F0 ≈ 0.04`).

### Reference Color Anchors *(sRGB design/botanical approximations — open spectral libraries lack dedicated *S. sempervirens* bark scans)*
* **Sequoia / fresh cinnamon-reddish-brown bark anchors:** `#804839` (`128, 72, 57`), `#8E471A` (`142, 71, 26`), `#763F3D` (`118, 63, 61`) *(IColorPalette, Color-Name; broadband dry conifer bark shortwave albedo typically `0.10–0.20`, monotonically rising into NIR 700–1000 nm due to tannin absorption)*.
* **Weathered silver-gray outer strip anchors (*look-dev estimate*):** Desaturated cool-warm mid-grays in linear low-to-mid range; keep crevice albedo richer and more saturated than crests. **Never bake directional shadows into albedo.**

### Dry vs. Wet PBR State Transitions

| Parameter | Dry Bark | Wet / Stemflow Bark | Physical Cause |
| :--- | :--- | :--- | :--- |
| **Albedo (Base Color)** | Lighter, dusty/desaturated outer gray ridges; warm cinnamon in furrows | **Darker & more saturated** (especially tannin-rich bast inside fissures) | Water fills micro-pores → internal multiple scattering increases photon absorption |
| **Roughness** | **0.70 – 0.95** (matte, diffuse) | **0.20 – 0.40** (glossy wet highlights in pooled micro-cavities) | Smooth liquid film bridges rough cellulose structure *(water `F0 ≈ 0.02`)* |
| **Normal / Micro-relief** | Crisp frayed fibers & sharp micro-crevices | Micro-pores appear **shallower / smoothed** | Pooled water flattens highest-frequency micro-roughness |
| **Sheen / Fuzz (OpenPBR / MaterialX)** | Weight **0.10 – 0.30**, high roughness, desaturated gray-brown tint on dry ridge edges | Attenuated to **~0.0** where saturated by liquid film | Dry protruding cellulose micro-fibers scatter light at grazing angles; wet fibers mat down |
| **Anisotropy & Tangent** | **Strictly vertical** (aligned with helical grain twist) | Secondary downward liquid streak layer | Micro-highlights stretch along continuous longitudinal wood fibers |

*Retroreflection note:* Highly porous, dead-cell outer ridges show weak retroreflection under direct sun — subtle sheen/fuzz plus multi-bounce cavity shading prevents sunlit weathered gray strips from crushing flat or dark.

---

## 4. Common CG Mistakes & Fixes

| # | Common Mistake | Why It Breaks Realism | Fix for Loft Continuum / Mesh Bake |
| :--- | :--- | :--- | :--- |
| 1 | **Vertical cylinder seam & V-axis tiling** | Visible vertical split under displacement and "rubber-stamp" repeating knots/furrows up the trunk | Use world/cylindrical-seamless domain coordinates (no border step in height), stochastic/multi-octave non-repeating macro field, and helical twist warp |
| 2 | **Smooth silhouette + bump-only deep furrows** | Redwood `10–15 cm` crevices read as flat wallpaper at grazing silhouette edges | Drive **true macro/basal flute geometry** (`15 m`–`50 cm` scales) in mesh/SDF displacement; reserve normals/bump for `5 mm` fiber wisps |
| 3 | **Uniform noise trap (single-scale bark)** | Blurs up close or turns into noisy static from `15 m` away | Enforce **3 explicit frequency tiers**: helical flutes & ridges (`15 m`) → anastomosing bark bands/peeling strips/knots (`50 cm`) → fiber bundles & frayed edges (`5 mm`) |
| 4 | **Isotropic roughness / broken tangents** | Light pools uniformly like painted clay or streaks horizontally across vertical grain | Align tangent space **strictly along the local helical grain vector**; apply fiber-aligned anisotropic specular/sheen response |
| 5 | **Single uniform brown albedo** | Loses signature PNW contrast between oxidized outer silver-gray ribbons and saturated cinnamon inner bast | Drive color strictly by **exposure/height/age mask** (outer ridge tips bleached gray, peeling undersides & deep crevices cinnamon-red, lower char edges matte black) |
| 6 | **Sprayed-on uniform moss or plastic wetness** | Bryophytes ignore water/shade ecology; uniform low roughness turns trunks into varnished plastic | Restrict moss/liverworts by **crevice concavity + upward/overhang bias + height/aspect gradient**; drive wetness via **stemflow flute masks** + AO-darkened albedo |

---

## 5. References Cited

* **Botany & Morphology:**
  * *Sequoia sempervirens* — Conifer Society (`conifersociety.org`), UC Berkeley (`berkeley.edu`), Virginia Tech Dendrology (`vt.edu`), North Carolina State Extension (`ncsu.edu`), Trees and Shrubs Online (`treesandshrubsonline.org`), Wild Things Guide (`wildthingsguide.com`), Van den Berk (`vdberk.com`), UC ANR (`ucanr.edu`), Wikipedia (*Sequoia sempervirens*).
  * Bark thickness & topography gradients — MDPI Forestry (`mdpi.com`); bark furrow ecological depth measurements — UC Nature (`ucnature.org`).
  * *Thuja plicata* — USDA Silvics (`usda.gov`), Oregon Dept. of Forestry (`oregon.gov`), Western Oregon Univ. (`wou.edu`), Burke Herbarium (`burkeherbarium.org`), Budburst (`budburst.org`), Native Plants PNW (`nativeplantspnw.com`), Liberty Cedar (`libertycedar.com`), Benton SWCD (`bentonswcd.org`), BC Gov (`gov.bc.ca`), Wikipedia (*Thuja plicata*).
  * Bark fiber histology (*S. sempervirens* phloem fiber dimensions `800–1,300 µm` × `20–30 µm`) — ResearchGate bark anatomy summaries (`researchgate.net`).
  * Cultural bark stripping (CMTs) — Simon Fraser University (`sfu.ca`), WildCraft (`wildcraftdyeing.com`).
  * Spiral grain, fire scars, catfaces & burls — Save the Redwoods League (`savetheredwoods.org`), Sempervirens Fund (`sempervirens.org`), National Park Service (`nps.gov`, `npshistory.com`), USDA Forest Service (`usda.gov`), Northern Woodlands (`northernwoodlands.org`), HAL Science (`hal.science`), Plants For A Future (`pfaf.org`).
* **Epiphyte Ecology & Hydrology:**
  * Williams, C. B. & Sillett, S. C. (2007), *The Bryologist* — canopy/trunk epiphyte zonation on *S. sempervirens* (cited via `researchgate.net`).
  * PNW bryophyte & lichen microhabitats — Oregon State Univ. (`oregonstate.edu`), UBC (`ubc.ca`), KPU (`kpu.ca`), USDA Forest Service (`usda.gov`).
  * Stemflow, acidity, tannin leaching & bark water uptake — Mississippi State (`msstate.edu`), ASHS (`ashs.org`), UC ANR (`ucanr.edu`), ResearchGate (`researchgate.net`).
* **PBR, Color & Shading:**
  * Albedo/roughness dielectric guidelines — Unity (`unity.com`), Adobe Substance (`adobe.com`).
  * OpenPBR / MaterialX sheen, fuzz & retroreflective layering — MaterialX (`materialx.org`), SideFX (`sidefx.com`).
  * Digital redwood color anchors — `icolorpalette.com`, `color-name.com`.
