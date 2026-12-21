# Lane 1 Brief — Night Coast (Sunglint Terrain Under Moonlight) & Outbreak

## Owner Critique (Exact Signal)

1. **Night Coast (`01 / 18`, `02 / 18 Flight · 10.25 s`, `03 / 18 Through the glass`):**
   - *"Night coast seems like lights and no land? Where's the green? Should we see green or mountains?"*
   - *"Sunglint looks amazing, that one is fucking beautiful — can't we reuse the same one, but with night lighting?"*
   - *"The night coast (`40`) also has nice lines that look like corridors. But yeah Sunglint v6.3 (`41`) has nice ocean and stuff as well that makes land look more real."*
   - *"Flight · 10.25 s has some better color band mixture, but the overall original (`35`) seems mostly better tbh."*
2. **The Outbreak / Cassini (`05 / 18`):**
   - *"The outbreak new Astra 6.3 (`42`) sucks — Helium is maybe a little bit more elegant / less noise, but the original detail (`37`) is quite nice."*

---

## Visual Targets & Exact References

Inspect these files before editing:
- **Approved Sunglint v6.3 terrain/ocean/cloud shader (`preset 41`):** `stdlib/planet/continuum_surface.wgsl`, `stdlib/planet/clouds_volumetric.wgsl`, `stdlib/planet/orbit.wgsl`, `scenes/serenity_studies/planet/planet-study.wgsl`
- **Approved Sunglint still:** `/Users/nicholasbardy/git/loft/out/serenity-studies/astra-synthesis/stills/planet-sunglint.png`
- **NASA ISS Night Alps Reference (real moonlit snow mountains + land/sea contrast + valley city corridors):** `/Users/nicholasbardy/git/loft/out/serenity-studies/planet-v2/refs/ref1_iss_alps_night.jpg`
- **Previous Astra Night Flight (`35`, crisp framing behind Serenity):** `/Users/nicholasbardy/git/loft/out/serenity-studies/planet-v2/stills/flight-10.25s-iss-night.png`
- **Previous Astra Cassini (`37`, rich eddies) vs Helium Cassini (calmer contrast):**
  - `/Users/nicholasbardy/git/loft/out/serenity-studies/planet-v2/stills/planet-cassini-ringed.png`
  - `/Users/nicholasbardy/git/loft/out/serenity-studies/helium-swarm/clouds-polish/planet-cassini.png`

---

## Part A — Additive Preset `43`: `iss-night-sunglint`

Build a brand-new additive preset `id: 43, name: 'iss-night-sunglint'` (preserving `0–42` bit-exact!) that **reuses `41` (`iss-sunglint-astra2`)'s exact landmass, coastline, shallow-shelf bathymetry, dendritic snow-capped mountain ranges, and 3D broken cumulus cloud streets**, relit for **moonlit orbital night**:

1. **Unmistakable Land vs. Ocean Readability (Fixes "lights and no land"):**
   - Reuse `41`'s crisp continental coastline, bays, and peninsulas.
   - Give ocean a subtle **cool moonlit specular/glint sheen** (dark indigo-navy with faint moon reflection off wind-roughened water, echoing `41`'s ocean structure at night exposure) and a whisper of moonlit shallow-shelf contrast near coasts.
   - Give inland land a **distinct dark matte terrain albedo** (cool slate-charcoal with a very subtle moonlit olive-slate variation across basins/plateaus so land never merges into flat ocean black).
2. **Real Moonlit Dendritic Snow-Capped Mountains (`ref1_iss_alps_night.jpg` + `41`):**
   - Bring `41`'s gorgeous branching snow-capped mountain ranges into moonlit relief! Illuminate the ridges with crisp directional cool silver-blue moonlight + subtle ambient trough shading so the mountain spines carve dramatically between dark valleys and glowing towns — just like the NASA ISS Alps photo!
3. **Rank-Connected City & Rail Corridors (Keep `40`'s best idea!):**
   - Place warm sodium/amber coastal metropolises, port bays, valley towns, and **fine rank-connected highway/rail light corridors** strictly on habitable **land / coastal / valley elevation** (masked out of ocean and high alpine snow peaks, pooling organically in bays and mountain passes!).
   - Keep sharp pinprick sub-pixel metro sparkle with warm amber-gold core → soft sodium cloud-scatter glow where clouds pass over a city.
4. **3D Broken Clouds — Balanced for `Flight · 10.25 s`:**
   - Reuse `41`'s realistic broken 3D cumulus/stratocumulus streets with moonlit tops and subtle ground shadows, **dialed to ~35–45% coverage** (never smearing flat fog over the coastlines or erasing the city networks underneath *Serenity* in `Flight · 10.25 s`!).
5. **Iconic Multi-Layer Airglow + Limb Band:**
   - Keep `40`'s richer multi-band blue Rayleigh → faint warm Na/OH → emerald O(1S) limb color transition, **with enough luminous emerald punch** that the green airglow arc reads crisply behind *Serenity*'s bow in `Flight · 10.25 s` (matching `35`'s iconic framing without `35`'s overly thick 8 px bar — target ~5.5–6 px crisp glowing ribbon).

---

## Part B — Additive Preset `44`: `cassini-ringed-v3` (Outbreak Refinement)

Preserve `37` (`cassini-ringed`) bit-exact, and add `id: 44, name: 'cassini-ringed-v3'`:
- Start directly from **`37` (`cassini-ringed`)** — NEVER from `42`'s smoothed/painted white equatorial stripe!
- Keep **100% of `37`'s intricate turbulent rust/amber/cream storm eddies, marbled equatorial zone, and crisp multi-band ring umbra**.
- Apply **only** a restrained, surgical elegance polish inspired by what the owner liked in Helium's attempt: slightly cleaner sub-pixel anti-aliasing on high-frequency curls (reducing harsh salt-and-pepper grain without losing eddy sharpness), gentler tonal roll-off on the brightest cream crests, and a silky atmospheric limb scatter transition. If `44` ever looks less detailed than `37`, dial back smoothing immediately.

---

## Owned Files & Renders

- **Edit only:** `stdlib/planet/{continuum_surface,clouds_volumetric,atmosphere_limb,orbit}.wgsl` (additive functions only), `scenes/serenity_studies/planet/{variants.js,planet-study.wgsl,planet-sky.wgsl}`, `scenes/serenity_studies/astra_synthesis/planet.cjs`.
- **Render to `/Users/nicholasbardy/git/loft/out/serenity-studies/astra-v3/stills/`** (using `agent-build --gpu-share`):
  - `planet-night-sunglint-hero.png` (preset `43`)
  - `flight-10.25s-v3.png` (preset `43` behind *Serenity*)
  - `cockpit-wide-planet-v3.png` (preset `43` through bridge glass — coordinate final bridge still after Lane 2 finishes, or render with current cockpit first for quick validation!)
  - `planet-cassini-v3.png` (preset `44`)
- **Self-Critique Gate:** Inspect all 4 stills alongside `ref1_iss_alps_night.jpg`, `planet-sunglint.png`, `flight-10.25s-iss-night.png`, and `planet-cassini-ringed.png`. Confirm: (a) land & dendritic snow mountains are unmistakably visible at night, (b) rail corridors trace real valleys/coasts, (c) clouds do NOT blot out the city bay under *Serenity* in `Flight · 10.25 s`, and (d) `cassini-v3` keeps all of `37`'s swirling detail while looking cleaner and more refined.
