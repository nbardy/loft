# Epoch 1 ship-gate audit: roster 6.8/10, 3D universe 6.7/10. HOLD.

**The beauty score barely moved.** The shadows are fixed and the creature relief is real. But the best parts sit in separate scenes, and the hair still reads as wigs.

I viewed every listed image, plus the Fair, Troll, Elba E01 and C02 standalones and the D02 90° and 180° views. Scores are my eye. Pixel counts come from hand-placed crops, so treat them as approximate.

**Three problems with the brief**
- **Baselines:** several of your numbers don't match my saved audits. I use the saved ones: Fair 6.4 (not 6.7), Mordor 6.6 (6.8), Uruk 6.8 (6.6), Troll 6.5 (6.7), Basalt 6.0 (7.0), Spaceship 6.5 (6.3).
- **"Uruk/Mordor A02+C02" doesn't exist as a render.** C02 has no groom, armour or A02 light, so I scored the two separately.
- **The 8.69 ms F02 frame isn't the A02 image.** It uses different optics and brings back the black eye sockets.

## 1. Scores

| Asset | Prior | Now | Δ | Why |
|---|---:|---:|---:|---|
| Elba A02 | 7.3 | **7.5** | +0.2 | Best portrait. Shadows are open and cheek skin is good, but the eye whites glow and the hair is slivers |
| Elba A02+B02 | 7.3 | **7.2** | −0.1 | Better silver beard. The crown is flat olive moss with white worms, and the lashes fade |
| Elba F02 | 7.3 | **7.4** | +0.1 | Punchy contrast, but the lids are crushed to black again |
| Fair E01 | 6.4 | **6.5** | +0.1 | Slightly narrower, but still a puffy, worried stranger in a hair helmet |
| Heroine E01, Groom v5 | 5.6 | **6.0** | +0.4 | The face is much better; the hair is black scribble |
| Heroine E01, B02 blonde | 5.6 | **6.2** | +0.6 | Hair finally has volume, but it reads as straw. Brows turn grey and lashes vanish |
| Uruk A02 | 6.8 | **7.0** | +0.2 | Darker skin works. Old chalk and nose sliver remain |
| Uruk C02 | 6.8 | **6.8** | 0 | Better chalk edges on felt-like, blotchy skin |
| Mordor A02 | 6.6 | **6.6** | 0 | Readable, but now waxy and less menacing |
| Mordor C02 | 6.6 | **7.0** | +0.4 | First real snarl; the mottling hurts it |
| Cave Troll A02 | 6.5 | **6.4** | −0.1 | Pastel toy, still covered in "bird tracks" |
| Cave Troll C02 | 6.5 | **7.0** | +0.5 | Cracks finally connect |
| D02 Basalt | 6.0 | **6.6** | +0.6 | True hexagons, but plaid tops and drawer-like overhangs |
| D02 Forked Tree | 7.8 (bark) | **6.9** | −0.9 | Real 3D form, but amputated stubs and weaker bark than C3 |
| D02 Intake | 6.5 | **6.7** | +0.2 | Good bezel, but it reads as a window air conditioner |
| **Roster, integrated A02 frames** | 6.7 | **6.8** | +0.1 | Elba, Fair, Mordor, Uruk and Troll; 6.7 with the Heroine |
| **Roster, best frame of each** | 6.7 | **7.0** | +0.3 | Not shippable, because the scenes are separate |
| **3D universe** | 7.0 | **6.7** | −0.3 | The same three domains averaged 6.8 in C3 |

The old 6.8 roster score included eye macros, which weren't supplied this time. The like-for-like portrait baseline is 6.7.

## 2. Verified breakthroughs

1. **Crushed shadows are fixed (A02).** The share of face pixels at luma 8 or below fell on every head. Uruk's figure includes his open mouth.

| | M12.5 | A02 |
|---|---:|---:|
| Elba | 14.2% | **0.4%** |
| Mordor | 11.5% | **1.8%** |
| Troll | 16.2% | **4.1%** |
| Uruk | 12.7% | **8.5%** |

2. **Mordor's folds are real relief (C02).** They hold up in the grey clay control and carry the expression.
3. **Troll cracks form a network (C02).** They now read as fractured hide instead of scattered Y-shaped stamps.
4. **Uruk's colour and chalk improved, in different scenes.** A02 cut median face luma from 108 to 77. C02 broke up the chalk edge and removed the nose sliver.
5. **D02 is truly 3D.** Turning it reveals new sides, daylight under the roots and a deep cavity. This is a gain in capability, not beauty.
6. **F02 is faster on a still frame.** Elba's p50 went from 16.10 ms (A02) to 10.10 ms, though the two images differ.

## 3. Top 7 blockers to 8.5

1. **Hair is still a wig on everyone.**
   - Hairlines are hard cut-outs, and strands are thick, opaque slivers.
   - The Heroine's hair balloons off her skull in two lobes, with see-through sides and comb-like shadows on her cheek.
   - B02 changed the shading, not the silhouette.
