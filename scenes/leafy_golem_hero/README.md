# Leafy Golem hero

The original `golem_share_hero` sculpture is ingested directly from
`workspace/.build/polish/marsh.mesh` and its `.surface` companion. The
transcode keeps all 3,158,667 source triangles and the original +Z-up
world, including the runes, the split bill, the thin iris geometry, the
sickle and lantern, the ground cover and the pine silhouettes. It adds
64 notched lily pads in clusters on the dais and at the bog waterline.

`main.loft` owns the render graph. Two depth passes cast dusk and moon
shadows from the triangle tables. The sculpture pass shades the actual
leaf sheets on both sides and applies the photographed, histogram-untiled
stone maps in triplanar space with Toksvig normal variance. The same
packed-map decoder samples rough linen on the tunic and leaf litter on
the fen. The atmosphere pass integrates density along the camera ray up
to the raster depth, with additional strata near the lantern, moon
shadowing and directional scattering through the lantern bays. Depth-based defocus softens the distant trees.
Emissive halation and the Storm-Amber display LUT complete the image.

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
gate for both compositions. The default render uses a 1536×1536 Metal
frame for each camera and resamples to 1024×1024 with Lanczos. The script
writes quality-95 hero, close-up and side-by-side WebPs plus a JSON report
with mesh counts, native pass timings, exposure statistics and output
hashes.

## Assets

- Bespoke sculpture and camera rig from the local `golem_share_hero` workspace.
- Poly Haven CC0 packs [Rock Pitted Mossy](https://polyhaven.com/a/rock_pitted_mossy),
  [Rough Linen](https://polyhaven.com/a/rough_linen) and
  [Leaves Forest Ground](https://polyhaven.com/a/leaves_forest_ground).
