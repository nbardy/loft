# Sound rendered from the scene: the audio engine rework

18 Dec 2026. Written before any code. It replaces nothing in [the audio design goal](../docs/design/audio.md) or
[the event, body, space model](audio_meta_engine.md); it is the first version of them that a scene can call.

The owner's request, in their words: "all audio is linked together and uses a shared physics model and timer",
"shouldn't we unify?", "different 'meta engine' that render the same scene, same pattern as 3d for audio", and
"keep it lean". The use case is the Serenity film, starting with its opening: a quartz ring over a deep roar and a bass
hit when the ignition wave lands.

## 1. What is wrong today

Three implementations share no code: GPU passes in `stdlib/audio/` (voices and rooms), a Rust program in
`tools/loft-audio/` that never reads a `.loft` file, and the film's JavaScript beside its scene. The film's stems agree
on a clock and on some frequencies, but no energy passes between them: the throat rings its own 48 and 92 Hz panels,
the launch its own 38, 69 and 113 Hz, the study's roar a third copy of all five. The simulation publishes no physical
quantities, so each engine invents its impulses and rebuilds the heat release from brightness crossings.

## 2. The shape

Sound is three passes after the simulation, in the scene's own schedule, once per simulation tick:

```
simulation tick  ->  sources (yours)  ->  ring (stdlib)  ->  listen (stdlib)  ->  AudioOutBlock
                     push on places       every mode of       each place, through air
                                          the ship, once      or hull, to the camera
```

- **A place** is a point on the ship where something pushes or something is heard: the hull mount, the throat, six
  points on the glass. `Push` holds what is done at each place on each sample of the tick. `Heard` holds what a
  microphone at each place picks up.
- **A mode** is one resonance of one body or cavity: a frequency, a decay time and a shape. The shape says how much the
  mode moves at a position. One function answers three questions: how hard a strike there excites it, how hard a push
  there drives it, how loud it is heard there. This is the existing design note's title made literal: a body can be
  heard from where it is struck.
- **ring** steps every mode of the scene once per sample. Nothing else owns a resonator. A second sound that touches
  the hull pushes on the hull's place and drives the same five rows, so their energy adds in one state.
- **Sources** are the scene's own passes: short WGSL that turns simulation tables into pushes (roar, pressure pulse,
  wheel stroke). They are specific to a scene, as a material is. The library gives them noise, envelopes and the
  physical formulas; it does not own them.
- **listen** carries each heard place to the camera: delay, spreading, obstruction, head shadow, through air; or
  directly, through the structure.

Modes hear pushes on the current sample and what every mode radiated on the previous sample (`Heard` feeds back).
That one-sample exchange is what couples bodies: gas pressure at the wall drives the glass, the bulb's pressure at
the mount drives the hull.

## 3. What an author writes

### (a) The firefly vessel, with roar and hit

```loft
use stdlib::audio::modal::{ring, shell_hz, shell_shape, t60_of_q, kick_gain, hiss_gain}
use stdlib::audio::spatial::listen::{listen}
use scenes::orbital_burn::swarm::{swarm_tick}

# Places: [x, y, z] m in the ship frame. w > 0: heard through air at that gain.
# w < 0: heard through the hull at -w. w = 0: a place that is only pushed.
fn place(j: u) -> v4 { ... }                  # 0 bulb, 1 mount, 2 wall, 3 throat, 4..9 glass, 10 hull pickup

# One row per resonance: [Hz, T60 s, hiss, 0]. hiss is the gain on the turbulent part of a push.
fn mode(i: u) -> v4 { ... }                   # 0 bulb air (Helmholtz), 1..5 hull, 6.. quartz shell pairs

# How much mode i moves at place j, or at a free position p when it is struck (j = STRUCK).
fn shape(i: u, j: u, p: v3) -> f { ... }      # shell: cos(n phi) sin(m pi zeta); hull: one number per mode
# How strongly mode i is driven from place j. Pass `shape` again for a reciprocal body.
fn hear(i: u, j: u, p: v3) -> f { ... }

# The microphone: [reference distance m, obstruction 0..1] from the camera position.
fn mic(eye: v3) -> v2 { ... }

schedule Main {
  swarm_tick(Dials, Vessel, Sprites)                       # the simulation, unchanged
  vessel_sources(Vessel, Sprites)                          # strikes N s, heat J, roar and pulse into Push
  ring(modes: 129, places: 11, mode: mode, shape: shape, hear: hear)
  vessel_throat()                                          # the scene's nonlinear throat, on Heard
  listen(places: 11, place: place, mic: mic)
}
```

