# VIR Grand Course and GT car

```sh
uv run --script tools/vir/build_vir_scene.py --out /tmp/vir_test_out
```

The script reads the VIR data from `~/git/car_self_driving/projects/tracks/vir`. Use
`--source` for a different checkout. It reads the v2 legal band, the matching v1 asphalt widths,
the Grand Course point cloud and cached VGIN orthophotos. It writes two self-contained
.glb files and a camera/coordinate manifest. NumPy and Pillow are pinned in the script.

The pavement uses all v2 station positions and banks, with the same left-positive
offset and miter as `exact_car/src/road.rs`. At a station the height is
`z + offset * banking`. Triangles interpolate between those cross-sections. Decorative
curbs sit on the widened legal band. The gravel shoulders and barrier locations are
authored. Terrain uses class-2 USGS 3DEP lidar at 4 m spacing, fills small gaps within
the point-cloud corridor and passes under the pavement. The georeferenced VGIN VBMP
imagery is embedded per tile. The track GLB includes the OSM, USGS and VGIN credits.

`vir_meta.json` records the source datum, the recentering offset and six Y-up camera
poses. Subtract `origin_source_xyz_m` in source coordinates before mapping
`(x, y, z)` to `(x, z, -y)`. The fictional GT is in metres, with its nose toward +Z
and ground at Y = 0. Its four wheel nodes spin about their local X axes. The calipers
are attached to the chassis. The two glass materials use the transmission and IOR
extensions with alpha blending for the Loft forward pass. Other readers can interpret
alpha as coverage according to the [Khronos transmission specification](https://github.com/KhronosGroup/glTF/tree/main/extensions/2.0/Khronos/KHR_materials_transmission#blend-mode).

## Using RasterPbr

`stdlib/engines/raster_pbr.loft` defines an M2 graph for a 2048² sun shadow, four
G-buffer attachments, deferred lighting, alpha-blended glass, temporal resolve, history
capture and tone mapping. `PbrShadowMap` is the authored depth target because Loft
reserves `ShadowMap`. The shadow shader consumes one light projection. The graph
uses standard WGSL SSR and sky. A host with hardware ray queries can provide the
same linear-radiance result through `trace_reflection`.

Loft v0.2.0 lowers authored draws to shared three-vertex indirect arguments.
Before loading the bundle, a mesh host supplies dedicated indirect arguments for the
shadow, G-buffer and glass draws. The shadow and G-buffer can share one argument row.
Leave fullscreen draws on the original arguments. The current Loft glTF
importer handles a subset of glTF materials, so the host that supplies these rows
also decodes the GLB textures and PBR parameters.

| Table | GPU row layout |
| --- | --- |
| `PbrFrame` | 352 bytes. Column-major `FrameUniform`, light view-projection, then four u32s for opaque corner end, glass corner end, history epoch and flags. |
| `PbrDraws` | 192 bytes. `DrawInstance` followed by four u32s for albedo texel offset, width, height and mip count. Set mip count to zero for a factor-only material. |
| `PbrVertices` | 48 bytes. Float32 position.xyz, normal.xyz, UV.xy, tangent.xyzw. The shaders also expose attribute-based `vs_mesh` entries for a host that builds its own vertex pipelines. |
| `PbrCorners` | 8 bytes. Two u32s for the vertex index and draw-row index. Lay out opaque triangle corners first, followed by glass corners sorted back to front. |
| `PbrAlbedoTexels` | 4 bytes. R, G, B, A from low to high byte. Store sRGB RGBA8 mips largest first, with no row padding. Use 512² base mips for the bundled VIR ortho tiles to fit the default table budget. |
| `PbrHistory` | 8 bytes. The graph maintains the size/epoch header and packed linear HDR/depth history. The default capacity covers 3,686,400 pixels. |

Use `[vertex_count, 1, first_vertex, 0]` for each indirect draw, with whole
triangles and the matching half-open range in `PbrCorners`. Buffer bindings can be
found in the lowered bundle's pass declarations and supplied via
`Runner::bind_external_buffer`. Use single-sample standard zero-to-one projection
for the internal scene and sun depth; fit the light frustum to the visible region.
The sun vector points toward the sun. Supply linear RGB and an exposure multiplier.
Use jittered current/previous view-projections and current/previous model matrices
for motion. Change the nonzero history epoch on camera cuts, and use zero to disable
history. The tone mapper explicitly encodes sRGB by default. Set frame flag bit 0 for
an sRGB swapchain attachment that performs encoding.

Use `emissive_flags.w = 1.0` for asphalt, and set `sun_color_wetness.w` in [0, 1].
For glass, map base RGB to tint and base alpha to absorption strength. The glass
shader samples opaque depth and color, then blends into HDR. HDR alpha carries
transparent coverage so the temporal filter can lower its history weight over glass.
