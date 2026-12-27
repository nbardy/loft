# M03 · Eyelid contact on D04

[Proof plate](m03_lid_contact_proof.webp) · [Scene](m03_lid_contact.loft) · [Shader](m03_lid_contact.wgsl) · [Measurements](metrics_m03.json)

**CPU evidence only.** The 1024² Apple M4 Metal p95 target of 10 ms, camera-history replay and blind preference remain open. No GPU jobs ran. All plate images are f32 CPU evaluations of the live module lowered by Naga, with lossless owner and depth measurements before WebP q95 composition.

## What changed

The local atlas matches the GNM-derived D04 bank byte for byte. Its two 14.92 mm globes remain at (±30.9, 302.4, 99.7) mm. All power-restricted solids stay intact. Both arms omit the static margin, liquid and lash sweeps and painted crease. The moving control rebuilds rounded sections from D04’s radius law on the shared aperture path. This changes the static sweep geometry in the control as well. No template or weights are read by the builder or scene.

M03 packs 32 meridians per side, denser medially. One pose pass computes bounds, a 1.2 mm central shelf with tapered ends, a 4 mm sliding fold with a separate underside, the lower bank and short trough, and a recessed mound and crescent trimmed by the aperture. The local cutter precedes the new solids. A spherical subtraction **after** interpolation seats the dry inner wall at 14.94 mm. The wet return bridges to 14.92 mm with a circular concave profile on the detailed arm and a rounded thin profile on the control. Both share the reflection law. The lamp queries the same closed sections and D04 hierarchy as the camera.

| CPU measurement | Result |
|---|---|
| 80 stations × 17 steps × 2 eyes × 2 rims per arm | 5,440 hits per arm, zero missing or penetrating, 0.019994–0.020004 mm clearance |
| Closed curve and 12 full owner films | 0 mm maximum gap, zero exposed globe pixels |
| Half blink, central meridian, 270° → 90° at 20° | 1.510 mm continuously lit-to-upper-blocked on each eye, sampled every 0.005 mm |
| Plate pair at 32° | 2.150 mm central switch and 1.080 mm at 7.25 mm lateral. The additional angle keeps both shadow edges in view. |
| High-key owner film at 32° | Upper rim blocked 30,825 globe pixels and the separate hood blocked 574 |
| Wet contact at 8× | 3,247 liquid pixels, with direct neighbors on the globe, lower shelf and plica. Medial end at local x = −10.09 mm |
| 32 front probes × 2 eyes × 3 poses | 192 matching front owners, worst double-precision depth difference 0.000003 mm |
| Seven prior D04 air witnesses | Each original chain lies outside both swept supports by at least 18.75 mm including its radius allowance |
| [WGSL](wgsl_check.json) and [offline](loft_check.json) | All four passes deterministic, five storage bindings including live parameters at peak, 0 B workgroup memory, zero species matches |

Channel 1 is dry geometric Lambert clay with 0.12 fill. Channel 2 stores the first two signed occupied intervals in descending order in `Layers`. Blue denotes one span, green through gold indicates increasing intervening air, and magenta signals failure. Channels 3 and 4 give world shading and geometric normals. Channel 5 is binary visibility with nearest blocker in `Lit.w`. IDs 21–26 denote upper rim, lower rim, hood, mound, crescent and liquid. Zero is clear and host IDs start at 100. The full 80 × 17 mid-aperture audit excludes non-globe receivers from its shadow counts. At 20° the lateral sample is blocked from both directions.

The independent probes check front events only. Full ordered-event equivalence through every deeper layer, the normals-only rival and blind review remain unscored. Hard rakes expose some faceting in the 32 sections and the original D04 carrier. The moving beauty strip also shows abrupt shadow boundaries on the cheek.

## Reproduce

Run `bash out/campaign_12h_continuum_frontier/epoch_3/M03_lid_contact/cpu.sh verify.py` from the repo root. This packs the inputs, runs both static checks, lowers WGSL with Naga, compiles the CPU intrinsic shim and rebuilds the measurements and plate. The shared bank uses 101,584 B, instance records 12,288 B and transient tables 33,718,272 B. The Loft, WGSL and builder sources total 45,437 B. Input preparation used 32.55 ms of CPU time on the recorded run.

## Metal handoff for the orchestrator

Run in Bash from the repo root on an exclusive-capable M4. The commands preserve separate files for each trial.

```bash
set -eu
export WGPU_BACKEND=metal
D=out/campaign_12h_continuum_frontier/epoch_3/M03_lid_contact
S="$D/m03_lid_contact.loft"
O=$(mktemp -d "$D/metal.XXXXXX")
shasum -a 256 "$S" "$D"/*.wgsl "$D"/*.bin > "$O/inputs.sha256"
capture_m03() {
  local name=$1
  shift
  tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$S" \
    --variant det-only --size 1024x1024 --precision f32 --time 0 --live motion=0 \
    "$@" --out "$O/$name.png"
}
for arm in 0 1; do
  clay=(--live channel=1 --live wet=0 --live meso_on="$arm")
  capture_m03 "bust_$arm" "${clay[@]}" --live azimuth=152 --live key_elevation=25
  for az in 0 180; do
    for blink in 0 0.5 1; do
      case "$blink" in 0) gaze=-15 ;; 0.5) gaze=15 ;; 1) gaze=0 ;; esac
      capture_m03 "rake_${arm}_${az}_$blink" "${clay[@]}" --live azimuth="$az" \
        --live yaw=68 --live elevation=-12 --live focus=4 --live zoom=6 \
        --live blink="$blink" --live gaze="$gaze"
    done
  done
done
detail=(--live focus=4 --live zoom=8 --live yaw=0 --live elevation=0 --live meso_on=1)
for az in 270 90; do
  for el in 20 32; do
    for ch in 1 4 5; do
      capture_m03 "lamp_${az}_${el}_$ch" "${detail[@]}" --live blink=0.5 --live gaze=15 \
        --live wet=0 --live channel="$ch" --live azimuth="$az" --live key_elevation="$el"
    done
  done
done
for wet in 0 1; do
  capture_m03 "beauty_$wet" "${detail[@]}" --live channel=0 --live wet="$wet" \
    --live gaze=5 --live azimuth=113 --live key_elevation=54
done
capture_m03 layers "${detail[@]}" --live channel=2 --live cutaway=0.484 --live wet=0
for block in 1 2 3; do
  for arm in 0 1; do
    tools/gpu_lock.sh --zero-contention --cpu-cores 1 -- target/lab/loft profile "$S" \
      --variant det-only --precision f32 --size 1024x1024 --set motion=1 --set wet=1 \
      --set focus=0 --set zoom=1 --set channel=0 --set meso_on="$arm" \
      --timestamps immediate --warmup 30 --frames 300 --json "$O/arm_${arm}_$block.json"
  done
done
```

Verify adapter, hashes, advancing 60 Hz clock, full query coverage and absence of contention. Reject overlapping or incomplete trials. Per frame take latest end minus earliest start across all passes. Use sorted sample 285 of 300 per block and median of three block p95s per arm. Promotion requires the detailed moving beauty to clear 10 ms and independent review.
