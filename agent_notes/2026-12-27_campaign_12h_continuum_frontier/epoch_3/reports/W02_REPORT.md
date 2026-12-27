# W02 · Mech deck

[Proof plate](w02_mech_deck_proof.webp) · [Full frame](cpu_hero.webp) · [Loft](w02_mech_deck.loft) · [WGSL](w02_mech_deck.wgsl) · [Metrics](metrics_w02.json)

**Metal p95 is unmeasured.** The target is a moving 1536 × 1024 frame at ≤12 ms on Apple M4. All images and ray counts here come from CPU replay of the packed scene. No GPU commands ran in this lane.

## Shot cues

The clock advances the 4.4 s cycle. At time zero, the defaults show the glove crossing the service light. The pilot turns and reaches between two authored mesh poses. The foot moves down 250 mm and forward 120 mm, then holds its deck position from phase .279 through .817. The exposed rod shortens from 394 to 244 mm with at least 106 mm insertion.

| Frame | louver | phase | truck | unified |
|---|---:|---:|---:|---:|
| [Lift](cpu_lift.webp) | 1 | 0 | 0 | 1 |
| [Planted, arm clear](cpu_clear.webp) | 1 | .29 | 0 | 1 |
| [Entering](cpu_edge.webp) | 1 | .431 | 0 | 1 |
| [Crossing](cpu_hero.webp) | 1 | .5 | 0 | 1 |
| [Sealed](cpu_sealed.webp) | 0 | .5 | 0 | 1 |
| [Partly open](cpu_partial.webp) | .8 | .5 | 0 | 1 |
| [Truck](cpu_truck.webp) · [sealed](cpu_sealed_truck.webp) | 1 or 0 | .5 | 60 | 1 |
| [Control](cpu_control.webp) | 1 | .5 | 0 | 0 |

The live louver control independently selects 16 angles from 0° through 61°. The seven staggered vanes overlap along the incoming direction through state 6. Light first passes at state 7. The 60° camera arc rises and pulls back. The control projects the same transmitted aperture onto the scene, excludes the mesh from the light maps and disables the shared return and floor reflection. Eye depth and signed owner hashes match the hero exactly.

## What the CPU saw

- The amber light's central ray moved from the plate at 2.130 m to the glove at 1.063 m. Visible foot pixels shadowed by mesh rose from 0 to 2,869 to 5,964 across the three planted poses. The crossing also shadowed 17,917 wall pixels. Both counts fall to zero in the control.
- **0 of 262,144** parallel rays passed the closed bank. Both sealed views had zero exterior pixels. At full travel 133,237 rays passed. The hero had 7,796 light-facing mech pixels in daylight, 1,508 in the pilot's shoulder-height band and 77 on the visor rim. The turned visor exposes a wider patch in the clear pose. The truck hides the lit rim.
- Both segments of the warm return were open at 1,474 underside samples and 5,026 grate samples. The floor reflected the mesh at 13,810 samples. Counts measure visibility, not energy.
- **0 wrong owners in 772 samples** against all triangles and programs on three 193-pixel eye lines through the reach and one through the lamp. The lamp line contained 141 mesh and 52 solid hits.

## Implementation and limits

W01 supplies the raster depth ceiling, signed owner, 8 × 8 tile lists and threaded BVH overflow path. The builder checks all 118 D03 programs against the original binary, retains the winglets and beveled housing, and fits a wider hinged cartridge. W02 adds flat-ended cylinders, translating assemblies, oblique daylight, an amber spot, one diffuse wall return and a mirrored view of the deck. Both shafts stop at the nearest camera and light events.

The packed inputs contain 609 analytic solids and 30,856 pilot triangles in 1,868,784 bytes. The Loft core is unchanged. [WGSL validation](wgsl.json) and [offline validation](offline.json) passed with 9/9 deterministic passes, at most 5 storage buffers including live parameters, 0 B workgroup memory and no diagnostics. Tables occupy 22.88 MiB and raster attachments 25.31 MiB before driver overhead.

The CPU uses Naga arithmetic and a software triangle raster. Device edge rules, moving highlights and temporal stability still need inspection. The shafts use 16 samples per light, the return uses a single wall point, and the filtered 384 × 256 reflection can soften small details. The shot uses its own hand and camera path, so the owner comparison is within W02.

## Reproduce from the checkout root

The CPU script wraps Python in the one-core light gate. It rebuilds the inputs, runs both offline checks and regenerates the plate.

```sh
W=out/campaign_12h_continuum_frontier/epoch_3/W02_mech_deck_world
bash "$W/cpu.sh" proof.py --build
```

## Metal orchestrator only

[metal.sh](metal.sh) captures the shot list and compares two lossless hero files. Its timing mode runs three exclusive blocks with the clock advancing and scores complete timestamp spans.

```sh
W=out/campaign_12h_continuum_frontier/epoch_3/W02_mech_deck_world
bash "$W/metal.sh" capture
bash "$W/metal.sh" timing
```

For one hero capture and one block, use these commands.

```sh
export WGPU_BACKEND=metal PATH="$HOME/.local/bin:$PATH"
W=out/campaign_12h_continuum_frontier/epoch_3/W02_mech_deck_world
mkdir -p "$W/metal"
tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$W/w02_mech_deck.loft" \
  --size 1536x1024 --variant det-only --precision f32 --time 0 \
  --live louver=1 --live phase=.5 --live truck=0 --live unified=1 --out "$W/metal/hero.png"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$W/metal/1.gate.json" -- \
  target/lab/loft profile "$W/w02_mech_deck.loft" --size 1536x1024 --variant det-only \
  --precision f32 --timestamps immediate --warmup 30 --frames 300 --json "$W/metal/1.json"
```

Keep timing free of fixed time overrides. Reject contention, frozen clocks and incomplete timestamps. Take rank 285 of 300 elapsed spans from first GPU start through last end and the median of three clean block p95s. Separate capture processes check repeatability only. Inspect continuous motion and revisit the hero from different camera histories before promotion.
