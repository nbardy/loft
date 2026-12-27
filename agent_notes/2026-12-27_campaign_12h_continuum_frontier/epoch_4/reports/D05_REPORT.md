# D05 · A smooth, closed head

[Proof plate](d05_smooth_volume_head_proof.webp) · [Sculpt](sculpt.webp) · [Rakes](rakes.webp) · [Motion](motion.webp) · [Metrics](metrics_d05.json) · [Scene](d05_smooth_volume_head.loft)

**CPU shader replay. The <8 ms Apple M4 Metal gate remains open.** No device render or profile ran. Archived D04 views come from M02 and differ in lighting and pose. Only the D05 A/B pair shares camera and light.

## Carrier choice

I chose the compact sum for **23.6% lower p95 normal turn** on the temple. The cubic tree took slightly fewer interval evaluations. Both use identical anchors and contacts. Work counts cover 74,698 frontal rays per field. Normal angles compare adjacent samples along x = 57 mm at 0.25 mm pitch from y = −13 to 39 mm.

| Neutral clay | Compact sum | Cubic tree |
|---|---:|---:|
| Normal turn p95 / maximum | 0.840° / 0.906° | 1.099° / 1.189° |
| Mean / p95 interval calls | 14.53 / 25 | 14.33 / 25 |
| Minimum sampled tissue gradient magnitude | 0.293 | 0.266 |

[Authoring](author.py) packs six broad supports, 24 smooth operations, 21 signed pads and six cutters into [8,192 B](head.bin). [Sockets](sockets.json) use mm. Construction and playback have zero GNM or mesh dependencies. Only the proof compositor opens archival images.

For q = s (‖A(p−c)‖² − 1), S sums (1−q/32)₊³. The increasing remap of 1−S to 32(1−S)/(1+2S) preserves the zero and sets unit slope in isolated q. [Ray bounds](stdlib/continuum/implicit.wgsl) use exact support endpoints, quadratic extrema and a curvature bound on the chord error. Near-first subdivision retains same-sign intervals. Secant refinement starts below 0.014 mm bracket width. At f32 resolution endpoint residuals below 0.00012 count as contact. Invalid rays show magenta. Clay uses analytic gradients with no filtering.

## Contact evidence

| [Sampled probes](open_and_sealed.json) | CPU result |
|---|---|
| Blink at 1,002 stations | 0.000 mm closed gap |
| Half blink at 122° key | 1.27 mm of the globe switched from lit to shadow at 0.01 mm pitch |
| Seven angles, ±85° | 0 exposed ocular hits on 534,072 closed-blink rays. 0 enamel hits on 267,036 sealed-mouth rays |
| Full smile at 0.2 mm pitch | 4,259 upper and 2,269 lower enamel hits, 740 gum and 1,967 tongue hits |
| Corners in three poses | 0 leaks on 13,035 rays |
| Cheek, full expression | 1.35 mm median anterior lift, 2.18 mm p95 |
| Air at expr 0.05, 0.5 and 1 | 7/7 at each load. Nasal witnesses have 0.60 mm radius over 22.51 mm |
| Six-neighbor flood at 2 mm | One component in each end pose |

Each tube uses a centreline, 32 rim rays and 65 sections. Regularity and connectivity are sampled. C² applies to regular tissue away from distinct contact walls.

M02’s tethered pad uses M05’s [load functions](stdlib/continuum/load.wgsl) on a 24 mm chord. M03’s common lid seam and wet seat and M04’s rolled banks and inclined cuts use new quadratic sections. The turn is an orbit. Independent skeletal neck motion and M07 parity remain open.

Each side has 88 upper lashes, 40 lower lashes and 384 brow fibres. The four tapered segments per fibre use subpixel coverage without separate fibre shadows. Clay and globe keys trace the tissue. Beauty estimates broad-source skin shadows with six cone samples. Ear relief and dental shapes remain stylized.

## Replay and Metal handoff

[WGSL](wgsl_check.json) and [offline Loft](loft_check.json) passed. Three deterministic passes, three storage bindings including controls, 0 B shared memory, 65,536 B pose and 16 MiB pixels. Naga-lowered MSL runs on one CPU core. Macros are native 1024 × 512 crops. Motion uses every fourth pixel. Run from the Loft root.

```bash
D=out/campaign_12h_continuum_frontier/epoch_4/D05_smooth_volume_head
bash "$D/cpu.sh" verify.py
```

On the M4 only, run `bash "$D/metal.sh"` for [all shots and six blocks](metal.sh). Channels 0–7 select beauty, clay, tree clay, eye, mouth, underside, moving sum and moving tree. Single capture and block commands follow.

```bash
export PATH="$HOME/.local/bin:$PATH" WGPU_BACKEND=metal
D=out/campaign_12h_continuum_frontier/epoch_4/D05_smooth_volume_head
S=$D/d05_smooth_volume_head.loft
O=$(mktemp -d "$D/metal.XXXXXX")
tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$S" \
  --variant det-only --precision f32 --size 1024x1024 --time 0 \
  --live azimuth=162 --live blink=0 --live channel=1 --live expr=0 \
  --live yaw=39 --live zoom=1 --out "$O/clay.webp"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$O/moving.host.json" -- \
  target/lab/loft profile "$S" --variant det-only --precision f32 --size 1024x1024 \
  --set channel=6 --set zoom=1 --timestamps immediate --warmup 30 --frames 300 \
  --json "$O/moving.json"
```

Reject contention, missing timestamps, a pinned clock or any invalid image. Verify the M4 adapter and an advancing 60 Hz clock. Use full GPU frame spans from first pass start to final pass end. For each arm take sorted frame 285 of 300 after warm-up, then the median of three clean blocks. Retain the p50s, shader and input hashes, overrides and host traces. Device replay, timing and visual sign-off remain open.
