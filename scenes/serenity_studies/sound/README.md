# Serenity opening: firefly sound engines

Five physical models of the fireflies' sound in the opening shot, each tried against the shipped chamber
voice. Each engine reads only the recorded swarm replay: flashes, ignition waves, glass strikes, positions
and heat. Each returns the chamber stem. The throat, iris, jump and shared return are the film's own,
forked unchanged in `film.js`.

```sh
node scenes/serenity_studies/sound/render.js            # every variant, metrics, clips, page
node scenes/serenity_studies/sound/render.js --pick thermoacoustic   # full film with another engine
node scenes/serenity_studies/sound/render.js --round 2  # round 2: gas column, quartz shell, coupled vessel
node scenes/serenity_studies/sound/render.js --round 3  # round 3: quartz rings over a roar and bass hit (engines/low.js)
```

Rounds 2 and 3 write to `out/serenity-studies/sound-round2/` and `sound-round3/`. Round 3 solves 0–5 s to the original + 0.8 LU, and its page adds low-band levels, a 150 Hz "laptop" view and the film's launch for comparison. Its variants are rows of data for one handler,
`engines/vessel.js` (gas modes, shell modes, wall coupling); see the presets at the top of `engines.js`.
Every round-2 variant also carries `engines/fizz.js`, the shipped flash spray without its pitched chirp,
at its shipped level. What the Loft sound libraries lack is in [STDLIB_GAPS.md](STDLIB_GAPS.md).

The command needs Node, `uv` and FFmpeg. Defaults read `out/fitted-loft/replay.json` and
`out/serenity-cinema/Serenity-Cinema-48.mp4` from the primary checkout, and write to
`out/serenity-studies/sound/`. Override them with `--replay`, `--film` and `--out`. Stems are cached by
the SHA-256 of their sources and the replay, so after an edit only the changed engine renders again.
Metrics and clips are cached by WAV hash.

The output folder holds:

- `index.html`
- `NN-name.wav`, the full 18 s mix
- `NN-name-chamber.wav`, the chamber stem
- `rest.wav`
- `00-original-{flashes,strikes}.wav`, the two shipped voices kept apart for the diagnosis
- `metrics.json` and `manifest.json`
- under `media/`: the six 6 s clips, spectrograms, `doot.webp`, and the full film with the pick

## Variants

| # | Engine | Physics |
|---|---|---|
| 0 | original | As shipped: a 30 ms gas-cavity chirp per flash and two ringing quartz modes per strike |
| 1 | quartz | The vessel as a cylindrical quartz shell. Strikes ring 22 split mode pairs into a beating shimmer. |
| 2 | crackle | Thermal fracture. Crack energies follow a power law, with Omori aftershocks after each flash. |
| 3 | thermoacoustic | The hot gas cavity. Synchronized heat release pumps its modes (Rayleigh), and pitch follows temperature. |
| 4 | spark | One N-wave per flash, with image-source echoes in the glass and a short bottle tail |
| 5 | flamelet | Burning pockets. A coherent dq/dt whump when the swarm fires together, and incoherent roar from each. |

The physics, the numbers predicted before the first render, and how the render scored against them are in
[PREDICTIONS.md](PREDICTIONS.md).

## How a variant is mixed

`film.bakeOriginal` is the shipped `bakeScore`, with the same floating-point order. Variant 0 is
bit-identical to the film's `score.wav`, and `render.js` checks this on every run. For the other variants,
`render.js` renders the rest of the film and each chamber stem separately, and passes both through the
shipped master: the four-line return, DC trap and envelope. The master is linear, so
`mix = scale × (rest + g × chamber)`. Here `scale` is the original's peak normalization, so the rest of the
film is unchanged. `g` is solved so that 0–5 s has the original's integrated loudness (BS.1770, gated).

## Add an engine

1. Write `engines/NAME.js`, exporting `function (scene, L, R)`. It adds the chamber's sound into the two
   18 s Float32 arrays. `scene` holds:
   - `flashes`: `{frame, id, x, y, z, hot, position, reference}`
   - `strikes`: the same, plus `pressure`
   - `frames[tick]`: `{heat, pressure, opening, thrust, head}`
   - `flashCount` and `contactCount`
   - `listener(t)`
   - the shipped `spatialVoice`, `band`, `panel` and `rise`

   `engines/common.js` has the vessel geometry, seeded noise, the ember light pulse `glow`, and
   `radiate`, which gives a fixed point in the bulb its moving path to the camera.
2. Add one line to `TABLE` in `engines.js`: round, family, name, handler file, params (or `null`) and one sentence. The handler receives the params as a fourth argument.
3. Run the command. An unknown name throws, and no engine falls back to another.

## Takeoff through the 3D bell

Run [render_bell.py](render_bell.py) with the command in its header. It uses the primary
checkout's prebuilt `loft` and `loft-tools`, `audit_takeoff_audio.py`, the original takeoff
study exports and `astra-v4/jet-final-volumetric.mp4`. The audition and measurements go in
`out/serenity-studies/takeoff-audio/`. Use `--reuse` only for changes downstream of the bake.

[bell.loft](bell.loft) measures the acoustic response once in the ship frame. The SDF takes
the bulb radius and lip from [shape.js](../engine/shape.js) at one metre per scene unit.
Inside the opaque collar the bore is an assumption, with a 50 mm throat and 82 mm exit
radius. The 12,000/s wall loss represents a strongly damped liner. A 49-cell disk drives
one sample of unit total volume flux 221 mm upstream of the lip. The 13 mm grid at 48 kHz
gives S = 0.54968. The solver advances 1,536 steps, about 1.86 billion cell updates.
The geometric centre ray predicts 1.706 ms. The first on-axis compression peaks at 1.650 ms.
The other probes sit at +43.6° and −66.8°. The first two traces drive stereo. The third
checks angular attenuation. The raw pressures in `bell/green.npy` include dispersive grid
modes and are useful for inspecting the arrival.

[takeoff.loft](takeoff.loft) convolves the source with the measured responses on the GPU.
The LR4 join at 2 kHz leaves 13.2 cells per wavelength. For each ear the direct pressure
ray takes its fractional delay from the first compression and its gain from the transfer
around the join. The bell path converts pressure to volume flow with a resistive and
inertial port. The rocket sources are models of ignition overpressure, random asymmetric
shocklets and turbulent eddies. This is linear acoustics with a prescribed source.
It does not solve combustion or nonlinear plume dynamics.

The nozzle recedes along the film's travel curve. The listener samples the inverse
arrival map with pressure spreading. The frozen angular responses approximate directivity
during flight. Gas left near ignition keeps radiating through the same filters, with
independent shear layers and a shared low-frequency drive. The full mix keeps the original
opening through 12.80 s. The 2.5 s excerpt alone has a 10 ms end fade.
