# Epoch 5 Adversarial Visual and Systems Audit

**Auditor:** Claude Opus, independent. **Date:** 2026-12-27.
**Scale:** 10 = indistinguishable from a photograph. 9 = Hellblade II / MetaHuman close-up. 7.5 = strong real-time game still. 6 = clearly CG. 5 or less = broken or uncanny.

## Verdict

- **0 of 12 lanes PASS.** No lane has both a visual score of 7.5 and timing that meets its own written protocol.
- **Best single frames:** D07 `open` at 7.7 and V04 `wide` at 7.5. **Best portrait frame:** E07 `elba_v` at 7.2.
- **No living portrait is close to 8.5.** The best portrait lane is S02 at 7.0.
- **Mean visual score is 6.4** over the 11 visual lanes (6.2 with the L01 test fixture included). Epoch 4 was 5.85.
- **Lighting is the smaller part of the portrait gap.** I put it at about 40–45% on E07 and S02, and 20–30% on V04's hero, R05 and D06. Section 2 gives the evidence and a cheap test that could prove me wrong.

### What I inspected

- All 36 live Metal stills in the 12 `metal/` folders, all 12 proof plates, and the Elba and Hemsworth reference photos.
- The raw 60-frame telemetry. I recomputed p95 for 22 of the 26 profiles and p50 for four. **All of them match the figures in the brief.** I did not recompute M09 armor, rock or flange, or the superseded first cheek run.
- The skin, hair and shadow code in E07, V04 and D06, plus matching sections of R05.

Two limits. `jq`, `shasum` and `git diff` were not available to me, so I did the statistics by hand from the arrays and compared module copies by line count, not by hash. All 12 proof plates are labelled as CPU replay, so scores rest on the Metal frames.

### Corrections to the brief

