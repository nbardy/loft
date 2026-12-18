# Firefly engines: physics and predictions

Written before the first render. Results are scored at the end.

## The shot, as the replay gives it

The camera sits on the axis in the nozzle (z = −2.19), looking up a fused-quartz bulb 0.845 m long whose
radius narrows from 0.433 m at the closed top (z = −1.354) to 0.09 m at the throat. The embers burn at
z = −1.49 to −1.99, 0.2–0.7 m from the lens. The camera does not move until 3.3 s, is 0.6 m from the throat
centre at 5 s and leaves the glass between 5.5 and 6.5 s.

In the first five seconds the replay holds 2 synchronized clock flashes, 58 at 0.823 s and 156 at 3.948 s,
each on the axis (mean radius fraction 0.09). Each is followed by an ignition front that relays outward: the
mean radius fraction of the flashing embers climbs 0.09 → 0.75 in 0.45 s, 4–17 flashes per 10.4 ms tick. From
1.5 s to 3.94 s there are no flashes at all. Strikes on the glass follow each front by 0.25–0.7 s
(1.09–1.52 s and 4.05–4.6 s, up to 6 per tick) and appear one at a time in between. The clock waves repeat
every 3.125 s (0.82, 3.95, 7.07, 10.20 s), because the pilot clock is 0.32 Hz. Heat climbs from 0.06 to 0.21
after the second wave.

## The "doot", predicted from the formula

The shipped strike voice is `sin(834·pitch·2πt)·e^(−47t) + 0.48 sin(2174·pitch·2πt)·e^(−72t)`, with pitch
0.83–1.17 + 0.085 × pressure, faded out at 63–90 ms. That is a pure sine at 692–985 Hz with a 21 ms
amplitude decay, one per strike, each on a random note. The flash voice is a 5–10 ms chirp that falls from
630–1110 Hz to 314–790 Hz under band noise, too short to hear as a note.

Prediction: the "doot" is the strike's 834 Hz quartz term. The first is at 0.72 s, before any flash. In the
quiet 1.9–3.9 s stretch there are 25 lone strikes, median interval about 0.07 s, range 0–0.29 s, and they
carry more than 60 % of the 400–1600 Hz energy there. They are irregular. The onset autocorrelation of the
strike stem stays below 0.3. What makes it read as "doot doot doot" is not a beat. It is a lone sine on a
new note every few tenths of a second, over a quiet bed. Measured peaks will match the formula within the
FFT resolution, about 10 Hz.

## The five engines

Each takes the replay and writes a chamber stem. Each is mixed with the unchanged throat, iris and jump and
passed through the shipped return and DC trap. The chamber gain is then set so that 0–5 s has the same
integrated loudness as the original.

### 1 · quartz: the vessel as a struck shell (modal synthesis inherited; the split-pair shimmer and the
"light is silent" rule are mine)

What is excited: the cylindrical quartz shell, h = 6 mm, R = 0.43 m, ring frequency 2.18 kHz.
f² = fb² + fs² (bending + stretching, Donnell–Love). For m = 1 the modes are 289, 325, 336, 433, 484, 556,
703, 846, 869, 1053, 1256, 1717 Hz. For m = 2 they are 478, 562, 625, 629, 741, 846, 892, 1157, 1564 Hz.
There are 22 pairs. Each degenerate cos/sin pair is split 0.15–0.4 %, so it beats at 0.4–3 Hz.
T60 = 2.2 s × √(300/f).

By how much: each strike is a 0.5 ms half-sine force. Its modal weights are cos(nφ)·sin(mπζ) at the
contact, times the contact spectrum. A flash heats the glass over 22 ms. That cannot reach a 289 Hz mode,
so light alone is silent.

What radiates and where the listener is: four points on the nozzle wall around the lens and two on the far
bulb. Radiation efficiency is f/(f + 800). A hull pickup on the nozzle mount fades out as the camera leaves.

What the spectrogram shows: no sound until the 0.72 s strike, then horizontal lines at the frequencies
above, ringing 1–2 s. They thicken at 1.1–1.5 s, hang through the gap and bloom at 4.05–4.6 s. The
landing comes 0.1–0.6 s after the 3.95 s flash, because the strikes come after it.

Numbers: flatness < 0.02, salience > 0.8, onset ACF peak < 0.15. Momentary peak at 4.2–4.7 s,
6–10 LU over the gap.

Risk: it is tonal by design. It could read as a wind chime, a singing bowl or a glass harmonica, which is
musical rather than physical. The 0.82 s ignition is silent.

### 2 · crackle: thermal fracture (crackling noise, Gutenberg–Richter and Omori inherited; per-flash
aftershocks tied to the ember's cooling, crack size setting both pulse width and flake pitch, are mine)

What is excited: the ember's crust. A flash heats it faster than heat diffuses.

By how much: a mainshock 5–40 ms after the flash, with E = 20 × Pareto(α = 1.65). Then 6–15 aftershocks
from Omori, (c + t)^−1.15 with c = 4 ms, over 1.6 s. Their energies are Pareto too, cooling as e^(−t/0.7 s).
A strike is a shatter: 8–16 cracks within 6 ms at 5× energy, plus a 0.3 s aftershock tail.

What radiates: each crack is a derivative-of-Gaussian pulse of width 22 µs·E^(1/3) and peak E^(1/3), then a
flake ring at 9 kHz·E^(−1/3), Q = 7. Each one is heard from its ember's position.

