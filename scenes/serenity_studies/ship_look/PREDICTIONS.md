# Ship Look (Metal & Neck AAA Lighting): Forensics & Predictions

Written strictly **before** rendering any variant of this study. Every number below comes from direct inspection of `scenes/orbital_burn/`, `stdlib/engines/cinema_surface.wgsl`, git commits `843561df`, `58c400cc`, `d81474f0`, `dfe9be3e`, existing reference renders in `design_docs/screen_studies/serenity-closeups/` and `out/serenity-cinema/proofs/Registry.webp`, and analytic radiance + ACES/sRGB forward modeling.

---

## 1. Exact Root-Cause Forensics

### 1.1 Measured Regressions in Existing Proofs

Measured with Rec. 709 luma (`0.2126 R + 0.7152 G + 0.0722 B`) on 8-bit display RGB of the shipped comparison renders (`design_docs/screen_studies/serenity-closeups/` and `out/serenity-cinema/proofs/Registry.webp`):

| Render | Region | p10 | p50 | p90 | p90 / p10 | Notes |
|---|---|---:|---:|---:|---:|---|
| `before-neck.webp` (earlier Live) | Full frame (2400×1040) | 8.14 | 36.67 | 95.33 | **11.72×** | Hull>2: p10=9.37, p90=95.91 (**10.24×**) |
| `neck.webp` (current Cinema 128 spp) | Full frame (2400×1040) | **13.66** | 43.37 | 118.20 | **8.65×** | **p10 lifted +68%** vs `before-neck.webp` |
| `no-return-neck.webp` (Cinema direct-only) | Full frame (2400×1040) | **4.58** | 37.66 | 111.47 | **24.32×** | Identical direct lights & 128 spp; bounces OFF |
| `before-neck.webp` | Hatches crop `(1098,306,500,270)` | 11.09 | 54.68 | 104.01 | **9.38×** | Reported as 11/55/104 in `fitted-lighting.md:49` |
| `neck.webp` | Hatches crop `(1098,306,500,270)` | **19.78** | 67.16 | 153.72 | **7.77×** | **p10 lifted +78%** (20/67/153 in `fitted-lighting.md:49`) |
| `no-return-neck.webp` | Hatches crop `(1098,306,500,270)` | **12.91** | 60.11 | 150.43 | **11.65×** | Turning returns ON lifts dark tenth from 12.9 → 19.8 |
| `before-cover.webp` → `cover.webp` | Full frame | 6.37 → **8.37** | 39.5 → 40.4 | 132.6 → 104.2 | **20.82× → 12.46×** | Same dark-tenth lift + peak compression |
| `proofs/Registry.webp` (Cinema 128 spp) | Plate vs ring (`inserts/page.cjs:14-44`) | — | — | — | **1.15× display** (1.84× lin) | Owner audit measured **1.10×** (down from **1.37×**); Live same-camera gave **2.2× display** (6.1× lin) |

**The decisive proof in one line:** Compare `no-return-neck.webp` against `neck.webp` (exact same mesh, finish, camera, 128 spp, and primary direct lights): enabling secondary returns lifts `p90` by only **+6.0%** (`111.5 → 118.2`) while **nearly tripling `p10`** (`4.58 → 13.66`, **+198%**; hatches `12.91 → 19.78`, **+53%**), collapsing `p90/p10` from `24.32×` to `8.65×` (and `10.1 → 6.9` on owner shadow-depth framing).

---

### 1.2 Exact Root-Cause Table (`file:line` citations & commit forensics)

