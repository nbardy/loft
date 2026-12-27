# Final Audit: "Hacky, Fast, Stunning" (Rounds 1–4)

**Verdict: the campaign delivered the speed and narrowly missed the visual gate.**
- **Visuals:** the top-three mean is **7.5** against a 7.6–7.7 target. The best frame is **7.6** (Male Neon), not the 7.8–8.0 in the brief.
- **Speed:** all 11 listed timings pass 5 ms. However, Arcane-style Orc and Elba were never timed, and **both fail**.

**How I checked:** I viewed all five sheets and 14 Round 4 frames at full size. I recomputed timings from the raw GPU stamps, re-measured flicker at 0.5° per frame, and timed views the brief left out. No campaign files were changed.

## 1. Final scorecard

Speed is p95 in ms: the brief's figure, then mine from the raw stamps.

| Look | R1 → R2 → R3 → **R4** | Cohesion | 100% zoom, angles and motion | p95 (≤ 5 ms) |
|---|:---:|:---:|---|---|
| **Male Neon** | 6.5 → 6.4 → 7.3 → **7.6** | 7.8 | Best light and hair of the campaign. The gold rim is a separate strip behind a black seam; the mouth is a slit with grey fragments; flicker got worse | 3.91 / 3.94 **Pass** |
| **Spider-Verse** | 6.8 → 7.2 → 7.4 → **7.5** | 8.0 | Open neck, bold brows, better pose. Weaker ink than R3, near-white skin, jigsaw highlight at the parting | 2.51 / 2.49 **Pass** |
| **Male Studio** | 6.5 → 6.4 → 7.0 → **7.4** | 7.3 | Nose smear gone, good skin and eyes. Same mouth; slab-like brows | 3.91 / 3.93 **Pass** |
| **Arcane** | 6.0 → 7.1 → 7.2 → **7.3** | 7.7 | Opposite yaw has the best paint. The hero view still has heavy under-eye folds and torn gold plates in the hair | 3.25 / 3.20 **Pass** |
| **Rodin Clay** | 4.8 → 6.6 → 7.1 → **7.2** | 7.4 | Neck shadow is now smooth. Clay exposes the broken hair at the parting and temple | 1.97 / 1.48 **Pass** |
| **Recess Bronze** | 4.8 → 6.4 → 6.8 → **7.2** | 7.3 | Patina finally sits in recesses, but as hard-edged teal stripes beside the nose | 1.71 / 1.51 **Pass** |
| **Shinkai** | 5.8 → 6.6 → 6.7 → **6.9** | 6.7 | The sky now lights her. The clouds read as snowy mountains | 2.72 / 2.67 **Pass** |

### Generalization and pack examples

| Item | Visual | Cohesion | Verdict | p95 (≤ 5 ms) |
|---|:---:|:---:|---|---|
| **Three heroes, mean** | 5.2 → **6.6** | 6.4 | Real progress on shared modules | **4 of 6 pass** |
| Woman, Spider-Verse / Arcane | 6.3 / 6.8 | – | Muddy skin in Spider-Verse; Arcane is clean | 1.60 / 2.44 **Pass** |
| Orc, Spider-Verse / Arcane | 6.9 / 6.6 | – | The best proof of reuse; Arcane is barely painterly | 1.96 **Pass** / 5.05–5.14 **Fail** |
| Elba, Spider-Verse / Arcane | 6.2 / 6.5 | – | Ink line traces his skull; Arcane turns his hair ginger | 3.35 **Pass** / 6.22–6.65 **Fail** |
| **ex01 Comic** | 5.6 | 5.5 | **No lips**, only a wobbly black line | 2.62 **Pass** |
| **ex02 Arcane** | 6.2 | 6.3 | Skin-coloured lips, flat face | 3.18 **Pass** |
| **ex03 Bronze / Clay** | 7.0 / 7.0 | 7.2 | Close to the flagships | not timed |

### Were the claimed fixes real?

| Defect | Result |
|---|---|
| Purple turtleneck | **Fixed** |
| Elba bare scalp at yaw −30 | **Fixed** |
| Bronze patina blob | **Fixed**, but now too hard-edged |
| Black specks in Arcane tiles | **Fixed** |
| Headband | **Mostly fixed.** Shinkai still shows a band at opposite yaw |
| Comb teeth | **Replaced** by torn, jigsaw-like highlight plates |
| Crown hole | **Not fixed.** Broken shards at the parting on every woman |
| Temple shards | **Not fixed.** Stair-stepped edge, clearest in clay |
| Arcane under-eyes | **Not fixed** in the hero view |
| Elba cyan on ear and neck | **Half fixed.** The neck edge is lit; the ear gets only a thin streak |
| Elba open mouth | **Half fixed.** Still parted; in Spider-Verse the visible teeth look like small fangs |
| Shinkai pebble clouds | **Replaced** by mountains |
| Elba black hair halo | **Replaced** by a thin ink line around skull and jaw |

### Motion at 0.5° per frame

My re-measurement reproduced the brief's hero-yaw figures for Male Neon, Spider-Verse and Arcane.

