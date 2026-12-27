# Round 2 Mid-Point Audit: "Hacky, Fast, Stunning"

**Verdict: the speed half of the gate is probably met for the six female lanes. The visual half is missed.** The top-three mean is **7.1**, up from 6.5 but short of 7.5. The ~7.5 starting point in the brief is too generous: my best frame is 7.2.

**How I checked:** I viewed all four sheets and most heroes and variants at 1024×1024, and read the shaders and raw GPU timestamps. I also rendered four consecutive 60 fps frames of H06 in two styles, because strips 0.5 s apart can't show shimmer.

## 1. Scores

| Lane | Visual R1 → R2 | Cohesion | 100% zoom, angles and motion | Verdict |
|---|:---:|:---:|---|---|
| **H06** Spider-Verse style | 6.8 → **7.2** | 7.8 | Cleanest face and best colour split. Highlight breaks into barcode stripes; wisp tips turn into dots; hair and bun shimmer in motion | **PROMOTE** (merge with N04) |
| **N04** Spider-Verse v2 | 6.8 → **7.1** | 7.6 | Best ink and hair shapes. Cheek hatching reads as bruises; smudge between brow and nose; blonde splotches on the bun at opposite yaw | **PROMOTE** (merge with H06) |
| **N05** Arcane v2 | 6.0 → **7.1** | 7.3 | Best paint and best hair. Grey slab beside the nose; bark-like neck strokes; salmon ear; pasted-on black lashes | **PROMOTE** |
| **H03** Shinkai v2 | 5.8 → **6.6** | 6.2 | Clouds read as purple camouflage; ghost smudge along the jaw; lip highlight blown out; sky doesn't light her | **POLISH** |
| **H06** Arcane style | 6.0 → **6.5** | 6.5 | Flatter than N05; fingerprint-like contour lines on forehead and shoulder | **KILL** (N05 wins) |
| **H06** Shinkai style | 5.8 → **6.4** | 6.6 | Cleaner than H03, but the empty gradient sky is back | **KILL** (fold into H03) |
| **H04** Bronze bust v2 | 4.8 → **6.4** | 6.8 | Strong bronze face. Hair is a uniform mint coat, so it looks dyed rather than aged; heavy moiré. **Clay is better (6.6)**; marble is weak (5.6), with a jagged neck shadow | **POLISH** (lead with clay) |
| **N06** Male hero, Elba | 6.5 → **6.4** | 6.3 | Black lines shoot off the cheek; beard is separate planted tufts; moustache sits on a hard-edged brown patch; doll-like lips; glowing eyes | **POLISH** |
| **N06** Male hero, Elder | none → **4.4** | 4.0 | Bare grey patch at the temple; hair tufts float on the forehead; leopard-spot freckles | **POLISH** (not showable) |
| **H05** Pixar v2 | 3.8 → **5.2** | 5.0 | Fish-scale moiré over all the hair; pale strip at the temple; the smile looks like a smear; nothing about the face shape says Pixar | **KILL** |

- **R1 baselines:** N06 is compared with R1's best male lane (N05 eyes, 6.5).
- **Every female lane fails my Round 1 zoom rule.** All share a pale gap at the hair part and square-cut hair roots on the forehead. That rule caps the score at 5, so these numbers judge the look only.
- **Motion was only tested on H06.** In my consecutive frames, 1.7% of pixels (Spider-Verse) and 0.9% (Shinkai) flickered, mostly in the hair and bun. The dots and neck hatching looked steady. No other lane has motion evidence.

## 2. Speed: the headline numbers are misleading

**In the ring runs, each frame's clock starts while the previous frame is still drawing.** The first pass (`key_depth`) absorbs that wait. I removed the overlap using the raw timestamps:

| Lane | Ring p95, as reported | Ring p95, corrected | Slow-clock p95 | ≤ 5 ms, corrected |
|---|---:|---:|---:|:---:|
| H04 Bronze | 2.61 | **1.59** | 4.32 | Yes |
| N04 Spider-Verse | 4.82 | **2.00** | 6.15 | Yes |
| H05 Pixar | 3.80 | **2.06** | 6.36 | Yes |
| H06 Motion hero | 2.27 | **2.27** | 7.28 | Yes |
| N05 Arcane | 6.16 | **2.35** | 9.79 | Yes |
| H03 Shinkai | 6.69 | **2.39** | 9.09 | Yes |
| N06 Male hero | 14.66 | **7.16** | 16.00 | **No** |

- **Male hero:** the real cost is about **4.7 ms p50**, not 11.8. The problem is the p95: 91 of 239 frames exceed 5 ms.
- **H06 is not the fastest look.** It just had no overlap. N04 is quicker (1.61 ms p50 against 2.05).
- **The brief mixes two runs.** Its per-pass figures (head 8.12, hair 0.41) come from the slow-clock run. At full clock they are about 2.55 and 0.17.
- **The sheet labels show slow-clock times**, so they disagree with the brief.
- **Still provisional:** every run is flagged contended. Your cold-GPU explanation fits the data, but the tool needs fixing before anyone quotes these as proof. H06's Arcane and Shinkai styles have no timing of their own.

## 3. Did we clear the gate?

| Test | Result |
|---|---|
| Top-three mean ≥ 7.5 | **No: 7.1** (7.2, 7.1, 7.1) |
| Top three with one entry per style | **No: 7.0** (7.2, 7.1, 6.6) |
| Female lanes ≤ 5 ms p95 | **Yes, provisionally** (6 of 6 corrected) |
| Male hero ≤ 5 ms p95 | **No** (7.16 corrected) |