The spectrogram: broadband vertical streaks. Their density jumps at 0.82 s and 3.95 s and thins as 1/t. A
few big low pops come from the heavy tail. The gap is not silent: aftershocks from the first wave and the
strike shatters carry on.

Numbers: flatness > 0.3, salience < 0.4, ACF peak < 0.1. Momentary peak at 3.95–4.15 s, 10–15 LU over the
gap.

Risk: it could read as a Geiger counter, popcorn or vinyl crackle rather than fire. It also has the
highest crest factor of the noise engines.

### 3 · thermoacoustic: the hot gas cavity sings (Rayleigh criterion, Rijke tube and van der Pol limit cycle
inherited; gain from the measured coherence of the swarm's heat release, mode handover as the front crosses
the bulb, and pitch following the measured heat are mine)

What is excited: the gas modes of a closed cylinder, L = 0.845 m and R = 0.36 m. They are axial 1 and 2;
transverse (1,1) and (2,1) as split pairs; radial (0,1); and mixed (1,1,1).

By how much: T = 700 K + 2400 K × heat, with heat smoothed over 0.8 s, so c rises from 582 to about
695 m/s. At the start the modes are 344, 426, 548, 689, 707 and 887 Hz, and they rise about three
semitones as the chamber heats. The drive is turbulent heat release, with noise variance Σq²ψ². The gain is
G = |Σ qψ| / 60, with damping (πf/Q)(1 − G(1 − E)) and Q = 35. The 156-ember burst on the axis gives G ≈ 2.6
on the radial mode (J0 = 1 at the axis), so that mode self-excites and grows at up to 40 /s. The 58-ember
burst gives G ≈ 1, a resonant swell without a limit cycle. As the front reaches the glass, the transverse
modes (J1 is largest at the wall) take over.

What radiates: the standing-wave pressure at four points in the bulb, plus the camera itself, which sits in
the field while inside.

The spectrogram: faint lines in the gap from the steady glow. At 3.95–4.6 s they brighten by more than
15 dB and glide upward over 4–6 s. The colour shifts from the radial line (about 890 Hz) to the transverse
lines (about 430 and 710 Hz) during the front.

Numbers: flatness < 0.05, salience > 0.85, ACF peak < 0.15. Momentary peak at 4.1–4.5 s, more than 12 LU
over the gap.

Risk: a hum, organ pipe or bottle hoot. A tone every 3.125 s over the full film could feel like a slow
pulse; the opening has only two. Strikes are kept 28 dB down, so they do not "bonk" the cavity into
another doot.

### 4 · spark: discharges in a glass bottle (lab spark N-waves, the image-source method and Polack's
stochastic tail inherited; per-event images in the replay's own vessel geometry are mine)

What is excited: the air, by a discharge in each flashing ember. It is an N-wave, T = 80–250 µs, rounded
by a 14 µs Gaussian. A strike is a larger discharge, T = 400 µs.

By how much: amplitude 0.5–1 for a flash and 1.1–1.5 for a strike. The quartz reflects with β = 0.9. There
are 18 image paths: lateral images at 2iR + (−1)^i r, the closed top, and orders up to 2. The late tail is
noise whose energy is the running sum of spark energies, decaying with T60 = 0.35 s, set 6 dB under the
direct and early energy, band 340 Hz–6 kHz.

The spectrogram: sharp full-height vertical lines at each flash, with a short haze behind them. The waves
are a dense salvo across 0.5 s. The gap holds only lone strike snaps with 0.35 s tails.

Numbers: flatness 0.25–0.5, salience 0.3–0.6 (the 2R image spacing, 2.3 ms, gives a weak 430 Hz flutter),
ACF peak < 0.15. Momentary peak at 3.95–4.1 s, more than 12 LU over the gap.

Risk: the sparse lone snaps in the gap may read as ticks. The flutter may read as a "zing". True peak is the
most likely of the five to break −1.5 dBTP.

### 5 · flamelet: burning pockets (monopole combustion noise, p ∝ dq/dt, inherited; using the clock
synchrony as coherence, so N synchronized flamelets add as N while the roar adds as √N, and the quench on
cold glass are mine)

What is excited: the gas, by each ember's heat release q(t), which is its own light pulse.

By how much: the coherent part is 0.0015 × dq/dt. A single flamelet is a sub-40 Hz thump. The 156 in one
tick add to a whump about 156× one, against a roar about 12× one. The turbulent part is q(t) × band noise
around 180–880 Hz. A strike quenches its ember: q falls to zero over 6 ms (a smooth −dq/dt bump) with a 30 ms puff. Under it all
there is a steady roar of amplitude 3 × heat in 70–700 Hz.

What radiates: 24 fixed points in the bulb (6 azimuths × 2 radii × 2 heights), each heard along its own
moving path.

The spectrogram: a soft low bed (70–700 Hz) from 0 s. A whump below 60 Hz and a roar bloom at 0.82 s and
3.95 s, each decaying over about 0.8 s. The gap is a quiet, breathing bed with small puffs.

Numbers: flatness 0.15–0.4, salience < 0.4, ACF peak < 0.1. Momentary peak at 4.0–4.3 s, 8–12 LU over the
gap.

Risk: it could read as a gas burner or wind noise rather than fireflies. On small speakers the whump is
inaudible, so the landing relies on the roar.

### Considered and set aside

