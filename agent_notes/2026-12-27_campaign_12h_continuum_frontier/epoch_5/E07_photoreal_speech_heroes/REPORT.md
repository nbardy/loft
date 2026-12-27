# E07 · Portraits in speech

[Scene](e07_photoreal_speech_heroes.loft) · [Proof plate](e07_photoreal_speech_heroes_proof.webp) · [Native views](proof/) · [Metrics](metrics_e07.json) · [Predictions](DESIGN.md)

**Hold promotion.** The new frames use one-core f32 shader replay with half-float attachments. The comparison plate labels the earlier Metal frames separately. No E07 GPU capture or timing was run. Independent visual scoring and the 12 ms Metal p95 remain open.

## Controls

| Parameter | Meaning |
|---|---|
| `clay` | 0 dressed, 1 surface without hair or clothing |
| `light` | 0 warm key on camera right, 1 cool key on camera left |
| `speech` | 0 smile or rest, 0.33 closed m, 0.66 rounded oo, 1 labiodental v |
| `subject` | 0 Idris Elba, 1 Chris Hemsworth, 2 the C05 elder aged 78 |
| `yaw` | −55° to +55°. The head turns relative to the shoulders by 53% of yaw. |

The smile releases into a common polygon on both lip margins. A screened biharmonic solve carries the four poses through the surrounding skin. Each arch has ten separate crowns and a scalloped gumline. The live shader eases between adjacent stops and rebuilds normals and hair seats from the moving triangles. The speech slider controls the pose manually, without audio. The original elder sculpt uses C05 clay as its reference.

## Evidence

[WGSL with holes forbidden](wgsl_check.json) and [offline scene validation](loft_check.json) passed. All 13 passes declare `det: true`. The scene uses at most 5 storage buffers per stage, 0 B of workgroup memory and 173.14 MiB of tables. The scene has a separate 1024² `rgba16f` Fiber target. The WGSL token scan returned zero matches.

| Subject | m enamel px at −55° / 0° / +55° | oo gap mm | v enamel px | v gaps mm | Nearest neighbor below edge mm |
|---|---:|---:|---:|---:|---:|
| Elba | 0 / 0 / 0 | 9.94 | 931 | 0 / 0 | 0.030 |
| Hemsworth | 0 / 0 / 0 | 9.94 | 1139 | 0 / 0 | 0.030 |
| Elder | 0 / 0 / 0 | 9.94 | 991 | 0 / 0 | 0.030 |

The m count precedes hair compositing. The v count includes pixels with less than 50% fibre opacity. The maximum lip separation at m is under 0.000017 mm at the combined edge breakpoints. The upper lip projects 6.38 mm from m to oo. At frontal v, each lower lip touches both central incisor tips. All 12 adjacent lip triangles per subject lie below the lowest upper enamel plane except at those two points. This test covers only the immediate contact area at v.

With the lips sealed, peak sternocleidomastoid displacement rose from zero at 0° to 4.18–4.33 mm at ±50°, swapping sides with yaw. The 30 CPU views had zero list overflows. Reversing 3,198,216 multi-fragment lists preserved every half-float result. Elba’s depth hash stayed fixed under relighting.

## Visual review

- **Elba.** The longer face, warmer cheeks and silver curls read most clearly in the [turn](proof/elba_turn.webp). The [frontal smile](proof/elba_front.webp) exposes 346 gum pixels and four lower incisors. Median enamel sRGB is 140, 130, 117. The crowns still look evenly aligned, and the turn retains a faint under-eye highlight. The translucent edge is a shading approximation.
- **Hemsworth.** The new jaw narrows toward the chin. The [reverse](proof/hemsworth_reverse.webp) shows irregular beard roots and a broken temple line. The expression is more restrained and the hair more orderly than [photo 05](../../references/hemsworth/hemsworth_05.jpg). His likeness is the largest remaining risk. I lowered his camera elevation slightly to match that view.
- **Age 78.** The 77,132-vertex C05 skin retains its lid hoods, forehead folds and neck cords. The [relit cheek](proof/elder_reverse.webp) shows pigment spots, capillary warmth and drier crossed furrows. The stubble remains sparse.

## Reproduce

From the checkout root, `bash out/campaign_12h_continuum_frontier/epoch_5/E07_photoreal_speech_heroes/verify.sh` checks the shaders and scene, replays the fixed views and assembles the CPU plate. Append `rebuild` to repack the tables from the earlier carriers.

### Metal orchestrator only

Run these commands from the checkout root. The host's current shared policy disables exclusive timing. Run the profile command when an exclusive slot is available.

```bash
D=out/campaign_12h_continuum_frontier/epoch_5/E07_photoreal_speech_heroes
bash "$D/metal.sh" capture
bash "$D/metal.sh" profile
```

[metal.sh](metal.sh) uses the [frozen views](frozen_views.json) and records hashes in a fresh lane-local directory. Capture also typesets a separate Metal plate. Profiles cover each hero turn and each frontal v, three 300-frame blocks per view. [The scorer](score_metal.py) rejects contention and missing timestamps. Frame p95 is the 285th sorted GPU span in each block. Every block must meet 12 ms. The following example expands the frontal Elba v commands.

```bash
cd out/campaign_12h_continuum_frontier/epoch_5/E07_photoreal_speech_heroes
export PATH="$HOME/.local/bin:$PATH" WGPU_BACKEND=metal TMPDIR="$PWD/.cache"
mkdir -p metal "$TMPDIR"
out=$(mktemp -d "$PWD/metal/example.XXXXXX")
lock=../../../../tools/gpu_lock.sh
loft=(env HOME="$out" XDG_CACHE_HOME="$TMPDIR" ../../../../target/lab/loft)
scene=(e07_photoreal_speech_heroes.loft --variant det-only --precision f32 --size 1024x1024)
"$lock" --gpu-share --cpu-cores 1 -- "${loft[@]}" render "${scene[@]}" --time 0 \
    --live clay=0 --live light=0 --live speech=1 --live subject=0 --live yaw=0 --out "$out/elba_v.png"
"$lock" --zero-contention --cpu-cores 1 --timing-json "$out/elba_v_1.lock.json" -- \
    "${loft[@]}" profile "${scene[@]}" --timestamps immediate --warmup 30 --frames 300 \
    --set clay=0 --set light=0 --set speech=1 --set subject=0 --set yaw=0 --json "$out/elba_v_1.json"
```

E06 supplied the fitted portraits, dressed raster passes, optical inserts and fibre framework. C05 supplied the refined age-78 endpoint and binding scheme. The two cervical paths and strain response come from M05. The native topology retains [GNM-derived anatomy](../../../character-weights/GNM-LICENSE.txt). F01 supplied CPU arithmetic. The CPU rasterizer uses double-precision edge setup, so device coverage can differ.
