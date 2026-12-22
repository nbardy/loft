# Sampling a glTF character

```rust
let mut actor = loft_gltf::AnimatedScene::from_bytes(&glb, None)?;
for (name, end) in actor.clips() {
    println!("{name} ends at {end}s");
}
let frame = actor.sample(0, 0.5)?;
let tables = loft_gltf::PbrScenePack::pack_single(frame)?;
```

Use the same pack and raster tables as static meshes. Pass the file's parent directory in place of `None` for relative resources. Sampling is absolute in seconds and clamps each track to its endpoints. A caller wanting a loop can wrap its clock at the clip end. The default pose comes from `actor.rest()?`.

Plan and checks
---------------

1. Share GLB chunk validation, strided accessors, scene traversal, PBR decoding and tangent generation with the static loader. Preserve the static API. Keep all animation logic in the optional importer.
2. Decode morphs and skin influences once. Sample node TRS and weights from the default pose on every seek. Process parents first. Apply target offsets in bind space. Blend the joint-world times inverse-bind matrices by normalized influence. The resulting skinned vertices are already in world space. A second application of the mesh transform would break transferred skeletons.
3. Reuse output buffers independently per mesh instance. Refresh local bounds and tangent frames. Cost per sample is proportional to animated channels times log of their key counts, hierarchy size, active morph rows and joint influences. No texture copies per seek. This CPU reference is intended for baking and validating GPU implementations.
4. A generated triangle with a nonidentity inverse bind, +90° rotation at the midpoint, half a morph and a deliberately unrelated mesh transform must land its first vertex at [3, 5, 0] metres. Seek to the end and back to verify order independence. Verify another instance keeps its own weights and that errors reject unsupported clips and joint references.

Scope
-----

glTF 2 triangle meshes under the selected scene. Float position, normal and tangent deltas including sparse morphs. Up to eight influences using byte or short joints and normalized unsigned byte, unsigned short or float weights. Float animation outputs for STEP, LINEAR (shortest-arc rotation) and CUBICSPLINE including scalar morph tracks. Matrix nodes are static. Uses the existing PNG material path. Unsupported inputs include compressed geometry, custom morph attributes, sparse base geometry or animation channels, and non-float animation outputs. No retargeting or physics.

Reference: [Khronos glTF 2.0, meshes, skins and animations](https://registry.khronos.org/glTF/specs/2.0/glTF-2.0.html).

## Real sample bake

[Cesium's Rigged Figure](https://github.com/KhronosGroup/glTF-Sample-Assets/tree/main/Models/RiggedFigure) is [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The example converts clip zero into new Loft position and triangle tables without altering the source. The pinned GLB has 19 joints, 57 channels, 370 vertices and 256 triangles. Expect 31 poses including endpoints, 183,520 position bytes and 3,072 index bytes. Reseeking frame zero after the last frame must produce the same bytes.

```sh
out="$PWD/out/rigged-figure"
mkdir -p "$out"
curl -fLsS https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/main/Models/RiggedFigure/glTF-Binary/RiggedFigure.glb -o "$out/RiggedFigure.glb"
echo "d6be85417d3e256861ee733eea6916093a7af7c79c16366181fd8abcaeb38cf5  $out/RiggedFigure.glb" | shasum -a 256 -c - &&
    tools/dev.sh run loft-gltf --profile test --example bake_clip -- "$out/RiggedFigure.glb" "$out"
```

The position table holds little-endian float4 rows in world metres, W=1. Index by frame times vertex count plus the index in the shared little-endian float32 corner table. The sample rate is uniform over the clip and includes both endpoints. Keep the above attribution with any redistributed data.

Render the four-pose inspection sheet with the CLI. The sample scene assumes the counts above.

```sh
tools/gpu_lock.sh --gpu-burst --cpu-cores 2 target/lab/loft render tools/loft-verify/gltf/clip.loft \
    --size 1200x300 --table "Positions=$out/positions.f32" --table "Corners=$out/corners.f32" --out "$out/poses.webp"
```
