# E03 · Articulated skull cage

**Keep the incumbent.** Elba's visible contour improved on both reserved photographs. Hemsworth regressed sharply on the smaller microphone view. Neither actor reached the required 15% improvement in both measures. Recognition remains unverified.

[Full proof](e03_skull_cage_proof.webp) · [Bone controls](structure.webp) · [Edge overlays and light masks](held_evidence.webp) · [All controls](controls.webp) · [11 annotated photographs](marks/readings.webp) · [Measurements](metrics_e03.json) · [Methods and replay](METHODS.md)

The upper proof panels show the exact registration blends in common studio light. The lower panels show the final neutral heads. Elba's nose and cheek broaden, but the eyelids look heavy and the smile loses the bright upper teeth. Hemsworth's brow and lower orbital rim form a shelf, and 05 shows teeth through a nearly closed smile. I would reject both for an unlabelled close-up.

## Frozen group holdout

Each number averages the two reserved exposure RMS values for one actor. Contour is symmetric distance as a percentage of eye spacing. Shading is linear RGB RMS on separate skin patches. Lower is better.

| Actor | Measure | Fresh PCA | E02 | E02 + PCA | Cage without DINO | E03 | E03 versus fresh PCA |
|---|---|---:|---:|---:|---:|---:|---|
| Elba | Contour | 3.59% | 5.15% | 4.13% | 2.63% | **2.48%** | 31.0% lower |
| Elba | Shading | .04762 | .05083 | .04701 | **.04519** | .04538 | 4.7% lower |
| Hemsworth | Contour | **2.59%** | 4.33% | 3.80% | 4.19% | 3.66% | 41.3% higher |
| Hemsworth | Shading | .04917 | .05084 | .05019 | **.04720** | .04770 | 3.0% lower |

Elba 01–04 spanned 12.1° of fitted training yaw. Hemsworth 01–03 spanned 24.5°. At test, both Elba contours improved, from 3.45% to 2.29% and from 3.72% to 2.66%. Hemsworth 04 worsened from 1.22% to 3.89%. His 05 improved from 3.95% to 3.43%. The shared-seat comparison narrows the claim further. The cage gained 40.0% on Elba's contour and only 3.7% on Hemsworth's. DINO helped both contours but slightly hurt shading. Inner landmark RMS rose from 2.63 to 3.12 nominal mm for Elba and fell from 4.33 to 4.26 for Hemsworth.

These are exposed temple and cheek arcs. The beards conceal the bony jaw. The 30° turns and 60° stress view test the priors. No independent profile is available. Group assignments, manual masks and the archived numerical results are fixed. The [first training run](PROTOCOL.md) exposed a lid attachment defect before the test. The [prediction writer](METHODS.md) resumed from locked identities after an import correction. No measured test residual changed the fit.

## What to seat

The [live viewer](e03_likeness_live.loft) defaults to **unscored six- and five-photo refits** with a final, hand-directed adjustment of the orbital skin, cheek and jaw. Compare the [unadjusted refits](refit/) with the [adjusted heads and four corrected poses](seated.webp). All test predictions stay in [archive](archive/). E03 builds on E02's seated anatomy with [paired struts, a cartilage hinge, harmonic deformation and polar rotations](e03_skull_cage.py). Fresh PCA uses the GNM decoder mean and 64 leading covariance directions. Both models share the same nuisance budget.

[Elba](tables/elba_e03.bin) · [Hemsworth](tables/hemsworth_e03.bin) · [Blink and mouth audit](audit.json) · [Expression diagnostics](pose_check.json)

Each table is 43,580 little-endian float32 XYZ1 rows in mm. Use A02 rows 09 and 06. Use `audit.blink` with the supplied closed table to avoid cutting through the globe on a straight crossfade. [The rig instructions](METHODS.md) describe the sparse bend, expression reattachment and limits.

All 105,984 tetrahedra per head stayed positive. Minimum volumes were 183.92 and 212.01 mm³. All 595 roster welds stayed fixed, including 206 on Elba, 203 on Hemsworth and 186 on the unchanged third head. Across nine blink samples there were zero flips, lip contacts, eye contacts or new contact pairs. Final gaps were 0.133 and 0.131 mm. Existing internal mouth contacts remain.

All 383 GNM channels retained motion. **Do not drive a rig with the raw photo fits.** Those four blends reversed 21, 42, 25 and 55 faces relative to the same drive on E02. Both Elba smiles also intersected around the eyes and skin. The [four corrected examples](seated/conditioning.json) have zero reversals against the corresponding blink, zero lip contacts and zero weld error. Other combinations require their own contact checks.

## Orchestrator

Both [WGSL](wgsl_check.json) and [Loft](loft_check.json) passed offline. The [three deterministic passes](scene_check.json) use at most five storage bindings including parameters and 0 B of workgroup memory. The proof is a CPU raster. The 12 ms Metal target remains open.

The upper row shows unpigmented clay. The lower row shows skin. Elba is on the left. The default light sweeps from a cool doorway to firelight in 2.5 seconds. `sweep=0` gives manual control of `fire`. `arm=1` selects fresh PCA and `arm=2` selects frozen E03. Use [SCENE.md](SCENE.md) for all matched views, history replay and three clean timing blocks. No Metal image or performance result was measured here.

```sh
D=out/campaign_12h_continuum_frontier/epoch_3/E03_skull_cage_likeness
S="$D/e03_likeness_live.loft"
export PATH="$HOME/.local/bin:$PATH" WGPU_BACKEND=metal
mkdir -p "$D/metal"
for arm in 1 2; do
  tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$S" \
    --size 1024x1024 --variant det-only --live arm="$arm" --live yaw=-30 \
    --time 2.5 --out "$D/metal/a${arm}_warm.png"
done
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$D/metal/first.gate.json" -- \
  target/lab/loft profile "$S" --size 1024x1024 --variant det-only \
  --set arm=2 --set sweep=1 --set yaw=30 --timestamps immediate \
  --warmup 30 --frames 300 --json "$D/metal/first.json"
```

Blind four-way review remains open. Use [card K](review_K.webp) and [card R](review_R.webp) without the annotated plate. The recognition threshold is four correct choices out of five independent viewers per actor.
