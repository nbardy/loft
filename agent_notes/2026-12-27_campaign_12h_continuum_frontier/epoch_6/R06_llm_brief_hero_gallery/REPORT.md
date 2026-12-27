# R06 · Six briefs, one portrait shader

[Gallery and bare clay](gallery.webp) · [Hood release](hood_control.webp) · [Side profiles](proof/profile.webp) · [Expressions](proof/load.webp) · [Blinks](proof/blink.webp) · [Scene](r06_llm_brief_hero_gallery.loft)

**CPU replay only.** R06 images use the shared [WGSL](r06_llm_brief_hero_gallery.wgsl) lowered through F01 to one-core f32 arithmetic with half-float targets and software rasterization at 1024². The B07 inset is an archived Metal image. Device coverage, ordered live shader hashes, the 8/10 ms targets and independent visual scores remain open.

| Slot | JSON bytes | Jaw mm | Nose width mm | Defining changes |
|---|---:|---:|---:|---|
| [0 · Mature man](proof/rest0.webp) | [1,853](briefs/0.json) | 130.9 | 47.5 | Coiled crown, close beard, full jaw |
| [1 · Silvan scout](proof/rest1.webp) | [1,910](briefs/1.json) | 101.8 | 41.2 | Tapered chin, raised cheek and outer canthus, swept crown |
| [2 · Orc warlord](proof/rest2.webp) | [1,798](briefs/2.json) | 165.6 | 54.1 | Projecting lower arch, nasal flare, scar and deep brow |
| [3 · Elder, 74](proof/rest3.webp) | [1,852](briefs/3.json) | 121.5 | 45.4 | Hollow cheeks, softened fold, silver crown and beard |
| [4 · River pilot](proof/rest4.webp) | [1,449](briefs/4.json) | 138.4 | 51.6 | Broad nose, sloping eye line, short crop, leather flight collar |
| [5 · Indigo dyer](proof/rest5.webp) | [1,482](briefs/5.json) | 123.3 | 45.8 | Woven opening, stitched binding, two caught copper locks |

R06 retains R05’s [first four documents](briefs/) byte for byte and adds two new ones. It reuses the R04 set operators, C05 tissue and E06 wardrobe, then fits the [head](r06_anatomy.py), [features](r06_features.py) and [groom](r06_groom.py) from numeric fields. Each document supplies the actor, set, lights and wardrobe. The compiler reads **0 B of private assets** and 66,586,889 B of shared data including [GNM anatomy](../../../character-weights/GNM-LICENSE.txt). The [schema](brief.schema.json) and [compiler](compile_brief.py) enforce original UTF-8 length before decoding. A padded 2,047 B source passed. All 16 invalid controls failed, including 2,048 B, duplicate keys and a mesh path. Transferring the scout's wardrobe and environment to slot 0 reproduced the donor set and retained the man's anatomy.

Use `slot=0..5`, `clay=1` for bare geometry and `yaw` in degrees. At rest use `seed=.5`. The family variation is disabled for clay and for the fitted hood. The five-second clock turns ±17°, closes the eyes at 1.2 s and holds the expression at 2.5 s. `wear.hood` gives opening scale and catch height in mm. Scrub `hood=0..1` or use `-1` to pull it back with the clock.

## What the checks establish

- [WGSL without holes](wgsl.json) and [offline Loft](offline.json) pass. All 16 passes are deterministic, with at most 5 storage buffers per stage, 0 B workgroup memory, an rgba16f Fiber target and zero species tokens. One source SHA-256 covers all slots, `ccca001850ac0f147a8b1df711d6203eaf7a0ec7edc3e04b4fbab118fa645728`.
- [Restore](restore.json) switched 0 → 1 → 2 → 3 → 4 → 5 → 0 in one persistent process. Zero changed bytes across 4,194,304 RGBA8 bytes and 16,777,216 linear f32 bytes. A fresh build reproduced all 301,833,108 table bytes. Across 43 views, reversing 3,281,604 multi-event lists preserved every resolved pixel. Peak bucket occupancy was 5,774/12,288 with zero overflow.
- [Measurements](metrics_r06.json) show six unique clay depth maps under one camera and key. All six full blinks exposed zero globe or wet-film pixels before hair. The two tusks retained at least 0.199 mm separation over the linear expression sweep.
- The [hood](hood.py) adapts B07’s moving binding to hold two locks of 24 strands. Different lengths, curl phases, tapered radii and slip times break up the ends. [Swept bounds](hood_sweep.cpp) cover 2,919,320 intervals against the hood, trim and stitches. Zero piercings or unresolved intervals, 0.380 mm maximum root drift and 0.069% maximum length change. The track uses 41 cloth poses and 81 strand poses. The clearance proof covers this prescribed motion. It excludes hair against hair and skin.