`vessel_sources` and `vessel_throat` are the scene's two WGSL passes. Everything the study wrote as general physics
(1,100 of its 1,900 lines) is `ring`, `listen` and the formulas they import.

### (b) An existing scene: the obsidian heavy thud

`stdlib/audio/scenes/obsidian_heavy_thud.loft` lists five seismic hits as `[t0 s, base Hz, amplitude, active]`,
rendered by a Rust example as three damped sines each. On the new engine the same file gains a body and a schedule:

```loft
fn place(j: u) -> v4 { [0.0, 0.0, 0.0, -1.0] }             # one place, heard through the ground
fn mode(i: u) -> v4 { [thud_hit(i / 3).y * partial(i % 3), t60_of_rate(decay(i % 3)), 0.0, 0.0] }
fn shape(i: u, j: u, p: v3) -> f { thud_hit(i / 3).z * weight(i % 3) }
schedule Main {
  thud_events()                                            # one AudioEvent per hit, from thud_hit
  ring(modes: 15, places: 1, mode: mode, shape: shape, hear: shape)
  listen(places: 1, place: place, mic: open_air)
}
```

The breath and the FDTD skull stay where they are. This is the "port one existing scene" target; the difference
measure is the dry thud stem against the Rust example's thud term.

## 4. The contract between simulation and sound

| Crossing | Table | Row | Units | Writer |
|---|---|---|---|---|
| Something happened | `AudioEvents` (existing, `bus.loft`) | `AudioEvent`: `pos_time` (x, y, z m; t s on the scene clock), `vel_energy` (velocity m/s; w = impulse N s for `AUDIO_KIND_IMPACT`, energy J for a heat kind), `aux.x` = duration s, `meta_u` (emitter id, kind) | SI | the simulation, or a recording uploaded with `--tables` |
| Something is pushing | `Push` | per place, per sample: x = force or pressure, y = turbulent rms, z = pitch offset of the medium (c/c0 - 1) | scene units, one convention: a unit impulse rings a mode at amplitude 1 | source passes, added |
| Where the listener is | `CameraTrack` (existing) | `CameraTrackRow` per tick: eye, forward, rolled right and up | m, ship frame | whoever makes the camera for the picture |
| What is heard | `AudioOutBlock` (existing) | stereo frames, `rate / hz` per tick | full scale | `listen` |

The event log is a queue. A writer appends rows and advances `AudioBusMeta[0]`; `ring` reads on from its own cursor
and takes every row whose time falls before the end of the block it is rendering.

**The clock belongs to the bake.** Frame n of `loft-tools dump --fps 96` is tick n. The simulation and the sound each
advance one tick per frame. Sound renders the tick that has just ended, between the two simulation states that bracket
it, so every control is interpolated and none is extrapolated. Block k of the output is film time k / hz; the bake
trims only the lead-in. Sub-tick timing rides on the event's time field.

**Bodies and cavities are described once**, as the three functions `mode`, `shape`, `hear`, in the scene's `.loft`.
They are pure maths: the compiler checks them, the CPU evaluator can tabulate them, and the GPU runs them. Their state
is one table, `Ring`, one complex amplitude per mode.

**The listener follows the camera** through `CameraTrack`, one row per tick, uploaded for a film or written by a pass
in a game. `mic` turns the camera position into the pickup's reference distance and obstruction, because that law is
a sound-direction choice of the scene.

**The film's bake:**

```sh
~/.local/bin/agent-build --gpu-share --mem 1 target/lab/loft-tools dump \
  scenes/serenity_studies/sound/engine/vessel.loft --stream --skip-render \
  --fps 96 --start -1.4583334 --frames 1390 --samples-per-frame 500 --trim-leading-samples 70000 \
  --tables Dials=out/fitted-loft/Dials.bin --tables CameraTrack=out/audio-engine/camera.bin \
  --table AudioOutBlock --wav out/audio-engine/vessel.wav
```

