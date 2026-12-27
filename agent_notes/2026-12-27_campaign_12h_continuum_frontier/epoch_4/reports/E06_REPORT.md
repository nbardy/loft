# E06 · Living portraits

[Scene](e06_dressed_likeness.loft) · [CPU proof](e06_dressed_likeness_proof.webp) · [Native frames](proof/) · [Measurements](metrics_e06.json) · [Predictions](DESIGN.md)

**Hold promotion.** The 1024² stills come from an f32 CPU replay of the live shader with half-float attachments. No Metal commands ran here. Hardware raster snapping, the 12 ms frame and 4.5 ms groom budgets, four-way recognition and the 7.5–8.0 beauty target remain unmeasured.

The smile, iris glints and individual whiskers hold together when relit. Elba’s upper incisors still look too regular. Hemsworth’s brow and jaw read more generically in clay, and the swept crest still groups into a few broad locks. I would withhold the likeness claim until each actor gets at least four of five independent four-way matches in both lighting conditions.

## Reading the evidence

The seven fitting photos span 12.54° of fitted yaw for Elba and 29.51° for Hemsworth. Venice and SXSW receive equal group weight. The four regression photos were already exposed in Epoch 3. Their annotations, cameras, expression basis, second-order lighting and skin masks are fixed across arms. Removing calibration footprints excludes 495 score sites on the microphone view. Hair, beards, hand and microphone do not supply bone observations. The registration scores describe supported facial arcs and masked, 10 mm low-pass linear RGB, with equal weight per reserved exposure. They do not measure recognition or the hidden jaw.

The comparison below uses the **exported neutral mesh** plus the common nuisance motion. Lower errors are better. Contour is RMS as a percentage of interocular distance. Shading is RMS in linear RGB under the archived light. Neither actor reached a 15% improvement on both measures.

| Reserved photos | Contour PCA → E06 | Shading PCA → E06 | Error reductions |
|---|---:|---:|---:|
| Elba 05–06 | 3.588 → 3.195 | 0.04762 → 0.04621 | 10.94%, 2.94% |
| Hemsworth 04–05 | 2.589 → 2.531 | 0.05080 → 0.04871 | 2.27%, 4.11% |

Hemsworth 04 improved from 1.224 to 1.022 on the supported arcs. The microphone still hides part of the jaw. View 05 regressed from 3.955 to 4.039, so the fit does not establish a consistent outline improvement. In the JSON, `mean.packed` scores the final shell and `mean.e06` isolates the earlier fit before the relief pass.

## Geometry and contacts

- The loaded native skin shows zero face reversals and zero non-liner collision pairs over nine expression samples per actor. Projected area bounds stay positive over all eight intervals. Hidden ocular and oral liners still intersect. The bound excludes insertions, hair and clothes.
- Each actor has 296 lashes. Across five expressions per actor, 1,480 root samples and 3,300 film samples sit within 0.135 mm inside the host surface along Z. Measured smile cheek displacement is 2.27 mm RMS for Elba and 2.06 mm for Hemsworth.
- Along the first 10 mm of neutral frontal hair, p95 distance to skin is 0.573 mm for Elba and 0.664 mm for Hemsworth. Maxima are 1.32 and 3.00 mm. Both poses reject intersecting guide centerlines after the first 2.5% of the root link. Widths, cells and intermediate poses remain untested for collisions.

## Replay checks

Both [WGSL](wgsl_check.json) and [offline](loft_check.json) checks passed. All 10 passes are deterministic in the static audit, with at most 4 storage buffers per stage, 0 B workgroup memory and a dedicated RGBA16F Fiber target. The eight native views had no allocator overflow. The busiest lane held 3,635 of 8,192 events. Both relights preserved the opaque depth hash. The five 432 × 288 detail crops come directly from the unscaled RGB8 frames.

At less than 50% fiber opacity, Elba’s front view shows 4,048 enamel pixels and 595 gum pixels. Hemsworth shows zero enamel in all four views even before hair. The six dressed views each show at least 389 tear-film pixels and 1,464 globe pixels. No oral pixel was pure black.

