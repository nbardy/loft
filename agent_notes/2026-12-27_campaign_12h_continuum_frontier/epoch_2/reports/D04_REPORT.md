# D04 · Anatomy in the round

[Proof sheet](d04_volume_head_proof.webp) · [Beauty](d04_beauty_cpu.webp) · [Clay and details](d04_clay_cpu.webp) · [Held-out outlines](d04_outlines.webp) · [Measurements](metrics_d04.json) · [Live scene](d04_volume_head.loft)

**Metal elapsed time and blind score remain open.** These are CPU evaluations of the scene's WGSL via Naga and host implementations of Metal intrinsics. The only archived Metal image in the sheet is the C3 clay crop. Promotion requires both ≤12 ms and a blind mean ≥7.0/10, a gain of 2.5 over C3's 4.5. A CPU image, another scene's time, or a contended minimum cannot establish those results.

## CPU results

The packed atlas is **101,584 bytes** (38.8% of 256 KiB). The three hierarchies contain 1,931 nodes. Their 967 leaves comprise 745 base solids, 12 open cutters and 210 additions. The base includes 713 fitted balls. The minimum checked support guard after serialization is 0.01203 mm. All 65,536 sampled default-camera rays together averaged 34.59 positive-node visits per ray, excluding cutter visits. This count is a workload diagnostic.

| Test | Result |
|---|---|
| 32 directions × 160 rays | 6,034 oriented events, 324 rays with at least four |
| 320 targeted rays | 1,936 events, at least six per ray |
| All 5,440 subject rays | Zero unresolved or mismatched, worst depth difference 0.000087 mm |
| Tangency controls | 6/6 matched, including the two stationary or coincident limits |
| Each pinna | 64/64 six-crossing rays, first gap ≥7.605 mm |
| Each nasal section | 48/48 six-crossing rays, first gap ≥7.355 mm |
| Upper and lower labial sections | 48/48 each with ≥6 crossings, center first gaps 6.55 and 5.98 mm |
| Front-facing first hits at 0.31543 mm pitch | 494 upper and 251 lower dental hits, 2,283 globe hits, 316 wet-line hits, 730 nasal and 881 oral wall hits |
| Rear check | 61,423/61,423 hits in the central rear rectangle, zero anterior features |
| Furnace | 0.708752 peak, 9 roughness settings × 11 views × 32,768 incident directions |

The bilateral sections reverse the viewing direction along the same lines. The first gap therefore measures the near side of each pair. For the lower lip, some off-center rays see more than three components. The smallest first gap in that strip is 0.320 mm. All controls use the packed programs from the live scene, except for the separate closed-form tangency fixtures.

| Connected air path | Balls per path | Smallest radius, mm | Least overlap, mm |
|---|---:|---:|---:|
| Each nostril | 249 | 0.5728 | 1.0083 |
| Behind each ear | 382 | 0.7384 | 1.3621 |
| Through the incisors | 341 | 0.2556 | 0.3622 |
| Upper lip to teeth | 195 | 0.4299 | 0.7521 |
| Lower lip to teeth | 193 | 0.3977 | 0.7139 |

The two nasal endpoints lie at least 8.88 mm inside the uncut head. The interincisal path continues to z = 100 mm inside the vault. The labial branches turn behind the lips at z = 125.8 mm.

| Held-out yaw / elevation | Reference width, mm | Symmetric p95, mm | Width fraction |
|---|---:|---:|---:|
| +7° / −4° | 181.500 | 0.750 | 0.413% |
| −39° / +6° | 189.875 | 0.515 | 0.271% |
| +87° / −7° | 215.125 | 0.593 | 0.276% |
| −132° / +5° | 192.750 | 0.538 | 0.279% |
| +174° / −3° | 182.000 | 0.750 | 0.412% |

All five p95s clear 1%. Across 619,844 coverage queries the largest local discrepancy was 3.99 mm in the near-profile view. The [difference sheet](d04_outlines.webp) widens the error traces for inspection.

## What the live scene consumes

[d04_head.bin](d04_head.bin) contains only object-space parameters, compact normal coefficients and three preorder hierarchies. At runtime there are no triangle or texture inputs, per-camera tables, mesh queries, rasterized reference depths or temporal dependencies. The two transient 1024² float4 films use 32 MiB. The atlas budget applies separately. The live inputs use at most three storage buffers per stage counting live parameters. All three passes are deterministic with zero workgroup memory. See the [shader check](wgsl_check.json) and [offline scene check](d04_volume_head_check.json).

