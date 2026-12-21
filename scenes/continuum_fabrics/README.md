# Continuum fabrics

The studio renders satin, flax linen, warp-faced 3/1 denim, cut-pile velvet, and
broken-twill wool under the same two light rigs. The analytic sheet is traced
on both sides. The shader ball has a whole number of donor repeats around the
equator. Both use the same fabric evaluator, four HDR light cards, and up to
two continuation hits. The anchored orthographic crop shows the same yarns
and fold history at each width with unoccluded studio lighting.

The two 256² Continuum donors hold relaxed and pressed states in identical
registration. Changing the seed or fabric lays a new loom. Changing wear
interpolates the registered moments without rebaking. The linear HDR audit
flags nonfinite channels before display and records where one or two
continuation hits contributed. A separate probe tests the shader ball seam.

Run from the checkout root with the warmed lab binaries. Set `OUT` to a new
capture directory and `REFS` to the frozen JPEGs and their `sources.json`.

```sh
./target/lab/loft check stdlib/materials/continuum_fabrics.loft
./target/lab/loft check scenes/continuum_fabrics/main.loft
mkdir -p "$OUT/verification"
set -o pipefail
agent-build --gpu-burst --gpu-util 25 --   uv run --script scenes/continuum_moment_verify/run_verify.py | tee "$OUT/verification/moment-metal.log"
agent-build --gpu-burst --gpu-util 25 --   uv run --script scenes/continuum_fabrics/capture.py "$OUT" --verify
agent-build --gpu-burst --gpu-util 25 --max-minutes 5 'Capture five fabric recipes' --   uv run --script scenes/continuum_fabrics/capture.py "$OUT"
uv run --script scenes/continuum_fabrics/capture.py "$OUT" --compose --refs "$REFS" --base 253d6ac9
```

`--preview` captures the solo profile and the 6, 24, and 1,800 mm views.
Use `--preview --compose` to assemble the contact sheet. `--fabric` restricts
a capture to one or more IDs 0–4 in the order above. A rerun reuses the
completed PNGs and audits for the same shader revision. Each target size uses
a fixed-resolution warm session. Use a new output
directory for a different revision. Composition checks the reference photo
hashes and preserves the native crop rectangles in `renders/metrics.json`.

## Repeating the early fabric comparison

The entry point of the `d5995e1d` study moved here from
`scenes/continuum_fabrics_study/`. The deposit and studio have since changed.
Keep the loom seed, sample window, light direction and framing fixed. A wear
edit should change the roughness without changing the bank generation.
A recipe or loom seed change must rebuild the bank. Test both representations
of the back seam on the ball, then inspect the relaxed and compressed swatches.

Keep a separate output directory per shader revision. Check alpha on the HDR
audit before interpreting its red channel. An empty readback also has zero red.
