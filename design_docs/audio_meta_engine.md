# A body can be heard from where it is struck

A fist lands on the left middle rib. The shot already knows which two bodies met, where the contact patch lies, when it loaded, which way the surfaces face, and where the camera listens. These quantities should suffice to move the sound when an animator moves the fist, to lower its pitch when a sculptor enlarges the plate, and to change the first echo when a wall moves. This document describes an offline interface for that handoff. The executable example is [the eight-second obsidian study](../tools/audio/loft_obsidian_audio_v2.py).

## What crosses from motion into sound

| Producer | Values at the boundary | Consumer |
|---|---|---|
| Body pose and authored geometry | Stable body ID, rigid transform, local contact and normal, dimensions in metres, shell thickness, cavity neck area and effective length, volume | Transform the radiating point into world space. Compute modal participation at the point of impact and at the radiating surface. |
| Contact solve | Event ID, absolute emission time, normal impulse in N·s, patch duration, material on each side | Integrate a finite force pulse to the supplied impulse. Consume each event once, even if a snapshot is sampled twice. Sustained slip needs tangential speed in m/s and a continuous load. |
| Rig or performance score | Jaw displacement, pressure or effort, closure, continuous trajectories | Move the airway cross-sections, drive phonation and orient the mouth. Ramp control coefficients at audio rate and carry displacement, velocity and traveling waves through frame boundaries. |
| Continuum material | Bulk density, elastic modulus, Poisson ratio, longitudinal sound speed, damping and surface loss by band | Derive impedance and pole frequencies. A crack introduces compliance or leakage. An optical roughness or Fresnel value alone cannot supply these quantities. |
| Enclosure and camera | World-space reflecting boundaries and openings, source and receiver positions, oriented microphone pair, clock | Accumulate delayed direct, reflected and diffuse pressure into stereo. Assign propagation time exactly once per path. |

A future authored `stdlib/audio/` module could give scenes the same forkable body, contact and cavity descriptions as motion. A renderer can consume a baked table of those descriptions offline. Keep the compiler and generic runner independent of the emitter kinds. A live implementation would interpolate timestamped state, deduplicate impulses, preallocate its delay lines and measure callback latency. The study implements the offline equations in Python. It uses the selected slab rows from the Loft sculpt and a transcription of the finished acting score. Pressure, shell thickness, impact impulse and the chamber are sound-direction estimates.

## A source, a body and the space between them

**Contact.** For a finite patch use a half-sine force with area equal to the normal impulse. The short contact excites high modes more efficiently. At a solid interface the normal-incidence energy transmission estimate is `4 Z₁ Z₂/(Z₁+Z₂)²`, with `Z=ρc`. For the effective plate let `D=Eh³/[12(1−ν²)]`. Each simply supported mode has `fₘₙ=(π/2) sqrt(D/ρh) [(m/a)²+(n/b)²]`. Project force onto its sine shape at the contact, integrate the damped response with poles of radius `exp(−πf/(Q fs))`, and project back onto the radiator. Joint compliance supplies a slower body recoil. A chest neck of area A opening onto volume V contributes `c/(2π) sqrt(A/(V L_eff))`. The same pieces can represent a struck gate, a hollow limb, or a loaded floor.

**Phonation.** Airflow supplies negative damping to two coupled, saturating tissue oscillators. The heavier supraglottal fold can close on alternate primary pulses. Positive aperture admits turbulent flow under lung pressure. Lip radiation depends on how abruptly the flow changes. The pharynx, mouth and a side branch carry delayed, bidirectional waves. At each change in area their common pressure is twice the area-weighted mean of incoming pressure waves. Outgoing waves equal junction pressure minus their incoming wave. Closed and open ends reflect with opposite sign. The branching and jaw-dependent constriction move several resonances together. A fixed equalizer would lose that interaction. Check the raw fold trajectory and section feedback before downsampling.

**Propagation.** Both body and room radiate through air at 343 m/s. The rock's wave speed belongs in solid impedance. For each specular path compute full path length, receiver direction, geometrical spreading and the product of the wall amplitude reflection factors. In a box, mirror the source across each wall to obtain paths in three dimensions. Frequency-dependent loss, scattering at rough boundaries and late modal density shape the tail. In a sculpted cave, the same path consumer could accept intersection points from the scene SDF. Use a direct-free return when adding it to a separately propagated dry stem. For coincident stereo, transform incoming directions onto the two mic axes. A headphone renderer could consume the same world positions and calibrated head-related impulse responses.

**Clock and gain.** Place frame f at sample `round(f fs/fps)`. For each receiver, arrival is emission time plus distance divided by air speed. A partitioned real-time convolver must compensate its algorithmic latency on parallel branches. Offline linear convolution has sample-zero origin. Keep opposing sources separate until spatialization and retain one common gain across ears and program comparisons. A short fault can disappear after filtering or resampling. Inspect input, internal state, rendered PCM and decoded delivery audio.

