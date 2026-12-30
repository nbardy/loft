# Import fal PATINA materials into Loft

Run from the Loft checkout. Set `FAL_KEY` in your environment using your fal API
key. Each live command submits one fal job and imports the five returned maps
into a single Loft material. See the [PATINA material API](https://fal.ai/models/fal-ai/patina/material/api)
and the [PATINA decomposition API](https://fal.ai/models/fal-ai/patina/api) for model details.

## Text to PBR

```sh
uv run --no-project --with pillow --with numpy python tools/import_fal_patina.py \
  --prompt "Weathered copper with fine blue-green oxidation" \
  --out-dir out/copper --name copper --tile-mm 250 --height-mm 2
```

## Photo to PBR

Use a close-up photo or existing texture. PATINA estimates a de-lit base color
and separate normal, roughness, metalness, and height maps. Pass a local PNG or
JPEG, or a publicly accessible HTTP(S) URL.

```sh
uv run --no-project --with pillow --with numpy python tools/import_fal_patina.py \
  --image ./limestone.png --out-dir out/limestone --name limestone \
  --tile-mm 400 --height-mm 6
```

## Image to seamless PBR

Add `--seamless` to generate a tileable variation of your reference. Omit
`--prompt` to use “Create a seamless variation of the reference material.”

```sh
uv run --no-project --with pillow --with numpy python tools/import_fal_patina.py \
  --image ./limestone.png --seamless --prompt "Make the pores finer and more evenly distributed" \
  --out-dir out/fine_limestone --name fine_limestone --tile-mm 300 --height-mm 3
```

Add `--dry-run` to inspect the exact request offline, even without a key.
For a local image the printed JSON includes its full base64 payload.
Live calls wait up to 600 seconds for the queue. Use `--timeout` to change this.
Use `--max-size` to cap the packed mip-zero dimensions (1024 by default,
powers of two from 1 to 2048). `--tile-mm` sets the physical repeat length,
`--height-mm` sets the black-to-white relief range, and `--thickness-mm` enables
thin transmission when positive. Auto normal convention uses OpenGL. Pass
`--normal-convention dx` for a DirectX source. Loft stochastic untile sampling
is enabled on every imported pack.

## Render and reuse the pack

The commands write five canonical PNGs and `patina_meta.json` under
`<out-dir>/raw/<name>/`. At the top of `<out-dir>` they write
`<name>_header.bin`, `<name>_texels.bin`, `<name>_study.loft`,
`<name>_lighting.loft`, and `<name>_render.json`. The CLI validates both scenes
with `LOFT_BIN` or with the prebuilt `../loft-v1-rc/target/lab/loft` when available.

Run the graph from the same checkout. It uploads both tables into each scene
and renders WebP previews. The study uses `micro_studio`, and the lighting
scene uses `lighting_study` for the 3D specimen.

```sh
../loft-v1-rc/target/lab/loft-tools run out/copper/copper_render.json
```

For a custom 3D scene, take the capacity from the generated study and call
`pbr_pack_tables(capacity)`. Upload the header and texel binaries before drawing.
List `PbrPackHeaderTable` and `PbrPackTexels` as pass reads and reserve group 1,
bindings 4 and 5. Use the pack WGSL with `tile_untile.wgsl` for `UNTILE_SRC`
and the stock `value3.wgsl`, MicroSurface, and OpenPBR dependencies.
In your material shader call `pbr_pack_surface(uv, footprint_uv, basis, true)`
with repeat-space UVs, the pixel footprint in those units, and an orthonormal
tangent/bitangent/normal basis. See the [PBR pack ABI](PBR_AND_BLENDER_IMPORT.md#loft-api)
for table and shader integration details.
