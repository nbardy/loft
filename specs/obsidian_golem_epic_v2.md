# Loft Hero Brief v2 — Epic Obsidian-Granite Monolith Golem, Dual-Signal Sound-Driven Compute Graph, Gorilla Arm-Vault Cinematography & Volume-Carved Cedar Trees

**Target Branch:** `hero/continuum-v1` (merged Wave 1.5 winners at `a1bbfa6d`, **0 LOC in `crates/`**)
**Hard Architectural Rule:** Zero Rust changes (`crates/` untouched). All materials, volume carving, dual-signal audio-to-GPU bindings, motion solvers, camera choreography, and tree sculpts live in `stdlib/`, `scenes/`, and `tools/`.
**Hard Media Compatibility Rule:** ALL `.mp4` deliverables MUST be encoded with **`libx264 -pix_fmt yuv420p -movflags +faststart`** (and `aac` stereo 48 kHz for muxed audio) so macOS QuickTime and every browser play them cleanly. NEVER encode `.mp4` as AV1.

---

## 1. Visual & Geological Direction (Composite Dark Granite + Volume-Carved Obsidian + Dual-Signal Lava Eyes)
Building directly on our `gold_exemplar` Wave 1.5 wins (`B + H` Volume-Carved Obsidian `a950cdd8` + `Weathered Quarry Granite` `9828fa04` + Gold `study_04` Lava Eye Seams):
- **Composite Geological Hero Material:** Combine real `B + H` volumetric fracture carving (`0–80 mm` recession) with **larger bold fractured obsidian sections/slabs** (including glossy black obsidian veins visibly *leaking/oozing out* of primary cracks) interlaced with **larger structural sections of Dark Weathered Quarry Granite** (interlocking quartz/feldspar/biotite speckle and geological granite-through-obsidian seams).
- **Audio-Driven Lava Eye Seams (`Dual-Signal`):**
  - **Pre-roar look-up (`rumble_signal`, `30–180 Hz`):** As the Golem inhales and tilts his head up before roaring, the **spatial scope/reach** of the glowing orbital lava seams physically grows outward across the basalt brow and cheek fractures.
  - **During the roar (`roar_peak_signal`, `400–2,800 Hz`):** Eye and seam **HDR light magnitude** surges dramatically while blackbody color shifts continuously from **warm molten orange → fierce incandescent volcanic crimson-red** in exact lockstep with the roar's live vocal peak & turbulence grit!

## 2. Reusable `Sound → Dual Signal` Compute-Graph Bridge (`stdlib/audio/signal`)
Make the Loft GPU compute graph depend directly on the rendered sound waveform (`0 LOC in crates/`):
- **Physics Audio v3 (`tools/audio/loft_obsidian_audio_v3.py`):**
  - **Dense Solid Obsidian Impacts (NO hollow bongo!):** Eliminate Wave 1.5's hollow `142 Hz` bongo drum resonance. Solid multi-ton obsidian/basalt impacts must sound like heavy high-density rock-on-rock tectonic **CRACK + brittle glass/mineral shard clack + deep unpitched seismic sub-thump**.
  - **True Open-Mouth Ferocious Roar (NO low closed-throat growl!):** Open the vocal tract wide into a massive lung-tearing **`400–2,800 Hz` brassy/subharmonic roaring blast** with an explosive attack, ferocious mid-roar energy, and dramatic sweeping downward snarl tail in the obsidian cavern.
- **Signal Extraction (`stdlib/audio/signal.{loft,wgsl}` + `tools/audio/extract_signals.py`):**
  - Extract two distinct, normalized, physically grounded acoustic signals at sim/render rate (`96 Hz` / `24 Hz`) directly from `roar_master_v3.wav` into a deterministic GPU buffer (`AudioSignals`):
    1. **`rumble_signal` (`30–180 Hz` seismic & deep pre-roar breath rumble)** → drives **lava seam scope/growth** (plus footfall magma throb).
    2. **`roar_peak_signal` (`400–2,800 Hz` open-mouth roar formant peak + vocal grit)** → drives **lava HDR light magnitude & orange → volcanic red color temperature shift**.
    *(Plus `impact_shock` impulse envelope for brief molten crack flashes & subtle chest-beat camera micro-tremor.)*

## 3. Motion v3 + Cinematic Camera Choreography (`Fast Preview` Polish First)
- **True Gorilla Knuckle-Vault Arm-Hoist Run:** Replace Wave 1.5's side-to-side waddle with authentic gorilla knuckle-locomotion — long powerful arms reach forward, plant firmly on knuckles, and **hoist/vault the heavy ribcage and hips upward and forward through the shoulders** (pendulum arm-vault stride, zero waddle, `0` IK snaps, `< 1 mm` plant drift).
- **Expressive Acting:** Preserve Gemini 4 Neon's expressive facial acting & Disney arcs (hunched inhale anticipation + head tilt look-up as lava seams grow, gaping jaw-drop roar, curved Bezier overswing two-fisted chest beats with opposite counterbalance arm, asymmetrically cocked stone brow in the "what, fight me!" challenge stance) backed by hard rate-clamped Soft-IK.
- **Cinematic Camera Angles, Pans & Timing:**
  - `0.0–2.4 s`: Low-angle dynamic 3/4 tracking shot running alongside the arm-vaulting knuckle-run.
  - `2.4–3.8 s`: Dramatic crane-down & slow push-in as he plants his fists, pivots to face the lens, tilts his head up pre-roar, and his lava seams widen (`rumble_signal`).
  - `3.8–5.4 s`: Tight visceral low-hero push-in on the jaw-drop roar as eyes & seams surge orange → blazing volcanic red (`roar_peak_signal`).
  - `5.4–6.7 s`: Subtle shockwave camera micro-tremor timed to each dense-stone chest beat.
  - `6.7–8.0 s`: Heroic low-angle pull-back & slow drift framing the arms-wide "what, fight me!" challenge stance.

## 4. Volume-Carved Cedar Bark Belongs on Real Sculpted Trees (Off the Golem!)
- Move old-growth Western Red Cedar bark off the stone Monolith Golem and onto **real sculpted old-growth cedar tree trunks, gnarled buttress roots, and cut branch/stump end-grain**.
- Apply our `B + H` Volume-Carved SDF → Recession-Coupled Continuum architecture so **peeling fibrous cedar bark ridges physically break the tree silhouette and cast real self-shadows**, paired with our concentric growth rings on the sawn stump/branch cut!

## 5. Wave 2 — Final Epic Multi-Bounce HDR Atmospheric AAA Bake
Once Wave 1.6 fast previews, audio v3, dual-signal plots, and composite geology pass human review and merge, Wave 2 fuses all winning pillars into an **8.0 s Multi-Bounce HDR Atmospheric AAA Hero Movie** with moody volcanic cavern lighting, dramatic rim light, floating ash/volumetric haze catching the surging orange→red roar radiance, and `libx264 + AAC` muxed audio.
