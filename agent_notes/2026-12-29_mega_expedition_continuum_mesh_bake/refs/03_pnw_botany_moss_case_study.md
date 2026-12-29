# PNW Understory Botany & Bryophyte Moss — Morphology & Optical Case Study

> **Scope:** Reference-cited morphological and optical measurements for four core Pacific Northwest (PNW) rainforest taxa to parameterize procedural mesh baking, silhouette LODs, and Continuum PBR leaf/mat shaders. Values explicitly distinguish **directly reported species measurements** from **literature-grounded biophysical bounds / class proxies** where direct species-specific optical datasets are absent.

---

## 1. *Polystichum munitum* (Western Sword Fern)

### Morphology & Silhouette Parameters
| Parameter | Reported Value / Range | Notes & Diagnostic Geometry | Source |
| :--- | :--- | :--- | :--- |
| **Frond length** | 50–180 cm (5–18 dm); overall 30–200 cm | Strongly arching, erect-to-ascending vase-shaped crown | FNA (eFloras); Jepson eFlora; MT Field Guide [1][2][3] |
| **Blade width** | 5–25 cm | 1-pinnate, linear-lanceolate to narrow-elliptic | UBC; Jepson eFlora [2][4] |
| **Petiole (stipe) ratio** | 1/8–1/4 (up to 1/2) of frond length | Densely covered in papery light-brown to reddish-brown scales | FNA (eFloras); Jepson eFlora [1][2] |
| **Pinna count** | ~35–70 pairs per frond | Planar in shade; twisted/crowded in sun-stressed plants | MT Field Guide; Burke Herbarium [3][5] |
| **Pinna length** | 1–15 cm (common: 2–8 cm) | Narrowly lanceolate, straight to falcate (sickle-shaped), acuminate tip | FNA (eFloras); Burke Herbarium [1][5] |
| **Pinna width (base)** | ~1–2 cm (several mm to ~2 cm near base) | Broadened at base by auricle; tapers to acuminate apex | Regional botanical keys [6] |
| **Aspect ratio ($L/W$)** | ~4:1–8:1 (derived from 2–15 cm / ~1–2 cm) | Slender, lance-like silhouette; taper toward tip and base | Derived from [1][3][6] |
| **Basal auricle** | Prominent, well-developed acroscopic lobe | Upward/forward-pointing "sword-hilt" ear on upper margin facing frond apex; base ± cuneate/inequilateral | FNA (eFloras); Wikipedia [1][7] |
| **Margin serration** | Serrulate-spiny with ascending teeth | Forward-pointing bristle-tipped teeth; abaxial microscales contorted | FNA (eFloras); Burke Herbarium [1][5] |

### Optical & Shader Notes
- **Surface & Cuticle:** Glossy evergreen adaxial cuticle drives directional specular highlight (Fresnel air–cuticle interface; typical plant cuticle refractive index $n \approx 1.4\text{–}1.5$, $F_0 \approx 0.028\text{–}0.04$ from Woolley 1971 / PROSPECT class values) [8][9][10].
- **Visible vs. NIR:** Strong chlorophyll absorption keeps visible PAR (400–700 nm) reflectance low with a small green peak near 550 nm; low visible transmittance maximizes photon capture in deep-shade understory; sharp rise in NIR (700–1300 nm) from internal mesophyll scattering [11][12].
- **Sun vs. Shade Plasticity:** Sun fronds have lower surface area and higher LMA (thicker blades); shade fronds are larger, flatter, and more strictly planar [13][5].
- **Stipe Scales:** Papery reddish-brown scales break up specular sheen on the stipe/rachis, raising diffuse roughness and local warm-brown albedo relative to green pinnae [14].

---

## 2. *Thuja plicata* (Western Redcedar Boughs & Sprays)