| # | Regression | Exact File & Line | Commit | Mechanism & Quantitative Impact |
|---|---|---|---|---|
| **RC-1** | Neck shadow depth collapse (`10.1 → 6.9` / `p10` +68–198%) | `scenes/orbital_burn/fitted-world.wgsl:34-39` (`environment(ray, primary=false)`) | `843561df` | On every secondary bounce ray (`bounce >= 1`) that misses the hull, `environment()` adds an unphysical constant hemisphere floor **`mix(vec3f(.018,.03,.039), vec3f(.126,.158,.164), low*low)`** *on top of* `orbitRadiance(ray.d, .055, ...)` (which already includes space `(.006,.012,.014)`, sunlit planet terrain, haze, halo, and bright limb!). Even at zenith (`low=0`), it adds 3× deep-space fog; on side-facing flanks (`low ≈ 0.38..1.0`), it adds **+0.20–0.45 linear irradiance** to every shadowed pixel. |
| **RC-2** | Neck shadow depth collapse + lost orbital terminator | `scenes/orbital_burn/fitted-world.wgsl:307-331` (`cineDirect()` 14× `bounceCard()`) + `stdlib/engines/cinema_surface.wgsl:85-94` (`cineTrace()`) | `58c400cc` (cards 1–3, 7) & `d81474f0` (cards 4–6) | `58c400cc` replaced the 2 one-sided directional strips (`p.x`-sided only) with **4 pairs (`s = ±1`, both sides) = 8 close-range studio softboxes** (`1.5–2.9` hull units away). `d81474f0` then added **3 more pairs = 6 more broadside cards** (`card4` forward broadside `L319-321`, `card5` midship broadside `L322-324`, `card6` upper aft `L325-327`). On the Neck shadow flank (`sun=49°`, `dot(sunDir, n) = 0`), the 14 studio cards pour **`E_Y = 0.786` linear irradiance** directly into sun shadow (`0.442` from `58c400cc` + `0.343` from `d81474f0`, **+78% more shadow fill**). Worse, `cinema_surface.wgsl:85-94` calls `cineDirect()` at **every bounce vertex (`bounce = 0..4`)**, so all 14 close-range studio cards illuminate opposing walls inside recesses and bounce artificial studio fill into crevices and under hatch bridges (`p10`: `4.58 → 13.66`). Unlike Live (`surface.wgsl:367-420`), where strips are multiplied by `ambientAccess = a.occlusion * ao * (.28 + .72 * clear)`, Cinema passes `access = 1.` (`fitted-world.wgsl:164`) and tests only a single ray to the nearby unoccluded softbox. |
| **RC-3** | Sign contrast collapse (`1.37× → 1.10×`, surroundings lifted ~15%) | `scenes/orbital_burn/fitted-world.wgsl:319-324` (`card4`, `card5`), `fitted-world.wgsl:284-289` (sign bar), `fitted-world.wgsl:37-39` (`environment`) | `d81474f0` | On `Registry` (`sun=92°`, `n_plate = [-0.995, 0, 0.097]`), **`dot(sunDir, n_plate) = -0.720 < 0`** — the entire port cheek is in sun shadow and relies on the hooded sign bar for local contrast. In `d81474f0`, adding broadside `card4` (`E_Y = 0.159`) and `card5` (`E_Y = 0.141`) **more than doubled** studio-card irradiance on the surrounding fairing wall from **`0.252 → 0.554` (+120% linear!)** — lifting surrounding display luma by ~15–20% in ACES/sRGB. Meanwhile, the hooded sign bar (`fitted-world.wgsl:286-288`, `size=(.027,.0056)`, `source=(34,21,10)`) sits only `0.018` out from the vertical plate (`nl = 0.248` grazing angle!), delivering only `E_Y = 0.648` at plate center and `~0.35` face-averaged over the dark blackened steel inset (`code=153`, lower albedo than the surrounding fairing). Combined with `E_env ≈ 0.30` from `RC-1`, the analytic forward model predicts **`1.11×` display contrast** — matching the measured `1.10–1.15×` on `proofs/Registry.webp`! |

### 1.3 Analytic Irradiance Audit (Exact `fitted-world.wgsl` Geometry)

Computed directly from the coordinates, normals, half-extents, and radiances in `scenes/orbital_burn/fitted-world.wgsl:253-331` and `framing.js`:

