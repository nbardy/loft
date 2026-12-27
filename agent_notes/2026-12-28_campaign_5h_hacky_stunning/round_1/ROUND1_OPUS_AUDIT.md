# Round 1 Independent Audit: "Hacky, Fast, Stunning"

**Verdict: no lane reaches AAA (9), and no lane proves the 5 ms budget.** The best frame is H03 at 6.8. Mean visual score is 5.2 and the top-three mean is 6.5. Round 1 did find cheap, attractive *shading*. It did not find finished hair, and hair causes most of the visual and frame-time failures.

**How I checked:** I viewed all 12 heroes at 1024×1024 and the variants sheet, which holds 15 tiles, not 17. I also read the profiles and the relevant shader source, and ran one extra H06 render with `impasto=0`. I saw stills only, so shimmer and motion are unjudged.

### Read the timings with care
- **Every lane is flagged `contended: true`.** None of these numbers can support a speed claim yet.
- **The GPU clock was not stable.** The load control read about 2.92 ms before every run, then 0.68 to 2.92 ms after.
- **N05 and H04 are probably overstated.** Their load control was still 2.92 ms at the end. N05 also drifted from 3.7 to 8.0 ms within its 120 frames.
- **Pass times overlap, so they can't be subtracted.** H06's passes sum to 19.6 ms inside a 12.3 ms frame, and H05's to 15.5 inside 11.0.
- **At p95, 0 of 12 lanes are under 5 ms.** The closest are H04 (5.53) and N05 (8.77).

## 1. Scores

| Lane | Visual | Cohesion | Biggest visible defect | Verdict |
|---|:---:|:---:|---|---|
| **N01** Coils + volume | 6.3 | 6.0 | Hair reads as grey steel wool: evenly scattered white wires, no clumps, loose waves instead of tight coils | **DOUBLE DOWN** (hair) |
| **N02** Shells and fins | 3.5 | 3.5 | Beaded rows and contour lines across scalp and beard, like a knitted cap | **KILL** |
| **N03** Arcane | 6.0 | 6.0 | Flat teal slab on the back of the head reads as a swim cap; horizontal scanline "brushwork" on forehead and neck | **FIX** |
| **N04** Penner skin | 5.7 | 6.0 | Skull outline shows as an arc through thin crown hair; cheek beard is a smudge | **FUSE** (skin) |
| **N05** Eyes and mouth | 6.5 | 6.0 | Square pixel blocks in lip and nose highlights; black vertical ticks on the upper lip; stair-stepped nostril shadow | **DOUBLE DOWN** (eyes) |
| **N06** Hair cards | 4.2 | 4.0 | Cards chopped off bluntly at the jaw, polygonal kinks in every loose lock, dotted lashes | **FUSE** (generator only) |
| **H01** Shinkai | 5.8 | 6.5 | Mauve shadow under the lip reads as a goatee; the sky is an empty gradient | **FIX** |
| **H02** Pixar | 3.8 | 4.5 | Face has almost no form: the nose dissolves and skin is one flat value; hard-edged patches on the crown | **KILL** |
| **H03** Spider-Verse | **6.8** | **7.5** | Solid cyan band along the jaw reads as a chin strap; semi-real eyes sit in a graphic face | **DOUBLE DOWN** |
| **H04** Matcap | 4.8 | 6.5 | Forehead wrinkles are wobbly scratches running the full width; bald and blank-eyed, so it reads as a viewport | **FIX** (bronze only) |
| **H05** Fake-bounce cinema | 5.2 | 5.0 | Skin pushed to saturated orange with a red ear; shadow-side beard looks like frost; skull arc visible | **FUSE** (light rig) |
| **H06** Rembrandt | 3.5 | 3.5 | Black speckle clusters over nose, eyes, ear and neck; a screen-door grid; no readable brushstrokes | **KILL** |

These are one critic's scores. Get owner votes before making the kills permanent.

## 2. Top 5 breakthroughs

1. **Graphic shading at about 1.1 ms (H03, H01).** Both portrait passes cost about 1.10 ms. They win because a stylized terminator is a design choice, so there is no photographic truth to miss. H03 is the only lane where line, dot, colour and background agree.
2. **Vertex-shaded coils plus a baked volume (N01).** 1.73M vertices draw in 1.78 ms. The `vol_off` variant goes pale and flat, so the 96×88×64 volume is what creates depth.
3. **Refracted eyes without rays (N05).** The iris sits behind the cornea and has a lit far side. Viewers look at eyes first, so this buys more realism per pixel than better skin would.
4. **Soft skin with no blur pass (N04, N01).** The terminator goes warm without screen-space halos on the ears and nose. It is believable at portrait distance.
5. **Colour rigs as nearly free drama (H05 `bladerunner`, N03).** The teal and amber variant has more mood than H05's own hero. It mostly changes light colours and directions, but it needs a saturation ceiling.

## 3. Top 5 failures