| Control | Meaning |
|---|---|
| azimuth | Key direction in the image plane, degrees |
| channel | 0 studio, 1 clay, 2 first two occupied spans, 3 world shading normal |
| cutaway | 0 off, otherwise retain t ≤ 160 − 320 × cutaway mm about the current focus, toward the camera. At 0.5 the cutting plane passes through the focus. |
| elevation | Orbit pitch, −90° to +90° |
| focus | 0 bust, 1 nasal, 2 ear on the viewer's right in front view, 3 mouth, 4 eye detail |
| yaw | −360° to +360°, front 0°, profile 90°, rear 180° |
| zoom | Orthographic scale, 0.5–12× |

Channel 2 stores front, back, next front and next back in millimetres in the first film. Green means at least two occupied intervals. Green intensity increases with the air gap. Blue denotes a single component and magenta denotes a failed traversal. The slice is an actual half-space intersection in the ray query. It reveals the same interiors used by the depth diagnostic.

## Construction

D03 supplied the binary32 quadratic solves, constrained linear-radius sweeps, outward 12-bit coordinate pairs and preorder escapes. D04 fits a camera-independent union to 21,060 samples of GNM v4 neutral skin. The offline builder reads the template and uses its connectivity for normals and sparse mid-edge samples. The analytic carrier is therefore **GNM-derived**, with no GNM data file needed at runtime. The template identifier and digest are in the builder. The independent outline test uses triangle projections of this same neutral identity. Its five cameras were fixed in [PLAN.md](PLAN.md) before scoring. They test projection generalization for this one identity.

For a sample p with outward normal n, balls B(p−rn,r) nest as r grows. Binary search gives a large admissible radius under the local error allowance. At each worst uncovered sample take the largest admissible candidate reaching it. Broad curvature is inexpensive. The cheek, brow and bridge use the finer fit. Local affine normal estimates in unit-ball coordinates and depth-aware filtering smooth the lighting across intersections. They do not affect occupancy, the silhouette or any air certificate.

The other forms are independently authored. Two inclined passages traverse the alae. A broad oral vault connects to a narrower aperture between shaped rolls. The upper and lower arcades use closed quadratic and swept pieces with rounded incisal edges. A spherical globe is seated in each recess behind tapered margins. Thin swept returns form the wet line. An inclined pinna and lobe with subtracted concha support the rolled rim, bifurcation and tragus. Only lateral details use paired coordinates. No front-to-rear reflection is applied.

For base union A, cutters H and additions B the solid is

    y ≥ 110 mm  ∩  ((A minus interior(H)) ∪ B)

The evaluator subtracts open cutter intervals before adding the independent solids. At a candidate inside a cutter, move the depth cap to its far wall and repeat. Each strict reduction consumes a cutter. For a full component, grow the lower endpoint across covering intervals, stopping base growth at the next cutter. A strict step consumes a new endpoint. Query below the last component for the next one. The open interval rule preserves a stationary contact. The only fixed limit in the certificates is the output array of 48 depths per ray, whose exhaustion is a failure.

### Why tighter boxes are safe

Within the union of fitted balls assign each point to a ball minimizing power, squared center distance minus squared radius. The minimum is nonpositive and the owner contains the point. In coordinates u about center i, a comparison with j is a half-space

    (c_j − c_i) · u ≤ (|c_j − c_i|² + r_i² − r_j²) / 2.

Only this restricted part of each ball needs a BVH box. Whenever a box survives, solving the entire ball can produce redundant valid hits. All points retain at least one owner. For each axis e and nonnegative weights λ on half-spaces Hu ≤ b, the support is bounded by λ·b + r |e − Hᵀλ|. Qhull proposes constraints and a numerical solve proposes weights. [certificates.py](certificates.py) checks the dual inequalities using rational arithmetic from packed coordinates. Ordinary quadrics use inverse-row norms checked by cofactors. Sweep support follows from the convex hull of the two endpoint balls. Node coordinates use outward rounding on a 0.125 mm grid with a 0.012 mm expansion before rounding. The slab comparison adds 0.002 mm. Escapes, nesting and leaf identities are checked after serialization.

### Air, outlines and lighting

The signed bound for a sphere is its distance. For a transformed unit ball use (|M(p−c)|−1)/‖M‖F. For a tapered sweep minimize the ball distance over its segment using the stationary point and endpoint clamp. Each bound is 1-Lipschitz. Use min for union, max for intersection and negate a cutter before max. At each path sample with positive bound f the witness radius is min(1.5, (f−0.001)/2) mm. Adjacent balls must overlap strictly. Waypoints, minimum overlap and worst sample are serialized. Each nasal path must finish inside both the uncut volume and a cutter. These paths demonstrate exterior access to cavities, without asserting an airway to the throat.

[intervals.cpp](intervals.cpp) decodes all solids in binary64 without consulting the hierarchy. It rounds non-exact results outward, checks quadratic root isolation and branch validity, and rejects ambiguous event ordering. Exact dyadic sphere tangencies and coincident generators include probes one binary32 step to either side. The ordinary orbit and anatomical sections compare every oriented endpoint with 0.01 mm tolerance. This certifies the sampled rays. It does not establish bit-identical Metal arithmetic for all camera values.

