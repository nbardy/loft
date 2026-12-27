# Epoch 2 Adversarial Visual & Ship-Gate Audit (Live Apple M4 Metal)

**Auditor Role:** Independent Senior Graphics & Look-Dev Ship-Gate Auditor  
**Audit Date:** 2026-12-27  
**Platform / Evidence:** Live Apple M4 Metal renders (`epoch_2/`) directly inspected at high resolution side-by-side against Epoch 1 live Metal renders (`A02`, `C02`, `D02`) and reference art (`tauriel_portrait.png`). Did **not** read any competing Epoch 2 audit doc before scoring.  
**Calibration Ruler (Zero Grade Inflation):**
- `10.0/10` — Indistinguishable from a photograph
- `9.0/10` — AAA *MetaHuman* / *Hellblade II* / Weta real-time close-up
- `8.0/10` — Shippable current-gen AAA close-up (*GoW Ragnarök*, *TLOU Part II*, *Cyberpunk 2077* hero)
- `7.0/10` — Solid AA environment / hard-surface prop (coherent design, clear stylistic/material ceiling)
- `6.0/10` — Early-PS4 / strong sculpted maquette or indie hero (believable form/light, clear CG tells)
- `5.0/10` — PS3 / character-creator NPC or broken groom/shadow seam (instant uncanniness)
- `4.0/10` — Broken likeness, clone grid, missing reference fidelity, or glaringly synthetic asset

> **Calibration Transparency Note:** Epoch 1 Opus baselines (Roster `6.8/10`, D02 `6.7/10`, Wave C3 2.5D Rhino `7.8/10`) appear **~0.7–1.4 points inflated** relative to a strict `9.0 = Hellblade II` bar. To prevent confusing a stricter ruler with visual regression, the table below reports **both** (a) the uninflated **Epoch 2 Absolute Score (`9.0 = Hellblade II`)** and (b) the **Verified E1→E2 Pixel Delta** judged strictly by side-by-side inspection of Epoch 1 vs Epoch 2 renders.

> **Contention Note:** All 7 `V01_m13_live_roster/metal/*_profile.json` traces record `"contended": true`. Timings below are the measured live M4 values supplied/recorded for this audit and must be re-run uncontended before locking ship-gate perf regressions.

---

## 1. Per-Asset Score Table (Live Metal Epoch 2 vs Epoch 1)

### A. Character Roster (`V01_m13_live_roster` + `R01_within_group_population`)

