# Serenity · Astra 6.3

Open `~/git/loft/out/serenity-studies/astra-synthesis/index.html` directly in a browser.
Use the two handles, or press 1, 2 and 3 to blink between complete frames. Press 0 to
restore the curtain and L to see the same 2.5× crop in all three takes. The arrows step
through shots. A shot's hash can be bookmarked.

## Reproduce the studies

From a Loft checkout with its fitted assets, use the existing lab binary. The render
drivers request their own managed GPU slots. The final command only publishes, and
requires the assembled proof tree plus the adjacent preserved studies.

```sh
export LOFT="$HOME/git/loft/target/lab/loft"
study=scenes/serenity_studies
node "$study/astra_synthesis/planet.cjs"
node "$study/helium_cinema/render.cjs" render --variant astra --camera Flight,Neck,Cover
node "$study/astra_synthesis/publish.cjs"
```

The [bridge](../inserts/README.md#night-watch) and [engine](../engine/README.md#astra-synthesis)
drivers describe the remaining renders. The publisher checks every relative file and
the dimensions of each comparison PNG before writing the offline review. Keep the
sibling directories when moving the review tree.

## What is held fixed

- **Orbit** uses a 420 km Earth camera. Presets 40 and 41 share geography and
  three spherical decks. Their optical depths are sampled at chord midpoints.
  The still camera pairs two mirrored sets of four rays across each pixel.
  Those finer cones resolve the height gradients of individual cloud tops.
  The moving cameras use the mean top within each column.
  The upward flux of a district estimates skyglow through those decks. It is a
  local approximation, without a full lateral scatter solve. Preset 42 retains
  the oblate figure and the rings' optical-depth profile. IDs 0–39 remain selectable.
- **Flight** uses the baseline film path and 96 Hz preroll. The archived hybrid
  exterior contains a large white artifact, so its middle control is the earlier
  intact Helium 39. The night portrait uses the hybrid itself.
- **Bridge** compares matched cameras at the same story times. Lighting controls
  use the sets from `92f70308` and `fb1f8a49` on the same new camera path.
  The wide holds the first view on frame 84. The shoulder uses the dolly
  there, and the closer grip
  is a third angle. The separate windscreen row holds the cabin constant.
- **Cinema** uses the original indexed mesh, enamel layer, 16–48 adaptive samples,
  eight bounces and starlight-v4. The earthshine on secondary rays is a smooth disc
  integral approximation. The visible planet uses the detailed primary model.
- **Engine** uses the same bulb and the same camera for each waist. The three
  shapes are `thick-ring-mid`, `thick-ring-hero` and `thick-ring-astra`.
  The feed comparison uses the original lossless frames, since Helium's archived before
  montage sampled two frames early. Frames 1–45 of the clip reuse the original
  frames. Both sight glasses are below frame through 46, and fresh renders of
  frames 0 and 46 matched exactly.

The two silent clips, the three Hand-over masters and the boost tests remain separate. The
review links the existing 60-frame jet comparison and the 28 available end-sky frames.
