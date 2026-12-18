# Rendering study clips through one live renderer

`serve-clip.cjs` renders the Flight camera of `scenes/orbital_burn/fitted.loft` for a range of times through a single
`loft-tools serve` process. Its frames are pixel-identical (decoded RGBA) to `fitted-native.cjs Flight <t> WxH`.
Measured numbers and the reasons are in `FINDINGS.md`.

```
~/.local/bin/agent-build --gpu-share --mem 1 node scenes/serenity_studies/tools/serve-clip.cjs \
    --t0 0 --t1 5 --fps 24 --size 1200x520 --out out/study/clip_flight
```

- Frames are the half-open range `[t0, t1)`: 0 to 5 s at 24 fps is 120 frames, `frame_00000.png` ... `frame_00119.png`.
- `--times 2,5.6,10.25` renders those times instead, in that order (a time earlier than the last one resets the
  swarm and replays it, so any order works).
- `--hash` prints a hash of each frame's decoded RGBA, to compare with a per-frame render.
- `--camera`, `--size`, `--port`, `--tools`, `--scene` have defaults for the Flight camera, 1200x520, port 7811,
  `target/lab/loft-tools` and `fitted.loft`. Run from the repo root of a worktree that has `out/fitted-loft/` and
  `target/lab/loft-tools`.
- Start it inside ONE `agent-build` job as above. The script starts the server itself and stops it at the end.
  Do not leave a `serve` process running outside a job.
- Writes `timing.json` (start-up, static upload, per-frame request count, total and GPU milliseconds) next to the frames.

## Switching a study script

A study today calls, per frame and per variant, `node scenes/orbital_burn/fitted-native.cjs Flight t WxH out.png` with
its own scene file in `scenes/serenity_studies/<topic>/`. Two changes:

1. **One server per variant, not one process per frame.** Pass `--scene scenes/serenity_studies/<topic>/<variant>.loft`
   (and a different `--port` if two run at once; one job at a time is the rule). A clip is one call with `--t0/--t1/--fps`;
   a contact sheet is one call with `--times a,b,c`. The server loads the scene once (about 1.2 s compile plus 14 to 20 s
   to upload the 158 MB of static tables), so group all times of one variant in one call and put several
   variants in one `agent-build` job only if each stays under 10 minutes.
2. **Variants that change tables or `--set` values.** The script uploads the six baked tables from
   `out/fitted-loft/` and the three per-frame tables. A variant that only changes shader or `.loft` text needs nothing else.
   A variant that needs `--set K=V` is not supported (untested: a different `set` selects a different loaded instance, and
   whether that one has the tables was not checked); pass it as a different scene file instead.

Frames are PNG, same as the per-frame path. Encode to stills and clips as before.

## What the script relies on

- Tables go in as raw 32-bit words (`{"u32": n}`), so any table type keeps its exact bits.
- The swarm advances `steps(t) = 140 + round(96 t)` ticks. Before a frame it runs `steps(t) - 1 - done` simulation-only
  ticks with `POST /dump {"table":"Dials","t":t,"omit_pass":[every pass after collect]}`, then `POST /render`
  runs the last tick and the image passes. At 24 fps that is 4 ticks per frame.
- The server handles one connection at a time and takes about 30 ms to see the next one, so each frame's requests are
  opened back to back and answered together; the server takes them in the order they were opened.
