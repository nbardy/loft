---
name: audio-sound-direction
description: Design or audit physics-driven Loft scene audio, including body contacts, creature voices, moving emitters, room responses and synchronized preview mixes.
---

# Audio sound direction

Start from the actual picture and the sound-producing object. Locate the loaded contact, moving aperture, occluding surface and listener in metres. Mark emission and expected arrival on the picture clock. Predict which partials, transients and room cues will change as the body moves. Keep enough isolated output to diagnose the result. The [audio meta-engine design](../../../design_docs/audio_meta_engine.md) explains the producer and listener contracts.

## Objective integrity and anti-blowout QA

Render 48 kHz stereo across quiet motion, onset, sustained load, release and the strongest overlap. Reopen the delivered files. Inspect each channel separately for corruption and DC. Inspect source state before any filtering that could hide instability. Meter the decoded mux as well.

| Measure | Gate |
|---|---|
| Floating samples and physical states | Zero NaNs, infinities and subnormal blowups. Inspect before conversion to integer PCM. |
| True peak | ≤ 0.92 linear full scale. Use ≥4× band-limited oversampling or an independent true-peak meter. |
| Flat tops | Zero runs of three or more consecutive same-polarity samples with magnitude ≥0.975. |
| DC | Absolute mean of each channel <0.002. |
| Steps | Check changes >0.35 full scale on smooth motion. Trace any exception to a deliberate contact or the excitation impulse. |
| Crest | 7–16 dB on the active performance, using peak/RMS on a named window. Report whole-file crest too. A long silent lead or an isolated IR impulse has a different crest by construction. Score the room under driven excitation as well as reporting its raw transfer. |
| Mono compatibility | Pearson L/R correlation ≥+0.2 on the core sound; `1/12`-octave mono-fold cancellation ≤6 dB across 80–4000 Hz. Listen to the fold-down for lost fundamentals or hollow hits. |
| Infrasound | `< 25 Hz` power share ≤2.5% on delivered speaker mixes (zero-phase 32 Hz HPF prevents laptop/desktop cone buzz without shock overshoot). |
| Delivery | Measure integrated LUFS, LRA, automatic 3 s loudness jumps (warn >8 LU) and `--sections` jumps, frame/sample counts and offsets. Compare audible impact attacks with visible contacts. |

Run the unified v2 audit & characterization tool (`tools/audio_qa/audit_audio.py`, see [tools/audio_qa/README.md](../../../tools/audio_qa/README.md)) on every exported WAV and decoded MP4 before audition sign-off:

```bash
# Profile-aware safety + acoustic characterization (general|blast|voice|engine|ambient)
uv run --offline --script tools/audio_qa/audit_audio.py --profile blast --characterize out/takeoff.wav

# Compare against a field reference (style: 30-16000 Hz speaker-safe + lag-aligned) or AAC mux (codec: full-band exact)
uv run --offline --script tools/audio_qa/audit_audio.py --profile blast --ref ref.wav --ref-mode style --characterize take.wav
uv run --offline --script tools/audio_qa/audit_audio.py --ref mix.wav --ref-mode codec film.mp4

# Multi-section loudness/ring audit & multi-stem shared_cavity_mode detection
uv run --offline --script tools/audio_qa/audit_audio.py --sections 0:5,5:12.5,12.8:17.8 film.wav
uv run --offline --script tools/audio_qa/audit_audio.py --profile voice --json stems/*_3d.wav
```

Layer-1 safety failures (nonfinite/stored subnormals, `> -1.0 dBTP`, flat-tops, `|DC| >= 0.002`, isolated clicks, `> 6 dB` `1/12`-oct mono notch, `> 2.5%` `< 25 Hz` infrasound) exit `1` and block delivery; Layer-2 warnings (crest, stationary/tail tones, `> 8 LU` loudness jumps, hot transients, batch `shared_cavity_mode`) guide targeted listening and revision.

## Direct listening audition

Play the actual dry WAV through the entire gesture. Describe what changes in timbre at onset, full load and release. A jaw opening should change the vowel and a loaded joint should sound different from a loose stone. Check for a repeating electronic pitch, gritty high-frequency tearing, static, pumping or a click between control frames.

Audition the isolated IR at a comfortable level, then listen to it driven by the same source. Identify the first discrete reflection and the length, color and placement of the tail. Match the level for dry/wet timbre comparisons, then listen again at delivery gain. Play the whole stereo master, its mono fold-down and the decoded picture mix. Check whether successive impacts stay countable under the returning roar.

Record the playback path, file, time and concrete observation. If the available interface supplies only plots or meters, record the outstanding listening gate. Numerical clearance alone cannot establish that a creature sounds alive. Revise the physical cause of a defect, re-render, and repeat the audition on the exported result.

## Solid stone and movie delivery

A planted basalt knuckle or a strike on solid obsidian couples a short rock fracture and inharmonic mineral clacks to a broadband seismic pulse. Keep hollow drum and Helmholtz cavity resonances out of solid-stone contacts. A stable chest pitch around 142 Hz was audible as a bongo in the owner review. Audition successive isolated strikes and check the decay under the room return.

Encode every MP4 with `-c:v libx264 -pix_fmt yuv420p -movflags +faststart`. Mux stereo `-c:a aac -ar 48000 -ac 2` for picture with sound. AV1 in MP4 is prohibited for Loft delivery. Transcode incoming AV1 footage before handoff and probe the actual output for H.264, pixel format, AAC, presentation length and start time.

## Reference-matched obsidian and gorilla voice

Use the actual rock crumble, ground crash and gorilla call WAVs in the gorilla study pack. Audition the raw recordings and the delivered stems side by side. Compare time-resolved spectrograms with identical frequency and color scales. Measure each channel's squared pressure and sum power across ears before division by full-band power, including frequencies below 20 Hz and above 8 kHz. Record the estimator and time windows.

| Delivered sound | Required energy shares |
|---|---|
| Stone plants and chest strikes | 65–85% at 20–120 Hz and strictly below 3% above 1.8 kHz |
| Gorilla roar | 25–38% at 120–400 Hz, 35–50% at 400–1800 Hz and strictly below 6% above 1.8 kHz |

Replace pitched mineral clacks with a rapidly damped ground displacement, a low-passed fracture front and an irregular cascade of short broadband grains. High-Q plate sinusoids above 300 Hz fail this study. For the voice, excite a moving tract envelope with jittered 40–95 Hz asymmetric glottal closures, unequal subharmonic pulses and turbulent breath. Check rising and falling pulse rate and formant motion on the exported voice. Sustained narrow horizontal buzz lines or a ringing pitched impact require a new audition even when aggregate shares pass.

Score the full-length isolated stems, individual received contacts and voiced interval in the master, and report the entire master's band shares and treble ceiling. Use the same linked gain and clock so stems sum to the master. For roar-only light, pass the two aligned stems to the extractor and verify darkness during the walk and shock at each contact.
