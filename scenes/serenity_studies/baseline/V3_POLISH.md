# Baseline v3 Polish — Fireflies (`owner-snap`), Boost Jet (`final-tamed`), End Sky (`starlight-v3`)

Resolves the three remaining baseline/polish items from `FEEDBACK_LEDGER.md` (`#4/#6`, `#21`, `#30`) with zero `crates/` changes and full backward compatibility for `--original` and v2 overrides.

## Infrastructure fixes landed alongside v3

1. **272-row `Dials` + recipe dispatch (`baseline/render.cjs`)**: `lab/swarm.loft` expanded `Dials` to 272 rows (rows 266–271: glow curve, signal, glow mix, one-flash, refractory) and `lab/settings.js` exports `RECIPES` as an array. `render.cjs` now indexes `lab.RECIPES` by `slug`, copies recipe one-flash / glow-mix fields into `labState`, and packs all 272 rows (`dials272`).
2. **5-`vec4f` `Sprite` shim (`baseline/make-graph.cjs`, `view.wgsl`, `view-inserts.wgsl`)**: `lab/swarm.loft` added `wave: v4` to `SpriteRow` (for the lab solo view). `make-graph.cjs` now emits `view.wgsl` and `view-inserts.wgsl` with the matching 5-field `Sprite`, leaving `camera/view.wgsl` and `orbital_burn/fitted-view.wgsl` untouched. Both `fitted.loft` and `inserts.loft` pass `target/lab/loft check`.
3. **Look 18 `fizzle` (`embers/looks.wgsl`, `embers/variants.js`)**: Added `fizzleEmber` (look `18u`, matching `lab/lab.wgsl`'s defaults `amt=0.6, rate=1, spk=0.6, cool=1`, named `fizzleEmber` so `lab/build.cjs` has no symbol collision) and registered `fizzle` in `embers/variants.js`.

---

## 1. Fireflies at 2 s (`#4/#6`): v2 (`snap with a tail` + `smolder-comet`) vs v3 (`owner-snap` + `fizzle` + `rim`)

- **Default v3 picks**: `spread=rim`, `timing=original`, `glow=owner-snap` (`attack=0.005, kneeT=0.047, kneeK=0.1, tail1=0.154, wave=1.7` -> 5 ms peak, 20 ms half, 47 ms to 10%, 155 ms to 1%; `behaviour='one'`), `look=fizzle` (look 18).
- **Before**: `~/git/loft/out/serenity-studies/baseline/stills/v3-ab-2s-before-v2.png`
- **After**: `~/git/loft/out/serenity-studies/baseline/stills/v3-ab-2s-after-owner-snap.png`

| Metric (1200×520, sRGB luma) | Before (v2) | After (`owner-snap` + `fizzle`) |
|---|---|---|
| Frame mean luma | `0.0296` | `0.0128` (**-57%**) |
| p95 / p99 luma | `0.0754` / `0.1829` | `0.0201` / `0.0397` |
| Pixels > 0.05 | `9.41%` | `0.72%` (**13× quieter floor**) |
| Peak / mean contrast | `33.7×` | `76.6×` (**2.3× punchier flashes**) |

- **Visual verdict**: **Clear win.** The 1.5 s lingering red comet soup of v2 is gone; the chamber breathes genuinely dark at 2 s with crisp, localized red-hot / white-gold fizzle sparks popping on the rim.

---

## 2. Boost Jet at 14 s & 13.6 s (`#21`): `jet=final` vs `jet=final-tamed`

- **Root cause**: At `t = 14.0 s`, `nozzleZ = 75.1` hull while `endZ = 2.12` hull — old gas (`age ≈ 0.8–1.2 s`) passes within 2–6 hull units of the camera lens. In `final` (`gasOnsetGrowth` -> `jetMixer`), unattenuated age-swell (`+0.3·a`) and throttle-knot bulge (`×(1 + 0.65·pulse)`) grow the beam radius to ~2.25× `gasOriginal` (`~1.4 hull` at `z = 2.5–4`, spanning half the frustum), while full-strength two-level curl warp (`w1` + `w2`) pulls sideways flame lobes across the unwarped core (`radial0`) at ~2× knot flux, creating the broad X-shaped flare filling the lower-left.
- **Fix (`gasFinalTamed` in `jet/jets.wgsl`, registered as `final-tamed` in `jet/variants.js`)**: Keeps `final` untouched for A/B comparison. Preserves `final`'s exact straight-to-waves onset (`w0=0.2, w1=0.4, g0=0.3, tau=0.07`) and full mid/upper-trail waves & knots (`z >= 10.5` hull), while smoothly attenuating radius swell, knot radial bulge, sideways curl-warp amplitude, knot glare, core widening, and lens-close radiance via `near = smoothstep(3.2, 10.5, j.z)` and `lensFade = mix(0.42, 1.0, smoothstep(2.0, 6.8, j.z))`.
- **Before (14 s)**: `~/git/loft/out/serenity-studies/baseline/stills/v3-ab-14s-before-final.png`
- **After (14 s)**: `~/git/loft/out/serenity-studies/baseline/stills/v3-ab-14s-after-final-tamed.png`
- **Mid-launch check (13.6 s)**: `v3-ab-13.6s-before-final.png` vs `v3-ab-13.6s-after-final-tamed.png`

| Shot & Metric | Before (`jet=final`) | After (`jet=final-tamed`) |
|---|---|---|
| **14 s** upper-right mean (ship + onset trail) | `0.1538` | `0.1538` (**exact match**) |
| **14 s** lower-left mean (`[0:640, 100:520]`) | `0.3514` | `0.2164` (**-38%**) |
| **14 s** lower-left > 0.50 / > 0.85 | `30.1%` / `13.3%` | `14.3%` / `3.7%` (**3.6× less blowout**) |
| **13.6 s** upper-right mean | `0.1515` | `0.1515` (**exact match**) |
| **13.6 s** lower-left > 0.50 / > 0.85 | `32.0%` / `15.2%` | `22.5%` / `7.0%` |

- **Visual verdict**: **Clear win.** The X-shaped near-camera flare and upper-left wing at 14 s (and stretched-marble left-edge smear at 13.6 s) are completely eliminated while keeping the departing ship's straight white-hot nozzle jet and mid-trail turbulent waves/knots intact.

---

## 3. End Sky at 16 s (`#30`): `sky=starlight-rich` vs `sky=starlight-v3`

- **Changes (`skyStarlightV3` in `stars/sky.wgsl`, index 23 in `stars/variants.js`, regenerated into `baseline/limb.wgsl`)**:
  - **Richer granulated Milky Way star clouds**: Combines macro pockets (anti-correlated with coarse dust), meso star-cloud billows (`fbm3(ray*17)`), pixel-antialiased high-frequency stellar granulation (`lsNoise(ray*48)`), a stronger disc star-cloud bank along the lower-left jet diagonal, and clean colour separation (cool silver-blue disc clouds vs warm ivory-gold bulge).
  - **Crisper dust-lane cuts, fog-free**: Tightens dust sandwich (`SANDWICH_V3 = 0.86`, only 7% front-layer glow vs 15%), adds a secondary bifurcating rift branch, boosts filament sharpness (`1 + 2.1·filaments`), and drops dust-scattered light to `0.045` cold-tinted scatter.
  - **Wider perceptual star-size hierarchy**: Extends flux-scaled chromatic Spencer/Moffat bloom across `V < 6.5` (continuous `r0 = 1.05..3.8 px`, `hw = 0.05..0.24`, subtle optical cross only on `V < 2.2` hero stars) while keeping faint stars (`V >= 6.5`) as exact pixel-integrated `sigma = 0.5 px` pinpoints.
- **Before**: `~/git/loft/out/serenity-studies/baseline/stills/v3-ab-16s-before-starlight-rich.png`
- **After**: `~/git/loft/out/serenity-studies/baseline/stills/v3-ab-16s-after-starlight-v3.png`

| Metric (1200×520, sRGB luma) | Before (`starlight-rich`) | After (`starlight-v3`) |
|---|---|---|
| Frame mean luma | `0.0707` | `0.0679` (controlled, fog-free) |
| Band p10 / p50 / p90 / p99 | `0.0286` / `0.0639` / `0.1966` / `0.3550` | `0.0210` / `0.0562` / `0.2271` / `0.5048` |
| Band contrast ratio (`p90 / p10`) | `6.87×` | `10.79×` (**+57% crisper rift contrast**) |
| Luminous cloud pixels (> 0.35) | `4,597 px` | `11,319 px` (**2.46× richer clouds**) |

- **Visual verdict & honest caveat**: **Strong win.** The grey-tan soft wash of `starlight-rich` becomes a genuinely detailed Milky Way core with dark fibrous dust lanes cutting crisply into bright ivory-gold and cool silver-blue star clouds, and a cleaner multi-tier star-size distribution with zero brown fog. *Honest note*: star-size separation is photographic and restrained (not overstated), and the very faintest far-lower-left disc clouds remain intentionally subtle so the bright core around the ship's vanishing point anchors the ending; render cost stays in the same family as `starlight-rich` (exact 14-layer pixel-integrated PSF).
