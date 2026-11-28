# VIR Grand Course and GT car

```sh
~/.local/bin/agent-build --light uv run --script tools/vir/build_vir_scene.py \
  --out /tmp/vir_assets_v2 --verify-determinism
```

The script reads the VIR data from `~/git/car_self_driving/projects/tracks/vir`. Use
`--source` for a different checkout. It reads the v2 legal band, the matching v1 asphalt widths,
the Grand Course ground cloud, `data/points.npz` canopy returns and cached VGIN
orthophotos. It writes two self-contained GLBs and `vir_meta.json`. NumPy and Pillow
are pinned. No Cargo, Rust compiler or shader changes are needed to build the assets.

The pavement uses all v2 station positions and banks, with the same left-positive
offset and miter as `exact_car/src/road.rs`. At a station the height is
`z + offset * banking`. Triangles interpolate between those cross-sections. Decorative
red/white rumble curbs follow elevated curvature at the banked asphalt edge, raised
12–55 mm above the shoulder. The gravel shoulders and safety furniture are authored:
corrugated galvanized W-beam Armco with steel I-posts every 4 m, a right-side Jersey
pit wall and fence at chainage −120…260 m, three-high safety tire stacks, and a truss
timing bridge at start/finish with a VIR board and emissive green start lights.
Terrain uses class-2 USGS 3DEP lidar at 4 m spacing, fills small gaps within
the point-cloud corridor and passes under the pavement. The georeferenced VGIN VBMP
imagery is embedded per tile. A fixed highlight reduction and feathered warm-grass
mask shift dormant fields toward meadow greens while preserving neutral pavement
and roof chromaticity, aerial markings and field patterns. There is no per-tile
normalization; shared pixels receive the same grade. Metadata records original and
decoded embedded RGB statistics. The GLB retains OSM, USGS and VGIN credits.

Trees come from a 4 m canopy grid: class-1 p90 height minus class-2 ground, with
height >3 m, local support, vertical spread, and outlier rejection. Height-prioritized
thinning uses 11 m spacing within 28 m of the centerline and a denser 4 m forest
wall behind it, within 220 m of any course segment and at least 5 m plus 1.3× crown
radius beyond the gravel edge. The existing
cache covers a narrower corridor in places; missing forest is never invented. Up to
1,600 coordinate-seeded trees use three perturbed crown lobes and tapered trunks:
72 triangles each, merged into just three material primitives. These are canopy
proxies, not a classified tree/species inventory or a reconstruction of the historic
Oak Tree itself. Placement coordinates and heights are recorded in the manifest.

`vir_meta.json` records the source datum, the recentering offset and six Y-up camera
poses. Subtract `origin_source_xyz_m` in source coordinates before mapping
`(x, y, z)` to `(x, z, -y)`. The fictional GT is in metres, with its nose toward +Z
and ground at Y = 0. The GT3 has cubic spline bodywork, wheel haunches, a waist with
radiator ducts, curved fastback glazing and seals, hood/hatch louvers, mirrors, roof
intake, splitter/canards, a four-strake diffuser, open exhaust tips, swan-neck airfoil
wing, projector/DRL headlights and dual-blade taillights. Its open cockpit contains
bolstered seats, six-point harnesses, a tubular cage with X-brace, dashboard,
butterfly steering wheel and wiper. Target budget: 35–65k triangles.

The 2.72 m wheelbase and 1.72 m track use 0.34 m-radius slicks (305/325 mm widths),
deep forged Y-spoke rims, center locks and slotted ventilated rotors. Exact nodes
`wheel_fl`, `wheel_fr`, `wheel_rl`, `wheel_rr` spin about local X; left is +X.
Wheel-house liners close the arches and six-piston calipers remain on `chassis`.
The glass materials use the transmission and IOR
extensions with alpha blending for the Loft forward pass. Other readers can interpret
alpha as coverage according to the [Khronos transmission specification](https://github.com/KhronosGroup/glTF/tree/main/extensions/2.0/Khronos/KHR_materials_transmission#blend-mode).
Paint uses `KHR_materials_clearcoat`; lamps use `KHR_materials_emissive_strength`.

Every build reads its saved GLBs back and checks binary ranges, accessor bounds,
finite attributes, unit normals, nondegenerate triangles, references, node hierarchy,
wheel names against the contract imported by `renderer.rs`, contact patches and the
car triangle budget. `--verify-determinism` additionally rebuilds and compares all
three files byte for byte. The console and manifest report triangles, tree count,
furniture cost, decoded VGIN means and asset SHA-256 hashes. These checks do not
replace the integration renderer's visual review.

The bundled cache produces 1,136 trees / 81,792 tree triangles, 354,971 total track
triangles and 60,894 car triangles. Graded tile means average `[95.02, 101.75, 81.52]`
sRGB. Two builds are byte-identical; Khronos glTF Validator reports zero errors and
zero warnings for both GLBs (unused-UV informational messages only).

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
