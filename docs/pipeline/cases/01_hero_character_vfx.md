# Case 1: Film / AAA Game Hero Character (The Ash-Marsh Warden Post-Mortem)

> **Grounded in reality:** 13 actual iterations of `scenes/boss_heron_v09.loft` and `scenes/boss_heron_v13.loft` on Apple M4 Metal (`1280×720`).

---

## 1. The Goal
Build a menacing, film-grade cloaked heron video-game boss with real draped wool clothing, an unmistakable avian silhouette, predatory idle motion, dramatic chiaroscuro lighting, and interactive frame rates (`30–80 FPS`).

## 2. What Actually Happened Without Pipeline Tooling (v1 → v13)

| Version | Breakthrough | Real Failure Mode That Cost an Iteration | Pipeline Tool That Would Have Caught It Immediately |
| :--- | :--- | :--- | :--- |
| **v1 → v2** | Split 1 giant kind into 4 tight kinds (`5.4 → 112 FPS`) | `L = 10.75` ate raymarch cutouts; portrait camera looked straight down | `inspect` (reports `l_max` + camera pitch/framing before render) |
| **v5 → v8** | Bump-mapped PBR, exact `L = 1.00`, FXAA, soft contact shadows (`40.6 FPS`) | Smooth SDF shells still read as glossy foam; wool dots too large | `aov --strip clay,normal,ao,beauty` + `sweep` on `wool_freq` |
| **v9 → v10** | Two-sided GPU-tessellated `Surface` cloth (`78.9 FPS`) + backface `nl` fix | Capelet started 18 cm *inside* cloak; hood hovered like an A-frame tent | `slice --plane x=0 --plane y=1.65` + `clearance` gate (50 ms CPU!) |
| **v11** | Predatory avian idle animation + `sculpt.loft` + `ibl.loft` + lantern halo | Still looked like a human skull with a chin; hood hovered 10 cm above skull; IBL blew eye slit to solid white | `sheet --views side --clay --ref heron.jpg` + `slice --plane x=0` + `exposure` (`blown_white_pct`) |
| **v12** | Streamlined heron skull + crown-resting hood + `DepthBuf` cloth GTAO (`36.2 FPS`) | White sclera bulge behind iris; mid-beak drilled notch; floating capelet collar band | `slice --plane y=1.83` + `sweep` on `eye_coat × limbal` |
| **v13** | Storm-cloud chiaroscuro + 11–12 mm 3D rolled wool hems + tattered capelet + circular sanctuary | `round_cone` dais created a 2.45 m dome & `MarshGround` blew shadow frustum to 35.5 m *(both caught on CPU by `loft inspect`!)*; glossy marsh puddle blew out to snow-white | `inspect` *(already saved 2 GPU runs!)* + `exposure` gate (`MarshGround: >90% clipped white`) |

## 3. Honest Architectural Split for Movie-VFX Character Quality

Trying to hand-type a Weta-grade organic creature purely out of `round_cone`s + `ellipsoid`s in text is fighting uphill. Here is the realistic division of labor:

### What the **External Sculpt / 3D-Gen** Does
- Hero organic anatomy with intricate silhouette nuance: sculpted heron skull, weathered beak keratin, gaunt clawed hands, ornate etched brooch, carved lantern cage (`.glb` with baked tangent normal/roughness/AO maps).

### What the **Data Pipeline (`loft-tools`)** Does
1. **`asset-import heron_skull.glb --capsules 12`** → normalizes scale, fits exact `L = 1.00` capsule colliders for head/neck/shoulders/torso, and emits semantic anchors (`ANCHOR_CROWN`, `ANCHOR_BROOCH`, `ANCHOR_GRIP`).
2. **`cloth-rest-bake`** → runs `stdlib/physics/cloth_drape.wgsl` (XPBD) for 240 steps under gravity over the fitted body colliders so the hood, capelet, and cloak settle into genuine asymmetric tension folds instead of hand-tuned trig waves.
3. **`slice --plane x=0 --plane y=1.82` + `clearance`** → verifies on CPU (<100 ms) that the hood rests 1.4 cm on the crown and the capelet clears the cloak by `>= 2.5 cm` with zero detached floating collar rings.
4. **`aov` + `exposure` gate** → flags `MarshGround` clipped white pixels and blown-out eye specular automatically.
5. **`sweep`** → renders a `3×3` grid of `eye_coat × marsh_rough` in 0.3 s; LLM picks the crispest cell and runs **`set-params`** to bake the values back into `.loft`.
6. **`lookdev`** → renders a 360° light-orbit turntable + idle clip + updates `trail.html`.

### What the **Engine (`crates/` + `stdlib/`)** Does at Runtime
- Renders the unified `Vis64` frame mixing `Draw::Mesh` (hero skull/hands/halberd) + `Surface`/XPBD cloth (hood/capelet/cloak) + `Traced` SDFs (circular ruined sanctuary, wet marsh) in one shadow map, one `DepthBuf` GTAO pass, and one chiaroscuro `boss_light` shader at `30–60 FPS`.
- Executes the live predatory avian idle (`rot_y/rot_x/rot_z` head saccades, breathing, pendulum lantern sway, wind turbulence).

## 4. Realistic Verdict
- **Pure-code `.loft` alone:** Great for stylized/iconic indie characters, rapid prototypes, and parametric boss variants; hits diminishing returns around photoreal organic faces after ~10 iterations.
- **Hybrid `.glb` + XPBD `cloth-rest-bake` + `slice`/`aov`/`sweep` pipeline:** Genuinely viable path for a small team or an LLM-assisted technical artist to hit cinematic trailer quality in a fraction of traditional DCC time.