| Asset | E1 Opus Baseline (Live Metal) | E2 Strict Score (`9.0 = Hellblade II`) | Verified E1→E2 Pixel Delta | Live M4 Frame Time (min/med/max ms) | Dominant Pass / Key Pixel Verdict |
|---|---:|---:|---:|---|---|
| [m13_elba.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_2/V01_m13_live_roster/metal/m13_elba.webp) | 7.5 | **6.2** | `+0.1` (flat) | `30.46 / 35.60 ms` (`groom_resolve` 20.27, `shade_vis` 10.76) | Softer brown curls replace A02 glitter spikes; **same** waxy orange-peel skin, razor-edge temple hairline cap, stark-white goatee glare, flat salmon lips, blown-out `#FFF` t-shirt, harsh royal-blue backdrop. |
| [m13_mordor.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_2/V01_m13_live_roster/metal/m13_mordor.webp) | 6.6 *(C02: 7.0)* | **5.6** | `-0.1` vs A02 | `14.15 / 16.19 ms` (`shade_vis` 10.56, `light_sum` 6.74, `groom_resolve` 2.76) | Armor collar speckle holes **fixed** (`+`), **but** hair degraded to two floating rusty wisps behind an egg-bald dome (`-`); skin is cleaner/less broken up than C02; cartoonish flat paddle ears, glued-on leather X-straps. |
| [m13_uruk.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_2/V01_m13_live_roster/metal/m13_uruk.webp) | 7.0 | **5.4** | `0.0` (flat) | `27.92 / 32.90 ms` (`groom_resolve` 19.26, `shade_vis` 10.23) | Armor collar speckles **fixed** (`+`) & softer top brush (`+`), **offset** by side-locks collapsing into **stiff opaque cardboard strips** (`-`); ketchup-red sponge skin, flat MS-Paint whiteout handprint, clean peg fangs, blurry mud-dot bokeh. |
| [m13_fair.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_2/V01_m13_live_roster/metal/m13_fair.webp) | 6.5 | **5.3** | `+0.2` (mixed) | `26.65 / 29.40 ms` (`groom_resolve` 18.65, `shade_vis` 7.38) | **Major hair-direction win** vs A02 porcupine spikes (`+`), **severely undercut** by pitch-black temple shadow void, barcode comb-tooth fringe, vanished/smudged jaw stubble, doughy Play-Doh jaw, foam navy blazer. |
| [m13_heroine.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_2/V01_m13_live_roster/metal/m13_heroine.webp) | 6.2 | **5.0** | **`+0.5`** (best roster jump) | `58.86 / 64.96 ms` (**`groom_resolve` 47.25**, `shade_vis` 11.66) | **Huge silhouette upgrade** from A02 Halloween wire-bush to hanging blonde hair (`+`), **capped hard** by solid mustard bald-dome crown seam w/ hard vertical split, dithered neck shadow noodles, shoulder alpha holes, puffy double chin, & **65 ms stall**. |
| [m13_troll.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_2/V01_m13_live_roster/metal/m13_troll.webp) | 6.4 *(C02: 7.0)* | **4.6** | **`-0.2`** (regressed feel) | `10.29 / 10.77 / 11.50 ms` (`shade_vis` 8.62, no groom) | Skin cracks became **more regular brick-grid Voronoi** across chest & face than A02/C02; baby-blue glazed ceramic toy aesthetic, boxy fridge shoulders, smooth egg cranium, zero anatomical mass/grime. |
| [m13_silvan_elf.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_2/V01_m13_live_roster/metal/m13_silvan_elf.webp) | — *(NEW)* | **4.0** | NEW (fails ref) | `50.63 / 55.35 ms` (**`groom_resolve` 37.30**, `shade_vis` 12.14) | vs [tauriel_portrait.png](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/references/elf/tauriel_portrait.png): **copy-pasted Heroine puffy face + double chin + navy foam blazer** with rubber cone ears, identical bald-dome crown cap, one-sided broomstick ponytail, black mouth-corner pinholes, zero Elven likeness. |
| [pop_roar.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_2/R01_within_group_population/metal/pop_roar.webp) | — *(NEW)* | **4.4** | NEW (low diversity) | `3.44 / 3.55 / 4.04 ms` (individual `1024²`) | Fast & zero-flip geometry guarantee is real, **visually** reads as **16 clones wearing recolor masks** (identical eyes/nose/mouth/roar), spray-painted buzz-cut caps, goblin bat-ears, chin-poking peg tusks, nuclear-red/bleached-white tints. |

**Roster Rollups:**
- **6-Hero M13 Roster (Elba, Fair, Heroine, Mordor, Uruk, Troll — exact E1 match):** **`5.4/10`** strict (E1 Opus: `6.8/10`; **verified E1→E2 pixel delta: `+0.1`**, effectively flat on the old scale ≈ `~6.9/10`).
- **5-Hero Humanoid/Orc Subset (excl. Troll):** **`5.5/10`** strict (E1 Opus: `6.8/10`; verified delta: `+0.1`).
- **7-Hero Full M13 Roster (incl. Silvan Elf):** **`5.2/10`** strict (dragged down by the Heroine-reskin Elf).

---

### B. 3D Universe (`D03_free_camera_solids` + `D04_closed_volume_head`)

