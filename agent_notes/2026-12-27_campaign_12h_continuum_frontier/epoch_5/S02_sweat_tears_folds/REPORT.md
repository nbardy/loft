# S02 · After the rain

[Proof plate](s02_sweat_tears_folds_proof.webp) · [Scene](s02_sweat_tears_folds.loft) · [Measurements](metrics_s02.json) · [Native frames](proof/) · [Predictions](DESIGN.md)

**CPU evidence only.** The 1024² Metal frame budget and the independent portrait score above 8.5 remain open. E07’s [elder trace](../E07_photoreal_speech_heroes/metal/s2_profile.json) reports contention. No S02 GPU work was run.

## Live controls

`expr` moves from closed lips at 0 to the E07 smile at 1. `phase` advances one wetting event from 0 to 1. `wetness` scales the supply of rain, sweat and tears together. At zero the original ocular film remains. `yaw` spans ±55°. `clay=1` strips pigment, dress and fibres, leaving the displaced surface and water. The clay trail is tinted for inspection.

## What the replay showed

In the [four-frame sequence](s02_sweat_tears_folds_proof.webp), follow the bead beside the viewer-left nostril. It travels 17.43 mm outward while dropping 32.64 mm and deviates 3.35 mm from its straight chord. In the eye sequence, the first tear follows 2.69 mm of the film mesh before crossing 0.40 mm from the margin onto the skin.

| Region | Largest lateral difference with crease resistance removed, at equal height | Source ID |
|---|---:|---:|
| Forehead | 4.12 mm | 17 |
| Crow’s-feet | 5.41 mm | 7 |
| Nasolabial fold | 1.78 mm | 5 |

The 32 mobile sources and 256 pinned beads use 143,442 skin triangles. At phase 1, 1,216 skin samples stayed within 0.000024 mm of their recorded facets. No step climbed. At phase 0.69 the 32 moving centers stayed fixed between +14° and −32° yaw. Releasing the smile moved one center by 9.36 mm.

The [wet hero](proof/hero.webp) shows 260 caps. The peak refracted lookup shift was 2.89 px. Across 5,194 trail pixels with coverage above 56% and fibre opacity below 15%, mean display-linear luminance fell from 0.2550 [dry](proof/dry.webp) to 0.1878 wet. Neither the 4,410 under-brow nor the 30,135 submental samples received film or drops. The shader combines depth-tested rainfall with anatomical exclusions. Before those exclusions, 2,094 and 10,027 samples respectively had more than 1% geometric access.

[WGSL](wgsl_check.json) and [offline Loft](loft_check.json) passed with 16/16 deterministic passes, five storage buffers at most per stage, zero shared bytes, zero species hits and a separate 1024² `rgba16f` Fiber target. The repeated hero and the two dry phases matched their respective uncompressed hashes. None of the 13 fixed views overflowed the fibre lists.

## Coupling

S02 uses the age-78 E07/C05 skin, lashes, speech endpoints, hair and M05 neck. Extra M05 relief responds to transverse shortening fitted from each local triangle fan. The seed table contains barycentric sources, triangle neighbors and release parameters. Every frame the shader walks the posed triangles under projected gravity. A penalty on the change in surface normal resists motion across folds. The [model](DESIGN.md) and the zero-penalty control use identical geometry.

An oblique rain depth map supplies S01-style directional shelter. Film uptake darkens the diffuse layer and narrows its highlight. Accepted segments leave a curved wet streak. Each head intersects a sphere clipped at its tangent plane. A Snell ray at index 1.333 samples shaded skin behind the cap. Fresnel reflection uses finite studio lights. The water resolves under the separate fibre layer.

This is a bounded, quasi-static walk. Changing expression recomputes the event from its source. It omits coalescence and detached drops. The optics use a tangent-plane backing, a local focusing approximation and a single visible water layer. CPU coverage uses double-precision edge equations with f32 shader arithmetic and half-float color buffers. Device coverage and rounding can differ.

## Reproduce from the checkout root

```bash
D=out/campaign_12h_continuum_frontier/epoch_5/S02_sweat_tears_folds
bash "$D/verify.sh" rebuild
```

Omit `rebuild` to reuse the packed tables. The script checks WGSL with holes forbidden, checks the Loft scene offline and runs the CPU replay through the one-core light gate. [Geometry license](../../../character-weights/GNM-LICENSE.txt).

### Metal orchestrator only

```bash
D=out/campaign_12h_continuum_frontier/epoch_5/S02_sweat_tears_folds
bash "$D/metal.sh" capture
bash "$D/metal.sh" profile
```

[The wrapper](metal.sh) captures all [fixed views](views.json) and writes each run under a fresh `metal/` directory. Profile when the host permits exclusive timing. [The scorer](score_metal.py) requires all twelve uncontended 300-frame blocks to meet 12 ms at rank 285, after 30 warmups. Hero commands expanded for a single block follow.

```bash
cd out/campaign_12h_continuum_frontier/epoch_5/S02_sweat_tears_folds
export PATH="$HOME/.local/bin:$PATH" TMPDIR="$PWD/.cache" WGPU_BACKEND=metal
mkdir -p metal "$TMPDIR"
out=$(mktemp -d "$PWD/metal/hero.XXXXXX")
lock=../../../../tools/gpu_lock.sh
loft=(env HOME="$out" XDG_CACHE_HOME="$TMPDIR" ../../../../target/lab/loft)
scene=(s02_sweat_tears_folds.loft --variant det-only --precision f32 --size 1024x1024)
"$lock" --gpu-share --cpu-cores 1 -- "${loft[@]}" render "${scene[@]}" --time 0 \
  --live clay=0 --live expr=.83 --live phase=.69 --live wetness=1 --live yaw=14 --out "$out/hero.png"
"$lock" --zero-contention --cpu-cores 1 --timing-json "$out/hero.lock.json" -- \
  "${loft[@]}" profile "${scene[@]}" --timestamps immediate --warmup 30 --frames 300 \
  --set clay=0 --set expr=.83 --set phase=.69 --set wetness=1 --set yaw=14 --json "$out/hero.json"
```
