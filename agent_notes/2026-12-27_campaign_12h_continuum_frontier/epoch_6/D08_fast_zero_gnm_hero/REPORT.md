# D08 · Analytic portrait

[Scene](d08_fast_zero_gnm_hero.loft) · [Plate](bare_dressed_cinema.webp) · [Parity](hit_parity.json) · [Metrics](metrics_d08.json) · [Timing](timing_breakdown.json)

**Metal timing and campaign review remain open.** The 3,280 × 3,712 plate contains eight native 1024² views. Naga translated the authored WGSL to Metal source, which Clang replayed on the CPU. No Metal frame or timing was taken here. The [Epoch 5 audit](../../epoch_5/audit/EPOCH5_ADVERSARIAL_VISUAL_AUDIT.md) sampled 12.1–13.0 ms in D06's combined trace. That is historical context only. D08 requires moving p95 ≤6 ms bare and ≤9 ms dressed. Q01 also requires ≤8 ms dressed. The clay target is ≥6.0/10.

## What is measured

Both offline checks passed with 12 deterministic passes, at most six storage bindings including parameters, no workgroup memory and zero forbidden tokens. The schedule allocates 51.57 MiB of tables. All pixel comparisons used uncompressed f32 buffers.

| Control | Result |
|---|---|
| Production vs all forms, 13 poses | 13,631,488 primary rays, 0 changed owners, maximum depth difference 0.004959 mm, maximum normal difference 0.305° |
| Key visibility | 1,916,928 rays, 0 changed blocker classifications, maximum depth difference 0.004944 mm |
| Full rate vs all forms | 0 changed owners, maximum depth difference 0.003479 mm |
| Production vs full rate | 0 changed owners, 0 unresolved samples |
| [Contacts](open_and_sealed.json) | 395,808 rays at seven yaws. 0 exposed ocular surfaces at blink, 0 visible enamel hits at seal. Maximum lid gap 0 mm at 1,002 stations. All seven paths open at 5%, 50% and 100% smile. |
| Frozen D06 | Five poses at full masks match the archived tiled solver. Both matched bare and dressed hit hashes agree with [Q01](../Q01_cinema_vs_fast_portraits/analytic/replay.json). The new sculpt changes 10,091 and 11,954 owner labels respectively against that original. |

At the matched smile, 3,850 tiles used paired solves for 246,400 pixels. The median bracket there was 8 mm. Primary four-lane quadratic evaluations fell from 37,224,248 to **12,089,450** (3.08× fewer), including prefix checks. Direct form evaluations rose from 3,648,273 to 4,349,207. These counters cannot establish GPU speedup. The matched bare and dressed CPU repeats were byte-identical.

## Sculpt review

A separate model reviewer rated the five clay views **6.0/10** for anatomical plausibility on a scale anchored at 5 for a generic mannequin and 8 for a convincing professional life study. Its previous rating was 5.5. This is an informal review. The campaign verdict is pending.

The jaw separates more clearly in profile and the septum joins the upper lip more smoothly. The upper eyelids and inner corners still read thin at three-quarter view. The nostril rims remain regular, the jaw has a narrow underside ridge, and the dressed smile still looks posed.

## Implementation

D06’s 8,192 B head and 45,312 B N01 Rank-12 factors match the pinned hashes. They total **53,504 B (52.25 KiB)**. No mesh or GNM data enters the scene. The presentation triangle only copies the image. Counting the 6,029 B refit block and 923 B lid deformation source as additional sculpt data gives 15,144 B for the head and 60,456 B overall. The size limit is interpreted as the asset budget. Shader programs, working memory and proof materials are separate. The refit changes the posed field, so the archived head and the new sculpt have different silhouettes. Frozen D06 parity is tested separately against Q01's camera and opaque hit hashes.

D06 supplies the six compact anchors, ordered cubic joins, signed pads, opposed aperture graphs, optical surfaces, enamel and seated quadratic strands. D08 inclines the pinna, recesses the concha and joins the tragus to the root. It flattens the nasal tip, extends the lateral wall into the ala and cuts paired nares. Both lid margins share a compact displacement with extrema at ±1/√7 of the half-width. Their interval bounds include those extrema. A second sphere projects 1.07 mm past the globe at the corneal pole. The mouth corners draw upward with the cheek. Broader neck muscle planes meet at a shallow sternal notch. C² describes regular tissue joins and compact windows, excluding contact interfaces and separate materials. Q02 supplies the pinned implicit, corrective, load and resolve modules.

| Stage | Work |
|---|---|
| `tile_depth_bounds` | 16,384 eye tiles and 2,304 key tiles. Bound each quadric in its own metric by the maximum transformed corner offset. Advance only over positive intervals. Cap the far end only at a uniformly negative section clear of the aperture cuts. |
| `primary_hit` | A derivative bound admits smooth interior tiles. Trace alternate columns and transfer a tangent prediction to the neighbor, correcting against its own analytic field. Other pixels use full-rate interval checks. On curved tiles, a proposed root needs an empty prefix and negative back sample. Eye and mouth cuts and nasal recesses use ordered isolation. Store depth, octahedral normal, owner and material coordinate in 16 B. |
| `key_shadow` | A separate 384² tiled key map includes the tissue and dressed collar. Skin shading uses receiver-plane filtering. Separate strand and enamel shadows are omitted. |
| `shade_skin` | One visible hit. Screen-space depth taps estimate local occlusion. There is no field tracing here. |
| `groom_pass` | Active only for finished views with hair enabled. Reject bundles by tile, then each projected quadratic hull, including sky pixels. Bare resolve bypasses the groom output. |

## Reproduction

Run from the Loft root with `naga`, Apple Clang and the lab CLI available. `cpu.sh` accepts `D08_PYTHON` pointing to a uv environment’s interpreter with NumPy and Pillow.

```bash
D=out/campaign_12h_continuum_frontier/epoch_6/D08_fast_zero_gnm_hero
S="$D/d08_fast_zero_gnm_hero.loft"
target/lab/loft wgsl-check --forbid-holes --json "$D"/stdlib/*/*.wgsl "$D/d08_fast_zero_gnm_hero.wgsl"
target/lab/loft check --offline --json "$S"
bash "$D/cpu.sh" verify.py
```

### Metal orchestrator only

```bash
export WGPU_BACKEND=metal PATH="$HOME/.local/bin:$PATH"
D=out/campaign_12h_continuum_frontier/epoch_6/D08_fast_zero_gnm_hero
bash "$D/metal.sh" stills
bash "$D/metal.sh" timing
```

[metal.sh](metal.sh) records the exact commands and source hashes in a fresh `metal.*` directory. Stills include the eight plate views and lossless repeated Q01 poses. The run directory receives a separate timing score. Timing alternates both hair settings for three independent blocks. One complete pair uses the following commands.

```bash
S="$D/d08_fast_zero_gnm_hero.loft"
O=$(mktemp -d "$D/metal.XXXXXX")
for hair in 0 1; do
  stem="$O/hair_${hair}_1"
  tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$stem.host.json" -- \
    target/lab/loft profile "$S" --size 1024x1024 --precision f32 --variant det-only \
    --timestamps immediate --warmup 30 --frames 300 --json "$stem.json" \
    --set clay=0 --set expr=-1 --set hair_on="$hair" --set turn=0 --set yaw=0
done
```

[timing.py](timing.py) scores rank 285 of 300 earliest-start to latest-end spans, then the median of three clean blocks per arm. Require a moving 60 Hz clock, complete stamps, unchanged hashes, both contention flags false, no overlapping PIDs and both control medians in (0, 1.10] ms. Per-pass spans may overlap.
