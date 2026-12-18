# Firefly lab

A page for tuning the film's swarm by hand. Design and scored predictions: [DESIGN.md](DESIGN.md).

```sh
node scenes/serenity_studies/lab/build.cjs            # writes ~/git/loft/out/serenity-studies/lab/index.html (no Rust build)
node scenes/serenity_studies/lab/identity.cjs         # the swarm against the native renderer, bit for bit
~/.local/bin/agent-build --gpu-burst --mem 1 node scenes/serenity_studies/lab/verify.cjs shots|ui|looks|measure
```

Open the page from `file://` in Chrome (WebGPU). Keys: R restart, P pause, F hold the film's settings, K keep as B, B hold B,
C copy settings, 1 2 3 views. Drag turns a side view, wheel zooms, double click resets.

Files: `settings.js` state, choices, Dials map, hash, copy text (shared with `identity.cjs`); `lab.js` page and GPU;
`lab.wgsl` drawing; `record.wgsl` the strip's recorder; `lab.html` shell and CSS; `build.cjs`; `verify.cjs`.
The simulation is `../camera/swarm.loft` compiled to a plan; nothing of it is reimplemented here.
