# STORMWALL — Master Two-Army Roster, Asset & Formation Brief

This brief locks the exact visual identity, anatomy, proportions, material budgets, troop hierarchies, leaders, war animals, siege machines, and formation blocks for the two opposing armies of **STORMWALL**, replacing the M2 24-box physics proxies (`scenes/stormwall_units/rig_units.wgsl`) with real sculpted Loft hero assets.

---

## Global Craft & Loft Technical Contract (MANDATORY FOR ALL ASSETS)

1. **Zero Boxy Stick-Men:** Every figure, animal, and war machine must be sculpted with layered anatomical silhouettes, organic tapers, curved armor plates, beveled trim, and readable negative space — using Loft v1 `surface(u, v)` parametric patches (`stdlib::geometry::strand::{bez3, bez3_tan, tip_round_s, tip_point_s, strand_v3}` + smooth `smin_k`/`smax_k`/`ssat`/`sabs` helpers, following `scenes/reefback_1to1/bruiser.loft`) and/or smooth-blended `Traced` SDFs with clean analytical/derived Lipschitz bounds (`L <= 4.0`).
2. **Smooth-Only `surface(u, v)` Rule:** Never use `min`, `max`, `abs`, `clamp`, `fract`, `if`, or `atan2` on `(u, v)` inside a `surface(u, v)` body (Loft E307/E405 auto-diff). Use smooth stand-ins (`smin_k`, `smax_k`, `sabs`, `ssat`, `smoothstep`) inside `surface(u, v)`; exact C0 ops are allowed inside `material(p, n, uv)`.
3. **Value & Material Separation (Non-Negotiable):**
   - **Army A (Compact of the Fired Hearth):** Pale bone-linen, warm terracotta/ochre, weathered verdigris bronze, deep cobalt banners — **95% MATTE**. Glossy blue-and-white bone porcelain + kintsugi gold seams + sun-halo are reserved strictly for the **Grand Kiln-Sovereign** (and sacred citadel crest accents).
   - **Army B (Basalt-Crest Vanguard):** Dark charcoal-slate & terracotta pleated skin, forged dark slag-iron & obsidian blades, oxidized copper torques, tattered rust-ochre war-sashes. Deep silhouette value, hunched/cantilevered forward mass, asymmetrical silhouettes.
4. **Coordinate & Scale Convention:** `+y` up, ground at `y = 0.0`, front facing `+z` (or clearly framed toward camera), exact real-world meters (`m`). Every `.loft` scene must define a clean `orbit(...)` studio camera framing its full cast with 15–20% breathing room, grounded on a subtle studio floor with soft contact shadow.
5. **Verification Gate:** Every authored `.loft` file MUST pass `./target/lab/loft check <path>` with zero errors and `global_l_max <= 4.0` (if `Traced`). Zero edits to `crates/`.

---

## ARMY A — THE COMPACT OF THE FIRED HEARTH (Defenders of Stormwall)

**Identity:** Four allied highland castes defending the 640 m fortress wall. Upright, disciplined, vertical silhouettes anchored by tall shields, banded lamellar pauldrons, conical bronze war-hats, and cobalt wave banners. Only the **Grand Kiln-Sovereign** wears glossy kintsugi-mended porcelain and a gold sun-halo; all rank-and-file troops wear matte linen, riveted hide, quilted indigo, and verdigris bronze.

### A1. Leader — Grand Kiln-Sovereign (`scenes/stormwall_armies/citadel_general.loft`)
- **Height:** `2.35 m` standing (`2.85 m` to top of sun-halo crest).
- **Silhouette & Anatomy:**
  - **Helm & Mask:** Serene sculpted porcelain ceremonial visage with flared pagoda-ridge crest and recessed dark eye slits (NOT an animal head — noble sculptural mask).
  - **Triple Gold Sun-Halo:** Concentric beveled hammered-gold disc & split inner ring mounted behind the gorget (`0.82 m` outer diameter, thin gilded spokes).
  - **Cuirass & Pauldrons:** Fluted white-porcelain breastplate veined with hairline cobalt cloud glaze and jagged gold kintsugi repair seams; terraced three-tier scalloped shoulder pauldrons.
  - **War-Mantle:** Sweeping layered deep-cobalt woven cloak cascading down the back and left flank with gold brocade hem.
  - **Weapon:** `2.70 m` ceremonial crescent kiln-glaive (lacquered ironwood shaft, flared bronze dragon-guard, sweeping curved mirror-steel blade).