### Morphology & Spray Geometry
| Parameter | Reported Value / Range | Notes & Diagnostic Geometry | Source |
| :--- | :--- | :--- | :--- |
| **Secondary spray size** | 15–50 cm long × 5–15 cm wide | Flattened, frond-like, pinnately branched sprays | KPU; Trees & Shrubs Online [15][16] |
| **Ultimate branchlet width** | ~1.5–2.0 mm (1/16–1/12 in.) | Heavily flattened horizontally; braided 2D look | Trees & Shrubs Online [16] |
| **Scale-leaf arrangement** | Opposite, decussate (90° alternating pairs) | Tightly appressed 4-ranked rows; dimorphic (flat facial + keeled/folded lateral) | FNA (eFloras); Wikipedia; NRCan [17][18][19] |
| **Scale-leaf dimensions** | 1–4(–6) mm long × 1–2 mm wide | Vigorous leader shoots larger/lanceolate, up to 12–15 mm long | FNA (eFloras); Wikipedia; NRCan [17][18][19] |
| **Branching habit** | Horizontal/arching main boughs; pendent sprays | Acute pinnate lateral divergence in a plane; curtain-like drooping tips shed rain/snow; occasional upturned "J-shape" tips | FNA (eFloras); Trees & Shrubs Online; Dendrology [16][17][20] |
| **Color & stomatal bands** | Glossy bright-to-yellowish green adaxial; white butterfly-shaped abaxial stomatal bands | Abaxial glands obscure/absent; inner foliage browns/drops in clumps in autumn ("cedar flagging") | FNA (eFloras); Burke Herbarium; TreesPNW [17][21][22] |
| **Seed cones (optional)** | 10–14 mm; 2–3 pairs fertile scales | Small upright clusters with deltate sub-terminal projection | FNA (eFloras) [17] |

### Optical & Shader Notes
- **Visible Reflectance:** Low visible (400–700 nm) reflectance, typically **<10–15%** with peak near **550 nm** [23]; winter/cold stress induces red carotenoids (e.g., rhodoxanthin), depressing green-to-red transition reflectance (bronzing) [24].
- **Multiple Scattering & Low Albedo:** Tightly overlapping scale-leaf packs trap transmitted photons across stacked branchlets, yielding low stand/bough albedo relative to broadleaf trees while maintaining high NIR scattering [25][26].
- **Specular / Wax & Sun-Shade:** Adaxial cuticular wax layer yields localized specular sheen ($n \approx 1.4\text{–}1.5$ class bound) [8][9][25]; **abaxial stomatal bands** require paler, matte, slightly desaturated cyan-white underside shading for realistic upward-looking/backlit spray views [17][21]. Shade sprays are flatter and more horizontal; sun sprays are more rounded, overlapping, and upturned [27][28].

---

## 3. *Gaultheria shallon* (Salal)

### Morphology & Shrub Architecture
| Parameter | Reported Value / Range | Notes & Diagnostic Geometry | Source |
| :--- | :--- | :--- | :--- |
| **Leaf length** | 5–10 cm (range 3–13 cm) | Alternate arrangement along spreading/erect woody stems | KPU; Jepson eFlora [29][30] |
| **Leaf width** | 3–7 cm (range 1.5–6.5 cm) | Broadly ovate to oval-elliptic; apex short-acuminate; base rounded/obtuse to slightly cordate | KPU; UBC; NCSU [29][31][32] |
| **Aspect ratio ($L/W$)** | ~1.4:1–1.7:1 (derived) | Broad, sturdy silhouette | Derived from [29][31] |
| **Thickness & texture** | Thick, rigid, coriaceous (leathery) | Sclerophyllous evergreen; curved/cupped blade common in thicket | KPU; Wikipedia [29][33] |
| **SLA (sun vs. shade)** | Sun: **<90 cm²/g**; Shade: **>90 cm²/g** (regional avg ~50–77 cm²/g) | Direct proxy for blade thickness & mesophyll density plasticity | Smith 1991 (via TRU); regional data [34][35] |
| **Margin & venation** | Finely, sharply serrulate with minute bristly teeth | Pinnate venation with prominent arching (arcuate) secondary veins | KPU; VT Dendrology [29][36] |
| **Petiole length** | <1 cm (3–10 mm) | Short, stout, often glandular-pubescent | KPU; UBC [29][31] |
| **Stem & twig geometry** | Woody, distinct **zig-zag** deflection at each node | Young twigs bright green → reddish / salmon-pink with fine glandular hairs; mature bark gray-brown to reddish-brown, scaly/shredding | KPU; VT Dendrology; Wildflower.org [29][36][37] |

