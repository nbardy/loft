# Round 3 Independent Audit: "Hacky, Fast, Stunning"

**Verdict: Round 3 misses the visual gate.** The top-three mean across distinct styles is **7.3**, against a target of 7.6. The best frame is 7.4, up from 7.2. The male hero is the round's real win (6.4 → 7.3), but it still misses 5 ms.

**How I checked:** I viewed all four sheets and most of the full-size frames, read the shaders, and recomputed timings from the raw GPU stamps. I also rendered nine looks at one shared turn speed, tested three fixes on scratch copies, and timed the male neon and macro views. Campaign files are untouched.

## 1. Scores

Speed is overlap-corrected p95 in ms: your figure, then mine from the raw stamps.

| Lane | Visual R2 → R3 | Cohesion | 100% zoom, angles and motion | p95 (≤ 5 ms) |
|---|:---:|:---:|---|---|
| **N04** Spider-Verse v3 | 7.2 → **7.4** | 7.9 | Cleanest face, real skyline, smirk works. Hatched neck shadow reads as a purple turtleneck; highlight has comb-tooth edges; brows thinner and weaker than v2 | 3.07 / 2.85 **Pass** |
| **N06** Male neon v3 | 6.4 → **7.3** | 7.4 | Stray lines gone, beard joined up, rim visible at thumbnail size. Cyan hits the hair but not the ear or neck; at opposite yaw the hair is separate gold tufts on bare scalp | not in brief / 5.87 **Fail** |
| **N06** Male studio v3 | 6.4 → **7.0** | 7.0 | Best skin and eyes so far. Pale smear on the nose bridge; oversized pink lips; beard is loose wires in macro; vacant open mouth | 6.13 / 6.01 **Fail** |
| **N05** Arcane v3 | 7.1 → **7.2** | 7.6 | Lamp and teal mist finally light her. Dark hole and gold comb marks at the crown; lumpy under-eyes age her; less visible paint than v2 | 3.36 / 3.36 **Pass** |
| **H04** Clay v3 | 6.6 → **7.1** | 7.5 | Most believable material. Stair-stepped shadow edge on the neck; broken shards of hair behind the temple | 2.04 / 1.84 **Pass** |
| **H04** Bronze v3 | 6.4 → **6.8** | 6.9 | Strong metal face. Patina is one teal patch over the parting, not in the recesses | not timed |
| **H04** Marble v3 | 5.6 → **5.8** | 5.8 | Veins look like pen lines and cracks; hair looks translucent | not timed |
| **H03** Shinkai v3 | 6.6 → **6.7** | 6.3 | Good eyes and blue sky. Clouds are stacked pebbles; the sky still doesn't light her | 2.64 / 2.62 **Pass** |
| **H06** Brooklyn | 7.2 → **5.6** | 5.5 | Grey-white skin, **no pupils**, shoulders cut off, windows in diagonal stripes | not timed |
| **H06** Zaun | 6.5 → **5.4** | 5.2 | Bleached face, blurry railing, no depth | 3.09 / 3.04 **Pass** |
| **H05** Five characters | new, **5.2** | 5.5 | Orc in Spider-Verse is good (6.6). Elba in Spider-Verse is broken (4.5). Every Arcane tile is covered in black specks (4.0) | Elba 4.99 / 4.75, Orc 2.12 / 2.07, Elf 2.19 / 2.08 **Pass** |

**Shared by the N04, N05, H03, H04 and H06 women:** the hairline roll reads as a padded headband. Loose face strands float off the temple, and lashes break into a few spikes.

## 2. Corrections to the brief

**The flicker numbers aren't comparable.** Each lane turns the head at a different speed, and Shinkai barely moves. I re-measured every look at 0.5° per frame:

| Look | Reported | Turn per frame in that test | At equal speed |
|---|---:|---:|---:|
| Shinkai | 0.224% | 0.07° | **2.78%** |
| Spider-Verse | 2.578% | 0.56° | **3.38%** |
| Arcane | 1.008% | 0.40° | **1.67%** |
| Zaun / Brooklyn | 0.415 / 0.324% | 0.33° | **0.93 / 1.05%** |
| Clay / Bronze | none | – | **1.69 / 2.81%** |
| Male studio / neon | none | – | **3.81 / 4.40%** |

- **No look passes 0.3%.** H06 scores lowest partly because it is so low in contrast.
- **Where it flickers:** loose face strands in both N04 and N05, then ink edges and freckles (N04) and gold highlights (N05). On the male it is the beard and hairline.

**Other corrections:**
- **"One zero-hack core" is only half true.** The core has no character names or landmarks, but N04 and N05 don't use it. The flagship looks have not been shown to generalize.
- **The H06 wash isn't fog.** The tone curve squeezes skin colours that were already near full brightness.
- **Some sheet labels are borrowed.** Male neon and Brooklyn show another variant's timing.
- **Speed is still provisional.** Every run is flagged contended, including mine.
- **No lane looked at its own work.** All seven reports say no render was run, and several still claim defects "100% fixed". Round 2 explicitly required self-review.

## 3. Gate check

