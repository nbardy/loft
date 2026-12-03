# Import Poly Haven and GPUOpen material packs

Run from the Loft checkout. Choose an output directory outside Git and put
the existing Loft binaries on your path.

```sh
export OUT="${OUT:-$HOME/loft-cc0-showcase-output}"
export PATH="/Users/nicholasbardy/git/_wt/loft-v1-rc/target/lab:$PATH"
```

Search takes no output directory or image dependencies.

```sh
uv run --no-project python tools/fetch_cc0_packs.py --source polyhaven --search "mossy rock"
uv run --no-project python tools/fetch_cc0_packs.py --source gpuopen --search "brushed steel"
```

Run any line to download, import with stochastic untiling, and check both
Loft PBR scenes. The showcase used 1K source images and a 256-pixel table
cap to fit all five packs into one warm Metal session.

```sh
uv run --no-project --with pillow --with numpy python tools/fetch_cc0_packs.py --source polyhaven --asset rock_pitted_mossy --res 1k --max-res 256 --out-dir "$OUT/packs"
uv run --no-project --with pillow --with numpy python tools/fetch_cc0_packs.py --source polyhaven --asset bark_brown_02 --res 1k --max-res 256 --out-dir "$OUT/packs"
uv run --no-project --with pillow --with numpy python tools/fetch_cc0_packs.py --source polyhaven --asset leaves_forest_ground --res 1k --max-res 256 --out-dir "$OUT/packs"
uv run --no-project --with pillow --with numpy python tools/fetch_cc0_packs.py --source polyhaven --asset rough_linen --res 1k --max-res 256 --out-dir "$OUT/packs"
uv run --no-project --with pillow --with numpy --with MaterialX==1.39.6 python tools/fetch_cc0_packs.py --source gpuopen --package-id 59b408ce-b2de-4dea-a52f-da3dd3e41912 --max-res 256 --out-dir "$OUT/packs"
```

Use `--query "Stainless Steel Brushed" --res 1k` in place of `--package-id`
to resolve the verified package by title and size. The default source
resolution is 1K and the default packed dimension cap is 1024. Use
`--no-untile` to set direct sampling at import. Poly Haven normals use
the OpenGL map. Dedicated channels take priority over ARM. The PBR
importer supplies its usual channel defaults when maps are absent.

Downloads live under `$OUT/packs/raw/`. Each asset bundle has
`<asset>_study.loft`, `<asset>_lighting.loft`, two binary tables, a
`<asset>_render.json` graph and `source.json`. GPUOpen also writes and
checks two MaterialX scenes under `materialx/`. The MaterialX importer
emits editable texture sampler stubs. The PBR graph renders the underlying
images and preserves a constant metalness when the graph supplies one.
For brushed steel, the pack uses the red channel of the bundled roughness
and bump images. The MaterialX export retains the full supported graph,
including the authored roughness mix.

```sh
WGPU_BACKEND=metal ~/.local/bin/agent-build --gpu-burst --max-wait 12 loft-tools run "$OUT/packs/rock_pitted_mossy/rock_pitted_mossy_render.json"
uv run --no-project python tools/tests/test_fetch_cc0.py
```

## Source credits

Poly Haven publishes its texture assets under [CC0 1.0](https://polyhaven.com/license).

| Pack | Credit | License |
| --- | --- | --- |
| [Rock Pitted Mossy](https://polyhaven.com/a/rock_pitted_mossy) | Dimitrios Savva (photography), Rico Cilliers (processing) | CC0 1.0 |
| [Bark Brown 02](https://polyhaven.com/a/bark_brown_02) | Rob Tuytel | CC0 1.0 |
| [Leaves Forest Ground](https://polyhaven.com/a/leaves_forest_ground) | Dimitrios Savva (photography), Dario Barresi (processing) | CC0 1.0 |
| [Rough Linen](https://polyhaven.com/a/rough_linen) | colormass (photography), Rico Cilliers (processing) | CC0 1.0 |
| [Stainless Steel Brushed](https://matlib.gpuopen.com/main/materials/all?material=01ca2bda-f072-4349-8ee0-353ed5f9f555) | AMD GPUOpen MaterialX Library | MIT Public Domain, as labeled by GPUOpen |
