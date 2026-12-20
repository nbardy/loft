# Serenity → `stdlib/` & `tools/` Fold-Back Plan (0 LOC in `crates/`)

Every mechanism below was proven in the Serenity studies (`scenes/orbital_burn/`, `scenes/serenity_studies/*`) and solves a general Loft problem rather than a Serenity-specific one. Following `AGENTS.md` and `docs/PHILOSOPHY.md` §6, **every item adds 0 LOC to `crates/`** — all rendering, lighting, sky, audio, and navigation helpers live as composable `.loft`/`.wgsl`/`.js` modules in `stdlib/`, `tools/`, or `extras/loft-web/`.

---

## Summary Fold-Back Matrix

| # | Mechanism | Proven Source (Exact Citation) | Target Home (`0 LOC in crates/`) | What It Eliminates |
|---|---|---|---|---|
| 1 | **Chiaroscuro / Rim-vs-Fill Lighting Controls** | `scenes/serenity_studies/ship_look/{world.wgsl,variants.js}`, `scenes/orbital_burn/fitted-world.wgsl:34-39,253-331` | `stdlib/lighting/chiaroscuro.loft` + `stdlib/lighting/chiaroscuro.wgsl` | Ad-hoc studio `bounceCard()` floods lifting shadow floors and double-pumping secondary bounces |
| 2 | **`listen(..., gate)` & Camera-Cut Handling** | `stdlib/audio/spatial/listen.loft:1-33`, `design_docs/audio_engine_friction.md:108,748,829-840` (`F11`, `F47`, `F54`, `F55`) | `stdlib/audio/spatial/listen.loft` + `stdlib/audio/spatial/listen.wgsl` | 10 ms Doppler glitches on camera cuts (`F54`), zero-row camera tail clamping (`F55`), and per-place isolation / gating without extra bakes (`F11`/`F47`) |
| 3 | **Physical Audio Bodies, Cavities & Event Bus** | `scenes/serenity_studies/sound/STDLIB_GAPS.md:40-105`, `scenes/serenity_studies/sound/engines/{quartz,vessel,thermoacoustic}.js` | `stdlib/audio/body/{modal.js,modal.loft,cavity.js}`, `stdlib/audio/events.js`, `stdlib/audio/modal/bar.loft` (`F56`) | ~1,100 LOC of duplicated shell/cavity/bar/replay physics per audio study (`F52`, `F56`) |
| 4 | **Band-Limited Night Sky (`night_sky`)** | `scenes/serenity_studies/research/NIGHT_SKY_AND_ORBITAL_CLOUDS.md:391-472`, `scenes/serenity_studies/stars/sky.wgsl` | `stdlib/sky/night_sky.loft` + `stdlib/sky/night_sky.wgsl` | Aliasing star fields, broken zoom flux conservation, and scene-copied `lsStars`/`lsDeep` |
| 5 | **Orbital Planet Clouds (`planet_clouds`)** | `scenes/serenity_studies/research/NIGHT_SKY_AND_ORBITAL_CLOUDS.md:473-565`, `scenes/serenity_studies/planet/limb.wgsl` | `stdlib/sky/planet_clouds.loft` + `stdlib/sky/planet_clouds.wgsl` | Flat single-octave planet spheres and hand-tuned terminator/cloud shadow forks |
| 6 | **Persistent Live-Server Clip Runner (`serve-clip`)** | `scenes/serenity_studies/tools/serve-clip.cjs`, `scenes/serenity_studies/tools/FINDINGS.md` | `tools/loft-verify/serve-clip.cjs` (shared CLI + importable helper) | 14–20 s static-table re-upload per frame when rendering multi-frame study clips |
| 7 | **Audio Bake, WGSL/Hole Linter & Film Meters (`bake.js`)** | `scenes/serenity_studies/sound/engine/bake.js:50-105`, `design_docs/audio_engine_friction.md:850-854` (`F20`, `F21`, `F43`, `F57`), `scenes/serenity_studies/sound/STDLIB_GAPS.md:69-77` | `tools/audio_qa/bake_driver.cjs`, `tools/audio_qa/film_meters.py`, `tools/audio_qa/audition_page.js` | Copy-pasted `holes()`, `loft show`→`naga` validation, `--set` last-wins dedup, BS.1770/crest/mono-fold metering (`F57`) |
| 8 | **Interactive Camera (`orbitControls` Gaps)** | `extras/loft-web/orbit.mjs:1-113`, `scenes/orbital_burn/fitted-studio.js:242,393-405` | `extras/loft-web/orbit.mjs` (+ `extras/loft-web/tests/orbit.mjs`) | Roll control, fly/dolly-through clamping, keyboard orbit/speed damping, and progressive-refinement settle callbacks |

---

## Detailed Fold-Back Specifications

### 1. `stdlib/lighting/chiaroscuro.loft` + `chiaroscuro.wgsl`