140 lead ticks run the swarm in before film time zero, as the film's own capture does.

## 5. The pieces

| Piece | Status | What it buys |
|---|---|---|
| `stdlib/audio/modal.loft` + `modal.wgsl`: `ring`, and the formulas `shell_hz`, `shell_shape`, `plate_hz`, `cavity_hz`, `helmholtz_hz`, `sound_speed`, `contact_gain`, `t60_of_q`, `kick_gain`, `hiss_gain`, `resonant_gain` | new | bodies and cavities from geometry and material; one stepper for all of them |
| `stdlib/audio/spatial/listen.loft` + `listen.wgsl`: `listen`, `open_air` | new | the streaming form of `propagation.js`, on the GPU, per place |
| `stdlib/audio/noise.wgsl`: seeded hash, uniform stream, Gaussian, band noise | new | the same noise in every source, deterministic by seed |
| `stdlib/audio/bus.loft`: `AudioEvent`, `AudioEvents`, `AudioBusMeta`, `CameraTrack`, kinds | stays; units now stated | the one event row |
| `stdlib/audio/spatial/propagation.loft`: `arrival_path` | stays; `listen` calls it | one propagation law for picture overlays, PCM and the engine |
| `stdlib/audio/spatial/propagation.js` | stays, demoted to the film's shipped score and Web Audio | bit-exact shipped score |
| `stdlib/audio/spatial/spatial_pipeline.loft`, `crowd_bus.loft`, `signal.loft`, FDTD cores | stay untouched | their scenes keep compiling |
| `tools/loft-audio` | frozen; see section 8 | |
| `scenes/serenity_studies/sound/engines/*.js` | become the reference the engine is checked against, then a parity gate in `tools/loft-verify/` | |

Cut before showing: a mode table type (the function is the table); a `Body` and a `Cavity` type (both are rows of
`mode`); a coupling matrix (places already couple); a per-mode routing table (`hear` is a function); a control-rate
side channel (pitch rides in `Push.z`); an engine-owned nonlinearity hook (the scene's own pass edits `Heard`); voice
allocation (a strike costs one multiply-add per mode); any change to `crates/`.

## 6. Numerics

- **Resonator.** One complex amplitude z per mode, advanced by `z <- r e^{i theta} z + x e^{i theta}`, heard as
  `Im z`. This is the exact one-sample map of a damped oscillator, and in exact arithmetic it equals the study's
  two-pole `y = 2 r cos(theta) y1 - r^2 y2 + sin(theta) x`. In f32 the two-pole form loses the pole angle below about
  100 Hz (`2 cos theta` rounds within 1.2e-7 of 2); the rotation keeps `cos` and `sin` separately. Inherited:
  `tools/loft-audio` `Body` already rotates. Mine: using it for every resonator in the scene, including gas.
- **Coupling.** Jacobi through `Heard` with one sample of delay. Order-free, so modes can later run one per GPU
  thread. A reciprocal pair coupled this way gains energy at a rate of order kappa^2 theta per sample, far below any
  mode's loss for kappa <= 0.04.
- **Strike.** An `AUDIO_KIND_IMPACT` row of impulse J at position p adds `J shape(i, STRUCK, p) contact(f_i, T)` to
  mode i at its sample, where `contact` is the half-sine spectrum.
- **Turbulence.** A push's y component is an rms level. Each mode that hears it draws its own Gaussian stream, so a
  turbulent field drives modes incoherently and a pressure drives them together.
- **Cost.** One GPU thread steps M modes for N samples. Inherited from nobody and the weakest choice here: it is
  serial where a GPU is parallel. It is exact, short and fast enough offline. The Jacobi exchange is what makes the
  parallel form possible later.

## 7. CPU and GPU

Loft runs a scene's passes on a GPU. Its CPU side evaluates pure functions; it does not run passes or hold state. So
the honest answer to "can't Loft run on CPU or GPU anyway" is: not today, and audio should not be the place that adds
a second runtime.

- **One implementation**: the WGSL passes above. The film bakes them with the same tool and clock as the picture.
  A browser runs the same bundle. A machine without a GPU runs them through a software WebGPU adapter.
- **One authored description, checked on the CPU**: `mode`, `shape`, `hear` and the formulas are `.loft` functions,
  so `loft check` types them and the evaluator can print the mode table without a GPU.
- **The mirror becomes a checker.** The study's JavaScript is the CPU twin for the vessel. It moves to
  `tools/loft-verify/` as a parity gate. It is not an authoring path.

## 8. `tools/loft-audio`

It holds two different things. Its `Volcano` voice and `room()` are the source and room of the approved gorilla and
volcano renders (through `tools/loft-verify/examples/audio_loft_3d.rs`), so they stay until those scenes are ported.
Its primitives (`Body`, `Chamber`, `Helmholtz`, `Valve`, `Waveguide`) are a second engine with hand-typed modes, no
shapes and no scene input; the "parity tests against the WGSL laws" its design promised were never written. Proposal:
freeze it; write no new voice there; delete a primitive when the stdlib piece that replaces it has a scene and a
check. `Body` is the first candidate once `ring` passes its gate.

## 9. Predictions for the first slice

The slice is the study's `ring-bowed` (123 quartz shell modes, 289 to 3,514 Hz, over the surge: bulb air at 43 Hz and
hull at 38, 48, 69, 92, 113 Hz, bloom roar and deflagration pulse), driven by the swarm's own tables on the GPU,
checked against the study's JavaScript on the film's first six seconds.

