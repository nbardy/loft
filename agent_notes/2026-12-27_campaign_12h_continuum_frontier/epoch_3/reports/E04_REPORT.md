# E04 · Carving the moving face

**Do not promote for likeness.** The cuts changed depth, shadowing and tooth visibility. They did little for masked shading and left every measured silhouette sample unchanged. The outer fit accounts for all of the contour gain over PCA.

[CPU proof](e04_carved_carrier_proof.webp) · [All controls](held_controls.webp) · [Registration and errors](held_registration.webp) · [First returns](cavity_audit.webp) · [Clay sweep](clay_sweep.webp) · [Metrics](metrics_e04.json) · [Live scene](e04_carved_carrier.loft)

## Group test

The entries below are means of two per-exposure RMS values. Each cell gives symmetric visible contour error in pupil spans followed by low-pass linear luminance error. Lower is better.

| Subject | Refitted PCA | Mesh + relief | E04 | DINO off | Legacy E02 |
|---|---:|---:|---:|---:|---:|
| Idris Elba | .09279 / .05710 | .06813 / .05499 | .06813 / .05497 | .07282 / .05500 | .03235 / .05777 |
| Chris Hemsworth | .06406 / .06333 | .05938 / .06481 | .05938 / .06532 | .06548 / .06462 | .06961 / .06414 |

Elba improved **26.58% / 3.74%** over PCA. Hemsworth improved **7.31%** on contour and lost **3.15%** on shading. Neither reached 15% on both. Versus relief, shading improved 0.04% for Elba and worsened 0.79% for Hemsworth. Only 8–11 common skin samples moved per exposure. Masks exclude eyes, beard, occluders and colored spill, so this score weakly tests the cavities. E02 is historical and may share source events. The independent four-way recognition test has zero raters. E03 remains blind pending the common comparison.

[Seven training photos](freeze.json) comprise Elba 01–04 and Hemsworth 01–03. Training yaw spans before safety attenuation were 10.84° and 28.68°. Elba depends on the small Venice face. Hemsworth has only one usable cheek arc per reserved view, just 52 pixels in 04. No profile depth was observed. We independently marked the same H04 photos in [native pixels](marks_audit.webp). Shared cross-lane mask or camera equivalence has not been established.

[One held pass](held.json) on Elba 05–06 and Hemsworth 04–05 followed the [frozen solver](solver.md). All 20 [predictions](held/) were archived before the 6+5 production refit. Matched cameras, expression, lighting, outer vertices and support are checked in [audit_bundle.py](audit_bundle.py). The studio renders use these poses with common display lighting. Their captions report the separate masked photo scores. The raking macros use the later production fit and have no test score. Radial smoothing across lid and lip segments and corneal highlights affect display only. On the withheld hood and nostril landmarks the projected rim error fell 12.12% and 2.88% versus PCA, respectively for Elba and Hemsworth. The mesh and carving share those projected controls, so this does not separate the two.

## What the cuts did

E04 uses the B2 seated native GNM mean, B1 subdivision, E01's decoder tangent and DINO encoder, E02's normal estimator and D04's interval construction. We jointly fit 64 decoder directions, 36 smooth extra directions and four rim controls. Signed section landmarks enter the photo objective. Training shading uses the carrier. The held shader adds the effects of the changed normals. The rolled edge model is piecewise and the fitted faces still look like ungroomed sculpt studies.

Thirty [anchor triples](safety_frames.json) rebuild 46 local fields from the live vertices. The two air sections per nostril overlap behind an added ala. Capped elliptical sweeps form rolls, undercuts and hood folds. Both key and camera intersect them in object space. The live host starts at a raster front hit. It follows connected air to its rear crossing and fades positive overhangs within a 1.25 mm guard. The control changes normals only. No painted mouth seam is used. These are local first returns, without a global winding solve in the shader.

| Production check | Elba | Hemsworth |
|---|---:|---:|
| Longest additional air paths at −28°, smile, L / R | 12.20 / 11.29 mm | 11.18 / 13.10 mm |
| Frontal smile tooth pixels before → after | 1,559 → 930 | 1,584 → 923 |
| Frontal rest tooth pixels before → after | 158 → 0 | 178 → 0 |
| Peak frontal lid recess at smile | 2.38 mm | 2.37 mm |
| Changed boundary samples | 0 / 39,297 | 0 / 38,951 |
| Flips / new contact pairs / neck movement | 0 / 0 / 0 mm | 0 / 0 / 0 mm |
| Peak closed gap | .14182 mm | .14182 mm |

