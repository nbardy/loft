# Epoch 6 Final Ship-Gate Audit

**Auditor:** Claude Opus, independent. **Date:** 2026-12-27.
**Scale:** 10 = indistinguishable from a photograph. 9 = Hellblade II / MetaHuman close-up. 7.5 = strong real-time game still. 6 = clearly CG. 5 or less = broken or uncanny.

## Verdict

- **0 of 7 lanes pass the ship gate.** No lane averages 7.5, and none has the three quiet f32 timing blocks its own protocol asks for.
- **Mean visual score is 6.5.** Epoch 4 was 5.85 and Epoch 5 was 6.4. That is close to flat.
- **Best Epoch 6 frames:** E08 `elba_v` and W06 `wide`, both 7.6. Neither beats Epoch 5's best frame, the D07 open geode at 7.7.
- **Q01 answer: below 7.9.** Better lighting alone does not rescue E07. The 64-sample frames score 7.0 and 7.2, and 7.6 at most if I judge the face alone.
- **R06 is the only lane inside its own time limits on every run,** with caveats. It is also the clearest visual gain over its predecessor, from 6.1 to 6.8.
- **Ready to ship: five small shader modules and two engine files, about 350 lines, with nothing added to `crates/`.** No scene and no portrait engine is ready.

### What I inspected

- All 25 live Metal stills named in the brief, all proof plates, and two extra E08 debug stills. I also reopened the Epoch 5 frames for V04, D06 and `elba_v` to compare.
- All 20 Epoch 6 profile files. I recomputed p50 and p95 from the raw frames. **All 18 timing pairs in the brief match.**
- SHA-256 of every `stdlib/` copy in Epochs 5 and 6, and the code of the candidate modules.

**Limits**

- I scored stills only. I did not watch `zoom.mp4` or `crossing.mp4`, so nothing here judges motion.
- I was not blind to which Q01 frame was which. The lane's blind ballots are still empty.
- I ran no GPU work.

### Corrections to the brief

| Claim in the brief | What the evidence says |
|---|---|
| F05 "sum of pass medians 2.48 ms" | **Not reproduced.** The pass medians add to **8.94 ms**, close to the 9.136 ms frame median. |
| F05 p50 9.136 ms describes the zoom | The run covers only the first 1.98 s of a 5 s loop, down to a 0.385 mm field. **The 100 µm view was never timed.** Frame time rises from about 8 ms to **18.3 ms** in the last third of the run. |
| E08 Elder dry is quiet f32 | Correct. But Elba and Elder wet were profiled in **half precision**. |
| Precision left unstated for Q02, W06, F05 and R06 | All of them were profiled in **half precision**, although their own protocols ask for f32. That is 13 of the 18 runs. Some Epoch 5 runs were too, including K02. My last audit missed that. |
| Q02 portrait 7.202 / 8.270 ms | This is the faster of two runs. The other, in a file named `prof_portrait_quiet.json`, reads **8.108 / 9.317 ms**. Both are flagged contended despite the file name. |
| D08 "2.00× speedup" | True for the median (15.24 → 7.61). At p95 it is **1.72×** (17.34 → 10.06). |
| D08 "52.25 KiB" | That counts the head and correctives only. With the new sculpt data the lane's own total is 60,456 B, or **59.0 KiB**. |
| Six hash-unified modules | True inside Q02. Elsewhere in Epoch 6, E08 ships a different 380-line `water_film.wgsl`, and Q01's D06 copy still uses the old `implicit` and `corrective`. |
| R06 briefs are under 1.9 KiB | True (1,449–1,910 B). They are instructions, not the asset. The compiled tables are **301.8 MB**. |
| 0 lines changed in `crates/` | The lanes report no Rust edits. The working tree does have two uncommitted edits, in `crates/loft-passes/src/cache.rs` and `lib.rs`. I could not run the diff, so I cannot say whose they are. **Check them before committing.** |

---

## 1. Executive scoreboard

**Gate rule, same as Epoch 5.** PASS needs a visual score of 7.5 or more, plus three quiet 300-frame f32 blocks. FAIL means a delivered p95 misses the lane's own limit. CONDITIONAL means the times fit but the protocol or the visual score is not met.

`C` = contended, `Q` = quiet, `h` = half precision.

