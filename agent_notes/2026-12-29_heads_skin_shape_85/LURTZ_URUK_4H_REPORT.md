# Lurtz | Cycle 4 portrait

**Offline checks passed. RTX certification is open.** The complete deterministic f32 bundle compresses to **500,377 bytes** (488.65 KiB). The four hero tables account for **358,388 bytes** when compressed separately. Both measurements use zlib level 9. The budget is 512,000 bytes.

## Render evidence

Each timing is the 95th percentile of 60 GPU frames after 30 warmup frames at 1024 × 1024, Vulkan, f32, deterministic variant, time zero. Both historical runs report no contention. I checked the original profiles and decoded both lossless images for every completed pair.

| Cycle and gallery | Reported adapter | Front | 45° | Profile | Exact RGBA pairs |
| --- | --- | ---: | ---: | ---: | ---: |
| [C1 anatomy](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/plates/lurtz_c1_anatomy_gallery.png) · [receipt](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/spurts/lurtz_c1_anatomy/spurt_receipt.json) | RTX 4080 SUPER | 1.013 ms | 0.955 ms | 0.851 ms | 12/12 |
| [C2 hide and paint](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/plates/lurtz_c2_hide_paint_gallery.png) · [receipt](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/spurts/lurtz_c2_hide_paint/spurt_receipt.json) | RTX 4080 | 1.219 ms | 1.227 ms | 0.962 ms | 12/12 |
| [C3 gallery path](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/plates/lurtz_c3_lips_dreads_gallery.png) · [failed receipt](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/spurts/lurtz_c3_lips_dreads/spurt_receipt.json) | No device | — | — | — | No jobs |
| [C4 gallery destination](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/plates/lurtz_c4_final_cert_gallery.png) | Offline | — | — | — | Pending |

The C3 and C4 gallery files are absent. All six C3 offers failed before rendering. The [C3 critique](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/logs/lurtz_4h_vision_c3.md) used C2 images and a C3 code review. C4 had no network access and ran no GPU work. Its appearance, native detail, frame equality and **p95 below 10.0 ms on the 4080 SUPER** remain unmeasured.

## What changed

- **Anatomy.** Removed 434 faces around the two old nasal folds. Each replacement follows a 48-point welded seam, rolls over a 1.5 mm edge and recedes through four rings to a closed lining. The rim fit accounts for the posed lift, which eliminated an extra visible sliver at 45°. Clay uses no nasal darkening. The brow now compresses before globe clearance and the jaw tapers toward the chin.
- **[Daylight 00:06](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/refs/08_lurtz_uruk_hai/hero_frames/01_daylight_front_clean_00m06s.png).** A wider sky reflection favors the eye on screen right. A narrow warm rim picks out 18 large locks among 64, with 512 lifted tufts. Broader bruises and trapped ash break up the cheek sheen.
- **[Firelight 00:55](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/refs/08_lurtz_uruk_hai/hero_frames/04_firelight_whitehand_00m55s.png).** Low fire falls off above the sockets. Cooler overhead light reaches a thinner chalk palm. Interrupted fractures, separated cheek marks and a short outside impression preserve the hand shape.
- **[Forest 01:52](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/refs/08_lurtz_uruk_hai/hero_frames/07_forest_front_01m52s.png).** Reduced canopy and edge intensity. Penumbrae can reach 9 mm with 16 taps beyond 3.6 mm. Overlapping shoulder plates, a stitched welt and a diagonal leather strap cast shadows onto the dark gorget.
- **[Mouth 05:36](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/refs/08_lurtz_uruk_hai/hero_frames/16_knife_lick_lips_05m36s.png).** Unequal corner compression narrows the snarl. Gingiva covers one canine root, one lower incisor is broken and enamel receives less fill. A 16-segment saliva filament follows two wet lip vertices and shares the depth-tested flyaway pass.

## Engineering checks

| Check | Result |
| --- | --- |
| Packed geometry | 18,203 vertices, 18,044 quads. Reordering preserved all oriented faces, attributes, incident lists and both lip anchors. Two bakes reproduced the four tables and manifest byte for byte. |
| Nasal geometry | 210/210 CPU cross-sections showed one continuous interior span. The probe projected the subdivided local cage at five snarl settings, seven views and three offsets per nostril. It sampled every 0.04 mm without lighting. |
| Loft validation | 31 WGSL modules passed `wgsl-check --forbid-holes`, including the earlier material variants. The offline f32 check reported 13/13 deterministic passes and zero diagnostics. The linked bundle peaks at six storage buffers including scene parameters. |
| Isolation | Zero WGSL specialization keywords, PNG texture inputs, Rust changes or edits under `scenes/head_hero_v2/`. The existing GNM bake, spectral skin, wet eye, lens, LTC lighting and curve coverage code remain shared. |
| Capture plan | Both runners expanded 17 repeat pairs offline. Ten 1024² shots include profiles. Seven 4096² pairs cover the frontal portrait, lips and teeth, eye, hide, palm print, locks and armor. Inspect the full files at 1:1. Gallery thumbnails discard fine detail. |

[Scene](../../scenes/lurtz_hero/main.loft) · [Table and manifest generator](../../scenes/lurtz_hero/generate_lurtz_manifest.py) · [Checked-in RTX runner](../../tests/heads_wave1_fixtures/spurt_rtx_runner.py). The C4 fixture checks the three daylight poses, output dimensions, transfer hashes, exact RGBA repeats, adapter, contention, frame count and timing threshold. The compressed build is a generated output at `out/lurtz_hero/lurtz.loftb.zlib`.

## Reusable modules introduced across the four cycles

| Cycle | Modules | Use |
| --- | --- | --- |
| 1 | [uruk_anatomy](../../stdlib/character/uruk_anatomy.wgsl), [snarl](../../stdlib/character/snarl.wgsl), [iron_gorget](../../stdlib/materials/iron_gorget.wgsl) | Pose, dental arch and armor shell |
| 1 | [leathery_hide](../../stdlib/skin/leathery_hide.wgsl), [ash_hand](../../stdlib/materials/ash_hand.wgsl), [matted_locks](../../stdlib/groom/matted_locks.wgsl) | Earlier lightweight surface and groom variants |
| 2 | [hide_4k_micro](../../stdlib/skin/hide_4k_micro.wgsl), [war_paint_clay](../../stdlib/materials/war_paint_clay.wgsl) | Filtered relief, bruising, sweat, rubbed and fractured clay |
| 3 | [uruk_oral_lips](../../stdlib/character/uruk_oral_lips.wgsl), [matted_dreadlocks](../../stdlib/groom/matted_dreadlocks.wgsl) | Wet tissue, individual teeth, swept locks and frizz |
| 4 | [gorget_plates](../../stdlib/materials/gorget_plates.wgsl) | Optional layered steel and stitched leather over the shell |
