# The Compact of the Fired Hearth — Living Lion-Folk Art Bible & Composable Loft Library

**[Current shot direction · The standing rider](NORTH_STAR.md)**

The commander stands with staggered feet on the low deck. He leans against one loaded rein as the rhino takes weight. Keep the pulling hand and the line visible against the dust. [Plate 07](refs/07_standing_rider_tension.jpg) sets the gesture and light.

Locked concept plates (6K/5.4K originals in `out/siege_battle/lion_compact_roster_v2/`, tracked 2K references in `scenes/fired_hearth/refs/`):

1. `refs/01_lion_race_choose_your_character_21x9_preview.jpg` — **All-Ranks Standing Lineup** (Levy Scout → Lioness Arbalest/Drummer → Heavy Pavise Legionaire → Conical-Hat Halberdier → Squad Leader → Silver-Maned Priest → Banner Herald → Porcelain Lion King → Relic Bearer → Hooded Black-Furred Spellcaster → Field General → Colossal 4-Armed Porcelain Lion-Deity)
2. `refs/02_lion_war_beasts_and_artillery_21x9_preview.jpg` — **War-Beasts, Colossal Rhino Cavalry & Artillery Scale Lineup**
3. `refs/03_lion_warband_in_formation_16x9_preview.jpg` — **Full 200+ Living Lion-Folk Warband in Hearth Wedge Formation**
4. `refs/04_lion_rhino_commander_turnaround_16x9_preview.jpg` — **Standing Living Lion-Folk War-Rhino Commander (4-View Turnaround)**
5. `refs/05_colossal_rhino_and_lion_commander_16x9_preview.jpg` — **Colossal ~7 m Southern White War-Rhino + 20 Marching Lion Infantry + Lone Standing Lion Commander**
6. `refs/06_organic_rig_lion_commander_closeup_16x9_preview.jpg` — **Zero-Gear Organic Wood / Bone / Horn / Sinew / Yak-Pelt Control Rig Close-Up**

---

## Core Visual & Material Rules (Non-Negotiable)

- **Species:** Upright bipedal **Living Lion-Folk** across every mortal rank (warm tactile fur in tawny, russet, charcoal, ash-grey, silver-elder, pale cream; varied braided/sheared manes and maneless lionesses; exposed clawed hands & digitigrade/booted clawed lion feet; tufted lion tail). Zero human faces.
- **Material Ladder (`95%` Matte):**
  - *Levies & Scouts:* Raw hemp, mud, wicker, frayed cobalt sash.
  - *Regulars & Legionaires:* Quilted deep indigo-cobalt wool, boiled leather, weathered verdigris-bronze lamellar, hide-and-bronze shields.
  - *Senior Officers & Rhino Commanders:* Verdigris-bronze lamellar, tattered indigo storm cloak, open bronze brow-circlet, and **one single cracked blue-and-white kintsugi porcelain left pauldron / vambrace relic badge**.
  - *King (Grand Kiln-Sovereign) & Colossal 4-Armed Lion-Deity ONLY:* Full luminous white-and-cobalt kintsugi bone porcelain + hammered-gold concentric sun-halos.
- **Colossal Southern White War-Rhino (`~6.5–7.0 m` at shoulder):**
  - Athletic Southern White Rhino silhouette (high nuchal hump, sweeping double horns, dense stretching/buckling cobblestone hide via `continuum_skin` / `anisotropic_dermis` Cauchy–Green strain + Euler buckling, crisp stacked horizontal knee/elbow flexion creases — ZERO Indian plate-armor flaps, ZERO puffy ellipsoid leg lumps).
  - Topped by a **Zero-Gear Organic Bio-Mechanical Control Deck**: steam-bent charred hardwood ribs, curved mammoth-tusk/bone cam-levers & articulated tillers, flexible yew torsion-bow suspension springs, wooden/horn ring-cam fairleads & pulley sheaves, braided sinew/rawhide cables to padded bridle, shaggy yak pelts, quilted indigo-and-gold cloud-wave saddle skirt, lashed war-drum & curved horn trumpet.

