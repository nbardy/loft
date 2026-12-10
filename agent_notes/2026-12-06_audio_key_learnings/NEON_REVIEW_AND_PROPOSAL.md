# Gemini 4 Neon — Independent Chief-Architect & Perceptual-Audio Review and Proposal

**Date:** 2026-12-06  
**Reviewer:** Gemini 4 Neon (Independent Chief Architect & Perceptual-Audio Auditor)  
**Target Branch:** `audio/meta-engine-v1` (`ee0920f3`)  
**Scope Audited Directly:**
- All 6 rendered 3D FDTD WAVs in `/Users/nicholasbardy/git/loft/out/audio_3d_loft/` (listened directly + FFT/transient/stereo analyzed)
- All 4 real references in `/Users/nicholasbardy/git/loft/out/references/` + Gold v3 baselines (`volcano_blast.wav`, `human_singing.wav`)
- Spectrogram panel (`loft_3d_fdtd_spectrograms.png`), 3D wave slices (`gorilla_titan_3d_slice.png`, `human_singing_3d_slice.png`, `volcano_caldera_3d_slice.png`), and `math_critic_report.json`
- `KEY_LEARNINGS_AUDIO.md`, `crates/loft-passes/src/authored_compute.rs`, `crates/loft-check/src/defaults.rs`, `stdlib/audio/` (`.loft` & `.wgsl`), `tools/loft-verify/examples/audio_loft_3d.rs`, `tools/loft-audio/` (`lib.rs`, `tier2.rs`, `voices/volcano.rs`, `voices/singing.rs`), and `tools/audio_qa/math_critic.py`

---

## Executive Verdict

The core Loft compiler change (`+46` net LOC across `authored_compute.rs` and `defaults.rs`) is **clean, general-purpose, and obeys all architectural red lines** (zero audio hardcoding in `crates/`). Moving from coarse 12.8 mm FDTD + `sin(phase)` oscillators to 6.4 mm / 96 kHz 3D FDTD + self-oscillating 2-mass/false-fold aerodynamics (`L1`–`L2`) genuinely produced our first non-electronic, organic-textured animal vocalizations (`gorilla_titan_3d.wav` and parts of `gorilla_screech_3d.wav` already sound convincingly alive).

**However, the current 3D audio pipeline is NOT yet movie-grade, is NOT yet single-source-of-truth, and has major acoustic, mathematical, and architectural illusions hiding behind green or near-green metrics:**

1. **Perceptual reality check:** Only **1.5 of 6 renders** are close to cinematic (`gorilla_titan` is ~75% there; `gorilla_screech` has good organic grit but wrong pitch/register). The other 4 have immediate, unmistakable perceptual failures:
   - `human_singing_3d.wav` scored **`100.0 / 100 PASS`** while singing **zero vowel changes** (a static muffled boxy `"uhhhh"` with robotic sine vibrato — clearly worse than 1D Gold v3 `human_singing.wav`!).
   - `gorilla_hoot_3d.wav` opens (`0.15–1.65s`) with **three blatantly synthetic reed-organ / kazoo horn blasts** before snapping into a noisy roar.
   - `gorilla_growl_3d.wav` sounds like a **muffled idling chainsaw / subwoofer fart through a pillow** (`82.7%` energy below 120 Hz) — because the 3D SDF air sac's actual Helmholtz frequency is **`~79 Hz`**, not `150–320 Hz`.
   - `volcano_caldera_3d.wav` layers **loud, dry, close-mic bubble-wrap / twig-snapping pops** (`+20 to +48 dB` excess at `2–8 kHz`) right in front of the listener on top of a distant sub-bass boom.
2. **Falsification of a key assumption in `KEY_LEARNINGS_AUDIO.md` §4.5:** The volcano's `max_slew_dx = 0.454` and `103` clicks are **NOT** legitimate gas-slug shock fronts (`0.15s, 1.35s, 2.65s`). Measured directly from the WAV, **0 of the top 12 slew spikes occur at shock onsets** — the worst hit is at **`t = 0.664s`**, followed by `2.973s, 2.927s, 0.561s, 2.846s`. They are dry `snap()` crust clicks leaked via the **`0.48 * vol_direct` 3D-FDTD bypass** with zero atmospheric air absorption.
3. **Hidden physics shortcuts & broken WGSL parity:**
   - `audio_loft_3d.rs` is a **1,754-line parallel Rust fork** of `stdlib/audio/`. The WGSL files in `stdlib/audio/` are stale (`primate_source_3d.wgsl` still runs the kazoo `sin(phase)` oscillator!), have a **fatal `Grid[4]` ABI collision** between `sdf_voxelizer.wgsl` and `primate_source_3d.wgsl`, hardcode `gorilla_air` inside `sdf_voxelizer.wgsl`, and have a **1-plane `PortMidpoints` indexing bug** in `fdtd3d.wgsl`.
   - All 5 vocal renders are **`99.3%–99.99%` mono** (`ITD = 0 samples`, `ILD < 0.85 dB`), use a **64-tap (`0.67 ms` = 11 cm round-trip) `z_port`** that cannot even "see" the oral cavity or lips, **never use `poses[0].z_port`**, hard-switch `z_port` discontinuously at `jaw == 0.5`, truncate the 3D air-sac IR at **`16 ms`** (~1.25 cycles of a 79 Hz Helmholtz sac!), and still sneak in a fake 1D synthetic `sub_y` resonator (`audio_loft_3d.rs:1546`).

---

## 1. Brutally Honest Ear + Spectrogram + Slice Critique of All 6 3D WAVs