| Asset | E1 Opus Baseline (Live Metal) | E2 Strict Score (`9.0 = Hellblade II`) | Verified E1→E2 Pixel Delta | Live M4 Frame Time (min/med/max ms) | Key Pixel Verdict |
|---|---:|---:|---:|---|---|
| D03 Basalt ([triptych_default.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_2/D03_free_camera_solids/metal/triptych_default.webp)) | 6.6 *(D02 bar-chart)* | **7.2** | **`+0.8`** (strong leap) | Shared 4-solid `1536×1024`: **`9.73 / 10.83 / 11.55 ms`** | Natural clustered Giant's-Causeway basalt, oblique fractured crowns, diagonal cooling joints, grounded rubble scree. Needs macro moss/damp gradient, softened chipped bevels, and non-repeating grain. |
| D03 Tree ([triptych_default.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_2/D03_free_camera_solids/metal/triptych_default.webp)) | 6.9 *(D02 stumps)* | **6.8** | **`+0.5`** (silhouette win) | Shared 4-solid `1536×1024`: `9.73 / 10.83 / 11.55 ms` | Real arched roots + forked leaders + tapered dead-branch sprays beat D02's amputated stumps easily; **held back** by glaring concentric bark-junction swirl rings in close-up and symmetric octopus-stool root layout. |
| D03 Intake ([triptych_default.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_2/D03_free_camera_solids/metal/triptych_default.webp)) | 6.7 *(D02 toaster)* | **7.0** | **`+0.8`** (strong leap) | Shared 4-solid `1536×1024`: `9.73 / 10.83 / 11.55 ms` | Huge hard-surface upgrade: hexagonal bezel, angled moving louvers, wing-fins, struts, skid feet, fasteners. Still reads like clean plastic sci-fi toy — needs soot, exhaust scorch, chipped edges, deeper throat bounce. |
| D03 Rhino ([rhino_hero.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_2/D03_free_camera_solids/metal/rhino_hero.webp)) | 7.8 *(C3 2.5D relief)* | **6.6** | *Apples vs oranges* (2.5D → true 3D) | `6.75 / 8.07 / 9.02 ms` (`1024²`) | True free-orbit 3D solid w/ great keratin horns & expressive creased eye at 8 ms; **brutally hurt** by floating armadillo-egg torso truncation, jagged triangular mantle-plate intersection holes, smiling rubber lip, uniform Voronoi hide. |
| D04 Head ([d04_3q.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_2/D04_closed_volume_head/metal/d04_3q.webp), [d04_profile.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_2/D04_closed_volume_head/metal/d04_profile.webp)) | 4.5 *(C3 flat slab)* | **5.9** | **`+1.9` to `+2.1`** (massive leap) | **`4.13 / 4.62 / 5.32 ms`** (`1024²`) | Watertight 360° analytic volume (713 balls, 101 KB, zero mesh/tex) w/ cleaner cranial/jaw proportions than Fair/Heroine/Elf, real nostrils, oral cavity, teeth, helix ear & eye sockets. Hurt by marble tragus & nostril-wing ball seams, dark ink-lined lips, bald mannequin smoothness, flat guillotine base cut. |

