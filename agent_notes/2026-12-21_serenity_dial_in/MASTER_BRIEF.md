# Serenity Dial-In v3 — Master Brief (4 Parallel Lanes)

**Owner Goal:** Dial in the last 4 visual elements of the *Serenity* orbital-burn film to cinema-grade quality before merging to `main` and running the final 4K Cinema bake.

**Base Branch:** `feat/serenity-astra-v3` (branched from `feat/serenity-astra-synthesis` `6cec2803`, plus additive `1c957696` jet A/B harness).  
**Worktree:** `/Users/nicholasbardy/git/_wt/serenity-astra-v3`  
**Output Gallery:** `/Users/nicholasbardy/git/loft/out/serenity-studies/astra-v3/index.html`

---

## Locked Elements — DO NOT REGRESS OR OVERWRITE

These elements from `6cec2803` and `main` are **already approved by the owner**:
1. **Cinema Ship Lighting (`scenes/serenity_studies/astra_cinema/` + `helium_cinema/`):** Original detailed *Serenity* mesh & original palette, single grazing solar key, molten drive-core bounce, Enamel Clearcoat, Adaptive 16–48 spp / 8 bounces.
2. **Big Thick Butt-Collar Ring (`scenes/serenity_studies/engine/`):** `pull: 0.22` on `t = 0.776–1.014` (`bulb = 0`), straight-bore sight glasses (`1.014→1.22`).
3. **Sunglint (`preset 41 = iss-sunglint-astra2`):** Owner called it *"fucking beautiful"* — keep `41` bit-exact untouched and reuse its terrain/ocean/mountain/cloud system as the geometric foundation for Lane 1!
4. **Previous Outbreak / Cassini (`preset 37 = cassini-ringed`):** Preserve `37` bit-exact untouched.
5. **All existing planet presets `0–42`:** Strictly additive! Never break existing preset IDs `0–42`.
6. **Starlight v4 & No-Doop Audio (`dogs = false`):** Preserve untouched.

---

## Hard Architectural Red Lines (MANDATORY)

- **0 LOC in `crates/`** — pure `stdlib/` + `scenes/serenity_studies/` WGSL/Loft/JS only.
- **0 LOC in `scenes/orbital_burn/`** — keep production film scene untouched during study dial-in.
- **NO creative LUTs** — owner explicitly excluded LUT work (*"don't worry about LUTs for now we have others doing it"*).
- **Prebuilt Loft Binary:** Always use `/Users/nicholasbardy/git/loft/target/lab/loft` (`LOFT=/Users/nicholasbardy/git/loft/target/lab/loft`). Never compile Rust.
- **GPU Scheduling:** Route **every** GPU render through `~/.local/bin/agent-build --gpu-share` (or `--gpu-burst` for quick single-frame probes under 90 s). Never run raw unguarded GPU renders.
- **Self-Critique Loop:** Every lane MUST visually inspect its own rendered stills/frames against the reference photos AND the previous baseline (`6cec2803` / `planet-v2` / `inserts-round3`) before finishing. Do not stop at "first compile" — iterate shaders/geometry until the image genuinely clears the visual bar.

---

## The 4 Parallel Lanes

Spawn 4 parallel subagents (one per lane below), each owning disjoint files so there are zero merge conflicts, then integrate & publish one unified interactive review page at `/Users/nicholasbardy/git/loft/out/serenity-studies/astra-v3/index.html`:

| Lane | Brief File | Primary Owned Files | Deliverables |
|---|---|---|---|
| **Lane 1: Night Coast (Sunglint-Night) & Outbreak** | [01_NIGHT_COAST_AND_OUTBREAK.md](./01_NIGHT_COAST_AND_OUTBREAK.md) | `stdlib/planet/*.wgsl` (additive), `scenes/serenity_studies/planet/{variants.js,planet-study.wgsl,planet-sky.wgsl}`, `scenes/serenity_studies/astra_synthesis/planet.cjs` | Additive presets `43` (`iss-night-sunglint`) & `44` (`cassini-ringed-v3`); hero still, `flight-10.25s`, `cockpit-wide-planet`, `planet-cassini` |
| **Lane 2: True *Serenity* Bridge Cabin** | [02_SERENITY_BRIDGE_CABIN.md](./02_SERENITY_BRIDGE_CABIN.md) | `scenes/serenity_studies/inserts/{cabin.js,cabin-mesh.wgsl,parts.js,set.js,shots.js,cameras.js,surface.wgsl,lamps.wgsl,ghost.wgsl,watch.cjs}` | Structural cabin rebuild matching `ref1–ref3` (2-pane V-nose, split twin L-consoles, sunken center crate well); 5 key stills + oblique probe + 127f `cockpit.mp4` |
| **Lane 3: Feed Tube Gas + Burning Meteors/Smoke** | [03_FEED_TUBE_GAS_METEORS.md](./03_FEED_TUBE_GAS_METEORS.md) | `scenes/serenity_studies/inserts/pipe-embers.wgsl`, `scenes/serenity_studies/engine/shaders/pipe-embers.wgsl` | Volumetric turbulent glowing gas + irregular burning embers/meteors glancing off quartz walls with asymmetrical flaming streaks & curling smoke wakes; stills `f36`, `f58`, `f74`, `f82` + 96f `feed.mp4` |
| **Lane 4: Staged Boost Jet Plume** | [04_BOOST_JET_STAGED_PLUME.md](./04_BOOST_JET_STAGED_PLUME.md) | `scenes/serenity_studies/jet/{variants.js,jump.wgsl,plumes.wgsl,jets.wgsl}`, `scenes/serenity_studies/baseline/{render.cjs,render_jet_ab.cjs,compose_jet_ab.py}` | Additive `final-staged` jet variant: longer persistence, starts tight/straight near nozzle (`final-tamed`) and disperses downstream & over time into wavy turbulent plume (`final`); 60f animated split comparison `jet-v3-split.mp4` + `13.6 s` / `14.2 s` / `14.6 s` stills |

---

## Integration & Verification Checklist (Before Final Commit)

1. Verify `git diff --stat` shows **0 files in `crates/`** and **0 files in `scenes/orbital_burn/`**.
2. Run `node --check` on every modified `.js` / `.cjs` file and verify all `.loft` / `.wgsl` graphs compile with 0 Naga errors.
3. Build one clean, fast interactive HTML comparison page at `/Users/nicholasbardy/git/loft/out/serenity-studies/astra-v3/index.html` (same clean curtain / A-C / single / 2.5× loupe UX as `astra-synthesis/index.html`), comparing **Previous Astra** vs **Astra 6.3 (`6cec2803`)** vs **★ Astra v3 Dial-In**, with **all 4 lanes' stills + playable `cockpit.mp4`, `feed.mp4`, `jet-v3-split.mp4`** + reference thumbnails (`ref1–ref3` bridge, `ref1` ISS Alps, `ref5` Sunglint, `ref3` Cassini). Verify **0 broken asset links**.
4. Commit all clean code + brief notes cleanly on `feat/serenity-astra-v3` (never commit `out/`). Report concise metrics, visual self-critique, and exact artifact paths.
