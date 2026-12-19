# Firefly lab: design

One page, `~/git/loft/out/serenity-studies/lab/index.html`, for the owner to tune the swarm by hand. This file is the
theory: written before the code, scored against the run in the last section.

## What runs

- **Simulation**: the study's forked Loft passes, `../camera/swarm.loft` + `../camera/swarm.wgsl` (the embers fork plus
  Dials row 265, the bulb-fill law). Compiled ahead by the existing binary (`target/lab/loft show ... --json --plan`,
  no Rust build), embedded in the page, run by WebGPU exactly as `orbital_burn/swarm-gpu.js` runs the original four
  passes: `feed`, `drift`, `signal`, `collect`, one chain per 1/96 s tick. Tables: Dials 266 rows, Vessel, Flies,
  Inbox (3072 x 128), Cells, Sprites, Trace (zeros: the lab never pins the drive).
  The Loft web runtime (`loft_web.js`) is not used: the existing lab does not use it either; the plan JSON is the
  bundle format. Nothing in the swarm is reimplemented; the CPU twin is not in the page.
- **Added around it** (host side, read only): a 128-lane recorder pass that writes 20 radial ring sums per tick into
  a history ring (the strip), and read-backs of Vessel and Sprites for the numbers.
- **Drawing** (mine, not the film's): embers use the film's own `ember.wgsl` (dot) and the study's `looks.wgsl` (all 18
  looks) through a port of `camera/motes.wgsl`'s vertex logic (sizes, streak, strikes). Left out: the hull, the sky, the
  film's hotChamber gas, the Chamber intake texture, the lighting transfer. Stand-ins: a lathe wireframe of the glass
  and its throat for guide rings, a ray-marched gas haze in the bulb, and the eight real arms (60,790 vertices, baked
  from `out/fitted-loft/Vertices.bin`, posed with `fitted-mesh.wgsl`'s `bend`/`swivel`) for the side views.

## Clock

Tick = 1/96 s. `Restart` clears the tables, runs the 140 lead ticks at once, and film time 0 is tick 140: same seed
(`0x413ea3` is set at tick 0), so two settings can be compared on one run. The film's drive (`flight` = 1, Dials row 1)
is on, as the film has it, so glow mix, cell size and arm hinge are the film's.
`Clock: loop` (default) restarts at 8 s, so the opening replays on its own with the same seed; the strip sweeps like a
scope. `Clock: free` holds the film clock at 7.0 s by sliding `lead` (Dials word 6) up one tick per tick after
film time 7: nothing in the swarm reads time except the cue sheet, the pilot restart and the launch ramps (valve from
8.85 s, power 12.96 s). (pressure then builds from the flashes, the arms open and the swarm thins: the film's own physics, not a bug).
`Clock: film` lets it run on: embers start leaving through the nozzle at about 9 s.

## Controls

"live" = read by the passes every tick; "seed" = only embers born afterwards feel it (Restart re-seeds);
"draw" = only the picture. Ranges are what the slider spans; marks on the slider: the film's value.

| group | control | range | film | unit shown | live? | one line |
|---|---|---|---|---|---|---|
| clocks | Spawn rate | 0-140 | 116 | /s | live (new embers) | How many embers are fed in per second: how crowded the chamber gets. |
| clocks | Clock speed | .05-1.5 log | .32 | Hz and s per flash | live | How often an ember flashes on its own; faster is busier. |
| clocks | Neighbour radius | .02-.25 log | .110 | units | live | How far a flash is felt; below about .05 the wave dies. |
| clocks | Pull | 0-.1 | .020 | % of phase | live | How hard a neighbour's flash drags a clock forward; 0 means no sync. |
| wave | Relay bias | 0-.6 | .22 | | live | How much faster ignition runs toward one side. |
| wave | Spin | -3..3 | .65 | rad/s | live | How fast that favoured side turns around the axis. |
| wave | Echoes | on/off | on | | live | A weaker flash comes back off the glass a moment after each flash. |
| wave | Relay speed | .05-2.5 log | 1/(1.09*1.65)=.556 | units/s; s to cross r=.315 | live | How fast the wave runs outward (Dials 261.x = 1/(1.09*speed) s per unit). |
| wave | Relay cap | 4-127 | 30 | ticks and s | live | Longest wait for a relayed ignition; too short and the front is clamped (the row warns). |
| wave | Relay quantum | 1-24 | 1 | ticks, Hz | live | 1 is smooth; larger makes the front advance in discrete shells. |
| wave | Pilot core | .03-.30 | .059 | units | live | Radius of the axis core the pilot ignites. |
| wave | Pilot cues | periodic / up to 4 times 0-7 s | periodic | s | live | When the pilot fires; times replace the periodic pilot until the last one. |
| flash | Glow linger | .3-4 | 1.0 | s from bright to a tenth: .046+.307*linger | live | How long a flash takes to fade to dark. |
| where | Spawn spread `edge` | .4-4 | .69 (the film's law) | | seed | Where embers sit across the disc: density ~ r^(edge-2); soft 1.3, even 2, rim 3. |
| seen | Glass gas | 0-1.5 | 1 | x film | draw | How much of the glass's own gas glow is drawn. |
| seen | Gas only near fire | 0-1 | 0 | | draw | 1 keeps gas only near the burning clusters. |
| seen | Cluster haze | 0-1.5 | 1 | | draw | The soft glow round each cluster of fire. |
| seen | Ember size | .5-2.5 | 1 | x | draw, side views | Side views only (as in the camera study). |
| seen | Ember brightness | .3-4 | 1 | x | draw, side views | |
| seen | Depth cue | 0-2 | 0 | | draw, side views | Near embers larger and brighter, far ones smaller. |
| seen | Strike marks | .3-4 | 1 | x | draw, side views | Brightness of the marks where embers hit the glass. |
| seen | Arms open | film / 0-1 | film | hinge units | draw, side views | 0 closed, 1 fully swung; "film" follows the swarm's own opening (about .02 at 2 s). |
| seen | Bulb fill | on/off | off | | live | Embers circulate over the whole bulb (Dials 265 = 1.74 +- .34) instead of z -1.49..-1.99. |

One-click rows (a choice sets the sliders under it; edit a slider after and the row shows `custom`):
where (film, soft, even, rim); timing (original, slow-small, slow-wave, beat, stepped, crackle, fizz, swell); flash
(2.5, 1.6, 1.0, .6); look (all 18); view (axis, beside, orbit); glass (film, clearer, clear); arms (film, a little .2,
half .45, wide .75); embers (film, bigger: 1.6 / 2.2 / depth cue 1 / strikes 3); bulb fill; echoes; stepped front
(quantum 12); pilot (periodic, beat cues .85 and 2.7). A second list holds every named variant of `../embers/variants.js`.

## State to Dials

`dials(state)` = `rig.dials()` words 0-19 (`spawnRate, speed, radius, pull, echoes, 1, lead, 0, 1, 0, 1.30, 76, 0,
-1000, -1000, 0, 0, bias, spin, 0`) + zeros for the 256 brush segments, then row 261 `(stretch, cap, quantum, linger)`
with stretch null = `min(1.65-.15*smoothstep(.32,.4,speed), .8/speed)`, row 262 the cues (or -1), row 263
`(1e4, 1, 139, 0)` (no pin), row 264 `(look, edge||0, pilot||0, 0)`, row 265 `(station mid, half)` or 0. This is
`studies.cjs dials()` word for word plus row 265; `settings.js` is shared by the page and the identity script.

## Compare, copy, link

Hold F: the film's original settings (timing, spread, flash, look, gas, size, arms; the view stays). Hold B: slot B
(`Keep as B`, K). The run keeps going, so only dynamics from then on change: it is a live flip, not a replay.
Copy settings writes a `variants.js` entry (`timing:{...}`, `look`), the camera-study `settings`, the view, and one
plain line of what differs from the film. The URL hash holds only the differences from the film (`#edge=3&look=17`).

## Identity check and predictions

`identity.cjs` runs the film settings natively through the embers `probe.loft` (record at tick K) and in Chrome through
the page, and compares at K = 140+96t, t = 1, 3, 5: Vessel pressure, light, charge, hinge, hinge speed, heat, opening,
live count, alignment, births; and per slot x, y, z, escape, glow, id.
Prediction: the passes are integer-atomic and order free, so the only source of difference is transcendental
rounding between Naga and Tint; on the same Apple GPU I expect **every integer (live, births, ids) equal and floats
equal to within 1e-5**, probably bit-equal. If a slot's clock flips, the difference would grow after t = 3; I will report that.
Performance prediction: 3072 slots, 27-cell neighbour search, about 1,300 live embers: 96 ticks/s sustained at 60 fps
on this Mac with the 0.5 ms recorder, the arms and the gas march costing most of the frame in side views.

## Result (scored, 18 Dec 2026, Apple GPU, Chrome headless)

- **Identity** (`identity.cjs`, film settings, t = 1, 3, 5 s = ticks 236, 428, 620): all ten Vessel fields (pressure, light,
  charge, hinge, hinge speed, heat, opening, live, alignment, births) **bit-identical**; all 3072 slot ids, z and escape
  bit-identical; x, y and glow differ in the last place in 94 to 127 slots (max 1.2e-7): sin/cos/exp rounding between the
  native compiler and Chrome's. Prediction: ids and integers equal (yes), floats within 1e-5 (yes, 80x tighter),
  "probably bit-equal" (no: x, y and glow are not, in about 3 to 4 % of slots). Nothing grows from tick 236 to 620.
- **Speed**: 96 ticks/s held (96 to 101) in every view; frames 17 to 28 fps with the GPU 98 % busy from other agents'
  jobs, so those frames are not a clean number (draw median 14 ms at 1500x900, 9.5 ms at 900x600 with the comet look).
  Prediction was 60 fps: not met under contention; the swarm itself costs about 1 ms of that.

## Glow curve (added after the owner asked for an editable curve)

Fork: `swarm.wgsl` / `swarm.loft` in this folder (a copy of `../camera/`'s with `drift`'s two envelopes replaced; `camera/` and
`embers/` untouched). Dials is 268 rows. Row 267 = (attack a, curve on, 0, 0); row 266 = (L, tFast, tSlow, wave).
Row 267.y = 0 (the film) takes the original two expressions unchanged. On:

    clock flash  pulse = smoothstep(0,a,age)       * ((1-L) exp(-dc/(tFast*kc)) + L exp(-dc/(tSlow*kc))),  dc = max(0, age-a-.004), kc = 13/(13+4*escape)*linger
    wave ignition hot  = smoothstep(0,a+.001,age2) * ((1-L) exp(-dw/(tFast*kw)) + L exp(-dw/(tSlow*kw))),  dw = max(0, age2-a-.025), kw = 7.5/(6+3*volatility)*wave*linger

(age2 = time since the ember's last ignition.) At the film's a = .021 the holds are the film's .025 and .046. The film's time constants
are 77 ms (clock, escape 0) and 110 to 170 ms (wave, mean 133 ms), so the film's wave/clock ratio is about 1.7, the default of `wave`.
The editor's handles (attack a, knee time tk and level K, seconds to 1% t1) give the numbers: tSlow = (t1-tk)/ln(K/.02),
L = (K/2) exp((tk-h)/tSlow), tFast = (tk-h)/ln((1-L)/(K/2)), h = a+.004: both parts equal (K/2 each) at the knee, the tail reaches 1% at t1.
Handles that would give L >= .9 or a tFast under 4 ms are refused. Copy settings writes `glowCurve:{attack,knee:L,tFast,tSlow,wave}` and `glowHandles`.

## Signal speed and wave distance (added after the owner's note that the signal should take time by distance)

Dials row 268 = (signal speed u/s, wave distance blend, any direction, 0); all zero is the film. In `signal` (forked `swarm.wgsl`):
- nudge: arrives at `tick + 1 + min(126, ceil(96*|d|/speed))` (speed 0 keeps `tick+1`). The ring holds 128 ticks, so with |d| < radius
  the slowest legal speed is `96*radius/126` (radius/1.31 s); the host raises anything slower to the limit (toast) and says so on the control.
  Log-space bound: a slot still receives at most one nudge per neighbour (a sender's next flash is at least 64 ticks later, its delay to a given
  receiver is the same), so the `strength()` sum bound is unchanged; the comment above it says so.
- relay travel: `(96*mix(|dr|, |d|, blend) + .09*96*|d|) * stretch` when blend or any-direction is set, else the film's expression; the
  outward-only test `dr > .004` becomes "or any direction and the two embers are apart" (so inward and tangential hops are allowed).
- The refractory test `cool` (no ignition within .54 of a clock period of the last one) is untouched and stops immediate ping-pong.
- The recorder also bins the glow of the outer half of the wall into 32 angles per tick (`Angles`), drawn under the strip.

## Recipes, glow mix, one flash

- `settings.js` holds `RECIPES` (slug, one line, patch) and `recipeState(slug)`; the integrated film can load a swarm by slug. Recipes set
  the swarm, curve, signal and look and leave the view alone. `rim-snap` is marked recommended.
- Glow mix (Dials row 269): the film's two sources are `pilotGain * hot * (.72+.28 vol)` (wave ignition, .84) and
  `pulse * (base + flicker * vol)` (clock flash, .46 and .12); the page can set the three numbers (zero allowed) and solo either one
  (drawing only, from `mirror.w`, the wave's share of the glow, passed to the sprite).
- **One flash** (Dials row 270 = on, energy, brightness level, spread; off is the film, original expressions unchanged):
  an ember only flashes. The clock wrapping and the wave igniting it are one event: `phase = 0; age = 0; energy = E * envelope`
  (an ignition fires the ember's own clock, so it next flashes on its own one period later). One envelope, `pulse` (the glow curve, or the
  film's exponential), time constants scaled by `13/(13+4 escape)` and a damped volatility factor `mix(1, 7.5/(6+3 vol), .35)`;
  one brightness `level + spread * vol`; no `hot` term. An ignited ember (age 0) nudges its neighbours like any flasher.
  Refractory: an ignition is accepted only when `age * rate > .54` (more than .54 of a cycle since the ember's last flash of either kind),
  so one just ignited, or just flashed on its own clock, ignores it; nudges keep the film's first-15%-of-a-cycle gate. The relay,
  the pilot's `center` test and the cue sheet are unchanged.
- Look 18, **fizzle** (`lab.wgsl`): temperature `T = 1.25 exp(-tau/(.38 cool))` of the time `tau` since the flash colours the burn
  (`fire(T)`: white-gold, orange, deep red); an irregular head shrinks and mottles as the glow dies; a sputter whose rate (5 to 25 Hz) and depth fall with the glow;
  up to five fine sparks in the first .1 to .26 s; below 4 px the mottling fades to its mean.
