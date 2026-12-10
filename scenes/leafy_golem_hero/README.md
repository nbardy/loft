# Leafy Golem hero

The original `golem_share_hero` sculpture is ingested directly from
`workspace/.build/polish/marsh.mesh` and its `.surface` companion. The
transcode keeps all 3,158,667 source triangles and the original +Z-up
world, including the runes, the split bill, the thin iris geometry, the
sickle and lantern, the ground cover and the pine silhouettes. It adds
64 notched lily pads in clusters on the dais and at the bog waterline.

`main.loft` owns the render graph. Two depth passes cast dusk and moon
shadows from the triangle tables. The sculpture pass feeds the mesh's broad
blade and radial pad charts into the shared foliage study for venation,
cuticle roughness and thickness-dependent transmission. Screen-space normal
variance broadens the leaf specular lobes. The shared moss study shades the
dais tufts, and the packed leaf litter supplies the fen's albedo, normals and
roughness.

The sculpture and marsh air render at twice the view width and height. The
air pass integrates fog against each subpixel's raster depth, with directional
scattering through the lantern bays. The film pass softens distant scenery
using the same depths, then resolves the four HDR samples with gentle luminance
weights and averages their emissive signal. Halation and the Storm-Amber LUT
operate at the resolved view scale.

## Render

From the repository root, with the prebuilt v1.0.1 tools and cached assets
at the paths in the task:

```sh
uv run --script scenes/leafy_golem_hero/render_leafy.py
```

`--source` selects the directory holding the reference WebPs and the
bespoke workspace. `--packs` selects the directory holding the three
prepared Poly Haven packs. `--bin-dir` selects the directory holding
`loft` and `loft-tools`. `--output` controls where the results are saved.
`--prepared DIR` validates the scene and writes the packed inputs
without requesting the GPU. `--max-wait MINUTES` controls the GPU queue
timeout.

The camera rows carry the original azimuth, elevation, target and film
gate for both compositions. `--size` sets the resolved view size. The
default renders 3072×3072 internal samples to a 1536×1536 view and
resamples that view to 1024×1024 for delivery. `--size 1024` renders
2048×2048 internal samples for a native 1024×1024 delivery. The script
writes quality-95 hero, close-up and side-by-side WebPs plus a JSON report
with internal and resolved sizes, mesh counts, native pass timings, exposure
statistics and output hashes.

## Assets

- Bespoke sculpture and camera rig from the local `golem_share_hero` workspace.
- Poly Haven CC0 packs [Rock Pitted Mossy](https://polyhaven.com/a/rock_pitted_mossy),
  [Rough Linen](https://polyhaven.com/a/rough_linen) and
  [Leaves Forest Ground](https://polyhaven.com/a/leaves_forest_ground).
