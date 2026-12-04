# Continuum fabrics study

The same two 256² moment banks hold registered relaxed and compressed donors for
the selected fabric. The swatch has a two-sided analytic shell. The ball uses a
longitude and latitude chart with an integer number of weave repeats around the
equator. Both use the same material evaluator and pass linear HDR radiance
through the same presentation shader. The beauty pass traces two continuation
rays and shadows explicit softbox samples. The anchored study window is an
orthographic cut through the same family of folds, with a fixed seed, position,
and light direction.

Run from the Loft root with the lab binaries available. Set `OUT` to a
directory containing `refs/sources.json` and the original JPEGs listed in it.
The refs are used during sheet composition.

```sh
target/lab/loft check scenes/continuum_fabrics_study/main.loft
agent-build --gpu-burst --gpu-util 50 --max-minutes 5 'Verify fabric bank and HDR studio' -- \
  uv run scenes/continuum_fabrics_study/capture.py "$OUT" --verify
agent-build --gpu-burst --gpu-util 50 --max-minutes 5 'Capture fabric study' -- \
  uv run scenes/continuum_fabrics_study/capture.py "$OUT"
uv run scenes/continuum_fabrics_study/capture.py "$OUT" --compose --base 4990ec6e
```

The capture checks an RGB audit readback beside each lossless PNG. Red flags a
non-finite channel, green marks a pixel where a path reached one secondary
surface, and blue marks a pixel where a path reached two. The seam probe
compares both coordinate representations of the same points on the back of
the ball. The live-edit probe checks that changing wear affects roughness and
leaves the stored bank generation steady. Changing the loom seed or fabric
recipe rebuilds the bank.

`--preview` captures four quick views per fabric and
`--preview --compose` assembles them. `--fabric` restricts a capture
to recipe IDs 0–4 in the order silk, linen, denim, velvet, wool. Existing
evidence is reused by name, so choose a separate output directory for every
shader revision.
