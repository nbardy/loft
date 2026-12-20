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

**F21. A dispatch of the wrong file with unused hole arguments compiles and bakes.** I copied `vessel.loft` to
`opening.loft`, added `strike: shell_law, place: place` to the dispatch lines, and left the file name as
`"vessel.wgsl"`. `loft check` passed, the bake ran, and the stems came out as plausible music: the strike weight, the
80 microsecond contact and the vent hiss never ran, because `vessel.wgsl` has no `{{STRIKE}}` hole. I found it only
when I read the `dispatch` lines again while fixing something else. Both A bakes were wasted (2 of 10). Now
`bake.js` refuses a dispatch argument whose `{{HOLE}}` the shader lacks:

```loft
dispatch("vessel.wgsl", "sources", 1, bus: "../../../../stdlib/audio/bus_rows.wgsl",
  noise: "../../../../stdlib/audio/noise.wgsl", levels: levels, throat: throat_law, strike: shell_law, place: place)
```
Wanted: an error for an argument no `{{HOLE}}` receives (and for a `{{HOLE}}` no argument fills, which I think it already
reports). The generated-module check also needs "a metric moved when I changed the knob": the bright stem's band
shares did change between the wasted and the real bake (1-8 kHz 3.0 to 3.6 %), but I only knew to look because
the shape I expected was missing.

**F20 (correction).** `loft check` does look at bindings: it caught `Sprites` having a different row stride than the
WGSL struct (E520 "has the wrong type for `Sprites`", "match ... the table row stride"). It does not look at WGSL
syntax or types, and the message does not say which side is wrong or which field.

**Bakes (A).** First pair (`crystal`, `bright`): wasted, F21. Second pair, from `a_opening.loft` (the committed A):
both ran. 2 wasted, 2 good.

### Step B: stop inventing numbers (the swarm publishes physical units)

