# Epoch 3 Independent Adversarial Visual & Ship-Gate Audit

**Auditor Role:** Independent Adversarial Visual Ship-Gate Auditor  
**Audit Date:** 2026-12-27  
**Platform & Evidence:** Direct high-resolution visual inspection (`read_file`, `MediaResolution=high`) of **24 renders/proof plates** — live Apple M4 Metal renders (`W01`, `W02`, `K01`, `V02`, `M01–M04`, `B04–B06`), reference art (`tauriel_portrait.png`), and CPU proof plates (`M01–M04`, `E03`, `E04`) — cross-referenced against exact `epoch_3/*/metal/*profile*.json` hardware timings and [EPOCH2_ADVERSARIAL_VISUAL_AUDIT.md](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_2/audit/EPOCH2_ADVERSARIAL_VISUAL_AUDIT.md).  
**Zero-Inflation Anchor Scale:**
- **`10.0`** — Indistinguishable photograph / feature-film VFX close-up
- **`9.0`** — *Hellblade II* / *MetaHuman* AAA real-time close-up
- **`7.5`** — Strong AA/AAA stylized or real-time game still
- **`6.0`** — Clearly CG / plastic / structural defects visible
- **`<= 5.0`** — Broken / ghoulish / uncanny

> **Contention & Proof-Type Transparency:** Live Metal profiles verify **`contended: false`** on only **`K01`**, **`M03`**, and **`V02`**. All other live Metal profiles (`W01`, `W02`, `M01`, `M02`, `M04`, `B04`, `B05`, `B06`) ran with **`contended: true`**. `E03` and `E04` are CPU multi-angle proofs only (no live Metal image yet). Proof plates `m01_mesoscale_proof.webp`, `m02_cheek_return_proof.webp`, `m03_lid_contact_proof.webp`, and `m04_oral_alar_proof.webp` carry CPU replay labels; `M01`, `M03`, and `M04` were also inspected directly on live Metal `.webp` frames.

---

## 1. Brutally Honest 0–10 Scorecard (Epoch 2 vs Epoch 3)

