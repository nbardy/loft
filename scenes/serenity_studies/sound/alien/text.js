// The page's words (page.js). Numbers quoted here are from measure.json, mixes.json and rows.json of the bake of
// 19 Dec 2026; page.js prints the tables from the files themselves.
module.exports = {
  intro: `The first six seconds of the film with a second voice for the engine: one with no fire in it. The quartz ring is the one you chose (crystal and bright). Only what roars under it changes. Nothing here burns and no engine has a noise generator: every sample is a sum of sinusoids whose sizes, phases and instants are read from the swarm's own tables (flashes, ignition rings, clock phases, glass strikes), so the sound follows the swarm whatever it does.</p>
<p>The machine is a magnetic bottle of charged embers. Its field is weakest on the axis, rises toward the glass and grows as the flashes charge the vessel. The hull feels the embers through the bottle's windings, and its keel and frame (38, 48, 69, 92 and 113 Hz, the film's own) ring. One note runs through all of it: 43 Hz times the field. It is 43 Hz at the start, 48 Hz as the second ring lands and 51 Hz at six seconds: an engine spinning up.</p>
<p>Each roar is as loud under a shell as the fire roar is under that shell, and every mix has the film's loudness, so compare by ear and not by the volume knob. I cannot hear any of this. What each engine is, what its spectrogram should show and what it might be mistaken for were written before the first bake (<code>scenes/serenity_studies/sound/alien/PREDICTIONS.md</code>); how each landed is under it.`,

  fire: `The roar as it stands in the opening: band noise from 22 to 140 Hz into the bulb's air and the hull, more at 120 to 400 Hz from the jets and at 100 to 1,500 Hz on the glass, silent until fifteen embers' light burn together, plus a pressure pulse at each ignition. "Alone" is the opening's stem less the glass struck by the same embers. 91 % of its energy is below 60 Hz, and a speaker with nothing below 150 Hz keeps −16.6 dB of it. The two mixes are the main page's <code>use2-crystal</code> and <code>use2-bright</code> baked for the whole cue (the first 6.5 s are the same bytes): the two shells you chose, with strikes at the swarm's own speeds. They fail one film meter, <code>throat_crest</code> (18.5 dB against a gate of 16), as they do on the main page.`,

  engines: {
    bottle: {
      tag: 'every flash rings its ember',
      physics: `Each ember circles the field line it sits on. The rate is the engine's note on the axis and climbs to six and a half times the note at the glass, through 24 shells of the chamber. A flash is a discharge: it kicks its ember's circling by the flash's own energy. Kicked at random, the embers add as powers: a bed of soft low pips from 43 to 330 Hz, a rumble with a fire's band and none of its hiss. Kicked on the same tick they start in step and add as amplitudes: N, not the square root of N. When the pilot lights the 190 embers on the axis at 3.93 s, all of them on the bottom rungs, that is one blow at 47 to 90 Hz. It roars louder as the swarm locks because the clock flashes bunch: 100 of them in 40 ms at 5.44 s.`,
      risk: `Of the four this is the nearest to the fire. 2,574 kicks in six seconds are, statistically, a noise, and it may read as the same rumble with the top cut off at 330 Hz. Between blows it may be a distant drum roll, or rain on a tank. The blow has spread across its rungs within 30 ms and is gone in 0.3 s: it may read as a kick drum.`,
      score: `The first bake hit the predicted bands for the wrong reason: a fifth of the embers were clamped onto the top rung, which sang at 280 to 333 Hz straight through the glass's lowest modes. The field profile was redrawn without a clamp. Predicted then 51 / 30 / 19 %, measured 37.5 / 38.6 / 23.9 %: the sketch left out that the field lifts the bottom rungs over 60 Hz. Blow over the first 750 ms: 14.8 dB (15). The 768 Hz comb of its time slots is at −62 dB after jittering them (−41 dB before).`,
    },
    dive: {
      tag: 'the laser boom',
      physics: `The embers the pilot lights are a bubble inside the bottle, and the ignition ring is its wall. A bubble's breathing rate falls as it grows: here five times the note when the wall is 59 mm out, and the note itself when the wall reaches the glass. The pilot's blow starts it. Every ember the ring lights afterwards adds its energy in step with the oscillation that lit it (stimulated emission, the one honest use of the word laser on this page), so it grows as it falls: from 42 to 67 between 3.94 and 4.3 s. A bubble is sharp at its collapse, which gives five harmonics. You should hear a hook: 239 Hz falling through 96 Hz in 160 ms and flattening onto 48 Hz at 4.4 s, as the embers strike the glass, then ringing there for two seconds.`,
      risk: `A slowed-down cartoon laser, or a tom with a pitch bend. After it lands it is a buzz at 48 Hz that may read as a mains transformer. It is two events in six seconds and silent in between: alone it is a hit, not an engine, and alone under a shell it fails the film's crest gate at 3 to 6 s (16.1 and 17.3 dB against 16).`,
      score: `Hit to the decimal: predicted 51 / 31 / 16 / 1.4 % and −8.7 dB on a laptop, measured 51.3 / 31.2 / 16.1 / 1.4 % and −8.7 dB. Its strongest line reads 221, 165, 97, 70, 54 and 48 Hz at 3.96, 4.0, 4.1, 4.2, 4.3 and 4.5 s. Digital silence before 0.79 s.`,
    },
    horn: {
      tag: 'the swarm bunches',
      physics: `Take the dial of the embers' clocks as a ring. An ember's clock phase is its place on the ring, and the field carries the ring round at the engine's note. Each ember passes the pickup winding once a turn and induces one pulse. Scattered clocks give a faint buzz: on every harmonic the pulses cancel down to the square root of N. Clocks that have pulled into step are a bunch, and a bunch adds up to N on every harmonic up to one over its width. That is coherent radiation, the N-squared law of a bunched beam or a free-electron laser, and it makes harmonic m of the note exactly N times the swarm's m-th order parameter. Loudness is lock, and brightness is how tight the lock is. It climbs 25 dB in the six seconds, dips where the clusters drift apart (3.25 and 5.0 s), and its eight harmonics flare as they cross the hull's modes.`,
      risk: `A regular pulse at 43 to 51 Hz is also what a large diesel at idle makes. If it reads as a motor, the fire has only been swapped for a piston. It may also read as a didgeridoo, or as a synthesiser's sawtooth. It lands no blow: at the ring it is 4.6 dB over the gap before it.`,
      score: `Hit to the decimal: predicted 43 / 33 / 24 / 0 % and −8.5 dB, measured 42.8 / 33.3 / 23.9 / 0.0 % and −8.5 dB. Rise over the six seconds 24.6 dB (25). The note reads 43.0, 44.9, 47.4 and 50.2 Hz at 0.5, 2.0, 4.25 and 5.75 s (43.3, 44.5, 47.7, 50.5). Nothing above 1 kHz within 87 dB.`,
    },
    beat: {
      tag: 'the glass you chose shakes the hull',
      physics: `No new source at all. Sound in a wall presses on it in proportion to its intensity. Where two modes of the struck shell sound together, that pressure pattern sweeps round the vessel at the difference of their frequencies and pushes the mount sideways. The crystal shell's low modes are at 290, 327, 336, 432 and 488 Hz; their differences are 47, 96, 105, 152 and 161 Hz; the keel and frame are at 48 and 92 Hz. The push is the square of the ring, so twice the strikes in step is four times the push: it is a bloom of about a second after each wave of strikes, 28 dB up at the second ring. It is the only engine whose sound changes with the glass you pick, because it is the glass.`,
      risk: `A hum that swells and dies after each wave, with no attack of its own: it may read as the glass feeding back, or as pressure in the ears. Under the bright shell its lines are many and close (33 to 62 Hz) and it is nearer a rumble. Alone under a shell it fails one crest gate (crystal: 16.3 dB at 6 to 9 s; bright: 17.4 dB at 3 to 6 s; the gate is 16).`,
      score: `Missed twice. I predicted a steady hum, "within 10 dB at 5.5 s": it is 22 dB down by then, because a ring of T60 3 to 7 s falls 9 to 20 dB a second and its square falls twice as fast. And I predicted lines at 37, 46 and 96 Hz: the six strongest are 46.7, 96.0, 105.3, 161.3, 152.0 and 91.3 Hz, because six sample points on the rim do not isolate neighbouring modes. After a steeper low-pass: 61 / 23 / 15 / 0.0 %, −8.8 dB on a laptop, nothing above 1 kHz within 67 dB.`,
    },
    dragon: {
      tag: 'the pick: horn for the breath, dive for the blow, bottle for the grain',
      physics: `The three bottle engines on one note, with two things added from the swarm's light. <b>Flare:</b> a lit ember's pulse on the pickup is stronger (1 + 4 × its glow). Lit embers have just flashed, so they sit together at the head of the bunch and their pulses stack: the horn jumps 7 dB at the wave of clock flashes at 5.5 s and falls back. <b>Lurch:</b> the lit embers push the field outward, as a plasma does, so every pitch rises with the swarm's light: the second ring lands 1.3 semitones sharp (50.7 Hz where the plain horn is at 47.1) and sags as the light dies, and each flash wave bends the horn upward. The dive lands at three times the horn's level; the bottle's grain sits 8 dB under the horn.`,
      risk: `Everything the horn risks (a motor), and a blow that may be too polite: alone, the ring is 13.6 dB over the gap before it, against the fire's 23.5 dB, because this roar does not fall silent between waves. The flash wave at 5.6 s comes within 2.4 dB of the ring's landing; if the ring must stand alone as the climax, flare 4 is too much. The dive opens each ring with 50 ms of harmonics up to 1.5 kHz: a zap.`,
      score: `Predicted 50 / 30 / 20 / 0.5 % and −8 dB; measured 36.3 / 39.5 / 23.4 / 0.8 % and −7.4 dB. I predicted the low band from the parts before the lurch and the field had lifted them over 60 Hz. One balance was changed after measuring: with the dive at twice the horn, as predicted, the ring only matched the flash wave at 5.6 s, so it was raised to three times; the film's crest gate is still 2.7 dB clear. The film's meters pass under both shells, as predicted.`,
    },
    bloom: {
      tag: 'the fallback: no horn in it',
      physics: `For an ear that hears the horn as a motor. Nothing periodic runs between the waves. The bottle's grain, 12 dB under the landing; the dive for the blow; and the glass's own beat for the tail, so that the hit swells out of the ring you chose and dies with it. In shape it is the closest to the fire roar (quiet, then a hit, 17 dB over the gap alone) and it shares no sound with it.`,
      risk: `Between waves there may be too little: a faint drum roll. The landing stacks the dive's buzz at 48 to 51 Hz, the beat's line at 47 Hz and the keel's own 48 Hz: it may be one fat note rather than a roar.`,
      score: `Predicted 50 / 28 / 21 / 1 % and −7.5 dB, loudest at 4.3 to 4.5 s; measured 42.1 / 37.5 / 19.3 / 1.1 % and −7.8 dB, loudest at 4.40 s. The film's meters pass under both shells.`,
    },
  },

  pick: `<p><b>Dragon</b>, under either shell. It is the one that does everything asked of a roar from one cause. Weight: three quarters of its energy is below 120 Hz, on the hull's own modes. A breath that swells and surges: it rises with the swarm's lock (25 dB over the six seconds) and jumps with each wave of flashes. A blow when the pilot lights the axis, and a landing as the embers strike the glass. And a pitch that climbs as the engine charges and lurches with the light. A speaker with nothing below 150 Hz keeps −7.4 dB of it, against −16.6 dB of the fire roar; in the mix the ring loses 5.6 dB on such a speaker where the fire's loses 8.9 dB. It passes every film meter under both shells; the fire reference fails one.</p>
<p>If the horn reads as a motor, take <b>Bloom</b>. If only one idea from this page is kept, make it the <b>Beat</b>: it is weight made from the ring you already chose, so the roar and the glass are one object.</p>`,

  predicted: {
    bottle: ['51 %', '30 %', '19 %', '0 %', '−8.8 dB'],
    dive: ['51 %', '31 %', '16 %', '1.4 %', '−8.7 dB'],
    horn: ['43 %', '33 %', '24 %', '0 %', '−8.5 dB'],
    beat: ['55–75 %', '15–30 %', '8–20 %', 'under 2 %', '−9 to −14 dB'],
    dragon: ['50 %', '30 %', '20 %', '0.5 %', '−8 dB'],
    bloom: ['50 %', '28 %', '21 %', '1 %', '−7.5 dB'],
  },

  checks: `<h3>Checks</h3>
<ul>
<li>The film's own score is rebuilt and compared with <code>out/fitted-loft/score.wav</code> on every run of this page: the same bytes.</li>
<li>The swarm is the film's: the 190 glass strikes of 0 to 6 s are the existing opening's, row for row (ember, instant, impulse).</li>
<li>Glass and engines baked together against the sum of each baked apart: −124 dB. So the page mixes stems; nothing is shared but the hull, and the hull is linear.</li>
<li>Dragon under crystal baked as one scene against this page's weighted sum of its three stems: −123 dB. It is one scene and five settings, not a mix made outside the engine.</li>
<li>The same settings baked twice: the same bytes. Strikes dropped by the bank: 0.</li>
<li>No fire: no engine has a noise source. Energy above 1 kHz against each stem's total: horn −87 dB, beat −67 dB under crystal and −53 dB under bright, bottle −47 dB, dive −37 dB (the first 50 ms of each hook); the fire roar −38 dB.</li>
<li>The film's flash fizz (noise sprays at 1 to 6.7 kHz, one per flash) is left out of the first six seconds of every row but the fire's, and is back by 7 s: without it the film's meter fails <code>escape_mono</code> at 9 to 12.55 s (12.7 dB against 10). One button under Dragon leaves it in, to hear what that costs.</li>
<li>"Alone" plays the roar 6 dB above its level in the crystal mix, with nothing else.</li>
</ul>`,
}
