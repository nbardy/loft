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

## 18 Dec 2026: Use 1, the opening (author who did not write the engine)

Scenes: `scenes/serenity_studies/sound/engine/opening.loft`, `opening.wgsl`, `swarm_sound.wgsl`, driven by `bake.js` in the
same folder. Written by an author who had not seen the engine before this task. Numbering continues from F14.
Bakes are counted at the end of the section.

### Step A: the shell chosen by one value

**F15. The mode count is a compile-time number, so a variant with fewer modes pays for all of them.** Crystal has
12 live shell modes (n = 2..7, m = 1) and the bank steps 135. The unused ones have to be made inert in all three
functions, so one predicate is repeated in `mode`, `shape` and `hear`:

```loft
fn shell_alive(k: u) -> bool {
  shell_n(k) >= shell_range().x && shell_n(k) <= shell_range().y && shell_m(k) <= shell_range().z
}
...
  if !shell_alive(i - 12) { return [1000.0, 1.0, 0.0, 0.0] }     # in mode
  if !shell_alive(k) { return 0.0 }                               # in shape
  if !shell_alive(i - 12) { return 0.0 }                          # in hear
```
Wanted: `ring(modes: ...)` taking the count from a param, or a `mode` row that says "absent" and costs nothing.

**F16. A variant's numbers reach the shaders only as a hole function returning a v4 read by position.** There are no
records and no tables in `.loft`, so a variant is a handful of helper functions that each return a packed v4, and the
WGSL reads `law.x`, `law.y`, `law.z`:

```loft
fn shell_law_misc() -> v4 {
  if kind(shell) == 1 { return [0.004, 0.012, 0.0005, 0.0] }     # split lo, split hi, contact s, vent
  if kind(shell) == 2 { return [0.0015, 0.004, 0.00008, 0.6] }
  [0.0015, 0.004, 0.0003, 0.0]
}
fn shell_law() -> v4 { [shell_law_misc().z, shell_range().w, shell_law_misc().w, bow_of_shell()] }
```
Nothing says what `.z` is except my comment. F6 and F3 again, now with three variants.

**F17. A variant has no enum.** `--set shell=1` sets an `f`, so the one value the author picks is a float that
`fn kind(v: f) -> u { if v < 0.5 { 0 } else { if v < 1.5 { 1 } else { 2 } } }` turns back into a choice. The docs
do not say whether `param shell: u = 0 in 0..2` works with `--set`; I did not try, because nothing said it would.

**F18. F10 again, and worse: the level of the low layer against the shell depends on which shell.** The study sets
`lowMix` as a ratio to the rest of the vessel's rms, so the number the scene needs (`low_gain`) is different for each
variant and comes from running the JavaScript reference on each one. I wrote `bake.js gains` (a copy of `check.js`'s
regression of the throat radiation on the core) to get them:

```
bowed 29.93   crystal 4.64   bright 18.81      # a 6.4 x spread
```
This is the owner's "dial in the roaring rumbler" and in the engine it is a constant whose value only the old engine
can supply. `roar_trim` and `hit_trim` let an author turn the roar and the hit up or down from there, but the
starting level is borrowed.

**F19. A dry noise burst at a strike has no home.** Bright's vent hiss is "a noise burst of 90 ms starting 3 ms after
each strike, at the strike's position, not resonated". The engine has places, not positions: `listen` carries fixed
places only. So I pick the nearest of the six glass places by hand, keep 64 voices in a ring of words in my own
table, and sum their squared envelopes per sample under one carrier per place:

```wgsl
let slot = VENT + 4u * (VesselSound[9] & 63u);
VesselSound[9]++;
VesselSound[slot] = bitcast<u32>(state * i32(N) + i32((seed & 511u) * 500u / 512u));
VesselSound[slot + 1u] = nearest;
keep(slot + 2u, law.z * law.y);
...
for (var v = 0u; v < 64u; v++) {        // per sample
    let age = f32(first + i32(s) - bitcast<i32>(VesselSound[slot])) / RATE;
    if age < 0.0 || age >= 0.09 { continue; }
    power[VesselSound[slot + 1u]] += e * e;
}
```
It differs from the study in two ways I chose, not the engine: one carrier per place instead of one per strike
(sqrt of summed power has the same level but not the same waveform), and the burst is heard from one of six glass
points, not from where the ember hit. Wanted: `burst(at: position, start, envelope, band)` as a source kind that
`listen` can place anywhere, or `listen` for a free position.

**F20. `loft check` does not look inside a dispatched WGSL file.** A typo in `opening.wgsl` passes `loft check` and is
found by the GPU run. I built a validator from `loft show` (which prints each pass's expanded module) with awk and
`naga` (`/Users/nicholasbardy/.cargo/bin/naga`) so the 10-minute GPU queue never carries a syntax error:

```sh
target/lab/loft show $1 > show.txt
awk -v d=n '/^\/\/ ===== module /{name=$4; f=d"/"name".wgsl"} f{print > f}' show.txt
for f in n/*.wgsl; do naga $f; done
```
Wanted: `loft check` runs naga on the expanded modules.

**Docs did not answer (A).**
- "Is `--trim-leading-samples` 70000 or 70500?" Section 4 of the rework says 70500; `check.js` and the task say
  70000. I used 70000 (140 ticks x 500).
- "Does the `w` of a place also gain what a source writes straight into `Heard` (the jets, the vent)?" The vessel
  does it for the jets and `listen.loft` says w is per place, so I assumed yes. Not checked by ear or number.
- "May a `param` feed `ring(modes: ...)` or `places:`?" Not stated. I did not try.
- "What happens to an `AudioEvent` row whose time is past the end of the block?" `ring.wgsl` breaks at the first
  such row, so rows have to be in time order within a tick. Only found by reading `modal.wgsl`; nothing in the
  contract table says rows must be sorted.

**Bakes (A).** `crystal`, `bright`: both ran on the first try. 0 wasted.
