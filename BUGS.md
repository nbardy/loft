# Bug tracker — Loft (`v3-vir-integrate`)

Add each new entry at the top.

---

## [3d-rendering] Queue 10 foliage sync broke the lantern smoke scene

Reproduced on 30 November with `target/lab/loft check scenes/queue6_foliage_smoke.loft`. Naga returned E701 for the removed `frond_normal` adapter. The living-leaf panel now uses the same typed leaf surface and direct/IBL evaluators as the golem.

## LOFT-BUG-2026-11-30-003 — procedural materials change phase across a host origin rebase

Open. Confirmed by source inspection on the v8.5 host and the current shared G-buffer. The host subtracts its 128 m sector origin from static model translations. In the G-buffer, flags 1, 8 and 16 feed that translated position to nonperiodic road, grass and leaf noise. A one-sector X change shifts even the coarse road noise input by 17.92 lattice units. Resetting history preserves geometry but cannot preserve the material phase. A stable material coordinate or explicit sector offset is needed. To close, hold a world point and camera fixed while forcing two adjacent origins, then compare pre-lighting albedo and normals. The separate PR-1 TAA proposal remains open on the inspected snapshot (four bilinear history taps, closest-depth velocity dilation, unconditional glass damping).

## LOFT-BUG-2026-11-30-002 — packed materials jump between adjacent mips

Loft verification on 30 November 2026 at `3803b544` plus working edits passed all 101 `loft-passes` tests (0 failed, 0 ignored). All five replay shaders passed Naga 30.0.1 validation and MSL 2.4 translation.

In M4 Metal Shot 3 frames 270–302, the side face peaked at **0.012** 8-bit luma levels with **0** mean reversals above 4. The front peaked at 0.166, and each of the three historical seam regions also recorded zero mean events. [Scoring log](/tmp/v86-work.WNLmLJ/pilot-score-inset.log) · [Loft verification and PR handoff](agent_notes/2026-11-30_car_app_render_handoff.md)

[3d-rendering] Integrated Apple M4 (Metal) replay confirmed on app `f95c5733`, using G-buffer `1469d4dc45b0` and masked shadow `745055e16e2a`. At 1920×1080 Ultra, Chase / Orbit / Cockpit each completed 40 frames. The primary Shot 3 side and front surface means returned zero >4-luma events across 31 registered triples. One front bench-edge 2×2 patch returned by five levels. Two pixels inside each face, coherent 2×2 peaks were 0 / 1 on side / front. A matched exclusive M4 Metal run at 1920×1080 Ultra measured 18.040 ms/frame with continuous trilinear mips and 17.529 ms/frame with rounded mip selection, a median increase of 0.511 ms (2.9%). Each arm had three repeats of 72 warmed Chase frames with four cars, timing completed simulation and rendering before PNG output. Continuous repeats were 20.268, 17.118 and 18.040 ms. Rounded repeats were 17.560, 17.529 and 17.383 ms. The same release binary loaded the same frozen Loft shaders except for the two sampler replacements. The heavy and exclusive GPU slots were held throughout. Individual timings overlap. [Per-arm logs and load record](/tmp/v86_hero_ready/verification/)

The 600-frame downstream master passed all nine v8.5 video region gates, including the 126 m bridge. Unobstructed stand frames 270–340 had zero side and front mean and inset 2 × 2 reversals above four luma levels on raw and decoded frames. The decoded front boundary had four events. Car traffic occluded the side at frames 360–361. [Raw Metal proof](/tmp/v86_hero_ready/metal_bleacher_verified.png) · [Decoded surface results](/tmp/v86_hero_ready/shot3-encoded-visible/summary.json)

The material sampler rounded log2 of the footprint and bilinearly sampled a single packed mip. On the VIR paddock atlas at UV (0.79286,0.61753), crossing LOD 3.5 switches linear luma by 0.2350. G-buffer and masked caster sampling now blend adjacent levels using the two screen-axis UV derivatives in texels. The same ±0.0001 LOD change produces a predicted 0.0000470 luma change. Fractional LOD may double packed texel reads.

Downstream BUG-2026-11-30-002 also isolated actual coplanar tier ends on VIR. Both cascades were already grid-snapped; the visible shot-3 end is backlit and bypasses the direct shadow function. The runner uses forward D32; the split receiver has a fixed residual bias plus a per-tap plane gradient. Deferred integration work covers partially overlapping rail steel, depth-consistent temporal overlays, forward-glass/native-RT reconstruction and stable world-space material coordinates across rebases. See the app's `projects/loft_race_app/docs/FLICKER_ENGINE_AUDIT.md` for the measured evidence and review criteria.

## LOFT-BUG-2026-11-30-001: `pbr_reflect_resolve.wgsl` world reconstruction loses f32 precision far from the origin

- **Tags:** `[3d-rendering, f32-precision, pbr-reflect-resolve]`
- **Status:** fixed (working tree `stdlib/render/pbr_reflect_resolve.wgsl`); naga `Validation successful`; tested on Metal through `loft_race_app`.
- **Downstream report:** `car_self_driving/BUGS.md` → `BUG-2026-11-30-001` (VIR hero-video flicker).

### Symptom

Hosts whose camera sits far from the world origin saw whole surfaces flicker in and out of sun shadow from frame to frame, along with sky shimmer. The case found was `loft_race_app` on VIR: the eye is about 1 km from the origin and `near` was 0.08 m. Any scene whose eye is large relative to `near` is affected.

### Root cause

`world_at(uv, z)` and `resolve()` computed `inv_view_proj * vec4(ndc, z, 1)` and then `xyz / w`. For a perspective camera at `eye`, the inverse carries `eye / near`-sized terms: with eye ≈ 925 m and near 0.08 m these are ±11562. They cancel almost completely in f32, so the rebuilt world position of a stationary surface jitters 15–90 mm per frame when the camera moves by millimetres. The split-cascade CSM path uses a depth bias of about 10 mm (`bias = 0.000004`) and no normal offset, so `sun_visibility` flipped sign. Sky rays built from `world_at(uv, 0.9999) - eye` jittered by 0.3–1.3 px for the same reason.

### Fix

`world_at` and the new `view_ray_dir` detect a standard perspective `view_proj` (`fwd = view_proj row 3`, with `inv[0].w == inv[1].w == 0` and `|fwd| = 1`, and the eye consistent with `vp[3].w`). They then rebuild positions relative to the camera:

```
ray = inv[0].xyz * (ndc.x - jx) + inv[1].xyz * (ndc.y - jy) + fwd
hw  = z * inv[2].w + inv[3].w
p   = eye + ray / hw
```

The TAA jitter terms `jx` and `jy` are recovered from `view_proj`. Every term is small and well conditioned, and the ABI is unchanged. For any other projection the code falls back to the generic inverse. `resolve()`, the sky branch and `rt_reflect_trace` now call these helpers. In a numpy f32 replica at VIR, maximum error fell from 16.6 to 3.4 mm at 8.6 m and from 86.7 to 29.8 mm at 80 m (near 0.08 m). With near 0.45 m it is below 3 mm out to 35 m.

### Guidance

Never rebuild lit-pixel world positions or view rays straight from an eye-translated `inv_view_proj` in f32. Use positions relative to the camera, or pass an eye-free inverse.