### A2. Four Troop Archetypes (`scenes/stormwall_armies/citadel_units.loft`)
Arranged in a clean 4-warrior lineup (`x = -3.0, -1.0, +1.0, +3.0 m`, facing `+z`):
1. **Hearth-Pavise Warden (`1.88 m`):** Upright shield-wall anchor. Sculpted riveted brass face-mask & domed helm with cobalt horsehair crest; overlapping lamellar shoulder plates; tall `1.35 m × 0.52 m` curved-profile hide-and-bronze tower pavise (matte bone hide, vertical cobalt cloud stripe, riveted bronze rim); curved bronze-ribbed falchion (`0.88 m`).
2. **Kiln-Pike Halberdier (`1.92 m`):** Wide conical bronze-rimmed war-hat (`0.54 m` brim) over a belted quilted-indigo tunic and flared bronze vambraces; braced two-handed `3.10 m` verdigris-bronze hooked halberd (crescent axe-head, top spear spike, rear beak).
3. **Cinder-Arbalest (`1.74 m`):** Low crouched marksman in thick quilted leather hood-mantle and bronze-buckled apron; heavy `1.05 m` bronze-prod siege crossbow with stirrup & glowing ceramic incendiary bolt; bandolier of clay fire-pots at hip.
4. **Sun-Standard Herald (`1.95 m` + `3.60 m` standard):** Feather-mantled honor guard carrying a towering curved-crossbar cobalt-and-bone war banner (`1.75 m × 0.55 m` rippling woven cloth) topped with an open gold sun-ring finial and twin hanging bronze wind-bells.

### A3. War Animal — Barded Highland War-Rhino (`scenes/stormwall_armies/war_animals.loft`, left side `x = -3.2 m`)
- **Scale:** `2.15 m` shoulder height, `3.90 m` nose-to-tail length, `1.55 m` chest width.
- **Anatomy & Tack:** Heavy sculpted quadruped body with thick folded slate-charcoal hide plates, muscular sloped shoulders, columnar legs with three-toed hooves, sweeping `0.95 m` curved nasal horn + smaller rear horn capped in riveted verdigris-bronze blade sheaths. Draped in a scalloped matte quilted-cobalt caparison with brass fringe, crowned by a carved timber-and-bronze war-saddle with twin lashed kettle-drums on the flanks.

### A4. War Machine — Counterweight Kiln-Trebuchet (`scenes/stormwall_armies/war_machines.loft`, left side `x = -6.5 m`)
- **Scale:** `9.2 m` tall at arm apex, `6.4 m` base frame length, `3.4 m` base width.
- **Structure:** Heavy mortise-and-tenon charred-cedar A-frame trestles braced by iron tie-plates, twin `2.2 m` spoked timber tread-wheels on the axle, a massive pivoted bronze-banded counterweight hopper packed with basalt stones (`1.8 m × 1.4 m`), a tapered `10.5 m` throwing beam pivoting on an iron trunnion with sling-rope & leather pouch holding a glowing glazed-ceramic fire-jar, plus a stacked ammo rack of ceramic fire-jars beside the frame.

### A5. Army A Formation Blocks (`scenes/stormwall_armies/army_blocks.loft`)
- **Hearth Wedge (5-Zone Defensive Doctrine):**
  1. *Screen Arc:* Loose forward crescent of Cinder-Arbalests.
  2. *Pavise Shield-Wall Block:* Tight `12 × 3` interlocking tower-shield phalanx.
  3. *Halberdier Depth Block:* `10 × 4` raised-pike forest behind the pavise line.
  4. *Flanking Rhino Wedge:* 3-charger V-formation on each flank.
  5. *Command Dais & Battery:* Grand Kiln-Sovereign framed by 4 Sun-Standard Heralds, backed by a twin-trebuchet bastion battery.

---

## ARMY B — THE BASALT-CREST VANGUARD (Siege Attackers)

**Identity:** A genuinely novel sentient siege people (strictly NOT animal mashups, NOT generic orcs, NOT horror bugs, NOT sci-fi aliens). Tall, muscular, forward-cantilevered anatomy with calcified bone-keel cranial crests, split-clavicle or broad terraced shoulders, pleated slate/terracotta dermal ridges, dark forged slag-iron & volcanic-obsidian weapons, oxidized copper torques, and tattered rust-ochre war-sashes.

