# B07 · Two curls catch the hem

[CPU proof](b07_hood_release_proof.webp) · [Native views](proof/) · [Measurements](metrics_b07.json) · [Predictions](PLAN.md) · [Main](b07_hood_release.loft) · [Short coils](b07_coils.loft)

**Apple M4 Metal ≤10 ms remains open.** No GPU render, profile, blind preference or hardware repeat was run here. The CPU proof replays the shader at 1024² through F01 scalar lowering and E06 orthographic rasterization. Arithmetic uses f32 and color targets round to f16. Device edge snapping can differ.

## CPU result

**Zero hood piercings in both grooms.** At `hood=.35` the two contact gaps were 0.106 and 0.101 mm. Across 201 poses per groom and wind −1 / 0 / +1, minimum clearance was 0.095 mm. The two roots stayed fixed within 0.260 mm of their registered scalp triangles. The upper bound on their length excursion was 0.151%. The [first pass](evidence/first/metrics_b07.json) missed by 0.77 mm at 0.54. Holding the outgoing arc forward until the lower fold cleared fixed it.

[Sweep bounds](sweep.hpp) separated the hood from 6,944,160 bulk triangle intervals and 102,400 curl capsule intervals, with 0.004 mm padding and zero unresolved cases. The bounds include the full wind rotation and compression range of these assets. They cover hair against the moving hood only. Locks can cross one another.

| Catch at −18° | Tagged rays in px | Separation in mm | Transmission off → on | Changed RGB8 pixels outside / total |
|---|---|---|---|---|
| [Plait](proof/catch.webp) | (120,395) · (129,476) | 8.51 · 8.48 | 40.0% → 16.1% | 0 / 59 |
| [Coils](proof/short_catch.webp) | (131,390) · (139,469) | 8.71 · 8.44 | 40.0% → 16.0% | 0 / 62 |

The predicted product was 16%. An independent f64 projection found two disjoint runs on every tagged ray. Key and eye depths matched across controls. Both repeats were identical before encoding. The effect is small at full size. The locks still look stylized and the released tips hang beside the cheek. Inspect the [catch](proof/tick_114.webp), [swing](proof/tick_151.webp) and [release](proof/tick_169.webp) on the advancing clock.

All three WGSL files passed `wgsl-check --forbid-holes`. All four schedules passed `loft check --offline --json` with 10/10 deterministic passes each, six storage buffers plus live parameters, 0 B workgroup memory, zero species matches and a separate RGBA16F Fiber target. Local runtime source totals 43,427 B plus the shared 898 B frame ABI. Generated inputs use 56,259,032 / 57,080,696 B and declared transient resources use 96,811,700 / 97,334,708 B for plait / coils. Device residency is unknown.

## Coupling

The original portrait reshapes V04's GNM-derived indexed carrier, retains the ocular registration and inherits its seated undercoat, swept locks and temple plait. The alternate groom exchanges the plait for 660 short coils. The two new temple locks replace the hanging group in both projections. The body, wet hood and binding share camera and key geometry. The folded section adapts M09's returned allowance to five links per nominal 6 mm pitch and uses its film response. This is a local wet finish without transported water.

The pull follows 41 cloth poses and 201 paired cord poses. Two points slide along the gathered ridge. A contact allowance and a length solve set the incoming arcs. Damped rotation releases the tips before the heavier edge settles. The live clock drives the interpolant, a travelling compression front and wind around the held stations. This is a seekable authored path with prescribed hem drag. It does not solve arbitrary cloth loads or impacts. The adjacent `_air.loft` controls add 3.5 mm of separation at the catch.

The dense groom uses depth and an ordered fringe. Only the 256 reserved links populate the 16 px tile masks. Joined neighbors collapse at covered knots. A second contribution requires a distinct passage of the same guide, separation over 4 mm, no opaque or bulk coverage and a lit window behind the pixel. The comparison changes only this contribution. Each guide retains at most two crossings.

## Reproduce

From the checkout root, run `bash out/campaign_12h_continuum_frontier/epoch_5/B07_hood_release/verify.sh` for offline checks and CPU evidence. Append `rebuild` to regenerate tables first. All inputs for playback are local except the shared frame uniform. The actor geometry inherits the [GNM license](../../../character-weights/GNM-LICENSE.txt).

## Metal orchestrator only

```bash
cd out/campaign_12h_continuum_frontier/epoch_5/B07_hood_release
bash metal.sh capture
bash metal.sh profile
```

[metal.sh](metal.sh) records argv, hashes, PNG repeats and raw profiles under fresh `metal/` directories. Inspect the captures before timing. The exclusive block needs a host window that permits it. These are the corresponding single-shot commands from the lane directory.

```bash
export PATH="$HOME/.local/bin:$PATH" WGPU_BACKEND=metal
mkdir -p metal
o=$(mktemp -d "$PWD/metal/example.XXXXXXXX")
lock=../../../../tools/gpu_lock.sh
loft=(env HOME="$o" TMPDIR="$o" XDG_CACHE_HOME="$o" ../../../../target/lab/loft)
scene=(b07_hood_release.loft --size 1024x1024 --precision f32 --variant det-only)
"$lock" --gpu-share --cpu-cores 1 -- "${loft[@]}" render "${scene[@]}" --time 0 \
  --live hood=.35 --live reentry_on=1 --live wind=.35 --live yaw=-18 --out "$o/catch.png"
"$lock" --zero-contention --cpu-cores 1 --timing-json "$o/gate.json" -- \
  "${loft[@]}" profile "${scene[@]}" --timestamps immediate --warmup 30 --frames 300 \
  --set hood=-1 --set reentry_on=1 --set wind=.35 --set yaw=-18 --json "$o/profile.json"
```

`hood=-1` drives the full pull between 0.20 and 4.48 seconds. The script times both styles, both re-entry settings and −18° / ±78° views. Each clean block measures the earliest start to latest end and takes rank 285 of 300 advancing frames. Compare the worst of the twelve three-block medians to 10 ms. Incomplete or contended evidence keeps the gate open.
