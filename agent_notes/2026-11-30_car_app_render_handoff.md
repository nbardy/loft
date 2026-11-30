# Loft render handoff · 30 November 2026

**Verified on `rework/v3-vir`, HEAD `3803b544`.** All five PBR shaders below are working-tree edits. Their SHA-256 hashes match the M4 replay manifest. Naga 30.0.1 validated each WGSL module and emitted MSL 2.4 with `--validate 7 --metal-version 2.4`, without diagnostics. [Replay manifest](/tmp/v86_hero_ready/loft-shaders.sha256)

`RUSTC_WRAPPER="" ~/.local/bin/agent-build --light cargo test --locked --offline -p loft-passes` passed **101 tests, 0 failed, 0 ignored** with the checkout's pinned Rust toolchain.

| Working-tree shaders in `stdlib/render/` | Contract to preserve |
|---|---|
| `pbr_reflect_resolve.wgsl` · BUG-001 | `world_at` rebuilds lit positions from the eye plus a jitter-corrected ray scaled by inverse homogeneous W. Sky uses `view_ray_dir`. Both guard the standard perspective case and retain a generic projection fallback. |
| `pbr_gbuffer.wgsl`, `pbr_shadow_csm.wgsl` · BUG-002 | `albedo_texel` and `shadow_alpha` compute continuous LOD from the longer screen-axis UV derivative in texels. Both blend adjacent bilinear levels by `fract(lod)`. Color decodes sRGB before interpolation. The masked caster applies its cutoff after filtering alpha. |
| `pbr_glass_forward.wgsl`, `pbr_taa_tonemap.wgsl` | Forward glass already filters normal variance before discard. TAA already clips history in YCoCg. The mirror-edge history and glass intersection changes below remain open. |

## What the M4 replay measured

v8.5 introduced a 128 m X/Z origin and f64 shadow projection. Its 126 m precision check measured shadow-depth error falling from 13.1 mm to 0.43 mm. v8.6 retained the concrete atlas and removed 60 bench/concrete overlaps, 34 pier/lintel overlaps and 64 duplicate bridge pairs. [v8.5 render invariants, §3.7](/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/docs/render_quality_invariants.md) · [Overlap counts](/tmp/v86_hero_ready/overlaps.json)

On v8.6 Shot 3, frames 270–302 yielded 31 registered triples. Side, front and three seam means all had **zero reversals above 4** on the 8-bit luma scale. Side peaked at **0.012**, front at **0.166**. A coherent 2×2 front-edge patch returned by five levels at frame 276. Two pixels inside the faces, side/front peaks were 0/1. [Shot 3 score](/tmp/v86-work.WNLmLJ/pilot-score-inset.log)

In 40-frame 1080p Ultra replays, fixed car/cockpit regions recorded **9 Chase, 30 Orbit and 0 Cockpit** returns. Traffic, silhouettes and parallax cross those regions. A claim of zero car-body flicker across cameras needs registration to the moving body. The app's audit at `8ac6d589:projects/loft_race_app/docs/FLICKER_ENGINE_AUDIT.md` distinguishes this M4 replay from the older upload investigation. [Chase](/tmp/v86_hero_ready/scan-chase/summary.json) · [Orbit](/tmp/v86_hero_ready/scan-orbit/summary.json) · [Cockpit](/tmp/v86_hero_ready/scan-cockpit/summary.json)

## Sector-crossing contract · BUG-003 open

For a fixed surface point, let `O = 128 m × sector_xz` and `p = v.world.xz = absolute_xz − O`. On a rebase by Δ, the host supplies `O′ = O + Δ` and geometry supplies `p′ = p − Δ`. Every material octave must see the same lattice cell **and** fraction in both frames. Use a stable material coordinate equivalent to `p + O` before scale, rotation or offset. A split integer-cell and fractional phase per octave also works at large coordinates. Keep X/Z footprint derivatives in local metres, before divergent branches. Road (flag 1, including wetness and aggregate), grass (8) and foliage (16, including its Y-dependent offset) all need this contract. Today a +128 m origin step in X moves the coarse road input by −17.92 noise cells.

**Acceptance.** Freeze camera, object and jitter, force adjacent positive and negative X/Z sectors, and compare the same interior samples in pre-lighting albedo, normal, roughness and coat within attachment precision. Pair each previous model with the VP for its origin. Check zero stationary motion, then check shadow registration, mirrors and overlay depth through a moving crossing. A history reset alone leaves the phase jump visible.

## Open integration work

| Item | Required change and check |
|---|---|
| PR-1 · TAA | Use depth-gated five-tap Catmull–Rom, native half packing, center-pixel motion and expected depth. Reproject sky with the guarded BUG-001 ray contract. Make glass-edge damping speed-dependent so a stationary mirror rim can retain 0.92 history weight (currently 0.138 at full damping and valid history). Compare jitter-on/off mirror rims and grilles at 1080p. |
| PR-2 · reflections | Depth-gate and luma-clamp the glass bounce. Match the active SSR hit to each lobe and fade marginal hits. In opt-in RT preserve upsample confidence and use coat-aware denoising. Audit forward glass and native RT separately for eye-translated XYZ reconstruction. |
| PR-3 · HDR and overlays | Expose scene-linear FP16 via frame bit `0x400`. Schedule clouds, forest and fence before TAA with matching jitter, scene depth, coverage and motion/history. Apply the display transform once after resolve. Inspect fence/steel edges with pre-TAA depth, primitive ID, UV/LOD, visibility and velocity. |
| PR-4 · probes | Frame bit `0x800` enables local probes. Keep probe bounds, centers and shaded points in the same rebased frame. Select bindings per pass because the proposed group 1 slots 1/2 already hold draws/vertices in forward glass. Check the combined schedule with probes on and off. |
| PR-5 · materials | Move the app's temporary paint/taillight tags off draw bits 32/64 before enabling NRMA/anisotropy. Replace the spec's rounded LOD in `material_texel` with both UV derivatives and the BUG-002 mip blend. Treat NRMA channels as linear data. Sweep LOD 3.5 in both directions. |
| Reversed-Z | The IR supports `ReverseOneToZero`. Internal depth targets still select `Less`. Wire camera projection, clear 0 and `Greater` through internal scene depth. Audit sky sentinels, Hi-Z reduction/culling, SSR, glass, TAA disocclusion and depth resolves together. Keep the shadow atlas convention explicit. Check near/far occlusion and the sector gate independently. |
| glTF JPEG | The PBR loader in `extras/loft-gltf/src/pbr.rs` sends every referenced image to `decode_png`. Add JPEG dispatch at decode time and feed RGBA8 with opaque alpha into the existing mip packer. Exercise an embedded JPEG GLB alongside the existing PNG path. |

Apply the proposals by symbol on top of the verified shaders. Before retiring an app-side path, the cleanup plan calls for the nine targeted flicker gates, a 600-frame 32×32 tile audit and side-by-side inspection. [PR spec at app revision d8ff1991](/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/docs/loft_v0_10_1_sim_clarity_pr_spec.md) · [Unification plan](/Users/nicholasbardy/git/car_self_driving/projects/loft_race_app/docs/loft_unification_cleanup_plan.md)
