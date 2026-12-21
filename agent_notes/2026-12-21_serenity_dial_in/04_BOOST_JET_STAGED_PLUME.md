# Lane 4 Brief — Staged Boost Jet Plume (Long Persistence: Tight → Wavy Disperse)

## Owner Critique (Exact Signal)

- *"Boost: the second one (`final-tamed`) is nice, but they both fade too fast — we should have the trail start like the second tight more straight one and then over time disperse like the wavy one (`final` / untamed)!"*

---

## Root Cause Diagnosis

Inspect the existing jet shaders and animated comparison first:
- `scenes/serenity_studies/jet/{variants.js,jump.wgsl,plumes.wgsl,jets.wgsl}`
- `scenes/serenity_studies/baseline/{render.cjs,render_jet_ab.cjs,compose_jet_ab.py}`
- Existing stills & video: `/Users/nicholasbardy/git/loft/out/serenity-studies/helium-swarm/jet-end-sky/jet-ab-split.mp4`

Why both previous variants fell short of the owner's vision:
1. **`final` (untamed):** Great billowing, wavy turbulent plasma dispersion and dramatic energy — **but** too noisy/wavy right at the nozzle root AND clips highlights (`1.11%` clip at `14.2 s`), AND fades out too abruptly as *Serenity* streaks away.
2. **`final-tamed`:** Clean, disciplined, razor-sharp supersonic core right behind the engine (`0.01%` clip) — **but** stays too stiff/uniform along its whole length and **fades out too quickly** instead of lingering as a dramatic luminous wake behind the ship!
3. **Real physical rocket/fusion-boost plume dynamics (what the owner just nailed intuitively!):**
   - **Zone 1 — Nozzle Root / Early Age (`s` small, `age` small):** Supersonic, high-momentum, **tightly collimated, straight, laminar core** with crisp shock-diamond / Mach-cell structure and controlled incandescent white-amber brightness (`final-tamed` look, zero clipping!).
   - **Zone 2 — Mid-to-Far Wake / Later Age (`s` grows, `age` grows):** As exhaust momentum decays and Kelvin-Helmholtz shear takes over, the plume smoothly transitions (`smoothstep` in **both** axial distance downstream `s` AND elapsed wake age `dt`!) into **expanding, billowing, curl-warped wavy turbulent dispersion** (`final` / untamed look) — widening radially, breaking into swirling golden-orange-amber plasma eddies and glowing vapor wisps!
   - **Longer Persistence (Fix "fade too fast"):** Extend the temporal & spatial persistence envelope (`jetUntil` / tail opacity / cooling decay curve) so the dispersed wavy wake **lingers visibly across the frame** as *Serenity* accelerates into the orbital burn instead of vanishing immediately — cooling naturally from blazing incandescent white-gold → rich molten orange → translucent ember-amber smoke-glow before softly dissolving into the starfield!

---

## Additive Implementation Design

Preserve `final` and `final-tamed` completely untouched! Add a new additive variant **`final-staged`** in `scenes/serenity_studies/jet/variants.js` (and `jump.wgsl` / `plumes.wgsl` / `jets.wgsl` + wired cleanly into `scenes/serenity_studies/baseline/render.cjs`):

1. **Spatiotemporal Collimation-to-Dispersion Envelope (`disperse = f(axial_dist, wake_age)`):**
   - At the nozzle & fresh ignition (`disperse ≈ 0`): tight radial Gaussian/super-Gaussian radius, low curl-warp amplitude, crisp axial Mach-diamond pressure nodes, high-velocity straight streaks (`final-tamed` discipline, **< 0.15% highlight clip**).
   - Downstream & as the trail ages (`disperse → 1`): radial width expands `2.2×–3.2×`, domain-warped curl/wave turbulence ramps up smoothly into undulating asymmetric plasma billows (`final` untamed drama), and internal texture shifts from sharp laminar jets to ragged swirling plasma wisps.
2. **Extended Wake Longevity & Natural Thermal Cooling:**
   - Slow down the axial + temporal opacity decay significantly so the full wake ribbon holds across the orbital burn (`12.8 s → 15.3 s+`, check `jetUntil` / `SPANS.launch` so the residual dispersing wake isn't hard-clipped prematurely if `jump()` exits early — fade gracefully!).
   - Couple brightness decay with a **blackbody cooling ramp** (incandescent pale gold core → saturated amber-orange mid-plume → deep fiery copper/violet-smoke tenuous edges) so the lingering tail stays rich and filmic without washing out the night planet or stars behind it.
3. **Clean Comparison Harness:**
   - Extend/add a non-destructive v3 comparison render script producing:
     - 3-way or A/B animated 24 fps clip `jet-v3-split.mp4` (`12.8–15.3 s`, 60+ frames) comparing **`final` (untamed)** / **`final-tamed`** vs **`★ final-staged (v3)`** so the owner can watch the tight launch → billowing wavy dispersion & longer lingering trail in real motion!
     - Matched high-res stills at `t = 13.2 s` (ignition/collimated launch), `t = 13.8 s` (mid burn), `t = 14.2 s` (peak dispersion), and `t = 14.7 s` (lingering wavy wake persistence check!).

---

## Owned Files & Renders

- **Edit only:** `scenes/serenity_studies/jet/{variants.js,jump.wgsl,plumes.wgsl,jets.wgsl}`, `scenes/serenity_studies/baseline/{render.cjs,render_jet_ab.cjs,compose_jet_ab.py}` (strictly additive — preserve `final` and `final-tamed` bit-exact!).
- **Render to `/Users/nicholasbardy/git/loft/out/serenity-studies/astra-v3/`** (via `agent-build --gpu-share`):
  - `stills/jet-13.2s-v3.png`, `stills/jet-13.8s-v3.png`, `stills/jet-14.2s-v3.png`, `stills/jet-14.7s-v3.png` (plus matched `final-tamed` & `final` comparison plates at `13.8 s`, `14.2 s`, `14.7 s`)
  - `jet-v3-split.mp4` (60+ frames, 24 fps, H.264, `final-tamed` vs `★ final-staged` — plus solo `jet-final-staged.mp4`)
- **Self-Critique Gate:** Inspect all 4 timestamps (`13.2 s`, `13.8 s`, `14.2 s`, `14.7 s`) AND check highlight clip % at `14.2 s` (`< 0.15%`). Verify: (a) right near the nozzle / early burn it looks tight, straight, and disciplined like `final-tamed`, (b) downstream & at `14.2–14.7 s` it unmistakably expands & disperses into wavy billowing turbulent plasma like `final` untamed, and (c) at `14.7 s` the dispersed wake is STILL visibly glowing & lingering rather than vanished!
