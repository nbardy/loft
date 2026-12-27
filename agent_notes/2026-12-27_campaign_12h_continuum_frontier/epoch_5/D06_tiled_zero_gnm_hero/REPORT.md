# D06 · A head in motion

[CPU plate](d06_tiled_zero_gnm_hero_proof.webp) · [Motion](motion.webp) · [Scene](d06_tiled_zero_gnm_hero.loft) · [Metrics](metrics_d06.json) · [Tiled control](tile_parity.json) · [Contact probes](open_and_sealed.json)

**Open for Metal and independent visual review.** All new pictures are f32 CPU replays of the scene shader through Naga and Clang. No GPU render or profile ran. D05's 20.15 ms was a contended median (21.70 ms p95). N01's 0.108 ms added pass medians. The saved Rank-12 inputs-through-contact elapsed span was 0.239 / 0.340 ms p50 / p95, also contended. Neither number times D06.

## Build and controls

The only runtime assets are [head.bin](head.bin), 8,192 B from [metric landmarks](author.py), and [rank12.bin](rank12.bin), 45,312 B from N01 corrective.bin bytes [24576, 69888). Together they cost **53,504 B (52.25 KiB)**. N01 trained on synthetic equilibrium displacements. No GNM, registered scan, texture, mesh, hair strip or garment mesh enters this lane. Only presentation draws a triangle. See the [sockets](sockets.json), [weight layout and registration](motion_map.json) and [decoder](motion.wgsl).

| Control | Meaning |
|---|---|
| clay | 0 finished, 1 dry clay, 2 eye, 3 mouth, 4 underside |
| expr | 0 rest through 1 asymmetric smile, squint and clench. −1 runs the five-second cycle with a moving key and automatic turn |
| hair_on | 0 bare, 1 adds cropped hair, stubble and collar |
| turn | −30 to +30 degrees. Positive turns the nose toward +X |
| yaw | World camera angle in degrees, independent of the neck |

Blink peaks at 1.25 seconds in both manual and moving modes. Filmstrip frames sampled every fourth pixel at 60 Hz are 0, 42, 71, 75, 83, 120, 150, 225. The plate macros change lens scale and crop the central 460 rows at native pixel size. The bare timing arm uses the full skin shader with wet optics, lashes and brows. Dry clay is diagnostic.

## What changed

D05 supplies the six compact anchors, analytic derivatives, interval bounds, opposed contact graphs, wet bridge, fourth-order crowns and tapered lashes. D06 refits the vault, cheek, jaw hinge, brow and nasal supports. The scapha cut precedes the inner fork and tragus. N01's bilinear readout drives face strips 0–7. The paired graphs share both edges at closure. M05's volume-preserving section and two insertion loads take over indices 8–11. The shoulder metric counter-rotates about the spinal pivot. The collar has a fixed sloping top. A directional density layer and 2,048 seated quadratic curves share a comb direction. Each side also has 88 upper and 40 lower lashes and 384 brow fibres.

The new join mixes the old field with its ordered cubic join through a quintic window in the incoming quadric q. With K = |blend width| + 1.6, it is fully on through 0.4 K and exactly off at K. The change is monotone in each input, with opposite q sign for subtraction. Its derivative contributes to the normal. This gives a finite support for gradients as well as zeros. C² refers to regular tissue away from separate contact and material surfaces. It does not certify global topology.

Refit projects a bounding sphere and tighter axial extents for each linear rest-to-pose sweep. Three words per tile retain full ordered coverage up to 96 forms, with one alignment word. An empty mask skips the volume. The light has its own 384² tissue depth map with filtered receiver-plane comparison. There are no off-ray ambient or cone field probes. A separate 192-bit set selects bundles of 16 curves. Each curve uses a projected quadratic hull before coverage. Scalar isolation is restricted to a monotone broad prefix. Other rays retain near-first interval subdivision including same-sign endpoints.

## CPU results

[WGSL with holes forbidden](wgsl_check.json) and [Loft offline](loft_check.json) passed. All ten passes are deterministic. Peak storage is six scheduled bindings plus parameters, with 0 B workgroup memory. The 91 forms use 6 broad anchors, 42 ordered joins and cuts, 35 signed pads and 8 final operations. Full table allocation is 20,224,128 B including the assets and 16 MiB output. Curves occupy 196,608 B, tile masks 299,008 B and fibre masks 524,288 B.

| Matched native replay | Direct quadric calls, full / tiled | All counted calls, full / tiled | Changed f32 pixels |
|---|---:|---:|---:|
| Bare profile | 13.87× | 2.44× | 0 |
| Dressed smile and turn | 16.51× | 2.65× | 0 |
| Bare skin at the same pose | 16.51× | 2.65× | 0 |
| Opposite turn, grazing clay | 15.92× | 2.67× | 0 |