- Hot metal ticking: stick-slip of the vessel's clamps as they expand. Under a steady strain rate it is a
  relaxation oscillator, which is a metronome. It is also the hull's sound, not the swarm's.
- A photoacoustic pressure from the light curve: in this sealed bulb it is the linear part of
  thermoacoustic and the coherent part of flamelet, so it is already in both.

## Checks, predicted

| Check | Prediction |
|---|---|
| Variant 0 | Bit-identical to `out/fitted-loft/score.wav` (SHA-256). The linear split rebuilds it to < 1e-6. |
| LUFS 0–5 s | Every engine within 0.2 LU of the original by construction, checked independently with FFmpeg's meter. |
| True peak | Film ≤ −1.79 dBTP for all but spark, whose 0–6 s peak may reach −1 dBTP. |
| Clicks at start and joins | 0 HF click groups in 0–6 s. The first sample is 0, because the film envelope starts at 0. |
| Stereo correlation 0–5 s | Original about 0.8; engines 0.4–0.9, quartz lowest. |
| Transition at 5 s | Largest 100 ms momentary step in 4.6–6 s within 2 LU of the original's. Level after 5.5 s within ±3 LU of the original's. |
| Regularity | Onset ACF peak below 0.3 for every variant. The doot is not periodic, so this number cannot catch it; tonality (salience) is the discriminating number. |

## Results (first render, scored as rendered)

One change was made after the first render. The flamelet quench was an instantaneous step into an
exponential, which did not match the stated "q falls in ~3 ms". It is now a 6 ms smoothstep fall. Its
numbers moved by 0.01. Nothing else was tuned.

**Variant 0.** It is bit-identical to `out/fitted-loft/score.wav`: SHA-256 `163c1813…` for both. The linear
split `scale × (rest + chamber)` rebuilds it to 6.3e−8. ✓

**The doot.** It is the strike's 834 Hz quartz term, as predicted. ✓
- Isolated strikes peak within 3 Hz of the formula, a median over 5. ✓
- Pitches in 0–5 s run 700–976 Hz. ✓
- The first audible strike is at 0.72 s. ✓
- There are 26 strikes in 1.9–3.9 s, predicted 25, with a median interval of 0.07 s. ✓
- The intervals range from 0 to 0.43 s, predicted 0–0.29 s. ✗
- The strike stem's onset ACF peak is 0.13. ✓
- Wrong: the strikes carry 22 % of the 400–1600 Hz energy in the gap, not more than 60 %. The throat's duct
  and case modes fill that band. The doots are heard because each one is a narrow tone: median +3.7 dB
  over the rest of the mix within ±60 Hz of its pitch, range −11 to +12 dB. Strike stem tonal fraction
  0.69, salience 0.72. The chamber is only 2.3 % of the opening's energy. Everything else is the throat
  drone, so the only distinct events the ear finds are these tones.

Spectral flatness proved the wrong tonality measure. Coloured noise (flamelet, crackle) scores near 0 on it,
like a tone. The page therefore reports **tonal fraction**: the share of 100 Hz–10 kHz power in peaks
10 dB over the local median spectrum. It separates the engines cleanly.

All chamber figures below are the chamber stem's momentary loudness (BS.1770) at matched film loudness.

| Engine | Tonal fraction | Salience (pred.) | Flatness (pred.) | Onset ACF (pred.) | Gap → landing | Landing at (pred.) | Landing − wave 1 |
|---|---:|---:|---:|---:|---:|---:|---:|
| original | 0.58 | 0.67 | 0.048 | 0.13 @ 1.23 s | +8.8 LU | 4.3 s | −0.1 LU |
| quartz | 0.95 | 0.64 (> 0.8 ✗) | 0.000 (< 0.02 ✓) | 0.17 @ 0.41 s (< 0.15 ✗) | +13.5 (6–10 ✗) | 4.5 s (4.2–4.7 ✓) | +5.1 |
| crackle | 0.00 | 0.15 (< 0.4 ✓) | 0.045 (> 0.3 ✗) | 0.13 @ 0.08 s (< 0.1 ✗) | +15.4 (10–15 ✗) | 4.3 s (3.95–4.15 ✗) | +1.5 |
| thermoacoustic | 0.77 | 0.72 (> 0.85 ✗) | 0.000 (< 0.05 ✓) | 0.11 (< 0.15 ✓) | +28.7 (> 12 ✓) | 4.1 s (4.1–4.5 ✓) | +6.3 |
| spark | 0.00 | 0.13 (0.3–0.6 ✗) | 0.327 (0.25–0.5 ✓) | 0.15 @ 1.23 s (< 0.15 ✗) | +13.5 (> 12 ✓) | 4.3 s (3.95–4.1 ✗) | +1.9 |
| flamelet | 0.00 | 0.16 (< 0.4 ✓) | 0.015 (0.15–0.4 ✗) | 0.11 (< 0.1 ✗) | +29.1 (8–12 ✗) | 4.2 s (4.0–4.3 ✓) | +3.8 |

What the misses say:

- Quartz: salience is lower than predicted because 22 inharmonic modes have no single period. It is still
  the most tonal engine (0.95).
- Crackle: the landing is late and barely above wave 1. Most of its energy is in the Omori tails, so the 58
  and 156 flash waves give similar crackle density.
