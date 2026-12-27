# Deep Mid-Point Reflection (Post-Round 2) — 5-Hour "Hacky Fast Stunning Shaders" Campaign

- **Timestamp:** 2026-12-28 04:20 KST (Mid-Point Gate after Rounds 1 & 2; 24 subagents completed, 24 subagents remaining across Rounds 3 & 4)
- **Independent Audit:** [ROUND2_OPUS_AUDIT.md](round_2/ROUND2_OPUS_AUDIT.md) (Claude Opus inspected all 4 Round 2 sheets, individual 1024×1024 heroes, raw GPU timestamps, WGSL source, AND 4 consecutive 60-fps frames of `R2-H06`!).

## 1. Honest Mid-Point Scorecard (Round 1 → Round 2)
| Metric | Round 1 | Round 2 (Opus Audited) | Round 3 Target |
|---|---:|---:|---:|
| **Best Single Frame** | `6.8 / 10` (`H03`) | **`7.2 / 10`** (`H06` Spider-Verse) | **`>= 7.9–8.2 / 10`** |
| **Top-3 Mean (All)** | `6.5 / 10` | **`7.1 / 10`** (`7.2, 7.1, 7.1`) | **`>= 7.7 / 10`** |
| **Top-3 Mean (Distinct Styles)** | `6.5 / 10` | **`7.0 / 10`** (`7.2, 7.1, 6.6`) | **`>= 7.6 / 10`** |
| **Female Lanes `<= 5 ms` p95** | `0 / 6` (`11.8–13.1 ms`) | **`6 / 6` PROVISIONAL (`1.59–2.39 ms` corrected!)** | **`6 / 6` CLEAN** |
| **Male Hero `<= 5 ms` p95** | `0 / 6` | **`7.16 ms` corrected (`4.72 ms` p50)** | **`<= 4.5 ms` p95 (`<= 3.5 ms` p50)** |

## 2. Biggest Architectural Breakthroughs Confirmed
1. **Opaque Sculpted Clump Hair (`R2-N01`) Destroyed the `11.5 ms` Hair Bottleneck:**
   - Replaced `3.13M`-vert `Groom.bin` (`11.5 ms`) with `128k`-vert opaque hardware-Z sculpted clumps (`~0.17 ms` full boost clock — **~65× faster!**).
   - Every single stylized female look (`Bronze/Clay` `1.59 ms`, `Spider-Verse` `2.00 ms`, `Pixar` `2.06 ms`, `Motion` `2.27 ms`, `Arcane` `2.35 ms`, `Shinkai` `2.39 ms` overlap-corrected p95) now runs at **400–600 FPS** at `1024×1024` full `f32 det-only` on Apple M4 Metal!
2. **Authored Pure-Analytic Face Shadow (`R2-H02`) Eliminated the Goatee & Chin Strap:**
   - Zero-binding analytic SDF cleanly replaced noisy raw-`N·L` shadows with artistically designed Loomis/Genshin cheek crescents and crisp anime nose triangles.
3. **Tight 4A/4B Clumped Coils (`R2-N02`) Eliminated Steel-Wool Hair:**
   - `1,080` Lloyd micro-clumps + `3.64%` chin/temple silver guard hairs + `96×88×64` baked volume produced Loft's best male Afro crown yet in `1.51 ms` (full clock).
4. **Honest Measurement Discovery (Ring Overlap & Cold-Clock `lc_before`):**
   - Opus proved `--timestamps ring` overlaps frame `i` and frame `i-1` inside `key_depth`; subtracting overlap from `frame_stamps` reveals true full-clock GPU cost (`1.59–2.39 ms` female, `4.72 ms` p50 male). We will always report BOTH overlap-corrected full-clock AND raw timings explicitly (keeping `0 LOC` in `crates/`!).

## 3. What Permanently Gets Killed vs Promoted at Mid-Point
- **PERMANENTLY KILLED FOR ROUNDS 3–4:**
  - `R1-N02` 20-layer Voronoi Shells (`14.4 ms`, beaded cap).
  - `R1-H06` Rembrandt Kuwahara Impasto (broken upstream speckles + screen-door weave).
  - `R2-H05` Pixar v2 (`5.2/10` — realistic face shape never reads as Pixar; fish-scale moiré). *(Kept in archive pending owner vote; dropped from active Round 3–4 engineering budget.)*
  - `R2-H06`'s separate Arcane (`6.5`) & Shinkai (`6.4`) forks — fold H06's stability math into dedicated `N05 Arcane v3` and `H03 Shinkai v3`, and merge `H06 Spider-Verse (7.2)` + `N04 Spider-Verse (7.1)` into ONE unified `Spider-Verse v3`!
  - Rescaling Elba's coils onto Elder-78 (`4.4/10` — Elder needs his own dedicated fit or clean grooming!).