Fork: `swarm_sound.wgsl` (375 lines of the film's `swarm.wgsl` plus 25 marked `SOUND`). Proof that the motion is the film's:
`bake.js dump` of `scenes/orbital_burn/swarm.loft` and of the fork, 800 frames from the same start, `Vessel`, `Sprites`
and `Flies` read back and compared word by word (`use1/identity.json`):

| table | compared | same | differ |
|---|---|---|---|
| `Vessel` (the whole state row) | 40 words | 40 | 0 |
| `Sprites` (first 4 of 5 vec4 per row, 3072 rows) | 49,152 | 49,152 | 0 |
| `Flies` (first 9 of 10 vec4 per row, 3072 rows) | 110,592 | 109,884 | 708, all in word 25 (`link`) |

`link` is the head of the cell's neighbour list, set by `atomicExchange` in the order threads run, and read only to
add and OR commutative terms, so its order is scheduling, not motion. I did not run the film's swarm twice to show
it also differs from itself; that is unverified.

**F22. Sharing the hull between roar and pulse costs the pulse's lean on the glass.** F8 said the hull exists twice so
that only the pulse leans on the glass (`if j == 4 && pulse == 1 { return 0.2 * low_out(l) }`). Step C needs one body,
so I merged the two banks (modes 129 instead of 135) and dropped the lean, because a mode's output at place 4 is the
sum of everything driving it, and I cannot say "the pulse's share". The roar and the pulse now push the same two
places:

```wgsl
// One bank: the roar and the pulse push the same two places. The pitch is pushed once.
Push[s] += vec4f(roar + pulse, 0.0, pitch, 0.0);
Push[N + s] += vec4f(roar + pulse, 0.0, 0.0, 0.0);
```
The study's lean was in the owner's sound (pulse rings the glass). I removed it; it is a change to the sound, not a
refactor. Wanted: a push that carries a name (roar, pulse), so a shape can say "this path hears only the pulse".

**F23. Publishing one number from the simulation means forking its whole shader.** To publish the ember's speed at the
glass I had to copy `swarm.wgsl` (375 lines), widen two rows (`Fly` 9 to 10 vec4, `Sprite` 4 to 5) in the WGSL and
in `opening.loft`, and keep it identical by hand (F1 again). The additions are 25 lines:

```wgsl
let closed=(*a).gap-gap;
(*a).sound.x=closed/dt/sqrt(1.+wallSlope*wallSlope);   // contact speed along the glass normal, m/s
(*a).sound.y=(*a).gap/closed;                          // fraction of the tick at which it touched
...
let light=a.glow*(1.-a.escape);                        // heat release of an ember inside the glass
a.sound.w=(light-a.sound.z)/dt;                        // its rate, 1/s
a.sound.z=light;
```
Wanted: the simulation declares what it publishes for sound (`publish(contact_speed, ...)`), and the table grows
without a fork.

**F24. One number into the swarm cost four dispatch lines.** The rim spread (Step D) is a param. The swarm takes it
as a hole `{{RIM}}()` filled by a function, so `feed`, `drift`, `signal` and `collect` each gained `, rim: rim_law`
although only `inject()` (called from `feed`) uses it (F3 again), plus `fn rim_law() -> f { rim }`. A param cannot
be named directly in a shader.

**F25. The event log is a sorted queue and the doc does not say so.** `ring` stops at the first row whose time falls
after the block, so one row at `at >= 500` hides every later row of the same tick. A contact fraction of exactly 1.0
(touch at the very end of the tick) would have done it, so I clamp: `min(sp.sound.y, 0.998)`. Nothing in the contract
table (section 4) mentions that an author must keep rows inside the tick or in order.

**F26. The swarm's "speed at the glass" is the closing rate of its own `gap`, which includes the afterimage swell.** The
gap is wall minus ember minus a "swell" term for the ember that has already flashed; most strikes are driven by
that term, so "normal speed" is the speed of the swarm's optical breathing, not of a body moving. It is the
simulation's own number and it is what I used; whether it is physical is the swarm author's question.

**F27. F4 again, but smaller.** The new source pass is 130 lines, 34 fewer than the vessel's: the ember list
(`EMBERS`, `LIT`, `PULSE`) is gone because the swarm now publishes `dQ/dt`. Words of state still addressed by
number: `word(3u)` warm, `word(4u)` bloom, `word(10u)` last rate, bands at 12, 16, 20, 24 and the vent voices at 64.

**F28. F10 again: the five levels are stale.** `roar_gain`, `bloom_scale`, `blast_gain`, `throat_k`, `throat_sat` were
fitted to the study's invented sources. The bloom now sums the swarm's light, the pulse is dQ/dt, and I left the
levels as they were. Result (`physical` against the vessel with its invented sources, `rework1`, same low_gain 29.93):
rms 50.6 against 31.9, hit 226.7 against 154.6 (+3.3 dB), hit at 3.96 s against 4.00 s; band shares move by under
1.5 points. So the roar and hit are about 3 to 4 dB louder with the same numbers; no level was refitted.

**F29. Every constant I still had to invent (`opening.wgsl`, top).** None of them comes from the simulation.

| constant | value | what it stands for | effect |
|---|---|---|---|
| `EMBER_KG` | 0.002 kg | mass of the ember that strikes | impulse = mass x speed; scales every strike |
| `STRIKE_UNIT` | 0.002 N s | impulse that rings a mode at amplitude 1 | with the mass it sets the strike's level; chosen so the mean strike is about the study's 1.0 (mean 0.92, 0.30 to 1.66) |
| `HEAT_J` | 1.0 J | joules per unit of flash energy | only labels the heat event row; not used by any sound |
| `BLOOM_FLOOR`, `BLOOM_SPAN` | 15, 40 | the roar is silent below 15 embers' light, full at 55 | the study's numbers for brightness-crossing embers; now applied to summed light |
| `PULSE_K` | 0.005 s | push per unit of dQ/dt | set so one ember's pulse peaks where the study's did |
| smoothing: gas warm 0.5 s, bloom up 0.3 s and down 1.2 s, activity 0.25 s | | the study's | kept |
| gas pitch law `(700 + 2400 warm) / 844` | | the study's | kept |
| `roar_gain`, `bloom_scale`, `blast_gain`, `throat_k`, `throat_sat`, `low_gain` | fitted | F10, F18, F28 | stale |
| ember count in the sum: `light = glow x (1 - escape)` | | what counts as heat inside the glass | the swarm's own, but chosen by me |
| the pulse is half a tick (5 ms) late | | the rate is the swarm's mean over a tick | lag |

Not invented any more: each strike's impulse and instant, each ember's decay (the swarm's volatility is inside its
own glow), the flash list (the swarm's own energy), the heat release.

**Numbers (B), first 6 s.** `physical`: strikes 190 (the study's replay: 191; I did not find which strike is missing or why), flashes 2,574 (the swarm's own flash energy > 0;
the study's 793 counted brightness crossings of 0.65, a different thing), strike impulse mean 0.92.

**Bakes (B).** Two swarm dumps (original, fork) and one stem (`physical`). None wasted. Running total: 4 for A
(2 wasted), 2 dumps, 1 stem = 7.

### Step C: one ship (the throat on the hull's own modes)

`opening.loft` gained `chamber_level`, `throat_level` and `stem_per_film`; `opening.wgsl` computes the film's wheel stroke
(`film.js renderRest`, every constant copied: wheel rate, `load`, `power`, `flux`, `tremor`, `filling`, `stroke`, `drive`)
once per sample from the swarm's own `pressure`, `heat`, `thrust`, flash count and the camera's `inside`, and pushes it
on a new place 16. The keel (48 Hz, Q 4.7) and frame (92 Hz, Q 5.4) panels of the film are the hull modes 2 and 4 that
the roar and the pulse already drive (their frequencies and Qs are the same), so `hear(i, 16)` drives those two rows and
there is no panel in the throat any more:

```loft
if i == 2 && j == 16 { return resonant_gain(low_t60(2), 48000.0) * 0.172 / (hull_weight() * low_out(2)) }
if i == 4 && j == 16 { return resonant_gain(low_t60(4), 48000.0) * 0.114 / (hull_weight() * low_out(4)) }
```
and the third term of the film's body, `.052 * drive`, goes into `Heard[5]` directly. The film's body is the mode state
heard at place 5, the same pickup the roar and the pulse use (weight `0.7 low_gain`). Only the structure-borne part is
done: the iris, valves, ducts, servo, air and port stems of `renderRest` are not in the engine (not attempted).

**Measurement.** Three bakes of the same scene: `ship` (both on one hull), `physical` (B, chamber alone: the same scene
before the throat code), `ship-throat` (`chamber_level=0`: the throat alone). If sharing a body changed nothing the
stem of `ship` would be `physical + ship-throat`. Residual of `ship - physical - ship-throat`, left channel (right is
within 0.1 dB), `bake.js sharing`, `use1/sharing.json`:

| second | rms of `ship` | residual rms | residual / `ship` |
|---|---|---|---|
| 0-1 | 111.1 | 4.25 | -28.3 dB |
| 1-2 | 118.6 | 1.49 | -38.0 dB |
| 2-3 | 134.3 | 1.61 | -38.4 dB |
| 3-4 (the hit) | 158.6 | 21.27 | -17.5 dB |
| 4-5 | 164.9 | 3.90 | -32.5 dB |
| 5-6 | 151.6 | 4.69 | -30.2 dB |
| whole 0-6 s | | | -23.7 dB |

The throat as it sounds inside `ship` (`ship - physical`) against the throat alone: -0.04 dB over 0-6 s and -0.31 dB in
the loudest 400 ms (3.9 s).

**Answer.** The modes are linear and the coupling is a one-sample exchange, so for the modes themselves sharing changes
nothing: a drive added to a mode that is already ringing adds to its state, exactly as two separate copies would add
at the pickup. Everything in the residual comes from the one nonlinear stage, `vessel_throat`: the quadratic loss
`c += k c|c|` and the choked-flow `tanh` act on the sum of place 5, which now includes the throat body. Cross terms
`k a|b|` between the hit and the body are what the residual is (it is largest in the second of the hit, -17.5 dB, and
has a floor of -28 to -38 dB elsewhere where f32 rounding would be -130 dB or lower). I did not isolate the
nonlinear stage from the residual (that needs the pre-throat signal, which `listen` has cleared: F11 again), so
"comes from the throat pass" is an inference from where it is largest, not a separate measurement. The choke's
ducking of the throat during the hit is small, -0.3 dB, because the body is far below `throat_sat`.
What would make sounds on a shared hull interact more: a nonlinearity that is a property of the thing they share, not
of one pickup. In the film that is the iris retuning the bulb's air (Helmholtz f is c/(2 pi) sqrt(A / (V L)), with the
iris area A), and the choke at the mouth; both are at the throat, so anything the throat does to the sum is heard
as interaction. In the opening (0 to 6 s) the iris is shut (`Vessel.opening` stays 0 until flight), so nothing of
that kind happens; only the quadratic loss does.

**F30. The stem has no absolute level, so mixing a fixed-amplitude sound into it needs a hand conversion.** The film's
throat has a fixed amplitude (body about 0.1). The chamber stem is scaled by the page to a loudness (`gain_db`
-61.18 for the study's stem, from `metrics.json`). To put the throat into the stem at the film's balance I wrote the
conversion into the scene as a number: `param stem_per_film: f = 1820.0` = 1.59 (this stem's rms over the study's)
/ 8.74e-4. It is only right for the bowed shell and for the levels I left stale (F28). F10 again: a level borrowed from
another tool.

**F31. A source that must stay in one bank cannot be written once in two units.** `hear(i, 16)` carries
`0.172 / (hull_weight() * low_out(2))` because the throat is heard at place 5, whose weight is the low layer's
`0.7 low_gain`, so the push has to undo the pickup's weight to give the film's `.172`. If `low_gain` changes the throat
changes unless the scene divides it out again, which it does by calling `hull_weight()` in two files. Wanted: a push
in newton-like units and a pickup in metres, so the same push means the same thing under any pickup.

**F32. Per-sample state of a source is again 40 hand-numbered words** (F4): the throat added the wheel phase, flux,
tremor, two band states and the last pressure and thrust, at words 28 to 40. `wheel`, `flux`, `tremor` are three
floats that `film.js` keeps in `let`.

**What the throat's `inside` costs:** `inside(CameraTrack[tick].eye_time.xyz)` is evaluated twice a tick in two
passes (the vessel's `throat` entry has the same function): F5, a scene constant (the camera's distance to
(0, 0, -1.79)) written twice in WGSL and once in the microphone law in `.loft`.

**Bakes (C).** `ship`, `ship-throat`. None wasted. Running total 9 (A 4, dumps 2, B 1, C 2).

### Step D: the swarm follows the rim

Change in the sound's scene: one new param, `rim`, default 1.45, and one line of the fork: `a.depth = pow(depth, rim)`
(was `pow(depth, 1.45)`). With depth uniform on 0..1 and 1 at the glass, an ember can only touch the glass when its
depth exceeds about 0.8 (the swarm's `gap` needs `swell * smoothstep(.38,.98,depth)` to beat `1 - (1 - .009/wall)(.026 + .943 depth)`).
The share of embers deeper than 0.8 is `1 - 0.8^(1/rim)`: 14 % at 1.45, 43 % at 0.4 (three times); deeper than
0.7: 22 % at 1.45, 59 % at 0.4 (over half).

Prediction, written before the bake: `rim=0.4` gives 570 strikes in 0 to 6 s (range 450 to 650) against 190; flashes
within 15 % of 2,574; the hit stays at 3.96 s within 0.1 s and its level within 1.5 dB; the 150-1000 Hz energy share
(the shell) rises from 2.25 % to 4 to 7 %; no sound file is edited, only `--set rim=0.4`.

**Result (D).** `ship` (rim 1.45) and `rim` (`--set rim=0.4`), same scene file, same everything else
(`use1/ship.json`, `use1/rim.json`; strikes and flashes by second from the events log):

| | `ship` rim 1.45 | `rim` 0.4 | prediction |
|---|---|---|---|
| strikes 0 to 6 s | 190 | 556 (2.93 x) | 570 (450 to 650): hit |
| strikes per second, s0..s5 | 1, 50, 14, 10, 98, 17 | 16, 109, 41, 41, 293, 56 | |
| flashes 0 to 6 s | 2,574 | 2,075 (-19 %) | within 15 %: missed |
| flashes per second | 265 270 245 661 665 468 | 117 293 181 257 904 323 | |
| stem rms | 141.4 | 129.5 (-0.8 dB) | |
| hit (loudest 100 ms) | 277.5 at 3.96 s | 218.0 at 4.16 s (-2.1 dB) | within 0.1 s and 1.5 dB: missed |
| 150-1000 Hz energy share | 2.25 % | 2.12 % | 4 to 7 %: missed |
| 1-8 kHz energy share | 0.30 % | 0.38 % | |

The strike count followed the geometry as predicted. The rest missed, for reasons the data show and I did not
anticipate: the swarm's ignition wave moved from about 3 to 4 s to 4 to 5 s (flashes per second peak in s4, not s3),
so the hit moved 0.2 s and fell 2 dB; the 150-1000 Hz share did not rise because the `ship` stem holds the throat,
which is 132 rms of the 141 and fills that band, so three times the strikes is not visible in a share of the
sum (the shell's own energy is not separable from this stem; I have no spare bake to render the chamber alone with
`rim`). The roar and the pressure pulse followed the simulation without an edit to a sound file: they are driven by
the swarm's heat release, which fell with the number of flashes.

**F33. A sound does not know what the roar's floor means when the swarm changes.** `BLOOM_FLOOR = 15` (embers' light
that must burn together before the roar starts) is a constant of the old swarm's counts. It happened to still
produce a hit at 4.16 s with the rim spread, but nothing in the scene says what it should do if the swarm doubles,
so "the sound must follow the simulation, whatever it becomes" is true of strikes (they come from contacts) and of
the pulse (from heat) but not of the roar's threshold.

**F34. The hit cannot be asked for.** "A deep bass explosion at the same time" is `hit_trim` (a multiplier) and the study's
`blast: 16` (the hit's peak in units of the roar's rms, a statistic of the whole cue, F10). The scene has no way to say
"the loudest 100 ms is 12 dB above the roar's rms and it is at the ignition"; I can only turn a gain and read the
meter afterwards (`use1/*.json`: `hit_100ms_rms`, `hit_time_s`).

**F35. Nothing keeps a record of what a stem is.** To compare the stems I wrote `bake.js metrics` (one file per bake,
rms, peak, four band shares, the loudest 100 ms). A scene could say what it will print (strikes, flashes, hit).
`stages.json` rows hold a title and a note, not the `--set` list that made the stem.

**Bakes (D).** `rim`. None wasted. Total 10 of 10: A 4 (2 wasted), dumps 2, B 1, C 2, D 1.


## 18 Dec 2026: Use 2, the opening again (reworked engine)

Same scene, same author tools, on Rework 2: `opening.loft`, `opening.wgsl`, `swarm_sound.wgsl` (unchanged), `bake.js`.
Stems in `out/audio-engine/use2/`; every bake is one line of `use2/bakes.jsonl` (settings, queue seconds, bake seconds,
why). Written by the author who is not the engine's; the port took one pass and one `loft check`, and the first bake of
the port ran.

### Where each of F1 to F35 stands

| # | now | evidence |
|---|---|---|
| F1 | same | `swarm_sound.wgsl` is still a 396-line fork; the four swarm passes are still copied into `opening.loft` |
| F2 | same | `sound_tables(modes: 129, places: 17)`, `ring(modes: 129, places: 17, ...)`, `listen(places: 17, ...)`: places three times, modes twice |
| F3 | same | `dispatch("opening.wgsl", "sources", 1, bus: "../../../../stdlib/audio/bus_rows.wgsl", noise: ..., levels: levels, throat: throat_law, strike: shell_law, place: place, ship: ship_law)` is still two lines, twice |
| F4 | smaller | `var st = Mine[0]; ... Mine[0] = st;` replaces `word`, `keep`, `band_at`, `keep_band` and 14 `keep(..)` lines; `sources` is 120 code lines against 151 |
| F5 | same | `Push[4u * N + s]`, `Heard[5u * N + s]`, `j == 16` in `hear`: bare integers in two files |
| F6 | same | `low_hz`, `low_q`, `low_out` are still if-chains |
| F7 | smaller | `if i == 0 && j == 0 { return 1.0 }` where it was `resonant_gain(low_t60(0), 48000.0)`; one place still needs it (F36) |
| F8 | same | roar and pulse still share one hull; keeping them apart is still a second copy |
| F9 | same | nothing in the engine changed this; the swarm fork still supplies the numbers |
| F10 | same | `param roar_gain ... throat_sat` are the same six, still set from `reference.json` |
| F11 | same | no library tap; the opening needed none this time, so not exercised |
| F12 | gone | 2.6 to 13.5 s per bake, median 3.75 s (was minutes); the GPU queue is now the wait (F41) |
| F13 | same | `tanh` still spelled by hand in `.loft`; see F37 for what the WGSL `tanh` did |
| F14 | same | `* 6.9077553 / 6.91` is still in `shell_t60` |
| F15 | smaller | `if !shell_alive(i - 6) { return [0.0, 0.0, 0.0, 0.0] }` once in `mode`; was one predicate in three functions. The count 129 is still compile-time |
| F16 | same | `shell_law()`, `shell_law_misc()` still return v4 read by position |
| F17 | same | `fn kind(v: f) -> u` still turns a float back into a choice; I did not try `param shell: u` |
| F18 | same | `low=crystal` / `low=bright` still read `use1/gains.json`, computed from the JavaScript engine |
| F19 | smaller | the 64-voice table is gone: voices are read back from the event log the same pass writes (`vent_start[voices] = i32(round(e.pos_time.w * RATE))`); picking the nearest glass place by hand remains |
| F20 | same | `loft check` still does not read WGSL; `bake.js validate` (naga over `loft show`) is mine and now runs before every bake |
| F21 | same | an argument no hole receives is still accepted; `bake.js holes()` still catches it |
| F22 | same | the pulse still cannot lean on the glass alone |
| F23 | same | no publish mechanism; still a fork |
| F24 | same | `rim: rim_law` on four dispatches |
| F25 | smaller | a late row is skipped instead of hiding the rest of the tick, but a contact fraction of 1.0 would still be lost, so `min(sp.sound.y, 0.998)` stays |
| F26 | same | the swarm's own question |
| F27 | smaller | as F4: the offsets are gone, the 12 scalars have names (`st.warm`, `st.bloom`, `st.wheel`) |
| F28 | same | levels not refitted |
| F29 | same | every constant in that table is still in the file |
| F30 | same | `param stem_per_film: f = 1820.0` |
| F31 | smaller | `if i == 2 && j == 16 { return 0.172 / (hull_weight() * low_out(2)) }`: the engine's factor is gone, undoing the pickup weight is not |
| F32 | smaller | as F4: `st.flux`, `st.tremor`, `st.wheel` |
| F33 | same | `BLOOM_FLOOR` is still the old swarm's count |
| F34 | smaller | a hit can now be asked for in dB (`bake.js dial`), but only as the loudest 100 ms, and it moves everything else with it (F38) |
| F35 | smaller | `bakes.jsonl` and `NAME-dial.json` keep the settings, seconds and metrics of every bake; `stages.json` still holds only a title and a note |

Counts: gone 1, smaller 10, same 24, worse 0.

### New entries

**F36. Noise sent as a force needs the decay factor taken out again.** `ring` now applies `1 - r^2` to every force push,
so the wall's band noise (pushed on `x` as a force, so that it drives only the shell modes and not the roar's `y`
turbulence) arrives too quiet, and `hear` has to cancel it:

```loft
# The wall's push is band noise: ring applies the decay factor to a force, so divide it back out (friction log F36).
if j == 4 { return 0.5 * shell_project(i - 6) / sqrt(resonant_gain(shell_t60(i - 6), 48000.0)) }
```
That is F7 reversed: `hear` is plain for tones and pressures and still needs the decay time for noise. Wanted:
`Push.w` (or a flag on the place) saying "this is a noise level", so `hear` is `0.5 * shell_project(k)`.

**F37. A `tanh` that overflows is NaN on the GPU, and the failure names nothing.** The throat's choke was
`c = law.y * tanh(c / law.y)`. The dial's first probe (`hit_trim=4`) made `c / law.y` pass 44 and the stem held NaN. The
only message was `error: non-finite audio sample in WAV stream` (no pass, tick or sample), and the bake was one of the
four wasted. The fix is mine and bit-identical elsewhere (`dial/clampcheck.wav32f` equals `physical.wav32f` byte for byte):

```wgsl
c = law.y * tanh(clamp(c / law.y, -20.0, 20.0));
```
Wanted: a `tanh` in the language that does not overflow (F13), and the stream error to carry the tick and the pass that
last wrote the sample.

**F38. `hit_trim` is a gain on the whole pressure pulse, not on the hit, and the choke caps the hit.** The pulse is
`dQ/dt` of every flash. The first second of the cue (rms 51 in `physical`) is pulse, and so is the ignition at 3.9 s
(rms 227), so a trim scales both. Two measured consequences:
- The choke ceiling is `throat_sat x (pickup 5 + pickup 6) = 12.56 x 35.9 = 451`; `physical` peaks at 469 and holds
  within 10 % of its peak for 17 ms at the hit. At `hit_trim = 4` with the ceiling left alone the ratio of the loudest
  100 ms to the rms of 0 to 3 s fell from 16.7 dB to 13.2 dB.
- With the ceiling opened with the trim (`tie=throat_sat`) the ratio stays at 16.7 dB at 4 x (16.4) and at the solved
  1.92 x (16.67). "The hit 6 dB above the rest" cannot be asked for with this scene's knobs at all.
```loft
fn levels() -> v4 { [roar_gain * roar_trim, bloom_scale * roar_trim, blast_gain * hit_trim, 0.2] }
```
Wanted: a push that carries a name (F22), or a pulse law that is nonlinear in `dQ/dt`, so "the hit" is something a
trim can reach without the first second.

**F39. A state row cannot be declared in `.loft` as the WGSL struct is, and the 8-buffer limit forced the vent voices out of it.**
The state is 12 scalars and 12 `SndBand` filters, 240 bytes. `.loft` has no array and no nested struct field, so the
row is declared by stride, with a name per v4 that means nothing to the shader:

```loft
struct MineRow { scalars_a: v4, scalars_b: v4, scalars_c: v4, deep: v4, jet_a: v4, jet_b: v4, wall: v4, sub: v4, valve: v4,
                 vent0: v4, vent1: v4, vent2: v4, vent3: v4, vent4: v4, vent5: v4 }
```
Reordering the WGSL struct changes nothing `loft check` can see as long as the size is 240 (F5 again). A second table for
the 64 vent voices would have been the ninth storage buffer of the pass (three read, six written), so the voices live in
the event log instead. That worked because their state is the impacts of the last 90 ms. Wanted: `struct MineRow` taken from
the WGSL (or the reverse), and a binding limit the schedule reports with the pass name.

**F40. Which mode is in which stage is a hand-kept contract in three places.** `ring(..., second: 5, third: 123)` counts
modes from the end; `mode`, `shape` and `hear` each test `i < 6`, with the hull at 1 to 5 and the bulb at 0. Moving a hull
mode means editing the call and three functions, and a mode in the wrong stage is silent (it hears the bulb one sample
late, which here is -67 dB, so nothing would show). Wanted: `mode(i)` returning the stage as its fourth component, and no
`second` or `third` on the call.

**F41. The wait for the GPU is now the whole cost and `bake.js` has to separate it.** A bake is 2.6 to 13.5 s (median
3.75 s); the queue behind other workers was 0 to 9 minutes (3,048 s over 25 bakes). `agent-build` prints the wait on stderr
only, and `bake.js` reads it from there to report `queue_s` and `bake_s` separately. Wanted: the tool's own record of
queue and run seconds. (A dial solve of 7 probes took 28 s of bake and, on a busy morning, over 20 minutes of wall.)

**F42. The dial's two knobs did not measure what their names said.** `rms03` ("roar level") did not follow `roar_trim`:
at 4 x it rose 3.1 dB, because the first second is pulse. A roar metric has to be taken where the roar is alone (1 to 3 s),
and there `roar_trim` 3.29 gives +6.0 dB, not 2.0. The knob multiplies the roar push and the wall gust, and the
pulse and the shell strikes sit in the window too. Wanted: the same as F38; a roar that has a stem of its own.

### Use 1 against Use 2: the same sound?

Sample by sample over 0 to 6 s (`bake.js compare`, `use2/*-vs-use1.json`), residual = Use 2 - Use 1 in dB of the Use 1
stem's rms, correlation per channel:

| stem | L residual | R residual | correlation | worst second |
|---|---|---|---|---|
| physical | -66.8 dB | -66.8 dB | 0.9999999 | -62.8 dB (4 to 5 s) |
| ship | -75.9 dB | -75.9 dB | 1.0000000 | -72.6 dB |
| rim | -77.7 dB | -77.6 dB | 1.0000000 | -73.4 dB |
| crystal | +4.5 dB | +4.5 dB | 0.168 | not a twin |
| bright | +4.7 dB | +4.6 dB | 0.178 | not a twin |

Prediction written before the bake: physical at -40 dB (-35 to -50), ship and rim about -38. Missed by 27 to 38 dB in
the good direction. I expected the one-sample exchange between the bulb and the hull to show at 0.3 to 0.8 degrees on
about a third of the hull's drive; the residual is the same absolute size in `physical` and `ship` (0.023 on rms 50 and
141), so it is a fixed error of about 0.02 stem units, in both stems, not a fraction of the signal: f32 summation order
in the new `gather`, plus that small phase. Nothing is above -30 dB, so nothing else needs explaining. `bowed` (the same
settings baked twice) equals `physical` byte for byte: bakes are deterministic.
`crystal` and `bright` have no twin: Use 1 baked them in step A from the study's invented strikes (191 strikes, 793
flashes); Use 2 drives them from the swarm's own numbers (190, 2,574), as `physical` does. Their metrics, for what they are
worth: crystal rms 5.1 to 7.8, hit 24.0 to 35.2; bright rms 20.0 to 31.7, hit 97.1 to 142.4; the 1 to 8 kHz share of bright
3.56 % to 1.92 %. The ear should not compare them with Use 1.

