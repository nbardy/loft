# Engine study: a tightened ring between body and bulb, outside feed pipes, a ring leak

## Astra synthesis

`thick-ring-astra` keeps the `thick-ring-hero` cut. The radius at the .562 land is
.46674 throughout stations .776–1.014 and the taper stops at 1.22. The .472
hinge and .006 minimum arm clearance are unchanged. On the `ring-ports` fitting
the pressure glass, centre strap and ferrules share a straight 28.31° bore.
Only the copper return changes direction. The `ring-whole` view shows the seats
most clearly. Use `side` and `10.25` to judge the silhouette in context.

Run from the checkout root with the existing lab binary. The engine and insert
render commands take their own GPU slots. The output paths below are separate
from the archived studies.

```sh
export LOFT="$HOME/git/loft/target/lab/loft"
export ENGINE_OUT="$PWD/out/ring-proof"
export INSERTS_OUT="$PWD/out/feed-proof" INSERTS_TABLES="$PWD/out/feed-tables"
study=scenes/serenity_studies
for shape in thick-ring-mid thick-ring-hero thick-ring-astra
do
  ~/.local/bin/agent-build --light --cpu-cores 1 --mem 2 -- node "$study/engine/bake.cjs" "$shape" ring-ports ring-leak
  node "$study/engine/render.cjs" still "$shape" ring-ports ring-leak side 10.25 ring-whole
done
node "$study/inserts/inserts.cjs" clip feed
```

The 96-frame feed insert keeps the same camera and timing as the original.
Compare `frames/feed/0074.png` and `0082.png` against the same numbered frames
in `inserts-round3` and Helium's `feed-comets/f74.png` and `f82.png`. The archived
Helium montage used previous frames 72 and 80 in those two rows.

## Earlier designs

**Round 2.** The owner: "It was supposed to be the ring round the edge between the body and the bulb that we
tighten, and the fireflies would vent out of there a bit" and "the 'feed tubes' were supposed to be on the outside of
the ship, the pipes by the rivet close up". So: `waist-modest` / `waist-bold` pull the whole coupling ring in
(t 1.00 to 1.40: bands, ribs, return lines, drum and the arms' hinge circle) and swell the bulb behind it;
`ring-ports` puts eight copper feed pipes with sight glasses on the outside over the ring (pipe 0 is the inserts
study's feed line, `inserts/parts.js` `feedLine`, same position and sight glasses; its embers pass is copied as
`shaders/pipe-embers.wgsl` for eight pipes), entering the ring, the swarm's embers born at the eight ports inside;
`ring-leak` lets a few embers seep out of the seam between ring and glass at twelve flickering points, at a rate set
by the drive pressure. Commands: `clay` (blocking tiles, surface channel 4 as clay), `waist` (beauty sheet),
`ringvent` (the vent shot, two framings). Round 1's rows are marked `history` in the tables.

Round 1 (history) follows.

The owner: "the little ringed neck around the engine we should pull in a bit, and then make the bulb a tad bigger so
it's kinda a narrower chokepoint, and then we should make there be little tubules in there pushing firefly. And we
should show a vent scene and make it have a few fireflies escaping out". Page:
`~/git/loft/out/serenity-studies/engine/index.html`. Theory and its score: `PREDICTIONS.md`.

Everything renders on the composed baseline (`../baseline/`, its picks unchanged) with one (shape, tubes, vent) triple.

```sh
node scenes/serenity_studies/engine/render.cjs bake      # CPU: bake the mesh tables every command needs (~10 s each)
node scenes/serenity_studies/engine/render.cjs lint      # every needed graph through `loft check`, no GPU
node scenes/serenity_studies/engine/render.cjs check     # today/none/none vs baseline/render.cjs at 2, 5.6, 10.25 s
node scenes/serenity_studies/engine/render.cjs clay|waist|ringvent   # round 2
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

## Round 1 (history): which return lines fed the inner tubes

The coupling drum between the hull and the bulb carries 16 copper **return lines**, eight pairs, at r .437 from
t 1.005 to 1.295 (`orbital_burn/mesh.js`: `beam(at(.437,k,1.005),at(.437,k,1.295),.033,.038,copper)` with
k = ±.116 for j = 0..7). Name a line `j+` / `j-`: pair j at azimuth j·45° ± 15.2° (atan .116/.437), azimuth measured
from +x towards +y (port is 180°, the top 90°). Every tube starts at its line's aft end (r .437, t 1.29), bends down
through the base plate (r .31, t 1.375), runs a sight-glass span (t 1.375 to 1.45: two gold collars, no wall, the
embers visible) and ends in a glowing quartz mouth.

| tubes | fed by | mouths |
|---|---|---|
| `few-thick` | lines `0+ 2+ 4+ 6+` (15°, 105°, 195°, 285°) | r .22, t 1.53; tube i feeds birth sectors 2i and 2i+1 |
| `many-fine` | all 16 lines, `j+` long (mouth t 1.60), `j-` short (t 1.47) | two per birth sector |
| `ring` | risers on lines `0+ 2+ 4+ 6+` into a manifold r .24 at t 1.40 | 24 nozzles, nearest one |

So an ember stream shown in a sight glass on a copper line heading aft along the hull should, to join this study,
end on one of those return lines; line `4+` (195°, low on the port side, nearest the `side` and `tubes-close`
cameras) is the one these renders show best. The embers run plate-to-mouth in half the feed time (.4 s for
`few-thick`), about .5 units/s; a stream in the inserts' sight glass at a similar speed will read as the same flow.
