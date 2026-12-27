# M04 · Rolled lips and open alar arches

[CPU plate](m04_oral_alar_proof.webp) · [Motion](motion.webp) · [Measurements](metrics_m04.json) · [Scene](m04_oral_alar.loft) · [Shader](m04_oral_alar.wgsl) · [Builder](m04_builder.py)

**The sampled geometry checks passed. The 10 ms Metal gate and blind preference remain open.** No GPU commands were run. At 57° the upper return ends behind the lower bank. From below, the floor continues around the outside of the passage. Raking clay still shows individual section transitions, particularly on the lateral lips, and D04's fitted ball joins. The effect is much easier to see in detail than at 1×.

## CPU evidence

| Check | Result |
|---|---|
| Closure | Zero dental pixels in 296,800 mouth-region rays across seven angles and both purse endpoints at part 0 |
| Front opening | At part 1 and purse 0, 6.000 mm gap with 348 upper and 318 lower dental pixels at 1× pitch. Half part gives 2.679 mm |
| Corners | Zero vault escapes in 244,494 rays per arm over 17 part and three purse values. The on arm has 204 shallow aperture-wall hits. Those terminate ahead of the backing |
| Backing | Each static wall covers the entire outer 2 mm over 4.6 mm of height and 2.4 mm of depth. All eight corners of each skew box lie inside the corresponding convex sweep |
| Air | Both 249-ball paths retain ≥0.5728 mm radius throughout flare. Endpoints lie 8.890 and 8.952 mm inside fixed support. The two ear paths, both labial paths and the interincisal path also pass at full opening |
| Return and sill | At half part and half flare the largest frozen upper change is 1.934 mm. The two sill changes are 2.029 and 1.243 mm. Isolated regions reproduce the corresponding combined depths exactly |
| Reference | 576 [frozen rays](PLAN.md), 2,312 endpoints. Zero depth or front-owner disagreements against [unpruned binary64](oracle.py). Worst endpoint error 0.000022 mm. Either incident record is valid at a shared cap |
| Static | [WGSL](wgsl_check.json) with holes forbidden and [offline Loft](m04_oral_alar_check.json) passed. Four deterministic passes, four storage buffers at peak including live parameters, 0 B workgroup memory. No species tokens in code. The scan excludes quoted file paths |

The shader inherits D04's interval traversal, dental arcades, oral vault, inclined cutters and 713 power-cell owners. The local host copy is byte-identical. No GNM file is read at build or runtime. OFF poses the D04 sweeps and alar ellipsoids with the same contact stops and backing. Both arms omit painted boundary shadows. ON replaces bounded owners inside their swept support, so the outer collar retains the same host. An additional shallow cut relieves the cheek before the closed returns are added.

Each lip uses 24 closed elliptic sweeps. The principal axes in transported normal planes turn 16.4° and 19.7° at half part, with radii 2.09–4.88 mm. Two columns join the upper shoulder. A weighted upper, lower and cheek anchor sets the terminal tuck. The posterior lower pads use the packed incisor envelope and clear enamel by ≥0.864 mm along z on the 0.125 mm sample grid. Each wing wraps 12 sections around its cutter with a 1.5 mm sill lift. The fixed passages cut the entire posed base. For continuous flare the verifier encloses every moving positive in its swept box and ignores new cuts, then repeats the air bound.

The scene reads 101,584 B of host data and a [58,240 B recipe](m04_oral_alar.bin) including 24,384 B of controls. Live parameters use 272 B including system slots. Transient tables total 33,671,120 B. Offline packing took 82.3 ms in the recorded run. The first pass refits leaves within fixed motion bounds. Camera and key query the same solids. Channel 1 uses geometric Lambert clay, a hard key and 0.12 fill. Channel 2 stores two descending occupied spans in signed mm. Channels 3 and 4 show world shading and geometric normals. Channel 5 stores signed blocker IDs in Lit.w.

The [replay](verify_m04.py) lowers fresh WGSL through Naga and adapts the MSL interface for Clang. Plate tiles use full-density 1024² samples with vertical crops. Motion and reverse rakes sample every fourth pixel on both axes. The repeated CPU pose matched exactly. Transplanting ON normals onto OFF depths and blockers left 194 / 454 mouth and 1,134 / 1,043 nasal samples differing by more than 0.01 linear clay at 0° / 180°. No equal-height scalar-ridge comparison or reviewer vote has been scored.

## Reproduce from the repository root

```bash
M=out/campaign_12h_continuum_frontier/epoch_3/M04_oral_alar
bash "$M/cpu.sh" verify_m04.py
```

## Orchestrator only · Apple M4 Metal

Run from the repository root. The first loop reproduces the plate states. Use region 0 for both replacements, 1 for lips and 2 for alae.

```bash
set -eu
export WGPU_BACKEND=metal
M=out/campaign_12h_continuum_frontier/epoch_3/M04_oral_alar
S="$M/m04_oral_alar.loft"
O=$(mktemp -d "$M/metal.XXXXXX")
shasum -a 256 "$S" "$M"/*.wgsl "$M"/*.bin > "$O/inputs.sha256"
capture_m04() {
  name=$1
  shift
  tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$S" \
    --variant det-only --precision f32 --size 1024x1024 --time 0 \
    --live motion=0 --live meso_on="$arm" "$@" --out "$O/${name}_$arm.png"
}
for arm in 0 1; do
  while read -r name yaw el focus zoom az key part purse flare region channel cut; do
    capture_m04 "$name" --live yaw="$yaw" --live elevation="$el" \
      --live focus="$focus" --live zoom="$zoom" --live azimuth="$az" \
      --live key_elevation="$key" --live part="$part" --live purse="$purse" \
      --live flare="$flare" --live region="$region" --live channel="$channel" --live cutaway="$cut"
  done <<'VIEWS'
front 0 0 0 1 135 20 .5 0 .5 0 1 0
warm 23 3 0 1 135 34 .5 0 .5 0 0 0
corner 57 -24 3 4 148 32 .5 0 .5 0 1 0
sill 3 -33 1 5.6 26 56 .5 0 .5 0 1 0
closed 0 0 3 5 7 62 0 0 .5 1 1 0
half 0 0 3 5 7 62 .5 0 .5 1 1 0
open 0 0 3 5 7 62 1 0 .5 1 1 0
purse 0 0 3 5 7 62 0 1 .5 1 1 0
flare0 3 -33 1 5.6 319 40 .5 0 0 2 1 0
flare1 3 -33 1 5.6 319 40 .5 0 1 2 1 0
spans 0 0 3 5 135 20 1 0 .5 0 2 0
cut 90 0 3 4 135 20 1 0 .5 0 2 .4875
warm_open -6 -2 3 5 140 48 1 0 .5 0 0 0
warm_sill 3 -33 1 5.6 134 46 .5 0 .5 0 0 0
VIEWS
  for block in 1 2 3; do
    tools/gpu_lock.sh --zero-contention --cpu-cores 1 -- target/lab/loft profile "$S" \
      --variant det-only --precision f32 --size 1024x1024 --set motion=1 \
      --set channel=0 --set meso_on="$arm" --set region=0 --set focus=0 \
      --set zoom=1 --set key_elevation=20 --timestamps immediate --warmup 30 \
      --frames 300 --json "$O/profile_${arm}_$block.json"
  done
done
```

Require matching inputs and hashes, the moving 60 Hz clock, all four timestamp pairs per frame, finite outputs and repeatable lossless captures after different camera histories. Reject contention or overlapping blocks. Use latest end minus earliest start, rank 285 of 300, then the median of three blocks per arm. The ON median must be ≤10 ms.
