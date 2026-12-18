# Five roars for the firefly vessel

19 Dec 2026. Written before any of them is rendered. The owner's words: the roar "could be way more profound and
physical", and "we didn't seem to really explore that noise itself". The quartz shells and the rim swarm stay as
they are. Only the low layer's source changes: each roar below is one source law in the scene's source pass, pushing
the same places of the same ship (`scenes/serenity_studies/sound/engine/roar.loft`, `roar.wgsl`, chosen by `roar=`).

What the roar is today (`roar=0`, kept as the reference): band noise 22 to 140 Hz, silent until 15 units of light
burn together, pushed on the bulb's air (43 Hz, Q 4) and the hull (38, 48, 69, 92, 113 Hz, Q 5 to 7), plus the tick
rate of change of the swarm's light as a pressure pulse. Its level follows a threshold of the old swarm's counts
(friction F33), and nothing in it says how large or how hot the burning volume is.

## The vessel, in numbers every roar shares

| Quantity | Value | From |
|---|---|---|
| Bulb volume V | 0.27 m^3 | the study |
| Throat area A, diameter D, effective length l | 0.025 m^2, 0.178 m, 0.45 m | the study |
| Gas temperature T | 700 + 2400 w K, w the swarm's heat smoothed over 0.5 s | the study's law |
| Sound speed c | 20.05 sqrt(T): 582 m/s at 844 K | |
| Ratio of heats gamma, pressure p0 | 1.33, 101 kPa | hot combustion gas; invented |
| Density rho = p0 / (287 T) | 0.42 kg/m^3 at 844 K | |
| Bulb air resonance f_H = c / (2 pi) sqrt(A / (V l)) | 42 Hz at 844 K, rising as sqrt(T) | mode 0 of the bank |
| Heat release Qdot(t) | H times the swarm's summed light L(t), interpolated between ticks | the swarm fork; H = 1 kW per unit of light, invented, sets level only |
| Chamber overpressure x(t) | the swarm's `pressure`, 0 to 1 | `Vessel.pressure`; P_ref = 2 kPa per unit, invented |

Every sim quantity is interpolated linearly between ticks and then smoothed by one pole at 60 Hz before it scales
or differentiates anything, so no roar has a corner at the 96 Hz tick.

## 1. Combustion roar: unsteady heat release in a closed volume

A compact volume in which heat is released unsteadily is a monopole: `dp/dt = (gamma - 1) / V * Qdot'`. Turbulent
burning makes `Qdot = Qbar (1 + n(t))`, where n is the turbulence: flat up to a corner `f_c = u / l` and falling above
it. The burning region is the bulb (l = 0.3 m) and the gas turns at u = 6 (1.16 + x) m/s (the swarm's own
circulation law), so f_c is 23 Hz at rest and 32 Hz when the chamber is full.

```
n(t)   = unit noise, two poles at f_c, one zero at 2 Hz
q(t)   = Qbar(t) * n(t)                       W
push   = K1 * (gamma - 1) / V * dq/dt         Pa/s, on the bulb's air and the mount
direct = the same signal heard at the throat mouth, 20 to 500 Hz
```

The pressure spectrum is the derivative of n: it rises 6 dB per octave to f_c and falls 6 dB per octave above it, so
the roar is broad, not a band. Its level is proportional to the heat release itself, with no threshold: it is audible
from the first ember and swells with every wave.

## 2. Pulsing furnace: the bulb breathing

A burner in a volume with a neck can lock: outflow lowers the pressure, fresh mixture is drawn in, it burns after a
delay, the pressure rises again. The source keeps its own oscillator at f_H (the bank's bulb mode cannot be fed back
inside a tick, section 11 of the engine note):

```
z      <- exp(a / RATE) * e^{i 2 pi f_H / RATE} * z + seed noise          bulb pressure, complex amplitude
a      = pi f_H / Q_b * (G * Qbar / Q_ref * m - 1) * (1 - |z|^2 / E_max)  growth per second, Q_b = 4
dm/dt  = (1 - m) / tau_fill - m * |z|^2 / (E_max * tau_burn)              m: the share of unburnt mixture, 0 to 1
tau_fill = 0.08 + 0.4 w s,  tau_burn = 0.03 s
p(t)   = Im z, then p + 0.35 p |p| / sqrt(E_max)                          outflow is easier than inflow
```

It grows when there is mixture and heat, burns the mixture, collapses and refills: a chug. The carrier is f_H, 42 Hz
rising to about 46 Hz as the gas heats; the chug rate is `1 / (tau_fill + growth time)`, about 9 per second cold and
6 per second hot, so it slows and deepens as the chamber heats. The asymmetric outflow puts energy at 2 f_H and 3 f_H
(84 and 126 Hz), which is what a small speaker keeps. It pushes the mount (the hull answers) and is heard at the mouth.

## 3. Jet roar: hot gas through the throat

