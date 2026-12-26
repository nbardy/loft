# M12.5 ship-gate audit: 6.8/10, HOLD

**M12.5 is up 0.5 on M12 but only 0.1 on M10.** The grey haze is gone and Elba is the best portrait so far. However, the shadows swung from milky to crushed, and that is now the biggest defect.

This wasn't blind: I had my earlier scores and your fix list. Scores are my eye. Luma is 8-bit display luma from hand-placed crops.

## 1. Progression

| | M08 | M09 | M10 | M12 | M12.5 | Δ M10 | Δ M12 |
|---|---:|---:|---:|---:|---:|---:|---:|
| Dark Hero (Elba) | 5.7 | 6.3 | 6.7 | 7.0 | **7.3** | +0.6 | +0.3 |
| Fair Hero | 5.8 | 6.2 | 6.5 | 5.8 | **6.4** | −0.1 | +0.6 |
| Mordor Orc* | 6.9 | 7.1 | 6.9 | 6.1 | **6.6** | −0.3 | +0.5 |
| Uruk-hai | – | – | – | 6.5 | **6.8** | – | +0.3 |
| Cave Troll | – | – | – | 6.0 | **6.5** | – | +0.5 |
| 1:1 macro | 7.2 | 7.0 | 7.3 | 6.8 | **7.3** | 0.0 | +0.5 |
| **Overall** | **6.2** | **6.4** | **6.7** | **6.3** | **6.8** | **+0.1** | **+0.5** |

*M08–M10 used a different Weta-style Orc.*

- **Macro split:** Dark eye 7.4, Fair eye 7.3, Uruk chalk 7.3.
- **The Heroine wasn't re-rendered.** Carrying her M12 score of 5.6 forward gives about 6.6 overall.

## 2. The six fixes

| Fix | Verdict | What I see |
|---|---|---|
| **1. Tonal range** | **OVERCORRECTED** | Highlights and contrast are back, but Elba's far eye socket and cheek fall into a black hole. |
| **2. Eyes** | **PARTIAL** | Reflections and black pupils are fixed. The tear line is a thin, stair-stepped pale thread, not a wet edge. Lid shadow blacks out the upper iris. Every eye has the same small white square, so Mordor's far eye looks like an LED. |
| **3. Lips, mouth, lapel** | **FIXED** | The corduroy is gone, Fair's mouth is relaxed and the lapel edge is clean. The Uruk's lips still show regular vertical lines. |
| **4. Iron and neck seam** | **FIXED, with a new artifact** | The scalloped neck edge is gone. Median luma on Metal is **57 / 48**, not 59 / 41 (references 71 / 26). Black pixel dashes now litter the collars and straps. |
| **5. Mordor and Uruk surfaces** | **PARTIAL** | Mordor's painted blue and ruled lines are gone, but the bruises have almost vanished and the folds are faint. The Uruk's slabs are gone, but the locks are flat ribbons. His chalk is still blocky, with a near-straight right edge and the pale sliver under the nose. |
| **6. Troll** | **PARTIAL** | The body cracks now read larger than the face's, but they are disconnected Y-shaped marks, like bird tracks. The torso shadow has a softer edge but is nearly black. |

**Yes, the shadow fill is too dark.** This is the share of face pixels at luma 8 or below:

| | M12 | M12.5 | Reference |
|---|---:|---:|---:|
| Elba | 0% | **14.6%** | 1.1% |
| Fair | 0% | **3.2%** | 0% |
| Mordor | 0% | **9.9%** | 0.5% |
| Uruk | 0% | **6.3%** | 1.8% |
| Troll | 0% | **12.2%** | 10.2% |

My M12 target ("frame p1 to 20 or below") had no lower limit, and neither does the gate in `measure.py`. All five portraits pass it at p1 of 0–1.

**Other new defects**
- **Fair:** dark vertical bands cross the shaded side of the moustache, with similar blocky shadow under one brow in the macro. I suspect shadow-map sampling.
- **Uruk:** the skin turned salmon. Median face luma rose from 72 to 114, against 69 in the reference.

## 3. What remains before 8.5–9.0

1. **Soften and fill the shadows.**
   - Widen the key's penumbra and add sky and ground bounce. Elba's white shirt should light his jaw.
   - Fix the banding, and check whether the armour dashes share its cause.
   - Gate both ends: at most 2% of face pixels at luma 8 or below (about 10% for the Troll), and frame p1 between 3 and 20.
2. **Resculpt Fair and the Heroine.** Fair is still a wide, puffy-jawed stranger. He needs a longer face, a defined jaw and a lower, straighter brow. Elba needs forehead lines, heavier lids and angled brows.
3. **Shade hair as fibre.** Strands are still opaque slivers with random white threads and glued-on hairlines. Add separate reflection and transmission highlights, light scattering between strands, finer tips and a graded hairline.
4. **Rebuild the creatures' secondary forms.**
   - **Mordor:** deep folds that follow the muscle, plus broken blue-grey mottling.
   - **Troll:** a shoulder hump, connected cracks, and a fix for the stretched texture at the neck.
   - **Uruk:** darker skin, irregular chalk and his own armour design.

I estimate step 1 alone gets the set to about 7.2, and all four to about 8.0. Reaching 8.5–9.0 also needs convincing likeness and expression.

**Performance is a separate gate, and it's still open:**

| | Min | p50 | Contended |
|---|---:|---:|---|
| Elba | 15.82 ms | 17.27 ms | no |
| Uruk | 22.41 ms | 23.98 ms | **yes** |
| Troll | 20.20 ms | 23.53 ms | **yes** |

- Elba's numbers check out, including the 2.79 ms resolve. His p50 is 1.0 ms slower than M12's 16.26 ms.
- Each profile covers only 45 frames, and Fair and Mordor have none. Run 3×300 uncontended frames on every character.

## 4. Live C3 universe

**Visual parity is confirmed.** The live Metal frame shows the same shapes, materials and lighting as the CPU replay in all six panels. With the CPU sheet downsampled to 1536×1024, PSNR is 33.3 dB and each panel's mean luma matches to within about 0.1. Panel correlation runs from 0.977 (Uruk hide) to 0.999 (skin). The remaining differences look like fine-crack and edge sampling, partly from my downsampling, so this is not bit-exact parity. That closes my "not a live render" objection. The timing is less settled: the profile does record 8.30 ms min and 9.85 ms p50, but it is marked **`contended: true`** and covers 30 frames, so don't publish it as a benchmark. The art score stays at **7.0**, because the skin panel is still a clay mask and the basalt still isn't columnar.

## Verdict

**HOLD.** Elba and the two human eye macros can go on the timeline as work in progress. Fix the shadows before touching anything else.
