# Raking light

[Compare the frames](../../out/sandworm_atlas/raking_light.html) · [Downloadable offline page](../../out/sandworm_atlas/Salt-Maw-Raking-Light.html) · [Settings](raking_light.json) · [Measurements](../../out/sandworm_atlas/raking-light/measurements.json)

## What the test showed

The high-resolution stills use the same three instants, Oasis grade and camera path as Afterwind. The film remains in the archive. The first question was whether paying for more pixels or more ray samples would be enough. Increasing the number of rays should reduce sampling noise. The sun, sky and dust grid would still place the broad shadow on the same part of the neck.

For each comparison, resample both lossless renders to 1280 × 640 with Lanczos and take the mean absolute luma difference in display codes, weighted by 0.2126, 0.7152 and 0.0722. This measures the size of a change. Inspect the renders for its artistic value.

| Single-sample comparison | Jaw · 3.479 s | Breakout · 4.271 s | Dive · 5.938 s |
|---|---:|---:|---:|
| 1280 × 640 → 3200 × 1600 | 0.56 | 0.56 | 0.56 |
| At 3200, sun 8 → 32 rays, gloss 8 → 24, arc 5 → 15 | 0.06 | 0.11 | 0.13 |
| At those ray counts, first relight including transmission and fill | 8.39 | 13.64 | 16.90 |
| At 1280 with final light, optical folds including finer integration | 1.43 | 1.18 | 1.58 |

The first relight gave the mantle a hot orange patch. The final pass backs down the warm arc, retains some negative fill and lets the lower jaw stay in shadow. The crest now has smaller luminous curls, best seen on the left of the portrait. The teeth still read as a repeated pattern. Dust still obscures the spine in the dive. Judge movement separately before using this setting for a whole cut.

## What Loft evaluates

The physical pitch of the fine volume grows from 0.53 to 1.08 m to fit both banks. A larger output image cannot refine a density grid. The optional `dust_fold_m` control in [story.loft](story.loft) adds four wind-driven shears to the optical reconstruction in [fold_dust.wgsl](fold_dust.wgsl). Each offset depends only on the two other coordinates, giving the continuous transform unit determinant. The fourth shear revisits the first axis. The total displacement bound is 1.909 × 1.49 < 2.85 times the parameter per axis. The fitted box and its integration bounds allow for those offsets.

The camera looks up the density and premultiplied light at the transformed position. For a cached source texel, reverse the four shears to recover its world position before testing solar visibility. Trace the sun along a straight world ray and transform each sample individually. The surface, mouth lining and airborne dust share that integral. The indirect sky and six-direction return are still coarse approximations. This adds procedural structure to the [existing transport](EDDY.md). Finite sampling and clipping at volume boundaries can change integrated extinction. The earlier conservation check applies to the transport step only.

The default is zero. The treatment requires action 7, air transport and positive dust lighting. In a fresh Loft server, all three Afterwind replays matched the archived 1280 × 640 film inputs pixel for pixel. Use a fresh session when testing a preset with omitted fields because a warm session can retain earlier live overrides.

## Recreate the three stills

Use the lab binaries from the main checkout. The preset has the full timeline so these sample indices keep the exact frame centres. Each exposure integrates six samples over a 24° shutter. Capture on Apple M4 used shared scheduling. These are quality tests, with no timing claim.

```sh
export PATH="$PWD/target/lab:$PATH"
plan=scenes/salt_maw/raking_light.json
dest="$PWD/out/sandworm_atlas/tmp/raking-light"
for position in face:53 cross:0 cross:40
do
  tools/gpu_lock.sh --gpu-util 46 --mem 1.6 --cpu-cores 1 \
    uv run --offline --no-project python tools/loft-verify/salt_maw/negative.py \
    "$plan" "$dest" "${position%:*}" --first "${position#*:}" --count 1
done
```
