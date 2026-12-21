# Serenity v4 Final Polish Brief (4 Parallel Micro-Lanes)

**Base Commit:** `96010be4` (`feat/serenity-astra-v3` — ALL v3 wins intact!).  
**Branch / Worktree:** `feat/serenity-astra-v4` at `/Users/nicholasbardy/git/_wt/serenity-astra-v4`  
**Output Gallery:** `/Users/nicholasbardy/git/loft/out/serenity-studies/astra-v4/index.html`  
**Hard Guardrails:** **0 LOC in `crates/`**, **0 LOC in `scenes/orbital_burn/`**, **0 creative LUTs**, prebuilt `LOFT=/Users/nicholasbardy/git/loft/target/lab/loft`, ALL GPU renders via `~/.local/bin/agent-build --gpu-share` (or `--gpu-burst`).

---

## Lane A — True 3D Volumetric Raymarched Afterburner & Afterglow (`jets.wgsl` + `jump.wgsl`)

**Owner Signal:**
- *"The staged looks good ... Also the afterburner is nice, but the problem is that the afterglow looks a little too 2D and not 3D — is that a 2D noise field or 3D volume? Seems like a flat one. Okay fix that for sure."*

**Exact Root Cause:**
- `gasFinalStaged` in `scenes/serenity_studies/jet/jets.wgsl` currently projects the exhaust axis onto a 2D film line `(along, across)` and evaluates a flat 2D curl-noise billboard sheet (`jetFrame` + `jetBands`). Zero 3D cylindrical volume thickness, zero 3D parallax down the exhaust barrel, and zero foreground-vs-background smoke self-occlusion.

**Upgrade Specification (Additive — preserve `final`, `final-tamed`, and `final-staged` as-is; add `final-volumetric` or upgrade `final-staged-3d` and showcase it cleanly!):**
1. **True 3D World-Space Cone/Tube Raymarching:**
   - `jump(uv, color)` in `jump.wgsl` ALREADY computes the 3D world ray `ray = normalize(forwardAxis + (p.x * rightAxis - p.y * upAxis) / focal)` from `eye`, with the ship moving along `-z` (`nozzle` at `(0, 0, -2.252)`, wake extending along `-z` from `-2.252` back to `-2.252 - reach`).
   - Analytically intersect the 3D ray `eye + t * ray` against the expanding 3D bounding cone/cylinder around `(0, 0, z)` (clamped against `SceneDepth` so the ship occludes the plume cleanly!).
   - March `20–28` jittered (blue-noise / hash dithered) 3D steps through the bounding volume between `[tNear, tFar]`.
2. **Real 3D Curl-Warped Volume Density & Staged Collimation → Dispersion:**
   - At each 3D sample point `P = (x, y, z)`, compute axial distance `d = -2.252 - z`, parcel birth time `te = jetBirthW(travel - d, 0.56)`, parcel age `dt`, and radial distance `r3 = length(P.xy) / R(d, dt)`.
   - Keep the **exact approved staging**: tight, straight, high-energy supersonic Mach-cell core near the nozzle (`disperse ≈ 0`) smoothly expanding `2.5–3.2×` into **true 3D swirling, rotating curl-warped plasma billows** downstream & over time (`disperse → 1`), with long persistence across `12.8–15.3 s+`!
3. **True Beer-Lambert Emission + Absorption + Internal Core Scattering:**
   - Accumulate `transmittance *= exp(-sigma_t * density * ds)` along the 3D ray!
   - Model **two coupled volumetric media**:
     - **Incandescent inner plasma core** (blazing pale-gold → molten orange blackbody emission cooling with `dt`).
     - **Cooler turbulent outer afterglow / smoke shell** (`r3` near `0.55–1.25`) that **physically occludes and wraps in 3D** around the hot core, catching **warm internal forward/radial scattering** from the blazing core on its inner faces while showing darker smoky-copper silhouettes on its outer billowing lobes!
   - Maintain `< 0.15%` highlight clipping at `14.2 s`.
4. **Renders (`out/serenity-studies/astra-v4/`):**
   - `stills/jet-13.2s-v4.png`, `stills/jet-13.8s-v4.png`, `stills/jet-14.2s-v4.png`, `stills/jet-14.7s-v4.png`
   - `jet-v4-split.mp4` (`final-staged` 2D vs `★ final-volumetric` 3D, 60f, 24 fps, H.264) + solo `jet-final-volumetric.mp4`.

---