| # | Quantity | Prediction | Why |
|---|---|---|---|
| 1 | Native swarm against the recorded browser replay, four controls, first 660 ticks | max difference below 1e-6 | Probed before design: 7.5e-9. Same WGSL, same adapter. |
| 2 | Events derived on the GPU from `Sprites` against `replay.json`, 0 to 6 s | same count, ids and ticks: 793 flashes, 191 strikes; positions within 1e-6 m | Same rule (glow crossing 0.65 by birth id; first contact tick) |
| 3 | Shell stem, strikes only, at the six glass places, 0 to 6 s, engine minus JavaScript | residual at or below -45 dB re the stem's rms | Linear and deterministic. f32 pole angle rounds by up to 6e-8 rad per sample: 3e-3 rad after one second, on modes that ring 0.4 to 3.2 s |
| 4 | Low stem before the throat (roar and pulse through bulb and hull), same measure | residual at or below -38 dB | Band noise and pulse are seeded identically. The bulb-to-hull path gains one sample of delay: 0.3 to 0.8 degrees at 38 to 113 Hz on about a third of the hull's drive |
| 5 | Low stem after the throat's quadratic loss and choke | residual at or below -35 dB | Smooth nonlinearity of a matched input |
| 6 | Bowed hiss alone (no strikes, no low layer), third-octave levels 250 Hz to 3.15 kHz | within 1 dB per band, different waveform | Each mode's noise stream is seeded differently by design; the level law is the same |
| 7 | Spatial stem (left, right) for one glass place | residual at or below -30 dB, correlation above 0.999 | Camera knots at 96 Hz with four sub-steps, against 375 Hz; the camera is still until 3 s and reaches 1.7 m at 6 s |
| 8 | Full chamber stem through the film's master, mixed with the film's other stems as the study does, 0 to 6 s | integrated loudness within 0.3 LU of the study's `ring-bowed`; true peak within 0.5 dB; `serenity-audio.py` passes or fails the same gates | Follows from 3 to 7 |
| 9 | GPU time for the bake | under 8 ms per tick, under 15 s for the 13 s cue | 135 modes by 500 samples by about 60 operations, one thread |
| 10 | Lines an author writes for the vessel | under 220 in total (`.loft` and WGSL), against 453 in `vessel.js` and `low.js` plus 94 in `common.js` | The integrator, strikes, pickups and radiation leave the scene |