**Problem proven by `ship_look` forensics:**
- In `scenes/orbital_burn/fitted-world.wgsl:34-39`, adding a flat hemisphere offset (`mix(vec3f(.018,.03,.039), vec3f(.126,.158,.164), low*low)`) on top of `orbitRadiance()` lifts dark shadows by +68–198%.
- In `fitted-world.wgsl:307-331` + `stdlib/engines/cinema_surface.wgsl:85-94`, evaluating studio `bounceCard()` catchlights at 100% on secondary bounces (`bounce >= 1`) floods crevices and washes out practical lights (collapsing Registry sign contrast from `1.37× → 1.10×`).

**Clean stdlib API (additive, pure WGSL + `.loft` structs):**
- `struct ChiaroscuroRig { sun_scale: f, rim_scale: f, fill_scale: f, secondary_card_gain: f, zenith_floor: f, nadir_earthshine: f, nadir_exponent: f }`
- `fn envEarthshine(ray_d: vec3f, nadir_axis: vec3f, sky_radiance: vec3f, rig: ChiaroscuroRig) -> vec3f` — adds physically tapered `pow(low, nadir_exponent)` earthshine with near-zero zenith fog.
- `fn cardBounceGain(primary: bool, rig: ChiaroscuroRig) -> f32` — returns `1.0` on primary hits (sharp anisotropic specular catchlights) and `rig.secondary_card_gain` (`~0.15–0.25`) on secondary bounces so crevices rely on real physical light transport instead of art-directed studio cards.
- `fn architecturalPocket(p: vec3f, center: vec3f, half_inner: vec3f, half_outer: vec3f, floor_atten: f32) -> f32` — smooth 3D architectural shadow-pocket mask for recessed fixtures/signs without hard edges.

---

### 2. `stdlib/audio/spatial/listen.loft` + `listen.wgsl` (`listen(..., gate)` & cut handling)

**Problems logged in `design_docs/audio_engine_friction.md`:**
- **`F54` (`L829-835`):** `listen.wgsl` ignores `CameraTrack.right_flags.w` (`CAM_FLAG_CUT`) and interpolates eye position across a shot cut, creating a 10–20 ms Doppler pitch sweep whenever the microphone jumps between cuts (e.g., Registry nameplate → cockpit lever).
- **`F55` (`L836-840`):** `listen.wgsl` clamps tick lookup to `arrayLength(&CameraTrack) - 1`, interpolating into zero-filled padding rows unless the caller hand-pads all `ticks_cap` rows.
- **`F11` & `F47` (`L108, L748-754`):** `listen` clears `Heard` at `end_tick`, preventing post-`ring` inspection or soloing/gating subsets of places without re-baking.
- **Cut/hush gating (`ENGINE_NOTES.md` A13):** Scenes must duplicate hush/cut envelopes (`smoothstep(12.47, 12.66, t)`) inside every sound source pass.

**Clean stdlib fold-back (backward-compatible default arguments in `stdlib/audio/spatial/listen.loft:20`):**
```loft
pub fn unity_gate(j: u, tick: u) -> f { 1.0 }
pub schedule listen(places, place, mic, gate = unity_gate, block = 500, rate = 48000, hz = 96)
```
1. **`gate(j: u, tick: u) -> f`** (default `unity_gate`): multiplies place `j`'s carried output per tick (enables zero-rebake soloing/muting of stems, clean cut-window gating, and scene-level hush envelopes in one place).
2. **`CAM_FLAG_CUT` handling in `listen.wgsl`**: when `right_flags.w != 0.0`, reset delay-line slope / crossfade over 32 samples (matching `binaural_spatializer.wgsl`) instead of Doppler-stretching across cuts.
3. **Last-valid-row clamping**: read `AudioBusMeta` valid camera row count (or hold last nonzero `fwd_fov`) so trailing capacity rows never pull the listener to the origin.

---

### 3. Physical Audio Stdlib (`stdlib/audio/body/` + `stdlib/audio/events.js`)

Directly implements the top 3 gaps ranked in `scenes/serenity_studies/sound/STDLIB_GAPS.md:40-105` + `audio_engine_friction.md:841-849` (`F56`):
- `stdlib/audio/body/modal.js` + `stdlib/audio/modal/bar.loft` (`bar_hz`, `bar_shape` alongside existing `shell_hz`, `plate_hz`, `cavity_hz`, plus `cosh`/`sinh` helper from `exp` until math builtins expand).
- `stdlib/audio/body/cavity.js`: temperature-tracked gas cavity modes (`c = 20.05 * sqrt(T)`), Rayleigh / delayed heat-release drive, and `couple(cavity, body, kappa)`.
- `stdlib/audio/events.js`: offline CPU replay bus matching `stdlib/audio/bus.loft` row semantics (first-contact dedup, sub-tick dither, listener-frame projection).