## Lane B — Bridge Center Column Light Transport & Ghost Wrist Fix (`scenes/serenity_studies/inserts/`)

**Owner Signal:**
- *"the ghost wrist has a weird 90deg angle that like snaps the wrist — we want to change that"*
- *"otherwise cabin looking better, one thing that is weird is the edges of the middle column are weird and don't have a nice effect of light on the edge ... Look at this where in the middle it's weirdly sharp, should probably bend some light around it or something? IDK what physics but something is missing in light transport is my general feeling."*

**Inspect First:**
- `scenes/serenity_studies/inserts/{set.js,shots.js,surface.wgsl,finish.wgsl,ghost.wgsl,lamps.wgsl,cabin.js,watch.cjs}`
- Existing v3 frames: `/Users/nicholasbardy/git/loft/out/serenity-studies/astra-v3/stills/bridge-{wide,beat84,beat124}-v3.png`

**Part 1 — Natural Anatomical Ghost Wrist (`ghost.wgsl` / `set.js`):**
- Diagnose the exact bone/capsule/joint transform where the ghost hand/forearm meets the wrist at grip (`frames 70–127`, visible in `beat84` & `beat124`).
- Eliminate the broken ~90° wrist snap! Align the forearm axis smoothly into the wrist and palm/knuckles (`≤ 15–25°` natural ergonomic extension/ulnar angle as fingers wrap the `LAUNCH` throttle lever) across the entire reach → grip → throw animation.

**Part 2 — Physical Window/Mullion Light Transport (`surface.wgsl`, `finish.wgsl`, `set.js`):**
Fix EVERY physical reason the center spine column edges looked pasted-on / razor-sharp:
1. **Spatially-Varying Earth-vs-Space Window Irradiance (Kill Uniform Synthetic Edge Rim!):**
   - Compute actual directional hemisphere light coming through the left & right forward windows based on elevation/view angle relative to the planet horizon:
     - **Lower pillar & sill (facing moonlit Earth & glowing emerald airglow):** catches soft cool navy-blue earthshine + subtle emerald airglow grazing Fresnel specular on the chamfered bevels.
     - **Upper pillar (facing pitch-black deep space):** rim irradiance **falls off smoothly into deep near-black shadow** instead of staying evenly bright white-grey against black space!
   - Also break up the uniform cyan bottom-sill bar so its bounce varies naturally with the planet below and drops cleanly into dark contact shadow where the sill meets the center mullion corner.
2. **Recessed Dark Neoprene Weatherstrip Gasket + Laminated Glass Edge Scatter:**
   - Insert a dark matte rubber gasket recess (`~8–12 mm`) between the painted blue steel mullion edge and the glass pane, plus a subtle **thick laminated glass edge catch-light / dusty frosted perimeter scatter band** (`2–4 cm` inward along the glass border) that catches gentle forward-scattered light from Earth's horizon & cabin tungsten lamps — replacing the harsh flat bright strip!
3. **Micro-Crevice AO at Brackets, Conduits & Corrugations:**
   - Add crisp analytical/geometric contact occlusion where the two vertical black conduits, U-clamp brackets, and corrugated louvers seat against the blue steel column so nothing looks pasted on.
4. **Physical Optical Lens Veiling-Glare / Light-Wrap (Halation in `finish.wgsl`):**
   - Add a restrained, physically motivated **wide-radius low-amplitude optical bloom / light-wrap pass** (using `SceneDepth` or bright sky/planet mask) so bright horizon/airglow light **softly wraps/bleeds (`2–6 px`) across the silhouetted dark mullion & window frame edges** like a real anamorphic/spherical 35 mm cinema lens — eliminating the harsh digital 1-pixel alpha-cutout feeling completely!
   - **Check carefully:** Do NOT wash out cabin contrast or blur fine switches/dinosaurs — keep it strictly optical edge halation + realistic directional rim falloff!

**Renders (`out/serenity-studies/astra-v4/`):**
- `stills/bridge-column-crop-v4.png` (close-up verification crop right on the center column + window junction + bottom sill!)
- `stills/bridge-wide-v4.png`, `stills/bridge-beat84-v4.png` (wrist check!), `stills/bridge-beat124-v4.png` (wrist check!)
- `cockpit-v4.mp4` (full 127f H.264 clip)

---

## Lane C — Feed Tube Speed & Translucent Flame Balance (`inserts/pipe-embers.wgsl` + `engine/shaders/pipe-embers.wgsl`)