### Optical & Shader Notes
- **Waxy Cuticle & High Specular Gloss:** Upper (adaxial) epidermis carries a thick, hydrophobic cutin + epicuticular wax layer ($n \approx 1.48\text{–}1.53$, air–cuticle interface) generating strong, polarized, non-Lambertian specular reflection at grazing angles [38][39][40].
- **Visible vs. NIR:** Low visible reflectance (~**5–10%**, slight green peak ~**550 nm**), though thick glossy cuticle slightly lifts baseline reflectance vs. thin shade leaves; sharp red-edge (700–750 nm); high NIR (~**40–50%+**) driven by dense palisade/spongy mesophyll interfaces [39][41][42].
- **Bicolored Asymmetry:** *Adaxial* = lustrous dark green (low roughness, clearcoat-like epicuticular wax, subtle winter bronze/reddish tint); *abaxial* = paler, matte, visibly rougher green [32][33][37]. Very low visible transmittance due to thick, chloroplast-dense mesophyll [39].

---

## 4. PNW Bryophyte Moss Mats (*Kindbergia oregana* & *Isothecium myosuroides* / *I. stoloniferum*)

### Shoot & Mat Morphology
| Feature | *Kindbergia oregana* (Oregon Beaked Moss) | *Isothecium myosuroides* / *I. stoloniferum* (Mouse-Tail Moss) | Source |
| :--- | :--- | :--- | :--- |
| **Primary / main shoot length** | **10–25(–45) cm** creeping primary stems | Secondary upright/arching stems **2–4 cm** (*I. myosuroides*) to **2–9 cm** (*I. stoloniferum*); trailing flagelliform branches to **5 cm** | FNA Vol. 28; MT Field Guide [43][44][45] |
| **Branching habit** | Regularly **pinnate to bipinnate**, flattened (complanate), fern-like; simple branches **6–10(–12) mm** tapering toward tip | Irregularly branched, **sub-dendroid (shrubby/tufted)** with tapering, curved "mouse-tail" tips & pendent shoots | FNA Vol. 28; UBC; 10,000 Things PNW [43][46][47] |
| **Stem leaves** | **1.2–2.2 × 0.8–1.2(–1.6) mm**; broadly deltoid, strongly **squarrose** (~90° spread/reflexed) | ~1–2 mm; broadly triangular/deltoid, toothed or nearly entire, dark/opaque alar regions | FNA Vol. 28; MT Field Guide; 10,000 Things PNW [43][44][47] |
| **Branch leaves** | **1–2 × 0.7–0.9(–1.2) mm**; plicate, smaller & more appressed | Smaller, ovate-lanceolate to lanceolate, appressed to slightly spreading, sharply toothed | FNA Vol. 28; MT Field Guide; UBC [43][44][46] |
| **Mat depth & silhouette fuzziness** | Sprawling, feathery, spongy carpet (thin veneer to several cm deep; reference feathermosses reach 4–15 cm) | Plush, glossy 3D shrubby tufts/drapes (**several mm to >1 cm** thick) on bark/branches; fuzzy micro-silhouette from projecting 6–12 mm pinnate sprays / flagelliform tendrils | USDA; 10,000 Things PNW; feathermoss ref [47][48][49] |
| **Micro-scale substrate** | Forest floor, humus, rotting logs, conifer bases | Epiphytic on tree trunks, horizontal limbs, logs, shaded rock | UBC; 10,000 Things PNW [46][47] |

### Wet vs. Dry Optical Shift (Ectohydric / Poikilohydric Physics)
Because bryophytes lack true roots and a waterproof cuticle, hydration passively alters both **refractive-index matching** and **micro-geometry** (leaf curling/contraction when dry, swelling/spreading when wet) [50][51][52]:

| Optical Property | Dry State | Wet / Saturated State | Physical Mechanism | Source |
| :--- | :--- | :--- | :--- | :--- |
| **Broadband albedo** | Higher (~**0.15–0.25+**, class ref) | Lower (darkens noticeably) | Air ($n \approx 1.0$) vs. cell wall ($n \approx 1.5$) scattering when dry; water film index-matching reduces scattering & traps photons when wet | Bryophyte/crust optics [51][53][54] |
| **Visible ~550 nm (green peak)** | Elevated baseline; peak flatter/bleached | Depressed broadband, sharper relative green saturation | Liquid water reduces air–wall backscattering so chlorophyll absorption trough (670–680 nm) stands out | Moss spectral refs [55][56][57] |
| **NIR (~800 nm) & SWIR** | Markedly higher reflectance | Suppressed (strong water absorption at 970, 1200, 1450–1940 nm) | Index matching + liquid water vibrational absorption bands | Moss spectral refs [58][59] |
| **CIELAB shift ($L^*, a^*, b^*$)** | Higher $L^*$ (brighter), $a^*$ drifts neutral/positive, higher yellow-brown/grayish shift | Substantial **drop in $L^*$** (darker), more negative $a^*$ (deeper vibrant green) | Loss of air-filled light-scattering cavities reveals chlorophyll pigment | Bryophyte colorimetry [60][57] |
| **Visual hue & micro-relief** | Pale yellowish-green, gray-green, or golden-brown; curled/tufted, matte | Deep saturated emerald/olive green; swollen, glossy thin-film specular glint | Ectohydric swelling + thin water film Fresnel sheen | Bryophyte refs [50][52][60] |

---

## 5. Quick Parameter Summary for Mesh Bake & Continuum Shader Authors

