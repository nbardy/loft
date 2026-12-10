# Production Spec: Obsidian Monolith Golem — Gorilla Walk, Roar, Lava Seams & Combat Stance

**Spec ID:** `obsidian_golem_roar`
**Hero Asset:** 66-stone Obsidian Monolith Golem (`scenes/monolith_golem/main.loft`, 65 `Basalt` blocks + sculpted `VolField` head + `Ember` eyes + `Dais`)
**Architecture Rule:** **0 LOC in `crates/`** — all motion, material fissures, lava seepage, lighting, and raytracing live in `stdlib/` and `scenes/`.

---

## 1. Creative Brief & Shot Arc (`~8.0 s` @ `24 fps` = `192` frames)

| Beat | Time | Action & Camera | Material / FX / Audio Cue |
| --- | --- | --- | --- |
| **1. Knuckle-Walk Approach** | `0.0–2.4 s` | Golem approaches on heavy gorilla knuckle-walking gait (broad shoulder roll, planted fists bearing weight, rear haunch stride, stone-on-stone mass). Camera low 3/4 tracking. | Tumbled / Basalt–Obsidian 66-rock histories (`F₀ = 0.04`). Heavy stone footfall thuds. |
| **2. Turn to Camera** | `2.4–3.6 s` | Plants left fist, pivots torso/shoulders aggressively toward camera, locks gaze directly into lens. Camera pushes toward heroic low-angle chest-up framing. | Eye embers intensify (`1.9× → 3.5×`), shifting from warm amber to molten magma core. |
| **3. Roar + Lava Eye Seepage** | `3.6–5.4 s` | Jaw drops (`jaw_drop` + head pitch back), shoulders flare, thunderous gorilla roar echoing through volcanic obsidian rock. | **Molten lava erupts from both eye sockets and propagates causally outward along Continuum Obsidian's face `d_seam_m` fracture seams**, casting real orange-red multi-bounce glow across glossy black obsidian cheeks! |
| **4. Chest Beat** | `5.4–6.6 s` | Heavy alternating two-fisted strikes onto the obsidian sternum plates (2–3 impacts with torso recoil and subtle stone dust/spark bounce). | Deep resonant basalt-chest impact thuds layered into the obsidian chamber reverb. |
| **5. "What, Fight Me" Stance** | `6.6–8.0 s` | Sweeps both arms out/up wide in a defiant *"what — fight me"* open challenge stance, chin tucked slightly forward, staring dead into camera while lava-veined face pulses. | Peak molten eye/seam glow pulsing slowly as the obsidian-chamber roar echo decays. |

---

## 2. Two-Engine Strategy (Fast Motion Iteration vs. Full AAA Bake)

Never iterate animation curves at 3 s/frame in a 32-SPP path tracer! Split rendering cleanly into two Loft schedules sharing the exact same rig & transforms:

1. **Fast Motion Preview Engine (Studies 02 & 03):**
   - Uses Loft's fast 1-bounce `studio_lookdev` / clay + `Vis64` shadow schedule (`~20–60 fps` on Apple M4 Metal at `512×512`–`720p`).
   - Used to iterate gorilla weight-shift, knuckle contact, foot sliding, turn timing, jaw-drop/roar silhouette, chest-beat impacts, and "come at me" pose via rapid filmstrips and `.mp4` playblasts.
2. **Full AAA Multi-Bounce HDR Bake Engine (Studies 01, 04, 06):**
   - Uses `scenes/monolith_golem/transport.wgsl` (16–32 SPP multi-bounce HDR softbox raytracer, accumulated bounce ray cones, `F₀ = 0.04`, 66 per-rock Continuum Obsidian histories, real emissive lava inter-reflection across glossy black volcanic glass).
   - Used for isolated look-dev sign-off on fissures & lava seams, and for the final 24 fps `.mp4` bake with synchronized physical `.wav` audio.

---

## 3. Isolated Sub-Task Studies (Review Each Before Advancing!)

Each study runs in its own isolated Cambium worktree via `tools/spec_rollout.py`, commits frequently with `Motivation:` bodies, writes pre-attempt exploration reasoning to `NOTES.md`, and preserves complete JSONL chat transcripts for future rollout training.

### Wave 1 — Independent Isolated Component Studies (Run in Parallel)

1. **`study_01_basalt_obsidian_fissures`** *(Material Craft — Multi-Bounce HDR)*
   - **Base files:** `stdlib/materials/continuum_obsidian.{loft,wgsl}`, `scenes/monolith_golem/{main.loft,transport.wgsl}`, `scenes/continuum_obsidian_sheet/`.
   - **Goal:** Bring the beveled cube's gritty porous basalt + cool pinched glassy swirl fissures onto the full-scale 66-rock Monolith Golem! Add **multi-scale basalt crust pitting** (`15–45 mm` medium volcanic relief readable at Golem distance, not just `1–3 mm` cube pores) AND **3 distinct boundary fissure types** (hairline quenched glass vein, stepped hackly fracture rind, brecciated angular selvage collar).
   - **Review Gate:** Matched Monolith Hero + `2.5×` Face Close-Up + Beveled Block sheet (`0` non-finite HDR pixels, `0 LOC` in `crates/`).

