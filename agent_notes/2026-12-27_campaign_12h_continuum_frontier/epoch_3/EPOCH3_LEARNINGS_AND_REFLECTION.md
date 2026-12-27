# Epoch 3 (Hr 4–6) — Master Learnings, Breakthroughs & Honest Reflection

> **Scope:** 13 `gpt-6.3-astra --effort ultra` execution lanes (`W01, W02, K01, V02, M01, M02, M03, M04, B04, B05, B06, E03, E04`) + 2 Frontier Design-Space Trees (`H04` 1,200-node `6×10×20` landscape tree & `H05` 100 Continuum Mesoscale Shape ideas across 10 categories & 43 math operators) — **100% `0 LOC` in `crates/`**, **11/11 runnable scenes verified LIVE on Apple M4 Metal**, and independently audited with zero grade inflation (`EPOCH3_ADVERSARIAL_VISUAL_AUDIT.md`).

---

## 1. Live Apple M4 Metal Breakthrough Table (Speed + Quality Jump)

| Lane & Scene | Resolution | Live Metal p50 / p95 | Contention | Speedup vs Epoch 2 | Visual Audit (`9.0 = Hellblade II`) | Key Takeaway |
|---|---|---:|---|---:|---:|---|
| **`V02` Tauriel Silvan Master** (`B04` braids + `M01` mesoscale + backlit ear) | `1024²` | **4.796 / 5.814 ms** | `False` | **`13.5×`** vs `V01` (`65 ms`) | **5.0** (`+1.0` vs E2 `4.0`) | **`3.70 ms` total groom** (`ribbons 2.49 + edges 0.73 + ordered 0.48`) clears `<= 3.8 ms`! Backlit ear glow & braids rock; still carries GNM female hooked nose/double-chin profile. |
| **`K01` Full-Body Walking Rhino** (`55.9 KiB`, zero meshes!) | `1536×1024` | **4.024 / 4.044 ms** | `False` | `247 FPS` full world | **6.8** (`+0.2` vs D03) | **`70,799 → 0` sky leaks** via `H05 #92` rolled backed plates; `0.00024 mm` foot-plant drift; planar river reflections & ripples. **Frozen as completed zero-mesh milestone.** |
| **`W01` Basalt Pass World** (Orc + Torch + Basalt Arch + Rhino) | `1536×1024` | **6.251 / 9.410 ms** | `True` | First unified world | **5.8** | Torch passes behind Rhino horn while lighting opposite arch wall & casting Orc shadows (`0/291` owner errors); 60° truck & reverse gate pass cleanly. |
| **`W02` Mech Deck World** (Louvers + God-Rays + Pilot + Mech) | `1536×1024` | **7.136 / 8.145 ms** | `True` | `123–140 FPS` | **6.6** | `0/262,144` sealed louver leaks; five-fingered pilot hand shadow across mech ankle plate (`5,964` px); glossy deck reflections. Best lighting/mood in campaign. |
| **`M01` Human `0.5–18 mm` Mesoscale** (254k displaced tris) | `1024²` | **7.086 / 11.386 ms** | `True` | `141 FPS` median | **5.8** (`clay_on ~6.3`) | Proved `0.5–18 mm` real 3D self-shadowing geometry (`+43%` normal power, `13.39 mm²` new smile shadow) breaks the ghoulish doll look in bare clay & skin. |
| **`M02` Cheek & Nasolabial Return** (Zero-GNM D04, `346 KiB`) | `1024²` | **5.534 / 6.466 ms** | `True` | Zero-GNM analytic | **4.9** | Transported section return math passed (`0.536 mm` return, `0.0005%` volume drift), **but raw clay exposed D04's lumpy 713 hard-union spheres**. |
| **`M03` Eyelid, Hood & Tear Meniscus** (Zero-GNM D04, `12 KiB`) | `1024²` | **5.893 / 10.323 ms** | `False` | Zero-GNM analytic | **5.4** | `0.000 mm` closed blink gap, `1.51–2.15 mm` real 3D upper-lid iris shadow, gorgeous wet tear meniscus; needs smooth `C²` host + real 3D lashes. |
| **`M04` Rolled Lips & Open Alar Wings** (Zero-GNM D04, `58 KiB`) | `1024²` | **5.360 / 5.910 ms** | `True` | Zero-GNM analytic | **4.6** | `0/244,494` corner leaks, `8.89 mm` open nostrils, both dental arcades; dragged down by D04 cauliflower spheres + Chiclet teeth in `#000` void. |
| **`B04` Curved Ribbons + Strands** (Heroine / Elba / Silvan) | `1024²` | **6.16 / 8.35 / 10.88 ms** | `True` | **`4×–8×`** vs `V01` | **5.1** (`+0.6` vs E2) | Killed `V01`'s dark center-part seam completely; fastest base (`6.16 ms` whole Heroine portrait!), though wide ribbons still read slightly ramen-like at macro zoom. |
| **`B05` Directional Volume Bricks** (Elba / Heroine / Silvan) | `1024²` | **10.45 / 8.78 / 12.42 ms** | `True` | `~5 ms` groom-only | **5.8** | Velvety deep volumetric Afro crown & silver-over-dark beard (`+0.03898 Y`); brick-stepped hairline edge needs follicle-alpha taper. |
| **`B06` Lean 353-Line Swept Curves** (Silvan / Heroine / Elba) | `1024²` | **8.89 / 13.31 / 14.12 ms** | `True` | **`23×`** faster resolve | **6.0** | **Best micro-hair visual winner** (finest helical curls & beard taper + double-crossing curl attenuation `41.8% → 17.5%`); too slow alone on dense Elba (`14.1 ms`). |
| **`E03` Skull Cage** vs **`E04` Carved Carrier** (11 Real Photos) | CPU | — | — | Honest falsification | **4.4** vs **5.4** | `E03` separated Elba (`-31%` contour) & Hemsworth bones in clay but punched rigid bone goggles into skin; `E04` had cleaner rolled lips (`+26.6%` Elba contour) but GNM's `8.7–9.8 mm` safety clamp killed likeness. |

