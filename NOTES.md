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