| Taxon | Primary Silhouette Cue | Key Macro Scale | Adaxial Specular / Roughness | Key Missing Direct Lab Data (Flag as Proxy) |
| :--- | :--- | :--- | :--- | :--- |
| **Sword Fern** | Arching vase + lance pinnae w/ forward basal auricle & serrulate teeth | Frond 0.5–1.8 m; 35–70 pinna pairs (2–8 cm typical) | Glossy wax ($n \approx 1.4\text{–}1.5$); matte brown stipe scales | Exact species BRDF roughness & % reflectance curve |
| **Western Redcedar** | Curtain-drooping flat sprays of 4-ranked braided scales | Spray 15–50 × 5–15 cm; branchlet 1.5–2 mm; scale 1–4 mm | Glossy green top (<15% vis); matte white abaxial stomatal bands | Exact species-specific specular roughness / shoot BRDF |
| **Salal** | Zig-zag reddish twigs + cupped broad-ovate leathery glossy leaves | Leaf 5–10 × 3–7 cm; petiole <1 cm; SLA <90 / >90 cm²/g | High wax gloss ($n \approx 1.48\text{–}1.53$); matte paler underside | Exact species thickness in mm & measured goniophotometry |
| **PNW Moss Mats** | *Kindbergia*: feathery pinnate mat; *Isothecium*: tufted 3D drapes w/ tail tips | Shoots 10–45 cm (*K.*) / 2–9 cm (*I.*); leaves 1–2.2 mm; mat 0.5–4+ cm | Matte/fuzzy dry → thin-film wet darkening + higher green saturation | Species-specific wet/dry CIELAB & 400–2500 nm curves for *Kindbergia*/*Isothecium* |

---

## References

1. Flora of North America (eFloras), *Polystichum munitum*: `http://www.efloras.org/` (via [1] vertex redirect: `efloras.org`).
2. Jepson eFlora, University of California Berkeley, *Polystichum munitum*.
3. Montana Field Guide, *Polystichum munitum* (Western Swordfern).
4. E-Flora BC (UBC), *Polystichum munitum*.
5. Burke Herbarium Image Collection, University of Washington, *Polystichum munitum*.
6. Regional PNW keys (Puget Sound / MT Field Guide pinna width context for *P. munitum*).
7. Wikipedia, *Polystichum munitum* (auricle / sword-hilt description).
8. Woolley, J. T. (1971), *Reflectance and Transmittance of Light by Leaves*, Plant Physiology; Jacquemoud & Baret (1990) PROSPECT model.
9. Vanderbilt & Grant (1985), *Plant canopy specular reflectance model*; Bousquet et al., leaf BRDF modeling.
10. ARTMO / leaf optics refractive index documentation ($n \approx 1.4\text{–}1.5$ cuticle/cell wall).
11. CalPoly understory comparative optical study (*P. munitum* / *Dryopteris arguta*, ~550 nm).
12. NIH / PMC leaf optical & PROSPECT canopy absorption/transmittance literature.
13. Sun vs. shade leaf plasticity in *P. munitum* (ResearchGate ecophysiology summary).
14. *P. munitum* stipe/rachis papery brown scales (FNA / Burke Herbarium).
15. Kwantlen Polytechnic University (KPU) Plant Database, *Thuja plicata*.
16. Trees and Shrubs Online, *Thuja plicata* (ultimate branchlet width 1/16–1/12 in.).
17. Flora of North America (eFloras), *Thuja plicata* & genus *Thuja*.
18. Wikipedia, *Thuja plicata*.
19. Natural Resources Canada (NRCan), *Thuja plicata* (western redcedar).
20. Virginia Tech / Dendrology.org, *Thuja plicata*.
21. Burke Herbarium Image Collection, *Thuja plicata* (white stomatal bands).
22. TreesPNW, *Thuja plicata* ("cedar flagging" / autumn inner foliage drop).
23. Northwestern conifer foliar hemispherical reflectance studies (ResearchGate; green ~550 nm <10–15%).
24. Oxford Academic, winter carotenoid (rhodoxanthin) optical effects in *Thuja plicata*.
25. Frontiers / MDPI leaf cuticle & conifer optical properties literature.
26. Canopy multiple scattering & low conifer albedo (ecophysiology overview).
27. World Agroforestry, *Thuja plicata* sun vs. shade foliage sprays.
28. PDX / BC Gov tree guides, *Thuja plicata* arching/drooping habit.
29. KPU Plant Database, *Gaultheria shallon*.
30. Jepson eFlora, *Gaultheria shallon*.
31. E-Flora BC (UBC), *Gaultheria shallon*.
32. NC State Extension, *Gaultheria shallon*.
33. Wikipedia, *Gaultheria shallon*.
34. Smith (1991) via Thompson Rivers University (TRU), *G. shallon* sun/shade SLA (<90 vs. >90 cm²/g).
35. Regional PNW understory SLA baseline compilation (Scribd summary; ~50–77 cm²/g).
36. Virginia Tech Dendrology, *Gaultheria shallon* (zig-zag twigs, arcuate venation).
37. Lady Bird Johnson Wildflower Center, *Gaultheria shallon* (winter bronze tint, twig colors).
38. UNH / sclerophyllous leaf optics literature (cuticle structure & NIR scattering).
39. LifeLib / leaf optics specular & Fresnel reflection references ($n \approx 1.48\text{–}1.53$).
40. GitHub / PROSPECT radiative transfer documentation (specular vs. diffuse separation).
41. NIH / PMC spectral reflectance curves (400–700 nm, red edge 700–750 nm).
42. ResearchGate, thick mesophyll NIR scattering studies.
43. Flora of North America Vol. 28 (eFloras), *Kindbergia oregana*.
44. Montana Field Guide, *Kindbergia oregana* & *Isothecium myosuroides*.
45. Flora of North America (eFloras), *Isothecium stoloniferum*.
46. UBC Bryophytes, *Kindbergia oregana* & *Isothecium stoloniferum*.
47. 10,000 Things of the Pacific Northwest, *Kindbergia oregana* & *Isothecium stoloniferum*.
48. USDA Forest Service, *Kindbergia oregana* forest-floor mat ecology.
49. Feathermoss mat depth reference (*Hylocomium*/*Rhytidiadelphus* 4–15 cm, NIH/PMC).
50. NIH / PMC poikilohydric bryophyte reflectance & hydration literature.
51. Michigan Tech (MTU) bryophyte desiccation/scattering optics (air vs. cellulose refractive index).
52. MDPI ectohydric feather moss morphology & moisture optics.
53. USPTO / bryophyte & crust wet-darkening albedo mechanism.
54. BioOne, subarctic/boreal moss & lichen mat albedo (~0.15–0.25+ dry).
55. Semantic Scholar, bryophyte green peak (~550 nm) & NIR/SWIR water absorption.
56. Masaryk University / MDPI cryptogam reflectance at ~550 nm.
57. Reading / Aberystwyth bryophyte spectral reflectance & dry scattering studies.
58. ResearchGate, feather moss (*Hylocomium splendens*, *Pleurozium schreberi*) wet vs. dry reflectance.
59. NIH / PMC water absorption bands (970, 1200, 1450–1940 nm) in mosses.
60. Bryophyte dry vs. wet color shift (pale/gray/golden-brown vs. dark green; CIELAB $L^*, a^*, b^*$ trend).