- Spark: there is no audible flutter pitch, because the 18 image paths have too many different lengths.
- Thermoacoustic and flamelet: the steady-glow drives are about 15 dB weaker than I intended, so their
  gaps are close to silent, 29 dB under the landing. That gives the biggest build of the five. It also
  leaves the throat drone alone from 1.6 to 3.9 s.
- Thermoacoustic glide: the first axial line moves from 346 Hz (0.5 s) to 385 Hz (4.3 s), 1.8 semitones,
  not the three predicted. Heat is smoothed over 0.8 s and peaks only briefly.
- Every ACF peak stays at or below 0.17, so nothing reads as a metronome.

| Check | Result |
|---|---|
| LUFS 0–5 s (FFmpeg) | −26.9 for all six. ✓ |
| True peak | −1.79 dBTP for the film in all six; the jump sets it. 0–6 s: −10.7 to −12.0 dBTP. Spark was not the worst. ✓ |
| Clicks 0–6 s | 0 HF click groups. First sample 0. Largest sample step 0.043–0.053. ✓ |
| Stereo correlation 0–5 s | Full mix 0.88–0.90 for all. The chamber stems alone run 0.04 (spark), 0.12 (original), 0.27 (quartz), 0.59–0.80 (others). ✓ |
| Transition 4.6–6 s | Largest 100 ms momentary step 1.38–1.48 LU against the original's 1.34. Level over 5.5–7.5 s within 0.10 LU of the original. ✓ |
| Full meter (`serenity-audio.py`) | Original passes. Every new variant fails `escape_mono`: a 12.4–12.8 dB coherent notch at 5.84 kHz in 9–12.55 s, against a 10 dB gate. ✗ |

The escape-cue notch belongs to the rest of the mix: `rest.wav` alone measures 12.7 dB at 5.84 kHz. In the
shipped film, the strike and flash noise out in the escape fills it to 6.7 dB. None of the new chamber
engines has that much 5–6 kHz energy at 9–12.5 s, so the notch shows. It is not in the opening.

## Pick

**Pick: flamelet.** It has no pitch at all (tonal fraction 0), so nothing in it can be a doot. The clock
flash lands as a coherent whump with a roar bloom at 0.82 s, and again bigger at 3.95 s (+3.8 LU over
wave 1). It is near silent in between, so the picture's own rhythm carries the build.

**Runner-up: thermoacoustic.** It has the strongest build, +6.3 LU from wave 1 to wave 2. Its loudness
comes from synchrony itself, and its colour follows the front across the bulb. But it is tonal (0.77), and
a sustained hum may be heard as the same complaint at a slower pace.

These are meter results only, and the owner's ear is the judge.

# Round 2: the gas column and the quartz shell (predictions written before rendering)

The owner liked thermoacoustic and quartz. Round 2 varies those two and couples them. All variants share
one handler, `engines/vessel.js`; the rows in `engines.js` are physical parameters. My round-1 worry
was that a tone would read as the same complaint as the doot. It was wrong: the ear chose the two tonal
engines. The doot was ugly because each tone was lone and short, with a new random pitch. A tone that
belongs to a body and sustains is a different thing. Nothing in round 2 makes lone short tones on random
pitches. The one exception is `quartz-thin`, a deliberate test of how short the ring can be.

## Shared changes

- **Gap fix.** In round-1 thermoacoustic the steady-glow drive sat 40 dB under the limit cycle. The
  chamber was 28.7 LU under the landing from 2.0 to 3.6 s. Now the steady glow does two things: it gives a
  base Rayleigh gain G_b = 0.75·(heat/0.08)^0.5, capped at 0.9, and it drives noise k_b·√heat with
  k_b = 0.25. The linear bed is then k_b·√heat/√2/√(1 − G_b) ≈ 0.10 in amplitude, against a limit cycle of
  about 0.8 at the 156-ember wave. Prediction: the thermo-full gap sits **15–20 LU** under its landing.
- **Escape fix.** The shipped flash grain's band noise is kept without its pitched chirp (`engines/fizz.js`),
  at the shipped level and outside the engine's gain. Measured before writing it: rest + shipped flash grains
  gives a 6.6 dB notch at 4.25 kHz. Prediction: every round-2 variant has an escape notch **≤ 8 dB**, under
  the 10 dB gate.

## Thermoacoustic family

The gas column has 57 oscillators below 1.8 kHz at c = 582 m/s: axial 344/689/1033 Hz, (1,1) 473,
(1,1,1) 585, (2,1) 784, (0,1) 986, (3,1) 1079 and so on, with the n ≥ 1 modes as split pairs.