2. **`study_02_gorilla_knuckle_gait`** *(Locomotion — Fast Motion Preview Engine)*
   - **Base files:** `scenes/monolith_golem/main.loft`, `stdlib/motion/{body,gait,legs,dcm,lie}.loft`.
   - **Goal:** Parameterize the 65 `Basalt` body blocks + `VolField` head into a clean articulated gorilla hierarchy (pelvis, spine/ribcage, head/jaw, left/right shoulder-arm-forearm-knuckle-hand, left/right hip-knee-foot) and drive a heavy, grounded **gorilla knuckle-walking cycle** using `stdlib/motion/` (planted knuckle contact, alternating diagonal cadence, shoulder roll, zero foot/knuckle floor clipping).
   - **Review Gate:** 8-frame gait contact strip + `24 fps` fast preview `.mp4` (3/4 + side orthographic check for zero floor penetration or floating).

3. **`study_03_turn_roar_chestbeat_stance`** *(Acting & Performance — Fast Motion Preview Engine)*
   - **Base files:** `scenes/monolith_golem/main.loft`, `stdlib/motion/{act,body,lie,springs}.loft`.
   - **Goal:** Build the articulated acting timeline (`t = 0..8 s`, clean keyframe/spline state machine) for the full performance: **pivot turn toward camera → jaw-drop & roar recoil (`jaw_drop` + head tilt + shoulder flare) → alternating two-fisted chest beats (with sternum impact recoil) → wide arms-raised "what, fight me" combat stance**.
   - **Review Gate:** Annotated 12-frame performance storyboard sheet + `24 fps` fast preview `.mp4` showing unmistakable silhouette clarity at every beat.

4. **`study_04_lava_eye_seam_growth`** *(Emissive Material FX — Multi-Bounce HDR)*
   - **Base files:** `stdlib/materials/continuum_obsidian.wgsl`, `scenes/monolith_golem/{main.loft,transport.wgsl}`.
   - **Goal:** Replace static amber eyes with **roiling molten lava sockets** (`param lava_progress: f in 0.0..1.0`) and animate glowing molten magma **growing causally outward from both eyes along Continuum Obsidian's actual face fracture seams (`d_seam_m`)**! Physically plausible blackbody gradient (white-yellow core → fiery orange → cooling dark-red crust rim), casting **real multi-bounce orange-red reflections** across the glossy black obsidian brow, nose bridge, and cheeks.
   - **Review Gate:** 5-step progression plate (`lava_progress = 0.0, 0.25, 0.5, 0.75, 1.0`) on `2.5×` Monolith Face Close-Up in multi-bounce HDR (`0` non-finite HDR pixels).

5. **`study_05_physical_gorilla_obsidian_audio`** *(Physical Acoustic Synthesis — Python/NumPy/SciPy)*
   - **Base files:** Pure Python physics script (`tools/audio/obsidian_roar_synth.py`).
   - **Goal:** Synthesize a physically modeled `8.0 s` (`48 kHz` stereo `.wav`) soundtrack aligned to the exact beat timestamps in §1:
     - **Heavy stone knuckle footfalls** (`0.0–2.4 s`),
     - **Physical gorilla roar** (`3.6–5.4 s`): nonlinear primate vocal-fold oscillator (fundamental `75–140 Hz` + subharmonic period-doubling roughness + turbulent glottal aspiration) filtered through time-varying gorilla vocal-tract & deep chest formants,
     - **Obsidian-rock acoustic cavity simulation**: convolve the dry roar + resonant hollow **chest-beat impacts** (`5.4–6.6 s`) with a physically computed volcanic obsidian chamber impulse response (high-stiffness glassy reflection profile from obsidian elastic wave speed `~5,800 m/s`, crisp specular early rock reflections + dark resonant cavern modal decay).
   - **Review Gate:** Deterministic `roar_master.wav` + `roar_dry.wav` + `obsidian_ir.wav` + spectrogram/waveform verification plot + peak/LUFS loudness check (no clipping!).

### Wave 2 — Integration & Final AAA Bake (Only After Wave 1 Studies Pass Review!)

6. **`study_06_aaa_multibounce_assembly`** *(Final Multi-Bounce HDR Render + Audio Mux)*
   - Merges approved studies `01..05`, couples `lava_progress(t)` directly to the acoustic roar envelope, renders the `24 fps` multi-bounce HDR sequence via `agent-build --gpu`, muxes `roar_master.wav` via `ffmpeg`, and outputs the final hero `.mp4` + keyframe contact sheet + full verification metrics!
