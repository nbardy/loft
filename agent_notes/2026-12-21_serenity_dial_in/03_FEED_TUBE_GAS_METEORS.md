# Lane 3 Brief — Feed Tube: Turbulent Gas + Burning Meteors & Smoke Wakes

## Owner Critique (Exact Signal)

- *"the feedtube still looks like cute particles instead of gas bouncing around and like weird soccer ball comets and not cool embers/meteors leaving asymmetrical trails as they burn and smoke."*
- Earlier feedback: *"the comets are basically [flying] sideways, the trails don't follow the actual movement and they don't really bounce around."*

---

## Root Cause Diagnosis (Why It Looked Like "Cute Soccer-Ball Comets")

Inspect the current stills and shader first:
- `/Users/nicholasbardy/git/loft/out/serenity-studies/astra-synthesis/stills/feed-f74.png`
- `/Users/nicholasbardy/git/loft/out/serenity-studies/astra-synthesis/stills/feed-f82.png`
- `scenes/serenity_studies/inserts/pipe-embers.wgsl`
- `scenes/serenity_studies/engine/shaders/pipe-embers.wgsl`

Why it still fails the cinema eye test:
1. **Discrete round glowing spheres ("soccer-ball comets"):** Individual particles have smooth spherical falloff heads (`smoothstep` balls) spaced neatly apart, reading like toy marbles / game-engine point sprites rather than chaotic, violent fuel combustion inside a quartz sight glass.
2. **Overly tidy, symmetrical tails ("cute particles"):** Even though `6cec2803` curved the tails along velocity, each ember still has a clean, uniform, symmetric tear-drop ribbon behind a bright ball — zero tearing, zero turbulent shear, zero soot/smoke absorption, and zero roaring incandescent gas medium filling the tube!
3. **Weak gas flow & wall-bounce drama:** A fuel feed tube driving a fusion/reaction engine shouldn't be an empty vacuum tube with 12 cute dots floating through it — it should be a **roaring pressurized stream of turbulent luminous plasma/gas** swirling, compressing, and ricocheting through the quartz bore, carrying **irregular, jagged, tumbling burning embers/meteors** that **strike the glass walls, flare white-gold on impact, scatter asymmetric micro-sparks, and shed ragged, wind-sheared flaming streaks and dark-edged curling smoke/soot wakes**!

---

## Physical & Shader Design Target

Rebuild the volumetric raymarch inside the quartz bore (`pipe-embers.wgsl`, keeping both `inserts/pipe-embers.wgsl` and `engine/shaders/pipe-embers.wgsl` cleanly in sync if shared):

1. **Layer 1 — Roaring Turbulent Gas Stream (Continuous Volumetric Flow):**
   - Domain-warped 3D curl/anisotropic advected FBM plasma/gas flowing axially along the tube with helical vorticity and **wall-boundary deflection** (shear layers hugging and swirling off the cylindrical quartz inner wall!).
   - Multi-temperature color ramp: deep dark smoky amber-charcoal troughs → incandescent burnt-orange/rust plasma filaments → hot golden shear eddies where high-velocity gas streams deflect off the wall.
   - True optical depth (emission + absorption `exp(-sigma_t * ds)`), NOT pure additive glow! This prevents milky washout and lets bright cores punch dramatically *through* darker smoky swirls.
2. **Layer 2 — Irregular Burning Meteors / Jagged Embers (NO Soccer Balls!):**
   - Replace smooth round spheres with **anisotropically stretched, FBM-eroded jagged glowing chunks/sparks** (tumbled along their 3D velocity vector, brightness modulated by burning flicker & wall-graze energy).
   - **Real billiard wall ricochets with impact flare:** When a meteoroid grazes/bounces off `r = R_inner`, trigger a sharp **white-hot incandescent scrape/ricochet flash** + a short burst of tiny **asymmetric tangential spark splinters** peeling off the impact point along the glass!
3. **Layer 3 — Asymmetrical Flaming Trails & Curling Smoke Wakes:**
   - Every burning meteor leaves a **turbulently sheared, asymmetrical wake** along its true curved post-bounce trajectory:
     - **Hot inner ablation streak:** ragged, torn white-amber plasma filaments fluttering unevenly to one side under the local curl-noise crossflow (never a symmetric geometric cone or neat ribbon!).
     - **Dark-orange → dark-charcoal curling smoke plume:** downstream of the hot flame, the wake cools into **absorbing, backlit smoky tendrils** (`transmittance` darkening + warm forward-scattered rim light from the nearby gas and other meteors!). This glowing-ember + dark-backlit-smoke contrast is THE cinema secret that separates real burning meteors from "cute neon particles"!
4. **Quartz Sight Glass Realism:**
   - Crisp Fresnel specular reflections & subtle internal caustics/heat-refraction on the curved quartz walls, brass ferrule shadow framing at both ends, zero highlight clipping blowouts (keep fiery detail crisp in the bright cores!).

---

## Owned Files & Renders

- **Edit only:** `scenes/serenity_studies/inserts/pipe-embers.wgsl` and `scenes/serenity_studies/engine/shaders/pipe-embers.wgsl` (do NOT modify `cabin.js` / `set.js` bridge layout owned by Lane 2!).
- **Render to `/Users/nicholasbardy/git/loft/out/serenity-studies/astra-v3/`** (via `agent-build --gpu-share`):
  - `stills/feed-f36-v3.png` (early surge)
  - `stills/feed-f58-v3.png` (mid turbulent flow + wall ricochet)
  - `stills/feed-f74-v3.png` (matched comparison frame)
  - `stills/feed-f82-v3.png` (matched comparison frame)
  - `feed-v3.mp4` (full 96-frame smooth H.264 clip — verify true fluid motion, genuine wall ricochets, asymmetrical torn trails, and curling backlit smoke!)
- **Self-Critique Gate:** Inspect `feed-f36/58/74/82-v3.png` AND inspect consecutive frames from `feed-v3.mp4` (`f72, f74, f76, f78`). Verify: (a) ZERO round "soccer-ball" dots, (b) unmistakable pressurized turbulent gas swirling inside the glass, (c) irregular burning meteors genuinely ricocheting off the tube wall with asymmetric torn flame+smoke wakes, and (d) rich dark-smoke vs incandescent-core dynamic range.