[outline.py](outline.py) evaluates both outer contours on a 0.125 mm grid with enclosed holes filled. It weights by arc length with equal mass in both directions. Width is measured on the reference projection. The common projected crop starts at (0,160,25) mm and excludes the shoulder truncation. No view is aligned afterwards. The candidate begins on a 1 mm grid and refines mixed neighborhoods. Isolated submillimetre islands could escape that initial grid.

D03's Continuum noise derivatives and separable Smith GGX supply the surface model. Object-space grain, filtered pore slope, local pigmentation, a warm terminator, wet lines and refracted radial pigment are shader effects. Diffuse gets 0.82 times a base bounded by 0.78. Schlick reflectance never exceeds 0.18. Smith masking leaves at most that much specular return, so the passive white-furnace ceiling is 0.8196. The numerical integral evaluates the actual shader BRDF. The warm wrap, studio reflections, sky and display curve are outside this integral. Screen-space lighting and the soft pedestal shadow are approximations. Exposed joins can still show at high magnification.

## CPU reproduction

From the checkout root, the bundled wrapper uses the shared read-only light-slot lock, lane-local caches and the requested one-core agent-build / uv invocation. It needs the existing GNM archive, C3 clay frame, Lane 10 host intrinsics, Naga, Clang and local fonts. The verifier rebuilds the atlas and scene and performs both checks.

```sh
D=out/campaign_12h_continuum_frontier/epoch_2/D04_closed_volume_head
bash "$D/cpu.sh" verify_d04_head.py
target/lab/loft wgsl-check --forbid-holes --json "$D/d04_volume_head.wgsl"
target/lab/loft check --offline --json "$D/d04_volume_head.loft"
```

## Apple M4 Metal handoff for the orchestrator

The following commands are for central execution when the host permits the required slots. Preserve lossless frames for comparisons. The hero uses defaults. The other captures follow the sheet. Compare geometry before grading lighting and inspect channel 2 for magenta. The proof sheet downsamples full 1024² CPU replays. Its cut column stacks two central crops. The separate clay study subsamples shading at every other pixel and omits the contrast filter.

```sh
set -eu
export WGPU_BACKEND=metal
D=out/campaign_12h_continuum_frontier/epoch_2/D04_closed_volume_head
S="$D/d04_volume_head.loft"
capture_d04() {
  label="$1"
  shift
  tools/gpu_lock.sh target/lab/loft render "$S" \
    --size 1024x1024 --precision f32 --variant det-only --time 0 \
    "$@" --out "$D/metal_$label.png"
}
capture_d04 hero
while read -r name yaw elevation mode zoom focus cut; do
  capture_d04 "$name" --live yaw="$yaw" --live elevation="$elevation" \
    --live channel="$mode" --live zoom="$zoom" --live focus="$focus" --live cutaway="$cut"
done <<'VIEWS'
front 0 0 0 1 0 0
three_quarter 39 4 0 1 0 0
profile 90 0 0 1 0 0
rear 180 0 0 1 0 0
clay 0 0 1 1 0 0
clay_side 66 -3 1 1 0 0
clay_rear -147 7 1 1 0 0
nasal 3 -33 0 5.6 1 0
pinna 69 1 0 4.3 2 0
mouth -4 0 0 5.1 3 0
globe 16 1 0 6.3 4 0
ear_events 90 0 2 4.3 2 0
nasal_events 90 0 2 6 1 0
dental_events 0 0 2 5.1 3 0
nasal_cut 90 0 1 4.1 1 0.474
dental_cut 90 0 1 3 3 0.5
normals 23 3 3 1 0 0
VIEWS
```

Profile the default 1024² live beauty with no overrides. Record the adapter, scene hash, resolution, defaults, contention flag, frame count and p95. Do not substitute a shared block for an exclusive one. Keep the result open when the host disallows exclusivity.

```sh
set -eu
export WGPU_BACKEND=metal
D=out/campaign_12h_continuum_frontier/epoch_2/D04_closed_volume_head
for block in 1 2 3; do
  ~/.local/bin/agent-build --zero-contention -- target/lab/loft profile "$D/d04_volume_head.loft" \
    --size 1024x1024 --precision f32 --variant det-only --time 0 --warmup 30 --frames 300 \
    --json "$D/profile_$block.json"
done
bash "$D/cpu.sh" score_metal.py
```

[score_metal.py](score_metal.py) checks the adapter, frame serials, shader identity across blocks, contention and timestamps. For each frame take last end minus first start. Take sample 285 of each sorted 300 and the median of those three p95s. The live diagnostic channels have separate costs. The blind score requires independent reviewers of unlabeled captures. Do not show the labeled sheet or the target to reviewers before scoring.
