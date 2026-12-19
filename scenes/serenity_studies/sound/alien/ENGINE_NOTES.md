# What the audio engine made hard: the alien engines (19 Dec 2026)

Written by an author who had read the engine's two design notes and the opening scene, and had not used the engine
before. Numbering is local (A1 to A14); where an entry repeats the friction log (`design_docs/audio_engine_friction.md`)
its number there is given. Nothing under `stdlib/audio/` or `engine/` was edited; every workaround is in this folder.

## What worked

- **The first bake matched a CPU sketch to the decimal.** Dive: predicted 51 / 31 / 16 / 1.4 %, measured
  51.3 / 31.2 / 16.1 / 1.4 %. Horn: 43 / 33 / 24 / 0, measured 42.8 / 33.3 / 23.9 / 0.0. The bank's map is simple
  enough to copy in four lines of Python (`z <- r e^{i th} z + (1 - r^2) x e^{i th}`), `listen` adds nothing to a
  conducted place, and the header of `modal.loft` states the level conventions exactly. That is the engine's best
  property: an author can predict a stem without the GPU.
- **`loft-tools dump --stream --table Vessel=... --table Sprites=...`** writes the swarm's tables every tick. One
  bake of the existing opening gave the whole film's swarm on disk (326 MB), and every prediction came from it. It
  is not in either design note; I found it in `check.js`.
- **A bake is 4 to 6 s for the 13 s cue with 152 modes.** Twelve stems in one hold of the GPU took 61 s when the
  queue was empty and 452 s when it was not.
- **Linearity holds to -124 dB**, so engines and glass are baked apart and mixed on the CPU, and a level is never
  solved by bake.

## What was missing

**A1. A mode cannot be fed in step with itself.** The dive is one oscillation that every newly lit ember reinforces
at the oscillation's own phase. A push is a force with a waveform of its own; the bank has no gain. The oscillator
lives in the source pass, as amplitude and phase, and the bank only filters it:

```wgsl
st.boom = st.boom * fade + feed;
st.boom_turn = fract(st.boom_turn + note * LAND / front / RATE);
```

`Ring` holds each mode's state at the start of the tick, so a source could read it and extrapolate one tick, but
that is reaching into the bank. Wanted: a fourth component of a push that is a growth rate for the modes that hear
the place, or an impact kind that lands at the mode's own phase.

**A2. `shape` cannot tell one kind of impact from another.** A flash's kick on a gyration rung and an ember's strike
on the glass are both `AUDIO_KIND_IMPACT`, and `shape(i, j, p)` receives only a position. So the kick is logged at a
place that does not exist and `shape` decodes it:

```wgsl
AudioEvents[end] = AudioEvent(vec4f(f32(k / SLOTS), 0.0, 100.0, when), ...   // rung in x, z = 100 m
```
```loft
fn kicked(k: u, p: v3) -> f {
  if p.z < 50.0 { return 0.0 }
  if floor(p.x + 0.5) == f32(k) { return 1.0 }
  0.0
}
```

The opening's vent hiss, which reads strikes back from the log, then needed `|| e.pos_time.z > 50.0` to skip them.
Wanted: `shape` (or a second hole) receives the row's `meta_u`, so a body can say which emitters strike it. This is
friction F22 ("a push that carries a name") for events.

**A3. Sixty-four strikes a mode a tick, dropped in silence.** The pilot lights 190 embers in one tick, all on the two
lowest rungs. One row per flash would have lost 126 of them at the loudest instant of the film; `Ring[i].w` counts
drops and nothing reads it. The source sums flashes per rung and eighth of a tick into at most 192 rows:

```wgsl
kicks[lo * SLOTS + slot] += flash * (1.0 - fract(rung));
```

Wanted: impulses on the same sample of the same mode summed before the cap, and a drop reported by the bake.

**A4. The swarm knows a flash to the tick, not to the sample.** Coherence is the whole subject here: 190 embers in step
are N, out of step the square root of N, and at 80 Hz a tick is most of a cycle. I draw an eighth of the tick from
the ember and the tick, then a position inside the eighth per rung. The first choice (four fixed slots) put a line
at 384 Hz, 23 dB over its neighbours; eight fixed slots put one at 768 Hz at -41 dB; the jitter took it to -62 dB.
The swarm could publish the fraction of the tick at which a clock crossed, as it does for a glass contact. F9, F23.

**A5. A clock flash and an ignition are told apart by arithmetic on an energy.** The fork publishes one flash energy.
An ignition is "energy with a clock age that is not zero", or "what is left above 0.76":

```wgsl
let ignition = select(max(0.0, flash - 0.76), flash, sp.clock.z != 0.0);
```

It breaks if the swarm changes 0.76 or 0.24. `Vessel.fire` (the pilot) happens to be in the state row and is what
the dive needs; nothing says it is published. Wanted: the simulation declares what it publishes (F23).

**A6. Nothing nonlinear can sit between two bodies in one tick.** The beat is the square of what the glass radiates,
pushed on the hull. `ring` is one call, so a pass cannot run between the glass and the hull; and the glass is the
last stage, the hull the second. The square is taken after `ring` and pushed on the next tick through a table of
500 floats: the hull hears the glass 10.4 ms late. Inaudible here; wrong for anything that must lock. This is the
rework note's section 12.1 (one `ring` per body) with a use.