| Lane | Live Metal p50 / p95 (ms) | Own p95 limit | Visual | Gate | Biggest strength | Most damaging flaw |
|---|---|---:|---:|---|---|---|
| **Q01** Fast vs cinema | Elba fast 7.395 / 8.716 C<br>Elder fast 9.619 / 11.112 C | 8 | **6.8**<br>Fast 6.8, 6.5<br>Cinema 6.9, 7.1 | **FAIL** | Cinema skin and beard have real depth | Cinema exposes a pale, cracked scalp patch on Elba's temple |
| **Q02** Shared engine | Portrait 7.202 / 8.270 C h<br>World 9.009 / 9.978 C h | 8<br>12 | **6.9**<br>6.9, 6.8 | Portrait **FAIL**<br>World **CONDITIONAL** | One 10-line schedule runs both scenes | No new picture. The world is K02 again, toy-owl body and ball-jointed fawn included |
| **E08** Flagship | Elder dry 11.031 / 12.570 Q<br>Elder wet 11.148 / 15.332 C h<br>Elba `v` 12.807 / 14.672 C h | 10 | **6.2**<br>Elba 7.6, dry 5.6, wet 5.5 | **FAIL** | `elba_v` is the best portrait of the campaign | A band of brown dots across the Elder's face, on Metal only |
| **D08** Zero-mesh hero | Bare 6.221 / 8.600 Q<br>Dressed 7.612 / 10.063 Q | 6<br>9 | **5.3**<br>Clay 5.6, bare 5.0, dressed 5.2 | **FAIL** (time and look) | Half of D06's median time, measured quiet | Still a mannequin: slit mouth, cut-out eyelids, posed grin |
| **W06** Living world | Wide 11.701 / 13.145 C h<br>Portrait 6.837 / 7.746 C h | 12 | **6.9**<br>Wide 7.6, portrait 6.4, alt 6.7 | Wide **FAIL**<br>Portrait **CONDITIONAL** | Backlit wings over the stream. The toy-owl body is gone | Red wing light on the scout's jaw reads as a burn |
| **F05** 200,000× zoom | 9.136 / 20.142 C h | 10 | **6.8**<br>20 m 6.2, 2 mm 7.2, 100 µm 7.0 | **FAIL** (2× over) | Convincing split wood at 2 mm | The 20 m view is still the old sausage-foliage forest |
| **R06** Six briefs | Man 6.768 / 7.913 C h<br>Silvan 7.779 / 8.893 C h<br>Orc 6.708 / 7.532 C h<br>Elder 6.922 / 7.803 C h<br>Pilot 7.156 / 7.973 C h<br>Dyer 6.907 / 7.744 C h | Man 8<br>others 10 | **6.8**<br>7.1, 6.3, 6.7, 7.2, 6.8, 6.6 | **CONDITIONAL** | Six usable characters from one shader | Four of the six still look like brothers |

**If the E08 dots were fixed,** I would score the Elder about 6.8 dry and 6.9 wet, from the CPU plate. That lifts E08 to 7.1 and the epoch mean to 6.7.

### Trend

| | Epoch 4 | Epoch 5 | Epoch 6 |
|---|---:|---:|---:|
| Mean visual score | 5.85 | 6.4 (11 lanes) | **6.5** (7 lanes) |
| Best frame | not compared | D07 open 7.7 | `elba_v` and W06 wide 7.6 |
| Lanes passing | not compared | 0 of 12 | **0 of 7** |

The lane mix changed, so the mean is only a rough guide. Direct comparisons are more useful:

| Lineage | Epoch 5 | Epoch 6 | Change |
|---|---:|---:|---:|
| R05 → R06, the same four briefs | 6.1 | 6.8 | **+0.7** |
| D06 → D08 | 4.7 | 5.3 | +0.6 |
| V04 hero → W06 portrait | 5.9 | 6.4 | +0.5 |
| Elba `v` | 7.2 | 7.6 | +0.4 |
| M09 splinter → F05 at 2 mm | 6.8 | 7.2 | +0.4 |
| V04 wide → W06 wide | 7.5 | 7.6 | +0.1 |
| S02 Elder → E08 Elder (Metal) | 7.0 | 5.6 | **−1.4** |

### Timing quality

- Only three of the 18 runs are quiet: both D08 runs and E08's Elder dry.
- E08's Elba run drops from about 13.3 ms to about 8.9 ms part-way through, probably because the GPU clock rose. Its 12.8 ms median describes neither state.
- F05's load control reads 4.31 ms before **and** after, which suggests the GPU never reached full speed. Its true cost is unknown.
- W06's wide shot is **slower** than the V04 shot it replaces (13.145 against 12.775 ms p95), even in half precision.

