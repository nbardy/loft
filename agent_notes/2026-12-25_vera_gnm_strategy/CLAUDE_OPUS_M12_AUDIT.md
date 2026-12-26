# M12 ship-gate audit: 6.3/10, HOLD

**M12 scores 0.4 below M10.** It finally has six distinct characters, real grooms and clothes, but flat lighting undoes much of that gain. Elba is the only like-for-like row that improved.

This wasn't blind: I had my M10 scores, and your brief named suspected defects. Scores are my eye. Luma is 8-bit display luma from hand-placed crops.

## 1. Calibration

| | M09 | M10 | M12 | Δ vs M10 |
|---|---:|---:|---:|---:|
| Dark (Elba) | 6.3 | 6.7 | **7.0** | **+0.3** |
| Fair (Hemsworth) | 6.2 | 6.5 | **5.8** | **−0.7** |
| Heroine | – | – | **5.6** | new |
| Mordor Orc (vs M10 Weta Orc) | 7.1 | 6.9 | **6.1** | **−0.8** |
| Uruk-hai | – | – | **6.5** | new |
| Cave Troll | – | – | **6.0** | new |
| 1:1 macro | 7.0 | 7.3 | **6.8** | **−0.5** |
| **Overall** | **6.4** | **6.7** | **6.3** | **−0.4** |

- **Macro split:** Dark eye 7.0, Fair eye 6.4, Uruk chalk 6.9.
- **Aged 70** (M10: 6.0) was dropped, so its fixes are untested.

## 2. The five M10 blockers

| Blocker | Status | What I see |
|---|---|---|
| **1. Hair** | **PARTIAL** | The men's scalp holes are gone and the grooms are distinct. Elba's coils and grey beard are the best work here. Strands are still matte slivers with random white threads, hairlines look glued on, and the Heroine's parting has white chips. |
| **2. Heads and likeness** | **PARTIAL** | The potato head is gone. Elba reads through his beard and shirt more than his face: his brows should be dark and angled, and he lacks forehead lines, lid folds and warmth. Fair isn't Hemsworth. |
| **3. Mouth** | **PARTIAL** | Creature teeth and gums are real progress. Human lips are now corduroy, Orc lips look knitted, and Fair's mouth **regressed**. |
| **4. Bust** | **FIXED** | No floating stumps. The new garments have their own defects (section 3). |
| **5. Lighting** | **REGRESSED** | The backgrounds have structure, but the faces don't. |

## 3. What blocks 8.5

**1. Tone (all six portraits).** The darkest 1% of each frame sits at luma 26–61, against 2–23 in the references and 5–20 in M10's studio shots.

| Face luma, p5–p95 | M12 | Reference |
|---|---:|---:|
| Elba | 49–102 | 40–172 |
| Fair | 81–142 | 50–175 |
| Mordor | 71–160 | 19–199 |
| Uruk | 33–158 | 11–208 |
| Troll | 34–139 | 4–173 |

Elba has almost no skin highlight, and his skin is too pale and pink. The report says melanin was reduced to 0.56, so restore it.

**2. Dead eyes (all three humans).** M10 had window reflections on the cornea; M12 has essentially none. Pupils are charcoal, the wet lower-lid line isn't visible, and lashes are an even comb. Lash roots now meet the lid, which fixes an M10 defect.

**3. Fair.** The mouth is a queasy sneer with one white tooth chip. Lip ridges are evenly spaced stripes. The hair is a hedgehog, the jaw is puffy, and the lapel edge breaks into loose triangles.

**4. Heroine.** She isn't fine-boned: she has a broad jaw, heavy brows and M10's frown. The hair forms two frizzy wings with polygonal outer curves and a cross-hatched gap at the temple.

**5. Mordor.** The bruises are flat sky-blue paint with hard edges, and the red eyelids look like eyeshadow. Fine horizontal lines cross the brow, nose and cheeks regardless of form, and similar lines appear on the leather. The reference has deep folds that follow the muscle.

**6. Uruk.** This is the strongest creature face, ruined by side locks that are opaque slabs with visible round caps and faceted outlines. The chalk reads as a stencil with scalloped edges and evenly dotted pores, and the macro shows a pale sliver under the nose. The tongue is a floating pill.

**7. Troll.** The shoulders are a smooth box, with a faceted left edge and stretched texture at the neck. Cracks are the same size on face and chest, which destroys the scale. A hard-edged shadow wedge cuts the torso, and the mouth repeats the Uruk's tooth layout.

**8. Armour.** It looks like pale pewter with painted-on straps, and both orcs share the design. Median plate luma is 155 on Mordor (reference 71) and 131 on Uruk (reference 26). The neck skin ends in a scalloped edge. The report's "zero crossings" may be true, but the edge still looks wrong.

**Frame time**
- Your quoted totals add up passes that overlap. The recorded GPU frame times are lower:

| | Min | p50 | Contended |
|---|---:|---:|---|
| Dark | 15.70 ms | 16.26 ms | no |
| Troll | 18.70 ms | 20.35 ms | no |
| Uruk | 19.90 ms | 22.96 ms | **yes, so not a valid benchmark** |

- Hair resolve, at 2.78 ms on Dark, beats its 4–5 ms target.
- The `actor` pass is the real cost: 9.5 ms on Dark and 18.9 ms on the hairless Troll.
- Fair, Heroine and Mordor have no profile.

## 4. Wave C3 universe: 7.0/10

**Generality: 7.5. Visual craft: 6.7.**

The core claim holds. One 6,144-byte table drives six materials, and I found no per-material branch in the shader. Three limits apply:

- **It isn't a live render.** The sheet is a CPU replay, and its report says no GPU renders or profiles ran.
- **The shapes are hand-authored.** Each material uses roughly 6–17 hand-placed lobes, so the system is general but the forms don't emerge from it.
- **The solids are mirrored relief slabs.** Overhangs are out of scope, and the 63° view stretches badly.

| Material | Score | Verdict |
|---|---:|---|
| Bark | 7.8 | Convincing flow and root flare; the moss is too neon |
| Rhino hide | 7.8 | Best folds and plates; the ochre lines are too even |
| Uruk hide | 7.5 | Better cracking and chalk than the M12 Uruk |
| Bulkhead | 6.5 | Good bolts and vents; the finish reads as hammered foil, not ceramic |
| Basalt | 6.0 | Good rock, but not columnar: no hexagonal columns |
| Skin | 4.5 | A clay mask with a bulb nose and spots |

It works for hide, bark and rock. It doesn't yet work for faces.

## 5. Verdict and order of work

**HOLD.** Elba is the only portrait I'd show, as work in progress.

1. **Relight before touching geometry.** Get frame p1 to 20 or below and neutral-skin p95 to about 170. Restore corneal reflections and black pupils.
2. **Fix the visible breakage.** Replace the Uruk side locks and repair Fair's lapel and the orc neck edges.
3. **Redo the human mouths.** Give Fair a relaxed, parted mouth. Vary lip creases from 0.5 to 2 mm, break them up and fade them at the border.
4. **Rework the creature surfaces.** Replace Mordor's lines with folds that follow the form, and mute and break up the blue. Give the Troll a shoulder hump and larger body cracks. Darken the armour to a median of 75 or below.
5. **Resculpt Fair and the Heroine.** Shading won't rescue either head.

I estimate steps 1 and 2 get M12 to about 7.0. Reaching 8.0 needs all five, and 8.5 also needs hair that shades like fibre.