---

## Composable Loft Library Architecture (`0 LOC` in `crates/`)

All scenes in `scenes/fired_hearth/` share reusable `stdlib/` material/engine modules and `scenes/fired_hearth/lib/` parametric body/gear/mount parts:

| Module | Scope | Reusable Contents |
|---|---|---|
| `stdlib/engines/creature_continuum.{loft,wgsl}` | Engine | Analytic G-buffer raymarcher with `ShadowMap`, `gtao_gi`, native Resin-AO Clay, `POST /pick`, and `4×` rotated-grid SSAA (`samples` uniform) |
| `stdlib/materials/lion_fur.wgsl` | Stdlib | Multi-lobe directional fur & braided-mane shading, clumped strand normals, root-to-tip coat palettes (`tawny`, `russet`, `charcoal`, `ash`, `silver`, `yak_pelt`) |
| `stdlib/materials/hearth_kit.wgsl` | Stdlib | Quilted indigo wool + gold cloud-wave trim, weathered verdigris-bronze lamellar, stitched saddle leather, kintsugi blue-and-white porcelain, charred wood, carved ivory/bone, braided sinew |
| `stdlib/materials/dry_dermis.wgsl` | Stdlib | Cauchy–Green strain-warped polygonal dermis, asymmetric `buckle_wave`, 8-tile phase-anchored wrinkle transport, branching `fold_crease_normal`, organic savanna mud crust |
| `scenes/fired_hearth/lib/lion_head.wgsl` | Faction | Parametric Living Lion-Folk skull, muzzle, amber eyes + eyelids, ears, braided/wild/maneless mane variants, facial scars |
| `scenes/fired_hearth/lib/lion_body.wgsl` | Faction | Parametric upright Lion-Folk torso, arms, clawed hands, legs, clawed feet, tufted tail, standing/riding/combat pose hooks |
| `scenes/fired_hearth/lib/hearth_armor.wgsl` | Faction | Parametric verdigris lamellar cuirass/tassets, quilted gambeson, cracked porcelain relic pauldron/vambrace, brow-circlet, tattered storm cloak, kiln-glaive, bone horn |
| `scenes/fired_hearth/lib/organic_rig.wgsl` | Faction | Parametric zero-gear organic control deck (bent cedar ribs, yak pelts, tusk/bone cam-levers, ring-cam pulleys, yew torsion bows, braided sinew lines, signal drum) |
| `scenes/fired_hearth/lib/colossal_rhino.wgsl` | Faction | Colossal `6.5 m` Southern White War-Rhino SDF + 4D walking stride & strain-coupled folds |

## Build Sequence
1. **Hero 1 (`scenes/fired_hearth/lion_commander/`):** Dial in the **Standing Living Lion-Folk Rhino Commander** + build `lion_fur.wgsl`, `hearth_kit.wgsl`, `lion_head.wgsl`, `lion_body.wgsl`, `hearth_armor.wgsl` + upgrade `creature_continuum` with `4× SSAA`.
2. **Hero 2 (`scenes/fired_hearth/colossal_rhino_cavalry/`):** Build **Colossal Southern White War-Rhino + Zero-Gear Organic Control Rig + Mounted Lion Commander + Scale Legionaires**, restoring `v7`/`v8` stretching folds & crisp stacked knee creases, and bake full-res `1080p` PNGs + AAA HD walking motion movie.
3. **Full Roster Expansion (`scenes/fired_hearth/roster/`):** Assemble all 12 Lion-Folk ranks (`Levy`, `Arbalest`, `Legionaire`, `Halberdier`, `Squad Leader`, `Priest`, `Spellcaster`, `General`, `Porcelain Lion King`, `Colossal Lion-Deity`) & remaining beasts/engines (`War-Boar`, `War-Bear`, `War-Elephant`, `Kiln-Trebuchet`) directly from the shared library!
