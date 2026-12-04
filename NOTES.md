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

## 2026-12-04 06:49 UTC · Finish the delivery dynamics at the scene bus

Third render (eaea10c5). The mouth knee brought dry active crest to 10.09 dB and wet crest to 13.19 dB. The deliberately asymmetric pulses now leave 0.00207 FS DC in the left dry channel, just above the gate. The inspected spectrum retains a low chest band under the grainy midrange. The measured bass/mid/treble T60 estimates are 1.96/1.30/0.79 s. The first sample of the IR matches the geometric arrival and all three chest attacks still peak in their contact frames.

The long held opening pushes whole-shot crest to 19.01 dB dry and 18.59 dB wet. The inherited active-gesture gate passes, but both program files can also meet the owner's range over the full eight seconds. On the actual third-pass PCM, a stereo-linked fader with 5 ms peak blocks and a 4.75× whole-program RMS threshold predicts 15.49 dB dry and 15.13 dB wet, with 9.78/10.24 dB in the open-jaw interval. Apply that one envelope to both programs. It retains movement and source-to-room level relationships. High-pass the radiated lip pressure at 18 Hz after the nonlinear boundary to remove the new DC. Avoid separate ear limiters and leave the raw transfer function linear. Inspect and audition the rerender, including decoded AAC.

## 2026-12-04 06:51 UTC · Hold the gain through the first reflections of each strike

Fourth render (ebe9aa9c) meets every file-level integrity gate, including both whole-program crests (15.65 dB dry, 15.25 dB wet). Visually the three sharp attacks are separated, yet the first-100-ms peaks moved to 45–50 ms after contact. The new 5 ms fader recovers between the direct blow and the near-wall return. This reverses their level order even though the wavefronts themselves remain on time.

Preserve the acoustic ratio during each collision by holding the shared fader constant from impact through the direct flight and three mean free flights (about 95 ms). Ease into and out of the hold over one block. Predict the original 24–25 ms chest peaks will return while crest remains inside 16 dB. Keep the independently measured peak gate.

## 2026-12-04 06:53 UTC · A/B the glottal attack and pivot against the passing cut

Fifth render (53791a7e) passes all program and room checks. The three wet peaks return to 24.42/24.67/24.65 ms. I inspected its diagnostic and preserved the complete passing cut. Native WAV playback plus blind waveform ingestion reveal a remaining timbre ambiguity. CoNeTTE describes an open-mouth growl in the dry file, snoring over surf in the master, and a rhythmic drum in the strike crop. YAMNet hears a strong animal roar in the wet 4.32 s window (0.91), but favors a vehicle at 3.84 s and surf at the pivot. These are two model perspectives, not listener approval.

Try one perceptual comparison. Replace the long wash during the pivot with small loading and unloading asperities as a knuckle slips on stone. At the onset, the accelerating nearly periodic glottis can suggest a motor. Let it catch and break on a heavier false fold, with an early descending attack and an air jet strongest during partial closure. Preserve the late exhale, geometry, gain policy and exact strike score. Predict the pivot will lose the surf read and the first vocal window will gain a rough onset. Retain the existing passing cut if the comparison loses intelligibility or misses gates.

## 2026-12-04 06:55 UTC · Select the animal read and verify the archive

Selected 590e57dd. The blind caption of the dry WAV describes an open-mouth growl. For both the master and the independently decoded movie, the same local captioner now describes an animal growling. On the isolated 3.6–5.4 s movie-time window it describes a large animal roaring loudly. The unchanged IR is quiet at transfer gain; its level-matched audition reads as a succession of distant sharp reports. Its first reflection arrives at sample 1242, and the low/mid/high-band T60 estimates from the −5 to −25 dB slopes are 1.96/1.30/0.79 s. In the contact crop the three hollow drum-like blows remain distinct. The aperture and softer upper band still leave an engine-like association in one early classifier window; the torso strikes are quite regular. Species identification and owner preference remain open.

Inspected every generated WebP at each render. On the selected sheet, the discrete pivot shifts replace the continuous bright patch after 2.4 s. The descending vocal attack begins near the mouth opening; three vertical transients follow the two exhalation surges. The low band survives into the open stance. The raw impulse trace is sparse, so its full-file crest is 36.61 dB. Driven by the dry gesture its crest is 13.83 dB. Whole-shot crest is 15.53 dB on master, 15.78 dB dry and 15.63 dB after AAC decode. All channel means, peaks and flat-top counts pass.

Audition method: decoded every file locally. Played the stereo WAVs through Core Audio, checked a mono fold-down and played the mux. CoNeTTE consumed the actual WAV/movie waveforms, including the isolated and level-matched IR, full shot, roar and chest crop. YAMNet provided an independent sequence of 0.96 s sound-event windows. These are machine listening observations; no human audition or species identification is implied. The archive preserves their outputs alongside the earlier cuts.

Before handoff, rerender the selected source independently and compare all six artifacts byte for byte, verify the changed-file boundary and record the repository static check. The source video is a 192-frame AV1 stream copy. Decoded master correlation is 0.999795, with zero samples of lag. Expect all three physical peaks in the same frames as the fists and the dry/master files to contain 384000 stereo sample frames each.

### Verification results

A fresh independent render matched all six delivered SHA-256 hashes, including the WebP, JSON and MP4. The final repeat spectrogram was inspected. In a second blind comparison at a matched −19.09 LUFS, the captioner still described the reference as slow snoring; the selected full mix read as an animal growl and the cropped call as a large animal roaring. The model heard no picture and received no animal prompt. Listening evidence is in `listening_captions.json`, `listening_matched.json` and `listening_windows.txt` in the archive.

Two interventions on the selected chest plate checked the physical coupling. Doubling both in-plane dimensions with the same thickness moved the first mode from 142.2 to 35.6 Hz. Doubling the normal impulse at the same patch and seed doubled the entire source response, with zero measured residual. The checked-in script passed Ruff and the sound-direction skill passed its frontmatter validator. The prebuilt Loft checker accepted the original monolith (27 modules). No Loft sources changed and both working-tree and base-to-HEAD diffs under `crates/` are empty.

The source repository's author card is byte-identical to 93ae391b. An independent invocation of its grammar checker reproduced the pre-existing error, 1400 tokens against a strict under-1400 budget. Dependency, GPU-pin and corpus-provenance checks completed before the workspace-wide grammar sweep.

The broad `tools/check.sh static` run reached the repository grammar sweep and exhausted the 10-minute light slot (exit 75). The independent author-card failure above remains reproducible even on a single source. A Cargo build or integration suite was outside this prebuilt, audio-only lane.