| Test | Result |
|---|---|
| Top-three mean ≥ 7.6, distinct styles | **No: 7.3** (7.4, 7.3, 7.2) |
| Male hero clearly better | **Yes:** +0.9 neon, +0.6 studio |
| Male hero ≤ 5 ms p95 | **No, but closer:** 6.01, from 7.16. 18% of frames exceed 5 ms, down from 38% |
| Male macro ≤ 5 ms p95 | **Yes:** 3.80 |

Round 2 predicted a best frame of 7.9, a mean of 7.7 and a male hero of 7.2. Only the male got there.

## 4. Round 4 directive

### Gate 0: apply before any lane starts
I tested the first three on scratch copies, and all three work.

1. **Arcane specks.** `sc_gouache_layer` returns zero wherever no brush dab lands, which multiplies the colour to black. Start `acc` at `vec4f(0, 0, 0, 1e-5)` and `wsum` at `1e-5`, then return `acc / wsum`. Near-black pixels went from 206 to 0 on the woman and 183 to 0 on Elba.
2. **Elba's black halo.** `develop` in `r3_h05_char_man.wgsl` gives hair a depth at the centre pixel only, so its neighbours read as sky and the hair is inked solid. Treat neighbouring hair as joined. The halo goes, but the hair still looks thin and pink over the scalp.
3. **H06 wash and missing pupils.** Lower exposure from 1.16 to 0.80 and only compress above 0.8. Narrow the eye glint from `0.905–0.955` to `0.985–0.993`. Colour and pupils return, though the skin is still pale.
4. **One motion test for all:** 0.5° per frame, same yaw range, every look. Also render a supersampled reference to find the lowest flicker this metric can give.
5. **No render, no report.** Each lane attaches its own 100% crops at three yaws.

### Wave A: shared parts and speed

| Lane | Job | Pass mark |
|---|---|---|
| **R4-N01** Hairline | Replace the headband roll with tapered roots; close the crown hole | No band visible at yaw −32, 0 and 28 |
| **R4-N02** Stable strands | Fewer, wider face strands with wider alpha edges; fade ink on them | Flicker at least halved in N04 and N05 |
| **R4-N03** Male speed | Cut coil segments from 12 to 8 at portrait distance, keep 12 for macro | p95 ≤ 4.5 ms, studio and neon |
| **R4-H01** Brows, lashes, neck | Restore v2's bold brows; joined lash shapes; open up the neck shadow | No turtleneck at thumbnail size |
| **R4-H02** Male hair and light | Darken the scalp between tufts; fill the beard; put cyan on ear and neck | No bare scalp at yaw −30 |
| **R4-H03** Style modules | Move the N04 and N05 looks into shared modules | Woman matches her current hero frame |

- **Why coils for male speed:** macro has the same head but far fewer coils on screen, and its p95 is 3.80. That points to coils, but it isn't proven.
- **Skip far-side culling.** It would remove only about 5–12% of coils.
- **The head pass still matters.** It measures 1.90 ms against the 1.22 its report predicted.

### Wave B: final looks and packaging

| Lane | Job |
|---|---|
| **R4-N04** Spider-Verse | Clean highlight shape, stronger pose, freckles fixed in size |
| **R4-N05** Arcane | Bring back v2's visible strokes, smooth the under-eyes, remove the gold combs |
| **R4-N06** Male hero | Neon as the lead. Remove the nose smear, reduce the lips, close the mouth |
| **R4-H04** Clay and bronze | Soften the neck shadow edge, repair the temple shards, move patina into real recesses. Drop marble |
| **R4-H05** Characters | Orc, Elba and Woman on the shared modules. Drop Elder and Elf unless they get hair |
| **R4-H06** Package | Build the `stdlib/` pack and one example scene per look |

**Cut from Round 4:** the separate H06 worlds, since N04 and N05 already have better backgrounds. Keep Shinkai as is, or give it one attempt with a painted cloud image instead of stacked circles.

### Packaging
- **Remove duplicates first.** `warped_head_rotation` and `eval_face_shadow` are each defined in five files, and each flagship shader runs to 900–1,900 lines.
- **Suggested layout:** comic, painterly and sculpture looks in `stdlib/styles/`, clump and coil hair in `stdlib/groom/`, ink in `stdlib/post/`. Check the existing `materials/continuum_bronze` before adding another bronze.
- **Keep face landmarks in the example scenes**, not the shared modules.
- **Watch `crates/`.** The tree already has uncommitted edits in `crates/loft-passes`. I don't know whose they are, so keep them out of the packaging commit.

### What to expect
- **Realistic Round 4 result:** best frame about 7.9, top-three mean about 7.7, male hero about 7.6.
- **Four or five looks at 8.0–8.6 is not realistic in one round.** These fixes remove defects. Passing 8 needs stronger face design and expression, which no lane has shown yet.
- **Flicker under 0.3% may be unreachable at 0.5° per frame.** Use the supersampled reference to set the final target. Until then, aim for 1.5% on Spider-Verse and 0.8% on Arcane.

These are one critic's scores. Get owner votes before making any cut permanent.
