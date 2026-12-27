# L01 · Five continuum modules in one Loft scene

[Proof plate](l01_continuum_smoke_proof.webp) · [ABI and adoption notes](stdlib/continuum/README.md) · [Main](l01_continuum_smoke.loft) · [Hashes and measurements](metrics_l01.json)

**Staged for review. Metal timing and release remain open.** This lane adds zero Rust lines and installs nothing. The explicit L01 brief sets this fixture at 1024² and ≤8 ms. The separate R04 world witness retains its native 1536×1024 budget.

## Predictions and evidence

The two positive field terms peak at a common depth. Their near crossing is unique when the peak exceeds one. Sixteen halvings shrink an initial interval of at most 13√2 mm below 0.000281 mm. Allow 0.0004 mm on regular visible samples including f32 storage. On the open U, a ray away from edges should traverse 1.1 mm of front wall, the interpolated gap, then 0.9 mm of backing. Require ≤0.00012 mm endpoint error, zero decoder output at rest, zero gap at closure and zero changed bytes on culling or replay.

| Check | Observed |
|---|---|
| Offline Loft and WGSL | Five standalone libraries and one linked caller passed. All five survive pass pruning. 6/6 deterministic passes, four storage buffers including controls, 0 B shared, zero hygiene hits across seven files. |
| Field vs binary64 | 4,551 visible samples with peak >1.03, maximum depth error 0.000278 mm rounded up. |
| Section vs binary64 | 26,796 ordered endpoints across 15 cells, maximum error 0.00000770 mm rounded up. Pixel (549, 540) sees 1.100 / 1.053 / 0.900 mm at 1.25 s. |
| Closure | 62,048 two-span rays at 1.25 s. At 2.50 s all 83,430 occupied section rays have one span. |
| Decoder | Exact zero at rest. Worst absolute component error <0.00000070 against a separate binary64 readout over four poses. |
| Matched CPU replay | 0 changed bytes across 17,041,264 B after pose swaps. At 1.25 s tiled vs exhaustive also matched all 16,777,216 B of color and packed owner/depth. |

The first reversal test failed. The selected guides did not transfer signed bending into the path. The revised caller uses the difference between opposite strip 9 displacements. At equal compression, 1.25 s versus 3.75 s now moves the centerline by up to **4.704 mm** with **0 mm** endpoint drift. This test checks the complete path through the decoder, posed rows and image.

The plate uses all five compute entries translated by Naga and executed on CPU SwiftShader. The final presentation copy is represented by CPU sRGB conversion. The comparison uses pre-encoding f32 bytes. The section check covers axial rays through a transported U, with the measured station rows as input to the reference. Arbitrary oblique caps, singular rays, device agreement and moving p95 remain unmeasured.

## Scope for Epoch 6

* **Load and attachment** keep the stack-order pins. Check M05 motion and C05 for load, C05 and R04 for attachment. The [consumer matrix](metrics_l01.json) records identities, called functions, asset hashes and budgets. Static matches cannot establish pixel, owner or depth parity. M05 ≤10 ms and C05 ≤12 ms remain at 1024². R04 ≤12 ms uses its actual slot 0 cuff witness.
* **Implicit, section and corrective** have a combined smoke consumer. Require a second independent use of each new interface. Section streams posed corners with positive depth and bounded raw events. It does not install M07's atlas traversal. L01 makes no claim of exhaustive M07 regression or training accuracy on new subjects.
* **Rank-12** uses only N01 bytes [24576, 69888), 45,312 B from synthetic training. No mesh, rest bank or GNM input enters this fixture. The old 0.108 ms sum of medians was not an elapsed measurement. [H08](../../consults/H08_EPOCH5_REFLECT_PRUNE_20_LANES.md) reports a contended 0.340 ms p95 for the old Rank-12 input-to-contact span. Measure the new 0.11 ms target separately from the full frame.

All three original/staged host pairs matched their WGSL body, ABI and schedule checks. The verifier rejected a bad module hash, a stale R04 socket, wrong units, a duplicate key and the contended, short and repeated M05 timing inputs. No GPU command ran.

## Reproduce offline

From the Loft root, use the prebuilt CLI, local Naga, CPU SwiftShader and the Mac's uv Python with NumPy and Pillow. The wrapper holds the host light slot and keeps writable queue state in this lane. The verification script uses the read-only R04 CPU device helper and the original campaign fixtures. The runnable scene itself needs only the caller, five imports and rank12.bin.

```bash
L=out/campaign_12h_continuum_frontier/epoch_5/L01_stdlib_continuum_bundle
target/lab/loft wgsl-check --forbid-holes --json "$L/stdlib/continuum" "$L/l01_continuum_smoke.wgsl"
target/lab/loft check --offline --json "$L/l01_continuum_smoke.loft"
bash "$L/cpu.sh" verify.py
```

## Orchestrator only · Apple M4 Metal

Run in Bash from the repo root when an exclusive timing window is available. Keep the shared preview separate. The profile clock drives one five-second cycle. The active shared-only host policy cannot supply an exclusive measurement.

```bash
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH" WGPU_BACKEND=metal
command -v agent-build >/dev/null
L="$PWD/out/campaign_12h_continuum_frontier/epoch_5/L01_stdlib_continuum_bundle"
S="$L/l01_continuum_smoke.loft"
O=$(mktemp -d "$L/metal.XXXXXX")
echo "$O"
shasum -a 256 "$L"/*.{loft,wgsl,bin} "$L"/stdlib/continuum/*.wgsl "$PWD/target/lab/loft" > "$O/inputs.sha256"
for t in 0 1.25 2.5 3.75; do
  tools/gpu_lock.sh --gpu-share --cpu-cores 1 -- target/lab/loft render "$S" \
    --size 1024x1024 --precision f32 --variant det-only --time "$t" \
    --live kx=-0.65 --live ky=0.72 --live kz=0.48 --live mode=0 --out "$O/$t.webp"
done
for i in 1 2 3; do
  shasum -a 256 -c "$O/inputs.sha256"
  args=(profile "$S" --size 1024x1024 --precision f32 --variant det-only \
        --timestamps immediate --warmup 30 --frames 300 --set kx=-0.65 \
        --set ky=0.72 --set kz=0.48 --set mode=0 --json "$O/$i.json")
  printf '%s\n' "${args[@]}" > "$O/$i.argv"
  tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$O/$i.host.json" -- \
    target/lab/loft "${args[@]}"
  shasum -a 256 -c "$O/inputs.sha256"
done
bash "$L/cpu.sh" score.py "$O" | tee "$O/score.json"
```

The [scorer](score.py) uses the elapsed envelope of each frame, then sample 285 and the median across three clean blocks. It rejects wrong inputs, changed shader order, incomplete or repeated ticks, pinned clocks, contention, overlap and load controls outside (0, 1.10] ms. Invalid evidence leaves timing open. No module graduates on the smoke alone.