Seven numbers set the study's levels from statistics of the whole cue (rms over 0 to 5 s, the largest peak). A
streaming engine cannot know them. The check fits them once from the reference and holds them as constants in the
scene; they are named in the scene file. Replacing them with joules, newton seconds and pascals from the simulation
is use-case work, logged as friction.

If 3 or 4 miss by more than 10 dB the theory of the resonator or the exchange is wrong, and that is fixed before the
code is.

## 10. Inherited and new

Inherited: the event, body, space model and the 64-byte event row (earlier design notes and `bus.loft`); the shell,
gas and contact formulas and every level law (the study); the propagation law (`propagation.loft`); the rotating
resonator (`loft-audio`); a block of samples per frame read back by `loft-tools dump` (the spatial pipeline).

New here: places, and one shape function for strike, drive and listen; one bank for every body and cavity in the
scene, so sounds share state; coupling as feedback through what is heard; sound rendered one tick behind the
simulation so nothing is extrapolated; turbulence as a second component of a push; the scene's sources as ordinary
passes instead of engine voices.

## 11. Rework 2 (18 Dec 2026, after Use 1)

Use 1 is the [friction log](audio_engine_friction.md), F1 to F35. The pass timing settled the order: of 150 ms per
tick, `ring` took 136, `listen` 10, the scene's sources 1 and the swarm 3.

### What changed

| Change | Removes | How |
|---|---|---|
| `ring` steps each mode on its own GPU thread and a second dispatch sums what each place hears | F12 | No mode needs another mode's last sample any more. Modes hear `Push` and this tick's `Heard` as earlier passes left it |
| Up to three stages in one `ring` call: `second` and `third` count the modes that hear the ones before them | the one-sample delay between bodies | The bulb's air, then the hull at the mount, then the glass at the wall, each on the same sample as its cause |
| `ring` puts the decay-time factor on every push itself | F7, F31 | A steady push at a mode's frequency is heard at the push's level; turbulence of rms 1 at 0.7. `hiss_gain` is cut, `hear` is a plain weight |
| `listen` runs one thread per place, then one per sample, and ends the tick by clearing `Push` and `Heard` | part of F12 | |
| Strikes are found by scanning back from the newest row; no cursor, no order inside a tick | F25 | A row later than the tick is skipped, not a wall |
| A mode whose frequency is zero or less is absent | F15 | Variants with fewer modes return `[0, ...]` |
| `sound_tables(modes, places)` replaces `push_and_heard` | | It also declares the per-mode tables the threads need |

Cut: the event cursor and its row, the per-place feedback rows, `hiss_gain`, `push_and_heard`.

### What was chosen not to be fixed, and why

- **Mutual coupling inside a tick.** Two bodies that drive each other on the same sample (glass pumping the gas that
  drives it) cannot be expressed in the staged bank; Rework 1's serial bank could, at 136 ms a tick. Nothing in the
  film uses it. A scene that needs it should couple through one tick of delay or wait for a workgroup form.
- **A second call to `ring`** (one per body) would be the natural shape and is refused by the compiler: a schedule
  function that holds a pass can be called once, because pass labels must be unique and cannot be parameters. Three
  stages inside one call are the workaround. The smallest core change is in section 12.
- **F8, F22 (a push that carries a name).** Keeping the pulse apart from the roar still costs a second copy of bulb
  and hull. The honest alternative is physical: the glass hears the bulb's pressure, whatever caused it. That changes
  the study's sound, so it is the author's choice in Use 2, not the engine's.
- **F10, F18, F28, F30, F34 (levels).** Six numbers still come from the old engine's statistics, and a stem has no
  absolute level. The fix is a unit: pascals at a place and pascals per full scale at the microphone, with joules
  and newton seconds from the simulation. That is a decision about the film's calibration and the swarm, not a
  library edit, and it is the first thing to do next.
- **F19 (a burst at a free position).** `listen` carries places. A voice at a free position needs a second kind of
  thing; one use so far.
- **F1, F3, F5, F6, F13, F16, F17, F20, F21, F23, F24** are properties of the language and compiler: no cross-scene
  import, includes restated per dispatch, no named constants shared with WGSL, no tables or records in `.loft`, no
  `tanh`, unused hole arguments accepted, WGSL not validated by `loft check`. Listed for the core's owner in section 12.