| Variant | Physics change | Predicted spectrogram and numbers | Risk to the ear |
|---|---|---|---|
| thermo-full | The full mode family, breathing just under threshold (G_b ≈ 0.75–0.9) | Lines visible through the gap, with a bloom at 0.82 s and a bigger one at 3.95 s. Radial (0,1) at 986 Hz leads at the burst, then (1,1)/(2,1)/(3,1) at 473/784/1079 Hz as the front reaches the glass. Gap 15–20 LU under the landing, landing 4.0–4.4 s, tonal fraction > 0.7 | Organ or harmonium chord |
| thermo-bloom | No base gain, lock gain S0 = 40, Q 60, bed of unresonated gas noise 200–3000 Hz | No lines in the gap, only noise. Lines appear only at 0.85–1.5 s and 3.95–4.7 s. Tonal fraction 0.4–0.7, the lowest of the family. Gap 15–20 LU under the landing | Wind or air hiss, then a hoot |
| thermo-glide | T = 500 + 6000·heat over 0.3 s, base gain up to 1.6 | Above threshold whenever heat > ~0.1, so the tone sustains after 0.9 s. It fades in the gap as heat drops to 0.076 and reignites at 3.95 s. The axial line glides from 344 Hz (0.5 s) to 450–480 Hz by 6 s, about five semitones | Siren or slide whistle |
| thermo-unstable | Delayed, saturating heat-release feedback, τ = 1.6 ms·√(0.12/heat), so 2.3 ms cold and 1.2 ms hot; Q 60 | The delay selects modes with cos(2πfτ) > 0: about 400–650 Hz cold and 650–1200 Hz hot. Different lines dominate at the two waves. Sidebands and beating where two neighbours both grow. Tonal fraction 0.5–0.8; ACF < 0.2 | Growl or kazoo buzz; possibly harsh |

## Quartz family

These use the shell formula of round 1 with h, cp and the n and m ranges as parameters. Fused has 123
oscillators: n = 0 ring at 2184 Hz, 289, 326, 336, 431, 487, 556, 702, 850, 867, 1051… up to 6 kHz.

| Variant | Physics change | Predicted spectrogram and numbers | Risk to the ear |
|---|---|---|---|
| quartz-fused | 0.3 ms contact, T60 2.6 s at 300 Hz, modes to 6 kHz | Like round 1 but fuller above 2 kHz. Gap 12–15 LU under the landing at 4.3–4.6 s. Tonal fraction > 0.9 | Wind chime or bell tree |
| quartz-bowed | Fused, plus turbulent wall-pressure forcing ∝ √(heat + 0.002·flash rate) on every mode | A continuous faint chord of all lines from 0 s, rising with heat. Gap 8–12 LU under the landing | Singing bowl drone; "new age" |
| quartz-crystal | Only six pairs at 289–850 Hz, T60 3–7 s, split 0.4–1.2 % | Six thick lines that never decay inside 6 s, beating at 1–10 Hz. Gap 5–10 LU under the landing (it all keeps ringing). Tonal fraction > 0.95 | A tuned bell or tremolo pad; too musical |
| quartz-thin | 3 mm borosilicate, damped mount, T60 0.15–0.8 s, modes from 192 Hz | Short knocks, lines that die in under 0.3 s. Gap 15–22 LU under the landing | **Closest to the doot**: a glass-jar "tok" on each strike |
| quartz-bright | 80 µs contact, vent hiss 1.5–4.4 kHz behind each strike | Strike columns reach 6 kHz, with hiss after each. Tonal fraction 0.7–0.9. Gap 12–15 LU under the landing | Ice in a glass, or keys |

## Coupled vessel

Gas and shell share one integration. Wall-overlap coupling links only pairs with the same n within 40 % in
frequency. As the gas heats, its modes cross the shell's at fixed frequencies. With thermo-full's
temperature law, gas (2,1) at 784 Hz meets the shell's n = 2, m = 1 at 850 Hz when T is 17 % above the
opening, which is heat ≈ 0.12 after 0.8 s smoothing, about 4.5–5 s. There the pair should split by about
κ × overlap × f and beat. **I cannot predict the beat rate to better than a factor of three, because the
overlap integral is computed at run time.**

| Variant | Predicted | Risk to the ear |
|---|---|---|
| vessel-coupled (κ 0.012, shell 0.12×) | Both families audible. The gas bed in the gap, glass rings on strikes. Gap 12–18 LU under the landing | Busy: two instruments at once |
| vessel-locked (κ 0.04, bowed shell, gas base cap 1.2) | The gas self-sustains after the wave. Near crossings, lines bend toward each other (frequency pulling) instead of crossing. The landing is the loudest of round 2 relative to wave 1 | A drone that never stops |
| vessel-unstable (κ 0.025, delayed-feedback gas, vented strikes) | Rough gas tone with glassy rings and hiss | Harsh |

## Checks (all round-2 variants)

LUFS 0–5 s within 0.2 LU of −26.9. True peak ≤ −1.79 dBTP for the film; the jump sets it. 0 click groups
in 0–6 s. Largest momentary step in 4.6–6 s within 2 LU of the original's 1.34. Onset ACF peak < 0.2.

## If the swarm changes: slower wave, even spread, 2.3× strikes

Each engine reads only flashes, strikes, positions and heat.

- **Gas variants.** A slower ignition front spreads the coherent sum S over more ticks: the peak |S| falls
  roughly as 1/(front duration). Bloom and full then tip over threshold later or not at all. The tone
  grows slower and lower. Glide and unstable depend more on heat than on S, so they change least. An even
  spatial spread pumps the transverse modes (largest at the wall) more and the radial mode less. Strikes
  barely touch the gas (kick 0.04).
- **Quartz variants.** The shell is driven by strikes only (and the bowed variant by heat). 2.3× strikes
  raises its energy by +3.6 dB and roughly halves the time between rings. The loudness solve then trims the
  whole chamber by about the same amount. Fused, crystal and bowed become a near-continuous chord. Thin
  becomes a dense knocking, and that is its main risk. Bright gets busier and more hissy.
- **Coupled vessel.** Both of the above at once. More strikes put more energy into the shell, and through
  the coupling into the gas near crossings.

## Round 2 results