### Use 1's leftover: the chamber alone with `rim = 0.4`

`rim-chamber` (no throat in the stem) against `physical` (rim 1.45, no throat), `use2/*.json`:

| | physical | rim-chamber | |
|---|---|---|---|
| strikes 0 to 6 s | 190 | 556 | 2.93 x |
| flashes | 2,574 | 2,075 | -19 % |
| rms (both channels) | 50.6 | 32.1 | -3.9 dB |
| 150-1000 Hz share | 2.40 % | 12.09 % | 5.0 x |
| 1-8 kHz share | 3.56 % | 16.51 % | 4.6 x |
| 150-1000 Hz energy (share x rms^2) | 61.5 | 124.6 | +3.1 dB |
| 1-8 kHz energy | 91.2 | 170.1 | +2.7 dB |
| loudest 100 ms | 226.8 at 3.96 s | 101.3 at 4.15 s | |

Use 1's prediction for the 150-1000 Hz share was 4 to 7 % (for the ship stem, where the throat hides it). Measured with
the throat out: 12.1 %, above the range. Three times the strikes adds 3 dB, not 4.7 dB, to the two bands: the band
energies include the roar's wall gust, which fell with the flashes (-19 %); I did not separate the two, so that is
unverified.

### Dial solves (`bake.js dial`)

