# What Loft's sound libraries gave this study, and what they lacked

The owner asked: "do we need more loft std libs on sound? Anything there holding us back?" Yes, three
modules. The study wrote about 1,900 lines of JavaScript and Python. About 1,100 of them are general
physics or tooling, not specific to this shot, and a scene author should be able to import them.

## What was used from Loft

| Used | Where | For |
|---|---|---|
| `mixSpatial` (64 lines) | `stdlib/audio/spatial/propagation.js` | Every source: ear delays, Doppler, head shadow, the obstruction of the glass. It was the only stdlib code called. |
| The event → body → space model | `design_docs/audio_meta_engine.md` | The structure of every engine: an event with real quantities excites a body, which radiates to a listener. The doc proposes the interfaces (contact impulse in N·s, modal participation, cavity), but none exists as code. |
| Meters | `tools/audio_qa/spectral_metrics.py` (FFmpeg LUFS, 4× true peak), `math_critic.py` (clicks, mono-fold notch), `tools/loft-verify/serenity-audio.py` | Every gate on the page |

## What was not usable, and why

| Exists | Why it did not help |
|---|---|
| `stdlib/audio/bus.loft` + `bus_commit.wgsl`: GPU `AudioEvent` rows, top 32 events per tick | It is GPU-only and feeds the binaural spatializer, not a body. The impulse is loose (`vel_energy`), not N·s. The film's sound is baked offline from a recorded replay. |
| `tools/loft-audio` `Body<N>` (`primitives/body.rs`): a resonator bank | Modes are typed in by hand (Hz, Q). Nothing derives them from geometry and material. There is no mode shape, so a strike's position cannot select modes. It is Rust with no JS or `.loft` binding. |
| `tools/loft-audio` `Chamber`, `Helmholtz` (`primitives/chamber.rs`) | They are lumped, with one resonance and no spatial modes. Heat input is a scalar J, with no Rayleigh coupling to a mode. |
| `stdlib/audio/core/fdtd3d.wgsl` + voxelizer | In principle this could compute the bulb's gas modes from its SDF. It needs the GPU path and a voxel grid per temperature, which is too heavy to iterate in a study. A mode extractor on top of it would be useful later. |

## What was written by hand

| Hand-written | Lines | General or scene-specific |
|---|---:|---|
| Cylindrical-shell modes from h, R, plate speed; contact spectrum; split pairs (`quartz.js`, shell half of `vessel.js`) | ~150 | General: any shell or plate |
| Gas-cavity modes from R, L, T; Rayleigh gain; delayed heat-release feedback; temperature-tracked pitch (`thermoacoustic.js`, gas half of `vessel.js`) | ~200 | General: any duct, bulb, burner or tube |
| Gas–shell coupling by wall-overlap integral (`vessel.js`) | ~40 | General |
| Resonator integrator with time-varying poles, saturation and pickups (`vessel.js`) | ~70 | General |
| Replay → events in listener space, tick dither, per-tick control interpolation, fixed-point radiation with reference-gain correction (`film.js prepare`, `common.js`) | ~130 | General for any GPU simulation recorded at a tick rate |
| Crackle (power law + Omori), N-wave spark, image sources, Polack tail, flamelet noise (`crackle.js`, `spark.js`, `flamelet.js`) | ~240 | General sources |
| BS.1770 integrated loudness in JS, linear stem split and loudness solve, cache, clip cutting, page (`render.js`) | ~290 | General tooling |
| Tonal fraction, onset ACF, momentary loudness, chamber shape, spectrograms (`analyze.py`) | ~310 | General tooling |
| Fork of the shipped mix: throat, iris, jump, return (`film.js`) | ~340 | Scene-specific. It exists only because `sound.js` hard-wires the chamber into `bakeScore`. |

## Gaps, ranked by work saved here and reuse elsewhere

1. **Modal body from geometry and material.** `stdlib/audio/body/modal.js`, with a `.loft` facade
   `modal.loft` for the shape tables, beside `stdlib/audio/spatial/propagation.js`. About 250 lines.
   - **In:** shape kind (cylindrical shell, rectangular plate, bar, sphere); dimensions and thickness (m);
     E (Pa), ρ (kg/m³), ν; the mount's loss as a T60(f) law (s); asymmetry split (fraction).
   - **Out:** a mode table `{f Hz, T60 s, shape(surface point) → participation}`, and a bank with
     `strike({t s, point, impulse N·s, contact s})` and `step()` → pressure at named pickups (Pa at 1 m
     scale).
   - **Contact:** duration from Hertz contact between the two materials, so hard and soft strikes need no
     hand-picked durations.
   - **Saves here:** all of quartz and the shell family. **Reuse:** bells, hull plates, armour, crates,
     glass, the cockpit panels.