Three parameter changes followed the first render; each is noted where it applies. The table holds final
values, with first-render values where they differ. Gap and landing are chamber-stem momentary loudness:
gap is the median from 2.0 to 3.6 s, landing the peak after the 3.95 s wave. Wave 1 is the 0.82 s wave.

| Variant | Gap → landing (pred.) | Landing − wave 1 | Landing at | Tonal fraction (pred.) | Onset ACF |
|---|---:|---:|---:|---:|---:|
| original | +8.8 | −0.1 | 4.3 s | 0.58 | 0.13 |
| thermo-full | **+15.1** (15–20 ✓; round 1 was +28.7) | +3.2 | 4.2 s | 0.81 (> 0.7 ✓) | 0.09 |
| thermo-bloom | +18.2 (first render +23.9 ✗; bed raised 6 dB to its design) | +5.3 | 4.2 s | 0.04 (0.4–0.7 ✗) | 0.14 |
| thermo-glide | +16.6 | +3.6 | 4.4 s | 0.81 | 0.10 |
| thermo-unstable | +25.0 (first render +17.7, but indistinguishable from full; see below) | +5.4 | 4.1 s | 0.72 (0.5–0.8 ✓) | 0.10 |
| quartz-fused | +13.1 (12–15 ✓) | +3.6 | 4.5 s | 0.88 (> 0.9 ✗) | 0.13 |
| quartz-bowed | +7.9 (8–12 ✓ after fix; first render identical to fused ✗) | +2.4 | 4.4 s | 0.92 | 0.09 |
| quartz-crystal | +9.9 (5–10 ✓) | **+7.4** | 4.5 s | 0.99 (> 0.95 ✓) | 0.10 |
| quartz-thin | +12.2 (15–22 ✗) | +1.2 | 4.4 s | 0.76 | 0.11 |
| quartz-bright | +12.9 (12–15 ✓) | +3.5 | 4.4 s | 0.89 (0.7–0.9 ✓) | 0.15 |
| vessel-coupled | +13.6 (12–18 ✓) | +3.3 | 4.3 s | 0.68 | 0.11 |
| vessel-locked | +8.7 | +2.8 | 4.3 s | 0.78 | 0.10 |
| vessel-unstable | +17.4 | +4.9 | 4.2 s | 0.64 | 0.12 |

**Fixes.**
- **Escape fold notch:** 6.6 dB in every round-2 variant, against round 1's 12.4–12.8 dB and the original's
  6.7 dB. The full meter `serenity-audio.py` now passes for thermo-full, thermo-unstable, quartz-fused,
  quartz-crystal, vessel-coupled and the decoded vessel-coupled film. ✓
- **Thermo gap:** +28.7 → +15.1 LU under the landing. ✓
- **Landing:** every variant still peaks at 4.1–4.5 s.

**The three changes after the first render, and why.**
- **quartz-bowed:** the bow was 0.25, which I had sized against a single strike. Strikes accumulate over a
  2.6 s ring, so the bed sat about 25 dB under them and the variant rendered identical to fused. Bow is now
  4.
- **thermo-bloom:** the hiss bed was 6 dB under the stated target. Hiss 0.35 → 0.7.
- **thermo-unstable:** the flash noise drove every mode to about 1 on its own, so the delayed feedback was
  inaudible behind it. Flash noise 0.07 → 0.02, feedback 2 → 6, base gain 0.75 → 0.3. Now two modes,
  689 and 986 Hz, run to limit cycles of about 4.2. The spectrogram shows a clear mode hop: 986 Hz at wave
  1, then 1060 Hz at 3.95 s switching to about 750 Hz at 4.2 s as τ shortens. The predicted direction was
  low to high, and the hop went high to low ✗. Envelope roughness (CV) in the 930–1050 Hz band over
  4.0–4.8 s is 2.2, against 1.15 for thermo-full.

**Other scores.**
- thermo-glide moves 355 → 463 Hz by 4.5 s, then 431 Hz at 6 s and 479 Hz at 8 s: +4.6 to +5.2
  semitones. Predicted 450–480 Hz by 6 s ✗ at 6 s, ✓ by 8 s.
- thermo-bloom's tonal fraction (0.04) is a measurement artefact of a median over frames: most frames are
  the hiss bed. The blooms are plainly tonal in the spectrogram.
- quartz-thin's gap is louder than predicted because its short rings still overlap at 12 strikes/s.
- Coupled crossings: I did not isolate the predicted 784/850 Hz beat. It is not scored.
- Checks: LUFS 0–5 s is −26.90 for all 13 (quartz-bowed needed the loudness solve widened past −60 dB).
  True peak is −1.79 dBTP for the film and −10.5 to −12.1 dBTP over 0–6 s. Clicks 0. Largest momentary
  step in 4.6–6 s is 0.99–1.45 LU, against 1.34 for the original. Over 5.5–7.5 s every variant is within
  0.17 LU of the original. Full-mix correlation over 0–5 s is 0.86–0.90.
- The quartz chamber stems alone correlate at −0.02 between ears, because odd-n modes are antiphase across
  the two nozzle pickups. The full mix is fine (0.88) and the chamber-cue mono notch is 0.35 dB, but the
  shell is wide and phasey on headphones.

**Picks.**
- **Thermoacoustic: thermo-full.** It is the deeper version of what the owner liked: the whole mode family,
  breathing in the gap and blooming at the waves. Runner-up thermo-unstable, the boldest: a rough tone with
  an audible mode hop at the landing.
