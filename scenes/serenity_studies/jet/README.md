# Serenity study: the launch jet

This study is about the main exhaust during launch (12.96 to 15 s), the trail it leaves (to 18 s) and the two side
plumes (8.2 to 12.65 s). It is a fork of the live graph `scenes/orbital_burn/fitted.loft`. Everything here is new;
every other path points back at `../../orbital_burn/`.

## Run it

From the worktree root:

```
~/.local/bin/agent-build --gpu-share --mem 1 node scenes/serenity_studies/jet/study.cjs [steps] [--only a,b]
```

The default steps are `stills clips measure volume cover page`. `plume` (the side plumes) and `cost` (400 extra display
passes per variant, at 13.6 s and, for linger variants, at 16 s) run only when named. The output goes to
`~/git/loft/out/serenity-studies/jet-final/`: `index.html`, `sheet-launch.webp`, `sheet-linger.webp`, `stills/`,
`clips/`, `measure.json`, `volume.json` and `cover.json`. Rounds 1 to 3 are in `.../serenity-studies/jet/`,
`.../jet-round2/` and `.../jet-round3/` (set `JET_STUDY_OUT` to rebuild one). `volume.py` measures the jet's width, brightness and centre
against the original. Frames are cached
under `cache/` and keyed by the shared shader text plus the two handlers a variant uses, so a rerun renders only
what changed. One frame takes about 2 s at 1200x520. A full run of seven variants is about 450 frames, so split
it with `--only` if it would take more than 10 minutes. To render a single frame:
`VARIANT=mix T=13.6 node scenes/serenity_studies/jet/study.cjs frame`.

## Variants

These are named in `variants.js`. Each row names a gas handler in `jets.wgsl`, a plume handler in `plumes.wgsl`, a
span, and one line saying what it changes. The span is `launch` (the film's jet pass, cut at 14.81 s; clips 12.9 to
15 s) or `linger` (the pass runs to the end of the film; clips 12.9 to 18 s). An unknown span is an error.

| name | what it changes |
|---|---|
| original | The film as shipped (b01fb0fa). It matches `fitted-native.cjs` bit for bit. |
| warp | The owner's idea alone: a two-level curl-noise domain warp that grows with the gas's age. |
| selfsim | Eddy size follows the local radius, and the radius grows with the gas's age. |
| pairing | Discrete shear rollers that pair up as they age, with calm and violent stretches. |
| throttle | Uneven engine pulses at emission: knots, gaps and misfires carried with the gas. |
| billows | The jet breaks into separate puffs that cool to ember red and dark soot. |
| mix | Self-similar eddies, an age-growing warp, gentle knots, cooling, and soot in the oldest gas. |
| warpmix | Round 2. mix with a much stronger two-level warp; no marble, no even comb. |
| knots | Round 2. mix with full throttle knots that keep swelling with age down the trail. |
| knotwarp | Round 2. Both. |
| ribbon | Round 2. The white-hot core snakes on its own line inside the flame. |
| linger-short | Round 2. World-fixed trail that cools to lit smoke and fades about 1.5 s after the ship has gone. |
| linger-long | Round 2. The same, hanging to the end and breaking into billows. |
| linger-big | Round 2. Large, slow billows and a big launch cloud. |
| kw-core | Round 3. knotwarp with a little volume back (fill .35). |
| kw-full | Round 3. Fuller (fill .7). |
| kw-fullest | Round 3. The original's volume under the knots and folds (fill 1). |
| stay | Round 3, failed and not rendered: the knotwarp jet itself stays behind. |
| onset-short | Final round. The original for gas younger than about 0.1 s, then kw-full. |
| onset-long | Final round. The original up to about 0.4 s of age, waves only past 0.35-0.9 s. |
| onset-growth | Final round. Shear-layer growth: ripples e-fold every 0.07 s, centred at 0.3 s of age. |
| **final** | **The finalized jet: `gasOnsetGrowth` = `jetOnset(w0 .2, w1 .4, g0 .3, tau .07)` over kw-full (fill .7).** |

`grow.py` measures how edge displacement and brightness modulation grow with distance from the nozzle, and the
`early` step compares the first launch frames with the original pixel by pixel.

The round 2 handlers are thin: the A rows call `jetMixer` with knobs (warp, knots, ribbon), and the B rows add
`jetSmoke` (a world-fixed ray-marched volume) with a `JetLinger` row (growth, fade, drift, heat, eddy size).

`plumeShots` lists the variants whose side plumes are filmed at 10.25 s and 9.5 to 11.5 s. Only `mix` changes the
plumes (`plumeScaled`); every other variant keeps the original plume.

The cache key hashes everything in the shader files outside the handler functions, comments included. Editing a
comment between functions therefore re-renders every variant.

## Add a variant

1. Write `fn gasYours(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f` in `jets.wgsl`. The
   shared helpers there are `jetFrame` (the beam's axis and hull distance), `jetBirth` and `jetLabel` (each parcel's
   emission time and coasting-frame label), `jetBands` (scale-space eddies), `jetCurl`, `jetPulse` and `jetShade`
   (the film's palette). If you want a different plume, write `fn plumeYours(ray: vec3f,x: f32) -> vec3f` in
   `plumes.wgsl` as well.
2. Add a row to `variants.js`: `{name, gas, plume, line}`.
3. Rerun the command. Only the new variant renders. An unknown name or handler is an error, never a fallback.

## How it is wired

- `study.loft`, `scene.loft` and `swarm.loft` are copies of `fitted.loft`, `fitted_scene.loft` and `swarm.loft`
  with their paths pointed back.
- The film cuts the jet pass at 14.81 s in `jump()` and in `fitted-display.wgsl`. Here both read `jetUntil`, which
  `study.cjs` writes per variant into `gen/gas.wgsl` from its span. `display.wgsl` is the forked display shader with
  only that change. For every launch variant `jetUntil` is 14.81, so they still match the film.
- `jump.wgsl` is the original with `jumpGas` cut out and replaced by the hole `{{JETS}}`, which `jets.wgsl` fills.
  `jets.wgsl` ends in `{{GAS_CHOICE}}`, which holds the generated one-line `jumpGas` that calls the chosen handler.
- `limb.wgsl` is the original with `plume` cut out and replaced by `{{PLUMES}}`. Only the two sky passes use this
  copy, and the hull's lighting still includes `../../orbital_burn/limb.wgsl`. `plumes.wgsl` ends in
  `{{PLUME_CHOICE}}`.
- `study.cjs` writes the two choice files into `gen/` (ignored by git), then renders exactly as
  `fitted-native.cjs` does.
- `measure.py` measures the edge regularity. Its method is in `PREDICTIONS.md`.