### Biggest wins
1. **Clump hair replaced the old groom.** It draws 128 thousand vertices instead of 3.1 million. The claimed 28.7x speedup mixes clock speeds and is probably an understatement.
2. **The designed face shadow works.** The goatee and the cyan chin strap are gone.
3. **Arcane now looks painted.** Strokes follow the face, and the swim cap is gone.
4. **Tight black coils replaced the steel wool.** The male crown is the best hair on that head so far.

### What blocks 8.5
1. **It is one realistic head with six filters.** Pose, expression and proportions never change. Spider-Verse, Arcane and Pixar all redesign the *shape* of the face. This is the largest remaining gain.
2. **Hair defects repeat in every female lane:** the part gap, square roots, dotted tips and moiré.
3. **There is no world.** Backgrounds are wallpaper and don't light the character.
4. **Agents never saw their own work.** The look-lane reports claim defects "100% fixed" while stating that no render was run.

## 4. Round 3 directive

### Gate 0: orchestrator, before any lane starts
- **Fix the stray lines.** In `coil_vs`, the lip guard discards single vertices, not whole segments. Half-discarded segments stretch toward a far corner, and the predicted slope matches the picture (−1.354 against −1.353). Delete the early return; `lip_guard` already fades the alpha. I have not run this fix.
- **Fix the profiler.** Subtract frame overlap, and run the load check after warm-up.
- **Every lane must render and inspect its own frames** at 100% before reporting.

### Male hero budget (corrected p50, full clock)

| Pass | Now | Target |
|---|---:|---:|
| Key shadow | 0.10 | 0.10 |
| Head | 2.55 | 1.90 |
| Coils | 1.51 | 1.20 |
| Finish | 0.43 | 0.30 |
| **Total** | **4.72** (sum 4.59) | **3.50** |

**Register pressure is unproven.** The skin-only lane already costs 6.50 ms against 8.12 for the full head pass at the slow clock, so most of the cost predates the fusion. Test in this order:
1. Draw 346,002 vertices for Elba, not 547,314; the rest are discarded.
2. Swap in a flat-colour fragment shader to separate vertex cost from shading cost.
3. Try a mesh of about 106 thousand vertices, matching the woman.

### The 12 lanes

**Wave A: shared parts**

| Lane | Job | Pass mark |
|---|---|---|
| **R3-N01** Clump hair v3 | Close the part, taper the roots, vary the outline with flyaways and uneven locks | No skin gap or square roots at yaw −32, 0 and 28 |
| **R3-N02** Male head speed | The three tests above, then cut | Head pass ≤ 1.9 ms |
| **R3-N03** Beard and neon rim | Fill between tufts, feather the moustache patch, make the rim visible | Reads as one beard; rim obvious at thumbnail size |
| **R3-H01** Face shape per style | Vertex-stage changes to eyes, jaw, nose and brows, plus three real expressions | Style recognisable in flat grey |
| **R3-H02** Edge and stripe cleanup | Minimum 1 px wisps with alpha fade; smooth lashes and brows; H06's stripe damping everywhere | Flicker under 0.3% over 60 frames |

*Neon rim lead:* the coil rim is brightest at the silhouette, exactly where `sil_fade` cuts alpha to about 0.36. The neon rig brightens that edge by only about 7 levels out of 255. This is a likely cause, not a tested one.

**Wave B: looks and proof**

| Lane | Job |
|---|---|
| **R3-N04** Spider-Verse v3 | H06's clean face and colour split with N04's ink. Remove the cheek hatching. Add a dynamic pose |
| **R3-N05** Arcane v3 | Remove the nose slab, calm the neck strokes, paint the lashes, light her from a real scene |
| **R3-N06** Male hero v3 | Combine N02 and N03. Less lip gloss, darker irises, studio and neon versions |
| **R3-H03** Shinkai v3 | Bake the sky once, since it is about 60% of the frame. Real cumulus shapes and a strong backlight |
| **R3-H04** Sculpture v3 | Clay as hero. For bronze, patina only in the recesses and bare metal on the ridges |
| **R3-H05** Five characters | Orc, Silvan, Woman, Elba and Elder in Spider-Verse and Arcane with no per-character shader edits |
| **R3-H06** Worlds and motion | One Arcane street and one Spider-Verse rooftop that light the character, plus 60-frame motion proof for each promoted look |

- **Orc is a good first test.** The `m10_unified_hero` Orc has the same 105,972 draw vertices as the woman, so it probably shares her layout.
- **Silvan is less certain.** I found a scene (`V04_silvan_in_cathedral`) but did not check its mesh.
- **Elder needs his own hair fit.** Rescaling Elba's coils has failed.

### What to expect
- **Realistic Round 3 result:** best frame about 7.9, top-three mean about 7.7, male hero about 7.2.
- **8.3 to 8.8 in one round is unlikely.** Cleanup alone is worth perhaps 0.3 to 0.4. Going past 8 depends on face shapes (H01) and worlds (H06) both working.
- **Pass mark:** top-three mean ≥ 7.6 across three *different* styles, no shared hair defects, and p95 ≤ 5 ms on uncontended runs.

These are one critic's scores. Get owner votes before making the Pixar kill permanent.