All [64 deep rays](closed_patch.json) passed an independent closest-triangle and winding check on capped nasal patches at ±0.08 mm from the wall. This confirms open recesses, not a complete respiratory passage. Both nostrils stayed open in the turn. The predicted near-side advantage did **not** hold consistently. The 0.25 mm sampled collars had zero displacement and normal changes. This does not certify every angle. Interior joins can still show under magnification, especially the small shelf above the nasal opening and the segments of the hood. There is no independent wet strip to detach. Highlights follow the first visible tissue. The smoothstep weight has a maximum slope of 1.2 per mm over the 1.25 mm guard. A blended field would also need the gradient term from the distance difference times that slope. Here the shader solves the quadratic crossings first and then weights their contributions. It never marches a blended distance.

The [motion audit](safety.md) checks 86,842 host triangles, six contact poses and 110 free neck vertices. Hidden native liner intersections remain. The live blink eases the orbital edit toward a rigid seat and lifts each crease by up to 0.8 mm. This reduced sampled lid-margin intrusions from 10,931 to zero in 462,400 samples. The production safety guard attenuated edits by up to 9.84 and 8.73 mm. These constraints limit identity freedom.

A [separate CPU study](secondary.webp) covers 1.03.08–09 with paired philtrum ridges, a rolled helix and an inset conchal bowl. [Rest and smile checks](secondary.json) found zero flips. Run `./cpu.sh secondary.py` to reproduce it. These additions are excluded from the live scene and the photo scores.

## Metal handoff

[WGSL](wgsl_check.json) and [offline Loft](loft_check.json) passed. All four passes are deterministic. Maximum three scheduled storage buffers per stage plus the live parameter buffer, zero workgroup bytes, 12,546,240 file bytes. **Apple M4 timing remains open.** Only the orchestrator should run these commands from the repo root. Subject 0 selects Elba and 1 selects Hemsworth. Yaw adds to the turn. Time 1 s approaches the upward smile and 2 s reaches closure.

```sh
set -eu
export WGPU_BACKEND=metal
export PATH="$HOME/.local/bin:$PATH"
D=out/campaign_12h_continuum_frontier/epoch_3/E04_carved_carrier_likeness
S="$D/e04_carved_carrier.loft"
mkdir -p "$D/metal"
for id in 0 1; do
  for cut in 0 1; do
    for t in 0 1 2; do
      tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$S" \
        --size 1024x1024 --precision f32 --variant det-only --time "$t" \
        --live subject="$id" --live cutters_on="$cut" --live key_pitch=-18 --live yaw=8 \
        --out "$D/metal/s${id}_c${cut}_t${t}.webp"
    done
  done
  for block in 1 2 3; do
    "$HOME/.local/bin/agent-build" --zero-contention --cpu-cores 1 -- \
      target/lab/loft profile "$S" --size 1024x1024 --precision f32 --variant det-only \
      --set subject="$id" --set cutters_on=1 --set key_pitch=-18 --set yaw=8 \
      --timestamps immediate --warmup 30 --frames 300 --json "$D/metal/s${id}_block${block}.json"
  done
done
"$D/cpu.sh" score_metal.py
```

Keep the moving clock. Use earliest start to latest end per frame, sample 285 of 300, median across three uncontended blocks per subject. Both must meet 12 ms. [The scorer](score_metal.py) rejects a static clock or changed shader within a subject. Check resolution and overrides against the command log.

For CPU replay inside E04 use `./cpu.sh audit_bundle.py`, the [safety commands](safety.md), `./cpu.sh cavity_audit.py`, `./cpu.sh closed_patch.py` and `./cpu.sh e04_carved_carrier.py`. These reuse the saved fits. The [solver](bundle.py) refuses to score a second holdout over the archive. The [one-core launcher](cpu.sh) directs temporary files, caches and agent-build state into this lane to respect the write boundary. That isolates CPU slot accounting from other lanes. The Metal handoff uses the shared host gate.