**Owner Signal:**
- *"The feed tube can be a little slower I think and otherwise it's looking cool — we can make the flaming stuff a little more transparent to show off the cool sparks more."*

**Exact Surgical Tuning (DO NOT lose the awesome v3 chaotic bouncing spark & burning meteor style!):**
1. **Slow motion cadence to `~0.68–0.72×` of v3 speed:** Slow down the axial gas advection and meteoroid transit velocity so the viewer's eye can savor every wall ricochet, scrape flare, and asymmetric curling smoke wake in `feed-v4.mp4`.
2. **More Translucent Gas/Flames → Let the Jumping Sparks Pop:**
   - Reduce the continuous volumetric gas/flame optical density & opacity by `~30–40%` (keep the fiery wispy turbulent structure and backlit dark smoke wisps, just less opaque veil!).
   - Keep (or slightly boost `+15%`) the crisp incandescent jumping/ricocheting sparks & impact scrape flares so they read with crystal clarity dancing *through* the translucent roaring fire inside the quartz glass!
3. **Renders (`out/serenity-studies/astra-v4/`):**
   - `stills/feed-f36-v4.png`, `stills/feed-f58-v4.png`, `stills/feed-f74-v4.png`, `stills/feed-f82-v4.png`
   - `feed-v4.mp4` (96f H.264 clip)

---

## Lane D — Port Jumping/Ricocheting Sparks Into Main Engine Chamber (`scenes/serenity_studies/engine/` & `embers/` / `camera/`)

**Owner Signal:**
- *"Also those jumping sparks in the tube are looking really nice and would make sense inside the engine as well — we nailed that style!"*

**Design Target:**
1. Inspect how the main engine chamber opening / bore renders its sparks & motes (`scenes/serenity_studies/engine/shaders/{motes.wgsl,swarm.wgsl,bore.wgsl,corona.wgsl}`, `scenes/serenity_studies/embers/{looks.wgsl,motes.wgsl,swarm.wgsl}`, and `scenes/serenity_studies/camera/{motes.wgsl,swarm.wgsl}` — remember `opening-v3-before` dark obsidian bore is locked, do NOT brighten the bore walls!).
2. Port the **exact visual language** of the v3/v4 feed-tube jumping sparks into the **main engine core / combustion bore** (additive variant so the baseline stays bit-exact preserved!):
   - Irregular incandescent hot ember/spark cores that **bounce/ricochet off the inner engine ribs/bore wall** with brief white-gold impact flares, shedding tiny asymmetric torn sparks and wispy translucent fiery/smoky wakes — **preserving the dark obsidian bore contrast** (`opening-v3-before` mood!) so the jumping sparks pop violently out of the dark mechanical cavity!
3. **Renders (`out/serenity-studies/astra-v4/`):**
   - Matched engine chamber stills (`engine-sparks-early-v4.png`, `engine-sparks-peak-v4.png`, plus `before` comparison stills from the existing baseline) and a short animated clip `engine-sparks-v4.mp4` (`48–72f`, 24 fps, H.264) showing the jumping sparks ricocheting inside the engine!

---

## Unified Review Gallery (`/Users/nicholasbardy/git/loft/out/serenity-studies/astra-v4/index.html`)

Build ONE self-contained interactive review page at `/Users/nicholasbardy/git/loft/out/serenity-studies/astra-v4/index.html` containing:
- **3-way Curtain / A-C / Single / 2.5× Loupe plates** comparing `Previous / Baseline` vs `Astra v3 (96010be4)` vs `★ Astra v4 Final Polish` across all 4 lanes (`3D Volumetric Jet`, `Bridge Column Light & Wrist`, `Feed Tube`, `Main Engine Sparks`), plus the locked `Night Coast v3` & `Outbreak v3` plates for one-stop sign-off!
- **All playable H.264 clips:** `jet-v4-split.mp4`, `jet-final-volumetric.mp4`, `cockpit-v4.mp4`, `feed-v4.mp4`, `engine-sparks-v4.mp4`.
- **Embedded Hand-over Audio Players** (so the owner never needs two tabs!): `aperture`, `firm`, and `smooth aperture` (`../helium-swarm/audio-mix/master-handover-*-nodoop.wav`).
- Verify **0 broken asset links**, `node --check` on all edited JS/CJS, 0 Naga shader errors, **0 LOC in `crates/`**, **0 LOC in `scenes/orbital_burn/`**, and commit cleanly on `feat/serenity-astra-v4`!
