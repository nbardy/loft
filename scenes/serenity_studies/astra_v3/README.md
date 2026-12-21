# Serenity · Astra v3 Dial-In

Open `~/git/loft/out/serenity-studies/astra-v3/index.html` directly. The review travels with
`controls/`, `stills/`, `refs/` and the four MP4 files. It needs no server or render caches.

Drag either divider, press **1**, **2** or **3** for a whole frame, **0** to reset or **L**
for matched crops. Arrow keys step through the shots. Select a reference thumbnail
to put it beside the corresponding v3 render. Each shot has a bookmarkable URL.

## Rebuild

Run from this worktree with the fitted hull tables available at `out/fitted-loft`.
The drivers submit render batches to `agent-build`. Run the planet and jet drivers
in sequence because they write per-variant shader includes to `baseline/gen`.

```sh
export LOFT=/Users/nicholasbardy/git/loft/target/lab/loft
export ASTRA_OUT="$HOME/git/loft/out/serenity-studies/astra-v3"
study=scenes/serenity_studies
node "$study/astra_synthesis/planet.cjs" --v3
node "$study/inserts/watch.cjs"
node "$study/astra_v3/feed.cjs"
node "$study/baseline/render_jet_ab.cjs" --v3
node "$study/astra_v3/publish.cjs"
```

The publisher reads previous frames from the adjacent `planet-v2`, `inserts-round3`
and `astra-synthesis` trees. The earlier bridge comparisons use the archived dolly.
Two extra controls need the old sets and shaders. To generate them from a fresh
checkout, run this before publishing. The archived insert runner reads its own
working directory, so use the absolute path to the new probe list. The earlier
runner predates `INSERTS_OUT`, so point its study output at the isolated proof tree.

```sh
controls="$PWD/$study/astra_v3/controls.cjs"
for rev in 92f70308 6cec2803; do
  src="$PWD/out/astra-controls-$rev"
  mkdir -p "$src/out"
  git archive "$rev" stdlib scenes/orbital_burn scenes/serenity_studies | tar -xf - -C "$src"
  ln -sfn "$PWD/out/fitted-loft" "$src/out/fitted-loft"
  if [ "$rev" = 92f70308 ]; then
    sed -i '' "s|out:'inserts-round3'|out:'astra-v3/work/$rev'|" "$src/$study/inserts/shots.js"
  fi
  INSERTS_OUT="$ASTRA_OUT/work/$rev" node "$src/$study/inserts/inserts.cjs" probe "$controls"
done
```

## Reading the comparisons

- **Orbit** uses presets 35, 40 and 43. The daylight reference is the unchanged
  preset 41. The outbreak compares archived 37, 42 and 44. The weather in the
  archived portrait predates a change to the shared storm function. The new
  handler keeps that older marbling separate from the existing preset table.
- **Bridge** uses the watch take. The wide holds the opening lens at frame 84.
  Shoulder follows the dolly at 84, and the grip uses a tighter camera on that beat.
  The old and new obliques are relative to their respective aisle centerlines.
- **Feed** keeps the original camera move. At frame 36 the strap still hides the
  glass. The companion close-up advances the lens to 74 and holds the combustion
  clock at 36. This extra view is outside the movie.
- **Boost** compares `final`, `final-tamed` and `final-staged` at identical timestamps.
  The film camera keeps planet 35 and starlight-v4 for all three. Highlight clipping
  counts pixels where any RGB channel reaches 254 or 255 in the lossless plate.