Turbulent mixing noise of a jet peaks at a Strouhal number of about 0.25: `f_p = 0.25 U / D`. The exit speed follows
the chamber's overpressure, `U = sqrt(2 P_ref (x + 0.3 Qbar / Q_ref) / rho)`, 15 m/s in the first second and about
110 m/s on the wave, so the peak moves from 20 Hz to about 150 Hz and back as the swarm breathes.

```
s(t)   = unit noise through a resonant band-pass at f_p, Q 0.9 (rises 6 dB/oct below, falls 6 dB/oct above)
level  = K3 * (U / U_ref)^3                    edge-tone (dipole) scaling, sixth power in energy
burst  = 1 + tear * b(t)^2, b = unit noise below 0.05 U / D   large eddies, intermittent
jet(t) = level * burst * (s + tear * 0.5 * s |s|)             steepened fronts: the crackle of a fast jet
```

`tear` is the control the owner asked for by ear: 0 is a smooth rush, 1 is torn. Two independent copies at the two
jet edges (places 7 and 8) give it width; a tenth of it leans on the wall and the mount.

## 4. Explosion bloom: the wave as one deflagration

The chamber integrates heat and leaks through the throat: `dP/dt = (gamma - 1) / V * Qdot - P / tau_v`, with
tau_v = 0.35 s. P is infrasonic (its energy is below 5 Hz): it is the push. It is not heard directly; it does three
audible things.

```
thump  = K4 * dP/dt, smoothed at 60 Hz        on the bulb's air and the mount: the modes ring at 38 to 48 Hz
roll   = K4r * P * r(t), r = unit noise 18 to 70 Hz    the leak is turbulent: a rumble that rolls off with P
swell  = every other push of this roar is multiplied by (1 + P / P_swell)
```

and two slow hull modes join the bank for this roar only (24 and 31 Hz, Q 12: the whole hull bending, 0.5 s of ring),
pushed by the thump, so the tail rolls on after the wave. The throat's quadratic loss, already in the scene, turns the
thump into odd harmonics at 115 to 145 Hz.

## 5. Whirl: the roar turns with the swarm

The swarm publishes its light in eight sectors round the axis. Each sector is its own combustion source (law 1,
with its own noise), heard from its own place on the wall at angle 45 k degrees, z = -1.75 m, 0.9 of the wall
radius. The camera, inside the bulb for the first three seconds, hears the fire move round it as the swarm turns;
the sum pushes the bulb's air and the mount as in law 1. Same spectrum as the combustion roar, different in space.

## Combinations for the page

- **Under crystal:** bloom (4) under combustion (1) at -6 dB. The crystal shell is sparse and long; it wants a slow
  floor and one event.
- **Under bright:** furnace (2) with jet (3) at `tear = 0.5`, -6 dB. The bright shell is dense and hard; a pulse and
  a moving rush sit under it without masking the strikes above 1 kHz.

Each roar's gain is solved by bake (the dial of Use 2) so that its stem's 20 to 400 Hz rms over 0 to 6 s equals the
reference roar's, on the rim swarm with the bright shell. The shells and strikes are untouched, so every stem has the
same glass over a different fire.

## Predictions (first six seconds, rim swarm, roar alone with the shell silent; shares of energy)

| Roar | 20-60 Hz | 60-120 Hz | 120-400 Hz | above 400 Hz | Mark that tells it apart |
|---|---|---|---|---|---|
| 0 reference | 80 to 90 % | 5 to 10 % | 2 to 6 % | under 2 % | the measured baseline |
| 1 combustion | 40 to 55 % | 25 to 35 % | 15 to 25 % | under 5 % | rms in 0 to 1 s within 12 dB of the rms in 3.5 to 4.5 s (no threshold) |
| 2 furnace | 55 to 70 % | 20 to 30 % | 8 to 15 % | under 3 % | a line at 42 to 46 Hz at least 15 dB over its neighbours; envelope modulation of 6 dB or more at 5 to 10 Hz |
| 3 jet | 10 to 25 % | 30 to 40 % | 35 to 50 % | 3 to 10 % | spectral centroid in 3.5 to 4.5 s at least twice that in 0 to 1 s |
| 4 bloom | 65 to 80 % | 12 to 20 % | 5 to 12 % | under 3 % | T60 of the low band after the wave at least 0.8 s (reference: under 0.3 s) |
| 5 whirl | as 1 | as 1 | as 1 | as 1 | left-right level difference swings by 3 dB or more in 0 to 3 s |

What a laptop keeps (level of the stem above 150 Hz against the whole): reference about -17 dB; combustion -8,
furnace -10, jet -4, bloom -12, whirl -8, each within 3 dB.

No roar may show a line at 96 Hz or a multiple more than 6 dB over its neighbours in any half second, and none may
have a sample-to-sample step statistic worse than the fixed reference's.

## Revision 2 (19 Dec 2026): the first render scored 11 of 49 cells, and the theory was wrong in three places