---

## 2. The 6 Deepest Technical & Architectural Learnings of Epoch 3

1. **The Missing `0.5–18 mm` Mesoscale Band WAS the Ghoulish-Human Root Cause (`M01` + `H05`):**
   - Jumping from smooth `>20 mm` macro skull blobs directly to `<0.3 mm` skin pores makes humans look dead/ghoulish (whereas heavy brow ridges, tusks, and scars hid the gap on Orcs and Trolls).
   - Adding true 3D self-shadowing `0.5–18 mm` anatomy (`M01` bare clay `OFF → ON`, `M03` eyelid tarsal shelf + wet tear meniscus + off-camera iris shadow, `M02` tethered cheek cushion, `M04` rolled vermilion & arched nasal wings) immediately shifted the visual response — and `H05` unified all of it under **one generic transported cross-section primitive** $X(s,t)=c(s)+u(s,t)b(s)+v(s,t)n(s)$ that transfers identically across human cheeks, rhino mantle plates, tree bark fissures, rock strata, cloth seams, and aerospace flanges.

2. **Raw Unfiltered Geometric Clay Exposed D04's Hidden Flaw (`M02–M04`):**
   - Turning off normal smoothing (`channel=1`) proved that D04's **713 hard-union (`min`) spheres** read as **lumpy cauliflower/grape clusters** at close-up macro zoom!
   - **Rule going forward:** Never build more close-up human macro demos on hard-union `min` D04 spheres. Either replace D04's base carrier with a **smooth `C²` blended implicit head (`smin` / cubic polynomial blend / RBF)** (`D05`), or seat transported sections onto a silky-smooth continuum mesh/subdivision carrier (`M01`).

3. **No Single Groom Representation Wins Alone — The Winning Engine is Hybrid (`B05` + `B06` + `B04`):**
   - **`B04` (Curved Ribbons + Strand Borders)** gave us our **`13.5×` speed breakthrough** (`V02` `4.80 ms` whole portrait, `3.70 ms` groom!) and killed `V01`'s dark center-part seam — best for **fast long locks & braids** once ribbon taper is refined.
   - **`B06` (Lean Swept Curves)** won on **micro-hair believability** (`6.0/10`, finest helical curls & beard taper) while **`B05` (Directional Volume Bricks)** gave lush interior mass in `~5 ms`.
   - **Epoch 4 Groom Synthesis:** Put **`B06`'s fine outer helical curls & silhouette flyaways over a cheap `B05` directional volume interior mass** (for Afro coils, beards, fur) + **follicle-alpha temple/hairline fade** (`<= 8 ms` whole portrait!), and refine **`B04`'s** long-hair ribbons to eliminate ramen clustering & comb bangs!