**A7. `Heard` at a place is everything there.** The bright shell's vent hiss (gas) and the wall's ring are both written
to the six glass places. Squaring both would have made a noise rumble out of the hiss, so the hiss moved from the
source pass to the pass after the square. `Tone` and `Reach` hold the modes alone, but they are the bank's. F8, F11.

**A8. Retuning costs a place.** The rungs follow the field through a push's pitch, which reaches a mode only from a
place it hears. So place 0 exists to carry one number, and `hear` returns 1 for a place nothing pushes:

```loft
if j == 0 { return 1.0 }                                # the field: nothing pushes there, it only retunes
```

Wanted: the pitch offset as a hole (`tune(i) -> f`) or a table, not a component of a push.

**A9. The order parameters had to be summed in the sound.** The swarm publishes `alignment`, the magnitude of the
first. The horn needs twelve, complex. 3,072 embers by twelve complex multiplies a tick in one thread is nothing,
but it is a simulation statistic computed in a sound pass, from a row layout copied by hand (`struct Sprite`).

**A10. No unit, again (F10, F30).** Levels are set after the bake by matching loudness to the fire stem. It works
because every engine is linear in its level and nothing downstream is nonlinear; the opening's choke would have
broken it. "As loud as the fire roar" is the only statement of level I could make.

**A11. Copies (F1, F23).** The swarm fork is copied again, 396 lines, because a scene cannot import another's passes
and `engine/` was being edited. The shell's 45 lines of `.loft` are copied from `opening.loft`. If either changes,
this folder is silently stale; `analyze.py` checks only that the 190 strike rows still match the existing bake.

**A12. The state row is counted by hand (F39).** 240 bytes: `array<vec2f, 12>`, twelve scalars, six `SndBand`. The
`.loft` side is fifteen `v4` with names that mean nothing. `loft check` did catch nothing here because I counted
right; it would have said only "wrong stride".

**A13. The film's meter is part of the engine's contract and nobody says so.** Leaving the flash fizz out fails
`escape_mono` at 9 to 12.55 s (12.7 dB against 10), three seconds after the part being scored. A stem that ends at
13 s must also fall silent with the film's own hush; I copied the swarm's pause (`smoothstep(12.47, 12.66, t)`) out
of `swarm.wgsl`, where it is computed and not published.

**A14. What a stem is like cannot be asked of the engine.** Band shares, a tick-rate line, what a small speaker keeps:
all in `analyze.py`. A test for a tick-rate line (a line at a multiple of 96 Hz over its neighbours) cannot tell an
artefact from a mode that happens to sit there (the crystal shell has one at 288.5 Hz); I had to reason each one.

## Bakes

Three batches, 27 stems, none wasted: 12 (first bake), 12 (bottle's field profile, the beat's low-pass, the lurch),
3 (slot jitter). Plus one probe of the existing opening for the swarm's tables.

## Round 2 (the same day): what else was missing

**A15. A level relative to another layer cannot be said in the scene.** The owner heard the film's bed, not the engine:
the bed was 7 dB over it. "The engine in front, the glass 4 dB under it, the bed 1 dB under the engine's quietest
half second" is three statements about measured levels of layers. The scene has `hum`, `dive`, `glass` as bare
multipliers; the statements live in `page.js`, after the bake, on stems baked apart. It works only because
everything is linear. F10, F30, F34, A10 again, now with the owner's ear as the cost.

**A16. The film's meters assume the film's bed.** With the engine and the glass in front and no film bed, every row
fails at least one gate: crest above 16 dB somewhere, and under the bright shell `chamber_mono` (16.9 dB), which is the
shell's own stereo cancelling and had been covered by the bed. Nothing told the author that the bed was doing that.

**A17. A law added to a pass changes the bytes of what did not use it.** The dive gained six parameters whose defaults
reproduce the first bake's law, each behind an `if`, and the first bake's expression is kept word for word. The old
stem still came out different at -101 dB. Bit-for-bit reproduction of a stem is not something an author can promise
across an edit to its shader; the checks here are now "the same to -100 dB" plus one full rebake.

**A18. Twelve parameters reach the shader as four `v4` read by position** (`levels`, `tune_law`, `bubble_law`,
`extra_law`): `more.w` is the dive's teeth and `more.x` is the hum's level. F16, worse.

**A19. The strikes' shove was one line and no shader**: `if j == 10 { return shove * shoved(p) }` in `shape`. That is the
engine at its best: a body takes an event because the scene says so.

Bakes in round 2: 5 (the new parts), 18 (everything again from the final shader), 1 (Dragon as one scene). None wasted.

## Round 3: Horn and Beat together, with the GPU queue closed

**A20. One engine acting on another had to be done to a stem.** The owner asked for two engines to work as one. In the
scene the Beat's push is already in the source pass that makes the Horn, so a duck is `horn / (1 + level / ref)` and a
lock is `st.turn += pull * beat * dial.x / RATE`: a line each. With no bake available, `combine.py` does both to the
Horn's baked stem: a gain, and a time-warp by the phase the pull adds. The warp bends the hull's own filtering with the
Horn, and it cannot do what the lock is for (the Horn ringing the glass). The engine being linear made the plain sum
free; anything that is not a sum needs the GPU.

**A21. Stems baked with different settings do not belong to one machine.** The `hum` was baked with `lurch` and the
`horn` without, so the bed and the engine disagree on the note by up to 3.6 Hz at each ring. Nothing records which
global settings a stem was baked with except `bakes.jsonl`, and the page mixed them without complaint.