### 1.1 `gorilla_titan_3d.wav` (2.8 s) — **Best of the 6 (~75% Movie-Grade, Still Too Noisy/Hollow)**
- **What genuinely works:** Zero electronic/kazoo buzz, zero clicks (`d2K = 1.29`, `clicks = 0`), living wet chaotic throat texture, strong continuous organic breath-roar presence from `0.15s–2.2s`. This is real proof that self-oscillating 2-mass + ventricular folds + Reynolds turbulence into 6.4 mm 3D FDTD works.
- **What still sounds wrong (ear + spectrogram + 1/3-oct deltas):**
  - **Too breathy/unvoiced (`HNR = -3.04 dB`):** By ear, it reads slightly closer to a ferocious hoarse bear/lion exhale-snarl than a booming silverback laryngeal roar. It lacks pitched laryngeal "core" (`150–300 Hz` fundamental/subharmonic drive) punching through the turbulence.
  - **Severe `315–500 Hz` scoop & `1600–2000 Hz` boxy nasal peak:** Look at `math_critic_report.json`: **`315 Hz: -12.1 dB`, `400 Hz: -20.2 dB`, `500 Hz: -21.1 dB`** while **`1600 Hz: +10.8 dB`, `2000 Hz: +8.4 dB`** and **`3150–6300 Hz: -17.7 to -23.1 dB`**. You hear this directly as a **hollow, slightly cardboard-box/telephonic midrange** centered around `800–2000 Hz` without the authoritative `350–600 Hz` F1 chest-throat roar body.
  - **Flat dynamic contour & mono image:** The RMS auto-leveler (`audio_loft_3d.rs:1635–1650`) compresses the vocal arc into a flat sausage (`inter_syllable_floor = -9.5 dB`), and L/R correlation is **`0.9978`** (`ITD = 0.00 ms`, `ILD = +0.52 dB`) with zero exterior space.
  - **3D slice check (`gorilla_titan_3d_slice.png`):** Lower jaw wall under the oral cavity is only 2–3 voxels thick (`~13–19 mm`), nasal passage is barely 1–2 voxels tall, and the trachea is a disconnected dead-end cavity below the larynx.

### 1.2 `gorilla_screech_3d.wav` (2.1 s) vs Real `LEYTXYRxYZc_screech_32s.wav` — **Good Organic Bark, Wrong Register & Character**
- **Direct A/B by ear:**
  - **Real `LEYTXYRxYZc_screech_32s.wav`:** Piercing, tight, explosive primate bark-shriek with high-tension tonal harmonic focus (`400–1200 Hz` concentrated vocal punch, `>1.5 kHz = 1.0%` on the field mic, sharp instantaneous onset with tight room/enclosure reflections and violent pitch-break screams).
  - **Our `gorilla_screech_3d.wav`:** Three clean staccato barks (`0.12–0.44s`, `0.58–1.34s`, `1.45–1.84s`), organic and aggressive — **but reads as a gruff low-mid ape/dog cough-bark, NOT a screech.**
- **Specific acoustic failures:**
  - **Wrong pitch & harmonic tension:** `f0_med = 282 Hz` with `HNR = -2.63 dB` and broadband `>1.5 kHz = 18.9%` (`1600–2000 Hz: +12.3 to +13.5 dB` vs ref). Because `vf_engage` and `turb_gain` (`0.85–1.70`) swamp the folds, the tonal high-tension scream (`380–520 Hz` strained harmonic + sudden deterministic chaos break) never materializes; instead it stays hoarse/chuffy throughout.
  - **Bloated `125–200 Hz` chest thump:** `125 Hz: +18.4 dB`, `160 Hz: +19.9 dB`, `200 Hz: +14.1 dB`, followed by a `-10.3 dB` notch at `250 Hz` and `-10.3 dB` notch at `500 Hz`. A screech has a constricted, elevated larynx and minimal air-sac chest bloom; our `2.2 L` sac + `sk_gain = 0.08` + low-mid oral mode still adds heavy `125–200 Hz` thump.
  - **Quiet mix (`-19.8 dBFS`) and 99.78% mono (`corr = 0.9978`).**

### 1.3 `gorilla_hoot_3d.wav` (3.5 s) vs Real `VLUheDzteo0_48k.wav` — **Severe Synthetic Opening + Jarring Seam**
- **Direct A/B by ear:**
  - **Real `VLUheDzteo0_48k.wav`:** Starts with rapid, soft, hollow, **owl-like / bottle-blown** pant-hoots (`"hoo-hoo-hoo-hoo"`, accelerating cadence, very soft `-32.6 dBFS`, round fundamental-dominated `280–620 Hz` with breathy inhale/exhale panting between hoots!) that build smoothly over ~2 seconds into a towering, explosive, wide-open roar climax (`-20.9 dBFS`, `+12 dB` dynamic surge!).
  - **Our `gorilla_hoot_3d.wav`:**
    - **`0.15–0.60s`, `0.70–1.15s`, `1.20–1.65s` (the 3 opening hoots): BLATANTLY SYNTHETIC!** They sound like three flat **reed-organ / accordion / car-horn blasts (`"BZZZ — BZZZ — BZZZ"`)**. Look at the top-left panel of `loft_3d_fdtd_spectrograms.png`: razor-straight, rock-solid static harmonics stack all the way to **`4500 Hz`** (`H1..H15` identical across all 3 blocks; `800–2000 Hz` is **`+7.2 to +13.4 dB` too hot**!).
    - **Exact root cause in code:** `audio_loft_3d.rs:1128–1144` injects a parametric `q_hoot` Rosenberg-LF pulse with sharp glottal closure (huge upper harmonics!) **on top of** the 2-mass folds while `jaw = 0.14` fails to produce the protruded lip-rounding low-pass filter of a real hoot!
    - **Crushed dynamic arc:** Because of the upward RMS auto-leveler (`audio_loft_3d.rs:1635–1650`, max gain `4.5×`), the 3 opening hoots are pumped up to **`-19.9 dBFS`** while the climax (`1.80–3.00s`) is **`-16.7 dBFS`** — only **`3.2 dB`** of build instead of **`10–14 dB`**!
    - **Abrupt seam at `1.75s`:** Switches from bright electronic reed-horn straight into broadband noisy roar with no accelerating pant-hoot transition or breathy gasp.

### 1.4 `gorilla_growl_3d.wav` (2.4 s) vs Real `FMR9fXSI4sM_low_growl_clean_39s.wav` — **Muffled Chainsaw / Pillow-Fart Failure**
- **Direct A/B by ear:**
  - **Real `FMR9fXSI4sM_low_growl_clean_39s.wav`:** Unmistakably biological! A deep, guttural, **wet-voiced, gravelly chest-cavity rattle** — you hear each irregular ~29 Hz creaky vocal-fry pulse **ringing a resonant 150–350 Hz chest/pharynx voice cavity** plus wet 500–1200 Hz throat grit (`12.5% sub / 78.5% chest / 6.7% core`, centroid `254 Hz`).
  - **Our `gorilla_growl_3d.wav`:** Sounds like a **muffled diesel lawnmower / vibrating subwoofer / pillow-muffled motor** (`centroid = 136 Hz`, **`sub_20_120 = 82.7%`**, `chest = 13.8%`, `core = 2.8%`). Almost zero voiced throat/pharynx resonance!