4. **Unified Hybrid Worlds (`W01`, `W02`, `K01`) Already Beat `12 ms` at `1536×1024` with `0 LOC` in `crates/`:**
   - Combining rasterized mesh characters + zero-mesh analytic BVH solids on **one shared axial depth & signed owner** worked cleanly on **first run** on Apple M4 Metal (`W01` `6.25 ms`, `W02` `7.14 ms`, `K01` `4.02 ms` / `247 FPS`!).
   - Real cross-asset occlusion (torch behind Rhino horn, five-fingered pilot hand shadow on mech ankle, `0/262,144` sealed louver leaks, `0/64` backed rhino plate sky leaks) is now a **solved, fast Loft primitive**.

5. **GNM Is Holding Back Both Likeness AND Silhouette Diversity (`E03`, `E04`, `V02`):**
   - In `E04`, GNM's mesh safety clamp attenuated identity edits by **8.7–9.8 mm**, pulling Elba and Hemsworth right back toward smooth generic dolls.
   - In `V02`, inheriting GNM's female head gave Tauriel a hooked nose & heavy double chin in profile (`75°`) even after `B04` braids + `M01` mesoscale + backlit ear jumped her visual quality and cut frame time `13.5×`!
   - **Strategic Decision:** Treat GNM strictly as an optional **offline motion teacher** (or replace it at runtime!). In Epoch 4, test **(a) smooth `C²` zero-GNM implicit heads (`D05`)** AND **(b) distilling/training a tiny `< 250 KiB` Continuum Pose-to-Mesoscale & Expression model on synthetic Continuum data we generate (`N01`)** so Loft runs fast, un-clamped, and multi-species (`humans + elves + orcs + trolls`) with **ZERO GNM weights at runtime**!

6. **Stop Building 10 Half-Dressed Component Demos — Ship Vertical-Slice Living Portraits (`7.5–8.5+/10`):**
   - Every isolated component test (`E03` bald clay, `M01` painted buzzcut, `M03` lashless eye, `M04` Chiclet teeth in `#000` void) got penalized `1–2` full points by the adversarial visual auditor for missing its neighboring systems!
   - **Epoch 4 Rule:** Pair our breakthroughs together in **full, dressed, properly lit vertical-slice portraits** (real multi-angle likeness + smooth `0.5–18 mm` mesoscale + **SCM/platysma neck tendons** + `M03` iris/tear meniscus + **real 3D eyelashes** + **organic rounded teeth/gums** + **`B05+B06` / refined `B04` hair with follicle-alpha fade** + cinematic lighting!).

---

## 3. Explicit Prune List (Killed Permanently After Epoch 3)

- **PRUNE `V01` 47 ms tile-raytraced hair monolith** — replaced by `B04` (`3.70 ms` groom!) and `B05+B06` hybrid.
- **PRUNE `E03` bare rigid bone rims punching through skin** — never drive unpadded orbital bone cages into skin without soft-tissue cushions.
- **PRUNE `E04` clamped-GNM piecewise elliptical lid cutters** — GNM's 9.8 mm safety clamp blocks true likeness; piecewise lid bars read segmented at macro zoom.
- **PRUNE hard-union (`min`) D04 sphere clusters for close-up human clay** — upgrade to smooth `C²` blended implicits (`D05`) or smooth continuum surfaces (`M01`) before any more human macro renders.
- **PRUNE further Rhino-ankle polish (`K01` frozen at `4.02 ms` / `55.9 KiB` / `6.8/10`)** — zero-mesh articulated creature + backed-plate proof is complete; focus Epoch 4 firepower on **living human/character breakthroughs & universal Continuum Shape**.
- **PRUNE bald/lashless/painted-buzzcut human demos** — every hero human showcase from Epoch 4 onward gets real 3D lashes, organic teeth/gums, smooth hairlines, and neck continuity.