2. **Cavity and duct modes with heat release, coupled to a body.** `stdlib/audio/body/cavity.js` beside
   it, and later a Rust twin next to `tools/loft-audio/src/primitives/chamber.rs`. About 300 lines.
   - **In:** cylinder, box or sphere dimensions (m), wall admittance or Q, and gas temperature T(t) (K) →
     c = 20.05·√T; heat-release events `{t, position m, energy J, duration s}`.
   - **Choice of drive:** a Rayleigh gain from the coherent heat release, or a delayed response
     (τ s, saturation).
   - **Out:** mode table, mode amplitudes, pressure at points (Pa).
   - **Coupling:** `couple(cavity, body, kappa)` computes the wall-overlap matrix.
   - **Saves here:** the whole thermoacoustic family and the coupled vessel. **Reuse:** engines, burners,
     the throat, rocket nozzles, caves, pipes, a creature's chest.
3. **Offline event bus for recorded simulations.** `stdlib/audio/events.js`, the CPU and offline
   counterpart of `stdlib/audio/bus.loft`, using the same row meaning. About 150 lines.
   - **In:** a replay of ticks `{hz, rows}` with typed events `{kind, id, t, position m, impulse N·s or
     energy J}`; a camera track.
   - **What it does:** deduplicates first contacts, dithers inside the tick, and moves events into listener
     space. It provides `radiate(point, dry)` along the moving camera path and interpolates controls per
     sample.
   - **Saves here:** `prepare`, `common.js`, and the reference-gain trick used three times. **Reuse:** every
     film baked from a GPU swarm, crowd or ragdoll sim.
4. **Film meters and the audition page** as one tool. `tools/audio_qa/film_meters.py` beside
   `spectral_metrics.py`, plus `tools/audio_qa/audition_page.js`. About 300 lines.
   - **Meters:** momentary and integrated BS.1770 without FFmpeg; true peak; per-cue mono-fold notch;
     tonal fraction; onset autocorrelation.
   - **Page:** the linear stem-split loudness solve, and a clip and page builder.
   - **Saves:** `analyze.py` and half of `render.js`.
5. **Stochastic sources:** crackle with power-law energies and Omori aftershocks, N-wave spark with image
   sources, combustion noise. `stdlib/audio/sources/*.js`, about 250 lines. They are useful, but each is
   small and easy to rewrite.
6. **A stem-preserving master.** The shipped return, DC trap and envelope sit inside `bakeScore` with the
   chamber hard-wired, so the study had to fork 340 lines to swap one stem. A `master(stems)` that is
   linear and takes named stems would make any stem swappable. About 80 lines. This could move into
   `scenes/orbital_burn/sound.js` itself; it need not be stdlib.

## What is holding us back, beyond missing modules

- **The simulation does not export physical quantities.** Strikes carry no momentum and flashes carry no
  energy. Every engine invents its impulse: J = 0.65–1.4 × (1 + pressure), and q(t) is borrowed from the
  light envelope. The design doc's contact row (impulse N·s, patch duration, materials) is the right
  contract. The swarm's collect pass should write impulse and heat into the replay so the sound stops
  guessing.
- **No CPU sound core is shared between JS, `.loft` and Rust.** `propagation.js` and `propagation.loft`
  are the one piece written twice. The modal and cavity modules should start as JS (the film and Web Audio
  use JS) with a `.loft` table facade, not as a third copy in Rust.
- **No listening path for agents.** Every judgement here was made from meters, and round 1's ear-free pick
  was wrong. The study cannot fix this. It is a reason to make variant pages cheap (gap 4), so the owner's
  ear is used often.

## The three to build first

1. **`stdlib/audio/body/modal.js`**: geometry and material → modes → strike bank.
2. **`stdlib/audio/body/cavity.js`**: gas modes with temperature, heat-release drive and body coupling.
3. **`stdlib/audio/events.js`**: replay → events → excitation → moving-listener radiation.

With these three, `vessel.js` would shrink from 298 lines to about 40 lines of parameters, and the next
scene would get bodies and cavities without writing physics.