## Rendering cost

[Lighting](lighting.json) pins E08's SH9 evaluator, shadowed rim, dual-lobe skin and reduced Marschner hair response. The [bake](bake.cpp) traced 57,444,672 cosine rays over two expression stops for 3–40 mm occlusion and one diffuse bounce. Transfer between stops and during hood motion is approximate. Live key and rim hair fields use 64 slices over 336 mm. The nearest three fiber events are sorted individually. Deeper contributions share a mixed tail. In the full-size scout, some nape sections still separate into clumps. The exposed bases of the tusks look angular in profile.

[Costs](costs.json) compare the same four documents at +13°. On the man, R05 had 1,091,524 depth wins. Of 1,094,373 R06 depth wins, 515,237 pixels remained visible and **456,829 needed material evaluation**. This saved 637,544 evaluations versus shading every depth win on the same R06 geometry. The visibility pass packs a triangle ID in two ten-bit pieces plus barycentrics, then shades once per visible pixel unless fiber coverage is complete. All four sets retain their original bytes. Each groom has at least as many strand segments and axial cells as its R05 counterpart. These CPU counts cannot predict early depth rejection or latency on Metal. The archived R05 man profile was contended at 12.76 ms p50 and 17.01 ms p95. Declared transient buffers and targets total 170,897,012 B, excluding driver overhead.

## Reproduction

From the checkout root, `bash out/campaign_12h_continuum_frontier/epoch_6/R06_llm_brief_hero_gallery/verify.sh rebuild` regenerates the atlas, runs both validators, replays the [frozen views](frozen_views.json) and checks a second build through the one-core light gate. The [CPU wrapper](cpu.sh) uses uv’s installed Python 3.12 and reads cached arm64 packages for NumPy 2.5.5, SciPy 1.18.1 and Pillow 13.0.0. A separate rebuild with these versions reproduced every packed byte.

**Metal orchestrator only** · [Commands](metal.sh) and [scorer](score_metal.py) write fresh receipts under `metal/`. Capture uses separate Loft invocations for each still, repeats the sequence and rebuilds the plates from PNGs. Profile requires an exclusive window, which the current shared host policy disables. It checks the M4, clocks, raw timestamps, ordered hashes, both contention flags and both load controls ≤1.10 ms. Each slot gets three 300-frame blocks after 30 warmups. Take the median of the three rank-285 frame envelopes. Slot 0 must meet 8 ms and every other slot 10 ms.

```bash
D=out/campaign_12h_continuum_frontier/epoch_6/R06_llm_brief_hero_gallery
bash "$D/metal.sh" capture
bash "$D/metal.sh" profile
```

Expanded single-view and single-block examples from the checkout root follow.

```bash
cd out/campaign_12h_continuum_frontier/epoch_6/R06_llm_brief_hero_gallery
export WGPU_BACKEND=metal PATH="$HOME/.local/bin:$PATH" TMPDIR="$PWD/.cache"
mkdir -p metal "$TMPDIR"
o=$(mktemp -d "$PWD/metal/example.XXXXXX")
lock=../../../../tools/gpu_lock.sh
loft=(env HOME="$o" XDG_CACHE_HOME="$TMPDIR" ../../../../target/lab/loft)
scene=(r06_llm_brief_hero_gallery.loft --size 1024x1024 --precision f32 --variant det-only)
"$lock" --gpu-share --cpu-cores 1 -- "${loft[@]}" render "${scene[@]}" --time 0 \
  --live clay=0 --live hood=.35 --live seed=.5 --live slot=5 --live yaw=-14 --out "$o/catch.png"
"$lock" --zero-contention --cpu-cores 1 --timing-json "$o/host.json" -- \
  "${loft[@]}" profile "${scene[@]}" --timestamps immediate --warmup 30 --frames 300 \
  --set clay=0 --set hood=-1 --set seed=.5 --set slot=0 --set yaw=0 --json "$o/man.json"
```