- **Exact physical root causes (3 compounding bugs):**
  1. **3D Air-Sac Helmholtz Geometry Is Mistuned to `~79 Hz` (Sub-Bass!):** From `gorilla_anatomy_3d.wgsl` / `audio_loft_3d.rs:176–198`, each sac has `V ≈ 3.0 L` (`r = [61, 107, 110] mm`) and `side_pocket` neck `L = 74 mm` (`L_eff ≈ 98 mm`), `r = 14 mm` (`A = 6.16e-4 m²`). First-principles Helmholtz frequency:
     $$f_H = \frac{343}{2\pi}\sqrt{\frac{6.16 \times 10^{-4}}{0.003 \times 0.098}} \approx \mathbf{79\text{ Hz}}$$
     That puts the air sac dead-center in `40–100 Hz` (`math_critic_report.json`: **`40–100 Hz = +9.0 to +12.8 dB`**, while **`160–200 Hz = -9.8 to -7.0 dB`**)!
  2. **Over-smoothed fry glottal pulse (`tau = 0.32 ms`) + closed-sac pressure integration + huge `sk_gain = 0.68`:** Smoothing `fry_gap` with `tau = 0.32 ms` (`~500 Hz` LP) removes the sharp glottal closing discontinuity (`dQ/dt` impulse) that excites `150–900 Hz` vocal-tract formants. Then `sk_gain = 0.68` (3.4× Titan!) feeds a 1-pole-HPF'd internal closed-cavity pressure (which integrates low frequencies at `-6 dB/oct`) directly into the output!
  3. **Clicks (`d2K = 19.0`, `clicks = 23`):** Concentrated right at `t = 0.308–0.309s` during onset/closure, and `mod_tonality_18_55hz = 30.79` confirms the bare low-frequency pulse train still reads as a mechanical thumper despite `fry_jitter_cv = 0.165`.

### 1.5 `human_singing_3d.wav` (3.2 s) vs Gold v3 `human_singing.wav` — **False-Positive `100.0` Score; Zero Vowel Articulation**
- **Direct A/B by ear:**
  - **Gold v3 `human_singing.wav` (1D waveguide):** Clearly, unmistakably sings **`"aaaaah → eeeeee → oooooh"`**! The `/a/ → /i/ → /o/` vowel trajectory is immediately intelligible, with warm room reverb and realistic chest-to-head phrasing (even if the 1D source has slight buzziness).
  - **Our `human_singing_3d.wav` (3D FDTD, scored `100.0 PASS`!):** Sounds like a **single static, muffled, boxy, nasal `"uhhhhh / ohhhhh"` vocaloid organ tone** with dead-mechanical `5.4 Hz` sinusoidal vibrato and ZERO perceptible `/a/ → /i/ → /o/` vowels!
- **Mathematical proof from the WAV + spectrogram + 3D slice:**
  - Measured dominant spectral envelope peaks across the three vowel zones of `human_singing_3d.wav`:
    - `/a/` (`0.2–0.8s`): `[234, 434, 551, 1020] Hz`, `>1.5 kHz = 1.6%`
    - `/i/` (`1.2–1.8s`): `[270, 480, 820, 1020] Hz`, `>1.5 kHz = 0.9%` (**`>1.5 kHz` DROPS during `/i/`!**)
    - `/o/` (`2.2–2.8s`): `[234, 457, 738, 1008] Hz`, `>1.5 kHz = 0.9%`
  - **Look at `loft_3d_fdtd_spectrograms.png` (bottom-center):** The formant bands are horizontal bars locked around `~450–550 Hz` and `~1000 Hz`, with a dead spectral null around `3700 Hz` and **zero F2 rise to `2000–2400 Hz` for `/i/`**, **zero F1 rise to `700–750 Hz` for `/a/`**, and **zero singer's formant (`2.5–3.2 kHz`, `pres = 0.95%`)**!
  - **Look at `human_singing_3d_slice.png` & `human_anatomy_3d.wgsl`:** There is **NO TONGUE BODY OR PALATAL CONSTRICTION** in the 3D SDF! Only a scalar `jaw` knob that uniformly inflates/deflates the oral ellipsoid and lip duct. Compare to `tools/loft-audio/src/voices/singing.rs:14–18`, where `/i/` requires a **wide pharynx + tiny palatal constriction (`0.3 cm²`)** and `/a/` requires a **narrow pharynx (`0.46 cm²`) + wide open mouth (`4.6 cm²`)**! Without a 3D tongue SDF (hump position + height + lip rounding/protrusion), a 3D skull cannot form vowels!
  - **Also:** `corr = 0.9999` (completely mono, dry as a closet — no room space), and `zipper_6k_ratio = 10.42` (unflagged by critic).