**3D Universe Rollups:**
- **D03 D02-Matched 3-Solid Triptych (Basalt, Tree, Intake):** **`7.0/10`** strict (E1 D02: `6.7/10`; **verified E1→E2 pixel delta: `≈ +0.7`**, which would read `~7.4/10` on Opus's looser E1 scale!).
- **D03 4-Solid Full Triptych (incl. True-3D Rhino):** **`6.9/10`** strict.
- **Full Epoch 2 3D Universe (all 5 solids incl. D04 Head):** **`6.7/10`** strict (replacing a `4.5` flat slab with a `5.9` full 360° closed human head at `4.62 ms`).

---

## 2. Verified Real Visual Breakthroughs on Live Metal Pixels

1. **Sub-12 ms Free-Orbit Multi-Solid 3D Rendering (`D03` + `D04`):** Four simultaneous analytic 3D solids + close-up crops render in **`9.73–11.55 ms` at `1536×1024`**, the true-3D Rhino in **`8.07 ms`**, and the watertight closed-volume human head (`D04`, 713 power-cell balls / 1,931 BVH nodes, **101 KB**, zero mesh/textures) in **`4.62 ms` (216 fps!)** on Apple M4 Metal. This is genuine architectural escape velocity.
2. **D03 Solid Design Leap Over D02 (`+0.5` to `+0.8` verified visually across all 3 legacy solids):** Natural fractured basalt clusters + rubble scree replaced bar-chart prisms; real arched roots + fine forked canopy sprays replaced amputated stumps; a finned chamfered mechanical intake with moving louvers and skid struts replaced a white toaster box.
3. **Watertight 360° Craniofacial Volume (`D04` vs `4.5` Skin Slab):** Both `d04_3q.webp` and pure 90° `d04_profile.webp` deliver believable human skull/jaw/neck proportions, recessed dark nostrils, open parted lips showing upper/lower teeth, carved ear helix/concha, and recessed irises — **cleaner base anatomy than Heroine, Silvan Elf, or Fair**.
4. **Directional Ordered Hair Flow on `Fair` & `Heroine`:** Eliminating A02's exploding black porcupine spikes (`Fair`) and Halloween wire-bush (`Heroine`) in favor of combed-back brown hair and hanging blonde strands proves the dual-scatter hair shader *can* read like human hair once strand direction and cohesion behave.
5. **Armor Collar Speckle Elimination (`Mordor` & `Uruk`):** The jagged black z-fighting/dropout speckles ringing the iron collar and rivets in Epoch 1 `A02` are completely gone in `V01`.
6. **Zero-Flip Extreme Pose Stability at `3.55 ms` (`R01`):** While visually repetitive, all 16 full-roar portraits maintain clean open oral cavities, non-inverted cheek/brow folds, and intact eye lids at 280 fps individual live Metal cost.

---

## 3. Top 6 Merciless Visual & Architectural Blockers to `8.5+/10`

1. **`groom_resolve` Perf Catastrophe + Broken Bald-Dome Crown Architecture**  
   Per [m13_heroine_profile.json](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_2/V01_m13_live_roster/metal/m13_heroine_profile.json) and [m13_silvan_elf_profile.json](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_2/V01_m13_live_roster/metal/m13_silvan_elf_profile.json), `groom_resolve` (`1,611` WGSL lines, `max_loop_depth: 3`, **`149` branches**, `34` storage loads) eats **`47.25 ms` on Heroine (73% of the 65 ms frame!)**, **`37.30 ms` on Elf**, **`20.27 ms` on Elba**, **`19.26 ms` on Uruk**, and **`18.65 ms` on Fair**. Visually, the same groom stack causes the giant **solid painted bald-dome helmet cap with a vertical split seam** (Heroine, Elf), **pitch-black right-temple void** (Fair), **barcode comb-tooth fringes**, **dithered moiré neck shadow noodles** (Heroine), **opaque cardboard side-locks** (Uruk), and **floating rust wisps** (Mordor).
2. **Copy-Pasted Base Anatomy, Shared Foam Wardrobe & Total Likeness Failure**  
   `m13_silvan_elf.webp` is visibly `m13_heroine`'s bloated double-chinned face in the identical rounded-lapel navy foam blazer with cone ears — failing `tauriel_portrait.png` on facial structure, slender neck, braids, ears, costume, and mood. `R01 pop_roar.webp` shows 16 nearly identical faces differentiated mainly by skin dye, bat-ears, spray-painted buzz-cuts, and chin-poking peg tusks. `Mordor`/`Uruk` share the same riveted chestplate with zero-thickness painted brown leather X-straps. `Troll` is a boxy fridge-shouldered egg statue. Shaders cannot rescue wrong proportions and reskinned templates.
3. **Isotropic Global Procedural Noise ("Voronoi Crackle & Orange-Peel Syndrome")**  
   `Troll` wraps an entire body in uniform baby-blue brick-grid Voronoi cracks ignoring muscle/joint anatomy. `Rhino` blankets snout, ears, cheeks, and plates with uniform pebble-Voronoi depth. `Elba` stamps isotropic orange-peel bump across the forehead. `Uruk` paints uniform red sponge mottling + a flat MS-Paint whiteout handprint lacking crackle/pore fade. `D03 Tree` shows concentric UV/mapping bullseye swirl rings around root junctions. Zero directional tension, cavity grime, wear masks, or micro-to-macro scale breakup.
4. **Dead Eyes, Clay Lips, Missing Micro-Wetness & Zero Subsurface Ear Translucency**  
   The fastest uncanny-valley giveaway across every portrait: flat matte Play-Doh lips lacking vertical creases or inner wet sheen (plus Borderlands-style dark ink outlines on `D04` and black mouth-corner pixel pinholes on `Silvan Elf`); eyes missing lacrimal caruncle, tear meniscus glint, lower lashes, cornea depth, and soft upper-lid shadow; opaque wax ears with zero red cartilage backlight; dry peg-teeth and gums with zero saliva sheen in roaring creatures.
5. **Monolithic `shade_visible` Uber-Shader + Unfused `light_step_0..15` + Bad Backdrops/Cloth**  
   `shade_visible` has grown to **`3,139` WGSL lines / `3,704` ALU ops / `114` transcendentals / `140` storage loads / `119` branches / `409` call sites**, consuming **`7.4–12.1 ms` alone** — leaving almost zero frame headroom before hair! Another **`2.3–6.7 ms`** burns across **16 separate `light_step_0..15` dispatches** (all traces marked `contended: true`). Visually, cloth has zero weave/fuzz/stitching (blown-out `#FFFFFF` shirt on Elba, foam lapels on Fair/Heroine/Elf), paired with jarring backdrops (royal-blue Windows gradient on Elba, stretched mud-dot bokeh on Uruk).
6. **Visible Primitive/CSG Seams & Bust Truncations on the True-3D Track (`D03 Rhino`, `D04 Head`)**  
   `D04` leaks spherical ball-primitive seams as a round **marble tragus** and **bulbous nostril-wing balls**, dark lip-border ink lines, and a flat guillotine base cut. `D03 Rhino` abruptly ends as a **floating armadillo egg** with **jagged triangular intersection holes** where thin mantle plates collide, plus a cartoonish smiling rubber-pipe lip.

---

## 4. Top 5 High-Impact Creative & Architectural Swings for Epoch 3

*Zero micro-math theatre — only swings capable of moving live M4 pixels by **`+1.0` to `+2.0/10`** and restoring **sub-16 ms** frame times.*

1. **Replace Brute-Force `groom_resolve` with a 2-Tier Volumetric Hair System (`≤ 5 ms` Target + Zero Bald Dome)**  
   Retire the `47 ms` 149-branch strand-list traversal. Combine (a) **authored macro hair-clump shell/ribbon volume** (real braids/waves for Elf, coiled clusters for Elba, pompadour volume for Fair, matted dreads for Uruk) + (b) **outer translucent strand/card halo lit by a deep-opacity/transmittance shadow buffer** + (c) **soft melanin scalp-part map & follicle-density alpha fade** (permanently killing the painted crown helmet seam, barcode fringe, and Fair's pitch-black temple void).
2. **Ship ONE Reference-Locked `8.0+/10` Hero Portrait Before Touching 7 Roster Clones**  
   Stop spreading effort thinly across 7 mid portraits. Dedicate one flagship lane to **Silvan Elf (matched to [tauriel_portrait.png](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/references/elf/tauriel_portrait.png))** OR **Elba**: bespoke refined bone structure (no copy-pasted Heroine head/blazer!), layered woven wool/leather or ribbed cotton wardrobe with stitching & fuzz, dedicated **eye/tear-meniscus/eyelash/glossy-lip/ear-SSS** material pass, and a cinematic dark rim-lit studio rig (retire the royal-blue gradient and mud-dot bokeh). Only fork shared modules once one portrait passes a ruthless side-by-side ship gate.
3. **Replace Global Voronoi/Noise With Anatomy- & Wear-Aligned Rest-Space Material Charts (`stdlib/`)**  
   Humans get directional Langer-line pores (nose/cheek/forehead), hemoglobin/melanin breakup, and vellus peach-fuzz. Creatures get asymmetric muscle-flow roughness, cavity ash/dried mud, flaking pore-modulated war paint on Uruk, wet saliva/gums, and organic non-grid Troll hide. `D03` solids get dampness/moss gradients + chipped edge bevels (Basalt), flow-aligned bark plates eliminating junction swirl rings (Tree), and exhaust soot/oil/edge-chipping/dark cavity bounce (Intake).
4. **Promote `D04` (`4.62 ms`) to the Flagship Human Track & Close `D03 Rhino`'s Truncation/Plate Holes**  
   `D04` is the highest-leverage architecture in the campaign. Smooth the C¹ blends around the tragus/alar-wings/lips (eliminating marble balls and dark ink borders), extend into a clothed shoulder bust (killing the guillotine cut), and mount the new Epoch 3 Tier-2 hair + eye/lip/pore shaders to achieve a **true 360° watertight hero human under `~12 ms` on Apple M4**. On `D03 Rhino`, give the overlapping mantle plates chamfered thickness with zero triangular holes, replace the floating egg truncation with a grounded shoulder bust, replace the cartoon smile lip, and swap uniform Voronoi for directional weathered hide + dried crease mud.
5. **Real Shape-Space Diversity in `R01` + Break Up `shade_visible` & `light_step_0..15`**  
   Expand `R01`'s certified identity subspace to genuine **craniomaxillofacial diversity** (jaw/brow/nose/orbit/cheekbone/age archetypes) and root-seated tusks + volumetric hair archetypes instead of dye-swapped roaring clones. Concurrently, split the **`3,139`-line `shade_visible` uber-shader** into compact material-specialized passes and fuse the **16 separate `light_step_*` dispatches** so every hero (including haired humans) fits cleanly inside **`≤ 16.6 ms` uncontended** on Apple M4 Metal (`contended: false`).