### B1. Leader — Siege-Lord Ash-Crest (`scenes/stormwall_armies/vanguard_general.loft`)
- **Height:** `2.65 m` standing (`2.95 m` to crest tips).
- **Silhouette & Anatomy:**
  - **Cranial Silhouette:** Twin tall parallel swept bone keels rising cleanly back from a cantilevered visor-brow over calm, deep-set pale-amber eyes; broad calcified jaw-ridge.
  - **Asymmetric Torso & Shoulders:** Massive stacked obsidian-basalt & riveted slag-iron bulwark pauldron enveloping the entire left shoulder and upper ribcage, contrasted against an agile exposed pleated-slate right shoulder & forearm; calcified sternum-prow breastplate bound with oxidized copper chains.
  - **War-Cloak:** Heavy tattered rust-ochre & charcoal woven mantle pinned by a hammered copper clasp.
  - **Weapon:** `2.55 m` brutal notched obsidian-and-iron siege greatsword with glowing ember-slagged fuller seams and wrapped leather two-handed grip.

### B2. Four Troop Archetypes (`scenes/stormwall_armies/vanguard_units.loft`)
Arranged in a clean 4-warrior lineup (`x = -3.0, -1.0, +1.0, +3.0 m`, facing `+z`):
1. **Knuckle-Strider Cleaver (`2.05 m`):** Forward-pitched shock warrior with cantilevered long forearms, hooded bone-fan brow crest, slate dermal folds, one oversized spiked slag-iron pauldron on the left, rust-ochre waist wraps, and a `1.15 m` heavy notched iron cleaver.
2. **Twin-Spined Siege-Pikeman (`2.18 m`):** Tall upright polearm specialist with two parallel calcified dorsal ridges rising behind a long corded neck, terracotta-toned skin, hammered bronze-slag half-cuirass, bracing a `3.30 m` barbed siege-pike with curved cross-flukes.
3. **Bell-Shouldered Breach-Brute (`1.98 m` tall × `1.35 m` wide):** Low, massively wide heavyweight with boulder shoulders merging into terraced jaw-plates, furrowed umber fibrous hide, carrying a `1.45 m × 0.85 m` curved iron-and-basalt breach-door shield + a `1.30 m` basalt-headed siege maul.
4. **Crescent-Crest Sapper (`1.86 m`):** Lean asymmetric breach specialist with a wide crescent occipital bone shelf shading the shoulders, heavy copper neck torque, enlarged calcified left buckler-forearm, slung iron-banded black-powder kegs & hooked demolition pick.

### B3. War Animal — Six-Ribbed Obsidian Siege-Behemoth (`scenes/stormwall_armies/war_animals.loft`, right side `x = +3.6 m`)
- **Scale:** `2.75 m` shoulder height, `5.10 m` long, `2.15 m` wide.
- **Anatomy & Tack:** Monumental low-slung armored siege draught titan (NOT an elephant or rhino — novel armored megafauna): six overlapping arched basalt-slate carapace ribs protecting the spine, barrel chest, pillar-like forward legs braced for pulling siege engines, broad flat armored brow with twin forward-swept `1.4 m` bone-and-iron siege tusks, heavy forged-iron yoke collar and trailing tow-chains.

### B4. War Machine — "Wall-Biter" Iron-Shod Breach Ram (`scenes/stormwall_armies/war_machines.loft`, right side `x = +6.5 m`)
- **Scale:** `8.6 m` long, `4.3 m` tall, `3.6 m` wide.
- **Structure:** Steep pitched A-roof timber-and-slag-iron tortoise shed shingled in overlapping riveted dark iron plates to deflect arrows and fire-jars; riding on 6 massive `1.35 m` iron-rimmed spoked wheels; housing a `9.5 m` iron-bound timber ram-beam suspended on heavy wrought-iron sling chains, tipped with a sculpted horned cast-iron battering head (`1.2 m` long) and flanked by twin glowing iron cinder-braziers on the prow.

### B5. Army B Formation Blocks (`scenes/stormwall_armies/army_blocks.loft`)
- **Iron Breach Column (5-Zone Assault Doctrine):**
  1. *Crescent Sapper Screen:* Forward skirmishers carrying demolition charges.
  2. *Cleaver Shock Wedge:* Deep `10 × 5` chevron spearhead built to smash the pavise seam.
  3. *Twin-Spined Pike Echelon:* `12 × 4` angled flank-guard blocks.
  4. *Siege-Ram Tortoise Column:* The *Wall-Biter* Breach Ram hauled by twin *Obsidian Siege-Behemoths*, screened on both flanks by *Breach-Brutes* with interlocking door shields.
  5. *Ash-Lord Command Vanguard:* Siege-Lord Ash-Crest striding at the apex of the breach reserve.

