# Generic glTF 2.0 PBR Host API

Loft loads and renders arbitrary glTF 2.0 / `.glb` PBR assets through four composable, domain-free layers — with zero scene, vehicle, or track hardcoding in `crates/`:

1. **`loft-gltf` (`load_pbr` / `load_pbr_bytes`)** — decodes any `.glb` or `.gltf` scene (meshes, normals/tangents, metallic-roughness + clearcoat/transmission/IOR materials, RGBA8 textures, and scene-graph transforms) into a `PbrScene`.
2. **`loft-gltf::pbr_pack` (`PbrScenePack`)** — packs 1..N `PbrScene`s into GPU-ready storage table rows (`PackedVertex`, `PackedCorner`, `PackedDraw`, and mipmapped `albedo_texels`) with zero `wgpu` dependency.
3. **`stdlib/engines/raster_pbr.loft` + `stdlib/render/pbr_*.wgsl`** — authored, forkable Loft schedule implementing sun shadow depth, deferred G-buffer, sky + SSR resolve, alpha-blended glass, temporal resolve, history save, and ACES tone mapping.
4. **`loft-runner` (`Runner`)** — compiles and executes the schedule on a caller-owned `wgpu::Device` via `Runner::bind_external_buffer` and `Runner::encode_frame`, with zero PBR knowledge in the runner itself.

## GPU Storage Table Contract (`stdlib/engines/raster_pbr.loft`)

| Table | Row Type | Stride | Produced By |
| --- | --- | --- | --- |
| `PbrFrame` | `PbrFrameRow` | 352 B | Host camera / lighting uniform (1 row) |
| `PbrDraws` | `PackedDraw` (`PbrDrawRow`) | 192 B | `PbrScenePack::draws_bytes()` |
| `PbrVertices` | `PackedVertex` (`PbrVertexRow`) | 48 B | `PbrScenePack::vertices_bytes()` |
| `PbrCorners` | `PackedCorner` (`PbrCornerRow`) | 8 B | `PbrScenePack::corners_bytes()` |
| `PbrAlbedoTexels` | `u32` (`PbrTexelRow`) | 4 B | `PbrScenePack::texels_bytes()` |
| `PbrHistory` | `PbrHistoryRow` | 8 B | Managed by `RasterPbr` (`save_history` / `temporal`) |

`PbrScenePack::pack` partitions `corners` into two contiguous ranges:

- **Opaque corners**: `[0 .. pack.opaque_corner_end]` — consumed by `sun_depth` and `geometry` (`vs_pull`), with indirect draw args `[opaque_corner_end, 1, 0, 0]`.
- **Transparent corners**: `[pack.opaque_corner_end .. pack.glass_corner_end]` — consumed by `glass` (`vs_pull`), with indirect draw args `[glass_corner_end - opaque_corner_end, 1, opaque_corner_end, 0]`.

The host writes `[pack.opaque_corner_end, pack.glass_corner_end, history_epoch, frame_flags]` into `PbrFrameRow`'s final `vec4u` (`limits`).

An internal color target first used as an opaque attachment alongside depth starts each frame at zero. Its depth starts at 1. This keeps uncovered normals and motion vectors deterministic at silhouettes. Later draws load the same attachments. This rule leaves host targets, targets first written by compute, blending over previous frames and explicit temporal history alone.

## Loading and Rendering Any `.glb` in a Rust Host

```rust
use loft_gltf::{load_pbr, PbrScenePack};
use loft_runner::{Runner, frame::FrameOptions};
use std::{path::Path, sync::Arc};
use wgpu::util::DeviceExt;

// 1. Load 1..N arbitrary glTF 2.0 / GLB files and pack them into RasterPbr tables.
let scenes = [load_pbr(Path::new("scene.glb"))?, load_pbr(Path::new("prop.glb"))?];
let mut pack = PbrScenePack::pack(&scenes)?;

// Optional: tag shader-specific material flags without hardcoding names in loft-gltf.
pack.set_material_flags(|mat_name| u32::from(mat_name.to_ascii_lowercase().contains("wet")));

// 2. Upload static geometry/texels once, and allocate a COPY_DST buffer for per-frame draws.
let make_storage = |contents: &[u8], extra: wgpu::BufferUsages| -> Arc<wgpu::Buffer> {
    Arc::new(device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
        label: None,
        contents,
        usage: wgpu::BufferUsages::STORAGE | extra,
    }))
};
let vertices_buf = make_storage(&pack.vertices_bytes(), wgpu::BufferUsages::empty());
let corners_buf  = make_storage(&pack.corners_bytes(),  wgpu::BufferUsages::empty());
let texels_buf   = make_storage(&pack.texels_bytes(),   wgpu::BufferUsages::empty());
let draws_buf    = make_storage(&pack.draws_bytes(),    wgpu::BufferUsages::COPY_DST);
let frame_buf    = make_storage(&[0u8; 352],            wgpu::BufferUsages::COPY_DST);

// 3. Load the compiled `stdlib/engines/raster_pbr.loft` bundle and bind buffers by TableId.
let inst = runner.load_bundle(&raster_pbr_bundle)?;
runner.bind_external_buffer(inst, table_ids.frame,    Arc::clone(&frame_buf))?;
runner.bind_external_buffer(inst, table_ids.draws,    Arc::clone(&draws_buf))?;
runner.bind_external_buffer(inst, table_ids.vertices, vertices_buf)?;
runner.bind_external_buffer(inst, table_ids.corners,  corners_buf)?;
runner.bind_external_buffer(inst, table_ids.texels,   texels_buf)?;

// 4. Per-frame update: snapshot prev_model for TAA motion vectors, animate scenes/nodes, upload.
pack.begin_frame();
pack.set_scene_transform(1, world_from_prop);
pack.set_node_transform(1, "Spinner", world_from_spinner);
queue.write_buffer(&draws_buf, 0, &pack.draws_bytes());
queue.write_buffer(&frame_buf, 0, &frame_row_bytes);

let mut encoder = device.create_command_encoder(&Default::default());
runner.encode_frame(inst, &mut encoder, &target_view, time_s, FrameOptions::default())?;
queue.submit([encoder.finish()]);
```