**Neck shadow flank** `p = (-0.24, 0.36, 1.10)`, `n = normalize(-0.85, 0.50, -0.15)`, `sun = 49°` (`dot(sun, n) = 0.0`):
- Direct sun: **`0.000`**
- `card5` broadside midship (`d81474f0`, `L322-324`, `d=1.92, nl=0.99`): **`0.2051`**
- `card1` overhead forward (`58c400cc`, `L310-311`, `d=2.71, nl=0.77`): **`0.1942`**
- `card3` amber neck (`58c400cc`, `L315-316`, `d=1.53, nl=0.90`): **`0.1621`**
- `card4` broadside forward (`d81474f0`, `L319-321`, `d=2.37, nl=0.61`): **`0.1276`**
- `card2` overhead aft (`58c400cc`, `L312-314`, `d=2.93, nl=0.83`): **`0.0778`**
- **Total 14-card shadow-side flood:** **`E_Y = 0.786`** (25% of peak sunlit dorsal irradiance `3.163`, *before* adding `environment()` secondary sky fill!).

**Registry surrounding wall** `p = (-0.315, 0.25, 1.18)`, `n = normalize(-1, 0, 0.097)`, `sun = 92°` (`dot(sun, n) = -0.720`):
- Direct sun: **`0.000`**
- Pre-`d81474f0` cards (`card1+2+3`): **`0.2517`**
- `d81474f0` broadside cards (`card4 = 0.1591`, `card5 = 0.1414`): **`+0.3005`** → total **`0.5535`** (+120% linear!)
- Sign bar on nameplate center (`L286-288`): `0.648` peak (`~0.35` face-averaged) vs `0.554 + ~0.30 env` ambient floor → nameplate barely rises above the flooded wall (`1.11×` predicted vs `1.10–1.15×` measured).

---

## 2. Study Design & Variants (`Lens[13..15]`)

All 4 variants run through a single validated Cinema graph (`cinema.loft` → `world.wgsl`, `finish.wgsl`, `exposure.wgsl`), parameterized by `Lens[13..15]` (`variants.js`). Setting `Lens[13..15]` to `baseline` reproduces stock `scenes/orbital_burn/fitted-world.wgsl` and `fitted-finish.wgsl` algebraically with zero divergence.

| Variant | `Lens[13]` (`sun, rim, broad, secCard`) | `Lens[14]` (`envZen, envNad, signBoost, pocket`) | `Lens[15]` (`clutter, brush, roughBias, pocketW`) | Hypothesis Tested |
|---|---|---|---|---|
| `baseline` | `[1.00, 1.00, 1.00, 1.00]` | `[1.00, 1.00, 1.00, 1.00]` | `[1.00, 1.00, 0.000, 0.00]` | Stock Cinema control; should reproduce `Neck` `p90/p10 ≈ 8.5–8.7×`, `Registry` `~1.12–1.15×`. |
| `sign-pocket` | `[1.00, 0.80, 0.22, 0.55]` | `[0.45, 0.65, 1.85, 0.38]` | `[1.00, 1.00, 0.000, 0.30]` | Surgical fix for RC-3: cuts `d81474f0` broadside cards 4/5, restores the recessed architectural cheek pocket (`|z-1.049|<0.30, y<0.28`), and widens/boosts the hooded sign bar (`1.85×`). |
| `aaa-chiaroscuro` | `[1.12, 0.40, 0.16, 0.18]` | `[0.12, 0.34, 1.75, 0.65]` | `[1.00, 1.00, 0.000, 0.26]` | Full AAA orbital chiaroscuro on weathered metal: strips zenith sky fog (`0.12×`), tightens earthshine (`low³ × 0.34`), narrows studio cards into grazing anisotropic rim strips (`rimWidth = 0.79`), gates artificial studio cards to `0.18×` on secondary bounces while keeping 100% physical sun/limb/service/drive bounce, and adds +12% solar key (`r=0.036`). |
| `simple-new-light` | `[1.12, 0.40, 0.16, 0.18]` | `[0.12, 0.34, 1.75, 0.65]` | `[0.35, 0.85, -0.025, 0.26]` | Orthogonal finish-clutter ablation: identical `aaa-chiaroscuro` lighting + 65% quieter high-frequency `wearCoat`/`scourAlloy`/`scoreAlloy` static on formed neck plates while retaining rolled sheet bevels, fasteners, and brushed grain anisotropy (`brushAlloyAt` 0.85×, `-0.025` roughness). |

