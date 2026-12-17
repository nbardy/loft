# Serenity study: the launch jet

This study is about the main exhaust during launch (12.96 to 15 s) and the two side plumes (8.2 to 12.65 s). It is a
fork of the live graph `scenes/orbital_burn/fitted.loft`. Everything here is new; every other path points back
at `../../orbital_burn/`.

## Run it

From the worktree root:

```
~/.local/bin/agent-build --gpu-share --mem 3 node scenes/serenity_studies/jet/study.cjs [steps] [--only a,b]
```

The steps are `stills clips plume measure page`, and all of them run by default. `cost` is not part of the default
run: it times 400 extra display passes per variant at 13.6 s and writes `cost.json`. The output goes to
`~/git/loft/out/serenity-studies/jet/`: `index.html`, `sheet.webp`, `stills/` and `clips/`. Frames are cached
under `cache/` and keyed by the shared shader text plus the two handlers a variant uses, so a rerun renders only
what changed. One frame takes about 2 s at 1200x520. A full run of seven variants is about 450 frames, so split
it with `--only` if it would take more than 10 minutes. To render a single frame:
`VARIANT=mix T=13.6 node scenes/serenity_studies/jet/study.cjs frame`.

## Variants

These are named in `variants.js`. Each row names a gas handler in `jets.wgsl` and a plume handler in
`plumes.wgsl`, and gives one line saying what it changes.

| name | what it changes |
|---|---|
| original | The film as shipped (b01fb0fa). It matches `fitted-native.cjs` bit for bit. |
| warp | The owner's idea alone: a two-level curl-noise domain warp that grows with the gas's age. |
| selfsim | Eddy size follows the local radius, and the radius grows with the gas's age. |
| pairing | Discrete shear rollers that pair up as they age, with calm and violent stretches. |
| throttle | Uneven engine pulses at emission: knots, gaps and misfires carried with the gas. |
| billows | The jet breaks into separate puffs that cool to ember red and dark soot. |
| mix | Self-similar eddies, an age-growing warp, gentle knots, cooling, and soot in the oldest gas. |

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
- `jump.wgsl` is the original with `jumpGas` cut out and replaced by the hole `{{JETS}}`, which `jets.wgsl` fills.
  `jets.wgsl` ends in `{{GAS_CHOICE}}`, which holds the generated one-line `jumpGas` that calls the chosen handler.
- `limb.wgsl` is the original with `plume` cut out and replaced by `{{PLUMES}}`. Only the two sky passes use this
  copy, and the hull's lighting still includes `../../orbital_burn/limb.wgsl`. `plumes.wgsl` ends in
  `{{PLUME_CHOICE}}`.
- `study.cjs` writes the two choice files into `gen/` (ignored by git), then renders exactly as
  `fitted-native.cjs` does.
- `measure.py` measures the edge regularity. Its method is in `PREDICTIONS.md`.