| Track | Asset(s) Inspected | E2 Strict Baseline | **E3 Score** | **Delta** | Live M4 Metal Timing (`p50 / p95`, Res, Contention) | Verdict |
|---|---|---:|---:|---:|---|---|
| **Unified Worlds** | [W01](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/W01_basalt_pass_torch_world/metal/hero.webp) (`hero`, `crossing`, `reverse`) | `6.5` *(avg: D03 Basalt `7.2`, D03 Rhino `6.6`, Mordor `5.6`)* | **5.8** | **`-0.7`** *(vs isolated E2 pieces; NEW unified dynamic scene)* | `6.25 / 9.41 ms` (`1536×1024`, contended) | **FIX-FIRST** (light/crossing works; Orc hair/armor, wall-head rhino & block canyon drag hard) |
| **Unified Worlds** | [W02](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/W02_mech_deck_world/metal/hero.webp) (`hero`, `truck`) | `7.0` *(D03 Intake only)* | **6.6** | **`-0.4`** *(vs isolated prop; strongest unified E3 mood)* | `7.14 / 8.14 ms` (`1536×1024`, contended) | **FIX-FIRST** (great hand-shadow & lighting mood; toy proportions, wood-grain chest & sparse deck) |
| **Unified Worlds** | [K01](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/K01_walking_armored_rhino/metal/hero.webp) (`hero`, `rear`) | `6.6` *(D03 Rhino)* | **6.8** | **`+0.2`** | **`4.02 / 4.04 ms`** (`uncontended`, `55.9 KiB`) | **SHIP CANDIDATE** (best 3D asset & perf in E3; fix donut ankles, leg sockets, rump & canyon) |
| **Hero Character** | [V02](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/V02_tauriel_silvan_master/metal/hero.webp) (`hero`, `profile` vs [tauriel_portrait.png](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/references/elf/tauriel_portrait.png)) | `4.0` *(m13_silvan_elf)* | **5.0** | **`+1.0`** | **`4.80 / 5.81 ms`** (`1024²`, `uncontended`) | **FIX-FIRST** (beats Heroine-clone & 55ms stall; still fails nose/chin/eyes/hairline likeness) |
| **Human Mesoscale** | [M01](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/M01_human_mesoscale_continuum_shape/metal/smile.webp) (`proof`, `clay_on`, `smile`) | `5.9` *(D04 Head ref; M01 is GNM carrier)* | **5.8** | **`-0.1`** | `7.09 / 11.39 ms` (`1024²`, contended) | **KEEP & FIX** (`clay_on` planes ~`6.3`; chiseled Joker smile, painted buzzcut & waxy cheeks hurt) |
| **Human Mesoscale** | [M02](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/M02_cheek_return/m02_cheek_return_proof.webp) (`proof` only) | `5.9` *(D04 Head)* | **4.9** | **`-1.0`** | `5.53 / 6.47 ms` (`1024²`, contended) | **HOLD / DE-COUPLE FROM D04** (`1×` beauty unchanged; `4×` leaks cauliflower sphere clusters) |
| **Human Mesoscale** | [M03](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/M03_lid_contact/metal/eye_wet.webp) (`proof`, `eye_wet`) | `5.9` *(D04 Head)* | **5.4** | **`-0.5`** | `5.89 / 10.32 ms` (`1024²`, `uncontended`) | **KEEP IRIS/TEAR, FIX LID/CARUNCLE** (sharp iris & meniscus; vertical cut, barcode brow, clip tears) |
| **Human Mesoscale** | [M04](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/M04_oral_alar/metal/lips_open.webp) (`proof`, `lips_open`) | `5.9` *(D04 Head)* | **4.6** | **`-1.3`** | `5.36 / 5.91 ms` (`1024²`, contended) | **HOLD / REBUILD ORAL CAVITY** (Chiclet teeth in `#000` void + cauliflower nostrils are ghoulish) |
| **Groom Engines** | [B04](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/B04_ribbon_strand_groom/metal/heroine_part_front.webp) (`heroine_part`, `silvan_braid`) | `4.5` *(avg: Heroine `5.0`, Elf `4.0`)* | **5.1** | **`+0.6`** | `6.16 / 7.15 ms` (Heroine), `10.88 / 12.09 ms` (Silvan), contended | **KEEP AS FAST BASE ONLY** (`6–11 ms` vs `55–65 ms` E2!; ramen ribbons & black lip dots remain) |
| **Groom Engines** | [B05](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/B05_directional_volume_groom/metal/elba_coils_front.webp) (`elba_coils`) | `6.2` *(m13_elba)* | **5.8** | **`-0.4`** | `10.45 / 11.76 ms` (`1024²`, contended) | **BACKUP / HYBRID CORE** (good afro mass; brick-stepped hairline, hard sideburn cut, same plastic face) |
| **Groom Engines** | [B06](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/B06_swept_curve_groom/metal/elba_coils_front.webp) (`elba_coils`) | `6.2` *(m13_elba)* | **6.0** | **`-0.2`** | `14.12 / 16.80 ms` (`1024²`, contended) | **VISUAL GROOM WINNER** (finest helical curls & goatee taper; optimize `14.1 ms` & fix scalp band) |
| **Likeness** | [E03](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/E03_skull_cage_likeness/e03_skull_cage_proof.webp) (`proof` — CPU only) | `—` *(NEW multi-angle split)* | **4.4** | *NEW (`-1.0` vs E04)* | *CPU proof only* | **PRUNE** (bone goggle rims, Hemsworth `3.89%` IOD regression, deformed jowl, broken grey teeth) |
| **Likeness** | [E04](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/E04_carved_carrier_likeness/e04_carved_carrier_proof.webp) (`proof` — CPU only) | `—` *(NEW multi-angle split)* | **5.4** | *NEW (`+1.0` vs E03)* | *CPU proof only* | **PROMOTE** (strongest Elba likeness yet; fix serrated nostrils, zipper teeth, lid bar & Hemsworth) |