- **Quartz: quartz-fused**, the fuller version of round 1. Runner-up quartz-crystal, which has the biggest
  build of round 2 (+7.4 LU over wave 1), but six pure lines that may read as a tuned instrument.
- **Combination: vessel-coupled.** Both bodies are audible, the gap is +13.6 under the landing, and the
  full 18 s film passes every meter. vessel-unstable is the alternative if thermo-unstable wins.

The owner's ear is the judge.

# Round 3: the ring kept, a roar and a bass hit under it (predictions written before rendering)

The owner liked quartz-crystal, quartz-bowed and quartz-bright as a "soft machine ring". They want a
roaring rumble and a deep bass explosion sounding with it. `engines/low.js` is the low layer. It is
heard from the throat and two bulb points, and through the hull, which conducts it to the camera
wherever the camera is, as the film's throat already does. Its wall pressure also buffets the shell.

## Physics

- **Bulb Helmholtz:** V = 0.27 m³, throat A = 0.025 m², L_eff = 0.45 m → 43 Hz at c = 600 m/s, Q 4,
  rising with √T as the gas heats.
- **Hull:** the film's own low modes, 38, 48, 69, 92 and 113 Hz. These are the keel, frame and mounts
  that the throat and the jump already ring, so the opening's bass belongs to the same ship as the launch.
- **Roar:** turbulence, 22–140 Hz into those resonators, plus a 120–400 Hz jet band through the throat.
  Its envelope is the swarm's light (steady), the burning embers above 15 (bloom), or a quiet bed (blast
  version).
- **Blast:** each flash is a deflagration with a 6 ms heat-release rise. Pressure ∝ dQ/dt, so 156 embers in
  one tick give one coherent pulse about 2.7× the 58-ember wave's (+8.6 dB). The pulse rings the
  Helmholtz and hull modes.
- **Small speakers:** the throat's orifice loss is quadratic in flow, p + k·p|p|. That makes odd harmonics
  (3 × 43 = 129 Hz, 5 × 43 = 215 Hz, 3 × 48 = 144 Hz…) only when the pressure is large. That, with the
  jet band, is what a laptop hears of the hit.
- **The surge:** the best layer for the rings is bloom roar plus blast. The owner asked for both a roar and
  an explosion "at the same time".
- **Loudness:** 0–5 s is solved to the original + 0.8 LU, within the 1 LU allowance. That is what I trade:
  weight for 0.8 LU of level. K-weighting discounts the band below 60 Hz, so the hit costs less loudness
  than it weighs.

## Predicted band energies (chamber stem; shares of the chamber's energy at the hit, 3.9–4.7 s)

| Variant | 20–60 | 60–120 | 120–400 | Gap → hit, full band | Laptop (> 150 Hz) |
|---|---:|---:|---:|---:|---|
| low-roar | 45–60 % | 25–35 % | 10–20 % | +5 to +9 LU (heat 0.08 → 0.21) | The jet band and a swelling hiss-roar. Same build, 6–10 dB lower |
| low-bloom | 45–60 % | 25–35 % | 10–20 % | > +20 LU | Silence, then a roar of the jet band |
| low-blast | 55–75 % | 20–30 % | 5–15 % | > +15 LU | The hit loses 8–15 dB above 150 Hz, but its harmonics and the jet keep a "thud" at +10 LU or more over the gap |
| ring-* and balances | ring-forward: below 120 Hz ≈ 30 %; roar-forward: ≈ 85 % | | | | The ring carries the laptop |

**Launch.** The film's jump at 13.0–14.3 s has three releases that ring the 38/69/113 Hz mounts, a 23–96 Hz
rumble and the plume. I expect its peak 100 ms level to be the loudest in the film in 20–60 and 60–120 Hz,
6–12 dB above this opening hit in both bands, because the jump sets the film's peak normalization. The
opening hit stays the second-largest bass event of the film, and the launch is not upstaged.

**Checks.**
- 0–5 s LUFS = original + 0.8 (±0.1).
- True peak for the film still −1.79 dBTP; the opening hit at −4 to −8 dBTP.
- 0 click groups.
- Escape notch about 6.6 dB.
- The chamber gap is filled in every ring variant: within 15 LU of the hit.
- Onset ACF < 0.2.

**Risks to the ear.**
- low-roar: a constant engine-room drone that masks the throat.
- low-bloom: a wind gust.
- low-blast: a stock "trailer boom". Also two booms 3.1 s apart (0.82 and 3.95 s), which over the full
  film (7.07, 10.20 s) is a slow pulse.
- Ring combos: mud between 100 and 300 Hz, where the roar's harmonics meet the throat's duct mode
  (279 Hz).
- roar-forward: the ring disappears on a laptop.

## Round 3 results

The three low layers rendered once and were not changed afterwards, except that low-blast later gained
choked flow (below). The ring combinations took three changes after the first render, each committed
separately:
- **lowMix raised** (2 → 6 for the ring variants; 0.7 → 2.5 for ring-forward; 5 → 15 for roar-forward).
  The surge's hit came out 12 dB under the low layer alone. Balancing by RMS ratio was the wrong theory:
  the ring's mid band takes most of the loudness budget, while K-weighting discounts the bass.
- **The surge's loudness spent on the blast, not the jet band.** Blast 4 → 10 → 16, jet 0.35 → 0.2. The
  hit still sat only 2 dB over the throat's own bass.