Measured, roar alone on the rim swarm (shares of energy in 20-60 / 60-120 / 120-400 / above 400 Hz; laptop keeps):
reference 73 / 16 / 11 / 1, -10 dB; combustion 85 / 11 / 4 / 0.3, -16 dB; furnace 99 / 1 / 0 / 0, -34 dB; jet
2 / 10 / 66 / 21, -1 dB; bloom 92 / 7 / 0.4 / 0, -34 dB; whirl 90 / 8 / 2 / 0.1, -20 dB, no rotation (0.1 dB).
Four of the five collapsed into the same 20 to 60 Hz hull band. Only the jet is a different sound.

What was wrong, and the corrected law:

1. **Combustion: the turbulence spectrum.** A two-pole roll-off above u / l = 25 Hz makes the pressure fall as 1 / f
   above 25 Hz; integrating 1 / f^2 over the bands gives 67 / 17 / 12 / 5 before the modes add their weight, which is
   what was measured. I mis-integrated when I predicted 40 to 55 %. The physics was also too coarse: heat release in a
   turbulent flame follows the cascade, falling as f^(-5/3) from the large-eddy rate u / l up to the rate of the
   smallest burning scale (the ember's own wake: 0.03 m at 15 m/s, 500 Hz), and only then steeply. The pressure is its
   derivative, so its spectrum RISES gently (f^(1/3) in power) from 25 Hz to about 500 Hz and falls above: the broad
   hump of a real furnace or blowtorch.
   ```
   n(t)  = unit noise shaped to f^(-5/6) in amplitude between f_L = u / l and f_s = 500 Hz (a cascade of four
           first-order shelves one octave and a quarter apart is enough), two poles above f_s, one zero at 15 Hz
   q, push, direct as before; the direct path is the same signal at the throat mouth at the level of the push
   ```
2. **Furnace: where the harmonics come from.** A pulse combustor is not a sine with a bent top. The mixture burns in
   a short burst once per cycle, near the pressure peak, and that burst of heat release is itself a monopole. The
   burst is already in the model as the mixture's consumption.
   ```
   burn(t) = Qbar * m * (|z|^2 / E_max) * max(0, cos(phase of z - pi/2))^6      W, one burst per cycle, a sixth of it wide
   direct  = K2d * d(burn)/dt, smoothed at 600 Hz, at the throat mouth and both jet edges
   push    = p(t) on the mount as before
   ```
   The burst train carries harmonics of f_H out to about 400 Hz, falling slowly: the putt of a pulse jet.
3. **Bloom: what a venting chamber sounds like.** The roll was a fixed 18 to 70 Hz noise band. The leak is a jet:
   law 3 driven by the chamber's own overpressure P, `U = sqrt(2 P / rho)`, `tear = 0`. After each wave the rush
   starts high (the peak near 150 Hz) and slides down as the chamber empties over tau_v: a falling whoosh over a
   thump. The fixed band is cut.
4. **Whirl.** No left-right movement was measured. Before any change, dump the eight sector lights for the first six
   seconds. If they are all near 1 (the swarm saturates them) or all equal, weight each sector by
   `(s_k / mean s)^2` normalised to sum 8; if they do move, find why `listen` does not show it. If neither gives
   3 dB of swing, the whirl is dropped and said so.
5. **Below 20 Hz.** Every push and every direct signal of every roar passes two first-order high-passes at 15 Hz, as
   the ignition pulse does since the tear fix.
6. **The 96 Hz test was the wrong instrument**: the hull has a mode at 92 Hz. Use the tear study's test: count
   curvature outliers (second difference beyond 6 sigma of its local 20 ms rms) and report the share that fall
   within two samples of a tick edge; chance is 1 %.

Predictions for revision 2 (roar alone, rim swarm, same level rule):

| Roar | 20-60 Hz | 60-120 Hz | 120-400 Hz | above 400 Hz | Laptop keeps | Mark |
|---|---|---|---|---|---|---|
| 1 combustion | 25 to 45 % | 12 to 22 % | 25 to 40 % | 8 to 20 % | -3 to -7 dB | 0 to 1 s within 12 dB of 3.5 to 4.5 s only if the swarm's light is: report the light's own ratio beside it |
| 2 furnace | 45 to 65 % | 15 to 25 % | 15 to 30 % | 2 to 8 % | -6 to -10 dB | harmonics of the 42 to 46 Hz line visible to the eighth; envelope modulation 5 dB or more |
| 3 jet | unchanged | | | | | |
| 4 bloom | 45 to 65 % | 12 to 22 % | 18 to 35 % | 2 to 8 % | -6 to -10 dB | spectral centroid above 100 Hz falls by a factor of 2 or more over the 1.5 s after the wave |
| 5 whirl | as 1 | | | | | 3 dB of left-right swing in 0 to 3 s, or dropped |

Below 20 Hz: under 3 % for every roar. Tick-edge share of curvature outliers: under 3 %.
