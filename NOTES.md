# Composite granite, obsidian and orbital lava

## 2026-12-04 17:52 KST · First exposure

The eyes should be the single warm focal point. A broad, smoky black glass sheet should cross each of several grey quarry masses. A softbox caught on the sheet should break at the chipped edge. Quiet mid-grey floor and backdrop should occupy at least two fifths of the portrait. The three value groups are the dark glass core, charcoal granite and floor, and sparse pale card reflections and eye fires. Keep quartz grains at the gold donor's metric pitch even on the specimen pair.

Use the existing B+H positive recession for primary, shadow and continuation rays. The glass intrusion will occupy an asymmetric interval of the fracture's signed across-coordinate, intersect the exposed bed, and spill in small lobes onto the adjacent bank. A thin surviving granite inclusion should cross the glass along strike. Retain the Weathered Quarry donor bank and its flake normals. A separate analytic polished face avoids sampling granite moments as glass. Pure alternating rock IDs would hide both materials' contact on the specimen block. An independent noise mask would lose the connection with the actual carved lip.

Recover the gold orbital network on the carved head. Its feed distance will be 0.475 times rumble in metres. Hold the inherited convection phase and camera fixed for all five signal poses. Use the second input for gain and normalized Planck chromaticity separately, so the displayed red can deepen as the linear radiant power grows. At fixed rumble predict identical aperture support under a peak-only change. At fixed peak predict more lit seam pixels at 0.85 rumble than at 0.55. Expect orange at rest, maximum red output at peak, a shorter ember trace after the roar, positive outline loss on both specimen and zero invalid linear HDR pixels. Score the actual GPU buffers before film and record the crop rectangle.

Observation pending first exposure.

## 2026-12-04 17:57 KST · Matched photometric control

The inherited reference has a deep silver-edged chip across the left shoulder and both specimens, but the carved portrait has compact yellow eyes with no glowing orbital branches. The studio and hero now share the same intrusion evaluator and granite deposit. In addition to the five staged poses, freeze head lift and jaw aperture to isolate each signal. Use an unweighted primary emitter-coverage AOV for reach, and encode primary linear radiance divided by 128 in a separate AOV for gain and chromaticity. An intensity threshold alone would inflate the measured area at high gain. The nominal red-channel gain under this fixed-pose peak-only change is 6×. Expect the coverage images to agree bit-for-bit.

## 2026-12-04 18:05 KST · Charcoal host and chilled glass margin

First Film Studio exposure, 640 × 400. The sphere and bevel clearly interrupt the silhouette; softbox reflections sit inside both cuts. Interlocking grains are legible, but the host reads pale beige and the glass above the block's fissure ends in a hard, flat patch. Keep the first PNG in preview/specimens.png. Lowering exposure would also dim the reflection and grey ground. Instead lower the quarry matrix reflectance to about half its first value, keep a cooler quartz population, and curl the last few millimetres of the glass margin into the incident light. The white card in the bed should survive and the host should move toward charcoal. The geometry itself stays on the B+H field.

## 2026-12-04 18:38 KST · Film Studio result

The cooled quarry matrix separates the broad black glass from the darker chipped face of the block. The thin surviving mineral layer cuts through the smooth reflection, and the overhanging glass tongues visibly connect to the open bed. One upper glass bank remains very smooth and its transition catches a hard studio-card edge. The positive depth field reaches 20.37 mm at specimen scale. The undamaged solid minus the carved outline integrates to 969.45 sphere and 1641.61 block pixel-equivalents at 1120 × 700. The pre-film HDR audit found 0 invalid pixels out of 784,000.

## 2026-12-04 18:46 KST · Hero and five-pose result

Opened both final quality-95 WebPs at delivery size and as quarter-size grayscale thumbnails. At portrait distance the broad matte planes carry the silhouette. The polished shoulder bed and brow fracture return sharp studio-card highlights. The crystal speckle is strongest on the specimens; on the full golem the fine mineral contacts filter down to a much quieter surface. The native face inset uses pixel rectangle (307, 185, 727, 605) of the 1050-square portrait, with exclusive right and bottom edges. Skull and sockets tip up together. Thin orange slips emerge across the brow and cheek, extend to branches at onset, turn crimson at the peak, and recede to the eyelids on the settle. In grayscale the saturated red peak looks darker than the yellow-orange core, despite its greater emitted linear luminance.

| Pose | Rumble | Roar peak | Primary seam pixels on the full frame |
|---|---:|---:|---:|
| Rest | 0.00 | 0.00 | 0 |
| Look-up | 0.55 | 0.05 | 598 |
| Roar onset | 0.85 | 0.45 | 1095 |
| Roar peak | 0.95 | 1.00 | 1196 |
| Ember settle | 0.35 | 0.15 | 403 |

The table counts red transport-AOV codes above 2 in the lossless sRGB PNG. The independent control uses a 700-square frame, head lift 0.6 and mouth aperture 0.2. Raising rumble from 0.55 to 0.85 at zero peak increased geometric seam support from 443 to 703 pixels. Holding rumble at 0.85 and raising peak from zero to one left the coverage image identical. The primary emitters gained 6.008× in red and 2.620× in linear luminance. Summed green/red fell from 0.3841 to 0.00216 over the same emitter pixels. These measurements use inverse-sRGB decoding of the linear-emission/128 probe. The capture uses the five prescribed normalized pairs directly.

Five 1050² hero frames at 24 paths/pixel plus the 1120 × 700 Film Studio frame passed the pre-display HDR audit, **0 / 6,296,500 non-finite pixels**. Each camera starts with four AA strata. Both rigs allow three path vertices. On Apple M4 Metal, the five hero beauty acquisitions had a nearest-rank p95 of 4772.31 GPU ms under shared load. The raw timings describe these acquisitions only.

The warmed CLI checked all five changed Loft sources plus the legacy granite, bark and carved portrait consumers. The individual Earley and llguidance checks accepted all five changed sources. The standalone grammar command also checks the unchanged author card, where it reports 1400 tokens against a strict limit below 1400. The diff against 335af142 is empty in crates/. Source, the first rejected studio exposure, the selected lossless exposures, audit masks and per-request settings are each identifiable in the archive or git history.

### Reproduction

With ARCH set to the study archive, run from the worktree root. The server captures explicitly reset audit_hdr on every beauty and AOV. The two GPU batches can run independently. The sheet composer checks measured gates before publishing.

```sh
agent-build --gpu-burst --gpu-util 50 --max-wait 40 --max-minutes 5 "Film Studio exposure and geometry" uv run --script scenes/monolith_golem/capture_composite.py "$ARCH" studio
agent-build --gpu-burst --gpu-util 50 --max-wait 40 --max-minutes 5 "Hero exposures and fixed-pose controls" uv run --script scenes/monolith_golem/capture_composite.py "$ARCH" step0 step1 step2 step3 step4 controls
uv run --script scenes/monolith_golem/compose_composite.py "$ARCH"
```
