# Engine study: a narrower neck, a bigger bulb, feed tubes and a relief vent

The owner: "the little ringed neck around the engine we should pull in a bit, and then make the bulb a tad bigger so
it's kinda a narrower chokepoint, and then we should make there be little tubules in there pushing firefly. And we
should show a vent scene and make it have a few fireflies escaping out". Page:
`~/git/loft/out/serenity-studies/engine/index.html`. Theory and its score: `PREDICTIONS.md`.

Everything renders on the composed baseline (`../baseline/`, its picks unchanged) with one (shape, tubes, vent) triple.

```sh
node scenes/serenity_studies/engine/render.cjs bake      # CPU: bake the mesh tables every command needs (~10 s each)
node scenes/serenity_studies/engine/render.cjs lint      # every needed graph through `loft check`, no GPU
node scenes/serenity_studies/engine/render.cjs check     # today/none/none vs baseline/render.cjs at 2, 5.6, 10.25 s
node scenes/serenity_studies/engine/render.cjs label     # the labelled pictures of today's engine
node scenes/serenity_studies/engine/render.cjs shapes|tubes|clips|vent|all
node scenes/serenity_studies/engine/render.cjs still onion few-thick none 6 side
node scenes/serenity_studies/engine/render.cjs page
```

Run `bake` under `agent-build --light --cpu-cores 1`; the render commands queue their own GPU batches
(`agent-build --gpu-share --mem 1`, 60 frames a batch, `ENGINE_BATCH`). Frames are cached under
`out/serenity-studies/engine/.cache` by the hash of every shader and graph, the generated files, the tables, the
Lens, Dials, Gear and Trace rows, time and size. Tables go to `out/engine-tables/<hash>/` in the worktree.

## The table (`shape.js`)

- `SHAPES`: `neck` (`none`, `throat` = the ringed collar at the nozzle, `hull` = the coupling ring), `pull` (fraction
  the neck comes in), `bulb` (peak swell as a fraction of the glass radius), `peak` (where along the bulb it peaks).
- `TUBES`: `kind` `none`, `tubes` (polylines from the base plate; 4 or 16) or `ring` (a manifold with nozzles);
  `feed` seconds from mouth to orbit, `push` units along the mouth.
- `VENTS`: a chimney on the neck (`t`, `az`, radii), when it opens and for how long, the share of embers in the neck
  that leave by it, their speed, drag and life.
- `PICK` in `render.cjs`: the shape and tubes the tube, clip and vent renders use.

To add a variant, add a row with a slug name and one line; `bake` then `shapes` (or `tubes`). An unknown name is an
error. One offset field D(t) moves every surface at station t (scale inside the glass line, shift outside), so the
mesh, the swarm's wall, the gas, the glass normal, the bulb radiance tables, the hinge circle and the bore overlay
cannot disagree: they all read `shape.js` (the shaders through the generated block).

## Files

| file | what |
|---|---|
| `shape.js` | the table, D(t), the warp, tube and vent geometry, the WGSL block, the numbers |
| `bake.cjs` | fork of `orbital_burn/fitted-assets.cjs`: + `fitting.js`, warp, own folder; `--check` = film tables |
| `fitting.js` | the tubes and the vent as a mesh fitting (rest coordinates, warped with the rest) |
| `pose.js`, `transfer.cjs` | forks: the light bake swings the arms about the shape's hinge circle |
| `shaders/` | forks: `swarm.wgsl` (+feed, vent, wall), `swarm.loft` (+feed row), `glass-gas.wgsl`, `corona.wgsl`, `quartz.wgsl`, `surface.wgsl`, `motes.wgsl` (wall and slope), `mesh.wgsl` (hinge, draw counts), `bore.wgsl` (tubes in the throat view) |
| `render.cjs` | gen graph per variant, frames, batches, sheets, clips, labelled pictures |
| `page.cjs`, `imgs.py` | the page and the images |
| `gen/` | generated per job, ignored |
