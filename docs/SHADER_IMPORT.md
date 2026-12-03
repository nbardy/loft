# Importing shaders into Loft

Run the importer from a Loft checkout. The importer needs Python 3.10+, the Naga CLI with its GLSL, SPIR-V and WGSL frontends, and a prebuilt Loft CLI compatible with v1.0.0-rc21. It checks for the local Naga installation and the sibling `loft-v1-rc/target/lab/loft` before searching PATH. Set `NAGA` or `LOFT` to choose another executable.

```sh
tools/import_shader.py shader.glsl --out-dir out/shader --name shader
tools/import_shader.py copper.shadergraph --out-dir out/copper --mode unity-graph
```

The importer validates the WGSL with Naga and runs `loft check --offline` on every smoke scene before publishing the files. Keep each generated Loft file alongside its WGSL. Run Loft from the checkout when previewing files in a directory outside the workspace.

| Input | Automatic selection | Generated entry |
| --- | --- | --- |
| Shadertoy | A GLSL file defining `mainImage` | `<name>_smoke.loft` |
| GLSL | `.frag`, `.vert`, `.comp`, or other GLSL source | `<name>_smoke.loft` |
| SPIR-V | `.spv` | `<name>_smoke.loft` |
| Unity ShaderGraph | `.shadergraph` | `<name>_micro_studio_smoke.loft` and `<name>_lighting_study_smoke.loft` |

```sh
loft still out/shader/shader_smoke.loft shader.png --size 960x720 --t 2
loft play out/copper/copper_lighting_study_smoke.loft
```

## GLSL, Shadertoy and SPIR-V

The GLSL harness targets GLSL 450. Loose uniforms and simple uniform blocks containing `u_time`, `u_resolution`, `iTime`, or `iResolution` are mapped before translation. Time comes from `FrameUniform.eye_time.w` in seconds. Resolution comes from `FrameUniform.size.xy` in pixels. Shadertoy receives a lower-left pixel origin with pixel centres at half-integers and a pixel aspect of 1. Its preview uses a constant delta of 1/60 s, `floor(60 * max(iTime, 0))` for `iFrame`, and a zero `iMouse`. Channel assets, multipass feedback, and additional host uniforms require a custom Loft schedule.

A standalone GLSL library previews its last function with a float or float-vector return and compatible input types. Scalar arguments sample the horizontal UV coordinate, except arguments named with `time`, which receive elapsed seconds. Vector arguments receive UV with Z = 0 and W = 1 when present.

Fullscreen fragment previews require a single `vec4` color output at location 0. One float-vector varying at location 0 can receive top-left-origin UV. A vertex-only shader can preview a vertex-index triangle with a flat fill. A compute shader can write a single `rgba16f` or `rgba32f` 2D storage image, which the generated scene presents in a second pass. The compute image dimensions are multiples of the workgroup dimensions near 256×256. A resource-free kernel runs one workgroup and has a solid preview. For SPIR-V, the compute image must retain an uppercase resource name and use a nonzero descriptor set. Other buffers, textures, samplers, mesh inputs, multiple entry points, and incompatible fragment outputs require an authored wrapper.

## Unity ShaderGraph

The importer reads Unity's concatenated JSON objects and visits the connected surface graph in dependency order. It recognizes Simple Noise, Gradient Noise, Voronoi, Add, Multiply, Lerp, Smoothstep, Remap, Power, Color, Float/Vector1, Vector3, UV0, Position, Normal Vector, Split, Combine, and Normal From Height. It reports unsupported connected nodes, surface or vertex blocks, and invalid or cyclic links.

The generated `<name>_surface(p, n, control, pitch)` returns a `MicroSurface`. Base Color and Emission use linear RGB. Metallic, Ambient Occlusion, and coat weight are clamped to [0,1]. Roughness is one minus Smoothness, and coat roughness is one minus Coat Smoothness. The normal output is transformed from tangent space into the supplied chart. Normal From Height evaluates four offset samples at the supplied pixel footprint, with a 10 µm minimum, to estimate the height gradient. A custom `SurfaceDescription.Height` block can additionally drive actual relief in metres. Normal From Height alone supplies bump shading. Unity's reference describes Strength as a physical scale. [Unity Normal From Height](https://github.com/Unity-Technologies/Graphics/blob/master/Packages/com.unity.shadergraph/Documentation~/Normal-From-Height-Node.md)

In the two preview engines, UV0 spans 0.1 m and object or world reads resolve to the studio chart. Noise nodes preserve their procedural roles and use the importer's integer cell hash, so Unity and Loft can produce different individual noise features. Unity project assets, material-instance overrides, subgraphs, render-pipeline settings, and texture sampling are outside this procedural subset.

To reproduce the committed smoke material and run the importer suite:

```sh
tools/import_shader.py tools/tests/fixtures/import_copper.shadergraph --out-dir out/reimport
loft check scenes/smoke_shader_imported.loft
uv run --no-project python tools/tests/test_import_shader.py
```
