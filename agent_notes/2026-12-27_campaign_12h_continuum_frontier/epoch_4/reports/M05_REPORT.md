# M05 · The turning neck

[Proof plate](m05_sliding_folds_proof.webp) · [Measurements](metrics_m05.json) · [Interactive scene](m05_sliding_folds.loft) · [Shared load functions](stdlib/continuum/load.wgsl)

**CPU shader replay at 1024². Metal timing remains open.** The 10 ms full-frame and 0.65 ms pose limits require exclusive Apple M4 measurements. The inherited [M01 profile](../../epoch_3/M01_human_mesoscale_continuum_shape/metal/m01_profile.json) had a 7.09 ms median and 11.39 ms p95 under contention.

## CPU results

| Check | Measured |
|---|---|
| 6 mm sine, 4% free arc | 0.382 mm amplitude, 3.887% reintegrated arc |
| 928 tapered guide observations above 1% | 0.249% worst relative arc error |
| Rigid rotation, extension, below threshold | 0 mm new fold in each control |
| Rotate loaded material chords | 0.000016 mm maximum scale change |
| −30° then +30°, actor’s left / right | 4.36 / 0.19 mm then 0.19 / 4.36 mm peak displacement |
| Sternal head / hollow / clavicular head | +1.45 / −0.25 / +0.96 mm median radial motion at the loaded split |
| Clench without smile | 2.65 mm peak lateral bulge per side, 0 mm lip travel |
| Flexion | 3.71 mm peak motion under the chin |
| Right / left smile travel | 0.7500 |

Pure turns produced no creases. The collar and mirror seam stayed fixed relative to their anchors. No orientation reversals appeared among 182,878 facets per pose across eight moving samples and one mixed pose. Both repeated neutral and filmstrip endpoints matched by uncompressed frame hash. [WGSL validation](wgsl.json) and [offline checks](check.json) passed with eight deterministic passes, four storage buffers at most per stage and zero workgroup memory.

## Reading the plate

Positive turn rotates the nose toward +X and loads the actor’s right SCM. Yaw orbits the whole bust. The neck close-up reverses the key direction to reveal the split. Each pair keeps its lamp, camera and exposure fixed. The jaw change is subtle in clay. Depth panels show advance in amber and retreat in blue, excluding unmatched silhouettes.

The ablation retains static anatomy, head rotation, flexion and primary expression. It switches slide, cushions, creases, jaw contraction and neck support together. Clay uses displaced facet-fan normals, one filtered key and a constant 0.12 fill. Both the key and camera rasterize the same 254,272 triangles.

## Mechanics and handoff

The M01 half mesh, connectivity, ocular seat, lips, ears and skin shading are inherited. M05 removes the fixed throat ridge, dark scalp cap and pre-existing smile, forehead and eye waves. Mirrored handles soften the smile center. The seam normal sums both real incident fans after motion.

Five guides on each side have 16 stations. Apply the inverse rest basis to two posed chords before forming C. The shortening budget is `max(0, 1 − √λmin(C))`. Subtract 2% take-up and limit each mode to compression across its own chord. The eye branches have separate pins. The throat follows constant azimuth to separate twist from longitudinal shortening. Two arc corrections fit the asymmetric clamped mode. The independent check uses 1,024 segments per guide profile, before blending into the mesh.

The SCM uses two minimum-bending cubics on a developed 62 mm support with a common tangent and a sliding twist correction. Active contralateral drive and passive stretch contribute separately. The platysma spreads a pinned tangent pull. A tapered submental pad gathers on flexion. The masseter’s central segment contracts between fixed attachments. Its transverse radius scales with inverse square root of the local axial stretch. Volume conservation applies to the muscle model. A tapered blend transfers its motion to skin.

[Pose slots](pose_slots.json) describe [guide samples](guide_poses.bin) in object millimetres. Apply the local delta once before articulation. The binary is an offline handoff. The live scene reads only the two M01 tables and a 6,400-byte anchor bank. The moving schedule drives the same shader from a five-second clock without adding live controls.

## Reproduce

From the repository root, run `bash out/campaign_12h_continuum_frontier/epoch_4/M05_sliding_folds/verify.sh` for all offline checks and the one-core replay through agent-build.

### Metal orchestrator only

[metal.sh](metal.sh) includes every capture command, the full timing loop and scorer. It saves lossless PNGs, timing blocks and gate logs in a unique directory.

```bash
L=out/campaign_12h_continuum_frontier/epoch_4/M05_sliding_folds
bash "$L/metal.sh"
```

To collect just the moving profiles, use the following commands.

```bash
export WGPU_BACKEND=metal PATH="$HOME/.local/bin:$PATH"
L=out/campaign_12h_continuum_frontier/epoch_4/M05_sliding_folds
out="$L/metal/$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$out"
for block in 1 2 3; do
  for arm in 0 1; do
    tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$out/gate_${arm}_$block.json" -- \
      target/lab/loft profile "$L/m05_motion.loft" --variant det-only --precision f32 --size 1024x1024 \
      --set clay=0 --set meso_on="$arm" --timestamps immediate --warmup 30 --frames 300 \
      --json "$out/profile_${arm}_$block.json"
  done
done
bash "$L/cpu.sh" score_metal.py "$PWD/$out"
```

Use sorted frame 285 of 300, then the median of three exclusive blocks per arm. Pose spans measure and sculpt. Full frame includes recomputing normals, shadows, skin and resolve. Reject contention, altered shaders within an arm, missing queries or a frozen clock. The local shared policy pauses exclusive jobs.

This is an authored, quasi-static surface model on M01. The local orientation screen cannot certify global collision freedom. D05 contact integration, blind review and Metal parity remain open. CPU replay uses F01’s arithmetic subset, double-precision edge setup and half-float color targets. Device rounding and subpixel coverage may differ.
