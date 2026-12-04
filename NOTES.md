# Obsidian chamber · physical audio study

## 2026-12-04 06:29 UTC · Score the actual picture

Wave 1 retained five clear beats and a frequency-dependent decay, but the owner heard a synthetic dry voice and a flat chamber. Its chest score (frames 132, 141, 150) leads the finished picture. Revision 735955cc of the acting score lands at 136, 145, 153. At 48 kHz and 24 fps those are source samples 272000, 290000, 306000. Expect the direct arrivals within one picture frame, after air travel. The opening is a held, breathing approach handoff. Use quieter alternating stone loads there, two firm landings on the pivot, and reserve the loudest contact accents for the chest.

### Direction before synthesis

Use the sculpt's rib-plate dimensions, finite force pulses, and the pressure coupling between two self-excited folds and a bidirectional, variable-area airway. The jaw follows the shot's 3.77–4.14 s opening and 4.91–5.40 s closure. A brief catch of breath and two unequal exhalation surges should be visible in the waveform. Predict changing harmonic bands during opening, broadband release, an audible low chest mode after each strike, and a discrete near-wall return preceding a dark, dense decay. Use air travel at 343 m/s and rock impedance at 5800 m/s. A shared gain should keep the two program exports below 0.92 true peak and retain 7–16 dB of active crest. Check the isolated IR both as a raw transfer and driven by finite-band sound.

Adding layers to the old phase-driven pulse train would retain its repetitive closure. Using pan pots and one global reverb send would give the mouth, ground and chest the same room. Instead, predict and measure source-specific path lengths and let the same anatomical dimensions shape excitation and radiation. Render one offline 384000-sample shot on CPU. No Loft GPU capture is needed for a video-stream copy.

### Source observations

The 2026-11-29 car audit caught a Nyquist oscillation hidden by downsampling, repeated impacts on stale snapshots, dry/wet latency combing, and ear-wise saturation that collapsed lateral cues. Preserve source state across the shot, bound feedback, consume contacts once, and use one stereo gain. Keep direct listening and numerical evidence separately identifiable.

## 2026-12-04 06:38 UTC · Move the vocal edge down into the throat

First render (b4e86677). The spectrum shows two distinct surges, three separated chest transients, and the high-frequency room decay falling away before the bass. The first mouth reflection arrives at 25.88 ms, 4.13 ms behind direct sound. The three wet chest peaks are 24.31, 24.67 and 24.65 ms after their contact frames. Stream-copy verification and the decoded audio correlation both place the movie on the correct clock.

The master missed active crest at 16.15 dB and had a 0.48 FS sample step at 3.990 s, in the voice. On the dry crest, only 2% of the energy at 3.95–4.20 s lies in 500–1800 Hz, while 24% is above 1800 Hz. The mouth radiation differentiator puts a sandpapery upper band above a dark fundamental. The spectrogram confirms the hole. A lower master fader would leave the spectral problem intact.

Before the second render, reduce the high-frequency jet bandwidth and place more of the radiation derivative in the moving middle formants. Change the constriction to make abrupt, incomplete closures with a wetter, rougher source. Give a larger fraction of impact momentum to the leading hard patch to distinguish the rind from the compliant joint. Predict active crest below 14 dB, no steps above 0.35, and more middle-band energy through the open jaw. Retain the timing and room geometry for a fair comparison.

## 2026-12-04 06:46 UTC · Limit emitted pressure at the mouth

Second render (3dbc1f89). The narrower jet eliminated the high steps (0.174 master), and inspection of the second spectrogram shows the missing midrange filled in. The prediction for crest was wrong. Moving energy into the formants made infrequent closures much stronger: active crest rose to 17.53 dB wet and 18.33 dB dry. In blind YAMNet windows the second surge of the master ranks roar/roaring animal high, but one sustained window still resembles a motor. Wave 1's corresponding windows favored motorcycles. The classification is an audition aid and gives no species sign-off.

Before the next render, keep the stronger middle formants but bound the differentiated lip pressure smoothly inside the oversampled source. Test a knee at roughly twice the sustained mouth RMS. This should retain two distinct breaths, preserve room direction and bring the active dry crest near 8–11 dB. Keep the master uncompressed so geometry can still change the pressure at either microphone. Add measured band-decay and contact-frame checks to the file audit; retain raw whole-file crest on all outputs.