### 1.6 `volcano_caldera_3d.wav` (5.0 s) vs Real `stromboli_eruption_48k.wav` & Gold v3 `volcano_blast.wav` — **Great Sub-Bass Boom Ruined by Close-Mic Bubble-Wrap Snaps**
- **Direct A/B by ear:**
  - **Real `stromboli_eruption_48k.wav`:** Awe-inspiring, terrifying, cohesive **distant geophysical force**: massive deep subterranean/atmospheric concussion (`20–120 Hz = 62.6%`), rolling thunderous low-mid roar (`120–400 Hz`), smooth distance-filtered incandescent jet roar, **ZERO close-mic dry clicks (`max_dx = 0.044`, `slew > 0.15 = 0`)**.
  - **Gold v3 `volcano_blast.wav`:** Good 3-blast seismic punch + natural 10.0 dB decrescendo (`early = -28.1 dB → late = -38.0 dB`), much softer snaps (`max_dx = 0.196`, `slew > 0.15 = 20`) because `Space` applies distance air-absorption, though overall mix is quiet and slightly lopsided (`ILD = -7.13 dB`) and the snaps still sound slightly crisp/woody.
  - **Our `volcano_caldera_3d.wav`:** The 3 seismic blasts (`0.15s, 1.35s, 2.65s`) and `9.4 dB` decrescendo (`-13.3 → -22.7 dB`) have awesome cinema sub-bass weight (`sub = 63.4%`, matching Stromboli's `62.6%`) — **HOWEVER, sitting right on top of the listener's nose is an obnoxious barrage of loud, dry, sharp snapping/popping/crackling sounds** (literally reminiscent of popping bubble wrap, snapping dry twigs, or mic-cable static!) that persist all the way into the quiet `3.5–4.7s` tail.
- **Mathematical smoking gun:**
  - `math_critic_report.json` shows **`2–8 kHz` is `+19.5 to +48.2 dB` hotter than Stromboli** (`2k: +19.5`, `2.5k: +28.4`, `3.15k: +39.8`, `4k: +48.2`, `5k: +40.7`, `6.3k: +45.5`, `8k: +36.4 dB`)!
  - Top 12 slew-rate spikes (`|dx| > 0.26`) occur at **`0.664s (0.454)`, `2.973s (0.448)`, `2.927s (0.438)`, `0.561s (0.435)`, `2.846s (0.420)`, `2.778s (0.363)`, `3.247s (0.336)`, `1.712s (0.335)`** — **NOT ONE occurs at the 3 shock onsets (`0.15s, 1.35s, 2.65s`)!**
  - **Exact cause:** `audio_loft_3d.rs:1567–1574` adds `0.48 * vol_direct` (which contains `snap()` 1.5–7 kHz 2-sample impulses and `tephra()` `4.5 kHz` scoria crackle) **directly to the output bypassing both the 3D FDTD AND any ISO 9613 atmospheric distance absorption**, then amplifies RMS via `pre = 0.22 / rms`!
  - **3D slice check (`volcano_caldera_3d_slice.png`):** The 3D FDTD volcano is a **1.34 m traffic-cone scale model** (`crater` radius `0.35 m`, only ~10 voxels to the PML edge, `25 ms` IR). It cannot physically generate 85–340 ms caldera canyon echoes, so lines `1575–1592` fake them with a hardcoded 3-tap stereo delay line!

---

## 2. Skeptical Challenge of `KEY_LEARNINGS_AUDIO.md` (`L1`–`L8`), Architecture, and `math_critic.py`

### 2.1 Challenging `L1`–`L8` One by One

| Learning | Verdict | Skeptical Falsification / Blind Spot |
|---|---|---|
| **L1** (6.4 mm + `wall_sigma = 260–320`) | **Valid, Incomplete** | Staircase-dependent `wall_sigma * wall_count` is frequency-independent (real mucosa is viscothermal `∝ √f`). At `6.4 mm`, human nasal ducts (`r = 7–12 mm`) and `/i/` palatal constrictions (`r ≈ 5–6 mm`) are **1 voxel wide** and pinch/staircase badly (`human_singing_3d_slice.png`). Human vocal tracts need `dx ≈ 4.0–4.5 mm` or sub-voxel partial-aperture face conductances. |
| **L2** (`spectral_flux` catches static `sin(phase)`) | **Overclaimed & Contradicted** | (1) Trivially gamed by adding broadband noise (`gorilla_titan` passes with `flux = 0.549` yet is overly breathy/unvoiced at `HNR = -3.0 dB`). (2) Whole-clip median `flux = 0.451` completely missed `gorilla_hoot`'s 1.5 s of robotic reed-organ hoots! (3) Does not apply to tonal singing (`flux = 0.070`). (4) `stdlib/audio/core/primate_source_3d.wgsl` STILL uses static `sin(phase)`! |
| **L3** (3-pose static Green's function crossfade `w0*h0 + w1*h1 + w2*h2`) | **Fixes Clicks, Breaks Physics** | (1) Linearly crossfading two IRs with shifted formants (`F1/F2`) produces **double-formant ghosting + comb-filter cancellation** at midpoint weights instead of sliding formant poles. (2) `1536` steps (`16 ms`) truncates low-frequency air-sac Helmholtz ringing after ~1.25 cycles (`Q = 8` at `150 Hz` needs `≥ 45–60 ms` = `4320–5760` steps). (3) `z_port` is only **64 taps (`0.67 ms` = 11 cm round-trip!)** — physically blind to the mouth/lips of a 25–30 cm gorilla tract! (4) **`audio_loft_3d.rs:1463` NEVER uses `poses[0].z_port` and hard-switches between `poses[1]` and `poses[2]` at `jaw == 0.5`!** |
| **L4** (Air-sac pressure `20×` exterior; fix with 110 Hz 1-pole HP + `sk_gain = 0.20`) | **Wrong Radiation Law + Mistuned Sac** | Radiated sound from a vibrating chest wall is proportional to **volume acceleration (`ω²`, `+12 dB/oct` 2nd-order HPF below tissue resonance `~150 Hz`)**, NOT a 1-pole `+6 dB/oct` HPF of internal cavity pressure. Worse, the 3D SDF sac (`3 L/side`, `74 mm` neck, `r=14 mm`) has `f_H ≈ 79 Hz` (sub-bass mud!), which completely ruined `gorilla_growl` (`82.7%` sub). Also, lines `1544–1549` still smuggle in a fake 1D synthetic `sub_y` resonator (`72/86/112 Hz`)! |
| **L5** (Downward-only `linked_knee` vs upward RMS leveler) | **Right Rule, Violated in Code** | Lines `1635–1650` STILL run the upward-and-downward RMS auto-leveler (`clamp(0.42, 4.5)`) on ALL 5 vocal scenes — destroying `gorilla_hoot`'s 12 dB hoot-to-roar crescendo (crushed to `3.2 dB`) and turning `gorilla_titan` into a flat sausage! |
| **L6** (Vocal fry `~29 Hz`, `cv ≈ 0.14` vs engine LFO) | **Half-Truth** | Timing jitter (`cv = 0.165`) alone does NOT prevent an engine/lawnmower percept! When `82.7%` of energy is bare `20–120 Hz` thumps with no sharp glottal closure ringing `150–600 Hz` chest/pharynx formants (`chest = 13.8%`), a jittered 30 Hz pulse train STILL sounds like a muffled motor (`mod_tonality = 30.8`). |
| **L7** (Leaky 22 Hz admittance before 3D volcano FDTD) | **Workaround for Scale Mismatch** | Feeding an *already exterior* mixed signal (`Volcano::step` = shocks + seismic floor + exterior plume + landing tephra + dry crust snaps) through a 22 Hz integrator into a `1.34 m` scale-model conduit applies conduit resonance to exterior tephra/plume, while `0.48 * vol_direct` bypasses the 3D wave solver completely and injects unattenuated close-mic snaps (`+48 dB` at 4 kHz). |
| **L8** (Phone refs measure character, not sub-bass/studio loudness) | **Valid, Misapplied** | True for YouTube gorilla clips below `125 Hz`. **FALSE as an excuse for `volcano_caldera_3d.wav` at `2–8 kHz`:** distant real volcanoes (`stromboli`) genuinely roll off above `1.6 kHz` due to ISO 9613 atmospheric absorption + crater-rim diffraction shadow. Our `+48 dB` excess at `4 kHz` is a genuine perceptual defect. |

### 2.2 Critical Bugs & Drift Found in Engine Code (`stdlib/audio/` vs `audio_loft_3d.rs`)

1. **Fatal `Grid[4]` ABI collision inside `stdlib/audio/core/`:**
   - `sdf_voxelizer.wgsl:8,14,46` treats `Grid[4].y` as `wall_sigma` and `Grid[4].z > 0` as a "free-space bypass" flag (`if Grid[4].z > 0 { return -1; }`).
   - `primate_source_3d.wgsl:8,75–76` treats `Grid[4].y` as `source_preset` (`0..5`) and `Grid[4].z` as `base_pitch_hz` (`150–380 Hz`, ALWAYS `> 0`!).
   - Executing both against the same `Grid` buffer **erases the entire 3D skull into empty air** and sets `wall_sigma` to `0..5`!
2. **Broken 1-plane `PortMidpoints` indexing in `fdtd3d.wgsl:57` & `primate_source_3d.wgsl:66`:**
   - `fdtd3d.wgsl` only writes `PortMidpoints[g.x + n.x * g.y]` when `g.z == u32(Grid[5].x)`, while `primate_source_3d.wgsl` indexes `PortMidpoints[i % nxy]` for every cell in `PortWeights`. Any 3D spherical port spanning multiple `z` planes reads the wrong `z`-plane's pressure!
3. **`sdf_voxelizer.wgsl` is hardcoded to `gorilla_air` & `skull_distance`:**
   - Lines `9` and `46` call `gorilla_air` and `skull_distance` directly. `human_anatomy_3d.wgsl` and `volcano_caldera_3d.wgsl` cannot even be linked with `sdf_voxelizer.wgsl` (`verify-loft` only links `vox` with `gorilla_anatomy_3d.wgsl`).
4. **Triple-divergent implementations + dead code:**
   - `primate_source_3d.wgsl` still runs the obsolete `sin(phase)` oscillator (L2 failure).
   - `audio_loft_3d.rs` mirrors all 3 WGSL SDFs with **different numerical constants** (`side_pocket` radius `14 mm` vs `17 mm`, `trachea` `21/24` vs `22/25`, `volcano` scale `2.3×` vs `1.0×`, sponge depth `6` vs `10`, hard-wall factor `0.35` vs `0.25`) AND contains 60 lines of dead `Scene::VolcanoCaldera` code inside `AeroLarynx::step_96k` (`lines 875–935`) that is never called!
   - All 3 `.loft` schedules (`gorilla_roar_3d.loft`, `human_singing_3d.loft`, `volcano_caldera_3d.loft`) still declare `64×64×96` (`393,216` cells, dispatch `v3(8, 16, 24)`) instead of `60×56×84`, and `authored_compute.rs:151,244` duplicates the same WGSL file (`fdtd3d.wgsl`) into 3 separate `ModuleId`s per schedule.
5. **Core compiler red-line check (`crates/`):**
   - `crates/loft-passes/src/authored_compute.rs` and `crates/loft-check/src/defaults.rs` are **clean** (no audio names, no WGSL string surgery, generic `for _ in lo..hi` → `PassLoop`). Keep `crates/` frozen except optional WGSL module dedup and a generic compute-bundle CPU/GPU runner hook if needed.

### 2.3 Blind Spots & Mathematical Bugs in `tools/audio_qa/math_critic.py`

1. **Total-spectrum normalization bug in `third_octave_db` (line 51):**
   - `P_norm = P / np.sum(P)` normalizes across `[0, 24 kHz]`, then `oct_mae_db` scores `[125, 3150] Hz`. Any cinematic sub-bass (`<125 Hz`) absent from a phone YouTube reference shifts **every** `125–3150 Hz` band downward, inflating MAE!
   - **Fix:** Normalize `P` *inside* the comparison band (`125–3150 Hz` for bio; `31.5–4000 Hz` for volcano) before computing signed deltas and MAE, and report out-of-band energy ratios separately.
2. **Fraudulent `100.0` score on `human_singing_3d.wav`:**
   - Zero check for LPC/cepstral formant trajectories (`F1(t), F2(t), F3(t)`), zero check for vowel contrast (`ΔF1`, `ΔF2` across `/a/ → /i/ → /o/`), zero check for singer's formant presence (`2.2–3.5 kHz`), and zero check for vibrato rate/depth/onset naturalness.
3. **Whole-clip median hides local synthetic artifacts:**
   - `gorilla_hoot_3d.wav` passed `spec_flux >= 0.44` (`0.451`) despite 1.5 seconds of buzz-organ hoots (`flux ≈ 0.08`).
   - **Fix:** Compute per-segment/sliding-window (`250 ms`) metrics (e.g. `p15` and `p85` of `spectral_flux`, `HNR`, `centroid`), and on multi-phase scenes (`gorilla_hoot`) evaluate opening-hoot vs climax phases separately (requiring `≥ 6 dB` dynamic build and `>1.5 kHz < 3%` during opening hoots!).
4. **Global `d2_rms` in `clicks_10sigma` & `d2_kurtosis` conflates sparse transients with clipping/crackle:**
   - Dividing `|d2|` by global `d2_rms` penalizes any quiet-tail recording with valid impulsive bursts (high sparsity = high global kurtosis).
   - **Fix:** Measure **local-RMS-normalized `d2` spikes** (`10 ms` sliding RMS window), **high-frequency (>4 kHz) impulsive slew** (`max |diff(highpass_4k(x))|`), and **flat-top clipping** (`flat_top_pct`) separately from **global burstiness/crest**. (Note: `volcano_caldera_3d.wav` will STILL fail this improved check until the dry `snap()` bypass is fixed — and rightly so!)
5. **Autocorrelation boundary-sticking bug (`f0_med_hz = 657.5 Hz` on growls & volcanoes!):**
   - On line 115, `lo = int(sr / 650) = 73` (`48000 / 73 = 657.5 Hz`). On noisy or sub-65 Hz signals where `ac[lag]` decreases monotonically, `argmax(ac[lo:hi])` sticks to `lo`!
   - **Fix:** Require a true local maximum (`ac[lag] > ac[lag-1] and ac[lag] > ac[lag+1]`) with `ac[lag] >= 0.25` (or YIN/CMNDF), and lower `f0_min` to `20 Hz` for vocal fry!
6. **Zero stereo / binaural / spatial audit:**
   - Line 63 immediately collapses stereo to mono! Add `stereo_corr`, `ild_db`, `itd_ms`, and `mid_side_ratio_db` (flagging `corr > 0.99` on "3D binaural" scenes that claim spatial acoustics).
7. **Computed-but-unchecked metrics:**
   - `pre_onset_ratio_db`, `inter_syllable_floor_db`, and `zipper_6k_ratio` are computed and ignored! Add explicit gates for:
     - **Volcano decrescendo slope:** `rms(0..1.5s) - rms(3.5..5.0s) >= 6.0 dB` (enforcing `L5`).
     - **Hoot-to-roar dynamic contrast:** `rms(climax) - rms(hoots) >= 6.0 dB`.
     - **Harmonic-aware zipper detector:** exclude frequencies within `±15 Hz` of `k * f0` so clean singing harmonics don't trigger `zipper_6k_ratio = 10.42`.
   - Add an **IR-truncation & comb-filter check** in `verify-loft`: every baked 3D FDTD IR must decay by `≥ 35 dB` before its window ends, and midpoint pose interpolation must be checked for destructive comb notches (`> 10 dB` dip relative to endpoints).

---

## 3. Prioritized Proposal for GPT-6.2 Sol (`P0` Immediate vs `P1` Next Milestone)

### 3.1 Architecture & Engine Upgrades (Respecting `~10k LOC` `crates/` Red Line)

#### `P0` (Immediate — Single Source of Truth + True 3D Physics, Zero `crates/` Bloat)
1. **Fix `stdlib/audio/` ABI & shader bugs (in `stdlib/audio/` ONLY, 0 LOC in `crates/`):**
   - Split `Grid` layout cleanly across all shaders so `sdf_voxelizer.wgsl` and `primate_source_3d.wgsl` never collide (`Grid[4] = (sponge_sigma, wall_sigma, hard_wall_factor, free_space_flag)` vs `Grid[6] = (source_preset, base_pitch_hz, grit, effort)`).
   - Remove hardcoded `gorilla_air` / `skull_distance` from `sdf_voxelizer.wgsl`: define a uniform WGSL interface `fn scene_air(p: vec3f, p0: f32, p1: f32) -> vec2f` (returning `(sdf, is_hard)`) implemented by each anatomy file (`gorilla_anatomy_3d.wgsl`, `human_anatomy_3d.wgsl`, `volcano_caldera_3d.wgsl`), and validate **all 3** linked shader sets in `verify-loft`.
   - Fix `fdtd3d.wgsl:57` (`PortMidpoints`): index `PortMidpoints[k]` by port-cell index `k` (via a 32-lane loop over `PortWeights` in `correct_pressure` / `predict_pressure`) instead of assuming all port cells lie on one `z`-slice `Grid[5].x`.
   - Align `.loft` schedule table sizes/dispatches to parameterized `nx, ny, nz` matching the actual `60×56×84` (and `64×64×80` for human 4.5 mm) grids.
2. **Make 3D FDTD Green's Function + `tier2` `.loftir` Bake the Unified Pipeline:**
   - Have `audio_loft_3d.rs` (CPU fallback when GPU is busy) and a native `wgpu` `.loft` schedule runner (when GPU is free) emit the **exact same `.loftir` / `.loftr` pose-IR artifact** (`tools/loft-audio/src/tier2.rs`), extended to stereo `(h_l, h_r)` + `h_sac` + `z_port`.
   - **Extend IR length & `z_port` immediately:**
     - Biological vocal IRs: **`ir_steps = 4096` (`42.7 ms` at 96 kHz)** so `150–250 Hz` Helmholtz sacs (`Q = 8`) ring naturally with `> 40 dB` decay (zero truncation!).
     - **`z_port` length: `256` taps (`2.67 ms` = 45 cm round-trip at 96 kHz)** — now the 2-mass vocal folds actually feel the 3D pharynx, air-sac, and oral/lip back-pressure!
     - **Smoothly interpolate `z_port`** across ALL 3 poses (`w0*z0 + w1*z1 + w2*z2`), fixing the unused `poses[0]` and hard step-switch at `jaw == 0.5`!
   - **Replace the raw `O(N * ir_len)` convolution** with block FFT overlap-add (`ir_len = 2048` at 48 kHz runs 5× faster than direct 768-tap loop!) OR `tier2::Realization` common-P state-space.
   - **Replace the upward RMS auto-leveler on ALL 5 vocal scenes** with downward-only `linked_knee` + fixed scene calibration gain so natural dynamic arcs (`gorilla_hoot` build, syllable tails) are never crushed.
   - **Route all 5 vocal scenes through `loft_audio::room(...)` (`Space`)** (gentle natural forest/hall early reflections + real binaural ITD/ILD) so "3D spatial audio" is genuinely spatial instead of `99.9%` dry closet mono!
   - **Delete all dead code & non-3D hacks:** Delete the dead `Scene::VolcanoCaldera` branch inside `AeroLarynx::step_96k`, delete the fake 1D `sub_y` resonator (`audio_loft_3d.rs:1544–1549`), and delete the `0.48 * vol_direct` bypass!

#### `P1` (Next Milestone — Pole-Continuous Articulation & GPU-Native Parity)
1. **Replace linear IR crossfade with pole-continuous articulation (`tier2::Realization` / all-pole + residual or 5-pose dense grid):**
   - For articulated scenes (`human_singing`, `gorilla_hoot`), fit a certified common-P state-space `LOFTR01` realization (or minimum-phase cepstral/LSP interpolation) across a 2D pose grid `(jaw, tongue_front)` so formants *glide* smoothly instead of crossfading with double-formant ghosting.
2. **GPU-first execution of `.loft` schedules + GPU/CPU bit-bounded parity test:**
   - Run `gorilla_roar_3d.loft`, `human_singing_3d.loft`, and `volcano_caldera_3d.loft` directly through Loft's generic `wgpu` runner (deduplicating WGSL `ModuleId`s in `authored_compute.rs` as a tiny ~8 LOC cleanup) to bake the 3D FDTD pose IRs on GPU in `< 0.5 s`, using the Rust CPU solver only as a parity oracle (`max_rel_err < 1e-4`).
3. **Unify `primate_source_3d.wgsl` with the self-oscillating 2-mass + false-fold + vocal-fry model** so live GPU-coupled 3D FDTD uses the exact same aerodynamic physics as CPU.
4. **Upgrade 3D vocal-tract FDTD boundary physics:** Add frequency-dependent wall admittance (1st-order RC local wall impedance on boundary cells) and sub-voxel partial-aperture face conductance (eliminating staircasing in 5–8 mm palatal/nasal passages).

---

### 3.2 `tools/audio_qa/math_critic.py` Upgrades (`P0`)

| Upgrade | Exact Change | Why |
|---|---|---|
| **In-band 1/3-Oct Normalization** | Normalize `P` within `[125, 3150] Hz` (bio) or `[31.5, 4000] Hz` (volcano) before computing signed `delta` and `third_oct_mae_db`. | Stops phone HPF roll-off or cinematic sub-bass from shifting all mid-band deltas. |
| **LPC Formant Trajectory Gate (`human_singing`)** | Compute 12 kHz-decimated order-14 LPC formants `(F1, F2, F3)` in 3 vowel windows (`/a/`, `/i/`, `/o/`). Require `F1(/a/) >= 550 Hz`, `F2(/i/) >= 1750 Hz`, `F2(/i/) - F2(/o/) >= 700 Hz`, and `pres_1800_4500 >= 3.0%`. | Eliminates fraudulent `100.0` scores on static-vowel singing. |
| **Per-Segment Defect Checks (`gorilla_hoot`, multi-phase)** | Compute sliding `250 ms` `spectral_flux`, `HNR`, `>1.5 kHz %`, and RMS. For `gorilla_hoot`, require opening hoots `>1.5 kHz <= 4.0%`, `HNR >= 2.0 dB` (hollow tonal), AND `rms_climax - rms_hoots >= 6.0 dB`. | Catches reed-organ opening hoots and flattened crescendo arcs. |
| **Local-RMS Transient/Click Detector** | Compute `|d2| / local_rms_10ms(d2)` + `max |diff(hp_4k(x))|` separately from global `d2_kurtosis`. | Separates real speaker-scratch clicks/snaps from sparse low-frequency explosions. |
| **Fix `f0_med_hz` Boundary Bug** | Require strict local autocorrelation peak (`ac[lag] > ac[lag±1]`, `ac[lag] >= 0.25`), `f0_min = 20 Hz`. | Fixes bogus `657.5 Hz` readings on growls and volcanoes. |
| **Stereo / Binaural + Dynamic Arc Gates** | Report `stereo_corr`, `ild_db`, `itd_ms`, `decrescendo_db` (volcano `>= 6.0 dB`), and enforce `pre_onset_ratio_db` & `inter_syllable_floor_db`. Make `zipper_6k_ratio` harmonic-masked. | Catches 99.9% mono renders, tail-pumping, and harmonic false positives. |

---

### 3.3 Concrete Per-Scene Fixes & Measurable Acceptance Targets (`P0`)

#### 1. `gorilla_titan_3d.wav`
- **Root fixes:**
  1. **Retune 3D air-sac Helmholtz resonance to `~155–190 Hz`** (shorten/widen `side_pocket` neck to `r = 21 mm, L = 42 mm` and tune inflated volume to `~2.2–2.6 L/side`, removing the fake 1D `sub_y` resonator).
  2. **2nd-order chest-wall radiation filter** on `psac` (`+12 dB/oct` HPF below `145 Hz`, LP at `380 Hz`, `sk_gain ≈ 0.24`) — real volume-acceleration radiation!
  3. **Fill the `315–500 Hz` `-20 dB` scoop:** Widen oral-pharyngeal transition slightly (`pharynx` radius `32 → 36 mm`) and reduce turbulence-to-glottal ratio slightly (`turb_gain: 1.05 → 0.72`, `adduct: 0.78 → 0.85`) so true vocal-fold harmonics punch harder through the grit (`HNR: -3.0 → -1.5 to +0.5 dB`).
  4. **Replace RMS auto-leveler** with downward-only `linked_knee` + exterior jungle/canyon `Space` reflections.
- **Acceptance targets:** `third_oct_mae_db (in-band) <= 5.0 dB`, `315–500 Hz` delta within `±8 dB`, `core_400_1800 = 48–62%`, `chest_120_400 = 26–38%`, `sub_20_120 = 10–18%`, `active_rms = -14.5 to -11.5 dBFS`, `clicks = 0`, `stereo_corr <= 0.92`.

#### 2. `gorilla_screech_3d.wav`
- **Root fixes:**
  1. **Raise vocal-fold tension & reduce false-fold muffling on the opening yelp:** `f0: 380 → 460–540 Hz` on the initial yelp (`0.05–0.23s`) with lower `vf_engage` (`0.12` yelp → `0.55` bark-shriek) and reduced `turb_gain` (`0.45` yelp → `0.95` shriek) so a **piercing, strained tonal shriek** cuts through before breaking into chaotic grit!
  2. **Shrink/close air sacs during screech** (`sac_litres = 0.8 L`, `sk_gain = 0.02`) and raise larynx/shorten pharynx slightly — eliminating the `+19 dB` `125–200 Hz` chest bloat!
  3. **Tighten bark attack & add realistic enclosure reflections** (`Space`), lifting `active_rms` from `-19.8` to `-13.5 dBFS` without clipping.
- **Acceptance targets:** `f0_med = 360–520 Hz`, `125–200 Hz` delta `<= +6 dB`, `third_oct_mae_db <= 5.5 dB`, `active_rms = -14.5 to -11.0 dBFS`, `core_400_1800 = 60–78%`, `sub_20_120 <= 6%`, `clicks <= 2`.

#### 3. `gorilla_hoot_3d.wav`
- **Root fixes:**
  1. **KILL the buzzy `q_hoot` Rosenberg-LF hack (`audio_loft_3d.rs:1128–1144`)!** Instead, let the self-oscillating 2-mass folds run in soft, breathy modal oscillation (`adduct = 0.45`, gentle `col_k = 0.9`, higher open quotient, plus soft `q_asp` breathy panting on inhales between hoots!) — zero harsh glottal-closure harmonics above `1.5 kHz`!
  2. **Add true lip-protrusion/rounding pose (`pose 0`)** in `gorilla_anatomy_3d.wgsl` (`lips` extended `+25 mm` forward and narrowed to `r = 10–12 mm` at `jaw = 0.1`) so the 3D FDTD physically creates the **hollow, bottle-blown Helmholtz `"hoo"` resonance** (`280–650 Hz`, `>1.5 kHz < 3%`)!
  3. **Authentic accelerating pant-hoot cadence (4–5 quickening hoots)** building smoothly in pressure (`lung: 800 → 1200 → 1800 → 3400 Pa`) with **NO upward RMS auto-leveler** so the climax explodes **`+8 to +12 dB`** louder than the opening hoots!
- **Acceptance targets:** Opening hoots (`0.1–1.6s`) `>1.5 kHz <= 4.0%`, `HNR >= +2.0 dB`, zero reed-organ buzz; `rms_climax - rms_hoots >= 7.0 dB`; climax `flux >= 0.48`; `third_oct_mae_db <= 5.5 dB`; `active_rms = -15.0 to -11.5 dBFS`.

#### 4. `gorilla_growl_3d.wav`
- **Root fixes:**
  1. **Retune 3D air-sac Helmholtz frequency from `~79 Hz` up to `~155–185 Hz`** (same anatomically corrected `side_pocket` + volume as Titan, `sac_litres = 2.6–3.2 L`) so the paired sacs physically resonate right in `FMR9fXSI4sM`'s **`150–250 Hz` chest-cavity sweet spot**!
  2. **Sharpen glottal vocal-fry closing edge:** Reduce `fry_gap` smoothing `tau` from `0.32 ms` down to **`0.08 ms`**, use a genuine skewed asymmetric closing pulse (`OQ = 0.18–0.24`, sharp negative `dQ/dt` closure) so every ~29 Hz creaky impulse **excites damped `155 Hz` chest + `550–1000 Hz` throat ringing** instead of bare 30–90 Hz thumps!
  3. **2nd-order (`+12 dB/oct`) chest-wall radiation HPF at `135 Hz`** on `psac` (`sk_gain: 0.68 → 0.30`) + 2nd-order `95 Hz` output HPF (and remove fake `sub_y`).
  4. **Fix the `0.308s` click burst** by smoothing the `fry_gap` onset ramp and removing the discontinuous `z_port` switch.
- **Acceptance targets:** `sub_20_120 <= 25%` (down from `82.7%`!), **`chest_120_400 = 55–78%`** (up from `13.8%`!), `core_400_1800 = 6–18%`, `fry_pulse_rate = 25–34 Hz`, `fry_jitter_cv = 0.12–0.22`, `mod_tonality <= 12.0`, `d2K <= 12.0`, `clicks <= 2`, `active_rms = -15.0 to -11.5 dBFS`, `third_oct_mae_db <= 5.0 dB`.

#### 5. `human_singing_3d.wav`
- **Root fixes:**
  1. **Add a real 3D articulable tongue body + lip protrusion to `human_anatomy_3d.wgsl`!** Parameterize by `(tongue_front, tongue_height, jaw, lip_round)` (or bake 4 canonical 3D vowel poses `/a/, /i/, /o/, /u/` at **`dx = 4.5 mm`**, `64×64×80`, `ir_steps = 3072` = `32 ms`, `S = 0.44` at `120 kHz` or `dx = 5.0 mm` at `96 kHz` `S = 0.71` → use `dx = 6.2 mm`? No, **`dx = 4.5 mm` at `144 kHz`** gives `S = 0.529 < 0.577`, 3× sharper palatal/nasal resolution, and still runs in `< 10 s` on CPU!).
     - `/a/`: low back tongue constricting lower pharynx (`r ≈ 8 mm`), wide open oral/lip horn (`r ≈ 24 mm`) → `F1 ≈ 700 Hz, F2 ≈ 1150 Hz`.
     - `/i/`: high front palatal tongue ellipsoid (`c = [0, 0.015, 0.025]`) pinching oral cavity to `r ≈ 5–6 mm` while widening pharynx (`r ≈ 20 mm`) → `F1 ≈ 300 Hz, F2 ≈ 2200 Hz`.
     - `/o/`: mid-back tongue bulge + protruded rounded lips (`r ≈ 9 mm`, length `+18 mm`) → `F1 ≈ 450 Hz, F2 ≈ 800 Hz`.
  2. **Add an epilaryngeal tube constriction** (`L ≈ 2.8 cm`, `r ≈ 6–7 mm` right above the glottis) to physically generate the **2.7–3.2 kHz singer's formant** (`pres_1800_4500: 0.95% → 4–10%`)!
  3. **Humanize the singing source:** Self-oscillating 2-mass folds (or LF with organic vibrato onset delay `0.25s`, jittered rate `5.2 ± 0.4 Hz`, breathy micro-aspiration `0.02`, subtle pitch scoop into notes), routed into `Space` concert-hall early reflections (`corr <= 0.90`).
- **Acceptance targets:** Intelligible `/a/ → /i/ → /o/` by ear; LPC `F1(/a/) = 600–800 Hz`, `F2(/i/) = 1900–2500 Hz`, `F2(/o/) = 700–1000 Hz`, `F2(/i/) - F2(/o/) >= 900 Hz`, `pres_1800_4500 = 3.5–12%`, `HNR = 10–18 dB`, `clicks = 0`, `stereo_corr <= 0.92`.

#### 6. `volcano_caldera_3d.wav`
- **Root fixes:**
  1. **DELETE the `0.48 * vol_direct` bypass (`audio_loft_3d.rs:1567–1574`)!** Nothing bypasses the 3D acoustic propagation + atmospheric distance filter!
  2. **Physically split interior-conduit vs exterior-caldera sources:**
     - **Conduit interior (`Volcano` Euler gas-slug shocks + magma bubbles + vent jet):** feed into the 3D FDTD crater/caldera model (rescaled to **`dx = 0.12 m`** on `60×56×84` = **`7.2 × 6.7 × 10.1 m` real crater mouth**, running at `16 kHz` FDTD for `120 ms` = `1920` steps — capturing **true 3D crater-rim diffraction & low-frequency `30–600 Hz` standing waves**, upsampled to 48 kHz!).
     - **Exterior surface events (tephra impacts, incandescent crust snaps, supersonic shear plume):** propagate through a **physical distance + ISO 9613 atmospheric air-absorption filter** (2-pole low-pass at `~1.4–1.8 kHz` for `150 m` observer distance, `-12 dB` snap gain relative to seismic blasts, with `10–25 ms` geometric propagation spread across the crater rim) and feed into `loft_audio::room(Voice::VolcanoBlast)` canyon reflections!
  3. **Keep downward-only `linked_knee` (`L5`),** preserving the dramatic `>= 8 dB` 5-second decrescendo and `sub_20_120 = 55–68%`.
- **Acceptance targets:** **ZERO close-mic bubble-wrap snaps by ear**; `2–8 kHz` deltas vs Stromboli reduced from `+20..+48 dB` down to `±10 dB`; `third_oct_mae_db (31.5–4000 Hz) <= 5.5 dB`; `d2_kurtosis <= 18.0`; `max_slew_dx <= 0.16`; `clicks_10sigma <= 15`; `sub_20_120 = 52–68%`; `chest_120_400 = 22–35%`; `decrescendo_db >= 7.5 dB`; `active_rms = -15.5 to -12.0 dBFS`.