2. **Likeness fails.**
   - **Fair:** the face is too wide and soft, and the raised inner brows look worried.
   - **Elba:** A02 lacks the heavy lids and half-smile. E01 has better brows but wide, staring eyes.
   - **Heroine:** she has none of her reference's freckles.
   - E01's own report says one photo constrains only about 8–10 of 81 shape dimensions.
3. **No single frame has the best of everything.** C02 skin, A02 light, B02 hair and F02 speed have never all been in one image.
4. **Performance fails once anything moves or B02 is on.** Every row below is only 40 frames and marked contended.
   - B02's resolve pass alone is 48.6 ms at p50. Fair's standalone groom took 59.7 ms uncontended, so contention isn't the cause.

| Scene | Min | p50 | p95 |
|---|---:|---:|---:|
| Elba F02, still | 8.69 | 10.10 | 11.07 |
| Elba F02, moving | 11.52 | 12.65 | **13.66** |
| Troll F02, moving | 5.96 | 15.51 | **17.29** |
| Elba A02+B02 | 55.30 | 59.67 | **64.01** |

5. **Creature surfaces still look procedural.**
   - **Troll:** the main shoulder cracks run in parallel diagonal strips. A new zipper-like serrated seam runs from ear to chin.
   - **Mordor:** the blue patches look like frost decals, and the brow folds look like corduroy.
   - **Uruk:** the chalk holes look like thresholded noise, and the palm ends in a straight cut.
6. **Eyes and mouths break the illusion.**
   - A02's eye whites are too bright, with stair-stepped corners.
   - In F02, 37–46% of Elba's eye area is at luma 12 or below, against 4–7% in A02.
   - Creature mouths are black voids with evenly spaced denture teeth.
7. **Obvious pixel defects remain on Metal.**
   - **Armour dashes:** A02 reports a 98–100% reduction on its CPU replay. On Metal I count only 34–40% fewer dash pixels. Of those left, 82–92% sit where they did in M12.5, so the shadow cause I suggested last time looks wrong.
   - **Tree:** a broken black rim line follows the silhouette, with roughly 150–590 near-black pixels per panel.
   - **Basalt and intake:** the basalt tops show a woven plaid. The intake has stretched rivets and hard-edged pale rectangles inside.

**D02 caveats:** the "6 KiB" covers only the shape programs. The scene allocates 70.69 MiB, including an accelerator baked for four fixed camera angles. Its 11.80 ms is a contended minimum; p95 is 15.35 ms.

## 4. Top 5 fixes for Epoch 2

Score gains are my estimates.

1. **Merge C02 into the A02 creature scenes (+0.3 to +0.5 per creature).**
   - Rebake A02 lighting on the C02 meshes, then add groom and armour.
   - Cut the fill on Mordor and the Troll, and replace Mordor's blue patches with soft, broken bruising.
   - Break up the Troll's parallel cracks and close the jaw seam.
   - Find the dashes by comparing Metal and CPU at the same pixels. Check geometry and part seams first. **Gate:** zero dashes on Metal.
2. **Rebuild the hair shape, then make B02 affordable (+0.3 to +0.5 on the humans).**
   - Regroom the Heroine close to the skull, with layered clumps and fine tips. Thin every hairline.
   - Keep brows and lashes on Groom v5.
   - B02 has no opacity exit, so stop once 2% of the light remains. **Gate:** resolve at or below 4 ms p95. If it stays above 8 ms, move scattering to per-strand prelight.
3. **Sculpt the faces by hand from several references (+0.4 to +0.6 on Fair).**
   - Stop single-photo fitting.
   - **Fair:** leaner lower face, defined jaw, low straight brow.
   - **Elba:** heavy lids and slight asymmetry.
   - **Heroine:** freckles.
   - **Gate:** blind recognition by people who haven't seen the work.
4. **Make F02 render the A02 image, and fix the eyes there (+0.2, and an honest frame time).**
   - `roster_elba_static_both.loft` already targets this, but it has no Metal render.
   - Add a soft lid shadow, darker eye whites and antialiased lid edges. **Gate:** 5–15% of the eye area at luma 12 or below.
   - Profile it moving: 3×300 uncontended frames, p95 at or below 12 ms.
5. **Turn D02 from a proof into art (+0.5 to +0.8).**
   - Fix the tree rim first; I suspect normal sampling across the silhouette. Then fix the stretched surface noise.
   - **Basalt:** mix 5- to 7-sided columns, pack them tightly and break the caps.
   - **Tree:** taper the limbs and bring back C3's bark depth.
   - Put all three on a ground plane with contact shadows.

**Verdict:** if all five land, I'd expect the roster at about 7.5 and the universe at about 7.3. Reaching 8.5 also needs convincing likeness and hair. Do fix 1 first, because most of its parts already exist.
