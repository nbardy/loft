# C05 · One face over 53 years

[Proof plate](c05_three_ages_proof.webp) · [Scene](c05_three_ages.loft) · [Metrics](metrics_c05.json) · [Predictions](DESIGN.md)

**CPU shader replay at 1024². Metal p95 and independent recognition remain open.** No GPU commands ran in this lane. The brief specifies one adult. This is an original sculpt on the native B2 chart, with no photographic likeness fit. Independent 4/5 age ordering and identity matching would be needed for campaign promotion.

## How to read the plate

At time zero, `age=25..78` interpolates three material states, `clay=1` removes every fibre, coat, colour, pore, gloss, screen-space contact term and grade, `expr=0..1` controls smile amplitude and `yaw` orbits by degrees. The four defaults are 50, 0, 0 and 8. The camera and key both see the same displaced triangles. Clay uses constant grey albedo with Lambertian key, fill and ambient illumination. Each macro is a 1:1 crop of the same lossless input used for the plate.

The five-second cycle blinks at 1.20 s, releases the smile from 1.65 s, settles the jaw at 2.35 s and raises it again from 3.42 s. Scrubbing replays an authored release curve. It does not retain a history of manual slider changes. The neutral curvature is an authored rest shape. The smile adds M05 shortening measured on the moving material chords. No wrinkle colour or wrinkle normal layer is present.

## What the CPU replay measured

All values are in millimetres. Regional movements are means relative to age 25 in neutral. The last row measures distance from each age’s own neutral cheek after the mouth corners have settled.

| Measure | 25 | 50 | 78 |
| --- | ---: | ---: | ---: |
| Lid opening averaged over both eyes at x = ±32 | 9.37 | 8.42 | 7.28 |
| Malar projection lost | 0 | 1.87 | 3.33 |
| Jowl descent | 0 | 2.64 | 7.78 |
| Submental descent | 0 | 2.52 | 7.41 |
| Platysma projection gained | 0 | 1.15 | 3.38 |
| [Cheek displacement at 2.35 s](proof/release.webp) | 0.03 | 0.35 | 1.93 |

Isolating deep deflation moved the cheek back 3.99 mm with no measurable jaw descent. Slack alone lowered the jowl 7.60 mm. At 50 the nasolabial fold forms a raised edge with only 0.03 mm of reversal. At 78 the surface doubles back by up to 1.02 mm, exceeding 0.20 mm in 13 of 20 horizontal sections. Every vertex returned to rest by 3.20 s.

The sampled vault, globes, bridge, ears and mouth corners had zero neutral drift. The worst lid gap at full closure was 0.000 mm across both eyes, three ages and three expression settings. The full-smile blinks at [25](proof/a25_blink.webp), [50](proof/a50_blink.webp) and [78](proof/a78_blink.webp) exposed zero globe pixels before fibre coverage. The open dressed views retained at least 371 visible tear-film pixels each.

All 19,675 guides share the same root chart, including 296 lashes. At 50, 57% of temple guides and 42% of beard guides crossed their silvering threshold. Holding pigment at 25 left depth hashes unchanged at [50](proof/a50_dark.webp) and [78](proof/a78_dark.webp). The swept forelock still groups into a pronounced tuft, and the incisors look evenly spaced.

Both static checks passed. All 13 passes declare `det: true`, with at most five storage buffers per stage, 0 B workgroup memory and a dedicated `rgba16f` Fiber target. The WGSL scan found zero species tokens. The repeated age-50 smile matched in RGB and depth. No tested view overflowed the fibre buffer.

## Reproduce on CPU

From the checkout root, `bash out/campaign_12h_continuum_frontier/epoch_4/C05_three_ages/verify.sh` runs both static checks, geometry measurements and replay. Append `rebuild` to recreate the tables and scene. [tissue.py](tissue.py) and [build.py](build.py) use the [B2/E01 topology](../../epoch_1/E01_identifiable_inverse_sculpting/e01_transport.py) and [GNM-derived anatomy](../../../character-weights/GNM-LICENSE.txt). E06 supplies optics, clothing, grooming, attachment and the raster harness. M05 supplies load functions and the two cervical paths. C05 adds adaptive sampling, deep and superficial age paths, the returning bank, animated recovery, root transport and pigment history. The one-core replay lowers shader arithmetic to f32, stores half-float colour attachments and uses independent triangle edge rules. Metal coverage may differ.

## Metal orchestrator only

Run from the checkout root. The scripts retain device evidence under fresh `metal/` directories, preserving the CPU plate. The shared host policy currently disables exclusive timing. Run the second command only when the orchestrator has an exclusive slot.

```bash
C=out/campaign_12h_continuum_frontier/epoch_4/C05_three_ages
bash "$C/metal.sh" capture
bash "$C/metal.sh" profile
```

[metal.sh](metal.sh) records input hashes, repeats the nine PNGs and compares SHA-256 before assembly. It profiles both dressed expressions at every age. [score_metal.py](score_metal.py) checks M4, f32, all pass timestamps, advancing clock and contention. It uses the earliest start to latest end per frame, rank 285 of 300 after 30 warmups, then the median of three clean p95 values. The worst of the six medians must be ≤12 ms. The following expands one dressed view for inspection.

```bash
cd out/campaign_12h_continuum_frontier/epoch_4/C05_three_ages
export PATH="$HOME/.local/bin:$PATH" WGPU_BACKEND=metal TMPDIR="$PWD/.cache"
mkdir -p metal "$TMPDIR"
out=$(mktemp -d "$PWD/metal/example.XXXXXX")
lock=../../../../tools/gpu_lock.sh
loft=(env HOME="$out" XDG_CACHE_HOME="$TMPDIR" ../../../../target/lab/loft)
scene=(c05_three_ages.loft --size 1024x1024 --precision f32 --variant det-only)
"$lock" --gpu-share --cpu-cores 1 -- "${loft[@]}" render "${scene[@]}" --time 0 \
  --live age=78 --live clay=0 --live expr=1 --live yaw=8 --out "$out/a78_smile.png"
"$lock" --zero-contention --cpu-cores 1 --timing-json "$out/a78_smile_1.lock.json" -- \
  "${loft[@]}" profile "${scene[@]}" --timestamps immediate --warmup 30 --frames 300 \
  --set age=78 --set clay=0 --set expr=1 --set yaw=8 --json "$out/a78_smile_1.json"
```
