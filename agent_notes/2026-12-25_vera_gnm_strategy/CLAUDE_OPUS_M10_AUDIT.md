# M10 ship-gate audit: 6.7/10, HOLD

M10 clears most of the M09 defect list, but introduces two visible regressions: scalp holes and inflatable Orc lips. This wasn't truly blind, since I had my M09 scores and the build report. Scores are my eye; luma figures come from matched M09/M10 crops.

## 1. Calibration

| | M09 | M10 | Δ |
|---|---:|---:|---:|
| Fair studio | 6.2 | **6.5** | +0.3 |
| Dark studio | 6.3 | **6.7** | +0.4 |
| Aged 70 studio | 5.4 | **6.0** | +0.6 |
| Weta Orc studio | 7.1 | **6.9** | **−0.2** |
| 1:1 macro eye/smile | 7.0 | **7.3** | +0.3 |
| **Overall** | **6.4** | **6.7** | **+0.3** |

## 2. M09 fixes

| Defect | Status | What I see |
|---|---|---|
| (a) Brow smudge | **FIXED** | Gone on all three. The inner brows now fade too early and look over-plucked. |
| (b) Upper lashes | **PARTIAL** | M09's lashes were floating, not missing. The M10 row is even, but a bare strip of lid (about 1–1.5 mm by eye) separates roots from the visible lid edge. They nearly vanish on Dark at studio distance. |
| (c) Rim white chips | **FIXED** | Near-white pixels: Fair 745→145, Dark 305→0, Aged 1383→32. Dark's rim hair is now flat khaki. |
| (d) Dark forehead vinyl | **FIXED** | p99 luma 151→108. A smooth, wet-looking patch remains above the lip. |
| (e) Fill specular | **PARTIAL** | The blue wash beside the nostril is gone. Glints remain on the nose bridge, tip, nostril and philtrum. Crease p99 only moved 71→66, so I can't confirm the report's −73%. |
| (f) Age-70 geometry | **PARTIAL** | Real eye bags, nasolabial folds and a heavier jaw. It reads about 50–55: dense dark hair, brown brows, smooth neck. |
| (g) Orc midline seam | **FIXED** | Peak gradient across the mouth interior fell from 4.0 to 0.4. |

**New regressions**
- **Scalp holes:** crown gaps are larger than in M09, and a jagged, hairless tongue of skin sits above the ear, worst on Aged.
- **Orc lips:** M09's leathery texture is gone. They now look like a smooth pool ring, with a zigzag faceted highlight.

## 3. Top 5 blockers to 8.0

1. **Hair.** Locks are still overlapping leaves with stair-stepped edges, and scalp shows through them. All three men share one groom. Elba needs tight coils, Hemsworth needs short choppy texture, and a 70-year-old needs thinning and recession.
2. **Head shape.** Fair and Dark are the same round, soft-jawed man in two skin tones. Neither has the brow shelf, cheekbone plane or chin of his reference. Better shading can't fix this.
3. **Mouth and expression.** Teeth have chipped polygon edges, grey enamel and no visible gum. Lips are smooth plastic with pore dots and no vertical creases; Dark's are orange. The smile is narrower than M09's and still doesn't reach the eyes.
4. **Bust.** Bare shoulders end in a sliced edge, with no collarbones or neck tendons. Every reference except the troll wears a collar or armour. Add a neckline and crop inside it.
5. **Lighting.** A hard key, weak fill and navy vignette look like a viewer preset. Use large soft sources, an environment with real structure, and eye reflections that match it. Fair's skin also overcorrected into matte foundation.

The board also lacks a true smile, a 70-year-old and a woman. Hemsworth is mid-speech, not smiling. Add all three before scoring those traits again.

## 4. Lane 22 clay

**Does it break the potato-head ceiling? Yes for creatures, only partly for humans.** The creature silhouettes are distinct. The heroes gain brow, cheek and jaw planes but keep nearly the same skull.

**Lean and Rugged are effectively one head.** Their face vertices differ by 1.8 mm on average (p95 3.2 mm). Jaw widths match within 1 mm at two heights: 144 vs 145 mm and 139 vs 139 mm.

| Clay | Critique | Fix |
|---|---|---|
| **Lean vs Elba** | Not lean: the lower face is as wide as the cheekbones (both 154 mm). The nose is too narrow and the lips too thin. | Narrow the jaw 15–20 mm and taper to the chin. Widen the nostrils, fill the lips, add heavier upper lids. |
| **Rugged vs Hemsworth** | Jaw corners bulge like pouches, the chin has a flat clipped shelf, and the folds look knife-cut. | Lengthen the face, pull in the jaw corners, square the chin softly, lower and straighten the brow. |
| **Heroine** | Best human silhouette, but gaunt: pinched nose, triangular cheek dents, forward lips, weak chin, permanent frown. | Remove the frown, fill the mid-cheek, soften the nose, bring the chin forward, add a lid crease. |
| **Mordor Orc** | Strongest character, with a good hooked nose. The forehead has dashes instead of folds, the cheeks show diagonal striping, and the ear tops look clipped. | Wrap continuous folds around the brow. Add eye bags, loose jowls, crooked teeth and far more asymmetry. |
| **Uruk-hai** | The mouth is a rounded-rectangle mail slot, and the jowls hang like bags. | Shape an uneven snarl with curled lips and bunched nose wrinkles. Turn the jowls into jaw muscle. Thicken the neck. |
| **Cave Troll** | Best profile: sloped skull and underbite. From the front, the brow is a visor slit, the mouth copies the Uruk's, and the jaw edge looks like a thin sheet. | Break up the brow, bulge the eyes and set them wider, sink the head into a shoulder hump, and add deep layered skin folds. |

**Wave B1: large forms**
- Separate Lean from Rugged by at least 8 mm p95.
- Vary skull width, height and back-of-head shape per character.
- Fix the jaw corners and both creature mouths.

**Wave B2: secondary forms**
- Add eyelid folds, nostril wings, lip edges, neck tendons and continuous wrinkles.
- Raise asymmetry, now only about 1–2 mm at peak.

**Judge by silhouette.** The reported 4–46× shape-power gains measure distance from the template, not likeness.

## Verdict

**HOLD.** M10 can go on the timeline as work in progress, led by the Fair eye macro. Don't ship the Orc until its lip texture is restored. Both GPU profiles are marked `contended: true`, so there is still no valid frame time.

Next, patch the scalp holes and Orc lips, then put the revised B1 heads under M10 skin. I expect that to reach about 7.2–7.5. Reaching 8.0 also needs new hair, a clothed bust and new lighting.
