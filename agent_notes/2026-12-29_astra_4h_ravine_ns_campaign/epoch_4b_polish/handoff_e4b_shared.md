# Epoch 4B shared habitat materials

- **Stone** now has short recessed breaks along folded beds and 32–128 grains per tile. Dark mica and warm quartz share the height and pigment field. The polygon veins are gone.
- **Moss** keeps the broad cushions. Directional shoots have 2.90× relief gain, pine-to-olive pigment and a 0.22 cavity AO floor.
- **Sampling** uses `sqrt(max(0.12, abs(n_dot_v)))`. The −0.55 mip bias is clamped to levels 0–5 in `hp_lookup`, shared by `hp_read` and `hp_read_biplanar`. Tap counts, distance fade and roughness⁴ variance are unchanged.

The 256² tile calculation with four samples per texel estimates linear dry stone luminance at 0.099 versus 0.206 in 4A (0.481×), with 20.6% of the previous integrated dark joint mask. Estimated moss nap RMS gains are 2.99× in height and 2.85× in level-zero M2 slope after subtracting the cushion-only fields. These estimates precede half-float storage.

## CPU verification

```sh
target/lab/loft wgsl-check --forbid-holes --json stdlib/materials/habitat_bake.wgsl stdlib/materials/habitat_pages.wgsl
```

Exit 0. Both files passed with zero errors, holes or required features. All 29 signatures, three structs and four group 3 bindings match the originals and the [frozen exports](../epoch_2_stdlib/00_EPOCH2_ABI_CONTRACT.md). Bake ABI hash remains `d1cf3d2ab34a35697ff4649eff179672842da5e1a6f0137df0ba3f0380f1dfae`.

Source inspection across all three modules found 0 B workgroup storage, zero storage buffers, derivatives or atomics. The [previously verified deterministic passes](../epoch_2_stdlib/handoff_lane_c.md) retain their dispatches and independent texel writes. Standalone WGSL checks omit per-pass `det`. No GPU commands ran. Scene appearance and aliasing in motion remain unverified.