## Decisions harvested from loft_audio_core

The donor is `car_self_driving/projects/loft_audio_core` at workspace revision `1725dacc`. These are design transfers. The executable study is independent of the donor binary.

| Donor source | Transfer into Loft |
|---|---|
| `src/audio_dsp.rs`, ModalImpactBank and the linked dynamics path | Excite a decaying bank with one physical event. Preserve inter-channel differences when setting headroom. |
| `src/engine_thermo.rs`, intake/exhaust propagation and PipeWallRadiator | Carry pressure and reflection through a connected duct. Radiate through structural and air paths with different resonances. |
| `src/cockpit_acoustics.rs`, `src/tire_acoustics.rs` | Split structure-borne transfer from air transmission. Evaluate near-wall image positions from geometry. |
| `src/stem_bus.rs`, `spatial_hrtf.rs`, `timing_ledger.rs` | Keep world pose, projection into listener space, and time of flight attached to each source. Record emission sample and observed arrival. |
| `ENGINE_SOUND_SPECS.md`, `examples/audition_new_voices.rs` | Audition transitions under load and the worst simultaneous mix. Compare dry and enclosed perspectives at matched gain. |
| `key_learnings/audio_vr_rig.md` and the November 29 audit, tracks 01–04 | Check hidden oscillation before downsampling, starting impulses after seeks, mono cancellation, unit conversions and latency counted twice. |

## Score the implementation

Double a plate's long dimension while keeping thickness fixed and the long-axis term in its modal frequency falls by four. Increase cavity volume fourfold and its Helmholtz frequency halves. Move the receiver one metre along a direct ray and its arrival shifts about 140 samples at 48 kHz. With a fixed seed, changing one impulse should leave its source stem identical before impact. Shot-wide gain calibration can change preceding samples in the mastered export. These interventions isolate what the listener is hearing.

For the study, render dry, chamber return and master, reopen every export, check objective integrity, audition each at a known level, and decode the mux. The [sound-direction skill](../.agents/skills/audio-sound-direction/SKILL.md) defines the listening and headroom gates. The rollout notes record observed results and limitations.

### Reproduce the acting preview

From the Loft checkout, pass the Study 03 acting preview as the picture. The script reads the six bind-sculpt rows, emits the 48 kHz dry and chamber mix, measures the reopened WAVs and the AAC decode, and verifies the copied AV1 payload. Each output channel uses 24 significant bits in a signed PCM32 WAV container. FFmpeg, ffprobe and uv must be on PATH.

```sh
agent-build --sim --cpu-cores 1 -- env OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 \
  uv run --script tools/audio/loft_obsidian_audio_v2.py \
  --out renders --picture /path/to/study_03_turn_roar_chestbeat_stance/renders/acting_preview.mp4
```

The IR WAV is the reflection-only transfer from the mouth to the camera at native convolution gain. Each stone location has its own transfer. Reconstructing the full room requires those individual sends. The dry WAV includes direct air travel and the same final linked gain envelope used on the master. Contact impulses and the room dimensions are authored estimates. The ear can judge their plausibility from the three distinct arrivals and the sound that hangs in the open stance.

### Drive a Loft scene from a recorded performance

The v3 study keeps the v2 spatial mixer and picture score. The contact source uses a single ground displacement, a fracture front and damped shear modes from the sculpt dimensions. The mouth source uses alternating glottal closures and turbulent flow to excite three jaw-dependent resonators. Both feed the room before mastering. Use the same `--out` and `--picture` arguments with `tools/audio/loft_obsidian_audio_v3.py` for the H.264/AAC edition.

Extract the **delivered master** so the controls include direct travel, reflections and mastering. The extractor accepts mono or multichannel WAVs and measures energy across channels. At 96 Hz it follows the 30–180 Hz pressure, a 400–2800 Hz RMS/peak blend and coincident high-frequency fracture and bass onsets. Each 24 Hz row averages four reach samples and retains the maxima of the light and shock lanes. The last frame uses its available samples. Row zero covers the interval beginning at sample zero. These are offline, frame-integrated controls.

```sh
uv run --script tools/audio/extract_signals.py renders/roar_master_v3.wav --out renders --plot
jq '.rates["24"]' renders/audio_signals.json | curl -fsS http://127.0.0.1:7742/table -d @-
```

Serve [the minimal consumer](../scenes/audio_signal/main.loft) for that upload. In another scene, import `sample_audio` from `stdlib::audio::signal` and call `sample_audio(row_count, hz)` before passes that read `CurrentAudio`. Match the capacity and rate to the uploaded packet. Each row is four little-endian f32 words in the order rumble, roar peak, impact shock, padding. The current row is zero outside the score. Use rumble for spatial reach, roar for emission and tint, and shock for a short displacement. The consumer's top strip encodes all three lanes for comparison with the JSON.