> **Honest Scope Note on `simple-new-light` Geometry vs Finish:**
> Pre-`58c400cc` (`843561df`) had 409,935 hull vertices (without the pressed neck hatches, riveted yoke, and fin skins added in `58c400cc` → 467,374 vertices). Swapping back to the 409,935-vertex mesh requires baking a separate parallel asset bundle (`Vertices`/`Corners`/`Lamps`/`Tree` + `HULL_VERTICES` constant in `fitted-mesh.wgsl`). Because `ship_look` runs cleanly on the shared `out/fitted-loft/` 467,374-vertex asset tables with zero mesh rebuild, `simple-new-light` isolates **surface micro-clutter vs lighting** on the current hull geometry. If visual inspection after rendering still suggests silhouette busyness from the pressed hatches themselves, a follow-up lane can bake an isolated `843561df` table bundle (`out/ship-look-409k/`) and run the exact same `world.wgsl` chiaroscuro rig against it.

---

## 3. Quantitative Predictions & Acceptance Gates

Pre-registered before the first GPU render (`1200×520`, 24 spp, `t = 10.25 s`, cameras `Neck`, `Registry`, `Flight`):

| Metric | Gate | `baseline` (pred) | `sign-pocket` (pred) | `aaa-chiaroscuro` (pred) | `simple-new-light` (pred) |
|---|---|---|---|---|---|
| **Neck shadow depth (`p90 / p10`, full)** | **≥ 9.0×** | 8.4 – 8.9× (FAIL) | 9.5 – 11.2× (PASS) | **11.5 – 15.0× (PASS)** | **12.0 – 16.0× (PASS)** |
| **Neck dark tenth (`p10`, display RGB8)** | ≤ 10.5 | 13.2 – 14.2 | 10.0 – 11.8 | **7.5 – 9.5** | **7.0 – 9.2** |
| **Neck hatches crop (`p90 / p10`)** | ≥ 8.5× | 7.6 – 8.0× (FAIL) | 8.5 – 9.6× (PASS) | **9.8 – 12.2× (PASS)** | **10.2 – 12.8× (PASS)** |
| **Sign contrast (`Registry` display plate/ring)** | **≥ 1.35×** | 1.10 – 1.18× (FAIL) | **2.2 – 3.2× (PASS)** | **2.6 – 3.8× (PASS)** | **2.6 – 3.8× (PASS)** |
| **Sign linear contrast (`Registry` linear)** | ≥ 2.5× | 1.7 – 1.9× | **3.5 – 6.0×** | **4.5 – 7.5×** | **4.5 – 7.5×** |
| **Flight balance (`p50` / `p90`)** | `p50 ≥ 30`, `p90 ≥ 95` | ~47 / 114 | ~43 / 112 | **~36–41 / 112–122** | **~36–41 / 115–125** |

### Expected Risks / Failure Modes to Watch On First Render

1. **Over-darkening `Flight` shadowed underside:** If `aaa-chiaroscuro`'s `env_nadir_scale = 0.34` makes the unlit belly of the moving ship in `Flight` drop below `p50 = 32`, bump `Lens[14].y` from `0.34 → 0.45` (keeping `env_zenith_scale = 0.12` low so dorsal crevices stay deep).
2. **Sign halo / harsh pocket seam:** `pocket_width = 0.26–0.30` uses smoothstep feathering (`0.15..pocketWidth` in `z`, `0.17..0.28` in `y`). Verify on `Neck` and `Flight` that no visible dimming band appears on the fairing shoulder above the nameplate.
3. **24 spp denoiser smearing on fine neck rivets:** `atrous_filter` runs on `DiffuseB`/`GlossyB` while direct highlights stay sharp in `CinemaKey`. Because `aaa-chiaroscuro` keeps studio rim cards primary-weighted (`1.0` primary, `0.18` secondary), specular catchlights stay in `CinemaKey` and should actually look **sharper and less noisy** at 24 spp than `baseline`!

---

## 4. Score (Fill After GPU Run)

*Pending GPU queue release. Run `node scenes/serenity_studies/ship_look/render.cjs render && node scenes/serenity_studies/ship_look/render.cjs page` and record `metrics.json` results here.*