## Native `.glb` Support in `loft still` and `loft view`

Because `PbrScenePack` exposes world bounds (`bounds_min`, `bounds_max`) and zero-config GPU buffers, `loft-cli` can render any `.glb` directly (`loft still asset.glb --out render.png` or `loft view asset.glb`):

1. Load the `.glb` with `loft_gltf::load_pbr` and call `PbrScenePack::pack_single(&scene)`.
2. Auto-frame the camera from `bounds_min` / `bounds_max`:
   - `center = 0.5 * (bounds_min + bounds_max)`
   - `radius = 0.5 * length(bounds_max - bounds_min)`
   - Place the default orbit camera at distance `radius / sin(fov / 2) * 1.25` and fit the `PbrShadowMap` orthographic frustum to `[bounds_min, bounds_max]`.
3. Compile `stdlib/engines/raster_pbr.loft` once (or embed its `.loftb`), bind the packed buffers + indirect corner counts via `Runner::bind_external_buffer`, and run the normal `loft still` / `loft view` frame loop.

No custom pipelines, shaders, or scene-specific code are needed in `loft-cli`.

## Shrinking Domain Consumers (e.g., `tools/loft-vir`)

Previously, `tools/loft-vir` was an 841-line standalone `wgpu` renderer (`src/main.rs`, `src/renderer.rs`, `src/track.rs`) that manually created render targets, pipelines, bind groups, mip chains, and draw passes.

With `PbrScenePack` + `stdlib/engines/raster_pbr.loft` + `loft-runner`, a domain tool becomes a thin ~120-line host:

- **Shared generic Loft stack (0 lines in the tool)**: GLB decoding, mipmap generation, opaque/glass partitioning, GPU targets, pipelines, shadow/G-buffer/resolve/glass/TAA/tonemap passes, and readback.
- **Thin consumer (~120 lines)**: CLI flags, camera/trace pose evaluation, one call to `PbrScenePack::pack(&[track_scene, subject_scene])`, one call to `pack.set_material_flags(...)`, per-frame `pack.begin_frame()` + `set_scene_transform` / `set_node_transform` for articulated nodes, and `Runner::encode_frame`.

## Supplying filtered material maps

An authored frame pass can read a texture already on the host GPU. This example shares
one linear sampler across all the layers and mip levels of a periodic material.

```loft
schedule Display {
    texture(Materials)
    sampler(Tile, address: repeat)
    pass display reads [Materials, Tile] writes [Swapchain] {
        draw("surface.wgsl", "vs", "fs")
    }
}
```

```wgsl
@group(3) @binding(0) var Materials: texture_2d_array<f32>;
@group(3) @binding(1) var Tile: sampler;
fn band(uv: vec2f, layer: u32, lod: f32) -> vec4f {
    return textureSampleLevel(Materials, Tile, uv, layer, lod);
}
```

Use `bundle::lower_program` and take the texture ID from `prepared.named_tables["Materials"]`.
Declare the descriptor with `Runner::declare_external_texture` and call
`Runner::bind_external_texture` with that ID and the uploaded texture before preparing the frame.
The shader fixes the view dimension. Its image must sample single-sample float values
and support filtering when paired with the sampler. The runner creates the sampler
with linear filtering and either `repeat` or `clamp` addressing. Both inputs are read-only
and retain their IDs across passes in one bundle.

## A banked camera and an open shutter

Build a `loft_postfx::camera::CameraRayBasis` once for the eye and the view direction. Use
`with_up(up)` for a tilted horizon. It returns `None` when the hint cannot specify roll.
`projection(near, far, shift)` and `to_mat4()` then use the same axes. The projection puts
the optical axis at `shift` in NDC, positive to the right and up. To reconstruct a primary
ray, multiply the ray matrix by `vec4(ndc - shift, 0, 1)`. Keep the world eye separate.

Three bits in `PbrFrame.limits.w` affect the last passes. Leaving them clear preserves the
standard display path.

| Bit | When to set it |
| --- | --- |
| 11 | Clip history in luminance and chroma to preserve hue around saturated highlights. |
| 16, `loft_postfx::postfx::LINEAR_HDR` | Send scene radiance to an RGBA16F target. Composite overlays in linear light and grade once with `encode_linear`. |
| 17 | The G-buffer removed the jitter delta from motion. Reproject history on the fixed pixel grid. Trust depth across a stationary silhouette only when both frames mark the surface still. |

For a finite exposure, set bit 16 and disable history reuse between rays. Render each
sample to `post.scene_view()` in order. The postprocessor integrates equal amounts of
time, including intervals with zero radiance.

```rust
for i in 0..count {
    render_sample(i, post.scene_view(), &mut encoder);
    if post.accumulate(&device, &mut encoder, i, count) {
        post.encode_linear(&queue, &mut encoder, &output, is_srgb);
    }
}
```

Choose a count from 1 through `AgxBloomPostFx::MAX_SAMPLES` (256). One sample bypasses
the sum. Samples 2–16 need one RGBA16F target and longer exposures need two. Each target
adds 8 bytes per pixel, 63.28 MiB at 3840 × 2160. The first pass accumulates RGB and
weight scaled by 1/16. The next pass applies the same scale to groups of up to 16 samples.
Division happens once, so the seventeenth sample contributes exactly one seventeenth
of the weight. Sample zero starts a new exposure even after a partial capture.
