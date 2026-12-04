# Obsidian audio v3 · isolated study

## 2026-12-04 08:51 UTC · source, room and picture

The owner heard a hollow 142 Hz chest strike and a closed-throat growl in Wave 1.5. Use the archived Study 03 acting picture (192 frames at 24 fps) as the timing reference. Keep its contacts, sculpt rows, stereo receiver, image sources and common gain. The simultaneous camera study has its own motion score.

**Prediction.** A short aperiodic ground impulse underneath a hard asperity fracture and several independently damped mineral modes above 700 Hz should remove the chest pitch while keeping individual chest hits on frames 136, 145 and 153. Compare 120–165 Hz energy in the first 140 ms of each received chest hit against v2. A jaw-driven bank of broad resonators excited by irregular glottal closures, ventricular modulation and a pressure-driven turbulent jet should concentrate roar energy in 400–2800 Hz. Predict at least +6 dB versus 30–180 Hz in the sustained master roar, with a rising pitch crest and descending release. Bring up low airflow during the pre-roar pivot. Preserve the 0-sample mux offset and the anti-blowout limits on the reopened master and decoded AAC.

A notch at 142 Hz would leave the synthesized vault intact. Boosting mids on the v2 master would brighten the feet and room along with the mouth. Change the two emitters upstream. Use CPU H.264 transcode of the existing picture and keep its original cadence.

## 2026-12-04 08:51 UTC · waveform to Loft

Measure per-channel band energy on the WAV sample clock. Compute 96 envelope rows per second and pool each consecutive group of four onto its picture frame. Follow bass energy for seam reach, formant level for emission, and coincidence of low and high onsets for impact shake. Normalize once on the 96 Hz timeline. Predict 768 simulation rows, 192 picture rows, three separable chest attacks, and distinct inhale/roar responses. Export 16-byte rows through the existing table-upload ABI and run a minimal scene that reads a clock-selected row. Authored animation envelopes would hide broken sound-to-picture coupling. No Rust changes.

Score after render, playback, graph sampling and mux decode.

## 2026-12-04 08:58 UTC · verify the imported clock at the file boundary

The public module and consumer both passed the prebuilt checker. The 44.1 kHz opposite-polarity bass fixture retained 0.988 rumble and 0.008 roar at tick 40. A 120 ms silence retained its partial final frame. FFmpeg's streaming resampler buffered away a valid one-sample 8 kHz WAV. Decode at the native rate, then use finite-length polyphase resampling with an explicit rational ratio. Predict one silent row at each rate and the exact native duration for that file. A minimum-duration restriction would discard a real input. The archived v2 master measures +4.59 dB of formants over rumble during 3.94–5.04 s. Its 120–165 Hz chest energy fractions are 13.77%, 9.00% and 14.51%.

The one-sample file now produces one all-zero row on both clocks and reports 0.000125 s. The opposite-polarity stereo bass and 1.2 kHz mono tone probes separated their intended lanes. The 1.2 kHz fixture gave 1.000 roar and 0.002 rumble at tick 40. Both Python entry points pass the repository Ruff configuration.

For integration, import `sample_audio` from `stdlib::audio::signal`. Call `sample_audio(192,24)` for this shot (or `sample_audio(768,96)` on the simulation clock), then upload `.rates["24"]` (or `.rates["96"]`) from the JSON to `POST /table`. The published one-row table is `CurrentAudio`. Its four f32 lanes are seam reach, roar peak, impact shock, and padding. The minimal consumer is `scenes/audio_signal/main.loft`.

## 2026-12-04 09:48 UTC · leave crest margin for the dry stem and AAC

The first render put 84.80% of sustained roar energy in the target band, +10.94 dB over rumble. Chest energy around the bongo pitch fell to 0.95%, 0.51% and 0.25% in the three receiving windows. The three master peaks arrived 25.58, 21.96 and 22.98 ms after emission. GPU calibration matched all 21 sRGB channel readings exactly, including silence at frame 192. Core Audio playback of the delivered sources and AAC decode was initiated. The host chat audio interface cannot hear the playback device.

The room and active-performance checks passed. Whole-file crest narrowly failed on dry (16.15 dB) and AAC (16.04 dB). Preserve the first mix in attempts/e63d0f43. Reduce the existing linked lookahead target from 4.75 to 3.9 times source RMS for v3. That should trim another fraction of a dB off the largest peaks as the shot RMS falls, keeping the whole-file crest below 16 dB and all chest arrivals inside their picture frames. A constant volume change leaves crest unchanged. Keep the same physical sources and the same QA thresholds.

## 2026-12-04 10:00 UTC · second render, on the delivered files

The tighter shared ride brought dry / master / AAC whole-file crests to 15.82 / 15.57 / 15.59 dB. All objective gates passed. The reopened master is 384000 stereo sample frames, −16.67 LUFS, −6.20 dBTP, with an active crest of 10.44 dB. AAC correlation and lag are in audio_qa_v3.json. The H.264/yuv420p stream has 192 frames at 24 fps. The 48 kHz stereo AAC starts at zero, and the MP4 moov precedes mdat (bytes 32 and 6976).