---

### 4. `stdlib/sky/night_sky` & `stdlib/sky/planet_clouds`

Already fully specified in `scenes/serenity_studies/research/NIGHT_SKY_AND_ORBITAL_CLOUDS.md:385-565` (with proven prototypes in `scenes/serenity_studies/stars/sky.wgsl` and `scenes/serenity_studies/planet/limb.wgsl`):
- **`stdlib/sky/night_sky.loft` + `night_sky.wgsl`**: exports `Galaxy`, `MILKY_WAY`, `night_sky(rd, pixel, galaxy)`, `point_star(rd, pixel, at, magnitude, kelvin)`. Uses `pixel` angular footprint as the single switch between sharp backdrop and prefiltered sky lighting, conserving star flux across 15× zoom and eliminating flicker.
- **`stdlib/sky/planet_clouds.loft` + `planet_clouds.wgsl`**: exports `Weather`, `EARTH`, `Clouds`, `cloud_cover(n, footprint_m, weather)`, `clouds_over(ground_albedo, ground_emit, n, to_eye, footprint_m, light, light_rgb, weather)`. Keeps `stdlib/lighting/celestial.wgsl` untouched for full backward compatibility.

---

### 5. `tools/` Shared Study Infrastructure (`serve-clip.cjs` & Audio `bake.js` Tooling)

1. **`scenes/serenity_studies/tools/serve-clip.cjs` → `tools/loft-verify/serve-clip.cjs`**:
   - Generalize table upload (accept `--tables-manifest JSON` or arbitrary `--table NAME=PATH` + per-frame table generator callback instead of hardcoding `out/fitted-loft/`'s 6 tables), plus support Cinema `--repeat open_exposure..expose_mesh=N` over `loft-tools serve` so multi-variant/multi-camera studies pay the ~15 s table upload once instead of once per frame.
2. **`scenes/serenity_studies/sound/engine/bake.js` → `tools/audio_qa/bake_driver.cjs` + `film_meters.py` + `audition_page.js`**:
   - Fold back the three study-wide guards currently copy-pasted across `bake.js`, `driver.js`, and `ship_look/render.cjs` (`F20`, `F21`, `F43`, `F57`):
     1. `checkHoles(loftPath)`: verifies every `key: value` dispatch/draw argument has a matching `{{KEY}}` hole in the target WGSL.
     2. `validateExpandedWgsl(loftPath)`: runs `loft check` + `loft show` → `naga` across every expanded WGSL module before queuing a GPU slot.
     3. `dedupSetFlags(tokens)`: last-wins deduplication of `--set K=V` flags (avoiding silent first-match drop `F43`).
   - Fold `scenes/serenity_studies/sound/analyze.py` + `render.js` meters into `tools/audio_qa/film_meters.py` (BS.1770 integrated/momentary, 4× true peak, per-cue mono-fold notch, onset ACF) and `tools/audio_qa/audition_page.js`.

---

### 6. `extras/loft-web/orbit.mjs` (`orbitControls` Gaps)

Observed in `extras/loft-web/orbit.mjs:1-113` and `scenes/orbital_burn/fitted-studio.js:242,393-405`:
1. **No settle / interaction-end callback (`end()`):** `orbitControls` provides `start()` and `change(patch)` (`orbit.mjs:5`), but has **no `end()` / `settle()` callback**. Progressive Cinema viewers (`fitted-studio.js`) must hack debounce timers to know when pointer/wheel navigation stopped so they can switch from coarse `stepPx` navigation back to full-resolution progressive accumulation. Add optional `end: () => {}` fired on last pointer-up / wheel idle!
2. **No roll interaction:** `orbit()` (`orbit.mjs:21-24`) adjusts `yaw` and `pitch`, while `roll` is read by `axes(p)` (`orbit.mjs:26`) but unreachable by pointer or keyboard (`Q`/`E` or Alt-drag roll is missing, forcing hero close-ups like `Latch`/`Seam`/`Flight` to lose roll control).
3. **Near-plane ratchet bug on dolly-out:** `translate()` (`orbit.mjs:31`) executes `patch.near = Math.min(p.near, patch.range * .04)`, which shrinks `near` monotonically on zoom-in but **never restores `near`** when zooming back out, degrading depth-buffer precision at wide orbital distances. Track `baseNear` or clamp `near` proportionally to `range` (`clamp(range * nearRatio, minNear, maxNear)`).
4. **No pitch-lock / horizon-up mode & no dolly-through (`fly`) step:** Fine close-ups inside cabins (`Deck`, `Console`, `Wash`) hit `minDistance` when orbiting around a shallow surface because `aim` never advances along `fwd` unless the user double-clicks `focus(u, v)`. Adding optional `W`/`S` (or Shift+wheel) dolly-along-forward moves `aim` and `eye` together cleanly into interior spaces.