---

## 2. Q01: did the falsification test overturn the model limit?

**No. The cinema frames land below 7.9.** In Epoch 5 I wrote that 8.3 or more would prove me wrong and that under 7.9 would mean the model is the limit. The result is clearly under.

| Frame | Fast | Cinema, Metal 16 spp | Cinema, CPU 64 spp | Face only, fast → 64 spp |
|---|---:|---:|---:|---:|
| Elba +28° | 6.8 | 6.9 | **7.0** | 7.0 → 7.6 |
| Elder 78 +8° | 6.5 | 7.1 | **7.2** | 6.6 → 7.2 |

**Both lighting and model matter, and the model matters more.** Full light transport adds about 0.45 points to the whole frame and 0.6 to the face. The gap to 9.0 is about 2.35 points, so lighting closes roughly a fifth to a quarter of it. My Epoch 5 estimate of 41% was too generous to lighting.

**What cinema fixes**

- Eye sockets, nostrils and the underside of the lip finally sit in shade.
- Beard and crown hair gain depth instead of reading as pale sticks.
- The Elder's face reads as a solid form with a warm and a cool side.

**What cinema leaves broken or makes worse**

- **Hair.** Elba's temple shows a pale blue scalp with black cracks. The Elder's temples go black. Both appear in the 16-sample and 64-sample frames, so this is not noise. The fast shader was hiding hair that is too thin.
- **Folds.** The Elder's nose-to-mouth trench stays and looks deeper.
- **Eyes.** The Elder loses his catchlights and looks dead.
- **Teeth.** Elba's lower teeth break into jagged fragments.

**The D06 pair says the same thing more bluntly.** The [bare and dressed analytic head](../Q01_cinema_vs_fast_portraits/analytic/paired.webp) moves by no more than 0.1 under 64 samples. Good light on a mannequin gives a well-lit mannequin.

**Limits of the test**

- The cinema renderer is biased dark. 27% of recorded skin-scattering attempts were absorbed without an exit, and the environment fill is approximate.
- Fixing the scalp and that bias might add a few tenths. I do not see a route to 8.3 without changing the model.
- The lane built five blind packets, but no ratings have been entered. My verdict is one unblinded opinion. Run the ballots to settle it.

---

## 3. Promotion gate

`stdlib/continuum/` still does not exist in the main tree. PROMOTE means copy that exact file in now.

**Rule:** at least two real scenes that ran on live Metal, using byte-identical files, with no scene-specific code inside.

### `stdlib/continuum/`

| Module | Lines | Hash | Live Metal users | Decision | Reason |
|---|---:|---|---|---|---|
| `load` | 67 | `886a6ddc98` | Q02 portrait and world, E08, D08, and earlier E07, S02, D06 | **PROMOTE** | Unchanged since Epoch 5 across every user |
| `attachment` | 27 | `5c2c3aaa30` | Q02 portrait and world, E08, and earlier E07, S02 | **PROMOTE** | Same |
| `implicit` | 120 | `412acc5778` | D08, Q02 world | **PROMOTE** | Meets my Epoch 5 condition: the analytic head now runs on the shared file. The world uses only two of its functions |
| `membrane` | 77 | `1729b21d88` | K02, W06, Q02 world | **PROMOTE** | Now has its second user. Not among the six, but it has earned it |
| `transmission` | 26 | `ba12a5dbc7` | A06, W06 | **PROMOTE** | Same. Delete `rival()` on the way in: it exists only as a losing comparison |
| `water_film` | 50 | `968b9421e9` | Q02 portrait and world | **HOLD** | E08 has a different 380-line file with the same name. No recorded caller uses `inventory`, `arrival` or `packet`, which carry baked-in scene constants |
| `section` | 862 | `f17e6b4559` | Q02 world, F05 | **HOLD** | Two unrelated APIs in one file, with rays running in opposite directions. Its heaviest user reaches 18 ms |
| `corrective` | 62 | `db161883a2` | Q02 portrait, D08 | **HOLD** | Useless without a 44.25 KiB weight file that is not shipped with it. Functions carry a campaign lane name (`n01_`) |
| `portrait_light` | 436 | `bf69eedbcb` | E08 | **HOLD** | One user, and it reads that scene's own parameters |
| `fracture`, `strand_contact` | 97, 30 | `2c9d692703`, `260bc857a6` | D07; B07 | **HOLD** | One user each |

### `stdlib/engines/`

