# Import MaterialX into Loft

Run from a Loft checkout with a prebuilt `loft` binary. The importer uses the
MaterialX Python SDK and its standard node definitions.

```sh
uv run --no-project --with MaterialX==1.39.6 python tools/import_mtlx.py --list-builtins
uv run --no-project --with MaterialX==1.39.6 python tools/import_mtlx.py \
  --import-builtin standard_surface_marble_solid --name marble --out-dir out/marble --emit-scenes
loft check out/marble/smoke_marble_study.loft
loft check out/marble/smoke_marble_lighting.loft
```

Pass a path to an exported `.mtlx` for Standard Surface, OpenPBR, glTF PBR, or
USD Preview Surface. Use `--material NAME` if it contains multiple materials.
Imports follow MaterialX node definitions, graph interfaces, named outputs,
and graph-backed node implementations. Unsupported reachable nodes report the
category and full path. Surrounding host data such as USD stages, material
assignments, and mesh UV sets stays in the host application.

The 1.39.6 wheel used by the tests ships the node libraries. The original
example documents in `tools/tests/fixtures/materialx` are from the matching
upstream release. Set `MATERIALX_EXAMPLES` to an upstream
`resources/Materials/Examples` directory to browse a larger library.
[MaterialX 1.39.6 example sources](https://github.com/AcademySoftwareFoundation/MaterialX/tree/670d0928feb760bdc7c52f86690aa0837afe35cd/resources/Materials/Examples)

## Using the output

- Import `<name>_sample` and `<name>_optics` from the Loft module. Supply the
  WGSL companion as the engine's caller-relative `library` argument. It
  contains the runtime once and expects the engine's MicroSurface and OpenPBR
  libraries. Combine multiple evaluators under one runtime in a shared
  companion, as in the showcase.
- The position input is the specimen chart in metres. Object and world nodes
  share that chart. UV set zero spans a 96 mm square centered at the origin.
  The caller supplies the chart normal and footprint. A bump node reevaluates
  its upstream height graph at four tangent-plane offsets. Height is treated
  as metres before applying the MaterialX scale.
- For each referenced image the compiler emits an editable WGSL function with
  the source filename and colorspace, UV, footprint, and typed MaterialX
  fallback. Bind and sample the image in that function when a host or custom
  pass supplies textures. The stock studies use the authored fallback, which
  can be black. Preconvert authored colors to linear Rec.709. Texture decoding,
  addressing, animation, UDIM selection, and colorspace conversion belong in
  the sampler.
- The engine callbacks carry per-point base color, emission, normals, roughness,
  metalness, anisotropy, coat, subsurface, and sheen through MicroSurface. The
  optics callback also applies uniform optical settings. For per-point
  optical fields such as a connected transmission or film input, call
  `<name>_optics_at(p, n, fp)` from a pass that has the chart coordinates. The
  importer reports affected inputs. Loft's current ABI has one normal, no
  coverage mask or dispersion, and no layer-specific tint or anisotropy.
  Non-default unmapped inputs produce diagnostics. The stock study lighting
  has limited transmission support.

`scenes/smoke_mtlx_imported.loft` selects upstream Marble 3D, Jade, OpenPBR
Velvet, and OpenPBR Car Paint using `--set specimen=0` through `3`. The scene
scales the marble's object chart to frame its veins within a studio swatch.
Regenerate its WGSL companion with
`uv run --no-project --with MaterialX==1.39.6 python tools/tests/test_import_mtlx.py --write-showcase`.

## Verification

```sh
OUT=out/mtlx_import uv run --no-project --with MaterialX==1.39.6 \
  python tools/tests/test_import_mtlx.py
```

The suite defaults to the sibling `loft-v1-rc/target/lab/loft`. Set `LOFT_BIN`
to use a different prebuilt binary.