### Domain Rollups (Strict Zero-Inflation Averages)
- **Unified Worlds (`W01`, `W02`, `K01`):** **`6.4 / 10`** — *Best category of Epoch 3!* All three run at **`4.0–7.1 ms` p50** (well under `12 ms`!).
- **Hero Character (`V02`):** **`5.0 / 10`** — **`+1.0` over Epoch 2 Elf** at **`4.80 ms` uncontended**, still fails reference likeness.
- **Human Mesoscale (`M01–M04`):** **`5.2 / 10`** — Proof-level engineering is real, yet **D04's lumpy hard-union spheres and macro teeth/lid seams** punish close-up inspection.
- **Groom Shoot-Out (`B04–B06`):** **`5.6 / 10`** — Huge speed win (**`6.2–14.1 ms`** vs Epoch 2's **`29–65 ms`**!), with `B06` winning hair fidelity (`6.0`) and `B04` winning speed (`6.16 ms`).
- **Multi-Angle Likeness (`E03` vs `E04`):** **`E04` wins decisively (`5.4` vs `4.4`, `+1.0`)**.

---

## 2. Exact Pixel-Level Defects Holding Each Track Below `8.5–9.0 / 10`

### A. Unified Worlds
1. **`W01` Basalt Pass Torch World (`5.8 / 10`)** — [hero.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/W01_basalt_pass_torch_world/metal/hero.webp), [crossing.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/W01_basalt_pass_torch_world/metal/crossing.webp), [reverse.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/W01_basalt_pass_torch_world/metal/reverse.webp)
   - *What worked:* Dynamic crossing puts flame behind the rhino horn/lip cleanly with consistent warm bounce onto the stone voussoirs, rhino throat, and Orc shoulder across `hero`, `crossing`, and `reverse` at `6.25 ms`.
   - *Defects:*
     - **Orc hair:** Egg-bald pale-gray dome with **two thin dark stringy tufts sprouting behind the ears** (`hero`, `reverse`) — reads like a broken prop wig.
     - **Orc face/hands/armor:** Smooth rubbery grimace with a flat blocky white tooth strip, stiff paddle ears, chunky mitten fingers around the torch shaft (minimal knuckle crease or thumb tension), uniformly blotched cuirass steel, zero-thickness painted brown leather X-straps, stiff roof-shingle skirt tassets flaring with hollow dark gaps (`reverse`), and sharp elbow armor rings.
     - **Rhino placement & anatomy:** Disembodied head emerging horizontally straight through a vertical stone arch wall like a mounted parade trophy above boxy step-cut parapet ledges (no neck-to-shoulder body integration). Uniform pebble-Voronoi hide, gaping black nostril pit, rigid smiling horizontal lip slit, smooth un-grooved horn tip, and hot orange rim highlight glare in `reverse`.
     - **Background columns:** Replaced D03's rich Giant's-Causeway basalt with **giant flat-topped extruded gray rectangular monoliths** floating in uniform cyan fog (zero hexagonal chip detail, scree, or atmospheric layering).

2. **`W02` Mech Deck World (`6.6 / 10`)** — [hero.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/W02_mech_deck_world/metal/hero.webp), [truck.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/W02_mech_deck_world/metal/truck.webp)
   - *What worked:* Best cohesive scene lighting in Epoch 3 — crisp astronaut hand shadow cast directly across the robot chest plate, cool cyan bay-door shafts balancing warm orange boom lamp, glossy floor reflections of robot treads and hazard stripes at `7.14 ms`.
   - *Defects:*
     - **Toy-grade proportions & "wood-grain" metal:** Robot looks like an oversized Pixar/indie cartoon loader (boxy CRT cab, round cyan headlight dots); procedural directional streaks across the off-white chest plate and top cab read like **bleached plywood grain** rather than painted/machined steel.
     - **Astronaut pose/anatomy:** Stiff leaning mannequin stance, oversized bulbous clown-like space boots with weak contact AO in `truck.webp`, thick tubular knee pads, flat dark-amber visor lacking sharp interior deck reflections.
     - **Harsh spotlight cone seam:** Saturated orange beam cuts diagonally straight across the astronaut's chest, collar, and helmet visor with hard straight cone edges and clipped orange hand bloom.
     - **Sparse flat deck & uniform mirror floor:** Repetitive low-detail gray horizontal bay-door slats with flat white snow specks; empty wall lockers lacking conduits, hoses, decals, vents, or oil/scuff roughness variation (floor is uniformly mirror-glossy everywhere).

3. **`K01` Walking Armored Rhino (`6.8 / 10`)** — [hero.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/K01_walking_armored_rhino/metal/hero.webp), [rear.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/K01_walking_armored_rhino/metal/rear.webp)
   - *What worked:* Massive upgrade to a closed 360° walking quadruped with clean chamfered cobalt-blue & bronze-gold armor plates (**zero D03 triangular intersection holes!**), transparent shallow water with submerged cobbles and reflections, at **`4.02 ms` p50 / `4.04 ms` p95 uncontended (`55.9 KiB`)**.
   - *Defects:*
     - **Hard leg-to-torso sockets & barrel torso:** Legs plug straight into dark circular cutouts beneath the rigid pill-shaped carapace (`hero`, `rear`), with zero scapula/shoulder/hip muscle continuity or weight-shift fold compression.
     - **Stacked-donut ankle cuffs:** Every ankle displays 2–3 thick uniform clay torus rings above a stubby domed foot pad — looks like a segmented toy figurine rather than taut rhino hide, joints, and toenails.
     - **Smooth egg rump & cartoon smile:** Exposed rear hindquarters (`rear`) form a balloon dome painted with uniform polygon Voronoi cracking; head retains the curved smiling lip slit and bulbous cheek pads from D03.
     - **Broom-bristle tail tip:** Stiff straight black spikes fanning off the rope end.
     - **Environment tells:** Foreground rocks look like **glossy wet brown eggs / dinner rolls**; foot ripples read as stamped concentric sine rings (no asymmetric walking wake); background canyon cliffs show severe **vertical extrusion banding** and a blurry stairstepped dark shoreline strip.
     - **Uniform Voronoi hide & cloudy armor rust:** Blotchy tan patina ignores plate edges/gravity; identical Voronoi polygon scale covers snout, cheek, rump, and legs.

---

### B. Hero Character & Human Mesoscale (`0.5–18 mm`)
4. **`V02` Tauriel Silvan Master (`5.0 / 10`)** — [hero.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/V02_tauriel_silvan_master/metal/hero.webp), [profile.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/V02_tauriel_silvan_master/metal/profile.webp) vs [tauriel_portrait.png](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/references/elf/tauriel_portrait.png)
   - *What worked:* Genuine leap over Epoch 2's copy-pasted Heroine-in-blazer (`+1.0`), `4.80 ms` uncontended, warm red-orange ear SSS backlight, green tunic silhouette, soft forest bokeh, and delicate nose freckles.
   - *Defects vs reference:*
     - **Catastrophic profile proportions (`profile.webp`):** Large **hooked/bulbous aquiline nose** (vs Evangeline Lilly's refined straight/slightly upturned narrow nose), **heavy thick double-chin/sagging jowl** merging into a thick neck (zero sharp graceful mandibular angle or slender jaw), flat vertical glabella/forehead plane.
     - **Likeness & eye failure (`hero.webp`):** Broad puffy cheeks, pinched downturned squinting eyes with matte olive irises, **zero eyelashes**, zero lash-line darkening, zero bright wet corneal catchlight glint; wide flat salmon lips missing sharp Cupid's bow and inner wet sheen.
     - **Hairline & stray loops:** Sharp flat polygon V-cut widow's peak glued flush onto smooth plastic forehead; **hard step-cut fade edge right above the ear** (`profile.webp` looks like an orange buzzcut seam); chunky twisted braid loops sticking out like **antennae above her eyebrows** (`hero.webp`).
     - **Wardrobe & skin:** Thick molded felt-clay collar with a diagonal polygon facet crease across the lapel (`profile.webp`); matte plastic cheek skin missing micro-pore/peach-fuzz breakup.

5. **`M01` Human Mesoscale Continuum Shape (`5.8 / 10`)** — [m01_mesoscale_proof.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/M01_human_mesoscale_continuum_shape/m01_mesoscale_proof.webp), [clay_on.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/M01_human_mesoscale_continuum_shape/metal/clay_on.webp), [smile.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/M01_human_mesoscale_continuum_shape/metal/smile.webp)
   - *What worked:* **Strongest bare-clay facial planes (`clay_on.webp`) in the campaign** — clean brow overhang, glabella crease, forehead lines, philtrum, nose drop, cheek hollows, and ear helix; real visible OFF→ON lift (`01→02`).
   - *Defects:*
     - **Chiseled Joker/ventriloquist smile corner (`smile.webp`, proof `03`/`06`):** Nasolabial fold is **gouged like a knife trench** terminating sharply outside the mouth corners instead of rolling over soft malar fat volume.
     - **Painted buzzcut cap & stubble (`smile.webp`):** Razor-edged smooth brown cap painted over a bald skull (zero hair silhouette breakup or temple taper); stamped dot-noise jaw stubble with a harsh cheek/neck boundary.
     - **Flat-top skull clipping (`clay_on.webp`, `smile.webp`):** Top crown of head meets the top frame edge as a **flattened horizontal bevel/cut**.
     - **Other tells:** Thin vertical midline crease down the chin (`clay_on.webp`), tiny beady lashless eyes over flat white-grey sclera, waxy orange-peel specular hotspots on cheekbones, thick dry tan-salmon painted lips.

6. **`M02` Cheek Return (`4.9 / 10`)** — [m02_cheek_return_proof.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/M02_cheek_return/m02_cheek_return_proof.webp)
   - *What worked:* Clean cross-section proof (`06 Depth cut`: `0.54 mm` return, `0.43 mm` air gap) at `5.53 ms`.
   - *Defects:*
     - **Severe lumpy D04 hard-union spheres (`01`–`05`):** At `4×` (`Three-quarter`, `Adverse`, `Rake`), the nose tip, nostril wings, and midface break down into **cauliflower/grape-cluster hard-union spheres**; collarbone base (`01 Front`) is a pile of cobblestone blobs.
     - **Imperceptible `1×` delta:** `07 Warm beauty` columns `A (OFF)`, `B (Graph rival)`, and `C (Full overhang)` read identically at portrait distance — bald plastic doll head, wide glossy lashless eyes, flat parted lips.
     - **Proof artifact:** Column `C` row `06 Depth cut` has a stray tilted yellow-white sliver slicing diagonally across the dark blue margin.

7. **`M03` Lid Contact (`5.4 / 10`)** — [m03_lid_contact_proof.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/M03_lid_contact/m03_lid_contact_proof.webp), [eye_wet.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/M03_lid_contact/metal/eye_wet.webp)
   - *What worked:* Crisp radial iris stroma fibers, dark limbal ring, clean corneal specular highlight, and genuinely persuasive `wet=0 → wet=1` tear meniscus line; `5.89 ms` uncontended.
   - *Defects:*
     - **Vertical seam slicing inner canthus (`eye_wet.webp`):** Straight vertical hard edge cutting cleanly between the pink caruncle wedge and white sclera.
     - **Painted barcode eyebrow (`eye_wet.webp`):** Flat diagonal dark dashes smeared directly onto skin with zero hair geometry or specular depth.
     - **Zero eyelashes & rubbery lid shelf:** Smooth beveled clay rims hovering over a recessed dark shadow slot with zero upper/lower lashes; flat grey-brown sclera (no blood vessels, redness gradient, or corner AO); visible faceted polygon/normal patch seams under outer corner and left cheek.
     - **Proof defects:** `01 Bare clay` inherits D04's lumpy cauliflower brow/nose/collarbone blobs; `02`/`03` show stepped horizontal slice shading bands; `05 Moving beauty` exhibits **hard dark shadow cutout tears** (`1.875s`, `3.125s`, `4.375s`).

8. **`M04` Oral & Alar (`4.6 / 10`)** — [m04_oral_alar_proof.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/M04_oral_alar/m04_oral_alar_proof.webp), [lips_open.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/M04_oral_alar/metal/lips_open.webp)
   - *What worked:* Clean commissure pinch removal (`OFF → ON`) and crisp vertical lip micro-wrinkle bumps at `5.36 ms`.
   - *Defects:*
     - **Chiclet teeth in a `#000000` void (`lips_open.webp`):** Flat rectangular grey tiles arranged in a straight fence floating inside pure pitch black — zero gums, zero tongue, zero saliva, zero buccal wall, zero tooth translucency or curvature.
     - **Cauliflower-sphere nostrils (`lips_open.webp` top, `Nostril sill`):** Pimpled bulbous clusters of hard-union clay balls framing two pure black oval pits.
     - **Hard razor shadow wedge & left pinhole:** Jagged dark cutout shadow dropping off right mouth corner onto cheek; dark slit/dot hole on left commissure.
     - **D04 cobblestone skin (`01` & `02`):** Lumpy bumps across forehead, brows, nose, neck, and collarbone.

---

### C. 3-Way Groom Shoot-Out (LIVE Apple M4 Metal `1024²`, all `contended=True`)
9. **`B04` Ribbon Strand Groom (`5.1 / 10`)** — [heroine_part_front.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/B04_ribbon_strand_groom/metal/heroine_part_front.webp) (`6.16 ms`), [silvan_braid_front.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/B04_ribbon_strand_groom/metal/silvan_braid_front.webp) (`10.88 ms`)
   - *Speed win:* **`6.16–10.88 ms`**, obliterating Epoch 2's **`55–65 ms`** Heroine/Elf stalls and eliminating the bald mustard crown cap!
   - *Defects:* **Corrugated ramen-noodle ribbons** folding over a sharp flat center-part canyon (`heroine_part`), blotchy forehead hairline gap, harsh zebra-striped cast shadows on cheek/chest; stiff comb-tooth widow's peak bangs, thick floating orange clay braid twists, flat opaque curtains behind ears, and **two black pinhole dots at Silvan's mouth corners** (`silvan_braid`); puffy double-chinned baggy-eyed base head on both.

10. **`B05` Directional Volume Groom (`5.8 / 10`)** — [elba_coils_front.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/B05_directional_volume_groom/metal/elba_coils_front.webp) (`10.45 ms`)
    - *Strength:* Dense convincing afro silhouette mass and full beard coverage at `10.45 ms` (~`3.4×` faster than E2 `m13_elba`).
    - *Defects:* **Chunky jagged stairstepped hairline blocks** casting square teeth shadows onto the forehead; **hard straight vertical sideburn slice** along both temples; wiry pasted silver goatee highlights over smooth brown skin; **unchanged base Elba flaws** (waxy orange-peel skin, squinting lashless eyes, flat salmon lips, blown-out `#FFFFFF` shirt, royal-blue Windows backdrop).

11. **`B06` Swept Curve Groom (`6.0 / 10`)** — [elba_coils_front.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/B06_swept_curve_groom/metal/elba_coils_front.webp) (`14.12 ms`)
    - *Strength:* **Best visual hair realism in Epoch 3** — resolves crisp fine individual spiral/helical curls along the crown (even a delicate stray curl loop in upper-right air) and natural tapered salt-and-pepper mustache/goatee strands with a softer forehead hairline than `B05`.
    - *Defects:* Slowest groom (`14.12 ms` p50 / **`16.80 ms` p95** — leaves almost no `16.6 ms` frame budget for full scene lighting/SSS); **visible dark horizontal density-band crease** across the upper forehead curls; identical **hard vertical sideburn cut** and stray floating hair loop past left ear; **same unchanged waxy base face, blown-out shirt, and royal-blue backdrop**.

---

### D. Multi-Angle Likeness Shoot-Out (`7` train / `4` held-out real Wikimedia photos, CPU only)
12. **`E03` Skull Cage Likeness (`4.4 / 10`)** — [e03_skull_cage_proof.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/E03_skull_cage_likeness/e03_skull_cage_proof.webp)
    - *Defects:* **Raised rectangular "bone goggle rims" / spectacle frames** around the eyes on **all Hemsworth held-out views + all 6 neutral/relight clay busts** and creased eye bars on Elba; severe Hemsworth **`hemsworth_04` contour regression (`1.22% → 3.89%` IOD, `3.2×` worse than PCA)** with an inflated lumpy jowl; ghoulish gaping grey broken-peg teeth (`elba_05`/`06`) and clenched zipper grin (`hemsworth_05`); completely bald doll heads.

13. **`E04` Carved Carrier Likeness (`5.4 / 10`)** — [e04_carved_carrier_proof.webp](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/epoch_3/E04_carved_carrier_proof.webp)
    - *Breakthrough:* **Best likeness geometry produced so far** — bald, beardless `elba_05`/`06` unmistakably reads as **Idris Elba** (`Contour +26.6%`, `Shading +3.7%` vs PCA, zero bone goggles!).
    - *Defects:* **Hemsworth fails (`NO PROMOTION` — `Contour +7.3%`, `Shading -3.1%` vs PCA)** as a startled bald egg mannequin; raking-light close-ups expose **serrated hard dark shadow cuts inside both nostrils (`Nares`)**, **beaded/zipper upper-lip bumps (`Mesh+relief`) and grey broken flat teeth gaps + harsh razor lip border (`E04 carved`)**, and a **straight angular trapezoid roof-bar upper-lid crease (`Upper lid`, especially Hemsworth)**; zero eyelashes/hair/beard; no live Metal image yet.

---

## 3. Epoch 4 Hard Ship / Prune / Fix-First Recommendations (Top 5 Leverage Moves)

### Explicit Decisions
- **PRUNE immediately:** **`E03` Skull Cage Likeness** (`4.4/10`, goggle rims, `3.2×` Hemsworth regression). Stop burning Epoch 4 cycles polishing D04's current hard-union nose/collarbone sphere assembly in isolation (`M02`/`M04` proofs) until the base sphere-union field is replaced with smooth C²-blended anatomy.
- **KEEP & BUILD ON:** **`K01` (`4.02 ms` uncontended)**, **`W02` (`7.14 ms`)**, **`W01` unified crossing pipeline (`6.25 ms`)**, **`E04` carved carrier (`+26.6%` Elba contour)**, **`M01` clay planes + `M03` iris/tear meniscus**, and **Hybrid `B05` core + `B06` outer curls (budget-trimmed to `<= 8 ms`)**.

### Top 5 Highest-Leverage Visual Fixes for the Next 4 Hours (Epoch 4)

1. **Fuse `B06` Outer Spiral Curls Over a Soft `B05` Volume Shell (`<= 8 ms`) + Kill Sideburn/Hairline Seams — *Moves Characters `+1.0–1.5/10`***  
   Stop running `B04` ramen ribbons or pure `14.1–16.8 ms` `B06` curves alone. Use `B05` as the dense cheap interior silhouette mass, render `B06`'s crisp individual helical curls strictly on the outer halo + bangs + beard contour, **eliminate the horizontal forehead shadow band and hard vertical temple/sideburn slice with follicle-alpha taper**, and retire the painted-on `M01` buzzcut cap and `W01` Orc ear-wisps. *(Immediately upgrades `Elba`, `V02`, `M01`, and `W01` simultaneously!)*

2. **Ship ONE Complete Portrait Vertical Slice (`E04` Elba + `M01` Clay Planes + `M03` Iris/Tear + `B05/B06` Hair + Real Lashes/Teeth/Wardrobe) — *Target `>= 7.5–8.0/10` Live Metal***  
   You now have every ingredient *separately* (`E04` Elba likeness, `M01` clay planes, `M03` iris/meniscus, `B06` coils) — **none of them are in the same frame yet!** Mount `E04` Elba (plus smoothed `M03` caruncle blend, curved upper/lower **eyelash cards**, soft **eyebrow strands** replacing barcode dashes, curved translucent **teeth + gums + tongue** replacing Chiclet voids, non-waxy pore/roughness breakup, a ribbed cotton dark crew-neck replacing blown-out `#FFFFFF`, and a moody dark studio key replacing the Windows-blue gradient) onto live Metal at `<= 12 ms` **uncontended**. Fix `E04`'s raking-light lid bar and nostril serrations at the same time; defer Hemsworth until Elba passes `7.5+`.

3. **Polish `K01` Into the Campaign's First True `7.8–8.0/10` Shippable Showcase (Only `4.02 ms` Headroom Left!) — *Fastest Guaranteed Win***  
   With **`12 ms` of free GPU budget** left on `K01` (`4.02 ms` uncontended!), replace the **stacked-donut ankle cuffs** with tapered wrinkled joints + sculpted toe nails, **smooth-blend shoulder/hip muscle transitions** into the torso (killing the circular barrel-socket cutouts), replace the **cartoon smiling lip slit** and **broom-bristle tail spikes**, swap the egg-shaped foreground rocks and stamped concentric ripples for angular scree + asymmetric walking V-wakes, and eliminate the **vertical extrusion banding** on the canyon walls + blurry shoreline strip.

4. **Replace D04's Cauliflower Sphere-Clusters & Rebuild `V02` Tauriel's Profile/Eyes — *Fixes `M02`/`M03`/`M04` + `V02`***  
   Before running another macro proof (`M02`–`M04`), replace D04's hard-union nose-tip/alar/clavicle sphere clusters with **smooth C² capsule/metaball blends** (zero cauliflower bumps!), fix `M01`'s chiseled Joker smile corner into a soft rolled fat pad, and fix `M03`'s `Moving beauty` cutout tears + `M04`'s `#000` Chiclet void. On `V02` Tauriel, do one focused likeness refit directly against [tauriel_portrait.png](file:///Users/nicholasbardy/git/loft/out/campaign_12h_continuum_frontier/references/elf/tauriel_portrait.png): **straighten/narrow the hooked nose, carve a crisp slender jawline (delete the double chin), open the eyes with eyelashes + wet catchlight, erase the buzzcut step above the ear, and pull the floating braid loops flat onto the crown**.

5. **Upgrade `W01` & `W02` From Tech Demos to Cohesive `7.5+/10` Real-Time World Stills — *Huge Visual Leap Under `12 ms`***  
   - **`W01`:** Put **`K01`'s full armored rhino bust/shoulders** behind a proper ruined crenellation (no disembodied head protruding out of a flat arch wall!), transplant **`D03`'s fractured Giant's-Causeway basalt + rubble scree** into the background (killing the untextured gray monoliths), and give the Orc real hair/helm + proper thick overlapping shoulder/leather-strap armor instead of wisps and painted X-stripes.
   - **`W02`:** Fix the **plywood-grain metal shader** on the robot chest, tighten the astronaut's pose/boots/contact AO with real visor reflections, pull the harsh orange beam slightly forward so it stops streaking flat across the visor, and break up the mirror-uniform floor + flat wall panels with scuff roughness, cables, vents, and decals. Re-benchmark **ALL** Epoch 4 ship candidates **`contended: false`**.