| File | Lines | Hash | Live Metal users | Decision | Reason |
|---|---:|---|---|---|---|
| `resolve.wgsl` | 20 | `d6ca11d9fd` | Q02 ×2, W06, F05, D08 | **PROMOTE** | The most reused file of the epoch |
| Shared schedule | 10 | `60592c970e` | Q02 ×2, W06, F05 | **PROMOTE as `continuum.loft`** | W06 already uses that name for the same bytes. Drop `continuum_hero_engine` |
| `continuum_cinema.loft` | 14 | `510fe4e3fe` | Q01 | **HOLD** | One user |
| A shared portrait engine | — | — | none | **HOLD: it does not exist** | E08, Q01, Q02 and R06 carry four different portrait shaders of 724, 1,434, 937 and 1,225 lines |

**Total promoted: about 350 lines, 0 in `crates/`.**

**Be clear about what "one engine" means.** The shared engine is a 10-line pass order plus a 20-line resolve. It is good plumbing. It does not share any portrait code, and neither E08 nor R06 uses it.

**To release the holds**

- `water_film`: delete the three unused functions and rename E08's file (for example `droplets.wgsl`).
- `section`: split it into an interval module and an atlas module.
- `corrective`: rename the functions and ship the weights beside it.

---

## 4. Lane findings

### E08: the dotted band is a Metal bug in the vertex normals

The brown dots cross the Elder's forehead, cheek, jaw and neck. They are absent from the CPU [`dry_wet.webp`](../E08_cinema_distilled_flagship/dry_wet.webp).

**What I can show**

- They appear in dry, wet and clay, in both precisions, and with E07's lighting switched on. So pigment, water and the new lighting are not the cause.
- I projected the mesh to the screen and checked 14 dots. **12 sit within 2.7 pixels of a vertex numbered 6788–7090.** That run is 0.3% of the mesh, and it traces one closed loop around the head.
- In E07-lit clay, the per-vertex inputs that could cause this are the normal and the curvature value beside it. Both come from the `differential` pass ([portrait.wgsl:92](../E08_cinema_distilled_flagship/portrait.wgsl)).

**What I cannot show** is why that pass goes wrong there. A missing wait between the `pose` and `differential` passes is one candidate.

**Even without the dots, the Elder misses his targets.** I asked for 7.5 in clay and 8.0 dressed. The clean CPU versions are about 6.6 and 6.8. The nose-to-mouth trench is fixed, but two new trenches run down beside the chin and the jaw hangs in square slabs. He now looks closer to 68 than 55, which is progress.

**`elba_v` at 7.6** has real catchlights, convincing lip-to-tooth contact and good shadow depth. It loses points for hard glassy streaks inside the ear, an over-oily forehead, striped lower lip and loose stubble tips. It still does not hold as a likeness.

### D08: clay scores 5.6, below the 6.0 threshold

D06's lane scored 4.7. The ear, jaw and neck are clearly better. What holds it back:

- The mouth is a straight slit with little lip volume.
- The eyelids are thin cut-outs around a ball.
- The nose base has a pinched, beaded centre, and a hard ridge runs under the jaw.

My Epoch 5 rule still applies: **use it for distant crowd heads and stop calling it a hero.** The time is better but misses both limits. `primary_hit` alone takes 3.52 ms.

### W06: the Epoch 5 flaw list

| Flaw | Status | Evidence |
|---|---|---|
| Scowl | **Mostly fixed** | The mouth is level. The near corner still smears into the cheek |
| Holes in the hair | **Fixed** | Some front locks still read as flat pale ribbons |
| Faceted shoulders | **Fixed** | Smooth outline |
| Bruise-like shadow on the jaw | **Worse** | Red wing light now looks like a burn, and the shadow edge across the temple is saw-toothed |
| Trunk seam at x ≈ 838 | **Fixed** | Not visible in `wide` |
| Polygonal back arch | **Partly fixed** | Smooth in `wide`. Straight facets remain around the opening in `alt` |
| Speckled rocks | **Fixed** | Now smooth, slightly glassy |
| Stair-stepped reflections | **Not fixed** | Bright edges at lower right still step |
| Toy-owl body | **Fixed** | Tapered head, swept horns, long tail |
| Ball-jointed fawn | **Removed, not repaired** | Still present in Q02 and F05 |
| Feet and waterline | **Fixed** | Both boots enter the water with wakes |
| *New:* small-face breakup | **New flaw** | In `alt` the scout's eyes and mouth break into black and white specks, above a blank green torso |

