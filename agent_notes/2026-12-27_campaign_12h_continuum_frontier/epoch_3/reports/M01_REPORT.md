# M01 · The shape between expressions

[Native proof plate](m01_mesoscale_proof.webp) · [Measurements](metrics_m01.json) · [Scene](m01_mesoscale_human.loft) · [Shader](m01_mesoscale_shape.wgsl)

**CPU proof. Apple M4 Metal p95 remains open.** The 10 ms target is for a 1024² warm portrait. No GPU command was executed here.

## Where to look

Read each pair left to right at the same expression and yaw. Follow the lower lid to the first trough, the broad return on the upper cheek, then the break beside the nostril and the lip edge. At full expression, the lateral lid folds shorten while the mobile cheek crowds the upper end of the nasolabial fold. The four reference photographs informed those shapes. No photographic samples enter the scene.

## What changed in clay

The **nasolabial pad** shows the clearest pose response. Turning on the field shifted matched facet depths there by 0.41 mm RMS at rest and 0.83 mm smiling. The newly blocked area increased from **0.88 to 13.39 mm²**. Around the smiling eyes the mean normal change was 11.5°.

| Camera-plane power, 0.5–18 mm | Neutral off → on | Smile off → on |
|---|---:|---:|
| Depth, mm² | 4.312 → 4.580 | 5.136 → 5.444 |
| Unit normal | 0.0477 → 0.0635 | 0.0496 → 0.0711 |
| Projected normal gradient, mm⁻² | 0.1126 → 0.1281 | 0.1267 → 0.1522 |
| Key visibility | 0.0304 → 0.0362 | 0.0298 → 0.0402 |
| Outer silhouette, mm² | 0.4436 → 0.4583 | 0.4436 → 0.4583 |

The spectra use detrended 36 mm Hann windows on matched uncompressed buffers. The silhouette changes little at this angle. The main effect is inside the face. An independent test casts a continuous ray toward the key from each matched, front-facing triangle centroid. During the smile, 105.47 mm² of previously clear surface gained a blocker 0.5–18 mm away and 77.61 mm² became clear. Those are rest-area estimates. Blocker distance and image wavelength are separate measurements. The shallow forehead folds changed the normals without casting a separate local shadow at this light angle.

## What moves

* V01 Fair supplies the neutral coordinates. C03 supplies the undressed connectivity. The rest cage has a softened jaw and orbital floor, a closed mouth with a backing and a shared half mesh. Adaptive edge splits concentrate the 128,000 live vertices at the eyelids, alae and lips. The shader mirrors a packed fan and reconstructs 254,272 triangles. The two input tables cost 2,044,532 bytes combined.
* The new field seats a narrow depression next to a wider, mobile pad. The short compressed strips use an enveloped first bending mode. Expression changes cheek travel, lid aperture, pad thickness, groove width and local shortening. This is an authored approximation of buckling. It does not solve tissue mechanics.
* Both views intersect the same displaced triangles. The directional depth pass samples a 312 mm light plane with 1,536² parallel rays. Twelve comparisons correct for the receiver slope. Each vertex normal and curvature estimate comes from the displaced incident facets. Clay uses one constant diffuse reflectance, a rim and paired horizon occlusion. The skin path adds filtered rest-space detail, curvature-sensitive pore slopes, wet highlights, depth-gated diffuse spread, thin-tissue tint and grazing sheen. Specular reflections bypass the spread.
* The two recipe tables hold positions and topology only. The 7.8 MiB Loft table allocation includes transient geometry and the index cache. The [offline check](check.json) reports six deterministic passes, at most four storage buffers per stage and zero workgroup memory. [WGSL validation](wgsl.json) passed with holes forbidden.

The [detail scene](m01_detail.loft) uses the same shader and tables with a 128 mm film gate. Its crop is 820 × 884 native pixels starting at (29, 106). The neutral panels start at (102, 93) and the turned smile at (66, 93). Live yaw is in degrees. The neutral comparisons use 12° throughout. The turned smile at −9° illustrates motion. The quantitative expression comparison holds yaw at 12°.

## Limits

The 0.5–18 mm interval is the analysis band. At 4 px/mm its shortest period has two samples. Median edge lengths are 0.37 mm in the orbital region and 0.38 mm on the lips, so the live mesh cannot resolve every 0.5 mm wave. Subpixel pore and fibre structure enters the shading. The closed-mouth rig uses a mirrored carrier with asymmetric motion. No new dental, contact or collision solve was added. The images support a visual judgment of the result. No blind realism score was collected.

## Reproduce

From the repository root, `bash out/campaign_12h_continuum_frontier/epoch_3/M01_human_mesoscale_continuum_shape/verify.sh` rebuilds the tables and checks, then runs the one-core CPU replay. It uses the existing campaign data, the F01 WGSL subset translator, Clang and macOS fonts. The CPU raster computes barycentrics in double precision and emulates the two half-float color targets. Metal sample snapping and transcendental rounding may differ.

## Orchestrator only · Metal

Run from the repository root with the host slots available. Keep the lossless captures for comparing the device with the replay.

```bash
set -eu
export WGPU_BACKEND=metal PATH="$HOME/.local/bin:$PATH"
D=out/campaign_12h_continuum_frontier/epoch_3/M01_human_mesoscale_continuum_shape
S="$D/m01_mesoscale_human.loft"
mkdir -p "$D/metal"
while read -r name clay expr meso yaw; do
  tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$S" \
    --variant det-only --precision f32 --size 1024x1024 --time 0 \
    --live clay="$clay" --live expr="$expr" --live meso_on="$meso" --live yaw="$yaw" \
    --out "$D/metal/$name.png"
done <<'VIEWS'
clay_off  1 0 0 12
clay_on   1 0 1 12
skin_off  0 0 0 12
skin_on   0 0 1 12
fold_off  1 1 0 12
fold_on   1 1 1 12
smile     0 1 1 -9
VIEWS
tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$D/m01_detail.loft" \
  --variant det-only --precision f32 --size 1024x1024 --time 0 --out "$D/metal/detail.png"

for block in 1 2 3; do
  tools/gpu_lock.sh --zero-contention --cpu-cores 1 \
    --timing-json "$D/metal/gate_$block.json" -- target/lab/loft profile "$S" \
    --variant det-only --precision f32 --size 1024x1024 --timestamps immediate \
    --warmup 30 --frames 300 --json "$D/metal/profile_$block.json"
done
```

Profile the scene defaults at yaw 12°, expression 0.72, clay 0 and meso_on 1. Require Apple M4 (Metal), identical shader hashes, valid frame timestamps and three uncontended blocks. Take the median of the three 285th sorted GPU frame times. A shared run cannot establish this result.
