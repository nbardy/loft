# Round 1 Reflection & Round 2 Strategy — 5-Hour "Hacky Fast Stunning Shaders" Campaign

- **Timestamp:** 2026-12-28 03:45 KST (Elapsed: ~30 min / 5h00m; 3 rounds remaining)
- **Live Metal Results:** All `12/12` Round 1 lanes + `15` variants rendered live on Apple M4 Metal (`1024×1024`, `--precision f32 --variant det-only`, `0` compile errors, `100% det: true`, `0 LOC` in `crates/`).
- **Independent Audit:** [ROUND1_OPUS_AUDIT.md](ROUND1_OPUS_AUDIT.md) (Claude Opus zero-inflation review of all 12 full-res heroes, variants sheet, profiles, and WGSL source).

## 1. Honest Scorecard (Claude Opus Independent Gate)
- **Top-3 Mean:** `6.5 / 10` (`R1-H03` Spider-Verse **6.8**, `R1-N05` Dual-Refract Eyes **6.5**, `R1-N01` Inés Coils+Volume **6.3**).
- **Overall Mean:** `5.2 / 10` across all 12 exploratory shots.
- **Speed Proof Status:** **0 / 12 proved `<= 5 ms` quiet yet** — every profile hit `contended: true` because cold GPU clock (`lc_before = 2.92 ms`) preceded the 30-frame warmup, AND 4 stylized lanes (`N03`, `H01`, `H02`, `H03`) accidentally mounted the legacy `3.13M`-vert `Groom.bin` (`11.1–11.8 ms`!) on top of `1.1–2.0 ms` head shaders.

## 2. What Worked (Promote & Fuse!)
1. **Graphic / Stylized Face Shading at `~1.1 ms` (`R1-H03`, `R1-H01`, `R1-N03`):** Deliberate stylization sidesteps the Uncanny Valley completely. `H03` Spider-Verse (`6.8` visual / `7.5` cohesion) proved line + dot + color + graphic backdrop cohesion beats 18 ms physical shaders.
2. **Vertex-Shaded Coils + `96×88×64` Baked Hair Volume (`R1-N01`):** `1.73M` coil verts rendered in **`1.78 ms`**, and `vol_off` proved the baked 3D density volume is what creates real volumetric hair depth.
3. **Zero-Raytrace Dual-Refraction Eyes & `oralLight` (`R1-N05`):** Refracted parabolic iris + opposite-side caustic + wet tear meniscus + oral cavity darkener ran in **`4.79 ms` even at idle P-state** (`~1.5 ms` boosted).
4. **Zero-Blur Penner Pre-Integrated Skin (`R1-N04`) + `1.24 ms` Fast Head Pass (`R1-N02`):** Warm believable skin terminator without 10-tap screen-space SSS blur or OpenPBR's 48-tap coat loop.
5. **Color-Rig Drama (`R1-H05` `bladerunner` Teal/Amber):** Almost free cinematic mood once skin saturation is clamped.

## 3. What Failed & Gets Killed / Replaced
- **KILL:** 20-layer Voronoi Shells & Fins (`R1-N02`, `14.44 ms` shells + knitted-cap beaded rows).
- **KILL:** Legacy `3.13M`-vert `Groom.bin` in ALL Round 2 stylized lanes (`11.1–11.8 ms` + crown seam + square inner brows).
- **KILL:** Per-pixel procedural multi-strand cutout inside shadow/hair passes (`R1-N06` spent `6.8 ms` on only `30k` verts!). Replace with **sculpted opaque/tapered 16+-ring hair-clump ribbons** (`<= 0.8 ms`!).
- **KILL:** Broken `R1-H06` Kuwahara impasto (upstream portrait lighting NaN/black speckle + 2.9 px screen-door weave).
- **FIX (Do NOT ship broken):**
  - `R1-N05` nearest-neighbor optical channel fetch → **bilinear filtering** (kills square pixel blocks on lip/nose highlights!).
  - `R1-N01` 14% evenly scattered white steel-wool wires → **clumped tight jet-black coils, dark roots, `~3.5%` subtle silver guard hairs**.
  - `R1-H01` mauve lower-lip "goatee" shadow + empty sky → **authored *Genshin*-style face-shadow threshold map + painted cumulus clouds**.
  - `R1-N03` horizontal scanlines + teal swim-cap slab → **15–40 px form-following brush planes + razor-thin teal rim**.
  - `R1-H03` solid cyan jaw "chin strap" + semi-real eyes → **tapered graphic rim wedges + bold painted comic eyes**.
  - `R1-H02` flat 86%-bright shadows → **restore real directional key-to-fill Pixar contrast** on sculpted clump hair.

## 4. Round 2 Architecture (Fresh 12-Agent Swarm: `6 Neon + 6 Helium` in 2 Coordinated Waves)
Instead of 12 disconnected silos, Round 2 executes **Wave 2A (5 Shared-Part Specialists: `3 Neon + 2 Helium`)** followed immediately by **Wave 2B (7 Look, Hero & Motion Specialists: `3 Neon + 4 Helium`)** consuming Wave 2A's exact verified binary/WGSL parts:
- **Wave 2A (Shared Parts):** `R2-N01` Sculpted Clump Hair (Woman, `<= 0.8 ms`), `R2-N02` Tight-Clumped Jet-Black Coils v2 + Volume (Man, `<= 1.6 ms`), `R2-N03` Bilinear Filtered Eyes v2 + Oral + Painted-Eye Mode, `R2-H01` Ultra-Fast `<= 1.3 ms` Penner Skin + Beard Shadow (Man), `R2-H02` Authored Anime/Stylized Face-Shadow Map (Woman).
- **Wave 2B (Looks + Heroes):** `R2-N04` Spider-Verse v2, `R2-N05` Arcane v2, `R2-N06` Male Hero Fusion (Elba + Elder), `R2-H03` Shinkai v2, `R2-H04` Patina Bronze Sculpture v2 (with sculpted hair), `R2-H05` Pixar Contrast-Restored v2, `R2-H06` Female Stylized Multi-Look & Yaw/Motion Shimmer Proof.
- **Measurement Gate 0:** Run Round 2 profiles with warmup + `--zero-contention` / verified quiet load-control (`<= 10%` drift), targeting **`p95 <= 5.0 ms`** on BOTH Male and Female Heroes and lifting Top-3 visual mean from **`6.5 -> >= 7.5 / 10`**.
