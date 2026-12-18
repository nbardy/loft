# Scoring the cut

```
node scenes/serenity_studies/sound/engine/cut/score.js [--timeline FILE] [--picture FILE] [--chamber STEM] [--out DIR] [--solve]
node scenes/serenity_studies/sound/engine/cut/verify.js [--timeline FILE] [--out DIR] [--moved]
```

`score.js` writes `<picture>-scored.wav` (16-bit, 48 kHz, as long as the picture) and `<picture>-scored.mp4` (picture stream copied, AAC 192k)
to `--out` (default `~/git/loft/out/serenity-studies/baseline/clips`). `verify.js` measures them. Nothing but `timeline.json` holds a time.

## timeline.json

Seeded from `baseline-v2.json`: `segments` are the same rows in the same order (`name`, `frames`, and `from`/`to` in film seconds for the two
film segments; a row without `from` is an insert). Added:

| field | meaning |
|---|---|
| `fps`, `picture` | frame rate; the picture to mux (`--picture` overrides) |
| `chamber` | the opening's chamber stem (engine, film time, 13 s); `--chamber` overrides. `chamber-crystal.wav32f` and `chamber-bright.wav32f` are baked on demand (`driver.js chamber`) |
| `launch_film_s` | the film time of the launch (13.0), for the check |
| `interior_gain_db` | the one gain on the interior stem. `score.js --solve` finds it (insert span `interior_below_opening_lu` LU under the opening's 0 to 5 s) and prints it; put it here |
| `fade_ms` | fade at each cut where film meets an insert (30) |
| `interior_tail_s`, `interior_fade_in_s`, `interior_fade_out_s` | the interior bake runs this long after the last insert; fades in over the end of film-a (at most 0.5 s) and out from the last insert's end |
| per insert: `interior_db` | the hull tone's level in this shot (smoothed over `level_ramp_s` at each join) |
| per insert: `mic` | the fixed interior microphone: `{"near": "plate"\|"lever"\|"tube", "m": metres, "from": direction}` (geometry is read from `interior.loft`) or `{"at": [x,y,z], "facing": [x,y,z]}` |
| `sign`: `false_starts` `[[a,b],...]`, `catch`, `warm_until`, `white_by` | frames relative to the segment. Lamp on from `a` to `b` of each false start, strikes on `a` and `b`; catch: ping and buzz; buzz strongest to `warm_until`, fading to a faint hum by `white_by` |
| `cockpit`: `lever_start`, `lever_stop`, `detents`, `estimated` | the lever's travel (frames), ratchet ticks spread over it, a hard strike and a hull thunk at `lever_stop`. `estimated: true` marks cues placed from frames that are being redone |
| `lamp`, `lever`, `level_ramp_s` | shapes of the cues (ramp 3 ms; weights of the strikes; faint levels) |
| `interior_levels` | the scene's `param`s, passed as `--set` (each once): levels this cut invented |

To move a cue, edit its frame and run `score.js`. The interior stem is baked again only if something that reaches the scene changed (it is keyed
by the cue table, camera track, controls, levels and scene source); the rest is JavaScript and takes about a second.

## The scene (`interior.loft`, `interior.wgsl`)

Clock 0 is the first insert frame. The bake keeps 0.5 s before it. `Cues` is a table of rows `[kind, t, a, b]` (row 0 is the count; kinds
1 level, 2 lamp, 3 click, 4 lever, 6 stop; see the header of `interior.wgsl`), written by `timeline.js`. `CameraTrack` is one fixed row per
tick per shot. The ship's controls at the cut (opening 0.822, heat 0.293, thrust 0.064, pressure 0.618 at film 10.625 s) are read from
`out/fitted-loft/replay.json` and passed with `--set` (`opening` is not passed: only the throat's servo reads it and a frozen opening has no
speed).
