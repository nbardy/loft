# Import PBR materials into Loft

From the Loft workspace, import one texture folder or ZIP in a single command.

```sh
uv run --no-project --with pillow --with numpy python tools/import_pbr_pack.py Rock.zip \
  --out-dir out/rock --name rock --tile-mm 500 --height-mm 12 --untile
```

For a Blender material, use the headless Cycles CPU bake. Blender 4.5 is the
verified version. Set `LOFT_BLENDER` or pass `--blender` when the executable
lives somewhere other than `/opt/homebrew/bin/blender`.

```sh
uv run --no-project python tools/import_blend.py Moss.blend \
  --out-dir out/moss --material "Voronoi Moss" --mode bake --res 512 --tile-mm 150
```

Both commands write two scene files, two binary payloads and a render graph.
The Blender command also retains the baked images under `maps/`. Run the graph
from the Loft checkout that contains this stdlib, with a prebuilt Loft tools
binary available as `loft-tools`.

```sh
loft-tools run out/rock/rock_render.json
```

The graph uploads the material for each scene and writes the flat studio and 3D
lighting views as WebP. A standalone `loft check` validates the generated
scenes. A host rendering those scenes directly must upload both tables first.

## Map conventions

Use one material and recognizable channel suffixes. The importer recognizes
Poly Haven and AmbientCG diffuse, normal, roughness, and displacement names,
as well as common Unity, Quixel/Fab, and Substance channel names. PNG, JPEG,
TIFF, TGA, WebP, BMP, and EXR inputs are supported. EXR decoding adds OpenEXR
through uv on demand. Color maps are sRGB by default, except EXR, which is
linear. Use `--linear-albedo` for linear integer color maps.

- `ARM` and `ORM` use RGB for AO, roughness, and metallic. `RMA` uses
  roughness, metallic, and AO. Unity HDRP Mask Maps use R for metallic,
  G for AO, and A for smoothness. Standalone maps override packed channels.
- Explicit OpenGL normals win in auto mode when both OpenGL and DirectX
  are supplied. In auto mode, selected DirectX maps have green inverted.
  Untagged maps default to OpenGL. Use `--normal-convention dx` for
  untagged DirectX normals.
- `--height-mm` is the full black-to-white relief range, centered at 0.5.
  `--tile-mm` is the physical repeat length in both chart axes.
  `--thickness-mm` scales the thickness map and enables thin transmission.
  A missing thickness map means a uniform sheet at the chosen thickness.
  Set `--sss-weight`, `--sss-color` (linear RGB), and `--sss-radius-mm`
  to tune transmission. Opacity is available to custom consumers through
  the sampled A alpha. The studio schedules shade opaque geometry.
- `--max-res` caps each power-of-two dimension at 1024 by default. The
  prebuilt tool uploads explicit JSON `u32` words. The graph repeats the
  upload payload for its two scenes. Use a smaller cap when JSON memory
  or disk size matters. The binary files are ready for a host using
  `write_table` directly.

Filename discovery covers channel-labelled packs. A multimat archive,
UDIM collection, Unity Standard metallic/smoothness texture, Quixel variant
with undocumented channel packing, or a Substance project file needs a
single exported set of labelled maps first.

## Blender export

`auto` chooses baking so the command always produces a Loft pack. The bake
uses a fresh unit UV plane, the Principled shader's normal pass, and emission
bakes of its scalar and color inputs. Height comes from an output Displacement
node or a Bump node feeding the shader normal. AO comes from a single AO node
or defaults to full visibility on the unoccluded plane. A wrap blend in the
outer eighth of each axis turns nonperiodic procedural fields into a repeatable
exemplar. This is a material swatch, so geometry-dependent nodes evaluate on
the bake plane. Source files are opened with script auto-execution disabled.

`--mode mtlx` writes a standard MaterialX `standard_surface` document with
constant, UV image, basic scalar math, and tangent-normal inputs. Linked nodes outside that
subset produce an error. Use baking for arbitrary procedural Principled
inputs. The MaterialX file is a handoff to the MaterialX importer.

## Loft API

```loft
use stdlib::materials::pbr_pack::{pbr_pack_studio}

schedule ImportedPack {
  pbr_pack_studio(257)
}
```

The capacity is the payload row count printed by the importer. Use
`pbr_pack_lighting(capacity)` for the 3D study. The studio accepts
`pack_window_mm`, `pack_height_mm` and `pack_untile` overrides. The lighting
study also accepts `pack_light_rig` from 0 to 3. A `pack_untile` value of -1
uses the imported setting.

For another engine, call `pbr_pack_tables(capacity)` and list
`PbrPackHeaderTable` and `PbrPackTexels` as pass reads. Include the
`pbr_pack.wgsl` fragment with the `UNTILE_SRC` hole pointing to
`tile_untile.wgsl`. Include `value3.wgsl` and the stock MicroSurface and
OpenPBR dependencies. Reserve group 1 slots 4 and 5. Call
`pbr_pack_surface(uv, footprint_uv, basis, untile)` with an orthonormal
tangent/bitangent/normal basis. The footprint is the widest pixel extent
in repeat UV units. WGSL `pbr_pack_sample_raw` and
`pbr_pack_sample_untiled` expose packed-channel values to custom consumers.

Tables store one 48-byte little-endian header and 16-byte texel rows.
The first three words are RGBA8 sets, with sRGB RGB in A and linear data
everywhere else. B uses signed tangent XY with byte 128 at zero. The fourth
word carries three Gaussianized color channels. Mip rows run finest to
coarsest, in lower-left-origin row order. A 256-row inverse color lookup
follows for each mip. Trilinear filtering blends normal moments and folds
residual variance into GGX roughness. The untiled path uses Loft's smooth
stochastic vertex offsets and the [Heitz–Neyret Gaussian blend][heitz].
Its histogram operation runs on color. Physical maps retain the same
sample offsets and blend weights. Large-scale regularity already present
inside the exemplar can still show through.

[heitz]: https://eheitzresearch.wordpress.com/738-2/