The portrait scores 6.4 against the 7.0 I asked for.

### F05

- **2 mm (7.2):** layered splits and torn fibre read as wood. Long pieces bend at ruler-straight angles, and edges alias.
- **100 µm (7.0):** flat torn ribbons replace F04's noodles. Several ends are cut square, and the surface texture is blurry.
- **20 m (6.2):** it reuses the older forest with balloon canopies and a smeared foreground trunk. V04 already solved this. Start the zoom from W06's forest.

### R06

- **"Same skull": partly broken.** The Orc and the Silvan are now distinct in clay. The man, pilot, dyer and Elder still share a nose tip, brow line and lopsided mouth.
- **Wire pretzels: gone.** The dyer's hood is the best cloth in the epoch. The two loose locks taper properly but stick out like antennae.
- **Best slot:** the Elder at 7.2, for his beard. **Weakest:** the Silvan at 6.3, with leaf-like hair clumps and blotches on her neck.
- One shader set really does serve all six. The ordered shader hashes match across all six profiles.

### Q02

It proves reuse, not beauty. The world costs what K02 cost (9.0 against 8.98 ms p50), so the shared schedule adds no measurable overhead.

---

## 5. Honest 12-hour assessment

### Genuinely frontier

This is my opinion. I did no literature search, so check novelty before writing a claim.

1. **Brief to character (R05, R06).** Under 2 KB of JSON gives six different characters on one shader at about 7 ms. This is the strongest paper candidate. Say plainly that 302 MB of compiled tables sit behind it.
2. **The zero-mesh head (D06, D08).** A smiling, blinking head from 59 KiB. The lane reports 13.6 million CPU rays matching the exhaustive solver, to within 0.005 mm of depth. The mathematics is ahead of the picture. Present it as a method, not as a hero.
3. **Exact light through thin membranes (K02, A06, W06).** About 100 lines produce the best-looking material in the campaign.
4. **The continuous 200,000× zoom (F04, M09, F05).** The registration is remarkable: the lane's CPU check reports under a millionth of a pixel of drift at the pin. It needs real timing at the deep end first.
5. **The Q01 experiment.** Same geometry, same pigment, two light models. More graphics work should test its assumptions this way.

### Not frontier

- **No portrait reached 8.0.** Best live portrait frames went from 7.2 to 7.6 this epoch.
- **Nothing is near 9.0.** Any summary that says "MetaHuman class" or "AAA cinema" is wrong.
- **No lane in Epoch 5 or 6 completed its own timing protocol.**

### Ready to ship today

- The five modules and two engine files marked PROMOTE.
- R06 as a labelled **preview** of the brief format, not as a finished engine.
- Nothing else.

### Top 3 next engineering steps

**1. Fix the E08 normals, then make this kind of bug impossible to miss.**

- Read back normals 6784–7103 on Metal and compare them with the CPU replay. Find the cause.
- Add an automatic Metal-against-CPU pixel comparison to every lane. Every proof plate this epoch is a CPU replay, so a fault that appears only on Metal never reaches the plate.
- *Done when:* the clay frame has no dots, and a planted normal error fails the check.

**2. Build one portrait engine, then finish one face on it.**

- Merge the four portrait shaders into one. Take R06's brief format and speed, E08's lighting and Q01's visibility findings.
- Then spend everything on the model: hair dense enough to survive cinema lighting, a rebuilt jaw and chin, and a distinct nose and mouth for each character.
- *Done when:* the four old shaders are deleted, one clay head scores 7.5, and the dressed frame scores 8.0 from blind reviewers.

**3. Re-time everything once, properly, then cut the known hot spots.**

- Use f32, a warmed GPU, three quiet blocks of 300 frames, and the **whole** animation loop. Refuse to record a half-precision or contended run as a result.
- Then cut the passes that dominate:

| Scene | Where the time goes | Saving needed |
|---|---|---|
| E08 Elder | `portrait` 5.6 ms and `interior` 5.4 ms, overlapping | about 2.3 ms |
| W06 wide | `prelight` 4.9 ms, `trace` 4.2 ms, `mirror` 2.5 ms, overlapping | about 1 ms |
| D08 | `primary_hit` 3.5 ms | about 1 ms bare, if the frame spikes also go |
| F05 | `eye` and `lighting`, above 5 ms each at close range | measure quietly first |

- *Done when:* every scene has a valid quiet number, and at least one lane passes both halves of the gate.
