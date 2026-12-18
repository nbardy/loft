# Friction log: authoring sound on the audio engine

Every place an author had to work around the engine, repeat themselves, reach outside the scene, invent a number the
simulation should have supplied, or could not say what the owner asked for. Each entry is dated and quotes the code
that had to be written. The engine is [audio_engine_rework.md](audio_engine_rework.md). Entries are numbered so a
rework can say which it removed.

## 18 Dec 2026: Rework 1, the vessel (`scenes/serenity_studies/sound/engine/vessel.loft`, `vessel.wgsl`)

Written by the engine's author while building the first slice, so it under-counts what a stranger would trip on.

**F1. A scene cannot import another scene's schedule.** `use` accepts `stdlib::` and `self::` only, so the vessel
copies the swarm's schedule and row types, 44 lines, and reaches the film's shader by relative path:

```loft
pass feed reads [FrameUniform, Dials] writes [Vessel, Flies, Inbox, Cells] {
  dispatch("../../../orbital_burn/swarm.wgsl", "feed", 64)
}
```

If the film's swarm gains a table, this copy is silently stale.

**F2. Tables must be declared before the first pass that names them**, so `Push` and `Heard` cannot be declared by
`ring`, which runs after the sources that write them. One more call to learn, and it repeats the place count:

```loft
push_and_heard(places: 16)
...
ring(modes: 135, places: 16, place: place, mode: mode, shape: shape, hear: hear)
...
listen(places: 16, place: place, mic: mic)
```

**F3. Every scene pass restates the library includes**, four directories up, and every entry of the same file
restates all of its holes even when it uses none:

```loft
pass tap reads [FrameUniform] writes [Heard, Dry] {
  dispatch("vessel.wgsl", "tap", 1, bus: "../../../../stdlib/audio/bus_rows.wgsl",
    noise: "../../../../stdlib/audio/noise.wgsl", levels: levels, throat: throat_law)
}
```

**F4. A source keeps its state by hand.** Persistent values live as `u32` words at offsets the author assigns, loaded
and stored one by one. Four logical tables (scalars, a pulse ring, the embers that are burning, a stamp per ember id)
had to be packed into one because a pass may bind eight storage buffers and the engine's own tables take five:

```wgsl
const PULSE: u32 = 64u;             // 1024 x (rise sum, tail kick)
const EMBERS: u32 = 2112u;          // 4096 x (birth id, tick it lit)
const LIT: u32 = 10304u;            // 8192 x tick stamp by birth id
...
var warm = word(3u);
var bloom = word(4u);
var deep = band_at(12u);
...
keep(3u, warm);
keep(4u, bloom);
keep_band(12u, deep);
```

34 of the source pass's 150 lines are this.

**F5. Places are bare integers shared by hand between the `.loft` and the WGSL.** The source writes
`Push[4u * N + s]` and `Heard[7u * N + s]`; `place`, `shape` and `hear` test `j == 4`, `j == 5`, `j >= 9 && j < 15`.
Renumbering a place means editing four functions and two shader entries, and nothing checks them against each other.

**F6. Small tables are if-chains.** Five hull frequencies, Qs and gains are three functions of this shape:

```loft
fn low_hz(l: u) -> f {
  if l == 0 { return 43.0 }
  if l == 1 { return 38.0 }
  ...
```

**F7. A mode's drive and noise gains must be normalised by the author**, who has to call the mode's own decay time
again inside `hear` and `mode`:

```loft
if j == 4 { return 0.5 * shell_project(i - 12) * hiss_gain(shell_t60(i - 12), 48000.0) }
```

Forget the factor and a long-ringing mode is tens of dB too loud.

**F8. Keeping two drives apart costs a second copy of the body.** The study lets only the ignition pulse lean on the
glass, not the roar. `Heard` at a place is the sum of everything there, so the bulb air and the hull exist twice
(modes 0..5 and 6..11) with every place doubled (0, 1 and 2, 3). That is the opposite of one shared body.

**F9. The simulation supplies no physical quantities.** The swarm publishes where an ember touched the glass and how
bright each ember is. Everything else is invented in the source pass:

```wgsl
// The swarm records no momentum. The study's impulse: 0.65 to 1.4, harder under pressure.
let impulse = (0.65 + 0.75 * snd_uniform(&draw)) * (1.0 + v.pressure);
```

Heat release is rebuilt from brightness crossings, with each ember's decay rate drawn from a hash although the swarm
holds the real `volatility`; the swarm also computes the burn (`hot`) the sound needs and does not publish it. Flashes
are found by remembering which ids were bright last tick (`LIT`, 8,192 words), because the swarm's own "I ignited
this tick" is not in `Sprites`.

**F10. Six levels come from statistics of the whole cue** (the roar's rms over five seconds, the largest pulse peak,
and so on): `roar_gain`, `bloom_scale`, `blast_gain`, `throat_k`, `throat_sat`, `low_gain`. A streaming engine cannot
compute them. `check.js` measures them from the JavaScript reference and passes them with `--set`. None is a physical
quantity.

**F11. Nothing can be listened to or measured between passes without a scene pass.** `listen` clears `Heard`, so the
check needed two tap passes and a seventeenth row to keep the low layer from before the throat.

**F12. A film bake costs minutes.** 136 to 167 ms per tick on a shared GPU, 3 to 4 minutes for the 13 s cue, plus the
wait for the GPU. There is no way to hear a change without the GPU.

**F13. Missing maths in `.loft`**: no `tanh`, so the microphone law spells it with four `exp` calls.

**F14. The reference's 6.91.** `ring` decays by ln 1000 = 6.9078 per T60; the study used 6.91. Matching it needs
`* 6.9077553 / 6.91` in the scene. A parity artefact, not an engine fault, but it is in the file.