1. **The old strand groom sinks four lanes.**
   - N03, H01, H02 and H03 all draw the same 3,129,000 vertices, costing 11.1 to 11.8 ms each.
   - Vertex count alone does not explain it. N01 draws 55% as many vertices in about 15% of the time, on an equal or slower clock.
   - Overdraw and blending are the likely remainder. Test strand width against strand count before decimating.
   - The groom also looks wrong: all four lanes show the same crown seam and square-cut inner brows.
2. **Both replacement hair methods missed.**
   - **N06:** only 30,384 vertices, yet its hair passes total about 6.8 ms against a predicted 2.1 ms for the *whole frame*. The cost is the procedural strand pattern evaluated per pixel, including in two shadow passes. Seven rings per card cause the kinks.
   - **N02:** 20 blended layers cost 14.4 ms. Its cell jitter is limited to 0.30–0.70, which likely leaves the lattice visible as rows.
3. **H06 is broken before the paint filter runs.**
   - The speckle is still there with `impasto=0`, so it starts upstream of the brush filter. It follows creases and shadow edges, which suggests invalid values in the portrait lighting. I did not isolate the exact term.
   - The longest brush reach is about 3.4 px, too small to read as a stroke.
   - The linen weave repeats every 2.9 px, which produces the screen-door grid.
4. **H02 has no light direction.** A fully shadowed point loses only 14% of its key light (`mix(0.72, 1.0, 0.5)` = 0.86). Fill, bounce and ambient are then added on top. The softness is really missing contrast.
5. **Close-up and crown defects undercut the good male lanes.**
   - **N05:** optical skin channels use a single nearest-neighbour fetch, which matches the blocky highlights. Its nostril shadow uses 4 taps into a 768 px map.
   - **N04, H05, H06:** the scalp silhouette shows through sparse hair. N01's denser coils hide it.

## 4. Round 2 directive

**Stop making 12 separate looks. Build two heroes from shared parts.**

### Gate 0: fix measurement first (orchestrator)
- Profile through `agent-build --zero-contention`, with warm-up.
- Reject any run flagged contended, or whose load control moves more than 10%.
- Re-time N01, N05, H03 and H04 as the baseline.
- Pass mark: **p95 of 5 ms or less**, reported next to p50.

### Budgets (targets, not measurements)

| Pass | Stylized woman | Semi-real man |
|---|---:|---:|
| Key shadow | 0.15 | 0.3 |
| Face, eyes, mouth | 1.1 | 1.4 |
| Hair | 0.8 | 1.6 |
| Finish | 0.6 | 0.4 |
| **Total** | **2.65 ms** | **3.7 ms** |

A 2 ms full frame is not realistic next round. H01 and H03 already spend about 1.9 ms *before any hair*.

### The 12 lanes

**Wave A: shared parts**
1. **Sculpted clump hair (woman).** Opaque, depth-tested ribbons built from N06's generator, with 16 or more rings and tapered tips. No per-pixel strand pattern.
2. **Authored face-shadow map (woman).** Clean, designed shadow shapes for nose, lip and jaw. This removes H01's goatee.
3. **Coil hair v2 (man).** Group coils into clumps, darken the roots, tighten the curl, and cut bright guard hairs from 14% to about 4%.
4. **Fast skin (man).** Put N04's soft terminator on N02's `head_skin` pass, which took 1.24 ms on the same head. Add a proper beard shadow.
5. **Eye and mouth module.** Port N05 with filtered optical channels and a sharper close-up shadow. Add a flat painted-iris mode for the stylized lanes.

**Wave B: looks built on those parts**

6. **Spider-Verse v2.** Break the cyan jaw band into tapered shapes, vary ink weight, and use painted eyes.
7. **Arcane v2.** Strokes follow the form of the face at 15 to 40 px. Limit the teal rim to a thin edge.
8. **Shinkai v2.** Real cumulus clouds, a strong backlight, and a hair shadow across the forehead.
9. **Neon cinema (man).** The `bladerunner` rig on lanes 3, 4 and 5, with skin saturation capped.
10. **Bronze statue.** H04's patina variant with sculpted hair, a directional key and no scratch wrinkles.

**Wave C: integration and proof**

11. **Male hero.** Lanes 3, 4, 5 and 9 in one frame, with the full crown inside the frame.
12. **Female hero and motion test.** The best of lanes 6 to 8, plus a yaw sweep and expression change to expose shimmer, dot crawl and popping.

### Rules for every lane
- Do not use the 3.1M-vertex groom, shells, or per-pixel procedural strands.
- Submit one hero, one close-up, one opposite-yaw frame and one ablation.
- Check at 100% zoom for speckle, blocks, seams and the skull arc. Any one of them caps the visual score at 5.
- Stop a hair lane that is over 2.5 ms on its first clean profile.

### What counts as success
- **Judge the top-three mean, not the overall mean.** Dropping the three KILL lanes lifts the average from 5.2 to 5.7 with no new work.
- **Target:** move the top-three mean from 6.5 to at least 7.5, with both heroes under 5 ms at p95 on clean runs.
- **My expectation:** H03's line reaches about 7.8 and the male hero about 7.3. A gain of 1.0 is plausible. A gain of 1.5 needs both the new clump hair and the coil clumping to work first time.