**0 / 4,194,304** changed owners, depths or pixels. Maximum depth difference 0 mm. All 589,824 light depths matched. The control forces all 91 bits before the identical per-ray support test. On the smile it also forces all 192 fibre bundles. The heat map shows candidates before ray clipping, averaging 4.34 of 91 with 4,317 empty camera tiles. The densest tested mask in either view contained 40 forms. There is no fixed-length append list to overflow.

The smile used 8,279,281 direct line restrictions and gradient evaluations versus 136,659,157 in the control. The 4× goal clears for those calls. Counting the remaining one-dimensional interval, support and scalar evaluations once each yields **2.65×**, below 4×. The counters exclude setup and give unequal operations equal weight. They cannot establish a 3.5× frame speedup.

| Probe | Measured result |
|---|---|
| Closed blink | 0.000 mm gap at 1,002 stations. Zero exposed ocular hits across 395,808 rays from seven angles at two expression loads |
| Closed mouth | Zero enamel hits at rest. The open macro resolves 85,657 upper and 17,493 lower enamel pixels plus 4,725 gum pixels |
| Open paths | 7/7 at each of 0.05, 0.5 and 1. Each tube uses 33 rays and 65 sections. Nasal radius 0.60 mm over 22.51 mm |
| Motion | Zero neutral drive. Max absolute error 4.65e−7 against an independent dense product over all 384 outputs |
| Loaded neck | Sternal / hollow / clavicular median relief 1.27 / 0.47 / 2.00 mm against the same articulation with recruitment removed. +30° loads −X and −30° loads +X. A camera orbit changes no posed metric |
| Temple | Geometric normal rotation at x = 57 mm, y = −13 to 39 mm, 0.25 mm pitch. p95 0.853°, maximum 0.919° |

The first closed-smile replay had 15 exposed ocular hits despite a welded graph. A concentric backing now limits hood relief after all signed pads. No invalid hits were recorded in eleven native frames or the eight subsampled motion frames.

**Visual assessment remains open.** The forked rim, warm gumline and alternating neck relief read in the plate. The cranial vault, regular lower eyelids and smile corners still read as sculpted. The hard collar edge can show a small skin-coloured seam. The depth map covers tissue only. Separate fibre and garment shadows, independent votes and continuous-time contact guarantees are absent. This lane does not claim photographic realism or either Metal budget.

## Reproduce

From the Loft root run the following for the offline checks and replay. The wrapper takes the shared light lock and puts temporary files in this directory.

```bash
D=out/campaign_12h_continuum_frontier/epoch_5/D06_tiled_zero_gnm_hero
bash "$D/cpu.sh" verify.py
target/lab/loft wgsl-check --forbid-holes --json "$D"/stdlib/continuum/*.wgsl "$D/d06_tiled_zero_gnm_hero.wgsl"
target/lab/loft check --offline --json "$D/d06_tiled_zero_gnm_hero.loft"
```

### M4 orchestrator only

Run `bash "$D/metal.sh"` for all matched stills, six independent moving blocks, source hashes and [scoring](timing.py) under a fresh lane-local metal.* directory. The individual commands for the loaded shot and a complete block of each arm are below.

```bash
export PATH="$HOME/.local/bin:$PATH" WGPU_BACKEND=metal
D=out/campaign_12h_continuum_frontier/epoch_5/D06_tiled_zero_gnm_hero
S="$D/d06_tiled_zero_gnm_hero.loft"
O=$(mktemp -d "$D/metal.XXXXXX")
tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$S" \
  --size 1024x1024 --variant det-only --precision f32 --time 0 \
  --live clay=0 --live expr=1 --live hair_on=1 --live turn=-24 --live yaw=1 --out "$O/smile.webp"
for hair in 0 1; do
  tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$O/hair_${hair}_1.host.json" -- \
    target/lab/loft profile "$S" --size 1024x1024 --variant det-only --precision f32 \
    --set clay=0 --set expr=-1 --set hair_on="$hair" --set turn=0 --set yaw=0 \
    --timestamps immediate --warmup 30 --frames 300 --json "$O/hair_${hair}_1.json"
done
```

Require advancing 60 Hz, stable hashes, both contention flags false, no overlapping PIDs, load controls in (0, 1.10] ms and complete stamps. Use earliest start through latest end for each frame, then rank 285 of 300 and the median across three clean blocks. Test <6 ms bare and ≤10 ms dressed separately. The campaign additionally requires strictly <10 ms, predictor through refit <0.5 ms, and independent votes. Inspect the cull_tiles span against the 0.15 ms estimate.
