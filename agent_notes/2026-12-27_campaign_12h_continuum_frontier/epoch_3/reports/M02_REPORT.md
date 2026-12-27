# M02 · Tethered cheek and nasolabial return

[CPU proof plate](m02_cheek_return_proof.webp) · [Eight motion samples](motion.webp) · [Metrics](metrics_m02.json) · [Ordered probes](sections.json) · [Scene](m02_cheek_return.loft)

**Geometry passes the sampled CPU checks. Apple M4 Metal p95 and blind preference remain open.** No GPU run was made. The cushion changes the cheek plane and casts a short shadow beside the ala. The graph produces much of that effect too. The most direct evidence for the return is row 06, where only C shows a second span over the bank. D04's ball joins remain conspicuous in flat clay.

## Evidence

Minimum values below are across each qualifying run and both sides. Each side has 32 [frozen stations](probes.json). The threshold is six consecutive upper-third stations at full smile with ≥0.4 mm reversal and ≥0.2 mm free air.

| Smile | Consecutive | Return, mm | Gap, mm | Peak reversal, mm |
|---|---:|---:|---:|---:|
| 0 | 7 | 0.449 | 0.379 | 0.468 |
| 0.5 | 8 | 0.411 | 0.340 | 0.620 |
| 1 | 8 | 0.536 | 0.427 | 0.773 |

- Zero final-third reversals. Zero reversals or guide gaps in A and B. All 1,688 endpoint events on 576 bidirectional probe pairs agreed with the unpruned binary64 reference, including owner. Maximum depth error was 0.000023 mm. All seven D04 neutral air paths stayed open.
- In the two front rakes, channel 5 identified the full pad as blocker on 2,457 and 2,410 rays respectively at stride 2. The lowest such ray was 15.33 mm above the raised corner. The 62°/180° diagnostic at stride 8 saw no pad blockers. The fully shaded side also shows a small isolated lit facet in B and C.
- Maximum closed pad drift was 0.00048% across nine loads. Independently summing occupied lengths outside the posed host on a 0.32 mm grid gave 0.186% drift. Sampled graph and return areas differed by ≤0.000190 mm². No contour crossings at 112 slice planes per side per load. These are sampled checks.
- All 21 proof tiles use the Naga-lowered 1024² shader before layout. The full pose and light sweep samples every fourth pixel of the same rays. At 62° and full smile, 96 of 65,536 rays changed depth by >0.02 mm between B and C. Only 79 changed display intensity by >0.01 at 180°, and zero at 0°. The normal-transplant control kept all A depths. **No visual win over B is established.** Under H05 a blind tie favors the graph.
- [WGSL check](wgsl_check.json) and [offline check](loft_check.json) passed. Four deterministic passes, at most four storage buffers including live parameters, 0 B workgroup memory. The CPU history replay matched. Device determinism remains open.

## Construction and replay

The runtime reads the unchanged 101,584 B D04 atlas and the 253,152 B [recipe](m02_cheek_return.bin). No mesh, GNM or camera-dependent input is loaded. The posed table uses 189,632 B, included in 33,744,064 B total transient tables. Offline CPU preparation took 122 ms in the recorded run. The 12 live scalars occupy slots 3–14.

[Builder](m02_builder.py) solves a clamped, tethered 24×16 biharmonic plate per side and load. All arms move the corner 2 mm laterally and 4 mm upward at full load. Swept boxes cover the moving ends. The 713 power-cell balls stay fixed. Eight transverse frames carry a 2.5 mm medial bank, a broad mobile bank and a rounded crest. Each interval has four subdivisions. Symmetric wall heights and an antisymmetric lateral shear give B and C equal section area. The outer lift pays the volume difference in proportion to locally available thickness. The buried back closes each section.

The [shader](m02_cheek_return.wgsl) selects one pad per side, replacing the macro pad in B and C. It unions the selected solid with D04. The returning wall sits above the old bed, so the host needs no new cutter. The same quadratic intersection and upper-boundary query serve eye and key. Channel 1 uses geometric normals and hard visibility with 0.12 fill. Channel 2 writes descending signed mm to Layers. Channels 3 and 4 show shading and geometric normals. Channel 5 stores the blocker ID in Lit.w. The row 06 inset plots the packed positive-side section at y = 262 mm with equal axis scales.

Rebuild and verify from the repository root with the lane's single-core wrapper. The replay lowers WGSL to MSL with Naga, adapts the ABI and intrinsics for Clang, and scores floats before WebP encoding.

```sh
M=out/campaign_12h_continuum_frontier/epoch_3/M02_cheek_return
bash "$M/cpu.sh" verify.py
```

## Orchestrator only · Apple M4 Metal

Run the following from the repository root. Capture names include the arm, pose, angle and lamp. The final loop profiles the five-second moving beauty with its own clock.

```bash
set -eu
export WGPU_BACKEND=metal
M=out/campaign_12h_continuum_frontier/epoch_3/M02_cheek_return
S="$M/m02_cheek_return.loft"
O=$(mktemp -d "$M/metal.XXXXXX")
shasum -a 256 "$S" "$M"/*.wgsl "$M"/*.bin > "$O/inputs.sha256"
capture_m02() {
  label=$1
  shift
  tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$S" \
    --variant det-only --precision f32 --size 1024x1024 --time 0 \
    --live motion=0 --live meso_on="$meso" --live return_on="$ret" \
    "$@" --out "$O/${arm}_$label.png"
}
for arm in A B C; do
  case "$arm" in
    A) meso=0; ret=1 ;;
    B) meso=1; ret=0 ;;
    C) meso=1; ret=1 ;;
  esac
  for q in 0 0.5 1; do
    for az in 0 180; do
      while read -r tag yaw el focus zoom; do
        capture_m02 "${tag}_${q}_$az" --live smile="$q" --live channel=1 \
          --live yaw="$yaw" --live elevation="$el" --live focus="$focus" \
          --live zoom="$zoom" --live azimuth="$az" --live key_elevation=20
      done <<'VIEWS'
front 0 0 0 1
turn 39 4 0 1
profile 90 0 0 1
opposite -39 6 0 1
detail 39 4 5 4
adverse 62 -8 5 4
rake 0 0 1 4
VIEWS
    done
  done
  capture_m02 cut --live smile=1 --live channel=2 --live focus=5 --live zoom=12 \
    --live yaw=0 --live elevation=0 --live cutaway=0.48625
  capture_m02 beauty --live smile=1 --live channel=0 --live key_elevation=34 \
    --live yaw=23 --live elevation=3 --live azimuth=135
done
for meso in 0 1; do
  for block in 1 2 3; do
    tools/gpu_lock.sh --zero-contention --cpu-cores 1 -- target/lab/loft profile "$S" \
      --variant det-only --precision f32 --size 1024x1024 \
      --set motion=1 --set channel=0 --set meso_on="$meso" --set return_on=1 \
      --set focus=0 --set zoom=1 --set key_elevation=20 \
      --timestamps immediate --warmup 30 --frames 300 \
      --json "$O/profile_${meso}_$block.json"
  done
done
```

Confirm Apple M4 (Metal), 60 Hz time samples, matching inputs and shader hashes, and full timestamp coverage. Reject contended, overlapping or frozen runs. For each frame use last end minus first start across the four passes. Take sorted sample 285 of 300 per block, then the median of three blocks per arm. The on-arm limit is 10 ms.