- **F4, F27, F32 (state by hand)** need no engine change: a source's state can be one struct row
  (`var st = Mine[0]; ... Mine[0] = st;`). The library header now says so.
- **F11 (tapping `Heard`)**: a library tap could be called once per scene, for the reason above. A scene tap is
  eight lines.

### Predictions for Rework 2 (written before the bake)

| # | Quantity | Rework 1 | Prediction |
|---|---|---|---|
| 11 | Wall time per tick for the vessel bake, shared GPU, three read-backs | 136 to 167 ms | at or below 20 ms |
| 12 | Glass stems, hiss off, engine minus JavaScript | -68 to -70 dB | at or below -60 dB |
| 13 | Low layer before the throat | -37.2 dB | -37 dB within 1 dB: the cause is the reference's cut-off pulse below 20 Hz, which the rework does not touch |
| 14 | Spatial stem | -32.5 dB | -32.5 dB within 1 dB |
| 15 | Hiss by third octave | 11 of 12 within 1 dB | every band within 2 dB, overall within 0.3 dB (new noise seeds by stage do not apply: seeds are by mode index, and the shell kept its indices) |
| 16 | Lines in `vessel.loft` | 198 | within 5 of 198: the port is renumbering, not rewriting. The author-facing saving is for Use 2 to measure |

## 12. What the core would need (not done; nothing under `crates/` was touched)

1. **Pass labels of a schedule function called twice.** `crates/loft-passes`: where a `pub schedule` body is
   instantiated (`loft-check/src/defaults.rs`, the substitution that already rewrites reads, writes and hole values),
   also accept a parameter in label position, `pass label reads ...`, so `ring(label: hull, ...)` and
   `ring(label: glass, ...)` are two passes. About 10 lines; one `ring` per body then replaces `second` and `third`.
2. **An argument no hole receives is an error.** `crates/loft-passes/src/frame_pass.rs` `module()`: after `fill`,
   report any key of `values` the template never used. About 6 lines. It would have saved two bakes in Use 1 (F21).
3. **`loft check` validates dispatched WGSL.** It already parses each expanded module to reflect bindings; run the
   validator on every entry, not only bound globals. Use 1 built this from `loft show` and `naga` (F20).
4. **`use` of a scene's public schedule from another folder**, or a relative module path (F1, F23).
5. `tanh` as a builtin; a constant array or record literal indexed in a function (F6, F13, F16).

## 13. After Use 2 (18 Dec 2026)

Rework 2's predictions 11 to 16 all held: 4.3 ms per tick against 136 to 167 (the 13 s cue bakes in 6 s), glass stems
-67.5 to -69.5 dB, low layer -37.2 dB, spatial stem -32.6 dB, hiss within 1.57 dB per band, `vessel.loft` 202 lines.

What the second author measured on the opening ([friction log](audio_engine_friction.md), Use 2):

- Of F1 to F35: 1 gone, 10 smaller, 24 the same, none worse. Seven new entries, F36 to F42.
- The scene did not get shorter: `opening.loft` 243 to 247 lines, `opening.wgsl` 246 to 220. The rework bought speed
  and exactness, not brevity. The lines an author writes are set by the language (F1, F3, F5, F6), not by the bank.
- The same sounds came out the same: Use 2 against Use 1, sample by sample, -67 to -78 dB.
- A bake takes 2.6 to 13.5 s, so a level can now be asked for by a measured target: `bake.js dial` solved "the hit
  6 dB harder" in 6 bakes and 41 s, and "the roar 6 dB up" in 7 bakes and 28 s. It also showed what cannot be asked:
  the hit against the roar, because one trim scales the whole pressure pulse and the choke caps it (F38).
- The numbers an author invents or borrows from the old JavaScript engine did not change. That is the next rework:
  pascals at a place, pascals per full scale at the microphone, joules and newton seconds from the simulation.

Not done from the first brief, because the owner's loop replaced it: no existing scene (the obsidian thud of section 3b)
was ported, the film's launch, lamp and throttle were not scored, and no stem covers the whole 18 s on the engine.