- **Choked-flow saturation at the throat** (choke 0.5) for blast and surge. The film's meter failed
  `throat_crest` (3–6 s) at 16.4–17.9 dB against its 16 dB gate.

Final values. Bands are RMS dBFS of the chamber stem; shares are of the chamber's energy at the hit
(3.9–4.7 s). "Mix hit" and "launch" are the peak 100 ms level of the full mix per band.

| Variant | Hit share 20–60 / 60–120 / 120–400 | Mix hit 20–60 / 60–120 / 120–400 dBFS | Gap → hit | Laptop (> 150 Hz) gap → hit; hit lost |
|---|---|---|---:|---|
| original | — | −23.9 / −30.4 / −27.8 | +8.8 | +8.8; 0 dB |
| low-roar | 78 / 8 / 6 % (pred. 45–60 / 25–35 / 10–20 ✗) | −24.0 / −29.2 / −27.8 | +7.3 (5–9 ✓) | +5.7; 7.8 dB |
| low-bloom | 59 / 21 / 10 % (✓) | −21.5 / −28.2 / −27.6 | +30.3 (> 20 ✓) | +32.0; 6.9 dB |
| low-blast | 85 / 4 / 1 % (55–75 ✗, more bass than predicted) | **−18.3** / −28.8 / −27.9 | +10.3 (> 15 ✗) | +7.6; 12.5 dB (pred. 8–15 ✓, but ≥ +10 LU ✗) |
| ring-crystal | 72 / 7 / 11 % | −20.3 / −29.8 / −27.1 | +12.4 | +9.7; 2.8 dB |
| ring-bowed | 77 / 7 / 2 % | −21.0 / −29.9 / −27.8 | +12.1 | +8.7; 3.5 dB |
| ring-bright | 75 / 7 / 2 % | −20.9 / −29.9 / −27.8 | +15.3 | +13.6; 1.8 dB |
| ring-forward | 63 / 6 / 2 % (below 120 Hz ≈ 30 % predicted ✗: 68 %) | −23.2 / −30.4 / −27.8 | +8.8 | +8.2; 0.6 dB |
| roar-forward | 80 / 7 / 2 % (≈ 85 % ✓) | −18.7 / −29.1 / −27.7 | +18.6 | +10.8; 8.5 dB |

**Launch, the film's jump at 13.0–14.3 s, unchanged.** Peak levels are −16.1 / −21.9 / −20.1 dBFS in the
three bands. It stays the film's biggest bass event.
- Against the ring-bowed opening hit (−21.0 / −29.9 / −27.8), the launch is 4.9, 8.0 and 7.7 dB louder.
  Predicted 6–12 dB: ✓ above 60 Hz, a little under in 20–60.
- low-blast alone comes within 2.2 dB of the launch in 20–60.

**Laptop, what is heard above 150 Hz.**
- **Rings:** the ring carries the build (+8.7 to +13.6 LU), and the hit loses only 2–4 dB. A laptop hears
  the ring swell and a thump from the harmonics. It does not hear the 38–48 Hz weight.
- **Low layers alone:** a laptop hears the jet and harmonics, a "whoomph" 7.6–32 LU over the gap, but loses
  7–12.5 dB of the hit.
- The harmonic band (120–400 Hz) stayed small: 1–2 % of the hit. My throat nonlinearity is weaker than I
  predicted. A laptop gets less than intended.

**Checks.**
- 0–5 s loudness is −26.10 LUFS for every variant: the original + 0.80 LU, the trade.
- True peak is −1.79 dBTP for the film; 0–6 s runs −8.2 to −11.1 dBTP (pred. −4 to −8 ✓ more headroom).
- 0 click groups. Escape notch 6.6 dB (the full film's decoded AAC 5.4).
- `throat_crest` 14.2–15.9 dB after choked flow (gate 16).
- Largest 4.6–6 s step 0.8–2.2 LU against the original's 1.34. Over 5.5–7.5 s every variant is within
  +1.0 LU of the original.
- Full meter: ring-bowed WAV and its decoded 18 s film pass every check.
- ✗ ring-forward fails `chamber_mono`: an 11.6 dB coherent notch at 1969 Hz in 0–3 s. The forward bowed
  shell's odd-n modes cancel in mono. ring-bowed measures 3.3 dB.

**What was traded.** 0.8 LU of the 1 LU allowance went on weight. Choked flow took about 1.3 dB off the
hit's 20–60 Hz peak (−19.7 → −21.0 in ring-bowed) to stay under the throat-cue crest gate. The ring sits
about 3 dB lower than in round 2, because the bass now takes part of the loudness budget.

**Pick: ring-bowed.** The soft always-on machine ring is still on top (tonal fraction 0.87). The surge
(bloom roar plus a deflagration that rings the 43 Hz bulb and the hull modes) lands at 4.1 s, on the wave,
+12.1 LU over the gap. The full 18 s film with it passes every meter. If the owner wants more weight:
roar-forward (hit −18.7 dBFS in 20–60, 2.6 dB under the launch), with the ring as a sheen.

**Risks to the ear.**
- low-blast and the surge may sound like a stock trailer "boom".
- The booms repeat with the 3.1 s clock across the film.
- The roar may read as engine-room drone under the throat (low-roar especially).
- ring-bright's strikes over a roar may sound like ice in a glass during an earthquake.
