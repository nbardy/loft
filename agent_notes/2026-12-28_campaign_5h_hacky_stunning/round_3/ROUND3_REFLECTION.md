# Round 3 Reflection & Round 4 Final Directive — 5-Hour "Hacky Fast Stunning Shaders" Campaign

- **Timestamp:** 2026-12-28 05:00 KST (36/48 subagents completed across Rounds 1–3; entering Final Round 4!)
- **Independent Audit:** [ROUND3_OPUS_AUDIT.md](ROUND3_OPUS_AUDIT.md) (Claude Opus inspected all 4 sheets, full-res heroes, raw timestamps, 9 equal-speed `0.5°/frame` motion renders, and verified 3 scratch fixes directly!).

## 1. Honest Progression (Round 1 → Round 2 → Round 3)
| Metric | Round 1 | Round 2 | Round 3 (Opus Audited) | Round 4 Target |
|---|---:|---:|---:|---:|
| **Best Single Frame** | `6.8` (`H03`) | `7.2` (`H06`) | **`7.4`** (`N04` Spider-Verse v3) | **`>= 7.9–8.2`** |
| **Top-3 Mean (Distinct Styles)** | `6.5` | `7.0` | **`7.3`** (`7.4, 7.3, 7.2`) | **`>= 7.7–7.9`** |
| **Male Hero Visual** | `6.5` | `6.4` | **`7.3`** (`+0.9` Neon, `+0.6` Studio!) | **`>= 7.7–8.0`** |
| **Male Hero p95 (Full Clock)** | `>10 ms` | `7.16 ms` | **`5.87 / 6.01 ms`** (Macro **`3.80 ms`**!) | **`<= 4.5 ms` p95** |
| **Female Flagships p95** | `11.8–13.1 ms` | `1.59–2.39 ms` | **`1.84–3.36 ms`** (**ALL PASS `<= 5 ms`!**) | **`<= 3.5 ms` p95** |

## 2. Key Lessons Applied Directly in Round 4
1. **Equal-Speed `0.5°/frame` Motion Benchmark + Supersampled Reference:** Measure EVERY Round 4 look at identical `0.5°/frame` turn speed AND compute a supersampled baseline to establish the true physical floor (`target <= 1.5%` Spider-Verse, `<= 0.8%` Arcane).
2. **Male Hero `<= 4.5 ms` p95 Breakthrough:** Opus proved Male Macro already clears **`3.80 ms` p95** on the same head -> portrait coils are the delta. Cutting portrait-distance coil segments **`12 -> 8`** (keeping `12` for macro) drops BOTH Studio and Neon cleanly **`<= 4.5 ms` p95**!
3. **Exact Surgical Visual Fixes (`7.3 -> ~7.9+`):**
   - **Shared `clump_hair_v4.bin`:** Delete the horizontal padded "headband roll" at the forehead hairline; close the tiny dark crown hole; fix broken temple shards; make loose face strands fewer & wider with soft alpha edges; restore bold expressive v2 brows & joined winged lashes.
   - **Spider-Verse v4:** Open up the deep neck shadow (no purple turtleneck at thumbnail size), clean highlight shape (no comb-tooth edges), bold brows, stronger pose, fixed-size freckles.
   - **Arcane v4:** Bring back v2's richer visible Fortiche brushstrokes, smooth lumpy under-eyes, remove gold comb marks & crown hole, keep Piltover lamp + Zaun mist lighting.
   - **Male Hero v4 (Neon Lead!):** `12 -> 8` portrait coil segments (`<= 4.5 ms` p95), darken scalp between tufts (zero bare scalp at `yaw=-30°`), put cyan rim onto ear & neck skin, remove pale nose-bridge smear, slim lips & softly relax/close vacant open mouth.
   - **Clay & Bronze v4 (`<= 1.8 ms` p95):** Soften clay neck shadow, repair temple shards, real multi-cavity recess patina on Bronze (not one teal parting blob). Drop Marble & separate bleached `H06` worlds.
   - **True Deduplicated `stdlib_hacky_pack/` (`0 LOC` in `crates/`):** Extract shared comic, painterly, sculpture, clump-hair, coil-hair, and ink-post modules with zero landmark hardcoding, and prove **Woman + Uruk-hai Orc + Idris Elba** on the REAL flagship modules (with `sc_gouache_layer` `1e-5` zero-black-speck fix & joined hair depth!).
