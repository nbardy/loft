# Serenity · Astra v4

Open `~/git/loft/out/serenity-studies/astra-v4/index.html` locally. Keep
`audio/`, `controls/`, `refs/`, `stills/` and the five MP4s with it.
The page needs no server. Arrow keys step through the shots. **B / C**
compares v3 and v4 directly. Press **1**, **2** or **3** to see a whole
frame, **0** for the curtain and **L** for three matched crops. Switching
Hand-over masters keeps the playhead in place while the silent movie runs.

## Controls

- Jet A is final-tamed. B is final-staged. C is final-volumetric. The split
  plays B above C at the same time. The clipping limit counts any RGB
  channel reaching 254 in the lossless frame. The H.264 composer reserves
  headroom for chroma subsampling on both halves.
- Bridge and feed A come from the 6cec2803 controls in the v3 gallery.
  The earlier cabin has no center post. The column detail is a 216 px
  square from the wide shot enlarged three times. The closer grip is a
  separate camera at frame 84. The feed strap hides the glass at 36, so
  the extra view holds that instant under the frame 74 camera.
- Engine A is the archived brighter opening study. B uses the dark
  opening-v3-before camera and materials. C enables a pair of additional
  draws through Lens[16].y. Both use the v3 swarm. The chamber and close
  feed share Flight, slag and wake in `inserts/ricochet.wgsl`. The chamber
  projects the historical paths into strips in each exposure and adds
  their radiance before the film pass. The wall lighting stays fixed.
- Orbit keeps the three historical stages through 96010be4. Neither
  preset 43 nor 44 has a new render.

## Rebuild

Use the existing fitted hull tables in `out/fitted-loft`. Keep the sibling
`astra-v3`, `opening-v4` and `helium-swarm` folders and the two owner crops
in `$ASTRA_OUT/refs`. The drivers submit GPU batches to agent-build.

```sh
export LOFT=/Users/nicholasbardy/git/loft/target/lab/loft
export ASTRA_OUT="$HOME/git/loft/out/serenity-studies/astra-v4"
export OPENING_V4_OUT="$ASTRA_OUT/work/engine"
study=scenes/serenity_studies
node "$study/baseline/render_jet_ab.cjs" --v4
node "$study/inserts/watch.cjs"
node "$study/astra_v4/feed.cjs"
node "$study/opening_v4/render.cjs" sparks stills
node "$study/opening_v4/render.cjs" sparks clip
node "$study/astra_v4/publish.cjs"
```
