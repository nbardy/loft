# An engine with no fire in it

A second voice for the firefly vessel in the film's opening: four engines and two developed from them, none of which
burns anything or has a noise source. Physics, predictions and scores: [PREDICTIONS.md](PREDICTIONS.md). What the
audio engine made hard: [ENGINE_NOTES.md](ENGINE_NOTES.md).

```sh
node scenes/serenity_studies/sound/alien/bake.js batch        # every stem, one hold of the GPU (about a minute)
uv run scenes/serenity_studies/sound/alien/analyze.py stems ~/git/loft/out/audio-engine/alien
node scenes/serenity_studies/sound/alien/page.js              # mixes, meters, ~/git/loft/out/audio-engine/alien/index.html
```

| File | What it is |
|---|---|
| `alien.loft` | the scene: places, 152 modes (24 gyration rungs, the hull's five, the quartz shell), levels |
| `alien.wgsl` | two passes: `sources` (the four engines, from `Sprites` and `Vessel`) and `after` (the glass's beat) |
| `swarm.wgsl` | a copy of `../engine/swarm_sound.wgsl` |
| `bake.js` | the stems and their settings; validates the shaders with naga before it queues for the GPU |
| `analyze.py` | band shares, marks, checks, spectrograms |
| `page.js`, `text.js` | levels, the film's mix, the film's meters, the page |

Round 2 stems: `hum` (the windings' hum: the machine's own bed), `shove` (the embers' strikes on the mount), `sway` and
`breath` (the dive with `fall`, `spread`, `edge`, `bite`, `teeth`, `sip`, `reach` set; see `bake.js`). The page puts the
engine in front: the glass 4 dB under it, the hum 1 dB under its quietest half second, no film bed before 12.75 s.

Round 3 (`combine.py`, no bake): `horn-duck-SHELL` (the Horn ducked by the Beat) and `horn-lock-SHELL` (the Horn's dial
pulled by the Beat's line), made from the baked `horn` and `beat-SHELL` stems while the GPU queue was closed. Run it
before `page.js`: `uv run scenes/serenity_studies/sound/alien/combine.py ~/git/loft/out/audio-engine/alien`.

One engine alone: `--set horn=1 --set glass=0`. Under the crystal shell at the page's level: `--set shell=1
--set horn=0.0161` (levels are in `rows.json`). The engines add in one scene: Dragon under crystal is
`--set shell=1 --set flare=4 --set lurch=0.25 --set horn=0.00726 --set dive=0.1188 --set bottle=0.3803`, and
`bake.js batch check-dragon` bakes exactly that for `analyze.py` to compare with the page's sum of stems.