## What runs

The B2/E01 seated topology carries a spatially smoothed training-only PCA displacement, twelve fitted offsets and soft orbital padding. No 9.8 mm limiter or rigid orbital shell is used. M01 relief is sampled on both endpoints. M05 contributes the shortening response. The live carrier is a raster mesh with interpolated normals, separate from D05 and M07’s experimental implicit surfaces. It retains GNM-derived anatomy ([license](../../../character-weights/GNM-LICENSE.txt)).

Both lamp and camera read the same posed surfaces. A refracted iris, wet margin, medial mound, curved lashes, separate dental crowns, scalloped gums and inner wall replace flat appearance cues. B05-style axial cells integrate clipped chords at 512². B06-style helices and B04-style swept strips use native coverage, with three depth-ordered events ahead of an approximate mixed tail. The cell field stores one mean depth, which can misorder a crossing. V02 supplies the raster framework, deep lamp and diffusion. F01 supplies the CPU intrinsics. [attachment.wgsl](stdlib/continuum/attachment.wgsl) binds the paired material points and directors and computes projected chord lengths in mm.

## Reproduce

From the checkout root, run the following for static checks and CPU evidence. Add `rebuild` to rerun the fit, contact audit and pack. The parameter order is `clay expr light subject yaw`. Use `subject=0` for Elba or `1` for Hemsworth, `light=0` for tungsten or `1` for daylight, `expr=0..1` for rest through smile, `clay=1` for exposed geometry and `yaw=-55..55` in degrees.

```bash
D=out/campaign_12h_continuum_frontier/epoch_4/E06_dressed_likeness
bash "$D/verify.sh"
```

For the Metal orchestrator only, use the same checkout. Capture can share the GPU. Profiling requires an exclusive slot, currently disabled by the host’s shared policy. [metal.sh](metal.sh) expands the [eight frozen views](frozen_views.json) using the listed parameter order. It writes each invocation into a fresh directory under this lane. Capture places a separately labeled plate alongside the lossless frames.

```bash
D=out/campaign_12h_continuum_frontier/epoch_4/E06_dressed_likeness
bash "$D/metal.sh" capture
bash "$D/metal.sh" profile
```

The exact per-view commands below show the two timed poses. The wrapper repeats each profile three times and records input hashes. Use the frame timestamp distribution for p95, require `contended: false` per person and retain per-pass timestamps separately. The scorer takes the interval union of clear, deposit, integrate, prelight, interior, edges and ordered within each frame. Shared shading and composition remain in the frame budget. It rejects contention, misplaced clocks and incomplete timestamp blocks.

```bash
cd out/campaign_12h_continuum_frontier/epoch_4/E06_dressed_likeness
export PATH="$HOME/.local/bin:$PATH" WGPU_BACKEND=metal TMPDIR="$PWD/.cache"
mkdir -p metal "$TMPDIR"
out=$(mktemp -d "$PWD/metal/example.XXXXXX")
s=e06_dressed_likeness.loft
loft=(env HOME="$out" XDG_CACHE_HOME="$TMPDIR" ../../../../target/lab/loft)
lock=../../../../tools/gpu_lock.sh
for actor in 0 1; do
  yaw=28
  if [[ $actor == 1 ]]; then yaw=-22; fi
  common=("$s" --size 1024x1024 --variant det-only --precision f32)
  "$lock" --gpu-share --cpu-cores 1 -- "${loft[@]}" render "${common[@]}" --time 0 \
    --live clay=0 --live expr=1 --live light="$actor" --live subject="$actor" --live yaw="$yaw" \
    --out "$out/$actor.png"
  "$lock" --zero-contention --cpu-cores 1 --timing-json "$out/$actor.lock.json" -- \
    "${loft[@]}" profile "${common[@]}" --timestamps immediate --warmup 30 --frames 300 \
    --set clay=0 --set expr=1 --set light="$actor" --set subject="$actor" --set yaw="$yaw" \
    --json "$out/$actor.json"
done
```