| stem | target | knob solved | achieved | bakes | bake seconds |
|---|---|---|---|---|---|
| `hit-forward` | loudest 100 ms of 0 to 6 s = Use 1 `physical` + 6 dB (53.11 dB re 1) | `hit_trim` 1.920, with `throat_sat` x 1.92 | 53.10 dB (-0.01) | 6 | 41 |
| `roar-forward` | rms of 1 to 3 s = `physical` + 6 dB (31.59 dB) | `roar_trim` 3.292 | 31.64 dB (+0.04), hit 227 to 230 (+0.1 dB) | 7 | 28 |

Prediction before the hit solve: trim 1.8 to 2.2 (hit); roar_trim 2.0 (roar). The hit's trim landed in range; the
roar's missed (F42). Misses on the way: the ratio target (hit 6 dB above the rms of 0 to 3 s) is unreachable (F38), and
`roar` measured over 0 to 3 s does not move (F42), so four bakes were thrown away. Solves bisect log(knob) and stop within
0.1 dB. `hit-forward` is not "a harder hit": the whole pulse track is 6 dB up (rms of 0 to 3 s +6.05 dB), with the choke
ceiling opened by the same factor, and that choice (opening the film's mouth) is the owner's, not mine.

### What is left, ranked

1. **The levels still come from the JavaScript engine (F10, F18, F28, F30).** Six `--set` numbers, three `low_gain` values and
   `stem_per_film = 1820` are borrowed. A dial solves a target by bake; it cannot say what level a pascal is. A unit at the
   microphone would remove the largest list in this file.
2. **No cross-scene reuse (F1, F23, F24).** 396 lines of swarm are a fork, a parameter costs four dispatch lines, and the
   fork must be re-verified by hand each time the film's swarm changes.
3. **Integers shared by two languages (F5, F39, F40).** Places, stage ranges and the state row are agreed by counting; a slip is
   silent or, at best, -67 dB.
4. **The hit has no identity (F8, F22, F38).** A push cannot carry a name, so "the hit" and "the roar" cannot be dialled apart
   by a trim, and the choke ceiling decides the loudest 100 ms.
5. **Checks that stop at the language boundary (F20, F21, F37).** WGSL is not validated by `loft check`, an argument no hole
   receives is accepted, and a NaN names no pass.

### Counts, Use 1 against Use 2

Measured; Use 1 from `git show 52812a0e:...` (the last commit touching either file).

| | Use 1 | Use 2 |
|---|---|---|
| `opening.loft`, lines (total / without blanks and whole-line comments) | 243 / 180 | 247 / 180 |
| `opening.wgsl`, lines (total / same) | 246 / 205 | 220 / 175 |
| `sources` entry, code lines | 151 | 120 |
| `bake.js`, lines | 246 | 375 (adds validate, compare, dial) |
| wall seconds per bake, queue excluded | not recorded (Rework 1: 3 to 4 min for the 13 s cue, F12) | median 3.75, 2.6 to 13.5 (22 timed bakes) |
| queue wait per bake | not recorded | 0 to about 9 min; 3,048 s over 25 bakes |
| bakes | 10, 2 wasted (F21) | 25 of 40; 4 wasted, 2 checks (below) |

`.loft` did not get shorter: three lines of `MineRow` and a stage comment cost what the removed `shell_alive` tests and
`resonant_gain` factors saved. The WGSL lost 30 code lines (the state words and the vent voices).

Engine names an author must know:
- Use 1: schedules `audio_bus_tables`, `push_and_heard`, `ring`, `listen` (4); functions `shell_hz`, `shell_shape`,
  `t60_of_q`, `resonant_gain`, `hiss_gain`, `radiation`, `hash2`, `hash3`, `first_draw` (9); WGSL `AudioEvent`,
  `AUDIO_KIND_IMPACT`, `AUDIO_KIND_HEAT`, `AudioBusMeta`, `SndBand`, `snd_band`, `CameraTrack`, `frame` (8); tables `Push`,
  `Heard`, `AudioEvents`; holes `place`, `mode`, `shape`, `hear`, `mic`; conventions: push `x`/`y`/`z`; strike place = `places`;
  `hear` carries the decay factor; events time-ordered and inside the tick; bodies exchange one sample late; `listen`
  clears `Heard`; place `w` sign; 8 buffers per pass.
- Use 2: schedules `audio_bus_tables`, `sound_tables`, `ring` (with `second`, `third`), `listen` (4); functions as Use 1 minus
  `hiss_gain` (8); the same eight WGSL names; tables `Push`, `Heard`, `AudioEvents`; the same five holes; conventions: push
  `x`/`y`/`z`; strike place = `places`; stages by index order; `Hz <= 0` is absent; `ring` applies the decay factor (and noise
  needs it back, F36); a row later than the tick is skipped; `listen` clears `Push` and `Heard`; place `w` sign; 8 buffers.
  One name fewer, one convention fewer in the list that matters (the delay), one more (stage order).

Numbers invented by the author (not from the simulation or the JavaScript engine): `EMBER_KG` 0.002 kg, `STRIKE_UNIT`
0.002 N s, `HEAT_J` 1, `BLOOM_FLOOR` 15, `BLOOM_SPAN` 40, `PULSE_K` 0.005 s, the 0.998 contact clamp, the 64-voice cap and
9-tick look-back (new in Use 2, from the 90 ms hiss), the `tanh` clamp 20 (new), `tol` 0.1 dB and bracket 1 to 4 of the dial
(new). Unchanged from Use 1: the table of F29, none removed.

Numbers borrowed from the old JavaScript engine: `roar_gain`, `bloom_scale`, `blast_gain`, `throat_k`, `throat_sat`
(from `reference.json`); `low_gain` 29.93, 4.64, 18.81 (`gains.json`); `stem_per_film` 1820; the hull modes' `low_hz`, `low_q`,
`low_out`; the shell's `shell_law*` rows for three shells; the wheel constants (31.2, 9.4, 6.0, 23.0, 0.55, 0.00084, 0.00019,
0.21, 0.58, 0.39, 0.23, 0.24, 0.31, 0.98, 0.252, 0.29, 0.46); `0.172`, `0.114`, `0.052`; the microphone law (0.64, 3.26, 0.32);
`6.91`; the radiation corner 800 Hz; the smoothing times 0.5, 0.3, 1.2, 0.25 s; the gas pitch law 700, 2400, 844; the vent
envelope (0.003, 0.011, 53, 0.063, 0.09). No change from Use 1.