| Claim in the brief | What the evidence says |
|---|---|
| R05 frames `s0_man` … `s3_elder` | Those files do not exist. The frames are `brief_0` (man), `brief_1` (Silvan), `brief_2` (orc), `brief_3` (elder). |
| D06 `dressed_hero.webp`, `bare_clay.webp` | Those files do not exist. I scored `dressed_smile` and `clay_turn`. |
| M09 cloth is a "6.36× speedup" over M07 | Not supported. All six M07 profiles are contended and the framing changed. [M09's own report](../M09_fast_universal_sections/REPORT.md) says "no speedup can be inferred". The quiet 3.530 / 4.568 ms stands by itself. |
| M09 covers 7 domains on live Metal | Timing covers 7. Metal **pictures** exist for 3: cheek, seam and splinter. |
| S02 "17.43 mm nasolabial deflection" | 17.43 mm is the bead's total sideways travel. Removing crease resistance changes the path at that fold by **1.78 mm** ([report](../S02_sweat_tears_folds/REPORT.md)). |
| Only D06 missed its target | V04 wide, B07, R05's man and M09's cheek also miss their lanes' own p95 gates. D06 bare also misses its separate 6 ms gate, at 14.35 ms p95. |
| L01 `motion = 0.084 ms` | Not reproduced. The `motion` pass reads 0.017–0.065 ms in the frames I sampled. |

---

## 1. Executive scoreboard

**Gate rule, applied the same way to every lane.** PASS needs a visual score of 7.5 or more, plus the lane's own timing protocol (three quiet 300-frame blocks). FAIL means the delivered numbers miss the lane's own p95 gate. CONDITIONAL means the numbers fit but the protocol or the visual score is not met.

All delivered profiles are single 60-frame runs. `C` = contended, `Q` = quiet.

| Lane | Live Metal p50 / p95 (ms) | Own p95 gate | Visual | Ship-Gate | Biggest visual strength | Most damning remaining flaw |
|---|---|---:|---:|---|---|---|
| **E07** Speech heroes | Elba 7.393 / 8.554 C<br>Hemsworth 7.805 / 9.024 C<br>Elder 7.848 / 9.033 C | 12 | **6.8**<br>Elba 6.9 (`v` 7.2), Hemsworth 6.6, Elder 6.6 | **CONDITIONAL** | The `v` mouth shape on Elba: believable lip-to-incisor contact, short curls and silver beard | Neither likeness holds. Hemsworth is a generic wide-jawed man, and Elba's skin, nose and brow drift from photo 05 |
| **V04** Silvan in cathedral | Hero 7.408 / 8.506 C<br>Wide 11.612 / 12.775 C | 12 | **6.7**<br>Wide 7.5, Hero 5.9, Profile 6.2 | Hero **CONDITIONAL**<br>Wide **FAIL** (+0.78 ms) | Wide shot: leaf sprays, light shafts and mirror stream. The blob canopy is gone | Hero face is sullen, with a hard dark lip line and turned-down corner. Leaf shadow reads as bruising on the jaw |
| **W05** Lantern exchange | 7.827 / 10.892 C | 12 | **6.7** | **CONDITIONAL** | One warm lamp against blue dusk, with wet stone reflection. Best staging of the epoch | The handover itself: two hands merge into a coil of sausage fingers |
| **R05** Brief compiler | Man 12.759 / 17.006 C<br>Silvan 8.289 / 9.503 C<br>Orc 8.255 / 9.254 C<br>Elder 8.565 / 11.355 C | 12 | **6.1**<br>Man 6.5, Silvan 5.3, Orc 5.9, Elder 6.7 | Man **FAIL** (unstable run)<br>others **CONDITIONAL** | Four real characters from under 2 KB each. Up 1.7 from R04 | One skull shows through all four. The Silvan is a male head in a buzz cut with rope braids attached |
| **D06** Zero-GNM hero | Bare 13.01 / 14.35 C<br>Dressed 15.24 / 17.34 Q | Bare 6<br>Dressed 10 | **4.7** | **FAIL** (time and look) | 52 KiB of assets gives closed blinks, separate teeth and lashes | Mannequin: slab ears, bulb nose, tube neck, and a grin that sits on the face |
| **M09** Universal sections | Cheek 7.570 / 8.160 Q<br>Seam 3.530 / 4.568 Q<br>Flange 2.347 / 2.586 Q<br>Armor 4.308 / 5.247 Q<br>Splinter 4.333 / 5.303 Q<br>Rock 4.349 / 5.393 Q<br>Fork 4.872 / 5.797 Q | Cloth 7<br>others 8 | **5.9**<br>Splinter 6.8, Seam 6.6, Cheek 4.2 | 6 of 7 **CONDITIONAL**<br>Cheek **FAIL** (+0.16 ms) | Torn wood fibre at 100 µm replaces F04's noodles. The only fully quiet lane | Cheek: nose and mouth shadows are flat brown cut-outs, with a razor line for the fold |
| **K02** Membrane flight | 8.984 / 9.711 C | 12 | **6.8** | **CONDITIONAL** | Backlit wing membrane with veins and leaf shadows. Steadiest contended run | The glider's body is a toy owl between superb wings. The fawn still has ball-joint knees |
| **A06** Coloured aperture | 6.014 / 7.254 C | 12 | **6.8** | **CONDITIONAL** | Cobalt and amber light through real leaded glass. Shuttered frame shows no coloured light | The figure: an armless egg-shaped cape, dotted eyebrows and aliased hair |
| **B07** Hood release | 9.768 / 13.896 C | 10 | **5.8** | **FAIL** (+3.9 ms, unstable run) | Hood cloth has weight, a rolled hem and stitching | Two loose curls look like bent wire pretzels, which is the lane's whole subject |
| **D07** Split geode | 7.382 / 9.482 C | 10 | **7.3**<br>Open 7.7, Closed 7.0, Cracking 6.4 | **CONDITIONAL** | Open geode: crystal cavity, banded rind and matching halves. Best object in the campaign | While cracking, the halves look like thin paper shells with nothing inside |
| **S02** Sweat and tears | 9.634 / 10.364 C | 12 | **7.0**<br>Wet 7.0, Dry 6.9 | **CONDITIONAL** | Best skin so far: pores, age spots and wet highlights that sit on the form | The nasolabial fold is a black gash, and the "78-year-old" reads about 55 |
| **L01** Stdlib bundle | 2.509 / 4.221 C | 8 | **4.0** (test fixture) | **CONDITIONAL** | Five modules link and run together | Its `section`, `implicit` and `corrective` are not the versions M09 and D06 ran |

### Timing: the numbers are honest, but several runs are not steady

18 of the 26 profiles are flagged contended. The p50 below is the median over a drifting run, so it is not a steady-state cost.

| Run | First 20 frames, median | Last 20 frames, median | Reading |
|---|---:|---:|---|
| W05 | 10.13 | 6.43 | Still falling when sampling stopped |
| R05 man | 13.94 | 10.37 | Peaked at 19.2 ms. Unusable |
| R05 elder | 9.90 | 7.75 | Settling |
| E07 Hemsworth | 8.56 | 6.97 | Settling |
| E07 Elba | 7.67 | 6.77 | Settling |
| A06 | 6.89 | 5.52 | Settling |
| D07 | — | — | Alternates between about 5 ms and 9 ms. The 7.38 median falls between the two groups |
| B07 | — | — | Climbs from 7 to 15 ms and back. Load or pose, cannot tell |

**Likely cause for many of the flags.** The "before" load control reads almost exactly 2.918 ms at 1024² or 4.309 ms at 1536×1024 in nearly every contended run. The "after" control often returns to the quiet level. That repeated 4.3× ratio looks like a GPU waking from a low clock, not another process. This is an inference, not a proven cause. The threshold in the harness is 1.10 ms and should stay there.

---

## 2. Fast-pass shader versus underlying model

### The split

These are my judgements, good to about ±0.3 points. They are not measurements.

| Frame set | Score | Gap to 9.0 | Lighting | Shape, groom, texture | Best case if only lighting is fixed |
|---|---:|---:|---:|---:|---:|
| E07 (three heroes) | 6.8 | 2.2 | 0.9 (41%) | 1.3 (59%) | 7.7 |
| S02 | 7.0 | 2.0 | 0.9 (45%) | 1.1 (55%) | 7.9 |
| V04 hero | 5.9 | 3.1 | 1.0 (32%) | 2.1 (68%) | 6.9 |
| R05 (four briefs) | 6.1 | 2.9 | 0.8 (28%) | 2.1 (72%) | 6.9 |
| D06 | 4.7 | 4.3 | 0.8 (19%) | 3.5 (81%) | 5.5 |

**Lighting alone does not get any portrait to 8.5.**

### Why I put more weight on the model

1. **One light model, a two-point spread.** E07 and R05 use nearly the same skin and hair lighting, down to shared constants. Their frames run from 5.3 (R05 Silvan) to 7.2 (Elba `v`). That spread comes from shape, groom and texture.
2. **Same head, same light, different mouth.** `elba_v` beats the Elba smile by 0.3. The expression costs the points.
3. **The flaws survive in clay.** S02's bare relief already has the nasolabial trench. V04's clay already has the pinched mouth corner and jowl scallop. D06's clay already has the slab ear, the worm-like neck cords and the broken nostril base.

### What the lighting really lacks

Line numbers are in [E07 portrait.wgsl](../E07_photoreal_speech_heroes/portrait.wgsl).

| Defect | Where | What it does to the picture |
|---|---|---|
| **No occlusion between 3 mm and about 40 mm.** Screen-space occlusion reaches 9.7 px, or 3.0 mm. Below that is per-vertex curvature. Eye sockets and the under-chin are painted gradients | 153, 566, 579, 830–840 | Nostrils, eyelids, lip underside and chin do not sit in shade. This is the largest lighting loss |
| **No bounced light.** Ambient is a constant colour plus normal terms | 580 | The shadow side goes flat. Shirt, neck and cheek never tint each other |
| **The rim light has no shadow.** Only the key light is tested | 316–346, 581 | Ears, jaw and neck glow where they should be blocked |
| **One specular lobe, with constant reflectance and no reflected surroundings** | 591–598 | Waxy forehead and nose patches |
| **Hair has one highlight and no multiple scattering.** It is shaded from a skull-shaped ellipsoid. The density grid is 1.75 mm across but 28 mm per depth slice | 202–207, 622–638 | Beard strands read as pale sticks. Dark hair has no depth |
| **Skin scattering stops at 1.9 mm** | 832–848 | Red bleed at the shadow edge is too tight |

**The "hard shadows" charge is only partly right.** E07 already widens its key shadow with blocker distance, up to a 5.9 mm radius. The clamp is too tight for a studio softbox, which is why the elder's nose shadow lands on the cheek as a dark patch. V04's dapple and D06's 384² map are the cruder cases. D06 also casts no shadow from hair or collar.

### What is truly shape, groom or texture

- **Wrinkles are painted into the skin colour** (E07 lines 565–568). They stay as brown lines however the light moves.
- **E07 Elba:** even, bright teeth, a pale line on the lower lid, and widely spaced beard strands standing off the cheek. The Metal skin also looks lighter and more orange to me than the CPU plate. That needs a pixel comparison.
- **E07 Hemsworth:** jaw too wide, eyes dull, mouth flat, moustache detached from the beard.
- **E07 and S02 elder:** black crack at the fold, full cheeks and dark stubble on a supposed 78-year-old, smeared ear hollow, blurred temple hair beside crisp crown hair.
- **S02 water:** beads are near-uniform rings scattered evenly, with scratch-thin trails. They never merge.
- **V04 hero:** scalloped hairline, holes in the hair showing background, faceted shoulder outline, smeared cloth.
- **R05:** the same nose, mouth and brow on every character. The orc is the man with tusks and green skin.
- **D06:** everything listed above, plus contour rings around the ear in clay.

### The test that would prove me wrong

Take E07's posed triangles for one frozen view. Keep the skin colour and hair. Render one offline frame with full bounced light and soft area shadows. Score it blind beside the live frame.

- **8.3 or higher:** I am wrong. Put all remaining effort into lighting.
- **Below 7.9:** the model is the limit, and no lighting pass will save it.

Do this first. It is one frame and it decides where the last two hours go.

---

## 3. Top 5 mandatory fixes for Epoch 6

**Expectation:** fixes 1 and 2 together should bring one portrait to about **8.0–8.3**. 8.5 is a stretch. **9.0 is not reachable in two hours**, and any report claiming it should be treated as grade inflation.

### 1. Finish one hero: the S02 elder

It has the best skin, and as an original character it has no likeness to miss. Stop spreading work over three heroes.

- Replace the nasolabial trench with a wider, shallower fold that fades toward the chin. In clay it must not go black from any light angle.
- Make 78 look like 78: thinner cheeks, looser jowl and neck, white stubble with few dark hairs.
- Move wrinkles from skin colour into relief.
- Eyes: visible iris detail, a clear catchlight, a soft lid shadow on the eyeball. Remove the pale lower-lid line.
- Match temple hair sharpness to the crown. Rebuild the smeared ear hollow.
- Vary bead size, let beads merge, and break up the trails.

**Accept when:** the clay frame scores 7.5 by itself, and the dressed frame scores 8.0 from a blind reviewer.

### 2. Add real mid-range occlusion and one bounce

The speech poses are a blend of four fixed stops, so this can be computed offline and blended at run time.

- For every skin, gum and tooth vertex, store visibility and one bounce as 9 coefficients in 3 colours, per stop. At half precision that is about **16.7 MB per subject** (54 B × 77,132 vertices × 4 stops).
- Use it in place of the constant ambient and the painted socket and chin gradients.
- Give the rim light a shadow test.
- Hair: add the shifted second highlight and light through the strand, plus scattering from accumulated density. Raise depth slices from 16 to 64.
- Skin: add a second, tighter specular lobe.

**Accept when:** nostrils, lids and under-lip darken in clay without painted gradients, and the frame stays under **10 ms p95** in a quiet run. Head turn is not covered by the four stops, so check for errors at ±50°.

### 3. D06 → D08: fix the trace pass, or demote the lane

In the four dressed frames I sampled, `trace` takes **12.1–13.0 ms** of about 15 ms. Everything else is about 2.4 ms. A median under 8 ms needs `trace` near 5.3 ms. A **p95** under 8 ms needs it near **4.6 ms**, because D06's p95 runs 14% above its median.

- **Split it first.** Ray marching, hair and shading are all inside one `trace_pixels` pass ([D06 shader](../D06_tiled_zero_gnm_hero/d06_tiled_zero_gnm_hero.wgsl), lines 1046–1083). Nobody can say today which one is slow.
- Then find a safe start depth per 8×8 tile, march smooth interior areas at half rate, and refine with the exact surface gradient. Keep full rate at outlines, lids and lips.
- Keep the zero-mismatch check against the exhaustive version for the full-rate path. State the error for the half-rate path.
- Rebuild ears, nose base and neck in clay before adding any more skin detail.

**Accept when:** dressed p95 is under 8 ms quiet and clay scores 6.0. **If clay is still below 6.0, use it for distant crowd heads and stop calling it a hero.**

### 4. Fix the shared Silvan head and the hands

V04, A06 and B07 all use the same Silvan carrier, so one repair lifts three lanes.

- Relax the mouth: level corners, a softer lip line, no scowl. Compare with the Tauriel reference in clay first.
- Soften the hairline, close the holes in the hair, and smooth the faceted shoulder outline.
- Give A06's figure arms and shoulders. Fix its dotted eyebrows.
- B07: replace the two wire loops with tapered locks of many strands.
- W05: rebuild the grip with separate thumbs, knuckles and finger lengths. Those hands are the subject of the shot.
- V04 wide: cut at least **0.8 ms**. The mirror pass alone costs about 3 ms. Give the figure feet and a clear waterline.

**Accept when:** the V04 hero reaches 7.0 and the wide shot is under 12 ms p95 quiet.

### 5. Re-time everything properly, then promote only what is proven

**Timing**

- Warm the GPU **before** the first load control. Repeat until two controls agree. Keep the 1.10 ms threshold.
- Run three quiet blocks of 300 frames, as every lane's own `metal.sh` already specifies.
- Rerun B07, D07 and R05's man first. Their current numbers cannot be used.
- Ship plates built from Metal frames.

**Promotion.** `stdlib/continuum/` does not exist in the main tree yet, and the lane copies have drifted:

| Module | Copies, by line count | Decision |
|---|---|---|
| `load` | D06, E07, S02, L01: all 67 | **Promote** after a hash check |
| `attachment` | E07, S02, L01: all 27 | **Promote** after a hash check |
| `water_film` | M09 22, D07 22, B07 23, S02 49 | **Merge, then promote.** It has the most real users and is missing from L01 |
| `section` | M09 **764**, L01 **89** | **Hold.** The bundle does not contain the code that was timed |
| `implicit` | D06 100, L01 120 | **Hold** until D06 runs on the bundled version |
| `corrective` | D06 49, L01 33 | **Hold** until D06 runs on the bundled version |
| `membrane`, `transmission`, `fracture`, `strand_contact` | One user each | **Hold** until there is a second user |

For `stdlib/engines/`, promote **one** portrait engine. E07, S02 and R05 carry closely related portrait shaders, and three copies will drift. Use R05's brief format as the interface and its original characters as the examples. Keep the named actors out of the library. Add nothing to `crates/`.

**Accept when:** each promoted module has two real users importing the same file, with matching hashes and unchanged frames.

---

## Appendix: frame notes behind the scores

- **V04 wide:** the best environment so far. A far trunk has a ruler-straight edge at x ≈ 838 that looks like a compositing seam through the shafts. The back arch is visibly polygonal, reflections have stair-stepped edges, and rocks carry a speckle pattern.
- **W05:** strong lamp glow and armour. The cloak's shadow edge is saw-toothed, the orc's face crumples in the light, and the courier's hood has black lace-like fringing.
- **K02:** the membrane shadow boundary has visible steps. The fawn is the Epoch 4 toy, reused.
- **A06:** the light shaft starts in mid-air about 70 px to the right of the glass. The projected pattern sits on the cape like a decal.
- **B07:** the inner collar is a jagged torn edge. In `hood_000`, pale strands lie across the outside of the hood. The zero-piercing test covers hair against the moving hood only.
- **D07:** a black hairline remains when closed, a small pyramid sits oddly on the surface, and the open halves appear to hover above their shadows.
- **M09 seam:** convincing weave, but the stitches are identical curved pegs and block-shaped shading steps show when wet.
- **M09 splinter:** good fibre breakup. Edges are dotted with aliasing, and the background planks are flat.
- **L01:** a teal bean with a stitched strap. Useful as a link test and says nothing about visual quality.
