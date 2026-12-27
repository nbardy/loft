# R05 · Four briefs, one portrait shader

[Proof plate](r05_hero_brief_compiler_proof.webp) · [Loft](r05_hero_brief_compiler.loft) · [WGSL](r05_hero_brief_compiler.wgsl) · [Compiler](r05_compile_brief.py) · [Authoring](AUTHORING.md) · [Metrics](metrics_r05.json)

**CPU replay passed. Metal and the 7.5/10 visual target are unscored.** The 28 views use the actual shader arithmetic lowered to f32 on one CPU core, software rasterization and half-float color attachments. Device subpixel coverage, restore and ≤12 ms p95 at 1024² and 1536×1024 require Metal. No GPU work ran here.

| Slot and complete source | UTF-8 | 1024² | 1536×1024 |
|---|---:|---|---|
| [0 · Sitter, 48](brief_human_mature.json) | 1,853 B | [Neutral](proof/rest0.webp) · [Smile](proof/load0.webp) | [Tungsten](proof/wide0.webp) |
| [1 · Silvan scout](brief_silvan_scout.json) | 1,910 B | [Neutral](proof/rest1.webp) · [Smile](proof/load1.webp) | [Canopy](proof/wide1.webp) |
| [2 · Tusked warlord](brief_tusked_orc.json) | 1,798 B | [Neutral](proof/rest2.webp) · [Snarl](proof/load2.webp) | [Torchlight](proof/wide2.webp) |
| [3 · Elder sibling, 74](brief_elder_sibling.json) | 1,852 B | [Neutral](proof/rest3.webp) · [Smile](proof/load3.webp) | [Doorway](proof/wide3.webp) |

Set `brief=0..3`, `expr=0..1`, `seed=0..1` and `yaw=-55..55` degrees. The authored seed is 0.5. A negative seed exposes the bare sculpt under a common key. At 1.2 s the eyes close. Age is compiled. The sibling changes only lines 5, 6, 8 and 12–14 of slot 0. Both keep their underlying bone measurements, pigmentation, cut of shirt and doorway.

## Evidence

- **0 B private inputs.** The [closed schema](brief.schema.json) accepts a valid source padded to 4,095 B. All 11 negative tests failed as intended, including 4,096 B, a private mesh, duplicate key and stale socket. The WGSL has zero species or preset names. Its SHA-256 is `cc2bc32a0d1718091f40ae3faba8daaf934324e9e57f22ec158a1f33a6ead725`.
- **Exact restore.** One persistent process switched 0 → 1 → 2 → 3 → 0 at time zero. The [original](proof/rest0.png) and [restore](proof/restore.png) differed in **0 of 4,194,304 RGBA8 bytes** before WebP encoding. Regenerating all six [tables](tables/manifest.json) changed **0 of 126,495,044 bytes**, including padding.
- A separate agent wrote a [1,599 B courier](control/courier.json) from the authoring materials. Replacing the first source and rebuilding changed [3,114,818 RGBA bytes](proof/courier.webp). Recompiling the original cast and starting another replay restored [every table and RGBA byte](control/result.json). A separate outfit and world swap retained slot 0 anatomy and matched slot 1 stage bytes.
- Each face has **296 3D lashes**. Open neutrals expose ≥1,835 globe and ≥360 wet-film pixels before fibers. All four full blinks expose zero of either. The [scout’s ears](proof/profile.webp) extend 35.000° from vertical toward the back. Across linear expression 0–1, 5,307,354 swept band/skin triangle pairs per tusk certify **zero lip crossings** on the exported poses. Conservative axis gaps are 0.317 and 0.276 mm.
- [WGSL validation](wgsl.json) with `--forbid-holes` and [offline Loft validation](offline.json) passed. All 13 passes are deterministic. Peak reported storage is 4 buffers per stage with 0 B shared memory. The dedicated Fiber target is rgba16f. Reversing 3,050,373 multi-event lists left their resolved values unchanged. Peak bucket use was 5,010/8,192 with zero overflows.

## Scope and cost

R04 supplies the set operators. E06 supplies the seated portrait and wardrobe foundation, C05 the tissue and age charts, V03 the ear and eye methods and M05 the neck paths. R05 maps numeric proportions onto that shared surface, fits dental openings, binds lashes through closure, combines swept, coiled and braided hair with axial cells, and depth-filters a separately lit 3D set. The four records carry their own geometry, material values and draw ranges.

The compiler reads 66,586,889 B of common data including [GNM-derived anatomy](../../../character-weights/GNM-LICENSE.txt). Four records took 18.00 CPU seconds with 908,279,808 B process peak RSS. Offline table allocation is 189.23 MiB. A live slot change needs no recompilation. The [five seed samples](frozen_views.json) change 154,281–157,539 pixels between neighbors in a fixed 478 × 550 face crop. The visible family differences are subtle.

The scout’s loose locks still separate into ribbons. At [oblique yaw](proof/turn.webp) the exposed canine bases look straight. Hair contact checks cover guide centerlines at the two expression endpoints. The mixed fiber tail and one mean depth per volume sample approximate deep crossings. These are head-and-shoulder rigs.

Run `bash verify.sh` in this directory for the full CPU evidence, then `bash cpu.sh control/probe.py` for the separate source replacement. Both use the one-core light gate.

## Metal orchestrator

From the repository root, the scripts below create fresh evidence directories inside R05. Capture records all frozen poses twice, including the same-clock restore and four wides. Each capture starts a fresh Loft process. Its plate uses the device PNGs. Profile runs the eight dressed poses at both resolutions three times. It rejects mismatched ordered pass hashes, incomplete clocks, contention and non-M4 adapters. Each block needs 300 frames after 30 warmups and rank 285 at or below 12 ms. The current shared host policy disables exclusive timing. Run the profile in an exclusive window.

```bash
D=out/campaign_12h_continuum_frontier/epoch_5/R05_hero_brief_compiler
bash "$D/metal.sh" capture
bash "$D/metal.sh" profile
```

For a single 1024² close-up the expanded commands are

```bash
cd out/campaign_12h_continuum_frontier/epoch_5/R05_hero_brief_compiler
export PATH="$HOME/.local/bin:$PATH" WGPU_BACKEND=metal TMPDIR="$PWD/.cache"
mkdir -p metal "$TMPDIR"
out=$(mktemp -d "$PWD/metal/example.XXXXXX")
lock=../../../../tools/gpu_lock.sh
loft=(env HOME="$out" XDG_CACHE_HOME="$TMPDIR" ../../../../target/lab/loft)
scene=(r05_hero_brief_compiler.loft --size 1024x1024 --precision f32 --variant det-only)
"$lock" --gpu-share --cpu-cores 1 -- "${loft[@]}" render "${scene[@]}" --time 0 \
  --live brief=2 --live expr=1 --live seed=0.5 --live yaw=12 --out "$out/load2.png"
"$lock" --zero-contention --cpu-cores 1 --timing-json "$out/shot.lock.json" -- \
  "${loft[@]}" profile "${scene[@]}" --timestamps immediate --warmup 30 --frames 300 \
  --set brief=2 --set expr=1 --set seed=0.5 --set yaw=12 --json "$out/shot.json"
```