- **ROOT CAUSES BLOCKING `8.0–8.8 / 10` (ALL TARGETED DIRECTLY IN ROUND 3!):**
  1. **#1 Ceiling — Realistic Proportions Under Stylized Filters:** Spider-Verse, Arcane, and Shinkai all redesign *facial proportions* (eye scale, jaw taper, nose refinement, brow tilt, dynamic head tilt/expression). **Round 3 adds zero-cost vertex-stage Stylized Proportion Warping (`R3-H01`)** so each style is recognizable EVEN IN FLAT GREY CLAY!
  2. **Shared Female Clump Hair Defects:** Pale gap at forehead part + square-cut forehead roots + dotted sub-pixel wisp tips + high-freq flute moiré (`1.7%` 60-fps flicker). Fixed at root in **`R3-N01` Clump Hair v3 + `R3-H02` Edge & Stripe Cleanup (`< 0.3%` 60-fps flicker)**!
  3. **Wallpaper Backgrounds Don't Light the Character:** Replace flat backdrops with **real 3D stylized worlds** (`R3-H06` Arcane Zaun/Piltover street + Spider-Verse Brooklyn rooftop sunset/neon, plus baked Shinkai sky in `R3-H03`) whose lights physically drive the character's key, fill, and rim!
  4. **Male Hero Defects & Speed (`4.72 ms` p50 / `7.16 ms` p95 → Target `<= 3.5 ms` p50 / `<= 4.5 ms` p95):**
     - Fix exact stray diagonal cheek lines (`coil_vs` single-vertex early return → remove early return, rely on `lip_guard` alpha fade!).
     - Draw **`346,002` vertices** for Elba (not `547,314`, eliminating `201k` discarded Elder verts!) + slim `head_pass <= 1.9 ms` (`R3-N02`).
     - Fill beard gaps between tufts, feather moustache edge, boost backlit neon rim outside `sil_fade` so Blade-Runner Neon pops at thumbnail size, reduce doll-like lip gloss & deepen irises (`R3-N03` + `R3-N06`).

## 4. Round 3 Execution Plan (Fresh 12-Agent Swarm: `6 Neon + 6 Helium` in 2 Waves)
- **Wave 3A (5 Shared Upgrades: `3 Neon + 2 Helium`) — Verified Live on Metal BEFORE Wave 3B Launches:**
  1. `R3-N01` **Clump Hair v3 (Woman):** Zero part gap, soft feathered/tapered forehead roots, organic flyaways & uneven lock silhouettes, minimum-width anti-dot wisp tips!
  2. `R3-N02` **Male Head Speed Engineering (`<= 1.9 ms` `head_pass`):** Draw exact `346,002` Elba verts, separate vertex vs fragment cost, cut register/bandwidth overhead so Male Hero clears **`<= 3.5 ms` p50 / `<= 4.5 ms` p95**!
  3. `R3-N03` **Coils v3 Beard Fill + Stray-Line Fix + Thumbnail-Visible Neon Rim:** Delete single-vertex early return in `coil_vs` (eliminating stray diagonal lines 100%), fill between beard tufts + feather moustache patch, keep emissive neon rim bright outside `sil_fade`!
  4. `R3-H01` **Zero-Cost Vertex-Stage Stylized Face Proportions + 3 Dynamic Expressions:** Analytic skull-space vertex warps for Spider-Verse (bold cheekbones, graphic eyes, confident asymmetric smirk + dynamic tilt), Arcane (chiseled editorial jaw/brow, fierce gaze), and Shinkai (larger luminous anime eyes `+18%`, refined petite nose/chin) — verifiable even in flat grey clay!
  5. `R3-H02` **Shared Temporal-Stability, Anti-Moiré & Anti-Dot Cleanup (`< 0.3%` 60-fps Flicker):** Minimum `1.2 px` screen-space wisp clamping with smooth alpha fade, Nyquist flute damping everywhere, smooth painted brows/lashes (no pasted-on black bars!).
- **Wave 3B (7 Flagship Looks, Multi-Character Generalization & Real 3D Stylized Worlds: `3 Neon + 4 Helium`):**
  6. `R3-N04` **Spider-Verse v3 (Merge `H06` + `N04`):** H06's clean face/color split + N04's crisp calligraphic ink + ZERO cheek bruise hatching + `R3-H01` Spider-Verse proportions & dynamic pose + `R3-N01` Hair v3!
  7. `R3-N05` **Arcane / Fortiche v3:** Remove grey nose slab, calm neck strokes, painted lashes, `R3-H01` Arcane proportions, `R3-N01` Hair v3, lit cleanly by a moody Zaun/Piltover lamp-and-mist world!
  8. `R3-N06` **Male Hero v3 (Studio + Vivid Neon + Macro):** Fuses `R3-N02` (`<= 1.9 ms` head) + `R3-N03` (zero stray lines, cohesive beard, vivid neon rim) + restrained lip gloss + richer deep-brown irises (`<= 3.5 ms` p50 / `<= 4.5 ms` p95)!
  9. `R3-H03` **Shinkai Anime v3 (Baked Sky + True Backlight):** Pre-bake towering Shinkai cumulus cloud sky ONCE (`bake::Sky`, `0.00 ms` per-frame sky SDF cost!), `R3-H01` Shinkai anime face proportions, strong golden sky-matched backlight & rim, clean non-blown lips!
  10. `R3-H04` **Museum Sculpture v3 (Clay Hero + True Recess-Only Patina Bronze):** Lead with Rodin Warm Clay (`6.6 -> 7.8+`) + fix Bronze so turquoise verdigris pools ONLY in deep recesses while ridges gleam bare burnished dark bronze + zero hair moiré!
  11. `R3-H05` **Multi-Character Generalization (Orc + Woman + Elba + Silvan):** Prove our `<= 2.5 ms` Spider-Verse & Arcane shaders generalize cleanly across wildly different humanoid/creature topologies (including `m10_unified_hero` Orc!) with ZERO per-character shader hacks!
  12. `R3-H06` **Real 3D Stylized Worlds & 60-FPS Motion Proof Harness:** An actual **Arcane Zaun/Piltover street world** AND **Spider-Verse Brooklyn neon rooftop world** (real 3D/procedural architecture + matched directional/colored scene lighting driving the character!) + consecutive 60-fps frame stability test (`< 0.3%` flicker)!