---

### A6. Three Troop-Type Hero Champions (`scenes/stormwall_armies/citadel_heroes.loft`)
Three veteran sub-commanders standing side-by-side (`x = -2.6, 0.0, +2.6 m`, facing `+z`), each elevating one Army A troop archetype with unmistakable champion silhouette, battle-worn trophies, and asymmetrical regalia (still mostly matte bronze/hide/cobalt with selective kintsugi-gold veteran mends):
1. **Captain of the Hearth-Wall (`2.08 m` — Pavise Warden Hero):** Broad veteran shield-captain with a split golden-mended crest on his riveted brass war-mask, draped half-pelt shoulder cloak, battered oversized curved pavise notched from siege axes with a raised gilded sun-boss, and a heavy curved bronze war-sabre.
2. **High Halberdier Marshal (`2.14 m` — Kiln-Pike Hero):** Towering polearm duelist in a wide double-tiered lacquered bronze war-hat with trailing twin cobalt silk ribbons, sculpted winged bronze pauldrons, and a `3.45 m` ornate twin-crescent kiln-halberd with hanging horsehair tassel.
3. **Master Cinder-Pyromancer (`1.92 m` — Cinder-Arbalest / Mortar Hero):** Stocky soot-stained siege engineer in a flared armored potter's kiln-hood, bronze-ribbed chest stove/brazier pack on his back, carrying a massive twin-barrel bronze hand-mortar glowing orange at the muzzle and a coiled slow-match tether.

### B6. Three Troop-Type Hero Champions (`scenes/stormwall_armies/vanguard_heroes.loft`)
Three veteran siege champions standing side-by-side (`x = -2.6, 0.0, +2.6 m`, facing `+z`), each elevating one Army B novel-physiology troop archetype with bigger calcified crests, trophy armor, and signature weapons:
1. **Scar-Crest Cleaver Champion (`2.26 m` — Knuckle-Strider Hero):** Towering forward-cantilevered shock duelist with a jagged twin-tiered bone-fan brow crest, layered forged slag-iron rib-pauldron draped in rust-ochre battle pennants, and paired heavy notched obsidian-iron twin cleavers.
2. **Spine-Crown Lance-Captain (`2.38 m` — Twin-Spined Pikeman Hero):** Whip-tall aristocratic siege lancer whose twin dorsal bone ridges flare into a sweeping arched back-fin crown, clad in oxidized-copper laminated chest plates and crimson-rust half-cape, bracing a `3.60 m` barbed obsidian-tipped siege lance.
3. **Iron-Door Juggernaut (`2.20 m` tall × `1.65 m` wide — Breach-Brute Hero):** Colossal bell-shouldered wall-breaker with three stacked terraced jaw-plates, heavy riveted iron-and-basalt siege rampart-shield slung with trophy chains & spikes, and a massive two-handed volcanic-basalt battering maul glowing faintly with slag seams.

---

## Parallel Build Ownership (Zero File Conflicts)

| Worker | Model | Owned Files | Deliverable |
|---|---|---|---|
| **Opus 5.5 #1** | `claude -p --model claude-opus-5-5` | `scenes/stormwall_armies/citadel_general.loft`, `scenes/stormwall_armies/citadel_units.loft` | Sculpted Army A General + 4 Troop Lineup |
| **Opus 5.5 #2** | `claude -p --model claude-opus-5-5` | `scenes/stormwall_armies/vanguard_general.loft`, `scenes/stormwall_armies/vanguard_units.loft` | Sculpted Army B General + 4 Troop Lineup |
| **Opus 5.5 #3** | `claude -p --model claude-opus-5-5` | `scenes/stormwall_armies/citadel_heroes.loft` | Sculpted Army A 3 Troop-Type Hero Champions |
| **Codex Sol #1** | `codex exec -m gpt-6.2-sol` | `scenes/stormwall_armies/war_animals.loft` | Sculpted War-Rhino + Obsidian Siege-Behemoth showcase |
| **Codex Sol #2** | `codex exec -m gpt-6.2-sol` | `scenes/stormwall_armies/war_machines.loft`, `scenes/stormwall_armies/army_blocks.loft` | Sculpted Trebuchet + Breach Ram + Two-Army Formation Block diorama |
| **Codex Sol #3** | `codex exec -m gpt-6.2-sol` | `scenes/stormwall_armies/vanguard_heroes.loft` | Sculpted Army B 3 Troop-Type Hero Champions |