I inspected the delivered WebP. The turquoise reach trace crests on the inhale near 3.7 s. The orange emission jumps near 3.8 s and falls steeply after 5.3 s, with a small response to later breath and clacks. The lower lane rests during the sustained call and gives three distinct strikes on frames 136, 145 and 153 (1.000, 0.839 and 0.541). The 24 Hz dots retain the brief contact maxima. The independent extraction produced byte-identical JSON. There are 768/192 rows at 96/24 Hz.

The final chest windows contain 1.02%, 0.60% and 0.28% energy at 120–165 Hz. In the same windows, 86–92% lies at 20–100 Hz, with 4–6% at 1–8.1 kHz. Mid-roar formants retain an approximately 10.94 dB lead over rumble. The source pitch medians at attack, climax and release are 111, 174 and 69 Hz. These measurements describe the waveform. Judging the apparent animal and stone calls for listening evidence.

Playback completed through macOS afplay/Core Audio at monitor gain 0.55. Played the exact stereo master and dry WAV, the room impulse at 0.40, an equal-weight mono fold and the decoded AAC. Chat does not return sound from the speakers. Direct waveform machine listening is recorded separately from human approval.

## 2026-12-04 10:01 UTC · shorten the ringing edges and expose irregular closure

A blind CoNeTTE audition of the passing master and decoded AAC called the mouth crop a loud roar. It described the dry mouth as howling wind, the wet chest hits as hammering metal, and the dry rhythm as a drum. The whole recording suggested a workshop. That is a perceptual limitation even with the 142 Hz energy removed. Preserve this passing mix and its audition in attempts/9dceb270.

Try a crushed, lower-mid fracture body underneath the bright crack, with separate microfractures during the first 30 ms. Shorten the high shear modes so successive facets die into grit. Keep the low displacement path and impact times. Predict a broader break across roughly 230–1350 Hz, less metallic persistence and the same three readable contacts. For the airway, shift some continuous jet into short, asymmetric closures modulated by the secondary fold; concentrate the turbulent component inside open pulses. Predict more audible pitch and less wind while retaining a positive formant lead, an abrupt onset, and the down-sweep. Turning the whole mix down again cannot change either material identity. Compare blind mouth/chest crops and preserve the better clearance and perceptual result.

## 2026-12-04 10:10 UTC · selected 9892da2e

The revised master and independently decoded movie both produced the blind mouth caption “a large animal is growling and roaring loudly”. The dry mouth also registered as a large animal. The stronger closure and falling pitch now carry through the cavern. YAMNet still favors vehicle classes in two sustained windows. The chest crops read as hard hammer blows on wood in the room and as rhythmic drum knocks when dry. Specific stone identity remains a human listening judgment. The first cut had more glass/clink classifications but its long ringing edges read as metalwork. I selected the shorter fracture and stronger animal read. All three cuts and the passing predecessor are identifiable in the archive history.

Compared with Wave 1.5, the three 120–165 Hz chest fractions fell from 13.77 / 9.00 / 14.51% to 1.16 / 0.52 / 0.85%. The selected chest windows carry 71–78% seismic energy at 20–100 Hz and 6.8–8.5% at 1–8.1 kHz. The three received peaks are 36.40 / 21.98 / 36.15 ms after the authored contacts, within their picture frames. The target formants contain 88.12% of sustained roar power, +11.14 dB over the 30–180 Hz band. The mouth's direct and first reflected arrivals are 21.75 and 25.88 ms. The room's low / middle / high T60 estimates are 1.96 / 1.30 / 0.79 s.

I opened the selected WebP. The rising bass forms its clearest crest before jaw opening. The orange light envelope holds through the vocal climax, with a small secondary rise just before release. The violet lane returns to baseline between chest hits. Median reach/roar values are 0.849/0.293 during the 3.25–3.75 s inhale and 0.350/0.929 during the 4–5 s roar. The three chest-frame shocks are 1.000 / 0.741 / 0.455. The finite shot produces 768 simulation and 192 picture rows; a second extraction matched byte for byte. The selected WAV and movie use the earlier eight-second Study 03 acting plate as their timing source.

Direct playback of the selected stereo WAV, dry WAV, IR, mono fold and movie decode completed through Core Audio. I also played the archived master by filename and isolated the driven return. Machine captions use the actual audio and are saved in listening_captions.json. Event-classification windows are in listening_windows.txt. No human listener has scored this cut.

Selected master / dry / decoded AAC all pass the objective gates. Master true peak is 0.6332, integrated loudness −14.85 LUFS, active/whole crest 9.94/15.27 dB and stereo correlation 0.895. The decoded AAC peaks at 0.6406 with 0.999924 master correlation and zero samples of lag. The H.264/yuv420p + stereo AAC preview has 192 frames and its moov atom begins at byte 32. Both native Loft checks and Ruff pass. The optional grammar harness accepts the edited sources, then stops at the unchanged 1400-token author card against its strict under-1400 ceiling. No Cargo build was run. Both base-to-head and worktree diffs under crates are empty.

The final GPU probe uploaded the selected WAV's 192-row packet (3072 bytes). RGB readback matched the expected sRGB8 encoding exactly at frames 0, 81, 107, 136, 145, 153 and the silent end frame 192. Every render call supplied audit_hdr=0; the minimal consumer has no HDR audit parameter, which the server reported and ignored. Probe images were lossless PNGs. The archive records the waveform SHA-256 with its GPU readback.
