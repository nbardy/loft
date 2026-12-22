# Serenity 3D Afterburner Rebuild — Columnar Laminar → 3D `Fibre + Roll + Pockets` Domain-Warped Plume

## Owner Critique (Exact Signal)
- *"The render for the 3D volumetric blast (`v4` `final-volumetric`) is not great — it should be the same as the previous pass (`v3` `final-staged`) where it's a nice column then fades into domain warp, but it's just a weird mist now."*
- Pointed specifically to **`out/sandworm_atlas/wind.html`** (`scenes/salt_maw/{fibre,collar,cells,turbulence}.wgsl`) as inspiration:
  - *"Here I think it was this — not exactly what we want, but has some ideas."*

## Visual Comparison (Inspect Before Coding!)
1. **What worked in `v3` (`final-staged`):** `/Users/nicholasbardy/git/loft/out/serenity-studies/astra-v3/stills/jet-14.2s-v3.png` — razor-sharp, blazing **columnar laminar supersonic core** shooting straight off *Serenity*'s nozzle, transitioning smoothly into **crisp, high-frequency domain-warped fiery filaments and curling plasma tendrils** with dramatic orange/gold-vs-dark contrast!
2. **What broke in `v4` (`final-volumetric`):** `/Users/nicholasbardy/git/loft/out/serenity-studies/astra-v4/stills/jet-14.2s-v4.png` — naive 28-step isotropic 3D value-noise marching smeared out all sharp filaments into soft cotton-candy brown mist AND showed visible raymarching step-slice banding near the nozzle root!
3. **What `salt_maw` (`wind.html` + `scenes/salt_maw/{fibre,collar,cells,turbulence}.wgsl`) teaches us:**
   - **01 Fibre (`fibre.wgsl`):** Crisp axial streamers advected along bending 3D cylindrical paths that spread with the cone — keeping razor directionality as they separate, with a see-through hollow/translucent interior!
   - **02 Roll (`collar.wgsl` + `unravel()`):** Exact **area-preserving cylindrical shears** + **wandering annular cross-section vortex rolls** in `(azimuth, radial depth, released parcel s)` so curls fold over in real 3D cross-section with genuine 3D parallax & self-shadowing!
   - **03 Pockets (`cells.wgsl`):** Overlapping 3D vortices tearing **dark, high-contrast openings** between luminous clumps (NO milky uniform fog!).
   - **04 Material-Sheet Tearing (`fray`):** Evaluate crisp high-frequency `fibre_sheet` streaks & sharp torn edges **after undoing the large 3D curl** (`unravel`) so filaments stay razor-sharp in 3D instead of smearing into mist!

## Exact Engineering Spec (`0 LOC` in `crates/`, `0 LOC` in `scenes/orbital_burn/`)

Add an additive variant **`final-fibre3d`** in `scenes/serenity_studies/jet/{variants.js,jets.wgsl,jump.wgsl}` (keeping `final`, `final-tamed`, `final-staged`, and `final-volumetric` bit-exact untouched!):

1. **Zone 1 — Crisp Columnar Laminar Supersonic Core (`disperse` near `0`, close to nozzle):**
   - Preserve `v3` `final-staged`'s disciplined, blazing **straight collimated supersonic column** with crisp axial Mach-diamond nodes — **ZERO mist, ZERO raymarch step slices**!
   - Smoothly hand off (over axial distance `d` AND parcel age `dt`) from the crisp columnar core into the 3D domain-warped plume!
2. **Zone 2 — True 3D `Fibre + Roll + Pockets` Domain-Warped Fiery Filaments (`disperse → 1`):**
   - Raymarch the 3D expanding plume cone in world `(x, y, z)` using **jittered/blue-noise ray-offsetting + sufficient steps (`40–48` adaptive steps inside the tight shell)** so there are **ZERO visible raymarching rings or step slices**!
   - Use **cylindrical material coordinates `(azimuth, radial depth h, released parcel s)`** inspired directly by `scenes/salt_maw/turbulence.wgsl::unravel()` (adapted for an accelerating supersonic plasma plume — NOT dusty desert sand!):
     - **Fibre streamers:** High-contrast incandescent golden-white / molten-orange plasma ribbons pulled axially along bending supersonic paths.
     - **Annular 3D vortex rolls + area-preserving domain-warp shears:** Growing smoothly with `disperse` so the straight column visibly **breaks into curling 3D fiery tongues and domain-warped vortices** matching the sharp visual energy of `jet-14.2s-v3.png`, now with real 3D cylindrical volume, near-vs-far parallax, and hollow luminous depth!
     - **Vortex pockets & dark backlit absorption:** Sharp dark smoky gaps torn between blazing filaments (Beer-Lambert absorption `exp(-sigma * ds)` + hot inner core illuminating the curling outer tongues), giving cinema-grade fire-and-smoke contrast instead of blurry fog!
   - Preserve **long wake persistence (`12.8–15.3 s+`)** and **`< 0.15%` highlight clipping** at `14.2 s`.
3. **Visual Proof + Synced New Rocket Blast Audio (`out/serenity-studies/jet-fibre3d/index.html`):**
   - Route ALL GPU renders through `~/.local/bin/agent-build --gpu-share` / `--gpu-burst` using prebuilt `LOFT=/Users/nicholasbardy/git/loft/target/lab/loft`.
   - Render matched stills at `13.2 s`, `13.6 s`, `13.8 s`, `14.2 s`, `14.7 s`, and `15.1 s` (comparing **v3 `final-staged`** vs **v4 `final-volumetric` (old mist)** vs **★ v5 `final-fibre3d` (3D Columnar → Domain-Warp Filaments)**).
   - Render the full 60-frame `12.8–15.3 s` 24 fps H.264 clip **`jet-final-fibre3d.mp4`** AND a 3-way/split comparison clip **`jet-fibre3d-split.mp4`**, AND **mux the new physical rocket blast audio** (`/Users/nicholasbardy/git/loft/out/serenity-studies/takeoff-audio/rocket-saturn-takeoff-clip.wav`, AAC 192k 48 kHz stereo) straight onto `jet-final-fibre3d-audio.mp4` so the owner can watch & hear the complete takeoff together!
   - Visually inspect EVERY timestamp (`13.2, 13.8, 14.2, 14.7 s`) side-by-side against `jet-14.2s-v3.png` AND `spindrift/side.webp` — iterate until the column is razor-crisp, the domain-warped curls are sharp & fiery (ZERO cotton-candy mist, ZERO step slices!), and the 3D parallax reads unmistakably in motion!
   - Publish a clean interactive review page at `/Users/nicholasbardy/git/loft/out/serenity-studies/jet-fibre3d/index.html` (curtain slider, 2.5× loupe, synced video+audio player, 0 missing assets) and commit cleanly on `feat/serenity-jet-fibre`.
