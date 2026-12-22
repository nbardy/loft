# Afterwind

Salt Maw · 23 December 2026 · 330 frames at 24 fps · 1280 × 640 · Oasis

[Review the cut](../../out/sandworm_atlas/afterwind.html) · [Film](../../out/sandworm_atlas/afterwind/Afterwind.mp4) · [GPU checks](../../out/sandworm_atlas/afterwind/audit/conservation.json) · [Parameters](afterwind.json)

## What changed

The shot starts 1.25 seconds into the crossing. It uses the existing 192 m motion path at 25.2 m/s, the original Sirocco camera cut and its stereo track. The lift over the buried mouth is a sloped shelf with a collapsing rim. The opening clears the throat before transporting the dust. The exterior grain pass spreads each projected packet over a larger footprint. A single ripple pattern replaces two competing sets of marks. The old settings in sirocco.json and sirocco_front.json keep the previous look.

Set `air_transport` to 1 on action 7 with `dust_light` positive to use this treatment. Hold it at 1 and set `eddy` to 0 for the lighting and source control. The shot uses 1.26. The default `air_transport` is 0.

## What the field contributes

The 2 MiB [eddy.rgba16f](eddy.rgba16f) table contains a vector potential derived from one generated 64³ velocity field. It contains no network weights. The pass interpolates two scales along wind and lift coordinates that move in world space independently of the camera. The large plume comes from Sirocco's moving collar, opening, ground sheets and particle deposits. A maximum plus 23% of the smaller value softens overlap between these optical estimates. This rule is an approximation. It does not establish a physical mass budget for the emitters.

[eddy.wgsl](eddy.wgsl) and [subgrid_flux.wgsl](../../stdlib/physics/subgrid_flux.wgsl) evaluate the potential at shared edges of the 160 × 160 × 128 fine lattice. Each of 51,200 workgroups handles 4³ cells and the positive halo. Compute signed circulation on lower faces, then compute the mean of each parent face by summing around its boundary and dividing by 16. Subtract the linear interpolation of the two opposing means along each component's own axis. This cancels the excess coarse flux. The correction has constant divergence in the block, zero because the fluxes on its boundary sum to zero. A zero potential at outer boundaries closes the volume.

A signed face transfer uses one upwind donor for both neighbors. The minmod slope gives a face value bounded by 1.5 times the donor. The outgoing Courant sum is limited to 0.63, leaving at least 5.5% of the donor even in that limiting case. The velocity checks apply before this scalar limiter. Four redistribution steps start fresh at each requested exposure. This preserves scrubbing and repeatability. It does not evolve a pressure field or perform a full adaptive Cirrus simulation. The four additional working tables occupy 100 MiB plus the 2 MiB asset, including when using the old look. No inference, training or scene-specific host code runs.

## Light

[beam_depth.wgsl](beam_depth.wgsl) integrates the same extinction from a fine cell, a body vertex or a lining panel toward the sun. The camera samples the density and premultiplied source terms. The legacy broad fill is replaced by a [second scattering estimate](return_light.wgsl) that samples sunlit material along six axes with attenuation between samples. The diffuse tail uses increasingly long intervals. This is a low-order approximation. Coarse airborne dust, near-ground haze and resolved grains still have their own passes. There is no learned light model or claim of a measured speedup.

## Measurements

The audit reads back three full GPU tables with the original camera and time settings. It compares the volume with `eddy` at 0 and 1.26. The sum of density is proportional to integrated extinction at fixed pitch. The pitch can differ across timestamps. The check covers redistribution at one instant, not the amount of sand across the cut.

| Scene time | Relative drift of sum | Lowest density | Relative divergence | Worst relative face mean |
|---|---:|---:|---:|---:|
| 2.771 s | 2.43 × 10⁻¹⁰ | 0 | 2.24 × 10⁻⁷ | 6.23 × 10⁻⁸ |
| 6.938 s | 7.05 × 10⁻¹⁰ | 0 | 1.43 × 10⁻⁷ | 2.77 × 10⁻⁸ |

The denominator for each spatial check is RMS component speed, with unit fine spacing. These are measurements from the Apple M4 under shared scheduling. A matched control and a re-render of the same instant let us distinguish the fine transport from the larger art-direction changes.

The two independently rendered audit frames matched the lossless movie inputs byte for byte. Re-rendering the archived front Sirocco frame 53 with the new code changed five pixels by at most one 8-bit level. Its original movie and stills are retained. The 2560 × 1280 portrait uses four samples over a 36° shutter. The film uses one sample per frame and a 56° shutter for grain trails.

## Source and credit

Tianyi Li, Michele Buzzicotti, Fabio Bonaccorso and Luca Biferale. [Dataset for A Generative Diffusion Framework for Physically Consistent 3D Turbulence](https://doi.org/10.15161/oar.it/0tb37-k2367), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). PCDM-Fourier EMA 800000, seed 0, sample 0 from the generated archive. The normalized data is used as a texture. Filter to radial frequencies 8–16 cycles per block and convert to a discrete potential with −conj(d) × û / |d|², dⱼ = exp(2πikⱼ/64) − 1. Set DC to zero. Normalize to unit RMS curl per component, put the three components in RGB, zero A, and store x fastest in little-endian binary16. The asset SHA-256 is `533323caef1c515a4cbcc115179903aaab5aeb46d789d33e17137f1aa9441e26`. The [original numerical probe and conversion script](../../out/sandworm_atlas/air-model-ExCwoL.zip) include the source prefix.

## Reproduce

Run from the Loft checkout with the supplied lab tools. Use a fresh output directory for a changed shader. The exposure helper resumes intact frames. The editorial step uses the original sound and comparison frame in the local study archive.

```sh
export PATH="$PWD/target/lab:$PATH"
export OUT="$PWD/out/sandworm_atlas"
v=tools/loft-verify/salt_maw
s=scenes/salt_maw
loft check "$s/story.loft" --offline
tools/gpu_lock.sh --gpu-burst --gpu-util 43 --cpu-cores 1 \
  uv run --offline --script "$v/check_eddy.py" "$OUT/afterwind/audit"
tools/gpu_lock.sh --gpu-util 46 --cpu-cores 1 \
  uv run --offline --no-project python "$v/negative.py" "$s/afterwind.json" "$OUT/tmp/afterwind"
uv run --offline --no-project python - <<'PYTHON'
import json, os
from pathlib import Path
plan = json.loads(Path("scenes/salt_maw/afterwind.json").read_text())
plan["size"] = "2560x1280"
plan["shots"] = [dict(plan["shots"][0], samples=4, shutter_deg=36)]
(Path(os.environ["OUT"])/"afterwind/portrait.json").write_text(json.dumps(plan, indent=2)+"\n")
PYTHON
tools/gpu_lock.sh --gpu-util 42 --cpu-cores 2 \
  uv run --offline --no-project python "$v/negative.py" "$OUT/afterwind/portrait.json" \
  "$OUT/tmp/afterwind-portrait" face --first 53 --count 1
agent-build --cpu-cores 2 bash "$v/afterwind.sh"
```
