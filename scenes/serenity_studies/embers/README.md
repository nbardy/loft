# Embers study

Two studies on the opening of the Serenity film: (A) the rhythm of the synchronising swarm, (B) what one ember looks
like. The page is `~/git/loft/out/serenity-studies/embers/index.html`.

## Run

From anywhere (the script changes to the checkout root). It runs on the CPU and wraps each GPU batch (one variant) in
`agent-build --gpu-share`:

```sh
node scenes/serenity_studies/embers/studies.cjs                 # render whatever changed, rebuild the page
node scenes/serenity_studies/embers/studies.cjs beat droplet    # only these variants, then the page
node scenes/serenity_studies/embers/studies.cjs still beat 3.9  # single frames of one variant
node scenes/serenity_studies/embers/studies.cjs match           # variant 0 against the original renderer
node scenes/serenity_studies/embers/studies.cjs census          # neighbour counts against radius
```

Frames are cached in `out/serenity-studies/embers/.cache/` under the hash of the forked sources, the dial table, the
trace, the time and the size. A rerun renders only frames whose inputs changed.

## Variants

All in [variants.js](variants.js): `kind` (`timing`, `look` or `pick`), a slug `name`, one `line`, a `timing` and for
looks a `look` index. `studies.cjs` has one handler per kind.

| name | kind | what it changes |
|---|---|---|
| original | timing | The film: 0.32 Hz clocks, radius 0.110, front 0.55 units/s, crossing in 0.5 s |
| slow-small | timing | 0.16 Hz clocks, radius 0.075, front 0.15 units/s, glow lingers 2.5× |
| crackle | timing | Radius 0.05 at the relay's percolation edge |
| slow-wave | timing | Film radius, 0.2 Hz clocks, front slowed 3.6× |
| stepped | timing | An 8 Hz relay clock: the front advances in discrete shells |
| beat | timing | Scored pilot: small wave at 0.85 s, big one launched at 2.7 s lands near 4 s |
| fizz | timing | 0.5 Hz clocks, radius 0.06, fast front |
| swell | timing | 0.14 Hz clocks, radius 0.15: one slow, fully connected swell |
| soft, even, rim | timing | Film timing with the flies moved out: `edge` 1.3, 2 and 3 (density over the disc goes as r^(edge-2)) |
| slow-small-even, slow-small-rim, beat-even, beat-rim | timing | The same spreads on two other timings |
| dot | look | The original glowing dot (look 0) |
| char-flake | look | Tumbling plate of char: dark crust, burning rim, veins that flare |
| spitter | look | Motion-smeared head that spits three daughters on a flash or strike |
| filament | look | A curling thread that burns along its length over its life |
| droplet | look | Molten bead whose crust cracks open with heat |
| smoky | look | A small core lighting its own smoke |
| comet | look | Merge, layered: crusted bead head, molten smear behind, a wake of lit smoke, daughters on a flash |
| lifecycle | look | Merge, in turn: sealed bead in smoke; a flash ruptures it into a spitting streak; it re-crusts |
| mixed | look | Merge, population: each coal is a spitter, droplet or smoky coal by its identity |
| r1-dot, r1-spitter, r1-droplet, r1-smoky | ref | Round 1 clips and stills, copied as references (no render) |
| pick | pick | beat timing with the spitter ember, 0 to 8 s, drive pinned to the original from 4.5 s |

To add a timing, add a line to `T` and an entry to `variants`; the knobs are documented at the top of `variants.js`
and checked by `validate()` (for example, a hop that would overflow the relay cap is an error, not a silent clamp).
To add a look, write a handler in `looks.wgsl`, add a `case` to `lookShape` and `lookColor`, and add an entry with
the next `look` index (and raise the limit in `validate`).

### Merging looks (round 3)

`STUDY_OUT=~/git/loft/out/serenity-studies/ember-merge node scenes/serenity_studies/embers/studies.cjs r1-dot r1-spitter r1-droplet r1-smoky comet lifecycle mixed`
writes the merge page. Only the named variants render; a named `ref` variant copies its clip and reads its stills
from round 1's folder (or the sibling `study` it names), and variants with nothing in the output folder are left off the page. The merges share the
parts of looks 2, 4 and 5 (`smear`, `daughters`, `bead`, `smokeLight` in `looks.wgsl`) and one rule: below about four
pixels, where crust and smoke have nothing to show, every merge keeps the spitter's smear.

## What is forked

Only files in this folder. Everything else is read from `../../orbital_burn/`.

- `swarm.wgsl`, `swarm.loft`: 128-tick inbox ring (was 32); host-supplied relay stretch, lag cap, relay quantum and
  glow linger (row 261); a pilot cue sheet (row 262); pinning the drive to the original's recorded trace (row 263 and
  the `Trace` table). Row 264 carries the spawn law (`edge`) and the pilot core radius (`pilot`).
- `motes.wgsl`, `looks.wgsl`: the sprite pass, with look 0 on the original path and five new looks.
- `fitted.loft`, `fitted_scene.loft`: the graph, repointed at the fork.
- `probe.loft`, `probe.wgsl`, `probe-show.wgsl`: the swarm alone with a per-tick recorder, printed as exact pixels.
  It gives the ring brightness strips, the drive numbers and the trace for pinning.
- `compose.py`: census, strips, sheets and the page.

With the original variant the fork's pixels equal `fitted-native.cjs` exactly (`studies.cjs match`).

## Keeping the launch

Any change to the swarm changes heat, opening and pressure later in the flight (see the page's numbers). Set
`pin` on a timing (the pick uses `pin:4.5, pinRamp:1`) to blend the drive state onto the original film's recorded
trace. From `pin + pinRamp` on, the drive is bit-identical to the original. The sound score is derived from the
swarm, so any timing change needs the score re-recorded for a final.