| Look | R3 → R4 flicker | Note |
|---|---:|---|
| Arcane | 1.67 → **0.73%** | **1.05%** at yaw −32 |
| Clay | 1.69 → **1.27%** | Improved |
| Spider-Verse | 3.38 → **1.88%** | Misses 1.5%; comes from face strands, nose line and halftone dots |
| Shinkai | 2.78 → **1.97%** | Improved |
| Bronze | 2.81 → **2.95%** | Slightly worse |
| Male Studio | 3.81 → **4.22%** | **Worse** |
| Male Neon | 4.38 → **5.99%** | **37% worse**, across the coils and beard; the brief gives no R3 comparison |

The 2× supersampled figure is a useful reference, not a "physical floor". The male still flickers 4.7% there, so his coils are too fine even at double resolution.

## 2. Final gate check

| Gate | Result |
|---|---|
| Top-three mean ≥ 7.6–7.7, distinct styles | **Miss: 7.5** (7.6, 7.5, 7.3). Earlier rounds: 6.5, 7.0, 7.3 |
| Male hero visual ≥ 7.7 | **Narrow miss: 7.6** |
| Male hero ≤ 4.5 ms p95 | **Pass:** 3.94, and 3.83 at yaw −30. Round 3 was about 5.9–6.0 |
| Arcane flicker ≤ 0.8% | **Pass at the hero yaw only** |
| All looks ≤ 5 ms p95 | **11 of 11 as listed.** With the six views I added, 15 of 17 |
| No code added in `crates/` | **Pass.** The uncommitted `loft-passes` edits date from 21 Dec |
| Pack deduplication | **Partial** |

**Why deduplication is only partial:**
- **What worked:** the current female flagships now share one face-shadow function and one head-rotation function.
- **The male hero uses none of the pack.** His shader is still 1,672 lines on its own.
- **Shinkai has no style module.** Its example is 614 lines, not 138–158.
- **The lips live in the flagship files,** which is why ex01 and ex02 lose them.
- **Arcane hard-codes auburn hair,** so any character with hair turns ginger.

**Timing notes:**
- The brief's correction formula is sound for the flagships and slightly pessimistic for the three heroes.
- Orc and Elba failed in all three of my Arcane runs. The likely cause is the brush function that samples three directions per pixel.
- Nearly every run is flagged contended, so treat all timings as provisional.

**Process note:** the Round 4 lane reports again say no render was run, yet several list defects as eliminated. That is how the parting shards and the mouth got through.

## 3. Verdict on the core thesis

**On appeal per millisecond, yes. On peak appeal, it's a tie.**

| Frame | Score | p95 |
|---|:---:|---:|
| Hacky Male Neon v4 | **7.6** | **3.94 ms** |
| Best physical portrait (`elba_v`, Epoch 6) | **7.6** | 14.67 ms |
| Physical fast mode, similar male head | 6.4 | 13.78 ms |
| Physical cinema, 64 samples | 7.3 | offline quality |

- **The hacky route matches the best physical frame at about 3.7× less GPU time.** The physical scores come from earlier audits.
- **It has not beaten physical quality.** The physical head still has a softer hairline and better-joined hair.
- **"15–18 ms" is loose.** The measured physical p50s are 11.9 ms (male) and 17.7 ms (Elder).
- **Most of the speed came from hair geometry, not shading tricks.** In Round 1, strand hair took over 11 ms of a 12–13 ms frame, while the stylized face pass took about 1.1 ms.
- **The comparison isn't controlled.** Nobody has put the neon lighting on the physical shader, so some of the gain is art direction rather than method.

### What to promote

| Module | Decision |
|---|---|
| `sculpture_museum.wgsl` | **Promote now**, after softening the patina edges and timing ex03 |
| `ink_and_motion.wgsl` | **Promote now without the joined-hair ink**, until the skull line is fixed |
| `clump_and_coil_shade.wgsl` | **Promote next**, once the male hero actually uses it |
| `comic_spiderverse.wgsl` | **Hold** until lips are part of the module |
| `painterly_arcane.wgsl` | **Hold** until hair colour is an input and Orc and Elba pass 5 ms |
| `clump_hair_v4.bin` | **Do not promote.** The parting and temple are broken |

- **Assets block a clean promotion.** The examples load head and hair tables from `out/`, which git ignores.
- **Use neutral names** in tracked code, such as `comic_halftone` and `painterly_gouache`.

### The next frontier: author the character, not the shader

All five female looks share one scan-based face, one broken hairpiece and one neutral expression. The "smile" variants are barely distinguishable, except the Spider-Verse smirk. More shader work won't fix that.

**First step:** take Spider-Verse only. Sculpt a head and hair for that style, with locks that meet cleanly at the parting, plus three expressions.

**Pass marks:**
- Each expression is readable at thumbnail size.
- No broken hair at yaw −32, 0 or 28.
- Flicker at or below 1.5%, and p95 at or below 3 ms.

**Expected result:** about 8.0–8.3. A real 9.0 also needs a body, costume, staging and acting in motion, so I would not promise it from one more round.

**Fix first:** the parting shards, the male mouth and rim seam, and the male flicker.

These are one critic's scores, and I knew which frame was which. Get owner votes before promoting or cutting any look.
