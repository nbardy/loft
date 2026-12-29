# Epoch 4 shared lighting, materials and water

- **Canopy** now averages two visibility-tested sun directions against a six-neighbour opacity normal. Sky gain is 1.45×. The RGB-only equilibrium estimate is `12 / (5 + visibility)`, bounded at 2.0–2.4×. Emission, visibility and Opening retain their separate paths. Both scenes run this work on load.
- **Habitat** replaces moss cells with periodic 64–128 mm cushions, warped 16–37 mm clumps and 2.7–8 mm directional shoots. Karst has undercut beds and mineral seams. Bark has cinnamon furrows and torn tan fibres. All three filter linear RGB across the six mips.
- **Creek** shifts wetness by up to ±4.5 cm. Darkening fades over 10–34 cm and coat over 8–22 cm. The 16 pebble candidates use a seeded 3D warp, matching analytic slopes and a softer silt blend. Estimated combined clast coverage is 53.65%.
- **SSR** retains 12 probes, four refinements and four gather taps. Confidence fades with depth error, the outer 48 px and the final 35% of travel. A lone matching texel yields to the analytic reflection.

## CPU verification

```sh
target/lab/loft wgsl-check --forbid-holes --json stdlib/lighting/canopy_bake.wgsl stdlib/materials/habitat_bake.wgsl stdlib/materials/river_interface.wgsl stdlib/render/shore_resolve.wgsl
```

Exit 0. All four passed with zero errors, holes or required features. Both bake ABI hashes match Epoch 2. Source comparison against the [frozen contract](../epoch_2_stdlib/00_EPOCH2_ABI_CONTRACT.md) matched 36/36 signatures, including 11 river and six shore exports, six structs and 11 binding slots. The four edited shaders total 806 raw lines and 664 unique trimmed nonblank lines.

The nine-file import graph has 0 B workgroup storage, zero storage buffers, atomics or screen derivatives. Deterministic pass declarations are unchanged. Standalone WGSL validation does not report per-pass `det`. No GPU commands ran. Visual results and frame times remain unmeasured, especially Ravine cam 2 reflections and North Shore cam 0 creek edges.