Bakes wasted (4): `hit-forward-p0` at `hit_trim=4` (NaN, F37); the same probe after the clamp, without the choke tied
(13.2 dB, showed the ceiling, F38); with it tied (16.4 dB, showed the ratio cannot move, F38); `roar-forward-p0` on the
wrong metric (F42). Checks, not wasted: `bowed` (determinism, byte-identical to `physical`), `dial/clampcheck`
(clamp changes nothing, byte-identical).

Unverified: that the residual floor of 0.02 comes from `gather`'s summation order (I did not isolate it); that the band energy
shortfall at `rim = 0.4` is the roar's gust; the `u`-typed `param shell`.

## 19 Dec 2026: the roar's tear

The owner heard "a little tear and crack on the sort of fire roar" in `use1/crystal`, `use1/bright` and `use2/rim-chamber`.
Nobody can listen, so the tear was found by measurement (`out/audio-engine/roar/tear/`: pictures, `proof.json`,
`predictions.md`). What it was: on the film's swarm (`rim` 1.45: crystal, bright) the ignition wave at 3.93 to 4.00 s drives
the throat 4.6 x past its choke (pre-throat peak 27.8 against the 13.3 the study's law was fitted to). The choke's
small-signal gain falls to -57 dB for about 20 ms, so the roar riding on the wave is cut out (the tear) and the wave is
flat-topped (the crack); the throat adds distortion at -6.4 dB re the low layer in 20 to 160 Hz (the study: -21.4 dB). Most
of the overdrive is a sub-20 Hz swell that the pulse should not have: on `rim` 0.4 (rim-chamber) the throat stays linear
but that swell is the stem's largest band, 56 rms in 3.9 to 4.4 s against 15.7 for the roar's 20 to 48 Hz. Fixed in the
scene (`opening.wgsl` VENT_HZ, SMOOTH_HZ; `opening.loft` `throat_scale`); shells, strikes and jets bit-identical.

**F43. Two `--set` of one name: the first wins, silently.** `bake.js run ... levels throat_k=0` baked the reference
`throat_k`, because `levels` expands first and the compiler takes the first match:
```rust
// crates/loft-passes/src/pipeline/mod.rs, apply_overrides
if c.comptime && let Some((_, v)) = overrides.iter().find(|(n, _)| n == &c.name.name) {
```
The "throat linear" bake came back byte-identical to the base and said nothing. `bake.js` now keeps the last value of each
key; the compiler should refuse a name set twice. One bake wasted.

**F44. A mode of `ring` holds a static push as a static output, so a source that pushes a rate radiates infrasound.**
`ring` steps `z <- r e^{i theta} z + x e^{i theta}` and is heard as `Im z`: a held `x` leaves a held `Im z` (the DC gain is
about 1 / (2Q) of the resonant gain), and the response above the mode falls only 6 dB per octave. The pulse pushes heat
release rate, which is mostly below 10 Hz:
```wgsl
let pulse = level.z * PULSE_K * mix(st.rate, rate, u);
Push[s] += vec4f(roar + pulse, 0.0, pitch, 0.0);
```
so the bulb and the hull carried a swell that a bulb open to its throat cannot hold, and the throat's choke clipped on it.
The scene now vents the pulse (`x - lowpass(x)`, twice, at 10 Hz) by hand, with a three-float state appended to `MineRow`.
Wanted: a mode that says what it radiates (pressure of a vented volume, a plate's acceleration) so a push cannot come out
as a static offset; or `ring` documenting its DC gain beside the "steady push comes out near its own level" sentence.

**F45. The pulse is linear between ticks, so its slope has a corner at every tick edge, and only a tap shows it.** Taken on
the pulse alone (`roar_trim=0`) the push's second difference has 621 outliers, all within 2 samples of a tick edge; in the
stem the bank and the roar hide them (no 96 Hz line above its neighbours: the lines are notches, -11 to -14 dB). A one-pole
at 150 Hz makes the slope continuous (267 curvature steps remain, 247 at edges). Wanted: an interpolation helper for per-tick
simulation values (a C1 or band-limited reconstruction), since every source written against a 96 Hz simulation meets this.

**F46. The throat's law only holds at the scale it was fitted to, and nothing in the scene knows that scale.** The study set
`k = harmonics / peak` and `sat = choke * top` from its own loudest moment (`engines/low.js`); `reference.json` carries the two
products as absolute numbers (F10, F28). When the pulse changed (Use 1) the low layer's peak doubled and the same numbers
became a hard clip. `opening.loft` now scales both by a measured ratio:
```
fn throat_scale() -> f { 17.72 / 13.34 }
fn throat_law() -> v4 { [throat_k / throat_scale(), throat_sat * throat_scale(), 0.0, 0.0] }
```
That ratio is the film swarm's vented peak against the study's; it is the next stale number (F33's kind). Wanted: the
throat's law written relative to a running measure of its input (a peak follower), or the choke's ceiling as a physical
pressure the scene computes.

**F47. Isolating a component needed a bake per component, and the per-place signal was there all along.** `listen` keeps
`Carried` (place, sample, L and R) per tick; streaming it gives every place's contribution at the ears, and their sum is the
stem to 5e-5. That, a five-row `tap` pass (pre-throat low layer, bulb push, pitch, wall push, a glass place), and two bakes
with a dial at 0 did what F11 asked for. `bake.js run` streams both with `TAPS=1`. The throat is a pure function of its
input, so its counterfactuals were computed offline from the tap (model against GPU: 1e-5) instead of baked.

Bakes: 14 (base, `lin` wasted by F43, pulse alone, roar alone, three fixes, two befores, three finals, pulse alone final,
crystal with `hit_trim` 0.78). Unverified, and inference rather than measurement: that the choke clip is what the owner heard
as the tear in crystal and bright, and that the sub-20 Hz swell is what they heard in rim-chamber (its throat never clips);
nobody listened to the fixed stems.

## 19 Dec 2026: scoring the cut

Use 3: `scenes/serenity_studies/sound/engine/cut/` (`interior.loft`, `interior.wgsl`, `timeline.json`, `score.js`). One scene of
the cabin heard from inside (52 modes, 8 places), baked once for the inserts, and an assembly that lays it and the opening's chamber
on a picture's frames. Bakes: 6 for the cut (crystal and bright chamber, three interior, one with a cue moved); 40 allowed. The
scene took the first compile and the first bake. Ranked by what cost me most.

**F48. A strike carries no body, so the body went into the geometry.** A strike row reaches `shape(i, STRUCK, p)` as a position and
nothing else (`emitter_id` is in the row, `shape` cannot read it). Plate, tube and lever are three bodies, so the scene decides
which one a point belongs to, and every strike has to be placed on its body:
```
fn body(p: v3) -> u {
  let dp = length(p - plate_c())
  let dt = length(p - tube_c())
  let dl = length(p - lever_c())
  if dl < dp && dl < dt { return 2 }
  if dt < dp { return 1 }
  0
}
```
plus `plate_strike(a, b)`, `tube_strike(phi, zeta)`, `lever_strike(xi)` (three one-line functions) so the source pass puts each point on a body
and the shapes accept it. Bodies 0.2 m apart is as close as this works. Wanted: `shape(i, j, p, body)` where `body` is the row's
`emitter_id`, so a strike names what it hit.

**F49. Below its first mode a driven structure has no response, and a hum is below the first mode.** The ballast hum is 120, 240, 360 Hz
into a plate whose first mode is 501 Hz at Q 68. `ring` rings only the modes, so the plate's heard hum is the stiffness-controlled tail
of those resonators: 38 dB under the push (hum_gain 300 gave a 13 peak where the target was 0.1), and the 120 Hz fundamental is
the quietest of the three. A real plate under a ballast moves with the force. I added a place for the ballast housing and wrote the
quasi-static share straight into `Heard`:
```
Push[PLATE * N + s].x += lamp.x * on.x * hum;        // the resonant part (what ring gives)
Heard[BALLAST * N + s] += lamp.z * on.x * hum;       // the part below the first mode (ring has none)
```
and tuned the two against each other by ear-less measurement (hum_gain 1.5, direct_gain 0.03: both about 0.02 rms). Wanted: a
compliance term per body (`mode` could return a fifth number, the static gain below the first mode) so a sub-resonant push is heard.

**F50. A cue table reaches the scene only through a source pass, and the pass must agree with `ring` on which tick owns a sample.**
`ring` rounds an event's time to a sample, takes it if that sample is inside the tick and skips it silently if not. A writer that
partitions by `floor(t * 96)` loses an event that rounds into the next tick (0.4 sample before the edge: written in this tick, rounded
into the next, skipped by both). `opening.wgsl` avoids it with `min(frac, 0.998)`. I made the sample index the owner, in three places:
```
let idx = i32(round(c.y * RATE));
if idx >= first && idx < first + i32(N) { strike(&end, pos, idx, impulse, contact, id); }
```
(and `f32(idx) / RATE` as the row's time so `ring` rounds back to the same sample). Wanted: `loft-tools dump --tables AudioEvents=rows.bin`
with the cursor set from the file, so a recording of events needs no pass, or `ring` itself carrying the event to the tick that
contains its rounded sample.

**F51. The same fixed envelope had to be written twice: once by the driver as knots, once by the scene as a reader.** Lamp on and off,
the hull tone's per-shot level, the lever's travel: each is a piecewise-linear function of the clock with ramps (no step at a tick
edge). The driver writes rows `[kind, t, a, b]` (`timeline.js` `cues()`, 40 lines with validation) and the scene reads them:
```
fn knots(kind: f32, t: f32, count: u32) -> vec2f {  // 12 lines: the last knot at or before t, the first after, a linear mix
```
It runs per sample over every row (64 x 500 per tick, 1,300 ticks, one thread: 10 s of bake, mostly this). Wanted: an envelope table in
`stdlib/audio/` (rows of time and value, a reader that keeps its place), the way `AudioEvents` is the table for strikes.

**F52. Copy of the hull, a third time.** The five hull modes (frequency, Q, pickup weight) are in `vessel.loft`, `opening.loft` and now
`interior.loft`, 21 lines each (`low_hz`, `low_q`, `low_out`), because a scene cannot import another's functions (F1). A fix to one is a
fix to three, and nothing says they must agree. Wanted: F1's relative `use` of a scene's `fn`, or the hull as a `stdlib/audio/` body
that a scene instances.

**F53. The stem has no level, again, and now two stems disagree by 32 dB.** The page's chamber gain is -45.7 dB (its stem is in the
study's units, 1820 per film unit, F30); the interior stem, in film units, needs -14.0 dB. `interior_gain_db` is set by measuring
(insert span 8 LU under the opening) in `score.js --solve` (a 25-line bisection over a full render of the master), not by anything
the scene knows. Invented levels in the interior, all against one hull tone of rms 0.09: rumble 0.5, hum 1.5 and 0.03, buzz 15,
click 0.05 times weights 2.5 and 2 (false start) and 1.5 and 24 (catch ping), friction 0.008, detent 0.12, stop 3.2 (strike) and 1.35
(thunk). Three bakes with `--table Carried` and a 25-line script gave per-place rms and peaks (F47 again). Wanted: F10's unit
(pascals at a place, pascals per full scale at the microphone), so a stem arrives at its level.

**F54. `listen` ignores the camera-cut flag, so a microphone change between shots is 10 ms of Doppler.** `binaural_spatializer.wgsl`
crossfades on `CAM_FLAG_CUT`; `listen.wgsl` never reads `right_flags.w`, and `knot()` interpolates the eye between ticks. A per-shot
microphone is a jump (0.6 m from the plate to 0.5 m from the lever, 7 m apart): the delay changes by 20 ms in one tick. I did not hear
it because the lamp and the lever are silent at the cuts by construction; that is a property of this timeline, not of the engine.
`camera()` in `timeline.js` writes the jump as it is. Wanted: `listen` drops the history (or crossfades) on a cut row, as the
binaural path does.

**F55. The tick-edge rule for a camera row count is read, not stated.** `listen` clamps to `arrayLength(&CameraTrack) - 1`, so the rows
after what a file uploads are zero rows that a knot interpolates toward. `opening.loft` declares 2048 rows for 1729, harmless because
its cue ends before the zeros. I declared `ticks_cap: 1400` and write all 1,400 rows (the last mic held), and `score.js` reads that
number out of the `.loft` with a regex to size the file (`/ticks_cap: (\d+)/`, 3 lines). Not observed to fail; wanted: `listen` clamps
to the last row the upload wrote.

**F56. No free bar, no `cosh`, and a phase that drifts in f32.** `modal.loft` has `shell_hz`, `plate_hz`, `cavity_hz`, not a bar, so the
lever's three modes are 12 lines in the scene: `bar_f` (the formula in the comment, 2 lines), `bar_bl` and `bar_sigma` (the constants
4.730041, 7.853205, 10.995608 and 0.982502, 1.000777, 0.999966 by hand) and `bar_at` with `cosh` and `sinh` from `exp` (F23: no `tanh`
either). A 120 Hz hum held as `sin(2 pi 120 t)` loses phase past a few seconds in f32, so the pass keeps the phase as an integer:
```
let ph1 = f32((ip * 120u) % 48000u) / 48000.0;   // ip = the sample index; 240 and 360 Hz the same way
```
Wanted: `bar_hz` and a bar shape beside `plate_hz`, and `cosh`, `sinh`, `tanh` in the language.

**F57. `bake.js`'s hole check and naga validation had to be copied (again) because they live in another worker's file.** `driver.js` carries
`holes()` (10 lines) and `validate()` (14 lines) copied from `bake.js`, plus a 4-line refusal of a `--set` name given twice (F43). Both are
about the engine's compile step, not about any scene. Wanted: `loft-tools dump` runs them (F20, F21 are both still open), so a scene's
driver is only the command line.

What the engine made easy, for balance: a new scene with 52 modes in 8 places compiled and baked first time (a bake is 9 to 11 s);
three bodies, a cabin and a hull sharing one bank with a second stage that hears the hull needed no engine change; a mode table from
the plate, shell and bar formulas matched its hand prediction (lever 996.5, 2746.5, 5384.5 Hz measured against 996, 2746, 5384).

Unverified: nobody has listened to the scored cut. The cockpit's lever cues (frames 62 to 74 of 90) are estimates, marked in the
timeline; the sign's cues are the brief's. The buzz at 120 Hz excites three tube modes near 1.85 to 2.1 kHz and little else; whether
that sounds like a discharge is a listening question.

## 19 Dec 2026: five roars

Five source laws for the low layer (`scenes/serenity_studies/sound/engine/roar.loft`, `roar.wgsl`, `roar.js`; spec in
`roar_sources.md`). Nothing under `stdlib/` or `crates/` changed. 44 bakes (4 to 11 s each, 0 to 6 minutes of queue).

**F48. The sources pass is at the eight-buffer limit, so every new piece of state went into one row, and the row's width is
spelled out by hand in two languages.** `vessel_sources` binds Vessel, Sprites, CameraTrack, AudioEvents, AudioBusMeta, Mine,
Push, Heard. The roars needed 37 more vec4 of state (two source slots, eight sector sources); a wrong row width is reported as
"WGSL binding `Mine` has the wrong type" with no sizes. The `.loft` side had to list each vec4:
```
struct MineRow { scalars_a: v4, ... pulse: v4,
                 x00: v4, x01: v4, x02: v4, ... x36: v4 }       # 37 names, written by a script; 53 rows = 212 words in WGSL
```
Wanted: `table(Mine, row: Source)` taking the layout from the WGSL struct, and a size in the error.

**F49. The number of places is a literal in five places and the strike index is one of them.** Adding the whirl's eight places
(17 to 24) meant 17 became 25 in `sound_tables`, `ring`, `listen`, and in `shape`, where `j == 17` means "struck at a free
position". Missing the last would not fail: a strike would read as place 17 and ring nothing.
```
if j == 25 { return shell_at(k, p) }                      # struck (= the number of places)
```
Wanted: `PLACES` (and `STRUCK`) as a name every hole can use, since `ring` already knows it.

**F50. Putting two modes in the hull's stage renumbers every glass mode.** A stage is a count of modes at the end of the bank
(`second: 5, third: 123`), so the bloom's two slow hull modes had to sit at indices 6 and 7 and the glass moved to 8..130:
```
if i >= 6 && i < 8 && !bloom_on() { return [0.0, 0.0, 0.0, 0.0] }
if i < 8 { return [low_hz(i), low_t60(i), 0.0, 0.0] }
if !shell_alive(i - 8) { return [0.0, 0.0, 0.0, 0.0] }      # was i - 6, in eight places
```
Seeds are by mode index, so a bowed shell's noise would change; crystal and bright have no noise, and roar 0 came out within
-133 dB of `opening` (935 482 of 1 250 000 samples differ, largest 1e-4), not bit-identical; the cause is not proven (summation
order after the shift is the suspect). Wanted: stages named by a tag the mode function returns (`[Hz, T60, hiss, stage]`), not by position.

**F51. One bad sample poisons the bank for ever and the bake says only "non-finite audio sample in WAV stream".** The spec's
furnace growth `pi f_H / Q_b (G Qn m - 1)(1 - |z|^2 / E_max)` is positive when both factors are negative (the mixture burnt,
the amplitude still over its ceiling): it ran away, a mode of `ring` kept the infinity, and the first notice was at the writer.
The fix is a line, the finding took a bake and a derivation:
```
let a = PI * e.fh / QB * (FURN_G * e.qn * m * (1.0 - en / EMAX) - 1.0);   // saturate the gain, not the damping
```
Wanted: `--check-finite` on a bake that names the pass and tick of the first NaN or inf in Push, Heard or Ring.

**F52. A source could not show its own intermediates to the tap, because the tap has no spare buffer.** To see the smoothed light,
pressure and heat per sample (what each law is fed) the sources pass writes them into Push place 2, which hears nothing, and
`tap` reads them back:
```
Push[2u * N + s] += vec4f(env.qn, env.xs, env.warm, 0.0);   // sources
Tap[5u * N + s] = Push[2u * N + s].x;                       // tap
```
Wanted: a `Probe` table every pass may write without counting against the eight.

**F53. `bake.js dump` still omits a pass called `ring`, which became six passes.** `--omit-pass ring` matched nothing, so a
swarm-only dump of the light I wanted (to set the roars' constants before the first bake) failed after a 6 minute queue and I
went without it; every constant here (`QREF` 40, `SECTOR_LIGHT`) is a guess. Wanted: `--omit-pass` taking a prefix, and a
dump that can name which tables to write without the others' passes.

**F54. `dial` is a bisection with two forced bakes at its ends; a linear level needs two bakes in all.** The roars' level (20 to
400 Hz rms over 0 to 6 s, before a throat that does nothing at this scale) is linear in the gain, so a secant lands in two
or three bakes where `dial` needs five to nine. `roar.js alone` is the secant, 12 lines:
```
k *= 10 ** ((target - sc.low400_db) / 20)          // bake again at k; stop within 0.1 dB
```
Wanted: `dial ... method=secant` for metrics in dB, and a `20 to 400 Hz rms over 0 to 6 s` metric in `dialMetrics` (it knows only
rms of 1 to 3 s, 0 to 3 s, and the loudest 100 ms).

**F55. A "line over its neighbours" is meaningless on an empty floor.** The first 96 Hz test read +56 dB at 288 Hz for the
reference itself: a crystal-shell mode within a bin of 288 Hz on a spectrum that holds nothing else there. Tick artefacts
(F45) show in the dense low layer, so the test is now 96 and 192 Hz, a line within 1 Hz over the median of bins 3 to 7 Hz
away; a tonal roar (the furnace, 20.7 dB) still reads as a line. Wanted: the line test as a library measure that knows what
a resonance's skirt looks like, not one more script.

**F56. A source that keeps two copies of its state has no way to write the law once.** The two source slots (`roar`, `roar_b`)
are copied in and out of the one row around each call, and the whirl reaches into the row itself:
```
var r = (*st).slot[k];
switch kind { case 1u: { comb(&r, e, g, s); } case 2u: { furnace(&r, e, g, s); } ... default: {} }
(*st).slot[k] = r;
```
Wanted: a row that is an array of structs a function can take by pointer into storage, or `Mine` rows by index with no copy.

Revision 2 of the roars (cascade combustion, burst furnace, jet-tailed bloom; whirl dropped) added these:

**F57. A table dump without `--stream` writes one row, silently.** The whirl decision needed the eight sector lights per tick;
`--table Vessel=FILE` alone gave the last state only (160 bytes), after a 6 minute queue. The flag that makes it per frame is the
one the audio bakes already pass:
```
loft-tools dump ... --stream --skip-render --fps 96 --frames 1390 --table Vessel=vessel-stream.f32     # 1390 rows of 40 floats
```
Wanted: a table dump says how many rows it wrote, and a one-row result for a many-frame run is a warning.

**F58. Everything the bakes read from `out/audio-engine/check/` can vanish, and only one of its files has a one-line recipe.** A disk
cleanup removed `camera.bin`; every bake then failed with "No such file" and my retry loop spent its tries on it. The camera
track is 6 lines in `check.js prepare` (the rest of `prepare` runs the JavaScript reference for minutes), so I copied them:
```
for (let k = 0; k < ticks; k++) { const {side, up, front, roll, eye} = lens(k / 96, 1200, 520, {}), c = Math.cos(roll), s = Math.sin(roll)
  cam.set([...eye, k / 96, ...front, 0, ...side.map((v, i) => v * c + up[i] * s), 1, ...up.map((v, i) => v * c - side[i] * s), 0, 0, 0, 0, 343], k * 20) }
```
Roar 0 came back bit-identical to revision 1, so the copy is the same track. Wanted: `check.js camera` as its own step.

**F59. `agent-build` gives up after 40 minutes and bake.js turns that into a thrown error, so a long script dies on queue weather.** While the disk gate (20 GiB)
held every GPU job, `exit 69` ended a six-step chain in a second each, with the earlier logs left looking like results. The chain
now retries a step up to 8 times (`chain7.js`, 8 lines). Wanted: `bake.js run` retries exit 69 itself, and `agent-build` names the gate (disk) in
the queue line, not only "waiting for pid".

**F60. The page matched every row's loudness, which hid how the three sounds sit against each other.** Only when the owner reacted to
another study did the measure exist: for the reference roar under crystal, over 0 to 6 s in 20 to 400 Hz, the roar is -14.0 dB against the film's own
background (throat, rotor, air, fizz), and the shell with strikes and the hit is +4.1 dB against the roar. Getting the three apart cost a shell-only bake per shell
(`roar_trim=0`), a band-rms in the page (a 20-line FFT copied in), and a decomposition that is only approximately additive:
roar-alone plus shell-only against the full stem is -46.9 dB, because the throat is nonlinear. Wanted: `ring` can write named source groups to separate
`Heard` rows, so a stem and its parts come from one bake, and the page reports part-against-part levels for every row.

**F61. The whirl's sectors move and `listen` does not show it.** The sector lights (words 12 to 19 of `Vessel`) run 0.01 to 0.9 and differ by 2 to 10 times between
sectors, yet the left-right level difference of eight independent wall sources is 0.4 dB, and 0.5 dB with each sector weighted by `(s / mean s)^2`. My reading, not tested:
the camera is on the axis, equidistant from every wall place, and below 400 Hz a head model gives almost no level difference, so only phase and delay cues remain and the
sources are independent noise. The whirl is dropped. Wanted: `listen` printing per-place left and right level, so "why no swing" is a table, not a theory (`Carried` has it, at 94 MB a bake).
